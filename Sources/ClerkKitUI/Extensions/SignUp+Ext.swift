//
//  SignUp+Ext.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import Foundation

extension SignUp {
  static let fieldPriority: [SignUp.Field] = [.emailAddress, .phoneNumber, .username, .password]
  static let individuallyCollectableFields: Set<SignUp.Field> = [.emailAddress, .phoneNumber, .username, .password]
  static let completeProfileFields: Set<SignUp.Field> = [.firstName, .lastName, .legalAccepted]

  var emailVerification: Verification? {
    verifications["email_address"] ?? nil
  }

  @MainActor
  func emailVerificationStrategy(preferredEmailStrategy: FactorStrategy? = nil) -> FactorStrategy {
    if let strategy = emailVerification?.strategy {
      return strategy
    }

    let verifications = Clerk.shared.environment?.userSettings.attributes["email_address"]?.verifications ?? []
    if let preferredEmailStrategy,
       preferredEmailStrategy == .emailCode || preferredEmailStrategy == .emailLink,
       verifications.contains(preferredEmailStrategy.rawValue)
    {
      return preferredEmailStrategy
    }

    if verifications.contains(FactorStrategy.emailLink.rawValue) {
      return .emailLink
    }

    return .emailCode
  }

  var firstFieldToCollect: SignUp.Field? {
    missingFields.sortedByPriority(SignUp.fieldPriority).first
  }

  var firstFieldToVerify: SignUp.Field? {
    unverifiedFields.sortedByPriority(SignUp.fieldPriority).first
  }

  func fieldIsRequired(field: SignUp.Field) -> Bool {
    requiredFields.contains(field)
  }

  var firstVerification: Verification? {
    guard let firstFieldToVerify else { return nil }
    return verifications.first(where: { $0.key == firstFieldToVerify.rawValue })?.value
  }

  func fieldWasCollected(field: SignUp.Field) -> Bool {
    switch field {
    case .emailAddress:
      emailAddress != nil
    case .phoneNumber:
      phoneNumber != nil
    case .username:
      username != nil
    case .password:
      passwordEnabled
    case .firstName:
      firstName != nil
    case .lastName:
      lastName != nil
    default:
      false
    }
  }

  var canCompleteProfileHandleMissingFields: Bool {
    let allSupportedFields = SignUp.individuallyCollectableFields.union(SignUp.completeProfileFields)
    return missingFields.allSatisfy { allSupportedFields.contains($0) }
  }
}

#endif
