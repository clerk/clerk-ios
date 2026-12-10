//
//  Clerk+Reverify.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

extension Clerk {
  /// Asks the user to verify their identity again at the level `reverification` asks for.
  ///
  /// It presents Clerk's reverification sheet over whatever your app shows, including other
  /// sheets, and returns once the user verifies. Your app doesn't need to set anything up for the
  /// sheet. It always shows the sheet, even when the user verified recently; to skip it then,
  /// check ``Clerk/has(reverification:)`` first.
  ///
  /// When the user resets their password in the sheet, the result's
  /// ``ReverificationResult/passwordReset`` holds the new password. Clerk has already saved it, so
  /// your app doesn't need to send a password change afterwards.
  ///
  /// Other calls can share the sheet, so cancelling the calling task doesn't close a sheet that's
  /// up. The call waits for that sheet to close, then throws ``ReverificationCancelledError`` if
  /// the user closed the sheet this call asked for without verifying or the session changed, or
  /// `CancellationError` otherwise.
  ///
  /// ```swift
  /// try await clerk.reverify(.strict)
  /// try await deleteAccount()
  /// ```
  ///
  /// - Returns: What happened in the sheet.
  /// - Throws: ``ReverificationCancelledError`` when the user closes the sheet or the session
  ///   changes before they verify, or an error when no one is signed in or `reverification` is a
  ///   custom requirement whose level or age Clerk doesn't support.
  @discardableResult
  public func reverify(_ reverification: ReverificationConfig) async throws -> ReverificationResult {
    try await Reverifier(clerk: self)(reverification)
  }

  /// Runs `operation`, and when it throws an error that asks for reverification, asks the user
  /// to verify and runs `operation` once more.
  ///
  /// An error asks for reverification when ``ReverificationRequiredError/init(_:)`` recognizes
  /// it: a ``ReverificationRequiredError`` your code throws, the error your backend returns
  /// through Clerk's backend SDKs, or Clerk's `session_reverification_required` API error. The
  /// sheet is presented over whatever your app shows, including other sheets. When the error
  /// names no requirement, or one Clerk can't read, the sheet asks for a second factor.
  ///
  /// Other calls can share the sheet, so cancelling the calling task doesn't close a sheet that's
  /// up. The call waits for that sheet to close, then throws ``ReverificationCancelledError`` if
  /// the user closed the sheet this call asked for without verifying or the session changed, or
  /// `CancellationError` otherwise. It doesn't run `operation` again.
  ///
  /// ```swift
  /// do {
  ///   try await clerk.reverify {
  ///     try await api.transferFunds()
  ///   }
  /// } catch is ReverificationCancelledError {
  ///   // The user closed the sheet.
  /// }
  /// ```
  ///
  /// - Throws: ``ReverificationCancelledError`` when the user closes the sheet or the session
  ///   changes before `operation` runs again, an error when reverification is needed and no one
  ///   is signed in, an error when `operation` throws a ``ReverificationRequiredError`` with a
  ///   custom requirement whose level or age Clerk doesn't support, or the error `operation`
  ///   throws.
  @discardableResult
  public func reverify<T>(_ operation: @MainActor () async throws -> T) async throws -> T {
    try await Reverifier(clerk: self)(operation)
  }

  /// Runs `operation`, and when it throws an error that asks for reverification, asks the user
  /// to verify and runs `operation` once more, passing it what happened in the sheet.
  ///
  /// It works like ``Clerk/reverify(_:)``, and also tells `operation` when the user reset their
  /// password in the sheet. The first run gets `nil`. The second run gets the sheet's result. Clerk
  /// has already saved a password the user reset, so a password change can reload the user
  /// instead of sending it again.
  ///
  /// ```swift
  /// try await clerk.reverifyPassingResult { result in
  ///   if result?.passwordReset != nil {
  ///     try await user.reload()
  ///   } else {
  ///     try await user.updatePassword(.init(currentPassword: form.currentPassword, newPassword: form.newPassword))
  ///   }
  /// }
  /// ```
  ///
  /// - Throws: The errors ``Clerk/reverify(_:)`` throws when it runs an operation.
  @discardableResult
  public func reverifyPassingResult<T>(_ operation: @MainActor (ReverificationResult?) async throws -> T) async throws -> T {
    try await Reverifier(clerk: self)(operation)
  }
}

/// The error ``Clerk/reverify(_:)`` throws when the user closes the reverification sheet before verifying.
public struct ReverificationCancelledError: Error, Equatable, Sendable {
  public init() {}
}

