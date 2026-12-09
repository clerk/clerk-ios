//
//  ReverificationResult.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import Foundation

/// What happened in Clerk's reverification sheet, returned by ``Clerk/reverify(_:)``.
public struct ReverificationResult: Equatable, Sendable {
  /// The password the user set in the sheet, or `nil` when they verified without resetting it.
  ///
  /// The sheet offers a reset when Clerk rejects the user's current password, for example because
  /// it was found in a data breach. Once the user resets it, the old password no longer works, so a
  /// request that sends the password it had before the sheet, such as a form's current password,
  /// should send ``PasswordReset/newPassword`` instead.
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

extension ReverificationResult.PasswordReset: CustomStringConvertible, CustomDebugStringConvertible {
  public var description: String {
    "PasswordReset(newPassword: ****, signOutOfOtherSessions: \(signOutOfOtherSessions))"
  }

  public var debugDescription: String {
    description
  }
}

#endif
