//
//  Auth.swift
//  Clerk
//

// swiftlint:disable file_length

import AuthenticationServices
import Foundation

/// The main entry point for all authentication operations in the Clerk SDK.
///
/// Access this via `clerk.auth` to perform sign in, sign up, and session management operations.
/// This is a lightweight facade that namespaces auth-related methods - it holds no state itself.
@MainActor
public struct Auth {
  private let magicLinkStore: MagicLinkStore
  let transport: any APITransport
  private let biometricCredentials: BiometricCredentials
  private let eventEmitter: EventEmitter<AuthEvent>
  private let urlHandlingCoordinator: URLHandlingCoordinator

  init(
    magicLinkStore: MagicLinkStore,
    transport: any APITransport,
    biometricCredentials: BiometricCredentials,
    eventEmitter: EventEmitter<AuthEvent>,
    urlHandlingCoordinator: URLHandlingCoordinator
  ) {
    self.magicLinkStore = magicLinkStore
    self.transport = transport
    self.biometricCredentials = biometricCredentials
    self.eventEmitter = eventEmitter
    self.urlHandlingCoordinator = urlHandlingCoordinator
  }

  /// The current sign-in attempt, if any.
  ///
  /// This mirrors the in-progress `SignIn` stored on the current client.
  /// Useful for continuing identifier-first flows or multi-step verifications.
  ///
  /// ```swift
  /// if let signIn = clerk.auth.currentSignIn {
  ///   // Continue the flow with the existing SignIn instance
  ///   _ = try await signIn.sendEmailCode()
  /// }
  /// ```
  public var currentSignIn: SignIn? {
    Clerk.shared.client?.signIn
  }

  /// The current sign-up attempt, if any.
  ///
  /// This mirrors the in-progress `SignUp` stored on the current client.
  ///
  /// ```swift
  /// if let signUp = clerk.auth.currentSignUp {
  ///   // Continue the flow with the existing SignUp instance
  ///   _ = try await signUp.sendEmailCode()
  /// }
  /// ```
  public var currentSignUp: SignUp? {
    Clerk.shared.client?.signUp
  }

  /// The sessions on the current client.
  public var sessions: [Session] {
    Clerk.shared.client?.sessions ?? []
  }

  // MARK: - Sign In Entry Points

  /// Creates a new sign-in attempt with the provided identifier.
  ///
  /// The identifier can be an email address, phone number, or username.
  /// Returns a `SignIn` object to determine the next step in the authentication flow.
  ///
  /// - Parameter identifier: The user's email address, phone number, or username.
  /// - Returns: A `SignIn` object representing the sign-in attempt.
  /// - Throws: An error if the sign-in creation fails.
  @discardableResult
  public func signIn(_ identifier: String) async throws -> SignIn {
    try await transport.send(SignInAPI.create(params: .init(identifier: identifier))).value.response
  }

  /// Signs in with an identifier and password.
  ///
  /// - Parameters:
  ///   - identifier: The user's email address, phone number, or username.
  ///   - password: The user's password.
  /// - Returns: A `SignIn` object representing the sign-in attempt.
  /// - Throws: An error if the sign-in fails.
  @discardableResult
  public func signInWithPassword(identifier: String, password: String) async throws -> SignIn {
    try await transport.send(SignInAPI.create(params: .init(identifier: identifier, password: password))).value.response
  }

  /// Signs in with OTP (One-Time Password) using an email address.
  ///
  /// This method creates a sign-in attempt and automatically sends a verification code to the email address.
  ///
  /// - Parameter emailAddress: The user's email address.
  /// - Returns: A `SignIn` object with the first factor verification prepared.
  /// - Throws: An error if the sign-in creation or code sending fails.
  @discardableResult
  public func signInWithEmailCode(emailAddress: String) async throws -> SignIn {
    try await transport.send(SignInAPI.create(params: .init(identifier: emailAddress, strategy: .emailCode))).value.response
  }

  /// Starts a native magic-link sign-in flow for an email address.
  ///
  /// This creates an identifier-first sign-in attempt, prepares the `email_link` first factor,
  /// and stores the PKCE verifier locally so the callback can be completed inside the app.
  ///
  /// - Parameter emailAddress: The user's email address.
  /// - Returns: A `SignIn` object with the email-link verification prepared.
  /// - Throws: An error if the email address is invalid or email-link preparation fails.
  @discardableResult
  public func signInWithEmailLink(emailAddress: String) async throws -> SignIn {
    let identifier = emailAddress.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !identifier.isEmpty else {
      throw ClerkClientError(message: "Email address is required.", localizationBundle: .module)
    }

    let signIn = try await transport.send(SignInAPI.create(params: .init(identifier: identifier))).value.response
    return try await signIn.sendEmailLink()
  }

