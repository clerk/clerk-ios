//
//  DependencyContainer.swift
//  Clerk
//

import Foundation

final class DependencyContainer: Dependencies {
  private struct KeychainStorages {
    let shared: any KeychainStorage
    let appLocal: any KeychainStorage
    let identity: any KeychainStorage
    let identityIsInAccessGroup: Bool
    let cacheKeychain: CacheKeychain
  }

  private enum CacheKeychain {
    case dataProtection
    case dataProtectionMigratingFromFileBased
    case fileBased
  }

  // MARK: - Core Dependencies

  let networkingPipeline: NetworkingPipeline
  let keychain: any KeychainStorage
  let appLocalKeychain: any KeychainStorage
  let identityStore: ClerkIdentityStore
  let cacheWrites: KeychainWriteQueue
  let identityIsInAccessGroup: Bool
  let biometricCredentialKeyManager: any BiometricCredentialKeyManagerProtocol
  let biometricCredentialStore: any BiometricCredentialLocalStoreProtocol
  let configurationManager: ConfigurationManager
  let apiClient: APIClient
  let transport: any APITransport
  let telemetryCollector: any TelemetryCollectorProtocol

  // MARK: - Magic Link

  let magicLinkStore: MagicLinkStore

  // MARK: - Logging

  let sessionStatusLogger: SessionStatusLogger

  // MARK: - Initialization

  /// Creates a new dependency container with the provided configuration.
  ///
  /// - Parameters:
  ///   - publishableKey: The publishable key from Clerk Dashboard.
  ///   - options: Configuration options for the Clerk instance.
  ///
  /// - Throws: `ClerkInitializationError` if the publishable key is missing or invalid, or configuration fails.
  @MainActor
  convenience init(
    publishableKey: String,
    options: Clerk.Options,
    runtimeScope: ClerkRuntimeScope,
    probesAccessGroupOverride: Bool? = nil,
    keychainStorageOverride: (any KeychainStorage)? = nil,
    ownerIdentifierProvider: () -> String? = { Bundle.main.bundleIdentifier }
  ) throws {
    let configurationManager = ConfigurationManager()
    try configurationManager.configure(publishableKey: publishableKey, options: options)

    // Note: frontendApiUrl is always extracted from the publishable key, even when using a proxy,
    // because it's needed for passkey authentication which requires the original Clerk domain
    // (not the proxy domain) as the relying party identifier.
    let baseURL = configurationManager.proxyConfiguration?.baseURL ?? URL(string: configurationManager.frontendApiUrl)!

    self.init(
      configurationManager: configurationManager,
      baseURL: baseURL,
      options: options,
      runtimeScope: runtimeScope,
      probesAccessGroup: probesAccessGroupOverride ?? !EnvironmentDetection.isRunningInTests,
      keychainStorageOverride: keychainStorageOverride,
      ownerIdentifierProvider: ownerIdentifierProvider
    )
  }

  /// Creates the container of a `Clerk` instance that `configure` has not set up, such as the
  /// unconfigured fallback `Clerk.shared` returns. It has no publishable key and never starts.
  @MainActor
  static func unconfigured(runtimeScope: ClerkRuntimeScope) -> DependencyContainer {
    DependencyContainer(
      configurationManager: ConfigurationManager(),
      baseURL: URL(string: "https://clerk.clerk.dev")!,
      options: .init(),
      runtimeScope: runtimeScope,
      probesAccessGroup: false,
      keychainStorageOverride: nil,
      ownerIdentifierProvider: { Bundle.main.bundleIdentifier }
    )
  }

