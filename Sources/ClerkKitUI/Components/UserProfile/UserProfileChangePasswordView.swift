//
//  UserProfileChangePasswordView.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

struct UserProfileChangePasswordView: View {
  @Environment(Clerk.self) private var clerk
  @Environment(\.clerkTheme) private var theme
  @Environment(\.dismiss) private var dismiss

  @State private var path = NavigationPath()
  @State private var currentPassword = ""
  @State private var newPassword = ""
  @State private var confirmNewPassword = ""
  @State private var signOutOfOtherSessions = false
  @State private var error: Error?

  @FocusState private var focusedField: Field?

  enum Field {
    case currentPassword, newPassword, confirmNewPassword
  }

  enum Destination {
    case updatePassword
  }

  var nextIsDisabled: Bool {
    currentPassword.isEmptyTrimmed
  }

  var saveIsDisabled: Bool {
    newPassword.isEmptyTrimmed || confirmNewPassword.isEmptyTrimmed || newPassword != confirmNewPassword
  }

  var user: User? {
    clerk.user
  }

  var isAddingPassword: Bool = false

  var body: some View {
    NavigationStack(path: $path) {
      if isAddingPassword {
        updatePasswordView
      } else {
        currentPasswordView
          .clerkNavigationDestination(for: Destination.self) {
            switch $0 {
            case .updatePassword:
              updatePasswordView
            }
          }
      }
    }
    #if os(macOS)
    .frame(minWidth: 420, maxWidth: 520)
    #endif
    .presentationBackground(theme.colors.background)
    .background(theme.colors.background)
  }

  private var currentPasswordView: some View {
    ScrollView {
      VStack(spacing: 24) {
        Text("Enter your current password to set a new one.", bundle: .module)
          .font(theme.fonts.subheadline)
          .foregroundStyle(theme.colors.mutedForeground)
          .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
          .multilineTextAlignment(.leading)

        ClerkTextField(
          "Current password",
          text: $currentPassword,
          isSecure: true,
          accessibilityIdentifier: ClerkAccessibilityIdentifiers.UserProfile.ChangePassword.currentPassword
        )
        .textContentType(ClerkE2EEnvironment.isEnabled ? nil : .password)
        .focused($focusedField, equals: .currentPassword)

        Button(action: showUpdatePassword) {
          Text("Next", bundle: .module)
            .frame(maxWidth: .infinity)
        }
        .runsOnReturn(perform: showUpdatePassword)
        .buttonStyle(.primary())
        .disabled(nextIsDisabled)
        .accessibilityIdentifier(ClerkAccessibilityIdentifiers.UserProfile.ChangePassword.nextButton)
      }
      .submitsOnReturn()
      .padding(24)
    }
    #if os(iOS)
    .scrollDismissesKeyboard(.interactively)
    .navigationBarTitleDisplayMode(.inline)
    #endif
    .preGlassSolidNavBar()
    .toolbar {
      CancelToolbarItem {
        dismiss()
      }

      ToolbarItem(placement: .principal) {
        Text("Update password", bundle: .module)
          .font(theme.fonts.headline)
          .foregroundStyle(theme.colors.foreground)
      }
    }
    .onAppear {
      focusedField = .currentPassword
    }
  }

