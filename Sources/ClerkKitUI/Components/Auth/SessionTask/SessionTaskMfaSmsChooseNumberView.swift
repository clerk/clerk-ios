//
//  SessionTaskMfaSmsChooseNumberView.swift
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

struct SessionTaskMfaSmsChooseNumberView: View {
  @Environment(Clerk.self) private var clerk
  @Environment(AuthNavigation.self) private var navigation
  @Environment(\.clerkTheme) private var theme
  @Environment(CodeLimiter.self) private var codeLimiter

  @State private var error: Error?
  @State private var isSubmittingPhone = false
  @State private var didNavigateAway = false
  @State private var addPhoneNumberIsPresented = false
  @State private var isReservingForSecondFactor = false
  @State private var selectedPhoneNumberId: String?
  @State private var phoneSubmitAction: AuthNavigation.Action?

  let token: AuthFlowPresentationToken

  private var user: User? {
    clerk.user
  }

  private var availablePhoneNumbers: [PhoneNumber] {
    (user?.phoneNumbersAvailableForMfa ?? [])
      .sorted { $0.createdAt < $1.createdAt }
  }

  private var selectedPhoneNumber: PhoneNumber? {
    availablePhoneNumbers.first { $0.id == selectedPhoneNumberId }
  }

  var body: some View {
    ScrollView {
      if Self.showsAddPhoneForm(
        hasAvailablePhoneNumbers: !availablePhoneNumbers.isEmpty,
        isReservingForSecondFactor: isReservingForSecondFactor,
        isSubmittingPhone: isSubmittingPhone
      ) {
        addPhoneContent
      } else {
        chooseNumberContent
      }
    }
    #if os(iOS)
    .scrollDismissesKeyboard(.interactively)
    #endif
    .clerkErrorPresenting($error)
    .background(theme.colors.background)
    #if os(iOS)
    .navigationBarTitleDisplayMode(.inline)
    #elseif os(macOS)
    .macOSBackButton()
    #endif
    .preGlassSolidNavBar()
    .toolbar {
      UserButtonToolbarItem(presentationContext: .sessionTaskToolbar)
    }
    .onChange(of: navigation.path) { oldPath, newPath in
      if newPath.count > oldPath.count {
        didNavigateAway = true
      } else if newPath.count < oldPath.count, didNavigateAway {
        // On macOS, onDisappear doesn't fire on back navigation so we reset here.
        didNavigateAway = false
        isSubmittingPhone = false
      }
    }
    .onDisappear {
      guard didNavigateAway else { return }
      didNavigateAway = false
      isSubmittingPhone = false
      isReservingForSecondFactor = false
    }
    .clerkSheet(isPresented: $addPhoneNumberIsPresented) {
      NavigationStack {
        ScrollView {
          SessionTaskAddPhoneForm(
            token: token,
            onPhoneNumberCreated: { _ in
              addPhoneNumberIsPresented = false
            }
          )
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .background(theme.colors.background)
        .toolbar {
          DismissToolbarItem {
            addPhoneNumberIsPresented = false
          }
        }
      }
      .presentationBackground(theme.colors.background)
      .tint(theme.colors.primary)
    }
  }

  private var addPhoneContent: some View {
    SessionTaskAddPhoneForm(
      onBeginSubmit: {
        isSubmittingPhone = true
        phoneSubmitAction = navigation.beginAction()
      },
      onError: { error in
        isSubmittingPhone = false
        if let phoneSubmitAction, !navigation.isCurrent(phoneSubmitAction) { return }
        if Self.chooserPresentsAddPhoneError(
          error,
          hasAvailablePhoneNumbers: !availablePhoneNumbers.isEmpty,
          isReservingForSecondFactor: isReservingForSecondFactor
        ) {
          self.error = error
        }
      },
      token: token,
      onPhoneNumberCreated: { newPhoneNumber in
        guard clerk.authFlowPresentationIsCurrent(token) else { return }
        do {
          try await newPhoneNumber.sendCode()
        } catch {
          selectedPhoneNumberId = newPhoneNumber.id
          throw error
        }
        guard clerk.authFlowPresentationIsCurrent(token) else { return }
        codeLimiter.recordCodeSent(for: newPhoneNumber.phoneNumber)
        guard let phoneSubmitAction else { return }
        navigation.appendPostAuthDestination(
          .taskVerifySms(phoneNumber: newPhoneNumber, token: token),
          ifStillCurrent: phoneSubmitAction
        )
      }
    )
  }

  private var chooseNumberContent: some View {
    VStack(spacing: 0) {
      SessionTaskHeaderSection(
        title: "Add SMS code verification",
        subtitle: "Choose the phone number you want to use for SMS code two-step verification"
      )
      .padding(.bottom, 32)

      VStack(spacing: 12) {
        ForEach(availablePhoneNumbers) { phoneNumber in
          Button {
            if selectedPhoneNumberId != phoneNumber.id {
              navigation.invalidatePendingActions()
            }
            selectedPhoneNumberId = phoneNumber.id
          } label: {
            AddMfaSmsRow(
              phoneNumber: phoneNumber,
              isSelected: selectedPhoneNumberId == phoneNumber.id
            )
          }
          .buttonStyle(.pressedBackground)
        }
      }
      .padding(.bottom, 24)

      AsyncButton {
        guard let selectedPhoneNumber else { return }
        await continueWithPhoneNumber(selectedPhoneNumber)
      } label: { isRunning in
        ContinueButtonLabelView(isActive: isRunning)
      }
      .buttonStyle(.primary())
      .disabled(selectedPhoneNumber == nil)
      .padding(.bottom, 24)

      Button {
        navigation.invalidatePendingActions()
        addPhoneNumberIsPresented = true
      } label: {
        Text("Add phone number", bundle: .module)
      }
      .buttonStyle(
        .primary(
          config: .init(
            emphasis: .none,
            size: .small
          )
        )
      )
      .padding(.bottom, 32)

      SecuredByClerkView()
    }
    .padding(16)
    .sensoryFeedback(.selection, trigger: selectedPhoneNumberId)
  }

  private func continueWithPhoneNumber(_ phoneNumber: PhoneNumber) async {
    guard clerk.authFlowPresentationIsCurrent(token) else { return }
    let action = navigation.beginAction()
    if phoneNumber.verification?.status == .verified {
      isReservingForSecondFactor = true
      do {
        let reserved = try await clerk.reverify { try await phoneNumber.setReservedForSecondFactor() }
        guard clerk.authFlowPresentationIsCurrent(token) else { return }
        if let backupCodes = reserved.backupCodes, !backupCodes.isEmpty {
          navigation.appendPostAuthDestination(
            .backupCodes(
              backupCodes: backupCodes,
              mfaType: .phoneCode,
              token: token
            )
          )
        } else {
          _ = clerk.finishAuthFlowPresentation(token)
        }
      } catch {
        isReservingForSecondFactor = false
        if error.isUserCancelledError { return }
        ClerkLogger.error("Failed to reserve phone number for second factor", error: error)
        guard navigation.isCurrent(action) else { return }
        self.error = error
      }
    } else {
      do {
        try await phoneNumber.sendCode()
        guard clerk.authFlowPresentationIsCurrent(token) else { return }
        codeLimiter.recordCodeSent(for: phoneNumber.phoneNumber)
        navigation.appendPostAuthDestination(
          .taskVerifySms(phoneNumber: phoneNumber, token: token),
          ifStillCurrent: action
        )
      } catch {
        ClerkLogger.error("Failed to send SMS code", error: error)
        guard navigation.isCurrent(action) else { return }
        self.error = error
      }
    }
  }

  static func showsAddPhoneForm(
    hasAvailablePhoneNumbers: Bool,
    isReservingForSecondFactor: Bool,
    isSubmittingPhone: Bool
  ) -> Bool {
    (!hasAvailablePhoneNumbers && !isReservingForSecondFactor) || isSubmittingPhone
  }

  static func chooserPresentsAddPhoneError(
    _ error: Error,
    hasAvailablePhoneNumbers: Bool,
    isReservingForSecondFactor: Bool
  ) -> Bool {
    guard !error.isUserCancelledError else { return false }
    return !showsAddPhoneForm(
      hasAvailablePhoneNumbers: hasAvailablePhoneNumbers,
      isReservingForSecondFactor: isReservingForSecondFactor,
      isSubmittingPhone: false
    )
  }
}

#endif
