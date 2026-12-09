//
//  SignIn.swift
//

// swiftlint:disable file_length

import AuthenticationServices
import Foundation

/// The `SignIn` object holds the state of the current sign-in process and provides helper methods
/// to manage verification and session creation.
public struct SignIn: Codable, Sendable, Equatable {
  /// Unique identifier for this sign in.
  public var id: String

  /// The status of the current sign-in.
  ///
  /// See ``SignIn/Status-swift.enum`` for supported values.
  public var status: Status

  /// Array of all the authentication identifiers that are supported for this sign in.
  public var supportedIdentifiers: [Identifier]?

  /// The authentication identifier value for the current sign-in.
  public var identifier: String?

  /// Array of the first factors that are supported in the current sign-in.
  ///
  ///  Each factor contains information about the verification strategy that can be used. See the `SignInFirstFactor` type reference for more information.
  public var supportedFirstFactors: [Factor]?

  /// Array of the second factors that are supported in the current sign-in.
  ///
  /// Each factor contains information about the verification strategy that can be used. This property is populated only when the first factor is verified. See the `SignInSecondFactor` type reference for more information.
  public var supportedSecondFactors: [Factor]?

  /// The state of the verification process for the selected first factor.
  ///
  /// Initially, this property contains an empty verification object, since there is no first factor selected. You need to call the `prepareFirstFactor` method in order to start the verification process.
  public var firstFactorVerification: Verification?

  /// The state of the verification process for the selected second factor.
  ///
  /// Initially, this property contains an empty verification object, since there is no second factor selected. For the `phone_code` strategy, you need to call the `prepareSecondFactor` method in order to start the verification process. For the `totp` strategy, you can directly attempt.
  public var secondFactorVerification: Verification?

  /// An object containing information about the user of the current sign-in.
  ///
  /// This property is populated only once an identifier is given to the SignIn object.
  public var userData: UserData?

  /// The identifier of the session that was created upon completion of the current sign-in.
  ///
  /// The value of this property is `nil` if the sign-in status is not `complete`.
  public var createdSessionId: String?

  public init(
    id: String,
    status: SignIn.Status,
    supportedIdentifiers: [SignIn.Identifier]? = nil,
    identifier: String? = nil,
    supportedFirstFactors: [Factor]? = nil,
    supportedSecondFactors: [Factor]? = nil,
    firstFactorVerification: Verification? = nil,
    secondFactorVerification: Verification? = nil,
    userData: SignIn.UserData? = nil,
    createdSessionId: String? = nil
  ) {
    self.id = id
    self.status = status
    self.supportedIdentifiers = supportedIdentifiers
    self.identifier = identifier
    self.supportedFirstFactors = supportedFirstFactors
    self.supportedSecondFactors = supportedSecondFactors
    self.firstFactorVerification = firstFactorVerification
    self.secondFactorVerification = secondFactorVerification
    self.userData = userData
    self.createdSessionId = createdSessionId
  }
}

typealias OAuthWebAuthentication = @MainActor (
  _ url: URL,
  _ prefersEphemeralWebBrowserSession: Bool
) async throws -> URL

extension SignIn {
  @MainActor
  private var magicLinkStore: MagicLinkStore {
    get throws {
      try Clerk.currentDependencies.magicLinkStore
    }
  }

  @MainActor
  private func sendNativeMagicLink(
    redirectUri: String?,
    prepare: @MainActor (_ redirectUri: String, _ codeChallenge: String) async throws -> SignIn
  ) async throws -> SignIn {
    let resolvedRedirectUri = redirectUri ?? Clerk.shared.options.redirectConfig.redirectUrl
    guard !resolvedRedirectUri.isEmpty else {
      throw ClerkClientError(message: "Redirect URI is missing. Unable to start email link sign-in.", localizationBundle: .module)
    }

    let pkcePair = try PKCE.generatePair()
    return try await magicLinkStore.replacingPendingFlow(
      kind: .signIn,
      flowId: id,
      codeVerifier: pkcePair.verifier,
      authFlowOwnerId: AuthFlowRequestScope.ownerId,
      responseKeptEarlierChallenge: { $0.status.isUnknown },
      prepare: {
        try await prepare(resolvedRedirectUri, pkcePair.challenge)
      }
    )
  }

  // MARK: - First Factor Verification

