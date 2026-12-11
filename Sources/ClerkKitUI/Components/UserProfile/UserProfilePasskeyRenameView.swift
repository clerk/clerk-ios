//
//  UserProfilePasskeyRenameView.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

struct UserProfilePasskeyRenameView: View {
  @Environment(\.clerkTheme) private var theme
  @Environment(\.dismiss) private var dismiss

  @State private var passkeyName: String
  @State private var error: Error?
  @FocusState private var isFocused: Bool

  let passkey: Passkey

  init(passkey: Passkey) {
    self.passkey = passkey
    _passkeyName = State(initialValue: passkey.name)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 24) {
          Text("You can change the passkey name to make it easier to find.", bundle: .module)
            .font(theme.fonts.subheadline)
            .foregroundStyle(theme.colors.mutedForeground)
            .fixedSize(horizontal: false, vertical: true)

          VStack(spacing: 4) {
            ClerkTextField("Name of passkey", text: $passkeyName)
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
            await renamePasskey()
          } label: { isRunning in
            Text("Save", bundle: .module)
              .frame(maxWidth: .infinity)
              .overlayProgressView(isActive: isRunning) {
                SpinnerView(color: theme.colors.primaryForeground)
              }
          }
          .runsOnReturn()
          .buttonStyle(.primary())
          .disabled(passkeyName.isEmptyTrimmed)
        }
        .submitsOnReturn(.done)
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
          Text("Rename passkey", bundle: .module)
            .font(theme.fonts.headline)
            .foregroundStyle(theme.colors.foreground)
        }
      }
    }
    #if os(macOS)
    .frame(minWidth: 420, maxWidth: 520)
    #endif
    .presentationBackground(theme.colors.background)
    .background(theme.colors.background)
  }
}

extension UserProfilePasskeyRenameView {
  func renamePasskey() async {
    guard !passkeyName.isEmptyTrimmed else { return }
    do {
      try await passkey.update(name: passkeyName)
      dismiss()
    } catch {
      self.error = error
      ClerkLogger.error("Failed to rename passkey", error: error)
    }
  }
}

#Preview {
  UserProfilePasskeyRenameView(passkey: .mock)
    .clerkPreview()
    .environment(\.clerkTheme, .clerk)
}

#endif
