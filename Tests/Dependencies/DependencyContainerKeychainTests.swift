//
//  DependencyContainerKeychainTests.swift
//  Clerk
//

@testable import ClerkKit
import Foundation
import Testing

struct DependencyContainerKeychainTests {
  @Test
  @MainActor
  func keychainStorageWithoutAccessGroupUsesSystemKeychain() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(
        keychainConfig: .init(service: "service")
      ),
      runtimeScope: ClerkRuntimeScope()
    )

    #expect(container.keychain is SystemKeychain)
  }

  @Test
  @MainActor
  func cacheWritesToTheFileBasedKeychainStayOnTheCallingThread() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service")),
      runtimeScope: ClerkRuntimeScope(),
      applicationIdentifierEntitlementProvider: { nil }
    )

    #if os(macOS)
    #expect(container.cacheWrites.callingThreadWrites == [.set, .delete])
    #else
    #expect(container.cacheWrites.callingThreadWrites.isEmpty)
    #endif
  }

  @Test
  @MainActor
  func cacheSetsRunInTheBackgroundWhenTheCachesAreInTheDataProtectionKeychain() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service", accessGroup: "group.example")),
      runtimeScope: ClerkRuntimeScope(),
      ownerIdentifierProvider: { "com.example.app" }
    )

    #if os(macOS)
    #expect(container.cacheWrites.callingThreadWrites == [.delete])
    #else
    #expect(container.cacheWrites.callingThreadWrites.isEmpty)
    #endif
  }

  @Test
  @MainActor
  func identityIsStoredInTheConfiguredKeychain() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service")),
      runtimeScope: ClerkRuntimeScope()
    )

    #expect(container.identityStore.keychain is SystemKeychain)
    #expect(!container.identityIsInAccessGroup)
  }

  @Test
  @MainActor
  func anAccessGroupSharesTheIdentityAndKeepsPrivateStatePerApp() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service", accessGroup: "group.example")),
      runtimeScope: ClerkRuntimeScope(),
      ownerIdentifierProvider: { "com.example.app" },
      applicationIdentifierEntitlementProvider: { nil }
    )

    #expect(container.identityIsInAccessGroup)
    let privateStorage = try #require(container.appLocalKeychain as? MigratingKeychainStorage)
    let primary = try #require(privateStorage.primary as? SystemKeychain)
    #expect(primary.service == "com.example.app.clerk.app")
    #expect(primary.accessGroup == nil)
    var fallbacks = try privateStorage.fallbacks.map { try #require($0 as? SystemKeychain) }
    #if os(macOS)
    #expect(primary.useDataProtectionKeychain)
    let fileBased = fallbacks.removeFirst()
    #expect(fileBased.service == "com.example.app.clerk.app")
    #expect(fileBased.accessGroup == nil)
    #expect(!fileBased.useDataProtectionKeychain)
    #endif
    #expect(fallbacks.count == 1)
    #expect(fallbacks.first?.service == "service")
    #expect(fallbacks.first?.accessGroup == nil)
  }

  #if os(macOS)
  @Test
  @MainActor
  func withoutAccessToTheGroupOrAnApplicationIdentifierPrivateStateStaysInTheFileBasedKeychain() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service", accessGroup: "group.example")),
      runtimeScope: ClerkRuntimeScope(),
      probesAccessGroupOverride: true,
      ownerIdentifierProvider: { "com.example.app" },
      applicationIdentifierEntitlementProvider: { nil }
    )

    #expect(!container.identityIsInAccessGroup)
    let privateStorage = try #require(container.appLocalKeychain as? MigratingKeychainStorage)
    let primary = try #require(privateStorage.primary as? SystemKeychain)
    #expect(!primary.useDataProtectionKeychain)
    #expect(privateStorage.fallbacks.count == 1)
    #expect(container.cacheWrites.callingThreadWrites == [.set, .delete])
  }
  #endif

  #if os(macOS)
  @Test
  @MainActor
  func deviceTokenRotationUsesOnlyAnAuthorizedPrivateDataProtectionKeychain() throws {
    for identifier in [nil, "TEAM.com.example.app"] {
      let container = try DependencyContainer(
        publishableKey: testPublishableKey,
        options: .init(keychainConfig: .init(service: "service", prefersDataProtectionForDeviceToken: true)),
        runtimeScope: ClerkRuntimeScope(),
        applicationIdentifierEntitlementProvider: { identifier }
      )
      let storage = container.identityStore.keychain
      #expect(storage.supportsBackgroundSets == (identifier != nil))
      #expect(!container.identityIsInAccessGroup)
      if let identifier {
        let migrating = try #require(storage as? MigratingKeychainStorage)
        let primary = try #require(migrating.primary as? SystemKeychain)
        #expect(primary.service == "service")
        #expect(primary.accessGroup == identifier)
        #expect(primary.useDataProtectionKeychain)
        let legacy = try #require(migrating.fallbacks.first as? SystemKeychain)
        #expect(legacy.service == "service")
        #expect(!legacy.useDataProtectionKeychain)
      } else {
        #expect(storage is SystemKeychain)
      }
    }
  }

  @Test
  @MainActor
  func withoutAnAccessGroupPrivateStateMovesToTheDataProtectionKeychainWhenTheAppMayUseIt() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service")),
      runtimeScope: ClerkRuntimeScope(),
      applicationIdentifierEntitlementProvider: { "TEAM.com.example.app" }
    )

    let identity = try #require(container.identityStore.keychain as? SystemKeychain)
    #expect(identity.service == "service")
    #expect(!identity.useDataProtectionKeychain)
    #expect(container.keychain is SystemKeychain)
    let privateStorage = try #require(container.appLocalKeychain as? MigratingKeychainStorage)
    let primary = try #require(privateStorage.primary as? SystemKeychain)
    #expect(primary.service == "service")
    #expect(primary.accessGroup == "TEAM.com.example.app")
    #expect(primary.useDataProtectionKeychain)
    let fallbacks = try privateStorage.fallbacks.map { try #require($0 as? SystemKeychain) }
    #expect(fallbacks.count == 1)
    #expect(fallbacks.first?.service == "service")
    #expect(fallbacks.first?.useDataProtectionKeychain == false)
    #expect(container.cacheWrites.callingThreadWrites == [.delete])
  }

  @Test
  @MainActor
  func withoutAnAccessGroupOrAnApplicationIdentifierPrivateStateStaysInTheFileBasedKeychain() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service")),
      runtimeScope: ClerkRuntimeScope(),
      applicationIdentifierEntitlementProvider: { nil }
    )

    let privateStorage = try #require(container.appLocalKeychain as? SystemKeychain)
    #expect(!privateStorage.useDataProtectionKeychain)
    #expect(container.cacheWrites.callingThreadWrites == [.set, .delete])
  }

  @Test
  @MainActor
  func withoutAccessToTheGroupPrivateStateMovesToTheDataProtectionKeychainWhenTheAppMayUseIt() throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service", accessGroup: "group.example")),
      runtimeScope: ClerkRuntimeScope(),
      probesAccessGroupOverride: true,
      ownerIdentifierProvider: { "com.example.app" },
      applicationIdentifierEntitlementProvider: { "TEAM.com.example.app" }
    )

    #expect(!container.identityIsInAccessGroup)
    let privateStorage = try #require(container.appLocalKeychain as? MigratingKeychainStorage)
    let primary = try #require(privateStorage.primary as? SystemKeychain)
    #expect(primary.service == "com.example.app.clerk.app")
    #expect(primary.accessGroup == "TEAM.com.example.app")
    #expect(primary.useDataProtectionKeychain)
    #expect(container.cacheWrites.callingThreadWrites == [.delete])
  }

  @Test(arguments: [false, true])
  @MainActor
  func withAnApplicationIdentifierPrivateStateNamesItsGroupAndReadsEveryEarlierPlace(probesAccessGroup: Bool) throws {
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(keychainConfig: .init(service: "service", accessGroup: "group.example")),
      runtimeScope: ClerkRuntimeScope(),
      probesAccessGroupOverride: probesAccessGroup,
      ownerIdentifierProvider: { "com.example.app" },
      applicationIdentifierEntitlementProvider: { "TEAM.com.example.app" }
    )

    let privateStorage = try #require(container.appLocalKeychain as? MigratingKeychainStorage)
    let primary = try #require(privateStorage.primary as? SystemKeychain)
    #expect(primary.service == "com.example.app.clerk.app")
    #expect(primary.accessGroup == "TEAM.com.example.app")
    #expect(primary.useDataProtectionKeychain)
    let fallbacks = try privateStorage.fallbacks.map { try #require($0 as? SystemKeychain) }
    #expect(fallbacks.map(\.service) == ["com.example.app.clerk.app", "service", "com.example.app.clerk.app", "service"])
    #expect(fallbacks.map(\.accessGroup) == [nil, "TEAM.com.example.app", nil, nil])
    #expect(fallbacks.map(\.useDataProtectionKeychain) == [true, true, false, false])
  }

  @Test
  func anAppRefusedTheDataProtectionKeychainCannotUseItsGroup() {
    #expect(!DependencyContainer.canUseDataProtectionKeychain(accessGroup: "TEAM.com.example.app"))
  }
  #endif

  @Test
  @MainActor
  func injectedKeychainHoldsEveryStore() throws {
    let keychain = InMemoryKeychain()
    let container = try DependencyContainer(
      publishableKey: testPublishableKey,
      options: .init(),
      runtimeScope: ClerkRuntimeScope(),
      probesAccessGroupOverride: false,
      keychainStorageOverride: keychain
    )

    #expect((container.keychain as? InMemoryKeychain) === keychain)
    #expect((container.appLocalKeychain as? InMemoryKeychain) === keychain)
    #expect((container.identityStore.keychain as? InMemoryKeychain) === keychain)
  }
}