  /// Signs in with OTP (One-Time Password) using a phone number.
  ///
  /// This method creates a sign-in attempt and automatically sends a verification code to the phone number.
  ///
  /// - Parameter phoneNumber: The user's phone number in E.164 format.
  /// - Returns: A `SignIn` object with the first factor verification prepared.
  /// - Throws: An error if the sign-in creation or code sending fails.
  @discardableResult
  public func signInWithPhoneCode(phoneNumber: String) async throws -> SignIn {
    try await transport.send(SignInAPI.create(params: .init(identifier: phoneNumber, strategy: .phoneCode))).value.response
  }

  #if !os(tvOS) && !os(watchOS)
  /// Signs in with OAuth using the specified provider.
  ///
  /// - Parameters:
  ///   - provider: The OAuth provider to use (e.g., `.google`, `.apple`).
  ///   - prefersEphemeralWebBrowserSession: Whether to use an ephemeral web browser session (default is `false`).
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the flow returns `.signIn` and skips sign-up creation.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  ///   If preparing returns a status this SDK version doesn't recognize, the redirect starts only when creating
  ///   the sign-in returned a redirect URL, and the result can be a `SignIn` with an ``SignIn/Status/unknown(_:)`` status.
  /// - Throws: An error if the OAuth flow fails.
  ///   If another browser sign-in opens its browser while this one's is open, this one closes its browser
  ///   and throws `CancellationError`.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  public func signInWithOAuth(
    provider: OAuthProvider,
    prefersEphemeralWebBrowserSession: Bool = false,
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    try await signInWithOAuth(
      provider: provider,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata,
      webAuthentication: SignIn.startOAuthWebAuthentication
    )
  }

  func signInWithOAuth(
    provider: OAuthProvider,
    prefersEphemeralWebBrowserSession: Bool,
    transferable: Bool,
    unsafeMetadata: JSON?,
    webAuthentication: OAuthWebAuthentication
  ) async throws -> TransferFlowResult {
    let signIn = try await transport.send(SignInAPI.create(params: .init(
      strategy: .oauth(provider),
      redirectUrl: Clerk.shared.options.redirectConfig.redirectUrl
    ))).value.response
    return try await signIn.authenticateWithOAuth(
      provider: provider,
      createHandOffUrl: signIn.oauthHandOffUrl,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata,
      webAuthentication: webAuthentication
    )
  }
  #endif

  #if canImport(AuthenticationServices)
  /// Signs in with an ID token from a provider (e.g., Sign in with Apple).
  ///
  /// - Parameters:
  ///   - idToken: The ID token from the provider.
  ///   - provider: The ID token provider (e.g., `.apple`).
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the flow returns `.signIn` and skips sign-up creation.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if the authentication fails.
  @discardableResult
  public func signInWithIdToken(
    _ idToken: String,
    provider: IDTokenProvider,
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let signIn = try await createSignInWithIdToken(idToken, provider: provider)
    let result = try await signIn.handleTransferFlow(
      transferable: transferable,
      unsafeMetadata: unsafeMetadata
    )
    if case .signIn(let signIn) = result, let error = signIn.firstFactorVerification?.error {
      throw error
    }
    return result
  }

  func createSignInWithIdToken(
    _ idToken: String,
    provider: IDTokenProvider
  ) async throws -> SignIn {
    try await transport.send(SignInAPI.create(params: .init(strategy: .idToken(provider), token: idToken))).value.response
  }
  #endif

  #if canImport(AuthenticationServices)
  /// Signs in with Apple using Sign in with Apple.
  ///
  /// This method handles the entire Sign in with Apple flow, including:
  /// - Requesting Apple ID credentials
  /// - Extracting the ID token
  /// - Automatically routing to sign-in or sign-up via the transfer flow
  ///
  /// The default flow starts with sign-up so the user's name, which Apple provides only on the first
  /// authorization, can be preserved. If a restricted or waitlist instance rejects sign-up, the method
  /// retries as a sign-in so existing users can still authenticate without changing their integration.
  ///
  /// - Parameters:
  ///   - requestedScopes: The scopes to request from Apple (defaults to `[.email, .fullName]`).
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the method skips sign-up and starts with sign-in.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if the authentication fails.
  @available(iOSApplicationExtension, unavailable)
  @available(tvOSApplicationExtension, unavailable)
  @discardableResult
  public func signInWithApple(
    requestedScopes: [ASAuthorization.Scope] = [.email, .fullName],
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let environment = Clerk.shared.environment
    let credential = try await Self.appleCredential(
      requestedScopes,
      environment: environment
    )
    return try await completeAppleSignIn(
      idToken: credential.tokenString,
      firstName: credential.fullName?.givenName,
      lastName: credential.fullName?.familyName,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata
    )
  }
  #endif

  #if canImport(AuthenticationServices) && !os(watchOS) && !os(tvOS)
  /// Creates a passkey sign-in attempt.
  ///
  /// Use this when you need to control how an existing passkey sign-in attempt is
  /// authenticated, such as trying a modal request before falling back to
  /// AutoFill-assisted passkey suggestions.
  ///
  /// - Returns: A `SignIn` object representing the passkey sign-in attempt.
  /// - Throws: An error if the passkey sign-in attempt cannot be created.
  @discardableResult
  public func createPasskeySignIn() async throws -> SignIn {
    try await transport.send(SignInAPI.create(params: .init(strategy: .passkey))).value.response
  }

  /// Signs in with a passkey.
  ///
  /// This is a one-shot convenience method that creates a passkey sign-in
  /// attempt and authenticates it immediately.
  ///
  /// - Returns: A `SignIn` object representing the sign-in attempt.
  ///   If preparing returns a status this SDK version doesn't recognize, the passkey request doesn't start and
  ///   the result is a `SignIn` with an ``SignIn/Status/unknown(_:)`` status.
  /// - Throws: An error if the passkey sign-in fails.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  public func signInWithPasskey() async throws -> SignIn {
    let signIn = try await createPasskeySignIn()
    return try await signIn.authenticateWithPasskey()
  }
  #endif

  /// Signs in with a locally enrolled biometric credential.
  ///
  /// The biometric-credential domain owns local credential selection, key access, challenge signing,
  /// and stale local credential cleanup.
  ///
  /// - Parameters:
  ///   - id: The biometric credential ID to use. When omitted, the available local credential is used.
  ///   - identifierHint: A local-only user identifier hint used to choose a matching credential.
  ///   - reason: The reason shown in the system biometric prompt.
  /// - Returns: A `SignIn` object representing the biometric sign-in attempt.
  /// - Throws: An error if biometric sign-in fails.
  @discardableResult
  public func signInWithBiometrics(
    id: String? = nil,
    identifierHint: String? = nil,
    reason: String? = nil
  ) async throws -> SignIn {
    try await biometricCredentials.signIn(id: id, identifierHint: identifierHint, reason: reason)
  }

  #if !os(tvOS) && !os(watchOS)
  /// Starts Enterprise SSO and returns the prepared sign-in state.
  ///
  /// Use this when your app needs to control how the external verification URL is opened,
  /// such as launching the user's default browser. After this returns, read
  /// ``Verification/externalVerificationRedirectUrl`` from
  /// ``SignIn/firstFactorVerification`` to obtain the URL to open, then complete the flow
  /// with ``SignIn/completeEnterpriseSSO(callbackURL:transferable:unsafeMetadata:)`` after your app
  /// receives the callback URL.
  ///
  /// - Parameters:
  ///   - emailAddress: The user's enterprise email address.
  ///   - enterpriseConnectionId: The enterprise connection to use when more than one matches the email address.
  ///     Pass the ``Factor/enterpriseConnectionId`` of one of the sign-in's `enterpriseSSO` supported first factors.
  ///   - redirectUrl: Optional callback URL to override the global Clerk redirect configuration.
  /// - Returns: A prepared `SignIn` object configured for Enterprise SSO.
  ///   Check its status before opening the URL. If preparing returns a status this SDK version doesn't
  ///   recognize, the status is ``SignIn/Status/unknown(_:)`` and the flow can't continue.
  /// - Throws: An error if creating or preparing the Enterprise SSO sign-in fails.
  @discardableResult
  public func startEnterpriseSSO(
    emailAddress: String,
    enterpriseConnectionId: String? = nil,
    redirectUrl: String? = nil
  ) async throws -> SignIn {
    let resolvedRedirectUrl = redirectUrl ?? Clerk.shared.options.redirectConfig.redirectUrl
    let signIn = try await transport.send(SignInAPI.create(params: .init(identifier: emailAddress))).value.response
    return try await transport.send(SignInAPI.prepareFirstFactor(
      signInId: signIn.id,
      params: .init(
        strategy: .enterpriseSSO,
        enterpriseConnectionId: enterpriseConnectionId,
        redirectUrl: resolvedRedirectUrl
      )
    )).value.response
  }

  /// Signs in with Enterprise SSO using an email address.
  ///
  /// This method creates an Enterprise SSO sign-in attempt and then completes the browser-based
  /// authentication flow using the SDK-managed web authentication session.
  ///
  /// - Parameters:
  ///   - emailAddress: The user's enterprise email address.
  ///   - enterpriseConnectionId: The enterprise connection to use when more than one matches the email address.
  ///     Pass the ``Factor/enterpriseConnectionId`` of one of the sign-in's `enterpriseSSO` supported first factors.
  ///   - prefersEphemeralWebBrowserSession: Whether to use an ephemeral web browser session (default is `false`).
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the flow returns `.signIn` and skips sign-up creation.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  ///   If preparing returns a status this SDK version doesn't recognize, the redirect doesn't start and
  ///   the result is a `SignIn` with an ``SignIn/Status/unknown(_:)`` status.
  /// - Throws: An error if the Enterprise SSO flow fails.
  ///   If another browser sign-in opens its browser while this one's is open, this one closes its browser
  ///   and throws `CancellationError`.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  public func signInWithEnterpriseSSO(
    emailAddress: String,
    enterpriseConnectionId: String? = nil,
    prefersEphemeralWebBrowserSession: Bool = false,
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let signIn = try await transport.send(SignInAPI.create(params: .init(identifier: emailAddress))).value.response
    return try await signIn.authenticateWithEnterpriseSSO(
      enterpriseConnectionId: enterpriseConnectionId,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata
    )
  }
  #endif

  /// Signs in with a ticket generated from the Backend API.
  ///
  /// - Parameter ticket: The ticket string from the Backend API.
  /// - Returns: A `SignIn` object representing the sign-in attempt.
  /// - Throws: An error if the ticket sign-in fails.
  @discardableResult
  public func signInWithTicket(_ ticket: String) async throws -> SignIn {
    try await transport.send(SignInAPI.create(params: .init(
      strategy: .ticket,
      ticket: ticket
    ))).value.response
  }

  // MARK: - Sign Up Entry Points

  /// Creates a new sign-up attempt with the provided parameters.
  ///
  /// - Parameters:
  ///   - emailAddress: The user's email address (optional).
  ///   - password: The user's password (optional).
  ///   - firstName: The user's first name (optional).
  ///   - lastName: The user's last name (optional).
  ///   - username: The user's username (optional).
  ///   - phoneNumber: The user's phone number in E.164 format (optional).
  ///   - unsafeMetadata: Custom metadata to attach to the user (optional).
  ///   - legalAccepted: Whether the user has accepted legal terms (optional).
  ///   - transfer: Whether to create the sign-up from the client's current transferable sign-in attempt.
  /// - Returns: A `SignUp` object representing the sign-up attempt.
  /// - Throws: An error if the sign-up creation fails.
  @discardableResult
  public func signUp(
    emailAddress: String? = nil,
    password: String? = nil,
    firstName: String? = nil,
    lastName: String? = nil,
    username: String? = nil,
    phoneNumber: String? = nil,
    unsafeMetadata: JSON? = nil,
    legalAccepted: Bool? = nil,
    transfer: Bool = false
  ) async throws -> SignUp {
    try await transport.send(SignUpAPI.create(params: .init(
      emailAddress: emailAddress,
      phoneNumber: phoneNumber,
      password: password,
      firstName: firstName,
      lastName: lastName,
      username: username,
      unsafeMetadata: unsafeMetadata,
      legalAccepted: legalAccepted,
      transfer: transfer ? true : nil
    ))).value.response
  }

  #if !os(tvOS) && !os(watchOS)
  /// Signs up with OAuth using the specified provider.
  ///
  /// - Parameters:
  ///   - provider: The OAuth provider to use (e.g., `.google`, `.apple`).
  ///   - prefersEphemeralWebBrowserSession: Whether to use an ephemeral web browser session (default is `false`).
  ///   - unsafeMetadata: Custom metadata to attach to the user (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if the OAuth flow fails.
  ///   If another browser sign-in opens its browser while this one's is open, this one closes its browser
  ///   and throws `CancellationError`.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  public func signUpWithOAuth(
    provider: OAuthProvider,
    prefersEphemeralWebBrowserSession: Bool = false,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let signUp = try await transport.send(SignUpAPI.create(params: .init(
      unsafeMetadata: unsafeMetadata,
      strategy: FactorStrategy(rawValue: provider.strategy),
      redirectUrl: Clerk.shared.options.redirectConfig.redirectUrl
    ))).value.response

    guard
      let verification = signUp.verifications.first(where: { $0.key == "external_account" })?.value,
      let redirectUrl = verification.externalVerificationRedirectUrl,
      let url = URL(string: redirectUrl)
    else {
      throw ClerkClientError(message: "Redirect URL is missing or invalid. Unable to start external authentication flow.", localizationBundle: .module)
    }

    let authSession = WebAuthentication(
      url: url,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession
    )
    let callbackUrl = try await authSession.start()
    return try await signUp.handleRedirectCallbackUrl(callbackUrl)
  }
  #endif

  #if canImport(AuthenticationServices)
  /// Signs up with Apple using Sign in with Apple.
  ///
  /// This method explicitly starts an Apple sign-up and can return either a sign-in or sign-up result
  /// through the transfer flow. Unlike ``signInWithApple(requestedScopes:transferable:unsafeMetadata:)``,
  /// it does not retry as a sign-in when the instance rejects sign-up.
  ///
  /// - Parameters:
  ///   - requestedScopes: The scopes to request from Apple (defaults to `[.email, .fullName]`).
  ///   - unsafeMetadata: Custom metadata to attach to the user (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if the authentication fails.
  @available(iOSApplicationExtension, unavailable)
  @available(tvOSApplicationExtension, unavailable)
  @discardableResult
  public func signUpWithApple(
    requestedScopes: [ASAuthorization.Scope] = [.email, .fullName],
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let environment = Clerk.shared.environment
    let credential = try await Self.appleCredential(
      requestedScopes,
      environment: environment
    )
    return try await signUpWithIdToken(
      credential.tokenString,
      provider: .apple,
      firstName: credential.fullName?.givenName,
      lastName: credential.fullName?.familyName,
      unsafeMetadata: unsafeMetadata
    )
  }
  #endif

  #if canImport(AuthenticationServices)
  /// Signs up with an ID token from a provider (e.g., Sign in with Apple).
  ///
  /// - Parameters:
  ///   - idToken: The ID token from the provider.
  ///   - provider: The ID token provider (e.g., `.apple`).
  ///   - firstName: The user's first name (optional).
  ///   - lastName: The user's last name (optional).
  ///   - unsafeMetadata: Custom metadata to attach to the user (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if the authentication fails.
  @discardableResult
  public func signUpWithIdToken(
    _ idToken: String,
    provider: IDTokenProvider,
    firstName: String? = nil,
    lastName: String? = nil,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let signUp = try await transport.send(SignUpAPI.create(params: .init(
      firstName: firstName,
      lastName: lastName,
      unsafeMetadata: unsafeMetadata,
      strategy: FactorStrategy(rawValue: provider.strategy),
      token: idToken
    ))).value.response
    return try await signUp.handleTransferFlow()
  }
  #endif

  #if !os(tvOS) && !os(watchOS)
  /// Signs up with Enterprise SSO using an email address.
  ///
  /// - Parameters:
  ///   - emailAddress: The user's enterprise email address.
  ///   - enterpriseConnectionId: The enterprise connection to use when more than one matches the email address.
  ///   - prefersEphemeralWebBrowserSession: Whether to use an ephemeral web browser session (default is `false`).
  ///   - unsafeMetadata: Custom metadata to attach to the user (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if the Enterprise SSO flow fails.
  ///   If another browser sign-in opens its browser while this one's is open, this one closes its browser
  ///   and throws `CancellationError`.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  public func signUpWithEnterpriseSSO(
    emailAddress: String,
    enterpriseConnectionId: String? = nil,
    prefersEphemeralWebBrowserSession: Bool = false,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let createdSignUp = try await transport.send(SignUpAPI.create(params: .init(
      emailAddress: emailAddress,
      unsafeMetadata: unsafeMetadata
    ))).value.response
    let signUp = try await transport.send(SignUpAPI.update(signUpId: createdSignUp.id, params: .init(
      strategy: .enterpriseSSO,
      redirectUrl: Clerk.shared.options.redirectConfig.redirectUrl,
      enterpriseConnectionId: enterpriseConnectionId
    ))).value.response

    guard
      let verification = signUp.verifications.first(where: { $0.key == "external_account" })?.value,
      let redirectUrl = verification.externalVerificationRedirectUrl,
      let url = URL(string: redirectUrl)
    else {
      throw ClerkClientError(message: "Redirect URL is missing or invalid. Unable to start external authentication flow.", localizationBundle: .module)
    }

    let authSession = WebAuthentication(
      url: url,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession
    )
    let callbackUrl = try await authSession.start()
    return try await signUp.handleRedirectCallbackUrl(callbackUrl)
  }
  #endif

  /// Signs up with a ticket generated from the Backend API.
  ///
  /// - Parameters:
  ///   - ticket: The ticket string from the Backend API.
  ///   - unsafeMetadata: Custom metadata to attach to the user (optional).
  /// - Returns: A `SignUp` object representing the sign-up attempt.
  /// - Throws: An error if the ticket sign-up fails.
  @discardableResult
  public func signUpWithTicket(_ ticket: String, unsafeMetadata: JSON? = nil) async throws -> SignUp {
    try await transport.send(SignUpAPI.create(params: .init(
      unsafeMetadata: unsafeMetadata,
      ticket: ticket,
      strategy: .ticket
    ))).value.response
  }
}

