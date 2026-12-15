#if os(iOS)

@testable import ClerkKit
@testable import ClerkKitUI
import SwiftUI
import Testing
import UIKit

@MainActor
@Suite(.serialized)
struct EmailLinkReappearTests {
  @Test
  func clientTrustSendsANewLinkAfterAnotherMethodSentACode() async throws {
    let codeIdentifier = SignIn.mock.id + "sam@clerk.dev"
    let lastSent = try await EmailLinkHarness.runUntilNoOtherSuiteReplacesClerk { harness in
      try await harness.layout { harness.codeLimiter.lastCodeSentIdentifier != nil }

      EmailLinkHarness.setSecondFactorVerification(Verification(status: .unverified, strategy: .emailCode))
      harness.codeLimiter.recordCodeSent(for: codeIdentifier)
      try await harness.useAnotherMethodAndComeBack()
      try await harness.layout { harness.codeLimiter.lastCodeSentIdentifier != codeIdentifier }

      return harness.codeLimiter.lastCodeSentIdentifier
    }

    #expect(lastSent != codeIdentifier)
  }

  @Test
  func clientTrustKeepsTheLinkWhenTheUserReturnsWithoutChoosingAnotherMethod() async throws {
    let sends = try await EmailLinkHarness.runUntilNoOtherSuiteReplacesClerk { harness in
      try await harness.layout { harness.codeLimiter.lastCodeSentIdentifier != nil }

      try await harness.useAnotherMethodAndComeBack()
      try await harness.layout { false }

      return harness.linkSends()
    }

    #expect(sends == 1)
  }

  @Test
  func clientTrustShowsNoErrorWhenTheUserLeavesWhileTheLinkIsSending() async throws {
    let (sends, presentsError) = try await EmailLinkHarness.runUntilNoOtherSuiteReplacesClerk(firstSendHangs: true) { harness in
      try await harness.layout { harness.linkSends() == 1 }

      try await harness.useAnotherMethodAndComeBack()
      try await harness.layout { harness.linkSends() == 2 }
      try await harness.layout { harness.presentsError }

      return (harness.linkSends(), harness.presentsError)
    }

    #expect(sends == 2)
    #expect(!presentsError)
  }
}

@MainActor
private final class EmailLinkHarness {
  static let factor = Factor(strategy: .emailLink, emailAddressId: "ema_123", safeIdentifier: "sam@clerk.dev")

  let transport = FakeTransport.mockDefaults()
  let codeLimiter = CodeLimiter()
  let navigation = AuthNavigation()
  private let clerk: Clerk
  private var window: UIWindow?

  static func runUntilNoOtherSuiteReplacesClerk<Result>(
    firstSendHangs: Bool = false,
    _ attempt: (EmailLinkHarness) async throws -> Result
  ) async throws -> Result {
    for _ in 0 ..< 20 {
      let harness = EmailLinkHarness(firstSendHangs: firstSendHangs)
      let result = try await attempt(harness)
      let clerkStayedInstalled = harness.clerkStayedInstalled
      harness.hide()
      if clerkStayedInstalled {
        return result
      }
    }
    Issue.record("Another suite replaced Clerk.shared during every attempt.")
    throw CancellationError()
  }

  private init(firstSendHangs: Bool) {
    configureClerkForTesting()
    clerk = Clerk.shared
    clerk.dependencies = MockDependencyContainer(
      apiClient: APIClient(baseURL: URL(string: "https://mock.clerk.accounts.dev")!, runtimeScope: clerk.runtimeScope),
      transport: transport
    )
    var sends = 0
    transport.stub(SignInAPI.prepareSecondFactor(signInId: FakeTransport.anyPathSegment, params: .init(strategy: .phoneCode))) { _ in
      sends += 1
      if firstSendHangs, sends == 1 {
        try await Task.sleep(for: .seconds(30))
      }
      Self.setSecondFactorVerification(Verification(status: .unverified, strategy: .emailLink))
      return ClientResponse(response: Clerk.shared.client!.signIn!, client: nil)
    }
    Self.setSecondFactorVerification(nil)
    show()
  }

  static func setSecondFactorVerification(_ verification: Verification?) {
    var signIn = SignIn.mock
    signIn.secondFactorVerification = verification
    var client = Client.mockSignedOut
    client.signIn = signIn
    Clerk.shared.setClientFromIdentityController(client)
  }

  func linkSends() -> Int {
    transport.calls.count { $0.path.hasSuffix("/prepare_second_factor") }
  }

  var presentsError: Bool {
    window?.rootViewController?.presentedViewController != nil
  }

  func useAnotherMethodAndComeBack() async throws {
    navigation.path.append(.signInClientTrustUseAnotherMethod(currentFactor: Self.factor))
    try await layout { false }
    navigation.path = []
  }

  func layout(until condition: () -> Bool) async throws {
    for _ in 0 ..< 100 where !condition() {
      window?.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  private var clerkStayedInstalled: Bool {
    Clerk.shared === clerk && clerk.dependencies.transport as AnyObject === transport
  }

  private func show() {
    let view = EmailLinkNavigationHost(navigation: navigation, factor: Self.factor)
      .environment(clerk)
      .environment(navigation)
      .environment(AuthState())
      .environment(codeLimiter)
      .transaction { $0.disablesAnimations = true }
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    window.rootViewController = UIHostingController(rootView: view)
    window.isHidden = false
    self.window = window
  }

  private func hide() {
    window?.isHidden = true
    window?.rootViewController = nil
    window = nil
  }
}

private struct EmailLinkNavigationHost: View {
  @Bindable var navigation: AuthNavigation
  let factor: Factor

  var body: some View {
    NavigationStack(path: $navigation.path) {
      EmailLinkVerificationView(mode: .signInClientTrust(factor))
        .navigationDestination(for: AuthView.Destination.self) { _ in
          Text(verbatim: "Another method")
        }
    }
  }
}

#endif
