@testable import ClerkKit
import ConcurrencyExtras
import Foundation
import Testing

struct HostedAuthProtocolTests {
  @Test
  func modeUsesHostedAuthProtocolValues() {
    #expect(HostedAuthMode.signIn.rawValue == "sign-in")
    #expect(HostedAuthMode.signUp.rawValue == "sign-up")
  }

  @Test
  func hostedAuthResourceRequiresExpectedObjectAndWebOrigin() throws {
    let resource = HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    #expect(try resource.authenticationUrl().absoluteString == resource.url)

    for invalidResource in [
      HostedAuthResource(object: "client", url: resource.url),
      HostedAuthResource(object: "hosted_auth", url: "https:missing-host"),
      HostedAuthResource(object: "hosted_auth", url: "http://accounts.example.com/sign-in"),
      HostedAuthResource(object: "hosted_auth", url: "https://user@accounts.example.com/sign-in"),
      HostedAuthResource(object: "hosted_auth", url: "myapp://callback"),
    ] {
      #expect(throws: ClerkClientError.self) {
        try invalidResource.authenticationUrl()
      }
    }
  }

  @Test
  func generatedStateIsRandomAndNonEmpty() throws {
    let first = try HostedAuthState.generate()
    let second = try HostedAuthState.generate()

    #expect(!first.isEmpty)
    #expect(first != second)
  }

  @Test
  func redirectMatchesSchemeAuthorityPortAndPath() throws {
    let redirect = try HostedAuthRedirect("myapp://expected.example:4242/callback")
    let valid = try #require(URL(string: "myapp://expected.example:4242/callback?state=state_123"))
    #expect(redirect.matches(valid))

    for rawValue in [
      "other://expected.example:4242/callback",
      "myapp://other.example:4242/callback",
      "myapp://expected.example:4243/callback",
      "myapp://expected.example:4242/other",
      "myapp://user@expected.example:4242/callback",
    ] {
      let callback = try #require(URL(string: rawValue))
      #expect(!redirect.matches(callback), "Expected callback to be rejected: \(rawValue)")
    }
  }

  @Test
  func redirectInitRejectsNonCustomSchemeAndMalformedValues() {
    for rawValue in [
      "http://example.com/callback",
      "https://example.com/callback",
      "HTTPS://example.com/callback",
      "",
      "callback-without-scheme",
      "/callback",
      " myapp://callback",
      "myapp://callback ",
      "myapp://callback\n",
    ] {
      #expect(throws: ClerkClientError.self, "Expected redirect to be rejected: \(rawValue)") {
        try HostedAuthRedirect(rawValue)
      }
    }
  }

  @Test
  func tripleSlashRedirectRejectsInjectedOrMissingAuthority() throws {
    let redirect = try HostedAuthRedirect("myapp:///hosted-auth-callback")
    let valid = try #require(URL(string: "myapp:///hosted-auth-callback?state=state_123"))
    let injectedHost = try #require(URL(string: "myapp://attacker/hosted-auth-callback?state=state_123"))
    let missingAuthority = try #require(URL(string: "myapp:/hosted-auth-callback?state=state_123"))

    #expect(redirect.matches(valid))
    #expect(!redirect.matches(injectedHost))
    #expect(!redirect.matches(missingAuthority))
  }

  @Test
  func callbackRequiresExactStateNonceAndCreatedSession() throws {
    let redirect = try HostedAuthRedirect("myapp:///hosted-auth-callback")
    let callbackUrl = try makeHostedAuthCallbackUrl(
      redirectUrl: redirect.rawValue,
      state: "state_123",
      rotatingTokenNonce: "nonce_123",
      createdSessionId: "sess_123"
    )

    let callback = try HostedAuthCallback(url: callbackUrl, redirect: redirect, state: "state_123")
    #expect(callback.rotatingTokenNonce == "nonce_123")
    #expect(callback.createdSessionId == "sess_123")

    #expect(throws: ClerkClientError.self) {
      try HostedAuthCallback(url: callbackUrl, redirect: redirect, state: "other_state")
    }

    let missingNonce = try #require(URL(string: "myapp:///hosted-auth-callback?state=state_123&created_session_id=sess_123"))
    #expect(throws: ClerkClientError.self) {
      try HostedAuthCallback(url: missingNonce, redirect: redirect, state: "state_123")
    }

    let missingCreatedSession = try #require(URL(string: "myapp:///hosted-auth-callback?state=state_123&rotating_token_nonce=nonce_123"))
    #expect(throws: ClerkClientError.self) {
      try HostedAuthCallback(url: missingCreatedSession, redirect: redirect, state: "state_123")
    }

    let duplicateState = try #require(URL(string: "myapp:///hosted-auth-callback?state=state_123&state=state_123&rotating_token_nonce=nonce_123&created_session_id=sess_123"))
    #expect(throws: ClerkClientError.self) {
      try HostedAuthCallback(url: duplicateState, redirect: redirect, state: "state_123")
    }
  }

  @Test
  func callbackStateValidationRejectsMissingDuplicatedAndMismatchedState() throws {
    let redirect = try HostedAuthRedirect("myapp:///hosted-auth-callback")
    let invalidStateQueries = [
      "rotating_token_nonce=nonce_123&created_session_id=sess_123",
      "state=state_123&state=state_123&rotating_token_nonce=nonce_123&created_session_id=sess_123",
      "state=other_state&rotating_token_nonce=nonce_123&created_session_id=sess_123",
    ]

    for query in invalidStateQueries {
      let url = try #require(URL(string: "myapp:///hosted-auth-callback?\(query)"))
      do {
        _ = try HostedAuthCallback(url: url, redirect: redirect, state: "state_123")
        Issue.record("Expected state validation to throw for query: \(query)")
      } catch let error as ClerkClientError {
        #expect(error.message == "Hosted auth callback state was missing or did not match the initiated state.")
      }
    }
  }
}