extension Auth {
  // MARK: - Session Management

  /// Signs out the active user.
  ///
  /// When this signs out of every session (`sessionId` is nil, or names the only signed-in session) and the
  /// request fails, it signs out on the device and then throws the request's error.
  ///
  /// - Parameter sessionId: An optional session ID to sign out from a specific session. If nil, signs out from all sessions.
  /// - Throws: An error if the sign-out process fails.
  public func signOut(sessionId: String? = nil) async throws {
    let identityController = Clerk.shared.identityController
    identityController.adoptStoredDeviceToken()
    let signedInSessions = Clerk.shared.client?.signedInSessions ?? []
    if let sessionId, signedInSessions.count > 1 {
      _ = try await transport.send(SessionAPI.remove(sessionId: sessionId))
      identityController.invalidateSessionTokens(sessionId: sessionId)
      return
    }

    let requestDeviceToken = identityController.currentDeviceToken
    do {
      _ = try await transport.send(SessionAPI.removeAll())
    } catch {
      await signOutOnDevice(of: signedInSessions, deviceToken: requestDeviceToken)
      throw error
    }
    endSessions(signedInSessions)
  }

  private func signOutOnDevice(of sessions: [Session], deviceToken: String?) async {
    let clerk = Clerk.shared
    do {
      guard try await clerk.identityController.compareAndSetDeviceToken(nil, expected: deviceToken) else { return }
    } catch {
      ClerkLogger.logError(error, message: "Failed to clear the device token after the sign-out request failed")
      return
    }
    endSessions(sessions)
    clerk.runtime.scheduleTask { [weak clerk] in
      do {
        try await clerk?.refreshClient()
      } catch is CancellationError {
      } catch {
        ClerkLogger.logError(error, message: "Failed to refresh the client after signing out on the device")
      }
    }
  }

