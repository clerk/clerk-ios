//
//  AuthNavigation.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import Foundation
import SwiftUI

@MainActor
@Observable
final class AuthNavigation {
  var path: [AuthView.Destination] = [] {
    didSet {
      if oldValue != path {
        revision &+= 1
      }
    }
  }

  @ObservationIgnored private var revision = 0

  var preferredEmailStrategy: FactorStrategy?

  init(preferredEmailStrategy: FactorStrategy? = nil) {
    self.preferredEmailStrategy = preferredEmailStrategy
  }

  struct Action: Equatable {
    fileprivate let revision: Int
  }

  func beginAction() -> Action {
    Action(revision: revision)
  }

  func invalidatePendingActions() {
    revision &+= 1
  }

  func isCurrent(_ action: Action) -> Bool {
    action.revision == revision
  }

  @MainActor
  func setToStepForStatus(signIn: SignIn) {
    switch signIn.status {
    case .complete:
      return
    case .needsIdentifier:
      path = []
    case .needsFirstFactor:
      guard let factor = signIn.startingFirstFactor(preferredEmailStrategy: preferredEmailStrategy) else {
        ClerkLogger.info("Navigating to GetHelp: No starting first factor available for sign-in", force: true)
        path.append(AuthView.Destination.getHelp(.signIn))
        return
      }
      path.append(AuthView.Destination.signInFactorOne(factor: factor))
    case .needsSecondFactor:
      guard let factor = signIn.startingSecondFactor else {
        ClerkLogger.info("Navigating to GetHelp: No starting second factor available for sign-in", force: true)
        path.append(AuthView.Destination.getHelp(.signIn))
        return
      }

      path.append(AuthView.Destination.signInFactorTwo(factor: factor))
    case .needsNewPassword:
      path.append(AuthView.Destination.signInSetNewPassword(token: nil))
    case .needsClientTrust:
      guard let factor = signIn.startingSecondFactor else {
        ClerkLogger.info("Navigating to GetHelp: No starting second factor available for device trust", force: true)
        path.append(AuthView.Destination.getHelp(.signIn))
        return
      }
      path.append(AuthView.Destination.signInClientTrust(factor: factor))
    case .unknown(let status):
      ClerkLogger.info("Navigating to GetHelp: Sign-in has a status this SDK can't continue from: \(status)", force: true)
      path.append(AuthView.Destination.getHelp(.signIn))
    }
  }

  @MainActor
  func setToStepForStatus(signUp: SignUp) {
    switch signUp.status {
    case .abandoned:
      path = []
    case .missingRequirements:
      handleMissingRequirements(signUp: signUp)
    case .complete:
      return
    case .unknown(let status):
      ClerkLogger.info("Navigating to GetHelp: Sign-up has a status this SDK can't continue from: \(status)", force: true)
      path.append(AuthView.Destination.getHelp(.signUp))
    }
  }

  @MainActor
  private func handleMissingRequirements(signUp: SignUp) {
    if let firstFieldToVerify = signUp.firstFieldToVerify {
      handleFieldToVerify(signUp: signUp, field: firstFieldToVerify)
    } else if let nextFieldToCollect = signUp.firstFieldToCollect {
      handleFieldToCollect(signUp: signUp, field: nextFieldToCollect)
    }
  }

  @MainActor
  private func handleFieldToVerify(signUp: SignUp, field: SignUp.Field) {
    switch field {
    case .emailAddress:
      guard let emailAddress = signUp.emailAddress else {
        path = []
        return
      }
      if signUp.emailVerificationStrategy(preferredEmailStrategy: preferredEmailStrategy) == .emailLink {
        path.append(AuthView.Destination.signUpEmailLink)
      } else {
        path.append(AuthView.Destination.signUpCode(.email(emailAddress)))
      }
    case .phoneNumber:
      guard let phoneNumber = signUp.phoneNumber else {
        path = []
        return
      }
      path.append(AuthView.Destination.signUpCode(.phone(phoneNumber)))
    default:
      path = []
    }
  }

  @MainActor
  private func handleFieldToCollect(signUp: SignUp, field: SignUp.Field) {
    switch field {
    case .password:
      path.append(AuthView.Destination.signUpCollectField(.password))
    case .emailAddress:
      path.append(AuthView.Destination.signUpCollectField(.emailAddress))
    case .phoneNumber:
      path.append(AuthView.Destination.signUpCollectField(.phoneNumber))
    case .username:
      path.append(AuthView.Destination.signUpCollectField(.username))
    default:
      if signUp.canCompleteProfileHandleMissingFields {
        path.append(AuthView.Destination.signUpCompleteProfile)
      } else {
        let allSupportedFields = SignUp.individuallyCollectableFields.union(SignUp.completeProfileFields)
        let unsupportedFields = signUp.missingFields.filter { !allSupportedFields.contains($0) }
        let unsupportedFieldStrings = unsupportedFields.map { $0.rawValue }.joined(separator: ", ")
        ClerkLogger.info("Navigating to GetHelp: Sign-up has unsupported missing fields: \(unsupportedFieldStrings)", force: true)
        path.append(AuthView.Destination.getHelp(.signUp))
      }
    }
  }
}

#endif
