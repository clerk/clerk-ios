@testable import ClerkKit
import ConcurrencyExtras
import Foundation
import Testing

@MainActor
@Suite(.serialized)
struct SignUpTests {
  private let transport = FakeTransport.mockDefaults()

  init() {
    configureClerkForTesting()
  }

  private func useTransport(keychain: (any KeychainStorage)? = nil) {
    Clerk.shared.dependencies = MockDependencyContainer(
      apiClient: createMockAPIClient(),
      transport: transport,
      keychain: keychain
    )
  }

  struct ReloadScenario: Codable, Equatable {
    let rotatingTokenNonce: String?
  }

  @Test
  func updatePatchesSignUpFields() async throws {
    let signUp = SignUp.mock

    useTransport()

    _ = try await signUp.update(firstName: "John", lastName: "Doe", legalAccepted: true)

    let call = try #require(transport.calls.last)
    #expect(call.method == .patch)
    #expect(call.path == "/v1/client/sign_ups/\(signUp.id)")
    #expect(call.body?["first_name"]?.stringValue == "John")
    #expect(call.body?["last_name"]?.stringValue == "Doe")
    #expect(call.body?["legal_accepted"]?.boolValue == true)
  }

  @Test
  func sendEmailLinkPreparesEmailLinkVerification() async throws {
    let keychain = InMemoryKeychain()
    let signUp = SignUp.mock

    useTransport(keychain: keychain)
    let magicLinkStore = Clerk.shared.dependencies.magicLinkStore

    _ = try await signUp.sendEmailLink()

    let call = try #require(transport.calls.last)
    #expect(call.path == "/v1/client/sign_ups/\(signUp.id)/prepare_verification")
    #expect(call.body?["strategy"]?.stringValue.map(FactorStrategy.init(rawValue:)) == .emailLink)
    #expect(call.body?["email_address_id"] == nil)
    #expect(call.body?["redirect_uri"]?.stringValue == Clerk.shared.options.redirectConfig.redirectUrl)
    #expect(call.body?["code_challenge_method"]?.stringValue == PKCE.codeChallengeMethod)
    #expect(call.body?["code_challenge"]?.stringValue?.isEmpty == false)

    let pendingFlow = try #require(try magicLinkStore.load())
    #expect(pendingFlow.kind == .signUp)
    #expect(pendingFlow.flowId == signUp.id)
    #expect(pendingFlow.codeVerifier.isEmpty == false)
  }