@MainActor
@Suite(.serialized)
struct HostedAuthFlowTests {
  @Test
  func successRedeemsUpdatesClientAndActivatesOnlyCallbackSession() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let redeemParams = LockIsolated<JSON?>(nil)
    let browserInputs = LockIsolated<HostedAuthBrowserInputs?>(nil)
    let setActiveCall = LockIsolated<HostedAuthSetActiveCall?>(nil)

    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock, .mock2]
    redeemedClient.lastActiveSessionId = Session.mock.id
    var activatedClient = redeemedClient
    activatedClient.lastActiveSessionId = Session.mock2.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { body in
      redeemParams.setValue(body)
      guard let createParams = createParams.value else {
        throw ClerkClientError(message: "Missing create params in test.")
      }
      #expect(PKCE.challenge(for: body?["code_verifier"]?.stringValue ?? "") == createParams["code_challenge"]?.stringValue)
      return hostedAuthRedeemReply(
        client: redeemedClient,
        responseSequence: 1,
        serverDate: Date(timeIntervalSince1970: 200)
      )
    }
    transport.stubSetActive { sessionId, body in
      setActiveCall.setValue(HostedAuthSetActiveCall(sessionId: sessionId, organizationId: body?["active_organization_id"]?.stringValue))
      Clerk.shared.client = activatedClient
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let session = try await Clerk.shared.auth.performHostedAuth(
      mode: .signUp,
      redirectUrl: "myapp:///hosted-auth-callback",
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { url, callbackUrlScheme, prefersEphemeral in
        browserInputs.setValue(HostedAuthBrowserInputs(
          url: url,
          callbackUrlScheme: callbackUrlScheme,
          prefersEphemeralWebBrowserSession: prefersEphemeral
        ))
        guard let state = createParams.value?["state"]?.stringValue else {
          throw ClerkClientError(message: "Missing state in test.")
        }
        return try makeHostedAuthCallbackUrl(
          redirectUrl: "myapp:///hosted-auth-callback",
          state: state,
          rotatingTokenNonce: "nonce_123",
          createdSessionId: Session.mock2.id
        )
      }
    )

    #expect(session.id == Session.mock2.id)
    #expect(Clerk.shared.client == activatedClient)
    #expect(Clerk.shared.identityController.currentDeviceToken == "hosted_auth_test_device_token")
    #expect(try Clerk.shared.dependencies.identityStore.load()?.deviceToken == "hosted_auth_test_device_token")
    #expect(Clerk.shared.lastClientServerFetchDate == Date(timeIntervalSince1970: 200))
    #expect(createParams.value?["redirect_url"]?.stringValue == "myapp:///hosted-auth-callback")
    #expect(createParams.value?["mode"]?.stringValue == HostedAuthMode.signUp.rawValue)
    #expect(redeemParams.value?["rotating_token_nonce"]?.stringValue == "nonce_123")
    #expect(setActiveCall.value == HostedAuthSetActiveCall(sessionId: Session.mock2.id, organizationId: ""))
    #expect(try browserInputs.value == HostedAuthBrowserInputs(
      url: #require(URL(string: "https://accounts.example.com/sign-in")),
      callbackUrlScheme: "myapp",
      prefersEphemeralWebBrowserSession: false
    ))
  }

  @Test
  func successKeepsTheOrganizationTheCreatedSessionStartedIn() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let setActiveCall = LockIsolated<HostedAuthSetActiveCall?>(nil)

    var createdSession = Session.mock2
    createdSession.lastActiveOrganizationId = "org_123"
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock, createdSession]
    redeemedClient.lastActiveSessionId = Session.mock.id
    var activatedClient = redeemedClient
    activatedClient.lastActiveSessionId = createdSession.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      hostedAuthRedeemReply(client: redeemedClient)
    }
    transport.stubSetActive { sessionId, body in
      setActiveCall.setValue(HostedAuthSetActiveCall(sessionId: sessionId, organizationId: body?["active_organization_id"]?.stringValue))
      Clerk.shared.client = activatedClient
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    _ = try await Clerk.shared.auth.performHostedAuth(
      mode: .signIn,
      redirectUrl: "myapp:///hosted-auth-callback",
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { _, _, _ in
        guard let state = createParams.value?["state"]?.stringValue else {
          throw ClerkClientError(message: "Missing state in test.")
        }
        return try makeHostedAuthCallbackUrl(
          redirectUrl: "myapp:///hosted-auth-callback",
          state: state,
          rotatingTokenNonce: "nonce_123",
          createdSessionId: createdSession.id
        )
      }
    )

    #expect(setActiveCall.value == HostedAuthSetActiveCall(sessionId: createdSession.id, organizationId: "org_123"))
  }

  @Test
  func startWhileBrowserOpenCancelsEarlierAttempt() async throws {
    let createCalls = LockIsolated(0)
    let redeemCalls = LockIsolated(0)
    let createParams = LockIsolated<JSON?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createCalls.withValue { $0 += 1 }
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      redeemCalls.withValue { $0 += 1 }
      return hostedAuthRedeemReply(client: redeemedClient)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let auth = Clerk.shared.auth
    let earlierBrowserOpened = AsyncStream<Void>.makeStream()
    let earlierAttempt = Task { @MainActor in
      try await auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          earlierBrowserOpened.continuation.yield()
          try await Task.sleep(for: .seconds(60))
          throw ClerkClientError(message: "The earlier browser was not cancelled.")
        }
      )
    }
    for await _ in earlierBrowserOpened.stream {
      break
    }

    let session = try await auth.performHostedAuth(
      mode: nil,
      redirectUrl: "myapp://callback",
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { _, _, _ in
        try makeHostedAuthCallbackUrl(
          redirectUrl: "myapp://callback",
          state: #require(createParams.value?["state"]?.stringValue),
          rotatingTokenNonce: "nonce_123",
          createdSessionId: Session.mock.id
        )
      }
    )

    await #expect(throws: CancellationError.self) {
      try await earlierAttempt.value
    }
    #expect(session.id == Session.mock.id)
    #expect(createCalls.value == 2)
    #expect(redeemCalls.value == 1)
  }

  @Test
  func startWithInvalidRedirectLeavesEarlierAttemptRunning() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      hostedAuthRedeemReply(client: redeemedClient)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let auth = Clerk.shared.auth
    let gate = ResponseGate()
    let earlierAttempt = Task { @MainActor in
      try await auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          gate.open("browserOpened")
          await gate.wait("browserCanReturn")
          try Task.checkCancellation()
          return try makeHostedAuthCallbackUrl(
            redirectUrl: "myapp://callback",
            state: #require(createParams.value?["state"]?.stringValue),
            rotatingTokenNonce: "nonce_123",
            createdSessionId: Session.mock.id
          )
        }
      )
    }
    await gate.wait("browserOpened")

    await #expect(throws: ClerkClientError.self) {
      try await auth.performHostedAuth(
        mode: nil,
        redirectUrl: "https://example.com/callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          throw ClerkClientError(message: "Unexpected second browser launch.")
        }
      )
    }

    gate.open("browserCanReturn")
    let session = try await earlierAttempt.value
    #expect(session.id == Session.mock.id)
  }

  @Test
  func callerCancellationCancelsTheBrowserWithoutRedeeming() async throws {
    let redeemCalled = LockIsolated(false)
    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { _ in
      HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      redeemCalled.setValue(true)
      return hostedAuthRedeemReply(client: .mock)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let browserOpened = AsyncStream<Void>.makeStream()
    let attempt = Task { @MainActor in
      try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          browserOpened.continuation.yield()
          try await Task.sleep(for: .seconds(60))
          throw ClerkClientError(message: "The browser was not cancelled.")
        }
      )
    }
    for await _ in browserOpened.stream {
      break
    }

    attempt.cancel()

    await #expect(throws: CancellationError.self) {
      try await attempt.value
    }
    #expect(!redeemCalled.value)
  }

  @Test
  func startWhileCreatingIsRejectedWithoutCancellingEarlierAttempt() async throws {
    let createCalls = LockIsolated(0)
    let createParams = LockIsolated<JSON?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createCalls.withValue { $0 += 1 }
      createParams.setValue(body)
      do {
        _ = try await Clerk.shared.auth.performHostedAuth(
          mode: nil,
          redirectUrl: "myapp://callback",
          prefersEphemeralWebBrowserSession: false,
          webAuthentication: { _, _, _ in
            throw ClerkClientError(message: "Unexpected second browser launch.")
          }
        )
        Issue.record("Expected hosted auth started during create to throw")
      } catch let error as ClerkClientError {
        #expect(error.message == "A hosted authentication session is already in progress.")
      }
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      hostedAuthRedeemReply(client: redeemedClient)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let session = try await Clerk.shared.auth.performHostedAuth(
      mode: nil,
      redirectUrl: "myapp://callback",
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { _, _, _ in
        try makeHostedAuthCallbackUrl(
          redirectUrl: "myapp://callback",
          state: #require(createParams.value?["state"]?.stringValue),
          rotatingTokenNonce: "nonce_123",
          createdSessionId: Session.mock.id
        )
      }
    )
    #expect(session.id == Session.mock.id)
    #expect(createCalls.value == 1)
  }

  @Test
  func reconfigurationReleasesAttemptStillCreating() async throws {
    let gate = ResponseGate()
    let createCalls = LockIsolated(0)
    let createParams = LockIsolated<JSON?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createCalls.withValue { $0 += 1 }
      if createCalls.value == 1 {
        gate.open("firstCreateStarted")
        await gate.wait("firstCreateCanReturn")
      } else {
        createParams.setValue(body)
      }
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      hostedAuthRedeemReply(client: redeemedClient)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let firstAttempt = Task {
      try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          throw ClerkClientError(message: "Unexpected browser launch for the released attempt.")
        }
      )
    }
    await gate.wait("firstCreateStarted")

    Auth.cancelHostedAuthForReconfiguration()

    let session = try await Clerk.shared.auth.performHostedAuth(
      mode: nil,
      redirectUrl: "myapp://callback",
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { _, _, _ in
        try makeHostedAuthCallbackUrl(
          redirectUrl: "myapp://callback",
          state: #require(createParams.value?["state"]?.stringValue),
          rotatingTokenNonce: "nonce_123",
          createdSessionId: Session.mock.id
        )
      }
    )
    #expect(session.id == Session.mock.id)

    gate.open("firstCreateCanReturn")
    await #expect(throws: CancellationError.self) {
      try await firstAttempt.value
    }
  }

  @Test
  func startWhileRedeemingIsRejectedBeforeCreatingAnotherTransfer() async throws {
    let createCalls = LockIsolated(0)
    let createParams = LockIsolated<JSON?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createCalls.withValue { $0 += 1 }
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      do {
        _ = try await Clerk.shared.auth.performHostedAuth(
          mode: nil,
          redirectUrl: "myapp://callback",
          prefersEphemeralWebBrowserSession: false,
          webAuthentication: { _, _, _ in
            throw ClerkClientError(message: "Unexpected second browser launch.")
          }
        )
        Issue.record("Expected hosted auth started during redeem to throw")
      } catch let error as ClerkClientError {
        #expect(error.message == "A hosted authentication session is already in progress.")
        #expect(createCalls.value == 1)
      }
      return hostedAuthRedeemReply(client: redeemedClient)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let session = try await Clerk.shared.auth.performHostedAuth(
      mode: nil,
      redirectUrl: "myapp://callback",
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { _, _, _ in
        try makeHostedAuthCallbackUrl(
          redirectUrl: "myapp://callback",
          state: #require(createParams.value?["state"]?.stringValue),
          rotatingTokenNonce: "nonce_123",
          createdSessionId: Session.mock.id
        )
      }
    )
    #expect(session.id == Session.mock.id)
  }

  @Test
  func cancellationPropagatesWithoutRedeemingOrActivating() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let redeemCalled = LockIsolated(false)
    let setActiveCalled = LockIsolated(false)
    let initialClient = Client.mockSignedOut
    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      redeemCalled.setValue(true)
      return hostedAuthRedeemReply(client: .mock)
    }
    transport.stubSetActive { _, _ in
      setActiveCalled.setValue(true)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: initialClient
    )

    do {
      _ = try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in throw CancellationError() }
      )
      Issue.record("Expected hosted auth cancellation to throw")
    } catch is CancellationError {
      #expect(createParams.value?["redirect_url"]?.stringValue == "myapp://callback")
      #expect(!redeemCalled.value)
      #expect(!setActiveCalled.value)
      #expect(Clerk.shared.client == initialClient)
    } catch {
      Issue.record("Expected CancellationError, got \(error)")
    }
  }

  @Test
  func signedOutCreateRefreshesClientAndRetriesOnceWithSameParams() async throws {
    let createCalls = LockIsolated(0)
    let firstCreateParams = LockIsolated<JSON?>(nil)
    let refreshCalls = LockIsolated(0)
    let reconciledClient = Client.mockSignedOut
    let transport = FakeTransport.answeringClient {
      refreshCalls.withValue { $0 += 1 }
      return reconciledClient
    }
    transport.stubHostedAuthCreate { body in
      let call = createCalls.withValue { calls in
        defer { calls += 1 }
        return calls
      }
      if call == 0 {
        firstCreateParams.setValue(body)
        throw hostedAuthAPIError(code: "signed_out")
      }

      let firstParams = try #require(firstCreateParams.value)
      #expect(body?["redirect_url"] == firstParams["redirect_url"])
      #expect(body?["code_challenge"] == firstParams["code_challenge"])
      #expect(body?["state"] == firstParams["state"])
      #expect(body?["mode"] == firstParams["mode"])
      #expect(Clerk.shared.client == reconciledClient)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mock
    )

    await #expect(throws: CancellationError.self) {
      try await Clerk.shared.auth.performHostedAuth(
        mode: .signUp,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in throw CancellationError() }
      )
    }

    #expect(createCalls.value == 2)
    #expect(refreshCalls.value == 1)
    #expect(
      transport.calls
        .filter { $0.path == "/v1/client" }
        .map { $0.headers[ClerkHeaderRequestMiddleware.skipClientIdHeader] } == ["1"]
    )
    #expect(Clerk.shared.client == reconciledClient)
  }

  @Test
  func secondSignedOutCreateIsNotRetried() async throws {
    let createCalls = LockIsolated(0)
    let refreshCalls = LockIsolated(0)
    let browserCalled = LockIsolated(false)
    let transport = FakeTransport.answeringClient {
      refreshCalls.withValue { $0 += 1 }
      return .mockSignedOut
    }
    transport.stubHostedAuthCreate { _ in
      createCalls.withValue { $0 += 1 }
      throw hostedAuthAPIError(code: "signed_out")
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mock
    )

    do {
      _ = try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          browserCalled.setValue(true)
          throw CancellationError()
        }
      )
      Issue.record("Expected the second signed_out error to propagate")
    } catch let error as ClerkAPIError {
      #expect(error.code == "signed_out")
    } catch {
      Issue.record("Expected ClerkAPIError, got \(error)")
    }

    #expect(createCalls.value == 2)
    #expect(refreshCalls.value == 1)
    #expect(!browserCalled.value)
  }

  @Test
  func nonSignedOutCreateErrorIsNotRetried() async throws {
    let createCalls = LockIsolated(0)
    let refreshCalls = LockIsolated(0)
    let transport = FakeTransport.answeringClient {
      refreshCalls.withValue { $0 += 1 }
      return .mockSignedOut
    }
    transport.stubHostedAuthCreate { _ in
      createCalls.withValue { $0 += 1 }
      throw hostedAuthAPIError(code: "resource_not_found")
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mock
    )

    do {
      _ = try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in throw CancellationError() }
      )
      Issue.record("Expected create error to propagate")
    } catch let error as ClerkAPIError {
      #expect(error.code == "resource_not_found")
    } catch {
      Issue.record("Expected ClerkAPIError, got \(error)")
    }

    #expect(createCalls.value == 1)
    #expect(refreshCalls.value == 0)
  }

  @Test
  func signedOutRedeemErrorIsNotRetriedOrReconciled() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let redeemCalls = LockIsolated(0)
    let refreshCalls = LockIsolated(0)
    let transport = FakeTransport.answeringClient {
      refreshCalls.withValue { $0 += 1 }
      return .mockSignedOut
    }
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      redeemCalls.withValue { $0 += 1 }
      throw hostedAuthAPIError(code: "signed_out")
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    do {
      _ = try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          try makeHostedAuthCallbackUrl(
            redirectUrl: "myapp://callback",
            state: #require(createParams.value?["state"]?.stringValue),
            rotatingTokenNonce: "nonce_123",
            createdSessionId: Session.mock.id
          )
        }
      )
      Issue.record("Expected redeem error to propagate")
    } catch let error as ClerkAPIError {
      #expect(error.code == "signed_out")
    } catch {
      Issue.record("Expected ClerkAPIError, got \(error)")
    }

    #expect(redeemCalls.value == 1)
    #expect(refreshCalls.value == 0)
  }

  @Test
  func explicitClearRedeemResponseClearsIdentityWithoutActivating() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let setActiveCalled = LockIsolated(false)
    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      FakeTransport.Reply(
        ClientResponse(response: nil, client: nil),
        requestSequence: 1,
        serverDate: Date(timeIntervalSince1970: 200),
        headers: ["Authorization": "Bearer"]
      )
    }
    transport.stubSetActive { _, _ in
      setActiveCalled.setValue(true)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mock
    )
    try Clerk.shared.seedIdentity(deviceToken: "initial-token", client: .mock)

    do {
      _ = try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          try makeHostedAuthCallbackUrl(
            redirectUrl: "myapp://callback",
            state: #require(createParams.value?["state"]?.stringValue),
            rotatingTokenNonce: "nonce_123",
            createdSessionId: Session.mock.id
          )
        }
      )
      Issue.record("Expected the authoritative clear to fail hosted auth completion")
    } catch let error as ClerkClientError {
      #expect(error.message == "Hosted auth completion could not update the current client.")
    } catch {
      Issue.record("Expected ClerkClientError, got \(error)")
    }

    #expect(!setActiveCalled.value)
    #expect(Clerk.shared.client == nil)
    #expect(Clerk.shared.identityController.currentDeviceToken == nil)
    #expect(try Clerk.shared.dependencies.identityStore.load() == nil)
  }

  @Test
  func clientChangeDuringActivationDoesNotReturnStaleSession() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id
    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      hostedAuthRedeemReply(client: redeemedClient)
    }
    transport.stubSetActive { _, _ in
      Clerk.shared.client = .mockSignedOut
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    do {
      _ = try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          let state = try #require(createParams.value?["state"]?.stringValue)
          return try makeHostedAuthCallbackUrl(
            redirectUrl: "myapp://callback",
            state: state,
            rotatingTokenNonce: "nonce_123",
            createdSessionId: Session.mock.id
          )
        }
      )
      Issue.record("Expected client change during activation to throw")
    } catch let error as ClerkClientError {
      #expect(error.message == "Hosted auth completion could not activate the created session.")
      #expect(Clerk.shared.client == .mockSignedOut)
    }
  }

  @Test
  func failedFlowReleasesInFlightGateForSubsequentAttempts() async throws {
    let createCalls = LockIsolated(0)
    let createParams = LockIsolated<JSON?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createCalls.withValue { $0 += 1 }
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      hostedAuthRedeemReply(client: redeemedClient)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let auth = Clerk.shared.auth
    await #expect(throws: CancellationError.self) {
      try await auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in throw CancellationError() }
      )
    }

    let session = try await auth.performHostedAuth(
      mode: nil,
      redirectUrl: "myapp://callback",
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { _, _, _ in
        try makeHostedAuthCallbackUrl(
          redirectUrl: "myapp://callback",
          state: #require(createParams.value?["state"]?.stringValue),
          rotatingTokenNonce: "nonce_123",
          createdSessionId: Session.mock.id
        )
      }
    )

    #expect(createCalls.value == 2)
    #expect(session.id == Session.mock.id)
  }

  @Test
  func reconfigurationWhileBrowserOpenFailsBeforeRedeem() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let redeemCalled = LockIsolated(false)
    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      redeemCalled.setValue(true)
      return hostedAuthRedeemReply(client: .mock)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut
    )

    let runtimeState = Clerk.shared.runtime.state
    defer { runtimeState.reinstate() }

    await #expect(throws: CancellationError.self) {
      try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          runtimeState.retire()
          return try makeHostedAuthCallbackUrl(
            redirectUrl: "myapp://callback",
            state: #require(createParams.value?["state"]?.stringValue),
            rotatingTokenNonce: "nonce_123",
            createdSessionId: Session.mock.id
          )
        }
      )
    }
    #expect(!redeemCalled.value)
  }

  @Test
  func generationChangeDuringRedeemDiscardsResponseWithoutActivating() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let redeemCalled = LockIsolated(false)
    let setActiveCalled = LockIsolated(false)
    let initialClient = Client.mockSignedOut
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      redeemCalled.setValue(true)
      let response = hostedAuthRedeemReply(client: redeemedClient)
      Clerk.shared.identityController.fenceClientResponses()
      return response
    }
    transport.stubSetActive { _, _ in
      setActiveCalled.setValue(true)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: initialClient
    )

    do {
      _ = try await Clerk.shared.auth.performHostedAuth(
        mode: nil,
        redirectUrl: "myapp://callback",
        prefersEphemeralWebBrowserSession: false,
        webAuthentication: { _, _, _ in
          try makeHostedAuthCallbackUrl(
            redirectUrl: "myapp://callback",
            state: #require(createParams.value?["state"]?.stringValue),
            rotatingTokenNonce: "nonce_123",
            createdSessionId: Session.mock.id
          )
        }
      )
      Issue.record("Expected the stale redeem response to throw")
    } catch let error as ClerkClientError {
      #expect(error.message == "Hosted auth completion could not update the current client.")
    } catch {
      Issue.record("Expected ClerkClientError, got \(error)")
    }

    #expect(redeemCalled.value)
    #expect(!setActiveCalled.value)
    #expect(Clerk.shared.client == initialClient)
  }

  @Test
  func nilRedirectUrlFallsBackToConfiguredRedirectUrl() async throws {
    let createParams = LockIsolated<JSON?>(nil)
    let browserInputs = LockIsolated<HostedAuthBrowserInputs?>(nil)
    var redeemedClient = Client.mock
    redeemedClient.sessions = [.mock]
    redeemedClient.lastActiveSessionId = Session.mock.id

    let transport = FakeTransport.mockDefaults()
    transport.stubHostedAuthCreate { body in
      createParams.setValue(body)
      return HostedAuthResource(object: "hosted_auth", url: "https://accounts.example.com/sign-in")
    }
    transport.stubHostedAuthRedeem { _ in
      hostedAuthRedeemReply(client: redeemedClient)
    }
    configureHostedAuthForTesting(
      transport: transport,
      initialClient: .mockSignedOut,
      options: Clerk.Options(
        redirectConfig: .init(redirectUrl: "fallbackapp://hosted-callback", callbackUrlScheme: "fallbackapp")
      )
    )

    let session = try await Clerk.shared.auth.performHostedAuth(
      mode: nil,
      redirectUrl: nil,
      prefersEphemeralWebBrowserSession: false,
      webAuthentication: { url, callbackUrlScheme, prefersEphemeral in
        browserInputs.setValue(HostedAuthBrowserInputs(
          url: url,
          callbackUrlScheme: callbackUrlScheme,
          prefersEphemeralWebBrowserSession: prefersEphemeral
        ))
        return try makeHostedAuthCallbackUrl(
          redirectUrl: "fallbackapp://hosted-callback",
          state: #require(createParams.value?["state"]?.stringValue),
          rotatingTokenNonce: "nonce_123",
          createdSessionId: Session.mock.id
        )
      }
    )

    #expect(createParams.value?["redirect_url"]?.stringValue == "fallbackapp://hosted-callback")
    #expect(browserInputs.value?.callbackUrlScheme == "fallbackapp")
    #expect(session.id == Session.mock.id)
  }
}

