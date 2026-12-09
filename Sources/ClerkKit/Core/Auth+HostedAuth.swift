//
//  Auth+HostedAuth.swift
//  Clerk
//

import Foundation

#if !os(tvOS) && !os(watchOS)

typealias HostedAuthWebAuthentication = @MainActor @Sendable (
  _ url: URL,
  _ callbackUrlScheme: String,
  _ prefersEphemeralWebBrowserSession: Bool
) async throws -> URL

extension Auth {
  private struct HostedAuthAttempt {
    enum Phase {
      case creating
      case awaitingCallback
      case redeeming
    }

    let id: UUID
    let task: Task<Session, any Error>
    var phase = Phase.creating
  }

  @MainActor private static var activeHostedAuth: HostedAuthAttempt?

  /// Opens Clerk's hosted authentication flow and activates the created session.
  ///
  /// Completion is observable through the returned ``Session`` and ``AuthEvent/sessionChanged(oldValue:newValue:)``
  /// events; hosted authentication does not emit ``AuthEvent/signInCompleted(signIn:)`` or
  /// ``AuthEvent/signUpCompleted(signUp:)`` events.
  ///
  /// Only custom-scheme callback URLs are supported; `http`, `https`, and universal-link
  /// callback URLs are rejected.
  ///
  /// - Parameters:
  ///   - mode: The Account Portal screen to open. When omitted, Account Portal opens sign-in.
  ///   - redirectUrl: A custom-scheme callback URL. Defaults to Clerk's configured redirect URL,
  ///     which is `{bundleIdentifier}://callback` unless overridden. The web authentication session
  ///     delivers the callback directly, so the scheme does not need to be registered in the
  ///     app's `Info.plist` for this flow.
  ///   - prefersEphemeralWebBrowserSession: Whether to use an ephemeral browser session. Defaults to `false`.
  /// - Returns: The session created and activated by hosted authentication.
  /// - Throws: An error if hosted authentication cannot be completed or the callback is invalid.
  ///   If another browser sign-in opens its browser while this one's is open, or hosted authentication
  ///   starts again while this one's browser is open, this one closes its browser and throws
  ///   `CancellationError`. Starting hosted authentication again while this call prepares its browser or
  ///   completes the sign-in throws an error instead.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  public func startHostedAuth(
    mode: HostedAuthMode? = nil,
    redirectUrl: String? = nil,
    prefersEphemeralWebBrowserSession: Bool = false
  ) async throws -> Session {
    try await performHostedAuth(
      mode: mode,
      redirectUrl: redirectUrl,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession,
      webAuthentication: Self.startHostedAuthWebAuthentication
    )
  }

  @discardableResult
  func performHostedAuth(
    mode: HostedAuthMode?,
    redirectUrl: String?,
    prefersEphemeralWebBrowserSession: Bool,
    webAuthentication: @escaping HostedAuthWebAuthentication
  ) async throws -> Session {
    try Task.checkCancellation()
    let redirect = try HostedAuthRedirect(redirectUrl ?? Clerk.shared.options.redirectConfig.redirectUrl)
    let state = try HostedAuthState.generate()
    let pkce = try PKCE.generatePair()

    if let earlierAttempt = Self.activeHostedAuth {
      guard earlierAttempt.phase == .awaitingCallback else {
        throw ClerkClientError(message: "A hosted authentication session is already in progress.", localizationBundle: .module)
      }
      earlierAttempt.task.cancel()
    }

    let attemptId = UUID()
    let task = Task {
      defer { Self.finishHostedAuth(attemptId) }
      return try await runHostedAuth(
        attemptId: attemptId,
        mode: mode,
        redirect: redirect,
        state: state,
        pkce: pkce,
        prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession,
        webAuthentication: webAuthentication
      )
    }
    Self.activeHostedAuth = HostedAuthAttempt(id: attemptId, task: task)

    return try await withTaskCancellationHandler {
      try await task.value
    } onCancel: {
      task.cancel()
    }
  }

  private static func advanceHostedAuth(_ attemptId: UUID, to phase: HostedAuthAttempt.Phase) throws {
    guard activeHostedAuth?.id == attemptId else {
      throw CancellationError()
    }
    activeHostedAuth?.phase = phase
  }

  private static func finishHostedAuth(_ attemptId: UUID) {
    guard activeHostedAuth?.id == attemptId else { return }
    activeHostedAuth = nil
  }

  static func cancelHostedAuthForReconfiguration() {
    activeHostedAuth?.task.cancel()
    activeHostedAuth = nil
  }

  private func runHostedAuth(
    attemptId: UUID,
    mode: HostedAuthMode?,
    redirect: HostedAuthRedirect,
    state: String,
    pkce: PKCE.Pair,
    prefersEphemeralWebBrowserSession: Bool,
    webAuthentication: HostedAuthWebAuthentication
  ) async throws -> Session {
    let clerk = Clerk.shared
    let runtime = clerk.runtimeScope
    let authFlowOwnerId = AuthFlowRequestScope.ownerId

    let createParams = HostedAuthCreateParams(
      redirectUrl: redirect.rawValue,
      codeChallenge: pkce.challenge,
      state: state,
      mode: mode
    )
    let hostedAuth: HostedAuthResource
    do {
      hostedAuth = try await transport.send(HostedAuthAPI.create(params: createParams)).value.response
    } catch let error as ClerkAPIError where error.code == "signed_out" {
      // Reconcile an abandoned handoff before retrying once with the same request inputs.
      try await clerk.refreshClient(skipClientId: true)
      hostedAuth = try await transport.send(HostedAuthAPI.create(params: createParams)).value.response
    }
    let hostedAuthUrl = try hostedAuth.authenticationUrl()

    try Task.checkCancellation()
    try runtime.validateStableRuntime()
    let browserStartClientResponseGeneration = clerk.clientResponseGeneration
    try Self.advanceHostedAuth(attemptId, to: .awaitingCallback)
    let callbackUrl = try await webAuthentication(
      hostedAuthUrl,
      redirect.callbackUrlScheme,
      prefersEphemeralWebBrowserSession
    )
    let callback = try HostedAuthCallback(url: callbackUrl, redirect: redirect, state: state)

    // A reconfiguration while the browser was open invalidates this flow; fail
    // before the redeem request consumes the single-use rotating token nonce.
    try Task.checkCancellation()
    try runtime.validateStableRuntime()
    guard clerk.clientResponseGeneration == browserStartClientResponseGeneration else {
      throw ClerkClientError(message: "Hosted auth completion could not update the current client.", localizationBundle: .module)
    }
    try Self.advanceHostedAuth(attemptId, to: .redeeming)

    let response = try await transport.send(HostedAuthAPI.redeem(params: HostedAuthRedeemParams(
      rotatingTokenNonce: callback.rotatingTokenNonce,
      codeVerifier: pkce.verifier
    )))
    let redeemedClient = response.value.response
    guard let clientSyncContext = response.deferredClientSyncMetadata?.context(client: redeemedClient) else {
      throw ClerkClientError(
        message: "Hosted auth completion response was missing identity synchronization metadata.",
        localizationBundle: .module
      )
    }
    try Task.checkCancellation()
    try runtime.validateStableRuntime()

    if clientSyncContext.update == .explicitClear {
      try await clerk.identityController.applyNetworkResponse(clientSyncContext)
      throw ClerkClientError(message: "Hosted auth completion could not update the current client.", localizationBundle: .module)
    }

    guard
      let returnedClient = redeemedClient,
      returnedClient.sessions.contains(where: { $0.id == callback.createdSessionId })
    else {
      throw ClerkClientError(message: "Hosted auth completion did not include the created session.", localizationBundle: .module)
    }

    guard
      clientSyncContext.clientResponseGeneration
        == browserStartClientResponseGeneration
    else {
      throw ClerkClientError(message: "Hosted auth completion could not update the current client.", localizationBundle: .module)
    }

    let authFlowActivation = clerk.beginAuthSessionActivation(
      sessionId: callback.createdSessionId,
      ownerId: authFlowOwnerId
    )
    defer {
      if let authFlowActivation {
        clerk.authSessionActivationDidFinish(
          activation: authFlowActivation
        )
      }
    }

    try await clerk.identityController.applyNetworkResponse(clientSyncContext)
    guard clerk.client?.sessions.contains(where: { $0.id == callback.createdSessionId }) == true else {
      throw ClerkClientError(message: "Hosted auth completion could not update the current client.", localizationBundle: .module)
    }

    try await activateSession(sessionId: callback.createdSessionId)
    guard
      clerk.client?.lastActiveSessionId == callback.createdSessionId,
      let activeSession = clerk.client?.sessions.first(where: { $0.id == callback.createdSessionId })
    else {
      throw ClerkClientError(message: "Hosted auth completion could not activate the created session.", localizationBundle: .module)
    }
    return activeSession
  }

  @available(iOSApplicationExtension, unavailable)
  private static func startHostedAuthWebAuthentication(
    url: URL,
    callbackUrlScheme: String,
    prefersEphemeralWebBrowserSession: Bool
  ) async throws -> URL {
    let authSession = WebAuthentication(
      url: url,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession,
      callbackURLScheme: callbackUrlScheme
    )
    return try await authSession.start()
  }
}

#endif