  private func endSessions(_ sessions: [Session]) {
    Clerk.shared.identityController.invalidateAllSessionTokens()
    for session in sessions {
      send(.signedOut(session: session.removedFromClient))
    }
  }

  /// Sets the active session and optionally the active organization.
  ///
  /// - Parameters:
  ///   - sessionId: The session ID to set as active.
  ///   - organizationId: The organization ID to set as active in the current session. If nil, removes the active organization.
  /// - Throws: An error if setting the active session fails.
  public func setActive(sessionId: String, organizationId: String? = nil) async throws {
    let runtime = try Clerk.requireStableRuntime()
    let response = try await transport.send(SessionAPI.touch(sessionId: sessionId, organizationId: organizationId))
    guard let clientSyncContext = response.deferredClientSyncMetadata?.context(client: response.value.client) else {
      throw ClerkClientError(
        message: "Session activation response was missing identity synchronization metadata.",
        localizationBundle: .module
      )
    }

    try runtime.validateStableRuntime()
    let clerk = try runtime.requireCurrentClerk()
    clerk.identityController.invalidateSessionTokens(sessionId: sessionId)
    try await clerk.identityController.applyNetworkResponse(clientSyncContext)
  }

  /// Retrieves the user's session token for the given template or the default Clerk token.
  ///
  /// This method uses a cache so a network request will only be made if the token in memory is expired.
  /// The TTL for Clerk token is one minute.
  ///
  /// - Parameter options: Options for token retrieval. See `Session.GetTokenOptions` for details.
  /// - Returns: The session token string, or nil if no active session exists.
  /// - Throws: An error if token retrieval fails.
  @discardableResult
  public func getToken(_ options: Session.GetTokenOptions = .init()) async throws -> String? {
    guard let session = Clerk.shared.session else {
      return nil
    }
    return try await session.getToken(options)
  }