  /// Sends a verification code to the specified email address.
  ///
  /// - Parameter emailAddressId: Optional email address ID. If not provided, uses the identifying first factor, or the first email code factor when none matches the identifier (such as a username sign-in).
  /// - Returns: An updated `SignIn` object with the verification process started.
  /// - Throws: An error if sending the code fails.
  @discardableResult
  @MainActor
  public func sendEmailCode(emailAddressId: String? = nil) async throws -> SignIn {
    let emailId =
      emailAddressId
        ?? identifyingFirstFactor(for: FactorStrategy.emailCode.rawValue)?.emailAddressId
        ?? supportedFirstFactors?.first(where: { $0.strategy == .emailCode })?.emailAddressId
    return try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
      signInId: id,
      params: .init(strategy: .emailCode, emailAddressId: emailId)
    )).value.response
  }

  /// Sends a native magic link to the specified email address.
  ///
  /// This prepares the `email_link` first factor using PKCE and stores the verifier locally
  /// so the callback can be completed inside the app. Only one pending native
  /// magic-link flow is stored locally at a time; starting a new flow replaces
  /// the previously stored verifier, unless the server rejects the request or responds
  /// with a status the SDK doesn't recognize.
  ///
  /// - Parameters:
  ///   - emailAddressId: Optional email address ID. If not provided, uses the identifying email-link factor.
  ///   - redirectUri: Optional redirect URI override. Defaults to the Clerk redirect configuration.
  /// - Returns: An updated `SignIn` object with the email-link verification started.
  /// - Throws: An error if email-link sign-in is unavailable or preparation fails.
  @discardableResult
  @MainActor
  public func sendEmailLink(
    emailAddressId: String? = nil,
    redirectUri: String? = nil
  ) async throws -> SignIn {
    let emailId =
      emailAddressId
        ?? identifyingFirstFactor(for: FactorStrategy.emailLink.rawValue)?.emailAddressId
        ?? supportedFirstFactors?.first(where: { $0.strategy == .emailLink })?.emailAddressId

    guard let emailId else {
      throw ClerkClientError(message: "Email link sign-in is not available for this sign-in.", localizationBundle: .module)
    }

    return try await sendNativeMagicLink(redirectUri: redirectUri) { resolvedRedirectUri, codeChallenge in
      try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
        signInId: id,
        params: .init(
          strategy: .emailLink,
          emailAddressId: emailId,
          redirectUri: resolvedRedirectUri,
          codeChallenge: codeChallenge,
          codeChallengeMethod: PKCE.codeChallengeMethod
        )
      )).value.response
    }
  }

  /// Sends a verification code to the specified phone number.
  ///
  /// - Parameter phoneNumberId: Optional phone number ID. If not provided, uses the identifying first factor, or the first phone code factor when none matches the identifier (such as a username sign-in).
  /// - Returns: An updated `SignIn` object with the verification process started.
  /// - Throws: An error if sending the code fails.
  @discardableResult
  @MainActor
  public func sendPhoneCode(phoneNumberId: String? = nil) async throws -> SignIn {
    let phoneId =
      phoneNumberId
        ?? identifyingFirstFactor(for: FactorStrategy.phoneCode.rawValue)?.phoneNumberId
        ?? supportedFirstFactors?.first(where: { $0.strategy == .phoneCode })?.phoneNumberId
    return try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
      signInId: id,
      params: .init(strategy: .phoneCode, phoneNumberId: phoneId)
    )).value.response
  }

  /// Verifies the code entered by the user.
  ///
  /// The verification strategy is inferred from the current `firstFactorVerification` state.
  ///
  /// - Parameter code: The verification code entered by the user.
  /// - Returns: An updated `SignIn` object reflecting the verification result.
  /// - Throws: An error if verification fails.
  @discardableResult
  @MainActor
  public func verifyCode(_ code: String) async throws -> SignIn {
    guard let resolvedStrategy = firstFactorVerification?.strategy else {
      throw ClerkClientError(message: "Unable to verify code because no first factor strategy is set.", localizationBundle: .module)
    }

    guard resolvedStrategy.canAttemptFirstFactorCode else {
      throw ClerkClientError(message: "Unable to verify code for strategy '\(resolvedStrategy.rawValue)'.", localizationBundle: .module)
    }

    return try await Clerk.currentDependencies.transport.send(SignInAPI.attemptFirstFactor(
      signInId: id,
      params: .init(strategy: resolvedStrategy, code: code)
    )).value.response
  }

  /// Authenticates with the user's password.
  ///
  /// - Parameter password: The user's password.
  /// - Returns: An updated `SignIn` object reflecting the authentication result.
  /// - Throws: An error if password authentication fails.
  @discardableResult
  @MainActor
  public func authenticateWithPassword(_ password: String) async throws -> SignIn {
    try await Clerk.currentDependencies.transport.send(SignInAPI.attemptFirstFactor(
      signInId: id,
      params: .init(strategy: .password, password: password)
    )).value.response
  }

  #if !os(tvOS) && !os(watchOS)
  /// Completes enterprise SSO after your app receives the callback URL.
  ///
  /// This pairs with ``Auth/startEnterpriseSSO(emailAddress:redirectUrl:)`` when your app handles browser presentation itself.
  ///
  /// - Parameters:
  ///   - callbackURL: The callback URL your app received after the user completed enterprise SSO.
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the flow returns `.signIn` and skips sign-up creation.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if completing enterprise SSO fails.
  @discardableResult
  @MainActor
  public func completeEnterpriseSSO(
    callbackURL: URL,
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    try await handleRedirectCallbackUrl(
      callbackURL,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata
    )
  }
  #endif

  #if canImport(AuthenticationServices)
  /// Authenticates with an ID token from a provider (e.g., Sign in with Apple).
  ///
  /// This method attempts first factor authentication using an ID token directly,
  /// without requiring a prepare step. This is useful for native authentication flows
  /// where you already have an ID token from the provider.
  ///
  /// - Parameters:
  ///   - idToken: The ID token from the provider.
  ///   - provider: The ID token provider (e.g., `.apple`).
  /// - Returns: An updated `SignIn` object reflecting the authentication result.
  /// - Throws: An error if authentication fails.
  @discardableResult
  @MainActor
  public func authenticateWithIdToken(_ idToken: String, provider: IDTokenProvider) async throws -> SignIn {
    try await Clerk.currentDependencies.transport.send(SignInAPI.attemptFirstFactor(
      signInId: id,
      params: .init(strategy: .idToken(provider), token: idToken)
    )).value.response
  }

  /// Authenticates with Apple using Sign in with Apple.
  ///
  /// This method handles the entire Sign in with Apple flow for an existing sign-in, including:
  /// - Requesting Apple ID credentials
  /// - Extracting the ID token
  /// - Attempting authentication with the existing sign-in
  /// - Handling the transfer flow if needed
  ///
  /// - Parameters:
  ///   - requestedScopes: The scopes to request from Apple (defaults to `[.email, .fullName]`).
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the flow returns `.signIn` and skips sign-up creation.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  /// - Throws: An error if the authentication fails.
  @available(iOSApplicationExtension, unavailable)
  @available(tvOSApplicationExtension, unavailable)
  @discardableResult
  @MainActor
  public func authenticateWithApple(
    requestedScopes: [ASAuthorization.Scope] = [.email, .fullName],
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    // Shares Auth.signInWithApple's scope handling, so instances without name fields aren't sent a name.
    let credential = try await Auth.appleCredential(
      requestedScopes,
      environment: Clerk.shared.environment
    )
    return try await completeAppleAuthentication(
      idToken: credential.tokenString,
      firstName: credential.fullName?.givenName,
      lastName: credential.fullName?.familyName,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata
    )
  }

  /// Apple returns the user's name only on the first authorization, so a transfer to sign-up carries it.
  @MainActor
  func completeAppleAuthentication(
    idToken: String,
    firstName: String?,
    lastName: String?,
    transferable: Bool,
    unsafeMetadata: JSON?
  ) async throws -> TransferFlowResult {
    let signIn = try await authenticateWithIdToken(idToken, provider: .apple)
    let result = try await signIn.handleTransferFlow(
      transferable: transferable,
      unsafeMetadata: unsafeMetadata,
      firstName: firstName,
      lastName: lastName
    )
    if case .signIn(let signIn) = result, let error = signIn.firstFactorVerification?.error {
      throw error
    }
    return result
  }
  #endif

  // MARK: - Second Factor Verification (MFA)

  /// Sends an MFA code to the phone number.
  ///
  /// - Parameter phoneNumberId: Optional phone number ID. If not provided, uses the identifying second factor.
  /// - Returns: An updated `SignIn` object with the MFA verification process started.
  /// - Throws: An error if sending the code fails.
  @discardableResult
  @MainActor
  public func sendMfaPhoneCode(phoneNumberId: String? = nil) async throws -> SignIn {
    let phoneId = phoneNumberId ?? identifyingSecondFactor(for: "phone_code")?.phoneNumberId
    return try await Clerk.currentDependencies.transport.send(SignInAPI.prepareSecondFactor(
      signInId: id,
      params: .init(strategy: .phoneCode, phoneNumberId: phoneId)
    )).value.response
  }

  /// Sends an MFA code to the email address.
  ///
  /// - Parameter emailAddressId: Optional email address ID. If not provided, uses the identifying second factor.
  /// - Returns: An updated `SignIn` object with the MFA verification process started.
  /// - Throws: An error if sending the code fails.
  @discardableResult
  @MainActor
  public func sendMfaEmailCode(emailAddressId: String? = nil) async throws -> SignIn {
    let emailId = emailAddressId ?? identifyingSecondFactor(for: "email_code")?.emailAddressId
    return try await Clerk.currentDependencies.transport.send(SignInAPI.prepareSecondFactor(
      signInId: id,
      params: .init(strategy: .emailCode, emailAddressId: emailId)
    )).value.response
  }

  /// Sends a native magic link to the specified email address as the second factor.
  ///
  /// Use this when the sign-in needs client trust and `supportedSecondFactors` offers
  /// `email_link`. This prepares the `email_link` second factor using PKCE and stores the
  /// verifier locally so the callback can be completed inside the app. Only one pending native
  /// magic-link flow is stored locally at a time; starting a new flow replaces
  /// the previously stored verifier, unless the server rejects the request or responds
  /// with a status the SDK doesn't recognize.
  ///
  /// - Parameters:
  ///   - emailAddressId: Optional email address ID. If not provided, uses the email-link second factor.
  ///   - redirectUri: Optional redirect URI override. Defaults to the Clerk redirect configuration.
  /// - Returns: An updated `SignIn` object with the email-link verification started.
  /// - Throws: An error if email-link verification is unavailable or preparation fails.
  @discardableResult
  @MainActor
  public func sendMfaEmailLink(
    emailAddressId: String? = nil,
    redirectUri: String? = nil
  ) async throws -> SignIn {
    let emailId =
      emailAddressId
        ?? supportedSecondFactors?.first(where: { $0.strategy == .emailLink })?.emailAddressId

    guard let emailId else {
      throw ClerkClientError(message: "Email link sign-in is not available for this sign-in.", localizationBundle: .module)
    }

    return try await sendNativeMagicLink(redirectUri: redirectUri) { resolvedRedirectUri, codeChallenge in
      try await Clerk.currentDependencies.transport.send(SignInAPI.prepareSecondFactor(
        signInId: id,
        params: .init(
          strategy: .emailLink,
          emailAddressId: emailId,
          redirectUri: resolvedRedirectUri,
          codeChallenge: codeChallenge,
          codeChallengeMethod: PKCE.codeChallengeMethod
        )
      )).value.response
    }
  }

  /// Verifies the MFA code with the specified type.
  ///
  /// - Parameters:
  ///   - code: The MFA code entered by the user.
  ///   - type: The type of MFA verification (`.phoneCode`, `.emailCode`, `.totp`, or `.backupCode`).
  /// - Returns: An updated `SignIn` object reflecting the verification result.
  /// - Throws: An error if verification fails.
  @discardableResult
  @MainActor
  public func verifyMfaCode(_ code: String, type: MfaType) async throws -> SignIn {
    try await Clerk.currentDependencies.transport.send(SignInAPI.attemptSecondFactor(
      signInId: id,
      params: .init(strategy: type.strategy, code: code)
    )).value.response
  }

  // MARK: - Password Reset

  /// Sends a password reset code to the specified email address.
  ///
  /// - Parameter emailAddressId: Optional email address ID. If not provided, uses the identifying first factor, or the first reset password email code factor when none matches the identifier.
  /// - Returns: An updated `SignIn` object with the password reset process started.
  /// - Throws: An error if sending the code fails.
  @discardableResult
  @MainActor
  public func sendResetPasswordEmailCode(emailAddressId: String? = nil) async throws -> SignIn {
    let emailId =
      emailAddressId
        ?? identifyingFirstFactor(for: FactorStrategy.resetPasswordEmailCode.rawValue)?.emailAddressId
        ?? supportedFirstFactors?.first(where: { $0.strategy == .resetPasswordEmailCode })?.emailAddressId
    return try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
      signInId: id,
      params: .init(strategy: .resetPasswordEmailCode, emailAddressId: emailId)
    )).value.response
  }

  /// Sends a password reset code to the specified phone number.
  ///
  /// - Parameter phoneNumberId: Optional phone number ID. If not provided, uses the identifying first factor, or the first reset password phone code factor when none matches the identifier.
  /// - Returns: An updated `SignIn` object with the password reset process started.
  /// - Throws: An error if sending the code fails.
  @discardableResult
  @MainActor
  public func sendResetPasswordPhoneCode(phoneNumberId: String? = nil) async throws -> SignIn {
    let phoneId =
      phoneNumberId
        ?? identifyingFirstFactor(for: FactorStrategy.resetPasswordPhoneCode.rawValue)?.phoneNumberId
        ?? supportedFirstFactors?.first(where: { $0.strategy == .resetPasswordPhoneCode })?.phoneNumberId
    return try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
      signInId: id,
      params: .init(strategy: .resetPasswordPhoneCode, phoneNumberId: phoneId)
    )).value.response
  }

  /// Resets the user's password after verification.
  ///
  /// - Parameters:
  ///   - newPassword: The new password to set.
  ///   - signOutOfOtherSessions: Whether to sign out of all other active sessions (default is `false`).
  /// - Returns: An updated `SignIn` object reflecting the password reset result.
  /// - Throws: An error if password reset fails.
  @discardableResult
  @MainActor
  public func resetPassword(newPassword: String, signOutOfOtherSessions: Bool = false) async throws -> SignIn {
    try await Clerk.currentDependencies.transport.send(SignInAPI.resetPassword(
      signInId: id,
      params: .init(password: newPassword, signOutOfOtherSessions: signOutOfOtherSessions)
    )).value.response
  }

  // MARK: - Enterprise SSO

  #if !os(tvOS) && !os(watchOS)
  /// Authenticates with Enterprise SSO.
  ///
  /// This method prepares the enterprise SSO first factor and initiates the redirect flow.
  /// After the user completes authentication with their identity provider, the callback URL
  /// is handled automatically.
  ///
  /// - Parameters:
  ///   - enterpriseConnectionId: The enterprise connection to use when more than one matches the email address.
  ///     Pass the ``Factor/enterpriseConnectionId`` of one of the `enterpriseSSO` factors in ``supportedFirstFactors``.
  ///   - prefersEphemeralWebBrowserSession: Whether to use an ephemeral web browser session (default is `false`).
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the flow returns `.signIn` and skips sign-up creation.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  ///   If preparing returns a status this SDK version doesn't recognize, the redirect doesn't start and
  ///   the result is a `SignIn` with an ``SignIn/Status/unknown(_:)`` status.
  /// - Throws: An error if the enterprise SSO flow fails.
  ///   If another browser sign-in opens its browser while this one's is open, this one closes its browser
  ///   and throws `CancellationError`.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  @MainActor
  public func authenticateWithEnterpriseSSO(
    enterpriseConnectionId: String? = nil,
    prefersEphemeralWebBrowserSession: Bool = false,
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    let signIn = try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
      signInId: id,
      params: .init(
        strategy: .enterpriseSSO,
        enterpriseConnectionId: enterpriseConnectionId,
        redirectUrl: Clerk.shared.options.redirectConfig.redirectUrl
      )
    )).value.response

    if signIn.status.isUnknown {
      return .signIn(signIn)
    }

    guard let externalVerificationRedirectUrl = signIn.firstFactorVerification?.externalVerificationRedirectUrl,
          let url = URL(string: externalVerificationRedirectUrl)
    else {
      throw ClerkClientError(message: "Redirect URL is missing or invalid. Unable to start external authentication flow.", localizationBundle: .module)
    }

    let authSession = WebAuthentication(
      url: url,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession
    )
    let callbackUrl = try await authSession.start()
    return try await signIn.handleRedirectCallbackUrl(
      callbackUrl,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata
    )
  }

  /// Authenticates with OAuth using the specified provider.
  ///
  /// This method prepares the OAuth first factor and initiates the redirect flow.
  /// After the user completes authentication with the OAuth provider, the callback URL
  /// is handled automatically.
  ///
  /// - Parameters:
  ///   - provider: The OAuth provider to use (e.g., `.google`, `.github`).
  ///   - prefersEphemeralWebBrowserSession: Whether to use an ephemeral web browser session (default is `false`).
  ///   - transferable: Indicates whether a user should be signed up if they attempt to sign in but do not already have an account.
  ///     Defaults to `true`. When `false`, the flow returns `.signIn` and skips sign-up creation.
  ///   - unsafeMetadata: Custom metadata to attach if this flow creates a sign-up (optional).
  /// - Returns: A `TransferFlowResult` that may contain a `SignIn` or `SignUp` depending on the flow.
  ///   If preparing returns a status this SDK version doesn't recognize, the redirect doesn't start and
  ///   the result is a `SignIn` with an ``SignIn/Status/unknown(_:)`` status.
  /// - Throws: An error if the OAuth flow fails.
  ///   If another browser sign-in opens its browser while this one's is open, this one closes its browser
  ///   and throws `CancellationError`.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  @MainActor
  public func authenticateWithOAuth(
    provider: OAuthProvider,
    prefersEphemeralWebBrowserSession: Bool = false,
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    try await authenticateWithOAuth(
      provider: provider,
      createHandOffUrl: nil,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata,
      webAuthentication: Self.startOAuthWebAuthentication
    )
  }

  @MainActor
  func authenticateWithOAuth(
    provider: OAuthProvider,
    createHandOffUrl: URL?,
    prefersEphemeralWebBrowserSession: Bool,
    transferable: Bool,
    unsafeMetadata: JSON?,
    webAuthentication: OAuthWebAuthentication
  ) async throws -> TransferFlowResult {
    let signIn = try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
      signInId: id,
      params: .init(
        strategy: .oauth(provider),
        redirectUrl: Clerk.shared.options.redirectConfig.redirectUrl
      )
    )).value.response

    let url: URL
    if signIn.status.isUnknown {
      guard let createHandOffUrl else {
        return .signIn(signIn)
      }
      url = createHandOffUrl
    } else {
      guard let externalVerificationRedirectUrl = signIn.firstFactorVerification?.externalVerificationRedirectUrl,
            let redirectUrl = URL(string: externalVerificationRedirectUrl)
      else {
        throw ClerkClientError(message: "Redirect URL is missing or invalid. Unable to start external authentication flow.", localizationBundle: .module)
      }
      url = redirectUrl
    }

    let callbackUrl = try await webAuthentication(url, prefersEphemeralWebBrowserSession)
    return try await signIn.handleRedirectCallbackUrl(
      callbackUrl,
      transferable: transferable,
      unsafeMetadata: unsafeMetadata
    )
  }

  @available(iOSApplicationExtension, unavailable)
  @MainActor
  static func startOAuthWebAuthentication(
    url: URL,
    prefersEphemeralWebBrowserSession: Bool
  ) async throws -> URL {
    try await WebAuthentication(
      url: url,
      prefersEphemeralWebBrowserSession: prefersEphemeralWebBrowserSession
    ).start()
  }
  #endif

  // MARK: - Passkey

  #if canImport(AuthenticationServices) && !os(watchOS) && !os(tvOS)
  /// Authenticates with a passkey.
  ///
  /// If this sign-in requires a second factor and advertises passkey support, this method reuses
  /// the in-progress sign-in and completes the passkey as its second factor. Otherwise, it prepares
  /// and attempts the passkey as the first factor.
  ///
  /// - Parameters:
  ///   - autofill: Whether to use autofill-assisted flow for a first factor (default is `false`).
  ///     This value is ignored when passkey is used as a second factor.
  ///   - preferImmediatelyAvailableCredentials: Whether to prefer immediately available credentials (default is `true`).
  /// - Returns: An updated `SignIn` object reflecting the authentication result.
  ///   If preparing returns a status this SDK version doesn't recognize, the passkey request doesn't start and
  ///   the result is a `SignIn` with an ``SignIn/Status/unknown(_:)`` status.
  /// - Throws: An error if passkey authentication fails.
  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  @MainActor
  public func authenticateWithPasskey(autofill: Bool = false, preferImmediatelyAvailableCredentials: Bool = true) async throws -> SignIn {
    do {
      return try await authenticateWithPasskeyWithFailureContext(
        autofill: autofill,
        preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials
      )
    } catch {
      if let blockedSignIn = error.blockedSignIn {
        return blockedSignIn
      }
      throw error.underlyingError
    }
  }

  @available(iOSApplicationExtension, unavailable)
  @discardableResult
  @MainActor
  package func authenticateWithPasskeyWithFailureContext(
    autofill: Bool = false,
    preferImmediatelyAvailableCredentials: Bool = true
  ) async throws(PasskeyAuthenticationFailure) -> SignIn {
    let usesSecondFactor = usesPasskeyAsSecondFactor
    return try await authenticateWithPasskeyWithFailureContext { signIn in
      try await signIn.getCredentialForPasskey(
        autofill: usesSecondFactor ? false : autofill,
        preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials
      )
    }
  }

  @discardableResult
  @MainActor
  func authenticateWithPasskeyWithFailureContext(
    credentialProvider: @MainActor (SignIn) async throws -> String
  ) async throws(PasskeyAuthenticationFailure) -> SignIn {
    let usesSecondFactor = usesPasskeyAsSecondFactor
    let preparingStage: PasskeyAuthenticationFailure.Stage = usesSecondFactor ? .preparingSecondFactor : .preparingFirstFactor
    let signIn: SignIn
    do {
      if usesSecondFactor {
        signIn = try await Clerk.currentDependencies.transport.send(SignInAPI.prepareSecondFactor(
          signInId: id,
          params: .init(strategy: .passkey)
        )).value.response
      } else {
        signIn = try await Clerk.currentDependencies.transport.send(SignInAPI.prepareFirstFactor(
          signInId: id,
          params: .init(strategy: .passkey, redirectUrl: Clerk.shared.options.redirectConfig.redirectUrl)
        )).value.response
      }
    } catch {
      throw PasskeyAuthenticationFailure(stage: preparingStage, underlyingError: error)
    }

    do {
      try signIn.ensureStatusIsKnown()
    } catch {
      throw PasskeyAuthenticationFailure(stage: preparingStage, underlyingError: error, blockedSignIn: signIn)
    }

    let credential: String
    do {
      credential = try await credentialProvider(signIn)
    } catch {
      throw PasskeyAuthenticationFailure(
        stage: .requestingAuthorization,
        underlyingError: error
      )
    }

    do {
      if usesSecondFactor {
        return try await Clerk.currentDependencies.transport.send(SignInAPI.attemptSecondFactor(
          signInId: signIn.id,
          params: .init(strategy: .passkey, publicKeyCredential: credential)
        )).value.response
      }

      return try await Clerk.currentDependencies.transport.send(SignInAPI.attemptFirstFactor(
        signInId: signIn.id,
        params: .init(strategy: .passkey, publicKeyCredential: credential)
      )).value.response
    } catch {
      throw PasskeyAuthenticationFailure(
        stage: usesSecondFactor ? .attemptingSecondFactor : .attemptingFirstFactor,
        underlyingError: error
      )
    }
  }
  #endif
}