  @MainActor
  private init(
    configurationManager: ConfigurationManager,
    baseURL: URL,
    options: Clerk.Options,
    runtimeScope: ClerkRuntimeScope,
    probesAccessGroup: Bool,
    keychainStorageOverride: (any KeychainStorage)?,
    ownerIdentifierProvider: () -> String?
  ) {
    self.configurationManager = configurationManager
    sessionStatusLogger = SessionStatusLogger()

    networkingPipeline = .clerkDefault(runtimeScope: runtimeScope)
      .appendingRequestMiddleware(options.middleware.request)
      .appendingResponseMiddleware(options.middleware.response)
    let keychainStorages = Self.makeKeychainStorages(
      options: options,
      ownerIdentifier: ownerIdentifierProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
      probesAccessGroup: probesAccessGroup,
      keychainStorageOverride: keychainStorageOverride
    )
    let cacheWrites = Self.makeCacheWrites(cacheKeychain: keychainStorages.cacheKeychain)
    self.cacheWrites = cacheWrites
    keychain = keychainStorages.shared
    appLocalKeychain = keychainStorages.appLocal
    identityStore = ClerkIdentityStore(
      keychain: keychainStorages.identity,
      clientKeychain: keychainStorages.appLocal,
      cacheWrites: cacheWrites
    )
    identityIsInAccessGroup = keychainStorages.identityIsInAccessGroup
    biometricCredentialKeyManager = BiometricCredentialKeyManager()
    biometricCredentialStore = BiometricCredentialLocalStore(keychain: appLocalKeychain)

    magicLinkStore = MagicLinkStore(keychain: appLocalKeychain)

    let pipeline = networkingPipeline
    apiClient = APIClient(baseURL: baseURL, runtimeScope: runtimeScope) { @Sendable configuration in
      configuration.pipeline = pipeline
      configuration.decoder = .clerkDecoder
      configuration.encoder = .clerkEncoder
      configuration.sessionConfiguration.httpAdditionalHeaders = [
        "Content-Type": "application/x-www-form-urlencoded",
        "clerk-api-version": Clerk.apiVersion,
        "x-ios-sdk-version": Clerk.sdkVersion,
        "x-mobile": Self.mobileHeaderValue,
      ]
    }
    transport = apiClient

    telemetryCollector = Self.createTelemetryCollector(
      publishableKey: configurationManager.publishableKey,
      options: options
    )
  }

  /// The file-based macOS keychain deadlocks when two threads call it at once. The host app may
  /// call it from the main thread, so Clerk's writes to it stay there too.
  private static func makeCacheWrites(cacheKeychain: CacheKeychain) -> KeychainWriteQueue {
    switch cacheKeychain {
    case .dataProtection:
      KeychainWriteQueue()
    case .dataProtectionMigratingFromFileBased:
      KeychainWriteQueue(callingThreadWrites: [.delete])
    case .fileBased:
      KeychainWriteQueue(callingThreadWrites: [.set, .delete])
    }
  }

  private static func makeKeychainStorage(config: Clerk.Options.KeychainConfig) -> any KeychainStorage {
    makeKeychainStorage(service: config.service, accessGroup: config.normalizedAccessGroup)
  }

  private static func makeKeychainStorages(
    options: Clerk.Options,
    ownerIdentifier: String?,
    probesAccessGroup: Bool,
    keychainStorageOverride: (any KeychainStorage)?
  ) -> KeychainStorages {
    if let keychainStorageOverride {
      return KeychainStorages(
        shared: keychainStorageOverride,
        appLocal: keychainStorageOverride,
        identity: keychainStorageOverride,
        identityIsInAccessGroup: false,
        cacheKeychain: platformDefaultCacheKeychain
      )
    }

    let config = options.keychainConfig
    let configured = makeKeychainStorage(config: config)
    guard config.normalizedAccessGroup != nil else {
      return KeychainStorages(
        shared: configured,
        appLocal: configured,
        identity: configured,
        identityIsInAccessGroup: false,
        cacheKeychain: platformDefaultCacheKeychain
      )
    }

    // Queries without an access group span every group the app belongs to, so private state
    // needs a service of its own to stay out of the shared group.
    let allGroups = makeKeychainStorage(service: config.service, accessGroup: nil)
    let isInGroup = !probesAccessGroup || canAccessAccessGroup(configured)
    let appLocal = makeAppLocalKeychainStorage(
      service: "\(ownerIdentifier.nilIfEmpty ?? config.service).clerk.app",
      previousStorage: allGroups,
      canUseDataProtectionKeychain: isInGroup
    )
    return KeychainStorages(
      shared: configured,
      appLocal: appLocal.storage,
      identity: isInGroup ? configured : allGroups,
      identityIsInAccessGroup: isInGroup,
      cacheKeychain: appLocal.cacheKeychain
    )
  }