private struct HostedAuthBrowserInputs: Equatable {
  let url: URL
  let callbackUrlScheme: String
  let prefersEphemeralWebBrowserSession: Bool
}

private struct HostedAuthSetActiveCall: Equatable {
  let sessionId: String
  let organizationId: String?
}

@MainActor
private func hostedAuthRedeemReply(
  client: Client?,
  responseSequence: Int? = nil,
  serverDate: Date? = nil
) -> FakeTransport.Reply<ClientResponse<Client?>> {
  FakeTransport.Reply(
    ClientResponse(response: client, client: nil),
    requestSequence: responseSequence,
    serverDate: serverDate,
    headers: ["Authorization": "hosted_auth_test_device_token"]
  )
}

@MainActor
private func configureHostedAuthForTesting(
  transport: FakeTransport,
  initialClient: Client,
  options: Clerk.Options = .init()
) {
  configureClerkForTesting()
  Clerk.shared.dependencies = MockDependencyContainer(
    apiClient: Clerk.shared.dependencies.apiClient,
    transport: transport
  )
  try! (Clerk.shared.dependencies as! MockDependencyContainer)
    .configurationManager
    .configure(publishableKey: testPublishableKey, options: options)
  Clerk.shared.client = initialClient
}

private func makeHostedAuthCallbackUrl(
  redirectUrl: String,
  state: String,
  rotatingTokenNonce: String,
  createdSessionId: String
) throws -> URL {
  guard var components = URLComponents(string: redirectUrl) else {
    throw ClerkClientError(message: "Invalid redirect URL in test.")
  }
  components.queryItems = [
    URLQueryItem(name: "state", value: state),
    URLQueryItem(name: "rotating_token_nonce", value: rotatingTokenNonce),
    URLQueryItem(name: "created_session_id", value: createdSessionId),
  ]
  guard let url = components.url else {
    throw ClerkClientError(message: "Invalid callback URL in test.")
  }
  return url
}

private func hostedAuthAPIError(code: String) -> ClerkAPIError {
  ClerkAPIError(
    code: code,
    message: code,
    longMessage: nil,
    meta: nil,
    clerkTraceId: nil
  )
}
