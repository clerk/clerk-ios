//
//  CacheManagerTests.swift
//  Clerk
//
//  Created on 2025-01-27.
//

@testable import ClerkKit
import Foundation
import Testing

@MainActor
final class MockCacheCoordinator: CacheCoordinator {
  private(set) var environment: Clerk.Environment?

  init(environment: Clerk.Environment? = nil) {
    self.environment = environment
  }

  func setEnvironmentIfNeeded(_ environment: Clerk.Environment) {
    guard self.environment == nil else { return }
    self.environment = environment
  }
}

@MainActor
@Suite(.serialized)
struct CacheManagerTests {
  @Test
  func savedEnvironmentLoadsOnNextLaunch() async {
    let keychain = InMemoryKeychain()
    let writes = KeychainWriteQueue()
    CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes).saveEnvironment(.mock)
    await writes.waitForPendingWrites()

    let coordinator = MockCacheCoordinator()
    CacheManager(coordinator: coordinator, keychain: keychain, writes: writes).loadCachedData()

    #expect(coordinator.environment == .mock)
  }

  @Test
  func cachedEnvironmentDoesNotReplaceAFreshOneOnClerk() async {
    let keychain = InMemoryKeychain()
    let writes = KeychainWriteQueue()
    CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes).saveEnvironment(.mock)
    await writes.waitForPendingWrites()
    var fresh = Clerk.Environment.mock
    fresh.displayConfig.applicationName = "Fresh"

    let clerk = Clerk()
    clerk.environment = fresh
    CacheManager(coordinator: clerk, keychain: keychain, writes: writes).loadCachedData()

    #expect(clerk.environment?.displayConfig.applicationName == "Fresh")
  }

  @Test
  func shutdownIgnoresLaterSaves() async throws {
    let keychain = InMemoryKeychain()
    let writes = KeychainWriteQueue()
    let cacheManager = CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes)

    cacheManager.shutdown()
    cacheManager.saveEnvironment(.mock)
    await writes.waitForPendingWrites()

    #expect(try keychain.data(forKey: ClerkKeychainKey.cachedEnvironment.rawValue) == nil)
  }

  @Test
  func savingTheEnvironmentDoesNotWriteOnTheMainThread() async {
    let keychain = ThreadRecordingKeychain()
    let writes = KeychainWriteQueue()
    CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes).saveEnvironment(.mock)
    await writes.waitForPendingWrites()

    #expect(keychain.mainThreadWrites.isEmpty)
    #expect(keychain.backgroundWrites == [ClerkKeychainKey.cachedEnvironment.rawValue])
  }

  @Test
  func restoringTheCachedEnvironmentDoesNotWriteItBack() async throws {
    let keychain = ThreadRecordingKeychain()
    let writes = KeychainWriteQueue()
    try keychain.set(JSONEncoder.clerkEncoder.encode(Clerk.Environment.mock), forKey: ClerkKeychainKey.cachedEnvironment.rawValue)
    let restoring = CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes)

    restoring.loadCachedData()
    restoring.saveEnvironment(.mock)
    await writes.waitForPendingWrites()

    #expect(keychain.backgroundWrites.isEmpty)
  }

  @Test
  func onlyEnvironmentsThatDifferFromTheStoredOneAreWritten() async {
    let keychain = ThreadRecordingKeychain()
    let writes = KeychainWriteQueue()
    let cacheManager = CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes)
    var changed = Clerk.Environment.mock
    changed.displayConfig.applicationName = "Changed"

    for environment in [Clerk.Environment.mock, .mock, changed, .mock] {
      cacheManager.saveEnvironment(environment)
      await writes.waitForPendingWrites()
    }

    #expect(keychain.backgroundWrites.count == 3)
  }

  @Test
  func clearingLocalStorageWritesTheEnvironmentAgain() async throws {
    let keychain = ThreadRecordingKeychain()
    let writes = KeychainWriteQueue()
    let cacheManager = CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes)

    cacheManager.saveEnvironment(.mock)
    await writes.waitForPendingWrites()
    try cacheManager.handle(.localStorageDidClear, from: Clerk())
    cacheManager.saveEnvironment(.mock)
    await writes.waitForPendingWrites()

    #expect(keychain.backgroundWrites.count == 2)
  }

  @Test(arguments: [false, true])
  func aFailedWriteIsRetriedWithTheSameEnvironment(writesOnCallingThread: Bool) async throws {
    let keychain = FailableIdentityKeychain()
    let writes = KeychainWriteQueue(callingThreadWrites: writesOnCallingThread ? [.set, .delete] : [])
    let cacheManager = CacheManager(coordinator: MockCacheCoordinator(), keychain: keychain, writes: writes)

    keychain.failsWrites = true
    cacheManager.saveEnvironment(.mock)
    if !writesOnCallingThread {
      await writes.waitForPendingWrites()
    }
    keychain.failsWrites = false
    cacheManager.saveEnvironment(.mock)
    await writes.waitForPendingWrites()

    #expect(try keychain.hasItem(forKey: ClerkKeychainKey.cachedEnvironment.rawValue))
  }

  @Test
  func missingOrCorruptCacheIsIgnored() throws {
    let keychain = InMemoryKeychain()
    let writes = KeychainWriteQueue()
    let coordinator = MockCacheCoordinator()
    CacheManager(coordinator: coordinator, keychain: keychain, writes: writes).loadCachedData()
    #expect(coordinator.environment == nil)

    try keychain.set(Data("not json".utf8), forKey: ClerkKeychainKey.cachedEnvironment.rawValue)
    CacheManager(coordinator: coordinator, keychain: keychain, writes: writes).loadCachedData()
    #expect(coordinator.environment == nil)
  }
}
