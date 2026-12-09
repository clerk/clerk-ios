//
//  MagicLink.swift
//  Clerk
//

import Foundation

struct MagicLinkCompleteParams: Encodable {
  let flowId: String
  let approvalToken: String
  let codeVerifier: String
  let attestation: String? = nil
}

struct MagicLinkCompleteResponse: Codable, Equatable {
  let flowId: String?
  let ticket: String
}

enum MagicLinkCompleteResult: Codable, Equatable {
  case ticket(MagicLinkCompleteResponse)
  case signUp(SignUp)

  init(from decoder: Decoder) throws {
    if let signUp = try? SignUp(from: decoder) {
      self = .signUp(signUp)
      return
    }

    self = try .ticket(MagicLinkCompleteResponse(from: decoder))
  }

  func encode(to encoder: Encoder) throws {
    switch self {
    case .ticket(let response):
      try response.encode(to: encoder)
    case .signUp(let signUp):
      try signUp.encode(to: encoder)
    }
  }
}

enum MagicLinkTerminalError {
  private static let codes: Set<String> = [
    "approval_token_consumed",
    "approval_token_expired",
    "approval_token_invalid",
    "pkce_verification_failed",
    "flow_not_approved",
  ]

  static func contains(_ error: Error) -> Bool {
    guard let apiError = error as? ClerkAPIError else {
      return false
    }

    if codes.contains(apiError.code) {
      return true
    }

    return apiError.code == "form_param_value_invalid"
      && apiError.context?["paramName"] == "flow_id"
  }
}

struct PendingMagicLinkFlow: Codable, Equatable {
  enum Kind: String, Codable, Equatable {
    case signIn
    case signUp
  }

  let kind: Kind
  let flowId: String?
  let codeVerifier: String
  let createdAt: Date
  let expiresAt: Date

  private enum CodingKeys: String, CodingKey {
    case kind
    case flowId
    case codeVerifier
    case createdAt
    case expiresAt
  }

  init(kind: Kind, flowId: String?, codeVerifier: String, createdAt: Date, expiresAt: Date) {
    self.kind = kind
    self.flowId = flowId
    self.codeVerifier = codeVerifier
    self.createdAt = createdAt
    self.expiresAt = expiresAt
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    kind = try container.decodeIfPresent(Kind.self, forKey: .kind) ?? .signIn
    flowId = try container.decodeIfPresent(String.self, forKey: .flowId)
    codeVerifier = try container.decode(String.self, forKey: .codeVerifier)
    createdAt = try container.decode(Date.self, forKey: .createdAt)
    expiresAt = try container.decode(Date.self, forKey: .expiresAt)
  }
}

struct MagicLinkCallback: Equatable {
  let flowId: String
  let approvalToken: String

  init(url: URL) throws {
    guard let flowId = url.queryParam(named: Param.flowId.rawValue) else {
      throw ClerkClientError(message: "Magic link callback is missing flow_id.", localizationBundle: .module)
    }
    guard let approvalToken = url.queryParam(named: Param.approvalToken.rawValue) else {
      throw ClerkClientError(message: "Magic link callback is missing approval_token.", localizationBundle: .module)
    }

    self.flowId = flowId
    self.approvalToken = approvalToken
  }

  private enum Param: String, CaseIterable {
    case flowId = "flow_id"
    case approvalToken = "approval_token"
  }

  static let requiredParams = Set(Param.allCases.map(\.rawValue))
}

@MainActor
struct MagicLinkSendOrigin {
  let store: MagicLinkStore
  let transport: any APITransport
  let authFlowOwnerId: UUID?
  private let runtime: ClerkRuntimeScope
  private let clientId: String?
  private let clientResponseGeneration: ClientResponseGeneration

  init() throws {
    runtime = Clerk.shared.runtimeScope
    let clerk = try runtime.requireCurrentClerk()
    store = clerk.dependencies.magicLinkStore
    transport = clerk.dependencies.transport
    authFlowOwnerId = AuthFlowRequestScope.ownerId
    clientId = clerk.client?.id
    clientResponseGeneration = clerk.clientResponseGeneration
  }

  func ensureStillCurrent() throws {
    let clerk = try runtime.requireCurrentClerk()
    guard isSameClient(as: clerk) else {
      throw CancellationError()
    }
  }

  private func isSameClient(as clerk: Clerk) -> Bool {
    guard let clientId else {
      return clerk.client == nil && clerk.clientResponseGeneration == clientResponseGeneration
    }
    return clerk.client?.id == clientId
  }
}

final class MagicLinkStore {
  private let keychain: any KeychainStorage
  private let ttl: TimeInterval = 10 * 60
  private let replacements = AsyncSerialQueue()
  private var inMemoryAuthFlowOwnership: (
    flowIdentity: FlowIdentity,
    ownerId: UUID
  )?