  /// Revokes the specified session.
  ///
  /// - Parameter session: The session to revoke.
  /// - Returns: The revoked session.
  /// - Throws: An error if revoking the session fails.
  @discardableResult
  public func revokeSession(_ session: Session) async throws -> Session {
    try await transport.send(SessionAPI.revoke(sessionId: session.id)).value.response
  }
}

extension Auth {
  // MARK: - Events

  /// An `AsyncStream` of authentication events.
  ///
  /// Subscribe to this stream to receive notifications about callback-recovered sign-in/sign-up
  /// continuation, sign-in/sign-up completion, sign-out, session changes, and token refreshes.
  /// Completion events reflect authentication results accepted for Clerk's current state. They are
  /// not scoped to a particular UI presentation and do not indicate that post-authentication UI has
  /// finished.
  ///
  /// ### Example:
  /// ```swift
  /// Task {
  ///     for await event in clerk.auth.events {
  ///         switch event {
  ///         case .signInNeedsContinuation(let signIn):
  ///             print("Magic-link sign in needs continuation: \(signIn)")
  ///         case .signInCompleted(let signIn):
  ///             print("Sign in completed: \(signIn)")
  ///         case .signUpNeedsContinuation(let signUp):
  ///             print("Magic-link sign up needs continuation: \(signUp)")
  ///         case .signUpCompleted(let signUp):
  ///             print("Sign up completed: \(signUp)")
  ///         case .signedOut(let session):
  ///             print("Signed out: \(session)")
  ///         case .accountDeleted:
  ///             print("Account deleted")
  ///         case .sessionChanged(let oldValue, let newValue):
  ///             print("Session changed from \(oldValue?.id ?? "nil") to \(newValue?.id ?? "nil")")
  ///         case .tokenRefreshed(let token):
  ///             print("Token refreshed: \(token)")
  ///         }
  ///     }
  /// }
  /// ```
  public var events: AsyncStream<AuthEvent> {
    eventEmitter.events
  }

