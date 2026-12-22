//
//  ClerkIdentityControllerTests.swift
//  Clerk
//

@_spi(FrameworkIntegration) @testable import ClerkKit
import Foundation
import Testing

@MainActor
@Suite(.serialized)
struct ClerkIdentityControllerTests {
  @Test
  func responsePersistsTheTokenBeforeUpdatingMemoryAndCachesTheClientWithIt() async throws {
    let (clerk, _) = makeClerk()
    var persistedTokenWhenClientChanged: String?
    let observer = ClientChangeObserver {
      persistedTokenWhenClientChanged = try? clerk.dependencies.identityStore.deviceToken()
    }
    clerk.runtime.internalStateChanges.addObserver(observer)

    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .set("token"), requestToken: nil, clerk: clerk, date: 100)
    )
    await clerk.waitForCacheWrites()

    let persisted = try #require(try clerk.dependencies.identityStore.load())
    #expect(persisted.deviceToken == "token")
    #expect(persisted.client?.id == "client")
    #expect(persisted.serverDate == date(100))
    #expect(persistedTokenWhenClientChanged == "token")
    #expect(clerk.deviceToken == "token")
    #expect(clerk.client?.id == "client")
    #expect(clerk.lastClientServerFetchDate == date(100))
  }

  @Test
  func responseCachesTheClientOffTheMainThread() async throws {
    let clientKeychain = ThreadRecordingKeychain()
    let (clerk, _) = makeClerk(clientKeychain: clientKeychain)

    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .set("token"), requestToken: nil, clerk: clerk, date: 100)
    )
    await clerk.waitForCacheWrites()

    #expect(clientKeychain.mainThreadWrites.isEmpty)
    #expect(clientKeychain.backgroundWrites == [ClerkKeychainKey.cachedClient.rawValue])
  }

  @Test
  func signOutIsPersistedBeforeMemoryChanges() async throws {
    let (clerk, keychain) = makeClerk()
    try clerk.seedIdentity(deviceToken: "token", client: makeClient(id: "client"), serverDate: date(100))
    var persistedSessionsWhenClientChanged: [Session]?
    let observer = ClientChangeObserver {
      persistedSessionsWhenClientChanged = try? clerk.dependencies.identityStore.load()?.client?.sessions
    }
    clerk.runtime.internalStateChanges.addObserver(observer)

    try await clerk.identityController.applyNetworkResponse(
      context(.client(signedOut(makeClient(id: "client"))), token: .absent, requestToken: "token", clerk: clerk, date: 200)
    )

    #expect(persistedSessionsWhenClientChanged?.isEmpty == true)
    let (relaunched, _) = makeClerk(keychain: keychain)
    relaunched.identityController.hydrate()
    #expect(relaunched.client?.id == "client")
    #expect(relaunched.client?.sessions.isEmpty == true)
  }

  @Test
  func signOutOverwritesARunningSignedInWrite() async throws {
    let clientKeychain = StalledWriteKeychain()
    let (clerk, _) = makeClerk(clientKeychain: clientKeychain)
    try clerk.seedIdentity(deviceToken: "token")
    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .absent, requestToken: "token", clerk: clerk, date: 100)
    )
    await clientKeychain.waitUntilWriteStarts()

    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { clientKeychain.release() }
    try await clerk.identityController.applyNetworkResponse(
      context(.client(signedOut(makeClient(id: "client"))), token: .absent, requestToken: "token", clerk: clerk, date: 200, sequence: 2)
    )

    #expect(try clerk.dependencies.identityStore.load()?.client?.sessions.isEmpty == true)
    await clerk.waitForCacheWrites()
    #expect(try clerk.dependencies.identityStore.load()?.client?.sessions.isEmpty == true)
  }

  @Test
  func signOutWaitsForARunningWriteWithoutBlockingTheMainActor() async throws {
    let clientKeychain = StalledWriteKeychain()
    let (clerk, _) = makeClerk(clientKeychain: clientKeychain)
    try clerk.seedIdentity(deviceToken: "token")
    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .absent, requestToken: "token", clerk: clerk, date: 100)
    )
    await clientKeychain.waitUntilWriteStarts()
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { clientKeychain.release() }

    let signOut = Task {
      try await clerk.identityController.applyNetworkResponse(
        context(.client(signedOut(makeClient(id: "client"))), token: .absent, requestToken: "token", clerk: clerk, date: 200, sequence: 2)
      )
    }
    try await Task.sleep(for: .milliseconds(100))

    #expect(clerk.session != nil)
    clientKeychain.release()
    try await signOut.value
    #expect(clerk.session == nil)
    #expect(try clerk.dependencies.identityStore.load()?.client?.sessions.isEmpty == true)
  }

  @Test
  func signOutThatChangesTheTokenReplacesALegacyCachedClient() async throws {
    let clientKeychain = StalledWriteKeychain()
    try clientKeychain.seed(
      JSONEncoder.clerkEncoder.encode(makeClient(id: "client")),
      forKey: ClerkKeychainKey.cachedClient.rawValue
    )
    let (clerk, keychain) = makeClerk(clientKeychain: clientKeychain)
    try keychain.set("old-token", forKey: ClerkKeychainKey.clerkDeviceToken.rawValue)
    clerk.identityController.hydrate()
    #expect(clerk.client?.id == "client")

    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { clientKeychain.release() }
    try await clerk.identityController.applyNetworkResponse(
      context(.client(signedOut(makeClient(id: "client"))), token: .set("new-token"), requestToken: "old-token", clerk: clerk, date: 200)
    )

    let persisted = try #require(try clerk.dependencies.identityStore.load())
    #expect(persisted.deviceToken == "new-token")
    #expect(persisted.client?.sessions.isEmpty == true)
  }

  @Test
  func clearKeepingASharedTokenWaitsForARunningClientWrite() async throws {
    let clientKeychain = StalledWriteKeychain()
    let (clerk, _) = makeClerk(clientKeychain: clientKeychain, identityIsInAccessGroup: true)
    try clerk.seedIdentity(deviceToken: "token")
    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .absent, requestToken: "token", clerk: clerk, date: 100)
    )
    await clientKeychain.waitUntilWriteStarts()

    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { clientKeychain.release() }
    try Clerk.clearLocalClerkStorageStrictly(in: clerk.dependencies)
    await clerk.waitForCacheWrites()

    let persisted = try #require(try clerk.dependencies.identityStore.load())
    #expect(persisted.deviceToken == "token")
    #expect(persisted.client == nil)
  }

  @Test
  func clearKeepingASharedTokenDropsAQueuedClientWrite() async throws {
    let clientKeychain = StalledWriteKeychain()
    let (clerk, _) = makeClerk(clientKeychain: clientKeychain, identityIsInAccessGroup: true)
    try clerk.seedIdentity(deviceToken: "token")
    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .absent, requestToken: "token", clerk: clerk, date: 100)
    )
    await clientKeychain.waitUntilWriteStarts()
    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "newer")), token: .absent, requestToken: "token", clerk: clerk, date: 200, sequence: 2)
    )
    #expect(clerk.client?.id == "newer")

    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { clientKeychain.release() }
    try Clerk.clearLocalClerkStorageStrictly(in: clerk.dependencies)
    await clerk.waitForCacheWrites()

    #expect(clientKeychain.writtenValues.count == 1)
    let persisted = try #require(try clerk.dependencies.identityStore.load())
    #expect(persisted.deviceToken == "token")
    #expect(persisted.client == nil)
  }

  @Test
  func hydrateLoadsThePersistedIdentityWithoutReplacingAFreshClient() throws {
    let (clerk, _) = makeClerk()
    try clerk.dependencies.identityStore.save(identity(token: "token", client: makeClient(id: "persisted"), date: 100))

    clerk.identityController.hydrate()
    #expect(clerk.deviceToken == "token")
    #expect(clerk.client?.id == "persisted")
    #expect(clerk.lastClientServerFetchDate == date(100))

    let (freshClerk, _) = makeClerk(keychain: clerk.dependencies.keychain as? InMemoryKeychain)
    freshClerk.client = makeClient(id: "fresh")
    freshClerk.identityController.hydrate()
    #expect(freshClerk.deviceToken == "token")
    #expect(freshClerk.client?.id == "fresh")
  }

  @Test
  func canonicalClientWithoutATokenIsRejected() async throws {
    let (clerk, keychain) = makeClerk()

    await #expect(throws: ClientSyncResponseError.missingDeviceTokenForCanonicalClient) {
      try await clerk.identityController.applyNetworkResponse(
        context(.client(.mock), token: .absent, requestToken: nil, clerk: clerk)
      )
    }

    #expect(clerk.client == nil)
    #expect(keychain.isEmpty)
  }

  #if os(macOS)
  @Test
  func rotatingDeviceTokenPersistsOffMainBeforePublishing() async throws {
    let keychain = ThreadRecordingKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain, clientKeychain: InMemoryKeychain())
    try clerk.seedIdentity(deviceToken: "original", client: makeClient(id: "active"))
    let originalWrites = keychain.mainThreadWrites
    let generation = clerk.clientResponseGeneration
    var durableToken: String?
    let observer = ClientChangeObserver {
      durableToken = try? clerk.dependencies.identityStore.deviceToken()
    }
    clerk.runtime.internalStateChanges.addObserver(observer)

    try await clerk.identityController.applyNetworkResponse(rotation(clerk))
    await clerk.waitForCacheWrites()

    #expect(keychain.mainThreadWrites == originalWrites)
    #expect(keychain.backgroundWrites == [ClerkKeychainKey.clerkDeviceToken.rawValue])
    #expect(durableToken == "rotated")
    #expect(clerk.deviceToken == "rotated")
    #expect(clerk.clientResponseGeneration != generation)
    #expect(try clerk.dependencies.identityStore.load()?.client?.id == "active")
  }

  @Test
  func failedRotationKeepsTheOriginalIdentity() async throws {
    let keychain = FailableIdentityKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain, clientKeychain: InMemoryKeychain())
    try clerk.seedIdentity(deviceToken: "original", client: makeClient(id: "active"))
    let generation = clerk.clientResponseGeneration
    let active = try #require(clerk.session)
    keychain.failsWrites = true

    await #expect(throws: FailableIdentityKeychain.Failure.write) {
      try await clerk.identityController.applyNetworkResponse(rotation(clerk))
    }

    #expect(clerk.deviceToken == "original")
    #expect(clerk.clientResponseGeneration == generation)
    #expect(!clerk.identityController.canReuseSessionToken(sessionId: active.id))
    #expect(try clerk.dependencies.identityStore.load()?.client?.id == "active")
    keychain.failsWrites = false
    try await clerk.identityController.applyNetworkResponse(rotation(clerk))
    #expect(clerk.deviceToken == "rotated")
  }

  @Test
  func delayedRotationPreservesRequestOrdering() async throws {
    let keychain = StalledWriteKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain, clientKeychain: InMemoryKeychain())
    try keychain.seed(Data("original".utf8), forKey: ClerkKeychainKey.clerkDeviceToken.rawValue)
    try clerk.dependencies.identityStore.saveClient(makeClient(id: "active"), serverDate: nil, for: "original")
    clerk.identityController.hydrate()
    let stale = context(.client(makeClient(id: "previous")), token: .absent, requestToken: "original", clerk: clerk, sequence: 2)
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { keychain.release() }
    let update = Task { try await clerk.identityController.applyNetworkResponse(rotation(clerk)) }
    await keychain.waitUntilWriteStarts()

    #expect(!keychain.hasBeenReleased)
    #expect(clerk.deviceToken == "original")
    let session = try #require(clerk.session)
    let refreshed = Task { try await clerk.identityController.sessionTokenRequest(afterPendingRotationFor: session) }
    let request = Task { try await clerk.identityController.captureRequestIdentity() }
    let response = Task { try await clerk.identityController.applyNetworkResponse(stale) }
    await Task.yield()
    keychain.release()
    try await update.value
    try await response.value
    let identity = try await request.value
    let refreshedSession = try await refreshed.value
    #expect(refreshedSession.clientResponseGeneration == clerk.clientResponseGeneration)
    #expect(identity.deviceToken == "rotated")
    #expect(try clerk.dependencies.identityStore.deviceToken() == "rotated")
    #expect(clerk.client?.id == "active")
  }

  @Test
  func sharedIdentityKeepsItsOriginalWriteOrdering() async throws {
    let keychain = ThreadRecordingKeychain()
    let (clerk, _) = makeClerk(
      identityKeychain: keychain, clientKeychain: InMemoryKeychain(), identityIsInAccessGroup: true
    )
    try clerk.seedIdentity(deviceToken: "original", client: makeClient(id: "active"))
    try await clerk.identityController.applyNetworkResponse(rotation(clerk))
    await clerk.waitForCacheWrites()
    #expect(clerk.deviceToken == "rotated")
    #expect(keychain.backgroundWrites.isEmpty)
    #expect(keychain.mainThreadWrites.count == 2)
  }

  @Test
  func legacyIdentitySurvivesMigrationRotationAndClear() async throws {
    let oldStorage = InMemoryKeychain()
    let primary = ThreadRecordingKeychain()
    let clientStorage = InMemoryKeychain()
    let (legacy, _) = makeClerk(identityKeychain: oldStorage, clientKeychain: clientStorage)
    try legacy.seedIdentity(deviceToken: "original", client: makeClient(id: "active"))
    let identity = MigratingKeychainStorage(primary: primary, fallback: oldStorage)
    let (clerk, _) = makeClerk(identityKeychain: identity, clientKeychain: clientStorage)
    clerk.identityController.hydrate()
    #expect(clerk.deviceToken == "original")
    #expect(clerk.client?.id == "active")

    try await clerk.identityController.applyNetworkResponse(rotation(clerk))
    await clerk.waitForCacheWrites()
    let (relaunched, _) = makeClerk(identityKeychain: identity, clientKeychain: clientStorage)
    relaunched.identityController.hydrate()
    #expect(relaunched.deviceToken == "rotated")
    #expect(relaunched.client?.id == "active")
    try relaunched.clearKeychainItems()
    #expect(try relaunched.dependencies.identityStore.load() == nil)
    #expect(try legacy.dependencies.identityStore.load() == nil)
    #expect(try !primary.hasItem(forKey: ClerkKeychainKey.clerkDeviceToken.rawValue))
  }

  @Test
  func clearDuringRotationDoesNotRestoreTheSession() async throws {
    let keychain = StalledWriteKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain, clientKeychain: InMemoryKeychain())
    try keychain.seed(Data("original".utf8), forKey: ClerkKeychainKey.clerkDeviceToken.rawValue)
    try clerk.dependencies.identityStore.saveClient(makeClient(id: "active"), serverDate: nil, for: "original")
    clerk.identityController.hydrate()
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { keychain.release() }
    let rotation = Task { try await clerk.identityController.applyNetworkResponse(self.rotation(clerk)) }
    await keychain.waitUntilWriteStarts()
    #expect(!keychain.hasBeenReleased)
    keychain.release()
    try clerk.clearKeychainItems()
    await #expect(throws: CancellationError.self) { try await rotation.value }
    let request = try await clerk.identityController.captureRequestIdentity()
    #expect(request.deviceToken == nil)
    #expect(clerk.client == nil)
    #expect(try clerk.dependencies.identityStore.load() == nil)
  }

  private func rotation(_ clerk: Clerk) -> ClientSyncResponseContext {
    ClientSyncResponseContext(
      update: .absent,
      deviceTokenUpdate: .set("rotated"),
      requestDeviceToken: "original",
      serverDate: date(200),
      isCanonicalClientRequest: false,
      clientResponseGeneration: clerk.clientResponseGeneration,
      responseSequence: 1
    )
  }
  #endif

  @Test
  func tokenRotationFencesResponsesForTheOldToken() async throws {
    let (clerk, _) = makeClerk()
    try clerk.seedIdentity(deviceToken: "old-token")
    let oldGeneration = clerk.clientResponseGeneration

    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "new")), token: .set("new-token"), requestToken: "old-token", clerk: clerk, date: 100)
    )
    #expect(clerk.deviceToken == "new-token")
    #expect(clerk.clientResponseGeneration != oldGeneration)

    try await clerk.identityController.applyNetworkResponse(ClientSyncResponseContext(
      update: .client(makeClient(id: "old")),
      deviceTokenUpdate: .absent,
      requestDeviceToken: "old-token",
      serverDate: date(200),
      isCanonicalClientRequest: true,
      clientResponseGeneration: oldGeneration,
      responseSequence: 2
    ))

    #expect(clerk.client?.id == "new")
    #expect(try clerk.dependencies.identityStore.load()?.deviceToken == "new-token")
  }

  @Test
  func explicitClearDeletesTheRecord() async throws {
    let (clerk, _) = makeClerk()
    try clerk.seedIdentity(deviceToken: "token", client: makeClient(id: "client"), serverDate: date(100))

    try await clerk.identityController.applyNetworkResponse(
      context(.explicitClear, token: .clear, requestToken: "token", clerk: clerk, date: 200)
    )

    #expect(clerk.deviceToken == nil)
    #expect(clerk.client == nil)
    #expect(try clerk.dependencies.identityStore.load() == nil)
  }

  @Test
  func launchBeforeFirstUnlockDoesNotReplaceTheSavedIdentity() async throws {
    let keychain = LockableKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain)
    try clerk.dependencies.identityStore.save(identity(token: "saved-token", client: makeClient(id: "saved"), date: 100))

    keychain.isLocked = true
    clerk.identityController.hydrate()
    #expect(clerk.deviceToken == nil)

    keychain.isLocked = false
    let request = try await clerk.identityController.captureRequestIdentity()
    #expect(request.deviceToken == "saved-token")
    #expect(clerk.client?.id == "saved")
  }

  @Test(arguments: [false, true])
  func cachedClientReadErrorStillSendsTheStoredToken(identityIsInAccessGroup: Bool) async throws {
    let keychain = ReadFailingKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain, identityIsInAccessGroup: identityIsInAccessGroup)
    try clerk.dependencies.identityStore.save(identity(token: "saved-token", client: makeClient(id: "saved"), date: 100))

    keychain.failReads(of: .cachedClient)
    clerk.identityController.hydrate()
    #expect(clerk.deviceToken == "saved-token")
    #expect(clerk.client == nil)
    let request = try await clerk.identityController.captureRequestIdentity()
    #expect(request.deviceToken == "saved-token")

    keychain.restoreReads()
    #expect(try clerk.dependencies.identityStore.load()?.client?.id == "saved")
  }

  @Test(arguments: [false, true])
  func tokenBecomingReadableIsAdoptedWhileTheCachedClientStaysUnreadable(identityIsInAccessGroup: Bool) async throws {
    let keychain = ReadFailingKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain, identityIsInAccessGroup: identityIsInAccessGroup)
    try clerk.dependencies.identityStore.save(identity(token: "saved-token", client: makeClient(id: "saved"), date: 100))

    keychain.failReads(of: .clerkDeviceToken)
    clerk.identityController.hydrate()
    #expect(clerk.deviceToken == nil)

    keychain.restoreReads()
    keychain.failReads(of: .cachedClient)
    let request = try await clerk.identityController.captureRequestIdentity()
    #expect(request.deviceToken == "saved-token")
    #expect(clerk.client == nil)
  }

  @Test
  func tokenReadErrorDuringAdoptionIsRetriedOnTheNextRequest() async throws {
    let keychain = ReadFailingKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain)
    try clerk.dependencies.identityStore.save(identity(token: "saved-token", client: makeClient(id: "saved"), date: 100))

    keychain.failReads(of: .clerkDeviceToken)
    clerk.identityController.hydrate()
    #expect(clerk.deviceToken == nil)

    keychain.restoreReads()
    keychain.failReads(of: .clerkDeviceToken, afterSuccessfulReads: 1)
    #expect(!clerk.identityController.adoptStoredDeviceToken())
    #expect(clerk.deviceToken == nil)

    keychain.restoreReads()
    let request = try await clerk.identityController.captureRequestIdentity()
    #expect(request.deviceToken == "saved-token")
    #expect(clerk.client?.id == "saved")
  }

  @Test
  func adoptsATokenAnotherAppStoredWhenTheCachedClientIsUnreadable() throws {
    let keychain = ReadFailingKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain, identityIsInAccessGroup: true)
    try clerk.seedIdentity(deviceToken: "token", client: makeClient(id: "current"), serverDate: date(100))
    try clerk.dependencies.identityStore.saveDeviceToken("other-token")

    keychain.failReads(of: .cachedClient)

    #expect(clerk.identityController.adoptStoredDeviceToken())
    #expect(clerk.deviceToken == "other-token")
    #expect(clerk.client == nil)
  }

  @Test
  func failedWriteOfANewTokenLeavesMemoryUnchanged() async throws {
    let (clerk, _) = makeClerk(identityKeychain: SetFailingKeychain())

    await #expect(throws: SetFailingKeychain.Failure.set) {
      try await clerk.identityController.applyNetworkResponse(
        context(.client(makeClient(id: "client")), token: .set("token"), requestToken: nil, clerk: clerk)
      )
    }

    #expect(clerk.deviceToken == nil)
    #expect(clerk.client == nil)
  }

  @Test
  func failedWriteOfAClientForTheSameTokenStillUpdatesMemory() async throws {
    let keychain = FailingAfterFirstWriteKeychain()
    let (clerk, _) = makeClerk(identityKeychain: keychain)
    try clerk.seedIdentity(deviceToken: "token")

    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .absent, requestToken: "token", clerk: clerk, date: 100)
    )

    #expect(clerk.deviceToken == "token")
    #expect(clerk.client?.id == "client")
  }

  @Test
  func failedWriteOfANewTokenKeepsSessionTokensInvalidated() async throws {
    let (clerk, _) = makeClerk(identityKeychain: FailingAfterFirstWriteKeychain())
    try clerk.seedIdentity(deviceToken: "token")
    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "client")), token: .absent, requestToken: "token", clerk: clerk, date: 100)
    )
    let sessionId = try #require(clerk.session?.id)
    clerk.identityController.invalidateSessionTokens(sessionId: sessionId)
    var incoming = makeClient(id: "client")
    incoming.sessions[0].lastActiveToken = try TokenResource(jwt: testJWT(claims: ["sid": sessionId, "iat": 200]))

    await #expect(throws: SetFailingKeychain.Failure.set) {
      try await clerk.identityController.applyNetworkResponse(
        context(.client(incoming), token: .set("rotated"), requestToken: "token", clerk: clerk, date: 200)
      )
    }

    #expect(clerk.deviceToken == "token")
    #expect(!clerk.identityController.canReuseSessionToken(sessionId: sessionId))
  }

  @Test
  func undatedResponsePreservesServerDateWatermark() async throws {
    let (clerk, _) = makeClerk()
    try clerk.seedIdentity(deviceToken: "token", client: makeClient(id: "current"), serverDate: date(200))

    try await clerk.identityController.applyNetworkResponse(
      context(.client(makeClient(id: "undated")), token: .set("token"), requestToken: "token", clerk: clerk)
    )

    #expect(clerk.client?.id == "undated")
    #expect(clerk.lastClientServerFetchDate == date(200))
    #expect(try clerk.dependencies.identityStore.load()?.serverDate == date(200))
  }

  @Test
  func adoptDeviceTokenPersistsTokenWithoutClient() throws {
    let (clerk, _) = makeClerk()
    try clerk.seedIdentity(deviceToken: "old-token", client: makeClient(id: "client"), serverDate: date(100))

    let result = try clerk.identityController.adoptDeviceToken("new-token")

    #expect(result == .applied)
    #expect(clerk.deviceToken == "new-token")
    #expect(clerk.client == nil)
    let persisted = try #require(try clerk.dependencies.identityStore.load())
    #expect(persisted.deviceToken == "new-token")
    #expect(persisted.client == nil)
    #expect(try clerk.identityController.adoptDeviceToken("new-token") == .unchanged)
  }

  @Test
  func adoptsATokenAnotherAppStoredInTheAccessGroup() throws {
    let (clerk, _) = makeClerk(identityIsInAccessGroup: true)
    try clerk.seedIdentity(deviceToken: "token", client: makeClient(id: "current"), serverDate: date(100))
    try clerk.dependencies.identityStore.saveDeviceToken("other-token")

    #expect(clerk.identityController.adoptStoredDeviceToken())
    #expect(clerk.deviceToken == "other-token")
    #expect(clerk.client == nil)
    #expect(!clerk.identityController.adoptStoredDeviceToken())
  }

  @Test
  func clearIdentityDeletesTheRecordAndSignsOut() throws {
    let (clerk, _) = makeClerk()
    try clerk.seedIdentity(deviceToken: "token", client: makeClient(id: "client"), serverDate: date(100))
    let generation = clerk.clientResponseGeneration

    try clerk.identityController.clearIdentity()

    #expect(clerk.deviceToken == nil)
    #expect(clerk.client == nil)
    #expect(clerk.lastClientServerFetchDate == nil)
    #expect(clerk.clientResponseGeneration != generation)
    #expect(try clerk.dependencies.identityStore.load() == nil)
  }

  @Test
  func rejectedSignInResponseStillCompletesWhenItsSessionIsAlreadyCurrent() async throws {
    let (clerk, _) = makeClerk()
    try clerk.seedIdentity(deviceToken: "token", client: .mock, serverDate: date(200))
    let stream = clerk.auth.events
    var signIn = SignIn.mock
    signIn.status = .complete
    signIn.createdSessionId = Client.mock.currentSession?.id

    try await clerk.identityController.applyNetworkResponse(ClientSyncResponseContext(
      update: .client(.mock),
      deviceTokenUpdate: .absent,
      requestDeviceToken: "token",
      serverDate: date(200),
      isCanonicalClientRequest: false,
      clientResponseGeneration: ClientResponseGeneration.initial.next().next(),
      responseSequence: 1,
      completedAuthFlow: .signIn(signIn)
    ))
    clerk.auth.send(.accountDeleted)

    var sawCompletion = false
    for await event in stream {
      if case .signInCompleted = event { sawCompletion = true }
      if case .accountDeleted = event { break }
    }
    #expect(sawCompletion)
  }

  private func makeClerk(
    keychain: InMemoryKeychain? = nil,
    identityKeychain: (any KeychainStorage)? = nil,
    clientKeychain: (any KeychainStorage)? = nil,
    identityIsInAccessGroup: Bool = false
  ) -> (Clerk, InMemoryKeychain) {
    let clerk = Clerk()
    let keychain = keychain ?? InMemoryKeychain()
    clerk.dependencies = MockDependencyContainer(
      apiClient: createMockAPIClient(runtimeScope: clerk.runtimeScope),
      keychain: keychain,
      identityKeychain: identityKeychain,
      clientKeychain: clientKeychain,
      identityIsInAccessGroup: identityIsInAccessGroup
    )
    return (clerk, keychain)
  }

  private func context(
    _ update: ClientResponseUpdate,
    token: ClerkDeviceTokenResponseUpdate,
    requestToken: String?,
    clerk: Clerk,
    date seconds: TimeInterval? = nil,
    sequence: Int = 1
  ) -> ClientSyncResponseContext {
    ClientSyncResponseContext(
      update: update,
      deviceTokenUpdate: token,
      requestDeviceToken: requestToken,
      serverDate: seconds.map(date),
      isCanonicalClientRequest: true,
      clientResponseGeneration: clerk.clientResponseGeneration,
      responseSequence: sequence
    )
  }

  private func identity(token: String, client: Client?, date seconds: TimeInterval) -> ClerkIdentitySnapshot {
    ClerkIdentitySnapshot(
      state: client == nil ? .cleared : .present,
      deviceToken: token,
      client: client,
      serverDate: date(seconds)
    )
  }

  private func date(_ seconds: TimeInterval) -> Date {
    Date(timeIntervalSince1970: seconds)
  }

  private func signedOut(_ client: Client) -> Client {
    var client = client
    client.sessions = []
    client.lastActiveSessionId = nil
    return client
  }

  private func makeClient(id: String) -> Client {
    var client = Client.mock
    client.id = id
    return client
  }
}

