//
//  UserProfileAddPhoneView.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

struct UserProfileAddPhoneView: View {
  @Environment(Clerk.self) private var clerk
  @Environment(\.clerkTheme) private var theme
  @Environment(\.dismiss) private var dismiss

  @State private var path = NavigationPath()
  @State private var phoneNumber = ""
  @State private var error: Error?
  @FocusState private var isFocused: Bool

  enum Destination: Hashable, Identifiable {
    case add // should never be added to the path
    case verify(PhoneNumber)

    var id: Self {
      self
    }
  }

  private var user: User? {
    clerk.user
  }

  init(desintation: Destination? = nil) {
    if case let .verify(phoneNumber) = desintation {
      var path = NavigationPath()
      path.append(Destination.verify(phoneNumber))
      _path = State(initialValue: path)
    }
  }

  var body: some View {
    NavigationStack(path: $path) {
      ScrollView {
        VStack(spacing: 24) {
          Text("A text message containing a verification code will be sent to this phone number. Message and data rates may apply.", bundle: .module)
            .font(theme.fonts.subheadline)
            .foregroundStyle(theme.colors.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)

          VStack(spacing: 4) {
            ClerkPhoneNumberField(
              "Enter your phone number",
              text: $phoneNumber,
              accessibilityIdentifier: ClerkAccessibilityIdentifiers.UserProfile.Phone.phoneNumber
            )
            .textContentType(.telephoneNumber)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .focused($isFocused)
            .onFirstAppear {
              isFocused = true
            }

            if let error {
              ErrorText(error: error, alignment: .leading)
                .font(theme.fonts.subheadline)
                .transition(.blurReplace.animation(.default))
                .id(error.localizedDescription)
            }
          }

          AsyncButton {
            await addPhoneNumber()
          } label: { isRunning in
            HStack {
              Text("Continue", bundle: .module)
              Image("icon-triangle-right", bundle: .module)
                .foregroundStyle(theme.colors.primaryForeground)
                .opacity(0.6)
            }
            .frame(maxWidth: .infinity)
            .overlayProgressView(isActive: isRunning) {
              SpinnerView(color: theme.colors.primaryForeground)
            }
          }
          .runsOnReturn()
          .buttonStyle(.primary())
          .disabled(phoneNumber.isEmptyTrimmed)
          .accessibilityIdentifier(ClerkAccessibilityIdentifiers.UserProfile.Phone.continueButton)
        }
        .submitsOnReturn()
        .padding(24)
      }
      #if os(iOS)
      .scrollDismissesKeyboard(.interactively)
      #endif
      .presentationBackground(theme.colors.background)
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .preGlassSolidNavBar()
      .toolbar {
        CancelToolbarItem {
          dismiss()
        }

        ToolbarItem(placement: .principal) {
          Text("Add phone number", bundle: .module)
            .font(theme.fonts.headline)
            .foregroundStyle(theme.colors.foreground)
        }
      }
      .clerkNavigationDestination(for: Destination.self) {
        switch $0 {
        case let .verify(phoneNumber):
          UserProfileVerifyView(
            mode: .phone(phoneNumber)
          ) { _ in
            dismiss()
          } customDismiss: {
            dismiss()
          }
        case .add:
          EmptyView() // should never be hit, .add should never be added to path
            .task { dismiss() }
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 460, maxWidth: 620)
    #endif
  }
}

extension UserProfileAddPhoneView {
  private func addPhoneNumber() async {
    guard let user, !phoneNumber.isEmptyTrimmed else { return }

    do {
      let enteredPhoneNumber = phoneNumber
      let phoneNumber = try await clerk.reverify { try await user.createPhoneNumber(enteredPhoneNumber) }
      path.append(Destination.verify(phoneNumber))
    } catch {
      if error.isUserCancelledError { return }
      self.error = error
      ClerkLogger.error("Failed to add phone number", error: error)
    }
  }
}

#Preview {
  UserProfileAddPhoneView()
    .clerkPreview()
    .environment(\.clerkTheme, .clerk)
}

#endif