  init(keychain: any KeychainStorage) {
    self.keychain = keychain
  }

  /// Stores the verifier for the active native magic-link flow.
  func save(
    kind: PendingMagicLinkFlow.Kind,
    flowId: String,
    codeVerifier: String,
    authFlowOwnerId: UUID? = nil
  ) throws {
    let createdAt = Date()
    try store(
      PendingMagicLinkFlow(
        kind: kind,
        flowId: flowId,
        codeVerifier: codeVerifier,
        createdAt: createdAt,
        expiresAt: createdAt.addingTimeInterval(ttl)
      ),
      authFlowOwnerId: authFlowOwnerId
    )
  }

  @MainActor
  func replacingPendingFlow<Response>(
    kind: PendingMagicLinkFlow.Kind,
    flowId: String,
    codeVerifier: String,
    startedIn origin: MagicLinkSendOrigin,
    responseKeptEarlierChallenge: (Response) -> Bool = { _ in false },
    prepare: @MainActor () async throws -> Response
  ) async throws -> Response {
    try await replacements.run {
      try origin.ensureStillCurrent()
      let earlierFlow = try load()
      let earlierOwnerId = earlierFlow.flatMap(self.authFlowOwnerId(for:))
      try save(kind: kind, flowId: flowId, codeVerifier: codeVerifier, authFlowOwnerId: origin.authFlowOwnerId)

      do {
        let response = try await prepare()
        if responseKeptEarlierChallenge(response) {
          undoReplacement(of: earlierFlow, ownerId: earlierOwnerId, byFlowWith: codeVerifier)
        }
        return response
      } catch {
        if serverKeptEarlierChallenge(after: error, kind: kind) {
          undoReplacement(of: earlierFlow, ownerId: earlierOwnerId, byFlowWith: codeVerifier)
        }
        throw error
      }
    }
  }

  func load() throws -> PendingMagicLinkFlow? {
    guard let data = try keychain.data(forKey: ClerkKeychainKey.pendingMagicLinkFlow.rawValue) else {
      return nil
    }

    guard let pendingFlow = try? JSONDecoder.clerkDecoder.decode(PendingMagicLinkFlow.self, from: data) else {
      deletePendingFlow()
      return nil
    }

    guard pendingFlow.expiresAt > Date() else {
      deletePendingFlow()
      return nil
    }

    return pendingFlow
  }

  func clear(flow: PendingMagicLinkFlow) {
    guard (try? load()) == flow else {
      return
    }

    deletePendingFlow()
  }

  func authFlowOwnerId(for flow: PendingMagicLinkFlow) -> UUID? {
    guard inMemoryAuthFlowOwnership?.flowIdentity == FlowIdentity(flow) else {
      return nil
    }
    return inMemoryAuthFlowOwnership?.ownerId
  }

  private func store(_ flow: PendingMagicLinkFlow, authFlowOwnerId: UUID?) throws {
    let data = try JSONEncoder.clerkEncoder.encode(flow)
    try keychain.set(data, forKey: ClerkKeychainKey.pendingMagicLinkFlow.rawValue)
    inMemoryAuthFlowOwnership = authFlowOwnerId.map {
      (flowIdentity: FlowIdentity(flow), ownerId: $0)
    }
  }

  private func serverKeptEarlierChallenge(after error: Error, kind: PendingMagicLinkFlow.Kind) -> Bool {
    switch kind {
    case .signIn:
      isClientError(error)
    case .signUp:
      ["verification_code_rate_limit_exceeded", "too_many_requests"].contains((error as? ClerkAPIError)?.code)
    }
  }

  private func undoReplacement(
    of earlierFlow: PendingMagicLinkFlow?,
    ownerId: UUID?,
    byFlowWith codeVerifier: String
  ) {
    let currentFlow: PendingMagicLinkFlow?
    do {
      currentFlow = try load()
    } catch {
      ClerkLogger.error("Failed to read the pending magic link flow", error: error)
      return
    }
    guard currentFlow?.codeVerifier == codeVerifier else {
      return
    }
    guard let earlierFlow else {
      deletePendingFlow()
      return
    }

    do {
      try store(earlierFlow, authFlowOwnerId: ownerId)
    } catch {
      ClerkLogger.error("Failed to restore the earlier magic link flow", error: error)
      deletePendingFlow()
    }
  }

  private func deletePendingFlow() {
    try? keychain.deleteItem(forKey: ClerkKeychainKey.pendingMagicLinkFlow.rawValue)
    inMemoryAuthFlowOwnership = nil
  }

  private struct FlowIdentity: Equatable {
    let kind: PendingMagicLinkFlow.Kind
    let flowId: String?
    let codeVerifier: String

    init(_ flow: PendingMagicLinkFlow) {
      kind = flow.kind
      flowId = flow.flowId
      codeVerifier = flow.codeVerifier
    }
  }
}