@MainActor
struct Reverifier {
  private let presentSheet: @MainActor (SessionVerification.Level, ReverificationResult.PasswordReset?) async throws -> ReverificationResult
  private let startingIdentity: @MainActor () -> ClerkSignedInIdentity?
  private let currentIdentity: @MainActor () -> ClerkSignedInIdentity?
  private var callerPasswordReset: ReverificationResult.PasswordReset?

  init(
    startingIdentity: (@MainActor () -> ClerkSignedInIdentity?)? = nil,
    currentIdentity: @escaping @MainActor () -> ClerkSignedInIdentity? = { nil },
    present: @escaping @MainActor (SessionVerification.Level) async throws -> ReverificationResult
  ) {
    self.init(startingIdentity: startingIdentity, currentIdentity: currentIdentity) { level, _ in
      try await present(level)
    }
  }

  private init(
    startingIdentity: (@MainActor () -> ClerkSignedInIdentity?)?,
    currentIdentity: @escaping @MainActor () -> ClerkSignedInIdentity?,
    presentSheet: @escaping @MainActor (SessionVerification.Level, ReverificationResult.PasswordReset?) async throws -> ReverificationResult
  ) {
    self.startingIdentity = startingIdentity ?? currentIdentity
    self.currentIdentity = currentIdentity
    self.presentSheet = presentSheet
  }

  init(clerk: Clerk, presenter: ReverificationPresenter = .shared) {
    self.init(
      startingIdentity: { clerk.signedInIdentity(adoptingStoredDeviceToken: false) },
      currentIdentity: { clerk.signedInIdentity(adoptingStoredDeviceToken: true) },
      presentSheet: { level, callerPasswordReset in
        guard clerk.session != nil else {
          throw ClerkClientError(message: "You need to be signed in to verify your identity.", localizationBundle: .module)
        }
        return try await presenter.present(
          level: level,
          clerk: clerk,
          callerPasswordReset: callerPasswordReset
        )
      }
    )
  }

  func resettingPassword(to callerPasswordReset: ReverificationResult.PasswordReset) -> Reverifier {
    var reverifier = self
    reverifier.callerPasswordReset = callerPasswordReset
    return reverifier
  }

  private func present(_ level: SessionVerification.Level) async throws -> ReverificationResult {
    try await presentSheet(level, callerPasswordReset)
  }

  func callAsFunction(_ reverification: ReverificationConfig) async throws -> ReverificationResult {
    let identity = currentIdentity()
    guard let requirement = reverification.requirement else {
      throw ReverificationUnsupportedRequirementError()
    }
    let result = try await present(requirement.level)
    try Task.checkCancellation()
    try ensureIdentity(is: identity)
    return result
  }

  func callAsFunction<T>(_ operation: @MainActor () async throws -> T) async throws -> T {
    try await self { _ in try await operation() }
  }

  func callAsFunction<T>(_ operation: @MainActor (ReverificationResult?) async throws -> T) async throws -> T {
    let identity = startingIdentity()
    do {
      return try await operation(nil)
    } catch {
      guard let required = ReverificationRequiredError(error) else { throw error }
      try ensureIdentity(is: identity)
      let result = try await present(Self.level(for: required))
      try Task.checkCancellation()
      try ensureIdentity(is: identity)
      return try await operation(result)
    }
  }

  private static func level(for required: ReverificationRequiredError) throws -> SessionVerification.Level {
    guard let reverification = required.reverification else { return .secondFactor }
    guard let requirement = reverification.requirement else {
      throw ReverificationUnsupportedRequirementError()
    }
    return requirement.level
  }

  private func ensureIdentity(is identity: ClerkSignedInIdentity?) throws {
    guard currentIdentity() == identity else {
      throw ReverificationCancelledError()
    }
  }
}

@MainActor
protocol ReverificationSheetDisplay {
  func show(
    _ request: ReverificationRequest,
    clerk: Clerk,
    onDismiss: @escaping @MainActor () -> Void
  ) async -> Bool
}

@MainActor
final class ReverificationPresenter {
  static let shared = ReverificationPresenter(display: PlatformReverificationSheetDisplay())

  private let display: any ReverificationSheetDisplay
  private var active: ReverificationRequest?

  init(display: any ReverificationSheetDisplay) {
    self.display = display
  }