  /// Sends an auth event.
  ///
  /// This is internal to allow middleware to emit events while keeping the emitter private.
  func send(_ event: AuthEvent) {
    eventEmitter.send(event)
  }

  private func sendContinuation(for result: TransferFlowResult) {
    Clerk.shared.setCallbackContinuation(result)

    switch result {
    case .signIn(let signIn):
      send(.signInNeedsContinuation(signIn: signIn))
    case .signUp(let signUp):
      send(.signUpNeedsContinuation(signUp: signUp))
    }
  }

  func activateSession(
    sessionId: String,
    authFlowActivation: AuthFlowActivationToken? = nil
  ) async throws {
    defer {
      if let authFlowActivation {
        Clerk.shared.authSessionActivationDidFinish(
          activation: authFlowActivation
        )
      }
    }

    let organizationId = Clerk.shared.client?.sessions
      .first(where: { $0.id == sessionId })?
      .lastActiveOrganizationId

    do {
      try await setActive(sessionId: sessionId, organizationId: organizationId)
    } catch {
      if Clerk.shared.client?.lastActiveSessionId != sessionId {
        throw error
      }
    }
  }
}

extension Auth {
  /// Completes a pending native magic-link flow using the callback URL opened by the app.
  ///
  /// - Parameter callbackURL: The callback URL containing `flow_id` and `approval_token`.
  /// - Returns: The completed `SignIn` or `SignUp` flow result.
  /// - Throws: An error if the callback URL is missing required magic-link parameters or completion fails.
  @discardableResult
  public func completeMagicLink(callbackURL: URL) async throws -> TransferFlowResult {
    let callback = try MagicLinkCallback(url: callbackURL)

    return try await completeMagicLink(
      flowId: callback.flowId,
      approvalToken: callback.approvalToken
    )
  }

