#if os(iOS)

@testable import ClerkKit
@testable import ClerkKitUI
import Testing

@MainActor
struct SignInFactorSelectionTests {
  init() {
    configureClerkForTesting()
  }

  @Test
  func startScreenLeavesAnUnrecognizedStatusToNavigationInsteadOfStartingEnterpriseSSO() {
    Clerk.shared.environment = .mock

    let signIn = SignIn(
      id: "sign_in_123",
      status: .init(rawValue: "needs_protect_check"),
      supportedFirstFactors: [Factor(strategy: .enterpriseSSO)]
    )

    #expect(!AuthStartView.startsEnterpriseSSO(signIn))
  }

  @Test
  func startScreenStartsEnterpriseSSOForARecognizedStatus() {
    Clerk.shared.environment = .mock

    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      supportedFirstFactors: [Factor(strategy: .enterpriseSSO)]
    )

    #expect(AuthStartView.startsEnterpriseSSO(signIn))
  }

  @Test
  func startingFirstFactorUsesPreferenceOverPreparedVerificationStrategy() {
    var environment = Clerk.Environment.mock
    environment.displayConfig.preferredSignInStrategy = .password
    Clerk.shared.environment = environment

    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "user@example.com",
      supportedFirstFactors: [
        .mockPassword,
        .mockEmailCode,
      ],
      firstFactorVerification: Verification(
        status: .unverified,
        strategy: .emailCode
      )
    )

    #expect(signIn.startingFirstFactor?.strategy == .password)
  }

  @Test
  func startingFirstFactorDoesNotMatchMissingIdentifierToMissingSafeIdentifier() {
    var environment = Clerk.Environment.mock
    environment.displayConfig.preferredSignInStrategy = .otp
    Clerk.shared.environment = environment

    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: nil,
      supportedFirstFactors: [
        Factor(strategy: .password),
        Factor(
          strategy: .emailCode,
          emailAddressId: "ema_123",
          safeIdentifier: "user@example.com"
        ),
      ]
    )

    #expect(signIn.startingFirstFactor?.strategy == .emailCode)
  }

  @Test
  func startingFirstFactorPrefersPasswordWhenPasswordIsPreferred() {
    var environment = Clerk.Environment.mock
    environment.displayConfig.preferredSignInStrategy = .password
    Clerk.shared.environment = environment

    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "user@example.com",
      supportedFirstFactors: [
        .mockPassword,
        .mockEmailCode,
        .mockEmailLink,
      ]
    )

    #expect(signIn.startingFirstFactor?.strategy == .password)
  }

  @Test
  func startingFirstFactorChoosesMatchingEmailLinkWhenPasswordIsPreferredAndPasswordIsUnavailable() {
    var environment = Clerk.Environment.mock
    environment.displayConfig.preferredSignInStrategy = .password
    Clerk.shared.environment = environment

    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "user@example.com",
      supportedFirstFactors: [
        Factor(
          strategy: .emailLink,
          emailAddressId: "ema_other",
          safeIdentifier: "other@example.com"
        ),
        Factor(
          strategy: .emailCode,
          emailAddressId: "ema_123",
          safeIdentifier: "user@example.com"
        ),
        Factor(
          strategy: .emailLink,
          emailAddressId: "ema_123",
          safeIdentifier: "user@example.com"
        ),
      ]
    )

    let factor = signIn.startingFirstFactor
    #expect(factor?.strategy == .emailLink)
    #expect(factor?.emailAddressId == "ema_123")
  }

  @Test
  func startingFirstFactorDoesNotForceEmailLinkForNonEmailIdentifier() {
    var environment = Clerk.Environment.mock
    environment.displayConfig.preferredSignInStrategy = .otp
    Clerk.shared.environment = environment

    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "username_123",
      supportedFirstFactors: [
        .mockPasskey,
        Factor(
          strategy: .emailLink,
          emailAddressId: "ema_123"
        ),
      ]
    )

    #expect(signIn.startingFirstFactor?.strategy == .passkey)
  }

  @Test
  func startingFirstFactorDoesNotUseUnrelatedEmailLinkForUsernameSignIn() {
    var environment = Clerk.Environment.mock
    environment.displayConfig.preferredSignInStrategy = .password
    Clerk.shared.environment = environment

    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "username_123",
      supportedFirstFactors: [
        Factor(
          strategy: .emailLink,
          emailAddressId: "ema_123"
        ),
        .mockPassword,
      ]
    )

    #expect(signIn.startingFirstFactor?.strategy == .password)
  }

  @Test
  func preferredEmailCodeStartsOnEmailCodeWhenTheEmailHasBothEmailFactors() {
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailLink),
      emailFactor(.emailCode),
    ])

    #expect(signIn.startingFirstFactor?.strategy == .emailLink)
    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == emailFactor(.emailCode))
  }

  @Test
  func preferredEmailCodeKeepsEmailLinkWhenTheEmailHasNoEmailCodeFactor() {
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailLink),
      Factor(strategy: .phoneCode, phoneNumberId: "idn_123", safeIdentifier: "+15555550100"),
    ])

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == emailFactor(.emailLink))
  }

  @Test
  func preferredEmailCodeKeepsPasswordWhenPasswordIsPreferred() {
    let signIn = emailSignIn(
      preferredSignInStrategy: .password,
      supportedFirstFactors: [
        emailFactor(.emailLink),
        emailFactor(.emailCode),
        .mockPassword,
      ]
    )

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode)?.strategy == .password)
  }

  @Test(arguments: [Clerk.Environment.DisplayConfig.PreferredSignInStrategy.otp, .password])
  func preferredEmailCodeKeepsPasskey(
    preferredSignInStrategy: Clerk.Environment.DisplayConfig.PreferredSignInStrategy
  ) {
    let signIn = emailSignIn(
      preferredSignInStrategy: preferredSignInStrategy,
      supportedFirstFactors: [
        emailFactor(.emailLink),
        emailFactor(.emailCode),
        .mockPasskey,
      ]
    )

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode)?.strategy == .passkey)
  }

  @Test
  func preferredEmailCodeKeepsPhoneCodeForAPhoneNumberSignIn() {
    let phoneCodeFactor = Factor(strategy: .phoneCode, phoneNumberId: "idn_123", safeIdentifier: "+15555550100")
    let signIn = emailSignIn(
      identifier: "+15555550100",
      supportedFirstFactors: [
        emailFactor(.emailLink),
        emailFactor(.emailCode),
        phoneCodeFactor,
      ]
    )

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == phoneCodeFactor)
  }

  @Test
  func preferredEmailLinkStartsOnEmailLinkWhenTheDefaultIsEmailCode() {
    let emailLinkWithoutSafeIdentifier = Factor(strategy: .emailLink, emailAddressId: "ema_123")
    let signIn = emailSignIn(supportedFirstFactors: [
      emailLinkWithoutSafeIdentifier,
      emailFactor(.emailCode),
    ])

    #expect(signIn.startingFirstFactor?.strategy == .emailCode)
    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailLink) == emailLinkWithoutSafeIdentifier)
  }

  @Test
  func preferredEmailLinkKeepsEmailLinkWhenItIsAlreadyTheDefault() {
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailCode),
      emailFactor(.emailLink),
    ])

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailLink) == emailFactor(.emailLink))
  }

  @Test(arguments: [FactorStrategy.password, .phoneCode, .unknown("email_code")])
  func aPreferenceThatIsNotAnEmailStrategyKeepsTheDefault(preferredEmailStrategy: FactorStrategy) {
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailLink),
      emailFactor(.emailCode),
      .mockPassword,
      Factor(strategy: .phoneCode, phoneNumberId: "idn_123", safeIdentifier: "+15555550100"),
    ])

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: preferredEmailStrategy) == emailFactor(.emailLink))
  }

  @Test(arguments: [Clerk.Environment.DisplayConfig.PreferredSignInStrategy.otp, .password])
  func noPreferredEmailStrategyKeepsTheDefault(
    preferredSignInStrategy: Clerk.Environment.DisplayConfig.PreferredSignInStrategy
  ) {
    let signIn = emailSignIn(
      preferredSignInStrategy: preferredSignInStrategy,
      supportedFirstFactors: [
        emailFactor(.emailCode),
        emailFactor(.emailLink),
      ]
    )

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: nil) == signIn.startingFirstFactor)
    #expect(signIn.startingFirstFactor(preferredEmailStrategy: nil) == emailFactor(.emailLink))
  }

  @Test
  func preferredEmailCodePicksTheEmailCodeFactorOfTheSameEmailAddress() {
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailCode, emailAddressId: "ema_other", safeIdentifier: "other@example.com"),
      emailFactor(.emailLink, emailAddressId: "ema_other", safeIdentifier: "other@example.com"),
      emailFactor(.emailLink),
      emailFactor(.emailCode),
    ])

    #expect(signIn.startingFirstFactor == emailFactor(.emailLink))
    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == emailFactor(.emailCode))
  }

  @Test
  func preferredEmailCodeKeepsEmailLinkWhenOnlyAnotherEmailAddressHasEmailCode() {
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailCode, emailAddressId: "ema_other", safeIdentifier: "other@example.com"),
      emailFactor(.emailLink),
    ])

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == emailFactor(.emailLink))
  }

  @Test
  func preferredEmailCodeMatchesOnSafeIdentifierWhenAnEmailAddressIdIsMissing() {
    let emailCodeWithoutId = emailFactor(.emailCode, emailAddressId: nil)
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailCode, emailAddressId: "", safeIdentifier: "other@example.com"),
      emailFactor(.emailLink),
      emailCodeWithoutId,
    ])

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == emailCodeWithoutId)
  }

  @Test
  func preferredEmailCodeDoesNotMatchOnSafeIdentifierWhenTheEmailAddressIdsDiffer() {
    let signIn = emailSignIn(supportedFirstFactors: [
      emailFactor(.emailLink),
      emailFactor(.emailCode, emailAddressId: "ema_other"),
    ])

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == emailFactor(.emailLink))
  }

  @Test(arguments: [String?.none, ""])
  func preferredEmailCodeDoesNotMatchFactorsThatNameNoEmailAddress(missing: String?) {
    let emailLinkWithoutAddress = emailFactor(.emailLink, emailAddressId: missing, safeIdentifier: missing)
    let signIn = emailSignIn(
      identifier: nil,
      supportedFirstFactors: [
        emailLinkWithoutAddress,
        emailFactor(.emailCode, emailAddressId: missing, safeIdentifier: missing),
      ]
    )

    #expect(signIn.startingFirstFactor(preferredEmailStrategy: .emailCode) == emailLinkWithoutAddress)
  }

  @Test
  func resetPasswordFactorPrefersMatchingEmailCodeFactor() {
    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "user@example.com",
      supportedFirstFactors: [
        Factor(
          strategy: .resetPasswordPhoneCode,
          phoneNumberId: "phone_123",
          safeIdentifier: "+15555550100"
        ),
        Factor(
          strategy: .resetPasswordEmailCode,
          emailAddressId: "email_other",
          safeIdentifier: "other@example.com"
        ),
        Factor(
          strategy: .resetPasswordEmailCode,
          emailAddressId: "email_123",
          safeIdentifier: "user@example.com"
        ),
      ]
    )

    let factor = signIn.resetPasswordFactor

    #expect(factor?.strategy == .resetPasswordEmailCode)
    #expect(factor?.emailAddressId == "email_123")
  }

  @Test
  func alternativeFirstFactorsKeepEmailCodeAndFilterResetPasswordFactors() {
    let passwordFactor = Factor(strategy: .password)
    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "user@example.com",
      supportedFirstFactors: [
        passwordFactor,
        Factor(
          strategy: .emailCode,
          emailAddressId: "email_123",
          safeIdentifier: "user@example.com"
        ),
        Factor(
          strategy: .resetPasswordEmailCode,
          emailAddressId: "email_123",
          safeIdentifier: "user@example.com"
        ),
      ]
    )

    let factors = signIn.alternativeFirstFactors(currentFactor: passwordFactor)

    #expect(factors.map(\.strategy) == [.emailCode])
    #expect(factors.first?.emailAddressId == "email_123")
  }

  @Test
  func alternativeFirstFactorsKeepCodeAlternativesAndFilterNonInlineMethods() {
    let passwordFactor = Factor(strategy: .password)
    let signIn = SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: "user@example.com",
      supportedFirstFactors: [
        passwordFactor,
        Factor(
          strategy: .emailCode,
          emailAddressId: "email_123",
          safeIdentifier: "user@example.com"
        ),
        Factor(
          strategy: .phoneCode,
          phoneNumberId: "phone_123",
          safeIdentifier: "+15555550100"
        ),
        Factor(
          strategy: .resetPasswordEmailCode,
          emailAddressId: "email_123",
          safeIdentifier: "user@example.com"
        ),
        Factor(strategy: .oauth(.google)),
        Factor(strategy: .enterpriseSSO),
        Factor(strategy: .saml),
      ]
    )

    let strategies = signIn.alternativeFirstFactors(currentFactor: passwordFactor).map(\.strategy)

    #expect(strategies.contains(.emailCode))
    #expect(strategies.contains(.phoneCode))
    #expect(!strategies.contains(.password))
    #expect(!strategies.contains(.resetPasswordEmailCode))
    #expect(!strategies.contains(.oauth(.google)))
    #expect(!strategies.contains(.enterpriseSSO))
    #expect(!strategies.contains(.saml))
  }

  private func emailSignIn(
    preferredSignInStrategy: Clerk.Environment.DisplayConfig.PreferredSignInStrategy = .otp,
    identifier: String? = "user@example.com",
    supportedFirstFactors: [Factor]
  ) -> SignIn {
    var environment = Clerk.Environment.mock
    environment.displayConfig.preferredSignInStrategy = preferredSignInStrategy
    Clerk.shared.environment = environment

    return SignIn(
      id: "sign_in_123",
      status: .needsFirstFactor,
      identifier: identifier,
      supportedFirstFactors: supportedFirstFactors
    )
  }

  private func emailFactor(
    _ strategy: FactorStrategy,
    emailAddressId: String? = "ema_123",
    safeIdentifier: String? = "user@example.com"
  ) -> Factor {
    Factor(strategy: strategy, emailAddressId: emailAddressId, safeIdentifier: safeIdentifier)
  }
}

#endif
