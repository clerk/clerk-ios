//
//  ClerkIdentityController.swift
//  Clerk
//

import Foundation

@MainActor
final class ClerkIdentityController {
  weak var clerk: Clerk?

  private(set) var currentDeviceToken: String?
  private var hydrationFailed = false
  private var rotationWaiters: [CheckedContinuation<Void, Never>]?

  var sessionTokenGenerations: [String: UInt64] = [:]
  var sessionTokenEpoch: UInt64 = 0
  var invalidatedSessionTokens: Set<String> = []

  private(set) var serverClock = ServerClock()
  private(set) var clientResponseGeneration: ClientResponseGeneration = .initial
  private var responseOrderingGate = ClientResponseOrderingGate()
  var lastServerDate: Date? {
    get { responseOrderingGate.lastAcceptedServerDate }
    set { responseOrderingGate.lastAcceptedServerDate = newValue }
  }

  init(clerk: Clerk) {
    self.clerk = clerk
  }

  var authoritativeClient: Client? {
    clerk?.client
  }

  private var store: ClerkIdentityStore? {
    clerk?.dependencies.identityStore
  }
}

extension ClerkIdentityController {
  func prepareForConfiguration() {
    currentDeviceToken = nil
    hydrationFailed = false
  }

  func hydrate() {
    guard let clerk, let store else { return }
    let identity: ClerkIdentitySnapshot?
    do {
      identity = try store.load()
    } catch {
      ClerkLogger.logError(error, message: "Failed to load the persisted Clerk identity")
      hydrationFailed = true
      return
    }
    hydrationFailed = false
    guard let identity else { return }
    currentDeviceToken = identity.deviceToken
    guard clerk.client == nil else { return }
    lastServerDate = identity.serverDate
    if identity.client != nil {
      clerk.setClientFromIdentityController(identity.client)
    }
  }

  func resetOrderingState() {
    responseOrderingGate.reset()
  }

  func recordServerDate(_ serverDate: Date, receivedAt: Date) {
    serverClock.record(serverDate: serverDate, receivedAt: receivedAt)
  }

  func resetServerClock() {
    serverClock = ServerClock()
  }

  func resetRuntimeIdentity() {
    guard let clerk else { return }
    currentDeviceToken = nil
    hydrationFailed = false
    lastServerDate = nil
    clerk.setClientFromIdentityController(nil)
  }

  func fenceClientResponses() {
    clientResponseGeneration = clientResponseGeneration.next()
    responseOrderingGate.resetSequence()
  }
}

extension ClerkIdentityController {
  @discardableResult
  func adoptStoredDeviceToken() -> Bool {
    // Another app changes the token only through a shared access group.
    guard let store, clerk?.dependencies.identityIsInAccessGroup == true || hydrationFailed else { return false }
    let identity: ClerkIdentitySnapshot?
    do {
      let storedToken = try store.deviceToken()
      guard storedToken != currentDeviceToken else {
        hydrationFailed = false
        return false
      }
      identity = try store.load()
    } catch {
      ClerkLogger.logError(error, message: "Failed to read the stored Clerk identity")
      return false
    }
    hydrationFailed = false
    prepareSessionTokensForIdentityChange(to: identity ?? .signedOut)
    apply(identity ?? .signedOut, fenceResponses: true, authFlowUpdate: .authoritativeIdentityChanged)
    return true
  }

  func waitForDeviceTokenRotation() async throws {
    guard rotationWaiters != nil, let runtime = clerk?.runtime else { return }
    while rotationWaiters != nil {
      await withCheckedContinuation { rotationWaiters?.append($0) }
    }
    guard clerk?.runtime === runtime, runtime.isCurrent else { throw CancellationError() }
  }

  func captureRequestIdentity(
    startupClientRefreshTakeoverID: UUID? = nil
  ) async throws -> ClerkIdentityRequestSnapshot {
    try await waitForDeviceTokenRotation()
    guard let clerk else { throw CancellationError() }
    adoptStoredDeviceToken()
    clerk.runtime.startupClientRefreshTakeover.beginIfNeeded(
      id: startupClientRefreshTakeoverID,
      deviceToken: currentDeviceToken
    )
    return ClerkIdentityRequestSnapshot(
      deviceToken: currentDeviceToken,
      clientID: clerk.client?.id,
      activeSessionID: clerk.session?.id,
      clientResponseGeneration: clientResponseGeneration,
      authFlowRegistrationId: AuthFlowRequestScope.ownerId
    )
  }
}