  @discardableResult
  func present(
    level: SessionVerification.Level,
    clerk: Clerk,
    identity: ClerkSignedInIdentity? = nil,
    callerPasswordReset: ReverificationResult.PasswordReset? = nil
  ) async throws -> ReverificationResult {
    let requestedIdentity = identity
    let startingIdentity = clerk.signedInIdentity(adoptingStoredDeviceToken: false)
    var identity = requestedIdentity ?? startingIdentity
    while true {
      while let active, active.level != level || active.identity != identity {
        _ = try? await active.wait()
        identity = try requestedIdentity ?? Self.identityAfterWaiting(startingAs: startingIdentity, clerk: clerk)
      }
      try Task.checkCancellation()

      guard let active else { break }
      do {
        return try await active.wait()
      } catch is CancellationError where !Task.isCancelled {
        identity = try requestedIdentity ?? Self.identityAfterWaiting(startingAs: startingIdentity, clerk: clerk)
        continue
      }
    }

    let request = ReverificationRequest(
      level: level,
      identity: identity,
      callerPasswordReset: callerPasswordReset
    )
    active = request
    let isShown = await display.show(request, clerk: clerk) { [weak self] in
      self?.didDismiss(request)
    }
    guard isShown else {
      if active === request {
        active = nil
      }
      if Task.isCancelled {
        request.finish(throwing: CancellationError())
        throw CancellationError()
      }
      let error = ReverificationNotPresentedError()
      ClerkLogger.error("Failed to present reverification", error: error)
      request.finish(throwing: error)
      throw error
    }

    return try await request.wait()
  }

  private static func identityAfterWaiting(
    startingAs startingIdentity: ClerkSignedInIdentity,
    clerk: Clerk
  ) throws -> ClerkSignedInIdentity {
    let identity = clerk.signedInIdentity(adoptingStoredDeviceToken: false)
    guard identity.sessionId == startingIdentity.sessionId else {
      throw ReverificationCancelledError()
    }
    return identity
  }

  private func didDismiss(_ request: ReverificationRequest) {
    if active === request {
      active = nil
    }
    request.finish()
  }
}

@MainActor
final class ReverificationRequest {
  let level: SessionVerification.Level
  let identity: ClerkSignedInIdentity?
  let callerPasswordReset: ReverificationResult.PasswordReset?
  private var continuations: [CheckedContinuation<ReverificationResult, Error>] = []
  private var outcome: Result<ReverificationResult, Error>?
  private var completion: ReverificationResult?
  private var isClosing = false

  var didComplete: Bool {
    completion != nil
  }

  init(
    level: SessionVerification.Level,
    identity: ClerkSignedInIdentity? = nil,
    callerPasswordReset: ReverificationResult.PasswordReset? = nil
  ) {
    self.level = level
    self.identity = identity
    self.callerPasswordReset = callerPasswordReset
  }

  @discardableResult
  func wait() async throws -> ReverificationResult {
    if let outcome {
      return try outcome.get()
    }
    return try await withCheckedThrowingContinuation { continuations.append($0) }
  }

  func markComplete(verifiedSessionId: String?, result: ReverificationResult = ReverificationResult()) {
    guard !isClosing, isFor(sessionId: verifiedSessionId) else { return }
    completion = result
  }

  func callerPasswordReset(forSheetOn sessionId: String?) -> ReverificationResult.PasswordReset? {
    isFor(sessionId: sessionId) ? callerPasswordReset : nil
  }

  private func isFor(sessionId: String?) -> Bool {
    identity == nil || identity?.sessionId == sessionId
  }

  func beginClosing() {
    isClosing = true
  }

  func finish() {
    resume(with: completion.map { .success($0) } ?? .failure(ReverificationCancelledError()))
  }

  func finish(throwing error: Error) {
    resume(with: .failure(error))
  }

  private func resume(with outcome: Result<ReverificationResult, Error>) {
    guard self.outcome == nil else { return }
    self.outcome = outcome
    let waiting = continuations
    continuations = []
    waiting.forEach { $0.resume(with: outcome) }
  }
}

struct ReverificationUnsupportedRequirementError: LocalizedError {
  var errorDescription: String? {
    "Clerk can't reverify with this requirement because its level or age isn't one Clerk supports."
  }
}

@MainActor
final class OneTimeAction<Value> {
  private var action: ((Value) -> Void)?

  init(_ action: @escaping (Value) -> Void) {
    self.action = action
  }

  func callAsFunction(_ value: Value) {
    let action = action
    self.action = nil
    action?(value)
  }
}

struct ReverificationNotPresentedError: LocalizedError {
  var errorDescription: String? {
    "Clerk couldn't present reverification because the app shows no window it can present over."
  }
}

struct PresentedReverificationView: View {
  let clerk: Clerk
  let request: ReverificationRequest
  let dismiss: @MainActor () -> Void

  var body: some View {
    ReverificationView(
      level: request.level,
      callerPasswordReset: request.callerPasswordReset(forSheetOn: clerk.session?.id)
    ) { verifiedSessionId, result in
      request.markComplete(verifiedSessionId: verifiedSessionId, result: result)
    }
    .environment(clerk)
    .environment(\.presentedSheetDismiss) {
      request.beginClosing()
      dismiss()
    }
    .presentedAppearance(.shared)
  }
}

#endif