extension SignIn {
  // MARK: - Internal Helpers

  @discardableResult
  @MainActor
  func reload(rotatingTokenNonce: String? = nil) async throws -> SignIn {
    try await Clerk.currentDependencies.transport.send(SignInAPI.get(signInId: id, params: .init(rotatingTokenNonce: rotatingTokenNonce))).value.response
  }

  #if canImport(AuthenticationServices) && !os(watchOS) && !os(tvOS)
  @available(iOSApplicationExtension, unavailable)
  @MainActor
  func getCredentialForPasskey(autofill: Bool = false, preferImmediatelyAvailableCredentials: Bool = true) async throws -> String {
    let verification =
      usesPasskeyAsSecondFactor
        ? secondFactorVerification
        : firstFactorVerification

    guard
      let nonceJSON = verification?.nonce?.toJSON(),
      let challengeString = nonceJSON["challenge"]?.stringValue,
      let challenge = challengeString.dataFromBase64URL()
    else {
      throw ClerkClientError(message: "Unable to get the challenge for the passkey.", localizationBundle: .module)
    }

    let relyingPartyIdentifier = nonceJSON.webAuthnAssertionRelyingPartyIdentifier
    let allowedCredentialIDs = nonceJSON.webAuthnAssertionAllowedCredentialIDs
    let userVerification = nonceJSON.webAuthnAssertionUserVerification
    let manager = PasskeyHelper()
    let authorization: ASAuthorization

    #if os(iOS) && !targetEnvironment(macCatalyst)
    if autofill {
      authorization = try await manager.beginAutoFillAssistedPasskeySignIn(
        challenge: challenge,
        relyingPartyIdentifier: relyingPartyIdentifier,
        allowedCredentialIDs: allowedCredentialIDs,
        userVerification: userVerification
      )
    } else {
      authorization = try await manager.signIn(
        challenge: challenge,
        relyingPartyIdentifier: relyingPartyIdentifier,
        allowedCredentialIDs: allowedCredentialIDs,
        userVerification: userVerification,
        preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials
      )
    }
    #else
    authorization = try await manager.signIn(
      challenge: challenge,
      relyingPartyIdentifier: relyingPartyIdentifier,
      allowedCredentialIDs: allowedCredentialIDs,
      userVerification: userVerification,
      preferImmediatelyAvailableCredentials: preferImmediatelyAvailableCredentials
    )
    #endif

    guard
      let credentialAssertion = authorization.credential as? ASAuthorizationPlatformPublicKeyCredentialAssertion,
      let authenticatorData = credentialAssertion.rawAuthenticatorData
    else {
      throw ClerkClientError(message: "Invalid credential type.", localizationBundle: .module)
    }

    let publicKeyCredential: [String: Any] = [
      "id": credentialAssertion.credentialID.base64EncodedString().base64URLFromBase64String(),
      "rawId": credentialAssertion.credentialID.base64EncodedString().base64URLFromBase64String(),
      "type": "public-key",
      "response": [
        "authenticatorData": authenticatorData.base64EncodedString().base64URLFromBase64String(),
        "clientDataJSON": credentialAssertion.rawClientDataJSON.base64EncodedString().base64URLFromBase64String(),
        "signature": credentialAssertion.signature.base64EncodedString().base64URLFromBase64String(),
        "userHandle": credentialAssertion.userID.base64EncodedString().base64URLFromBase64String(),
      ],
    ]

    let jsonData = try JSONSerialization.data(
      withJSONObject: publicKeyCredential,
      options: []
    )
    return String(
      data: jsonData,
      encoding: .utf8
    ) ?? ""
  }
  #endif