  @Test
  func sendEmailLinkSavesPendingFlowBeforePrepare() async throws {
    let keychain = InMemoryKeychain()
    let signUp = SignUp.mock
    transport.stub(SignUpAPI.prepareVerification(signUpId: FakeTransport.anyPathSegment, params: .init(strategy: .emailLink))) { _ in
      throw ClerkClientError(message: "Prepare failed.")
    }

    useTransport(keychain: keychain)
    let magicLinkStore = Clerk.shared.dependencies.magicLinkStore

    await #expect(throws: ClerkClientError.self) {
      try await signUp.sendEmailLink()
    }
    let pendingFlow = try #require(try magicLinkStore.load())
    #expect(pendingFlow.kind == .signUp)
    #expect(pendingFlow.flowId == signUp.id)
    #expect(pendingFlow.codeVerifier.isEmpty == false)
  }

  @Test
  func sendEmailLinkDoesNotPrepareWhenSavingPendingFlowFails() async throws {
    let signUp = SignUp.mock

    useTransport(keychain: SetFailingKeychain())

    await #expect(throws: SetFailingKeychain.Failure.self) {
      try await signUp.sendEmailLink()
    }
    #expect(!transport.calls.contains { $0.path.hasSuffix("/prepare_verification") })
  }

  @Test(arguments: ["verification_code_rate_limit_exceeded", "too_many_requests"])
  func sendEmailLinkRestoresEarlierFlowWhenServerRateLimitsPrepare(code: String) async throws {
    let signUp = SignUp.mock
    let rejection = ClerkAPIError(code: code, statusCode: 429)
    transport.stub(SignUpAPI.prepareVerification(signUpId: FakeTransport.anyPathSegment, params: .init(strategy: .emailLink))) { _ in
      throw rejection
    }

    useTransport(keychain: InMemoryKeychain())
    let magicLinkStore = Clerk.shared.dependencies.magicLinkStore
    try magicLinkStore.save(kind: .signUp, flowId: signUp.id, codeVerifier: "earlier_verifier")
    let earlierFlow = try #require(try magicLinkStore.load())

    await #expect(throws: rejection) {
      try await signUp.sendEmailLink()
    }

    #expect(try magicLinkStore.load() == earlierFlow)
  }

  @Test
  func sendEmailLinkLeavesNoFlowWhenServerRateLimitsPrepareWithNoEarlierFlow() async throws {
    let signUp = SignUp.mock
    transport.stub(SignUpAPI.prepareVerification(signUpId: FakeTransport.anyPathSegment, params: .init(strategy: .emailLink))) { _ in
      throw ClerkAPIError(code: "verification_code_rate_limit_exceeded", statusCode: 429)
    }

    useTransport(keychain: InMemoryKeychain())
    let magicLinkStore = Clerk.shared.dependencies.magicLinkStore

    await #expect(throws: ClerkAPIError.self) {
      try await signUp.sendEmailLink()
    }

    #expect(try magicLinkStore.load() == nil)
  }

  @Test(arguments: [
    ClerkAPIError(code: "action_blocked", statusCode: 403),
    ClerkAPIError(code: "dev_monthly_email_limit_exceeded", statusCode: 400),
    ClerkAPIError(code: "internal_clerk_error", statusCode: 500),
  ])
  func sendEmailLinkKeepsNewFlowWhenPrepareMayHaveReplacedTheChallenge(failure: ClerkAPIError) async throws {
    let signUp = SignUp.mock
    transport.stub(SignUpAPI.prepareVerification(signUpId: FakeTransport.anyPathSegment, params: .init(strategy: .emailLink))) { _ in
      throw failure
    }

    useTransport(keychain: InMemoryKeychain())
    let magicLinkStore = Clerk.shared.dependencies.magicLinkStore
    try magicLinkStore.save(kind: .signUp, flowId: signUp.id, codeVerifier: "earlier_verifier")

    await #expect(throws: ClerkAPIError.self) {
      try await signUp.sendEmailLink()
    }

    let pendingFlow = try #require(try magicLinkStore.load())
    #expect(pendingFlow.codeVerifier != "earlier_verifier")
  }

  @Test
  func overlappingSendEmailLinksStoreTheVerifierForTheChallengeTheServerKept() async throws {
    let signUp = SignUp.mock
    let server = EmailLinkPrepareServer()
    transport.stub(SignUpAPI.prepareVerification(signUpId: FakeTransport.anyPathSegment, params: .init(strategy: .emailLink))) { call in
      await server.prepare(call.body)
      return ClientResponse(response: signUp, client: nil)
    }

    useTransport(keychain: InMemoryKeychain())
    let magicLinkStore = Clerk.shared.dependencies.magicLinkStore

    try await server.overlap {
      _ = try await signUp.sendEmailLink()
    } with: {
      _ = try await signUp.sendEmailLink()
    }

    #expect(server.receivedChallenges.count == 2)
    let pendingFlow = try #require(try magicLinkStore.load())
    #expect(PKCE.challenge(for: pendingFlow.codeVerifier) == server.keptChallenge)
  }

  @Test
  func sendEmailCodePreparesEmailCodeVerification() async throws {
    let signUp = SignUp.mock

    useTransport()

    _ = try await signUp.sendEmailCode()

    let call = try #require(transport.calls.last)
    #expect(call.path == "/v1/client/sign_ups/\(signUp.id)/prepare_verification")
    #expect(call.body?["strategy"]?.stringValue.map(FactorStrategy.init(rawValue:)) == .emailCode)
  }

  @Test
  func sendPhoneCodePreparesPhoneCodeVerification() async throws {
    let signUp = SignUp.mock

    useTransport()

    _ = try await signUp.sendPhoneCode()

    let call = try #require(transport.calls.last)
    #expect(call.path == "/v1/client/sign_ups/\(signUp.id)/prepare_verification")
    #expect(call.body?["strategy"]?.stringValue.map(FactorStrategy.init(rawValue:)) == .phoneCode)
  }

  @Test
  func verifyEmailCodeAttemptsEmailCodeVerification() async throws {
    let signUp = SignUp.mock

    useTransport()

    _ = try await signUp.verifyEmailCode("123456")

    let call = try #require(transport.calls.last)
    #expect(call.path == "/v1/client/sign_ups/\(signUp.id)/attempt_verification")
    #expect(call.body?["strategy"]?.stringValue.map(FactorStrategy.init(rawValue:)) == .emailCode)
    #expect(call.body?["code"]?.stringValue == "123456")
  }

  @Test
  func verifyPhoneCodeAttemptsPhoneCodeVerification() async throws {
    let signUp = SignUp.mock

    useTransport()

    _ = try await signUp.verifyPhoneCode("654321")

    let call = try #require(transport.calls.last)
    #expect(call.path == "/v1/client/sign_ups/\(signUp.id)/attempt_verification")
    #expect(call.body?["strategy"]?.stringValue.map(FactorStrategy.init(rawValue:)) == .phoneCode)
    #expect(call.body?["code"]?.stringValue == "654321")
  }

  @Test(
    arguments: [
      ReloadScenario(rotatingTokenNonce: nil),
      ReloadScenario(rotatingTokenNonce: "test_nonce"),
    ]
  )
  func reloadFetchesSignUpWithNonce(
    scenario: ReloadScenario
  ) async throws {
    let signUp = SignUp.mock

    useTransport()

    _ = try await signUp.reload(rotatingTokenNonce: scenario.rotatingTokenNonce)

    let call = try #require(transport.calls.last)
    #expect(call.method == .get)
    #expect(call.path == "/v1/client/sign_ups/\(signUp.id)")
    #expect(call.query.first { $0.name == "rotating_token_nonce" }?.value == scenario.rotatingTokenNonce)
  }

  @Test
  func redirectCallbackWithNonceTransfersToSignInWhenTheExternalAccountExists() async throws {
    let signUp = SignUp.mock
    var reloadedSignUp = SignUp.mock
    reloadedSignUp.verifications = [
      "external_account": Verification(
        status: .transferable,
        error: ClerkAPIError(code: "external_account_exists", message: "This external account already exists.")
      ),
    ]

    let getCaptured = LockIsolated<(String, String?)?>(nil)
    transport.stubSignUpGet { id, nonce in
      getCaptured.setValue((id, nonce))
      return reloadedSignUp
    }

    let createCaptured = LockIsolated<JSON?>(nil)
    transport.stubSignInCreate { params in
      createCaptured.setValue(params)
      return .mock
    }

    useTransport()

    let callbackURL = try #require(URL(string: "myapp://callback?rotating_token_nonce=test_nonce"))
    let result = try await signUp.handleRedirectCallbackUrl(callbackURL)

    let getParams = try #require(getCaptured.value)
    #expect(getParams.0 == signUp.id)
    #expect(getParams.1 == "test_nonce")
    #expect(createCaptured.value?["transfer"]?.boolValue == true)

    switch result {
    case .signIn(let signIn):
      #expect(signIn == .mock)
    case .signUp:
      Issue.record("Expected sign-in result.")
    }
  }

  @Test
  func redirectCallbackWithNonceThrowsTheExternalAccountError() async throws {
    let signUp = SignUp.mock
    var reloadedSignUp = SignUp.mock
    reloadedSignUp.verifications = [
      "external_account": Verification(
        status: .failed,
        error: ClerkAPIError(code: "oauth_access_denied", message: "Access denied.")
      ),
    ]
    transport.stubSignUpGet { _, _ in reloadedSignUp }

    useTransport()

    let callbackURL = try #require(URL(string: "myapp://callback?rotating_token_nonce=test_nonce"))
    await #expect(throws: ClerkAPIError.self) {
      try await signUp.handleRedirectCallbackUrl(callbackURL)
    }
  }
}

extension FakeTransport {
  fileprivate func stubSignUpGet(_ get: @escaping @MainActor (_ signUpId: String, _ rotatingTokenNonce: String?) async throws -> SignUp) {
    stub(SignUpAPI.get(signUpId: FakeTransport.anyPathSegment, params: .init())) { call in
      let nonce = call.query.first { $0.name == "rotating_token_nonce" }?.value
      return try await ClientResponse(response: get(String(call.path.split(separator: "/")[3]), nonce), client: nil)
    }
  }
}