  /// Completes a pending native magic-link flow using callback values from the deep link.
  ///
  /// - Parameters:
  ///   - flowId: The `flow_id` value from the callback.
  ///   - approvalToken: The `approval_token` value from the callback.
  /// - Returns: The completed `SignIn` or `SignUp` flow result.
  /// - Throws: An error if no pending flow exists or completion fails.
  @discardableResult
  public func completeMagicLink(flowId: String, approvalToken: String) async throws -> TransferFlowResult {
    let resolvedFlowId = flowId.trimmingCharacters(in: .whitespacesAndNewlines)
    let resolvedApprovalToken = approvalToken.trimmingCharacters(in: .whitespacesAndNewlines)

    guard !resolvedFlowId.isEmpty else {
      throw ClerkClientError(message: "Magic link callback is missing flow_id.", localizationBundle: .module)
    }

    guard !resolvedApprovalToken.isEmpty else {
      throw ClerkClientError(message: "Magic link callback is missing approval_token.", localizationBundle: .module)
    }

    guard let pendingFlow = try magicLinkStore.load() else {
      throw ClerkClientError(message: "No pending magic link flow was found.", localizationBundle: .module)
    }

    if let expectedFlowId = pendingFlow.flowId, expectedFlowId != resolvedFlowId {
      throw ClerkClientError(message: "Magic link callback does not match the pending flow.", localizationBundle: .module)
    }
    let authFlowOwnerId = magicLinkStore.authFlowOwnerId(for: pendingFlow)

    return try await AuthFlowRequestScope.withOwner(authFlowOwnerId) {
      Clerk.shared.setCallbackContinuation(nil)

      let params = MagicLinkCompleteParams(
        flowId: resolvedFlowId,
        approvalToken: resolvedApprovalToken,
        codeVerifier: pendingFlow.codeVerifier
      )

      let completionResult: MagicLinkCompleteResult
      do {
        completionResult = try await transport.send(MagicLinkAPI.complete(params: params)).value.response
      } catch {
        if MagicLinkTerminalError.contains(error) {
          magicLinkStore.clear(flow: pendingFlow)
        }
        throw error
      }
      magicLinkStore.clear(flow: pendingFlow)

      let result = try await resolveMagicLinkCompletion(
        completionResult,
        pendingFlow: pendingFlow,
        authFlowOwnerId: authFlowOwnerId
      )

      if result.needsContinuation {
        sendContinuation(for: result)
      }

      return result
    }
  }