  @discardableResult @MainActor
  func handleRedirectCallbackUrl(
    _ url: URL,
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil
  ) async throws -> TransferFlowResult {
    if let nonce = ExternalAuthUtils.nonceFromCallbackUrl(url: url) {
      let updatedSignIn = try await reload(rotatingTokenNonce: nonce)
      if let error = updatedSignIn.firstFactorVerification?.error {
        throw error
      }
      return .signIn(updatedSignIn)
    } else {
      let signIn = try await reload()
      if signIn.status.isUnknown {
        if !(transferable && signIn.needsTransferToSignUp), let error = signIn.firstFactorVerification?.error {
          throw error
        }
        return .signIn(signIn)
      }
      let result = try await signIn.handleTransferFlow(
        transferable: transferable,
        unsafeMetadata: unsafeMetadata
      )
      switch result {
      case .signIn(let signIn):
        if let error = signIn.firstFactorVerification?.error {
          throw error
        }
      case .signUp(let signUp):
        if let verification = signUp.verifications.first(where: { $0.key == "external_account" })?.value,
           let error = verification.error
        {
          throw error
        }
      }
      return result
    }
  }

  @MainActor
  func handleTransferFlow(
    transferable: Bool = true,
    unsafeMetadata: JSON? = nil,
    firstName: String? = nil,
    lastName: String? = nil
  ) async throws -> TransferFlowResult {
    if needsTransferToSignUp == true, transferable {
      let transport = try Clerk.currentDependencies.transport
      let signUp = try await transport.send(SignUpAPI.create(params: .init(
        firstName: firstName,
        lastName: lastName,
        unsafeMetadata: unsafeMetadata,
        transfer: true
      ))).value.response
      return .signUp(signUp)
    } else {
      return .signIn(self)
    }
  }

