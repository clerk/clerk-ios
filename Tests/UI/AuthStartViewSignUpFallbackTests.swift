#if os(iOS) || os(macOS)

@testable import ClerkKit
@testable import ClerkKitUI
import Testing

@MainActor
struct AuthStartViewSignUpFallbackTests {
  private nonisolated static let attributes: [AuthStartView.IdentifierAttribute] = [
    .emailAddress,
    .phoneNumber,
    .username,
  ]

  private func environment(
    _ attribute: AuthStartView.IdentifierAttribute,
    enabled: Bool,
    usedForFirstFactor: Bool
  ) -> Clerk.Environment {
    var environment = Clerk.Environment.mock
    environment.userSettings.attributes = [:]
    environment.userSettings.attributes[attribute.key] = .init(
      enabled: enabled,
      required: false,
      usedForFirstFactor: usedForFirstFactor,
      firstFactors: [],
      usedForSecondFactor: false,
      secondFactors: [],
      verifications: [],
      verifyAtSignUp: false
    )
    return environment
  }

  @Test(arguments: attributes)
  func signUpAcceptsAnIdentifierEnabledForSignUp(_ attribute: AuthStartView.IdentifierAttribute) {
    let environment = environment(attribute, enabled: true, usedForFirstFactor: true)

    #expect(AuthStartView.signUpAccepts(attribute, environment: environment))
  }

  @Test(arguments: attributes)
  func signUpAcceptsAnIdentifierEnabledForSignUpButNotSignIn(_ attribute: AuthStartView.IdentifierAttribute) {
    let environment = environment(attribute, enabled: true, usedForFirstFactor: false)

    #expect(AuthStartView.signUpAccepts(attribute, environment: environment))
  }

  @Test(arguments: attributes)
  func signUpRejectsASignInOnlyIdentifier(_ attribute: AuthStartView.IdentifierAttribute) {
    let environment = environment(attribute, enabled: false, usedForFirstFactor: true)

    #expect(!AuthStartView.signUpAccepts(attribute, environment: environment))
  }

  @Test
  func signUpRejectsAnEmailWhenOnlyUsernameIsEnabledForSignUp() {
    let environment = environment(.username, enabled: true, usedForFirstFactor: true)

    #expect(!AuthStartView.signUpAccepts(.emailAddress, environment: environment))
  }
}

#endif