@MainActor
private final class ClientChangeObserver: ClerkInternalStateChangeObserver {
  private let onClientChange: () -> Void

  init(onClientChange: @escaping () -> Void) {
    self.onClientChange = onClientChange
  }

  func handle(_ change: ClerkInternalStateChange, from _: Clerk) throws {
    if case .clientDidChange = change {
      onClientChange()
    }
  }
}

private final class FailingAfterFirstWriteKeychain: @unchecked Sendable, KeychainStorage {
  private let backing = InMemoryKeychain()
  private let lock = NSLock()
  private var writes = 0

  func set(_ data: Data, forKey key: String) throws {
    let shouldFail = lock.withLock {
      writes += 1
      return writes > 1
    }
    if shouldFail { throw SetFailingKeychain.Failure.set }
    try backing.set(data, forKey: key)
  }

  func data(forKey key: String) throws -> Data? {
    try backing.data(forKey: key)
  }

  func deleteItem(forKey key: String) throws {
    try backing.deleteItem(forKey: key)
  }

  func hasItem(forKey key: String) throws -> Bool {
    try backing.hasItem(forKey: key)
  }
}

private final class LockableKeychain: @unchecked Sendable, KeychainStorage {
  private let backing = InMemoryKeychain()
  private let lock = NSLock()
  private var locked = false

