//
//  CacheManager.swift
//  Clerk
//
//  Created on 2025-01-27.
//

import Foundation
import os

protocol CacheCoordinator: AnyObject, Sendable {
  /// Sets the environment if the current environment is empty.
  @MainActor func setEnvironmentIfNeeded(_ environment: Clerk.Environment)
}

@MainActor
final class CacheManager {
  private weak var coordinator: (any CacheCoordinator)?
  private let keychain: any KeychainStorage
  private let writes: KeychainWriteQueue
  private var isShutdown = false
  private let storedEnvironment = OSAllocatedUnfairLock<Clerk.Environment?>(initialState: nil)

  init(coordinator: any CacheCoordinator, keychain: any KeychainStorage, writes: KeychainWriteQueue) {
    self.coordinator = coordinator
    self.keychain = keychain
    self.writes = writes
  }

  func loadCachedData() {
    do {
      guard let data = try keychain.data(forKey: ClerkKeychainKey.cachedEnvironment.rawValue) else {
        return
      }
      let environment = try JSONDecoder.clerkDecoder.decode(Clerk.Environment.self, from: data)
      storedEnvironment.withLock { $0 = environment }
      coordinator?.setEnvironmentIfNeeded(environment)
    } catch {
      ClerkLogger.logError(
        error,
        message: "Failed to load cached environment from keychain. This is non-critical and initialization will continue."
      )
    }
  }

  func saveEnvironment(_ environment: Clerk.Environment) {
    guard !isShutdown else { return }
    let isStored = storedEnvironment.withLock { stored in
      guard stored != environment else { return true }
      stored = environment
      return false
    }
    guard !isStored else { return }
    let keychain = keychain
    let storedEnvironment = storedEnvironment
    writes.enqueue(.cachedEnvironment, .set) {
      do {
        try keychain.set(
          JSONEncoder.clerkEncoder.encode(environment),
          forKey: ClerkKeychainKey.cachedEnvironment.rawValue
        )
      } catch {
        ClerkLogger.logError(
          error,
          message: "Failed to save environment to keychain. This is non-critical but may affect offline functionality."
        )
        storedEnvironment.withLock { stored in
          if stored == environment {
            stored = nil
          }
        }
      }
    }
  }

  func shutdown() {
    isShutdown = true
    coordinator = nil
  }
}

extension CacheManager: ClerkInternalStateChangeObserver {
  func handle(_ change: ClerkInternalStateChange, from clerk: Clerk) throws {
    switch change {
    case .environmentDidChange:
      if let environment = clerk.environment {
        saveEnvironment(environment)
      }
    case .localStorageDidClear:
      storedEnvironment.withLock { $0 = nil }
    case .clientDidChange, .deviceTokenDidChange, .identityDidChange, .applicationDidEnterForeground:
      break
    }
  }
}