  private var updatePasswordView: some View {
    ScrollView {
      VStack(spacing: 24) {
        Group {
          ClerkTextField(
            "New password",
            text: $newPassword,
            isSecure: true,
            isNewPassword: true,
            accessibilityIdentifier: ClerkAccessibilityIdentifiers.UserProfile.ChangePassword.newPassword
          )
          .textContentType(ClerkE2EEnvironment.isEnabled ? nil : .newPassword)
          .focused($focusedField, equals: .newPassword)
          .returnMovesFocus($focusedField, to: .confirmNewPassword)
          .hiddenTextField(text: .constant(user?.usernameForPasswordKeeper ?? ""), textContentType: .username)

          ClerkTextField(
            "Confirm password",
            text: $confirmNewPassword,
            isSecure: true,
            isNewPassword: true,
            accessibilityIdentifier: ClerkAccessibilityIdentifiers.UserProfile.ChangePassword.confirmPassword
          )
          .textContentType(ClerkE2EEnvironment.isEnabled ? nil : .newPassword)
          .focused($focusedField, equals: .confirmNewPassword)
          .returnMovesFocus($focusedField, to: nil)
        }
        .autocorrectionDisabled()
        #if os(iOS)
        .textInputAutocapitalization(.never)
        #endif

        signOutOfOtherDevicesView

        AsyncButton {
          await resetPassword()
        } label: { isRunning in
          Text("Save", bundle: .module)
            .frame(maxWidth: .infinity)
            .overlayProgressView(isActive: isRunning) {
              SpinnerView(color: theme.colors.primaryForeground)
            }
        }
        .runsOnReturn()
        .buttonStyle(.primary())
        .disabled(saveIsDisabled)
        .accessibilityIdentifier(ClerkAccessibilityIdentifiers.UserProfile.ChangePassword.saveButton)
      }
      .submitsOnReturn()
      .padding(24)
    }
    #if os(iOS)
    .scrollDismissesKeyboard(.interactively)
    #endif
    .clerkErrorPresenting(
      $error,
      action: { error in
        if let clerkApiError = error as? ClerkAPIError, clerkApiError.meta?["param_name"]?.stringValue == "current_password" {
          return .init(text: "Go back") {
            path = NavigationPath()
          }
        }

        return nil
      }
    )
    #if os(iOS)
    .navigationBarTitleDisplayMode(.inline)
    #endif
    .preGlassSolidNavBar()
    .toolbar {
      if isAddingPassword {
        CancelToolbarItem {
          dismiss()
        }
      }

      ToolbarItem(placement: .principal) {
        Text(isAddingPassword ? "Add password" : "Update password", bundle: .module)
          .font(theme.fonts.headline)
          .foregroundStyle(theme.colors.foreground)
      }
    }
    .onFirstAppear {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
        focusedField = .newPassword
      }
    }
  }

  private var signOutOfOtherDevicesView: some View {
    VStack(spacing: 8) {
      Toggle(isOn: $signOutOfOtherSessions) {
        Text("Sign out of all other devices", bundle: .module)
      }
      .font(theme.fonts.body)
      .foregroundStyle(theme.colors.foreground)
      .tint(theme.colors.primary)
      .frame(minHeight: 22)

      Text("It is recommended to sign out of all other devices which may have used your old password.", bundle: .module)
        .font(theme.fonts.subheadline)
        .foregroundStyle(theme.colors.mutedForeground)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .background(theme.colors.muted, in: .rect(cornerRadius: theme.design.borderRadius))
  }
}

extension UserProfileChangePasswordView {
  func showUpdatePassword() {
    guard path.isEmpty else { return }
    path.append(Destination.updatePassword)
  }

  func resetPassword() async {
    guard let user else { return }

    do {
      let params = User.UpdatePasswordParams(
        currentPassword: isAddingPassword ? nil : currentPassword,
        newPassword: newPassword,
        signOutOfOtherSessions: signOutOfOtherSessions
      )
      try await Self.updatePassword(params, of: user, reverify: Reverifier(clerk: clerk))
      dismiss()
    } catch {
      if error.isUserCancelledError { return }
      self.error = error
      ClerkLogger.error("Failed to reset password", error: error)
    }
  }

  @discardableResult
  static func updatePassword(
    _ params: User.UpdatePasswordParams,
    of user: User,
    reverify: Reverifier
  ) async throws -> User {
    let reverify = reverify.resettingPassword(
      to: .init(newPassword: params.newPassword, signOutOfOtherSessions: params.signOutOfOtherSessions)
    )
    return try await reverify { reverification in
      if reverification?.passwordReset != nil {
        return await (try? user.reload()) ?? user
      }
      return try await user.updatePassword(params)
    }
  }
}

#Preview("Reset") {
  UserProfileChangePasswordView()
    .clerkPreview()
    .environment(\.clerkTheme, .clerk)
}

#Preview("Adding") {
  UserProfileChangePasswordView(isAddingPassword: true)
    .clerkPreview()
    .environment(\.clerkTheme, .clerk)
}

#endif