  var isLocked: Bool {
    get { lock.withLock { locked } }
    set { lock.withLock { locked = newValue } }
  }

  private func checkUnlocked() throws {
    if isLocked { throw KeychainError.unexpectedStatus(errSecInteractionNotAllowed) }
  }

  func set(_ data: Data, forKey key: String) throws {
    try checkUnlocked()
    try backing.set(data, forKey: key)
  }

  func data(forKey key: String) throws -> Data? {
    try checkUnlocked()
    return try backing.data(forKey: key)
  }

  func deleteItem(forKey key: String) throws {
    try checkUnlocked()
    try backing.deleteItem(forKey: key)
  }

  func hasItem(forKey key: String) throws -> Bool {
    try checkUnlocked()
    return try backing.hasItem(forKey: key)
  }
}

private final class ReadFailingKeychain: @unchecked Sendable, KeychainStorage {
  private let backing = InMemoryKeychain()
  private let lock = NSLock()
  private var successfulReadsLeft: [String: Int] = [:]

  func failReads(of key: ClerkKeychainKey, afterSuccessfulReads count: Int = 0) {
    lock.withLock { successfulReadsLeft[key.rawValue] = count }
  }

  func restoreReads() {
    lock.withLock { successfulReadsLeft.removeAll() }
  }

  func set(_ data: Data, forKey key: String) throws {
    try backing.set(data, forKey: key)
  }

  func data(forKey key: String) throws -> Data? {
    let shouldFail = lock.withLock {
      guard let reads = successfulReadsLeft[key] else { return false }
      successfulReadsLeft[key] = max(reads - 1, 0)
      return reads == 0
    }
    if shouldFail { throw KeychainError.unexpectedStatus(errSecInteractionNotAllowed) }
    return try backing.data(forKey: key)
  }

  func deleteItem(forKey key: String) throws {
    try backing.deleteItem(forKey: key)
  }

  func hasItem(forKey key: String) throws -> Bool {
    try backing.hasItem(forKey: key)
  }
}

#if os(macOS)
extension ThreadRecordingKeychain {
  var supportsBackgroundSets: Bool {
    true
  }
}

extension FailableIdentityKeychain {
  var supportsBackgroundSets: Bool {
    true
  }
}

extension StalledWriteKeychain {
  var supportsBackgroundSets: Bool {
    true
  }
}
#endif