extension ClerkIdentityController {
  @discardableResult
  func adoptDeviceToken(_ deviceToken: String) throws -> DeviceTokenTransitionResult {
    adoptStoredDeviceToken()
    guard currentDeviceToken != deviceToken else { return .unchanged }
    try commit(
      ClerkIdentitySnapshot(state: .cleared, deviceToken: deviceToken, client: nil, serverDate: nil),
      fenceResponses: true
    )
    return .applied
  }

  func compareAndSetDeviceToken(_ deviceToken: String?, expected: String?) async throws -> Bool {
    try await waitForDeviceTokenRotation()
    adoptStoredDeviceToken()
    guard currentDeviceToken == expected else { return false }
    guard deviceToken != expected else { return true }
    let client = deviceToken == nil ? nil : clerk?.client
    try commit(
      ClerkIdentitySnapshot(
        state: client == nil ? .cleared : .present,
        deviceToken: deviceToken,
        client: client,
        serverDate: lastServerDate
      ).validated(),
      fenceResponses: true,
      preservingInvalidatedSessionTokens: invalidatedSessionTokens
    )
    return true
  }

  func clearDeviceToken() throws {
    adoptStoredDeviceToken()
    guard currentDeviceToken != nil else { return }
    try commit(.signedOut, fenceResponses: true)
  }

  func clearIdentity() throws {
    guard let clerk else { return }
    invalidateAllSessionTokens()
    fenceClientResponses()
    currentDeviceToken = nil
    lastServerDate = nil
    clerk.setClientFromIdentityController(nil)
    clerk.emitInternalStateChange(.localStorageDidClear)
    try store?.delete()
  }

  private func commit(
    _ identity: ClerkIdentitySnapshot,
    fenceResponses: Bool = false,
    preservingInvalidatedSessionTokens invalidatedSessionIds: Set<String> = [],
    authFlowUpdate: AuthFlowIdentityUpdate = .ordinary,
    persistedRotation: String? = nil
  ) throws {
    let alreadyPersisted = persistedRotation != nil && persistedRotation == identity.deviceToken
    if !alreadyPersisted {
      prepareSessionTokensForIdentityChange(to: identity)
    }
    let tokenChanged = identity.deviceToken != currentDeviceToken
    let reconciled = reconcilingSessionTokens(in: identity)
    var identity = reconciled.identity
    if !tokenChanged, let watermark = lastServerDate, identity.serverDate.map({ $0 < watermark }) ?? true {
      identity = ClerkIdentitySnapshot(
        state: identity.state,
        deviceToken: identity.deviceToken,
        client: identity.client,
        serverDate: watermark
      )
    }
    if let store, identity.deviceToken != nil || identity.client == nil {
      if tokenChanged, !alreadyPersisted {
        try store.saveDeviceToken(identity.deviceToken)
      }
      if endsSignedInSession(identity.client) {
        store.cacheClientNow(identity.client, serverDate: identity.serverDate, for: identity.deviceToken)
      } else {
        store.cacheClient(identity.client, serverDate: identity.serverDate, for: identity.deviceToken)
      }
    }
    invalidatedSessionTokens.subtract(reconciled.reusableSessionIds.subtracting(invalidatedSessionIds))
    apply(identity, fenceResponses: fenceResponses || tokenChanged, authFlowUpdate: authFlowUpdate)
  }

  private func endsSignedInSession(_ incoming: Client?) -> Bool {
    func signedInSessionIds(_ client: Client?) -> Set<String> {
      Set((client?.signedInSessions ?? []).map(\.id))
    }
    return !signedInSessionIds(clerk?.client).isSubset(of: signedInSessionIds(incoming))
  }

  private func apply(
    _ identity: ClerkIdentitySnapshot,
    fenceResponses: Bool,
    authFlowUpdate: AuthFlowIdentityUpdate = .ordinary
  ) {
    guard let clerk else { return }
    let tokenChanged = identity.deviceToken != currentDeviceToken
    currentDeviceToken = identity.deviceToken
    if fenceResponses {
      fenceClientResponses()
    }
    if tokenChanged || (identity.state == .cleared && identity.serverDate == nil) {
      lastServerDate = identity.serverDate
    } else {
      responseOrderingGate.advanceServerDateWatermark(to: identity.serverDate)
    }
    clerk.setClientFromIdentityController(identity.client, authFlowUpdate: authFlowUpdate)
    clerk.emitInternalStateChange(.identityDidChange)
  }
}

extension ClerkIdentityController {
  private func resolvedIdentity(for context: ClientSyncResponseContext, clerk: Clerk) throws -> ClerkIdentitySnapshot? {
    try context.resolvedIdentityPayload(
      currentDeviceToken: currentDeviceToken,
      currentClient: clerk.client,
      currentServerDate: lastServerDate
    )
  }