  var needsTransferToSignUp: Bool {
    firstFactorVerification?.status == .transferable || secondFactorVerification?.status == .transferable
  }

  var oauthHandOffUrl: URL? {
    guard firstFactorVerification?.status == .unverified,
          let redirectUrl = firstFactorVerification?.externalVerificationRedirectUrl
    else {
      return nil
    }
    return URL(string: redirectUrl)
  }

  var usesPasskeyAsSecondFactor: Bool {
    let needsSecondFactor = status == .needsSecondFactor || status == .needsClientTrust
    let supportsPasskey = supportedSecondFactors?.contains(where: { $0.strategy == .passkey }) == true
    return needsSecondFactor && supportsPasskey
  }

  package func identifyingFirstFactor(for strategy: String) -> Factor? {
    supportedFirstFactors?.first(where: { factor in
      factor.strategy.rawValue == strategy && factor.safeIdentifier == identifier
    })
  }

  package func identifyingFirstFactor(for strategy: String, matching identifier: String) -> Factor? {
    supportedFirstFactors?.first(where: { factor in
      factor.strategy.rawValue == strategy && factor.safeIdentifier == identifier
    })
  }

  func identifyingSecondFactor(for strategy: String) -> Factor? {
    supportedSecondFactors?.first(where: { factor in
      factor.strategy.rawValue == strategy && factor.safeIdentifier == identifier
    })
  }
}
