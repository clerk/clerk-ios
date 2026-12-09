//
//  ReverificationResult.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import Foundation

/// What happened in Clerk's reverification sheet, returned by ``Clerk/reverify(_:)``.
public struct ReverificationResult: Equatable, Sendable {
  /// The password the user set in the sheet, or `nil` when they verified without resetting it.
  ///
  /// The sheet offers a reset when Clerk rejects the user's current password, for example because
  /// it was found in a data breach. Clerk saves the new password when the user verifies, so a
  /// retried password change shouldn't send it again: reload the user instead.
  public let passwordReset: PasswordReset?

  public init(passwordReset: PasswordReset? = nil) {
    self.passwordReset = passwordReset
  }

  /// A password the user reset in the reverification sheet.
  public struct PasswordReset: Equatable, Sendable {
    /// The password the user set.
    public let newPassword: String

    /// Whether the user chose to sign out of their other sessions when they reset it.
    public let signOutOfOtherSessions: Bool

    public init(newPassword: String, signOutOfOtherSessions: Bool) {
      self.newPassword = newPassword
      self.signOutOfOtherSessions = signOutOfOtherSessions
    }
  }
}

extension ReverificationResult.PasswordReset: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  public var description: String {
    "PasswordReset(newPassword: \(ClerkLogRedaction.placeholder), signOutOfOtherSessions: \(signOutOfOtherSessions))"
  }

  public var debugDescription: String {
    description
  }

  public var customMirror: Mirror {
    Mirror(self, children: ["signOutOfOtherSessions": signOutOfOtherSessions], displayStyle: .struct)
  }
}

#endif
