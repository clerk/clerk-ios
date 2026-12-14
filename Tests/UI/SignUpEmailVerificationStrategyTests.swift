#if os(iOS)

@testable import ClerkKit
@testable import ClerkKitUI
import Testing

@MainActor
struct SignUpEmailVerificationStrategyTests {
  init() {
    configureClerkForTesting()
  }

  @Test
  func returnsEmailLinkWhenVerificationHasEmailLinkStrategy() {
    let signUp = SignUp(
      id: "sign_up_123",
      status: .missingRequirements,
      requiredFields: [.emailAddress],
      optionalFields: [],
      missingFields: [],
      unverifiedFields: [.emailAddress],
      verifications: ["email_address": Verification(status: .unverified, strategy: .emailLink)],
      emailAddress: "test@example.com",
      passwordEnabled: false,
      abandonAt: .distantFuture
    )

    #expect(signUp.emailVerificationStrategy() == .emailLink)
    #expect(signUp.emailVerificationStrategy(preferredEmailStrategy: .emailCode) == .emailLink)
  }

  @Test
  func returnsEmailCodeWhenVerificationHasEmailCodeStrategy() {
    let signUp = SignUp(
      id: "sign_up_123",
      status: .missingRequirements,
      requiredFields: [.emailAddress],
      optionalFields: [],
      missingFields: [],
      unverifiedFields: [.emailAddress],
      verifications: ["email_address": Verification(status: .unverified, strategy: .emailCode)],
      emailAddress: "test@example.com",
      passwordEnabled: false,
      abandonAt: .distantFuture
    )

    #expect(signUp.emailVerificationStrategy() == .emailCode)
    #expect(signUp.emailVerificationStrategy(preferredEmailStrategy: .emailLink) == .emailCode)
  }

  @Test
  func returnsEmailLinkWhenEnvironmentHasEmailLinkVerification() {
    var environment = Clerk.Environment.mock
    environment.userSettings.attributes["email_address"]?.verifications = ["email_link"]
    Clerk.shared.environment = environment

    let signUp = SignUp(
      id: "sign_up_123",
      status: .missingRequirements,
      requiredFields: [.emailAddress],
      optionalFields: [],
      missingFields: [],
      unverifiedFields: [.emailAddress],
      verifications: [:],
      emailAddress: "test@example.com",
      passwordEnabled: false,
      abandonAt: .distantFuture
    )

    #expect(signUp.emailVerificationStrategy() == .emailLink)
    #expect(signUp.emailVerificationStrategy(preferredEmailStrategy: .emailCode) == .emailLink)
  }

  @Test
  func defaultsToEmailCodeWhenNoVerificationInfo() {
    Clerk.shared.environment = .mock

    let signUp = SignUp(
      id: "sign_up_123",
      status: .missingRequirements,
      requiredFields: [.emailAddress],
      optionalFields: [],
      missingFields: [],
      unverifiedFields: [.emailAddress],
      verifications: [:],
      emailAddress: "test@example.com",
      passwordEnabled: false,
      abandonAt: .distantFuture
    )

    #expect(signUp.emailVerificationStrategy() == .emailCode)
    #expect(signUp.emailVerificationStrategy(preferredEmailStrategy: .emailLink) == .emailCode)
  }

  @Test(arguments: [FactorStrategy.emailCode, .emailLink, .password])
  func preferredStrategyRoutesSignUpWhenAvailable(preference: FactorStrategy) {
    var environment = Clerk.Environment.mock
    environment.userSettings.attributes["email_address"]?.verifications = ["email_link", "email_code"]
    Clerk.shared.environment = environment
    let signUp = SignUp(
      id: "sign_up_123", status: .missingRequirements,
      requiredFields: [.emailAddress], optionalFields: [], missingFields: [],
      unverifiedFields: [.emailAddress], verifications: [:],
      emailAddress: "test@example.com", passwordEnabled: false, abandonAt: .distantFuture
    )
    let navigation = AuthNavigation(preferredEmailStrategy: preference)
    navigation.setToStepForStatus(signUp: signUp)
    let expected: AuthView.Destination = preference == .emailCode
      ? .signUpCode(.email("test@example.com")) : .signUpEmailLink
    #expect(navigation.path == [expected])
  }
}

#endif