  #if os(macOS)
  private func finishDeviceTokenRotation() {
    if let waiters = rotationWaiters {
      rotationWaiters = nil
      waiters.forEach { $0.resume() }
    }
  }
  #endif

  func applyNetworkResponse(_ context: ClientSyncResponseContext) async throws {
    if let clerk, let store,
       let incoming = try? resolvedIdentity(for: context, clerk: clerk),
       endsSignedInSession(incoming.client)
    {
      let runtime = clerk.runtime
      await store.cacheWrites.waitForPendingWrites()
      guard clerk.runtime === runtime, runtime.isCurrent else { throw CancellationError() }
    }
    try await waitForDeviceTokenRotation()
    guard let clerk else { throw CancellationError() }
    adoptStoredDeviceToken()

    guard var identity = try resolvedIdentity(for: context, clerk: clerk), responseCanBeAccepted(
      identity.client,
      responseSequence: context.responseSequence,
      serverDate: context.serverDate,
      clientResponseGeneration: context.clientResponseGeneration
    ) else {
      resolveRejectedResponseAuthFlow(context.completedAuthFlow, ownerId: context.authFlowRegistrationId)
      return
    }

    var persistedRotation: String?
    #if os(macOS)
    defer { finishDeviceTokenRotation() }
    if case .absent = context.update, let token = identity.deviceToken,
       currentDeviceToken != nil, currentDeviceToken != token, clerk.client != nil,
       !hydrationFailed, !clerk.dependencies.identityIsInAccessGroup,
       let store, store.keychain.supportsBackgroundSets
    {
      let runtime = clerk.runtime
      let generation = clientResponseGeneration
      rotationWaiters = []
      prepareSessionTokensForIdentityChange(to: identity)
      try await store.cacheWrites.writeAndWait {
        try store.saveDeviceToken(token)
      }
      guard clerk.runtime === runtime, runtime.isCurrent, generation == clientResponseGeneration,
            let current = try resolvedIdentity(for: context, clerk: clerk)
      else { throw CancellationError() }
      identity = current
      persistedRotation = token
    }
    #endif
    let update = authFlowUpdate(for: context.completedAuthFlow, ownerId: context.authFlowRegistrationId)
    try commit(identity, authFlowUpdate: update, persistedRotation: persistedRotation)
    responseOrderingGate.record(sequence: context.responseSequence)
    emitAcceptedAuthCompletion(context.completedAuthFlow, clerk: clerk)
  }

  func applyResponseClient(
    _ incoming: Client?,
    responseSequence: Int? = nil,
    serverDate: Date? = nil,
    clientResponseGeneration: ClientResponseGeneration? = nil,
    completedAuthFlow: TransferFlowResult? = nil,
    completedAuthFlowOwnerId: UUID? = nil
  ) {
    guard responseCanBeAccepted(
      incoming,
      responseSequence: responseSequence,
      serverDate: serverDate,
      clientResponseGeneration: clientResponseGeneration
    ) else {
      resolveSupersededAuthFlowCompletion(completedAuthFlow, ownerId: completedAuthFlowOwnerId)
      return
    }

    responseOrderingGate.advanceServerDateWatermark(to: serverDate)
    let identity = ClerkIdentitySnapshot(
      state: incoming == nil ? .cleared : .present,
      deviceToken: currentDeviceToken,
      client: incoming,
      serverDate: lastServerDate
    )
    do {
      try commit(identity, authFlowUpdate: authFlowUpdate(for: completedAuthFlow, ownerId: completedAuthFlowOwnerId))
    } catch {
      ClerkLogger.logError(error, message: "Failed to apply the Clerk client")
    }
    responseOrderingGate.record(sequence: responseSequence)
  }

  private func responseCanBeAccepted(
    _ incoming: Client?,
    responseSequence: Int?,
    serverDate: Date?,
    clientResponseGeneration: ClientResponseGeneration?
  ) -> Bool {
    if let clientResponseGeneration, clientResponseGeneration != self.clientResponseGeneration {
      ClerkLogger.debug(
        "Ignoring client response from stale device token generation. Current generation: \(self.clientResponseGeneration), incoming generation: \(clientResponseGeneration)"
      )
      return false
    }

    guard responseOrderingGate.accepts(
      sequence: responseSequence,
      serverDate: serverDate,
      incomingUpdatedAt: incoming?.updatedAt,
      currentUpdatedAt: clerk?.client?.updatedAt
    ) else {
      ClerkLogger.debug(
        "Ignoring stale client response. Current sequence: \(String(describing: responseOrderingGate.lastAcceptedSequence)), incoming sequence: \(String(describing: responseSequence))"
      )
      return false
    }
    return true
  }
}