  /// On macOS, `SecItem` calls use the file-based keychain unless they ask for the data protection keychain.
  private static var platformDefaultCacheKeychain: CacheKeychain {
    #if os(macOS)
    .fileBased
    #else
    .dataProtection
    #endif
  }

  private static func canAccessAccessGroup(_ keychain: any KeychainStorage) -> Bool {
    do {
      _ = try keychain.hasItem(forKey: ClerkKeychainKey.clerkDeviceToken.rawValue)
      return true
    } catch let error as KeychainError where error.isMissingEntitlement {
      ClerkLogger.error(
        "Clerk cannot access the configured Keychain access group, so authentication stays local to this app. Add the access group to this app's Keychain Sharing entitlement, then relaunch."
      )
      return false
    } catch {
      ClerkLogger.logError(error, message: "Failed to read the configured Keychain access group")
      return true
    }
  }

  private static func makeKeychainStorage(
    service: String,
    accessGroup: String?
  ) -> any KeychainStorage {
    let legacyKeychain = SystemKeychain(
      service: service,
      accessGroup: accessGroup
    )

    #if os(macOS)
    guard accessGroup != nil else {
      return legacyKeychain
    }

    let dataProtectionKeychain = SystemKeychain(
      service: service,
      accessGroup: accessGroup,
      useDataProtectionKeychain: true
    )

    return MigratingKeychainStorage(
      primary: dataProtectionKeychain,
      fallback: legacyKeychain
    )
    #else
    return legacyKeychain
    #endif
  }

  /// Storage private to this app. On macOS, an app that can reach its access group has the Keychain
  /// entitlement, so its private state goes in the data protection keychain too: the file-based
  /// keychain asks for the login password whenever a build with a different code signature reads
  /// an item.
  private static func makeAppLocalKeychainStorage(
    service: String,
    previousStorage: any KeychainStorage,
    canUseDataProtectionKeychain: Bool
  ) -> (storage: MigratingKeychainStorage, cacheKeychain: CacheKeychain) {
    let legacyKeychain = SystemKeychain(service: service, accessGroup: nil)

    #if os(macOS)
    if canUseDataProtectionKeychain {
      let storage = MigratingKeychainStorage(
        primary: SystemKeychain(service: service, accessGroup: nil, useDataProtectionKeychain: true),
        fallbacks: [legacyKeychain, previousStorage]
      )
      return (storage, .dataProtectionMigratingFromFileBased)
    }
    #endif

    return (
      MigratingKeychainStorage(primary: legacyKeychain, fallbacks: [previousStorage]),
      platformDefaultCacheKeychain
    )
  }

  static var mobileHeaderValue: String {
    #if os(macOS) || targetEnvironment(macCatalyst)
    "0"
    #else
    "1"
    #endif
  }

  @MainActor
  private static func createTelemetryCollector(
    publishableKey: String,
    options: Clerk.Options
  ) -> any TelemetryCollectorProtocol {
    guard options.telemetryEnabled else {
      return NoOpTelemetryCollector()
    }

    let telemetryOptions = TelemetryCollectorOptions(
      samplingRate: 1.0,
      maxBufferSize: 5,
      flushInterval: 30.0,
      disableThrottling: false
    )

    let instanceType: InstanceEnvironmentType = publishableKey.starts(with: "pk_live_") ? .production : .development

    return TelemetryCollector(
      options: telemetryOptions,
      networkRequester: URLSession.shared,
      environment: StandaloneTelemetryEnvironment(
        publishableKey: publishableKey,
        instanceType: instanceType,
        telemetryEnabled: options.telemetryEnabled
      )
    )
  }
}