  private func resolveMagicLinkCompletion(
    _ completion: MagicLinkCompleteResult,
    pendingFlow: PendingMagicLinkFlow,
    authFlowOwnerId: UUID?
  ) async throws -> TransferFlowResult {
    switch pendingFlow.kind {
    case .signIn:
      guard case .ticket(let response) = completion else {
        throw ClerkClientError(
          message: "Magic link callback returned a sign-up for a sign-in flow.",
          localizationBundle: .module
        )
      }

      let signIn = try await signInWithTicket(response.ticket)
      if let sessionId = signIn.createdSessionId {
        let activation = Clerk.shared.beginCompletedAuthSessionActivation(
          sessionId: sessionId,
          flowId: signIn.id,
          ownerId: authFlowOwnerId
        )
        try await activateSession(
          sessionId: sessionId,
          authFlowActivation: activation
        )
      }
      return .signIn(signIn)

    case .signUp:
      guard case .signUp(let signUp) = completion else {
        throw ClerkClientError(
          message: "Magic link callback returned a ticket for a sign-up flow.",
          localizationBundle: .module
        )
      }
      return .signUp(signUp)
    }
  }

  @discardableResult
  func handle(_ route: ClerkURLRoute) async throws -> TransferFlowResult {
    try await urlHandlingCoordinator.handle(route) {
      switch route {
      case .magicLink(let flowId, let approvalToken):
        let result = try await completeMagicLink(
          flowId: flowId,
          approvalToken: approvalToken
        )
        try result.ensureStatusIsKnown()
        return result
      }
    }
  }
}
