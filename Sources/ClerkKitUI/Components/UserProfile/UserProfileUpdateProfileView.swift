//
//  UserProfileUpdateProfileView.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import NukeUI
import PhotosUI
import SwiftUI

struct UserProfileUpdateProfileView: View {
  @Environment(Clerk.self) private var clerk
  @Environment(\.clerkTheme) private var theme
  @Environment(\.dismiss) private var dismiss

  @State private var photosPickerIsPresented = false
  @State private var photosPickerItem: PhotosPickerItem?
  @State private var imageIsLoading = false

  @State private var firstName: String
  @State private var lastName: String
  @State private var username: String
  @State private var error: Error?
  @FocusState private var focusedField: Field?

  private enum Field: CaseIterable {
    case username, firstName, lastName
  }

  private var environment: Clerk.Environment? {
    clerk.environment
  }

  private func fieldIsShown(_ field: Field) -> Bool {
    switch field {
    case .username:
      environment?.usernameIsAvailable == true && environment?.usernameIsImmutable != true
    case .firstName:
      environment?.firstNameIsEnabled == true
    case .lastName:
      environment?.lastNameIsEnabled == true
    }
  }

  private func nextShownField(after field: Field) -> Field? {
    Field.allCases
      .drop { $0 != field }
      .dropFirst()
      .first(where: fieldIsShown)
  }

  private var showSaveButton: Bool {
    Field.allCases.contains(where: fieldIsShown)
  }

  private let user: User

  init(user: User) {
    self.user = user
    _username = State(initialValue: user.username ?? "")
    _firstName = State(initialValue: user.firstName ?? "")
    _lastName = State(initialValue: user.lastName ?? "")
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 32) {
          profileImageMenu

          VStack(spacing: 24) {
            if fieldIsShown(.username) {
              ClerkTextField("Username", text: $username)
                .textContentType(.username)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .focused($focusedField, equals: .username)
                .returnMovesFocus($focusedField, to: nextShownField(after: .username))
            }

            if fieldIsShown(.firstName) {
              ClerkTextField("First name", text: $firstName)
                .textContentType(.givenName)
                .focused($focusedField, equals: .firstName)
                .returnMovesFocus($focusedField, to: nextShownField(after: .firstName))
            }

            if fieldIsShown(.lastName) {
              ClerkTextField("Last name", text: $lastName)
                .textContentType(.familyName)
                .focused($focusedField, equals: .lastName)
                .returnMovesFocus($focusedField, to: nextShownField(after: .lastName))
            }

            if showSaveButton {
              AsyncButton {
                await save()
              } label: { isRunning in
                Text("Save", bundle: .module)
                  .frame(maxWidth: .infinity)
                  .overlayProgressView(isActive: isRunning) {
                    SpinnerView(color: theme.colors.primaryForeground)
                  }
              }
              .runsOnReturn()
              .buttonStyle(.primary())
            }
          }
          .submitsOnReturn(.done)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        #if os(iOS)
        .padding(.top, 60)
        #elseif os(macOS)
        .padding(.top, 24)
        #endif
      }
      #if os(iOS)
      .scrollDismissesKeyboard(.interactively)
      #endif
      .clerkErrorPresenting($error)
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .preGlassSolidNavBar()
      .toolbar {
        CancelToolbarItem {
          dismiss()
        }

        ToolbarItem(placement: .principal) {
          Text("Edit profile", bundle: .module)
            .font(theme.fonts.headline)
            .foregroundStyle(theme.colors.foreground)
        }
      }
      .photosPicker(
        isPresented: $photosPickerIsPresented,
        selection: $photosPickerItem,
        matching: .images
      )
      .onChange(of: photosPickerItem) { _, item in
        guard let item else { return }

        Task {
          imageIsLoading = true

          do {
            guard
              let data = try await item.loadTransferable(type: Data.self),
              let resizedData = resizedImageData(from: data)
            else {
              throw ClerkClientError(message: "There was an error loading the image from the photos library.", localizationBundle: .module)
            }

            try await user.setProfileImage(imageData: resizedData)
          } catch {
            self.error = error
            ClerkLogger.error("Failed to set profile image", error: error)
            imageIsLoading = false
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

  private var profileImageMenu: some View {
    LazyImage(url: URL(string: user.imageUrl)) { state in
      if let image = state.image {
        image
          .resizable()
          .scaledToFill()
          .onAppear {
            imageIsLoading = false
          }
      } else if state.error != nil {
        Image("icon-profile", bundle: .module)
          .resizable()
          .scaledToFit()
          .foregroundStyle(theme.colors.primary.gradient)
          .opacity(0.5)
          .onAppear {
            imageIsLoading = false
          }
      } else {
        Image("icon-profile", bundle: .module)
          .resizable()
          .scaledToFit()
          .foregroundStyle(theme.colors.primary.gradient)
          .opacity(0.5)
      }
    }
    .onChange(of: user.imageUrl) { _, newValue in
      imageIsLoading = !newValue.isEmpty
    }
    .overlay {
      if imageIsLoading {
        theme.colors.inputBorderFocused
        SpinnerView(color: theme.colors.primaryForeground)
          .frame(width: 24, height: 24)
      }
    }
    .frame(width: 96, height: 96)
    .clipShape(.circle)
    .transition(.opacity.animation(.easeInOut(duration: 0.25)))
    .overlay(alignment: .bottomTrailing) {
      Menu {
        menuContent
      } label: {
        Image("icon-edit", bundle: .module)
          .resizable()
          .scaledToFit()
          .frame(width: 16, height: 16)
          .padding(8)
          .foregroundStyle(theme.colors.mutedForeground)
          .background(theme.colors.background)
          .clipShape(.rect(cornerRadius: theme.design.borderRadius))
          .overlay {
            RoundedRectangle(cornerRadius: theme.design.borderRadius)
              .strokeBorder(theme.colors.buttonBorder, lineWidth: 1)
          }
          .shadow(color: theme.colors.buttonBorder, radius: 1, x: 0, y: 1)
      }
      .accessibilityLabel(Text("Edit profile photo", bundle: .module))
    }
  }

  @ViewBuilder
  private var menuContent: some View {
    Button {
      photosPickerIsPresented = true
    } label: {
      Text("Choose from photo library", bundle: .module)
    }

    if user.hasImage == true {
      AsyncButton(role: .destructive) {
        imageIsLoading = true
        defer { imageIsLoading = false }

        do {
          try await user.deleteProfileImage()
        } catch {
          self.error = error
          ClerkLogger.error("Failed to delete profile image", error: error)
        }
      } label: { _ in
        Text("Remove photo", bundle: .module)
      }
    }
  }
}

extension UserProfileUpdateProfileView {
  private func resizedImageData(from data: Data) -> Data? {
    #if os(iOS)
    guard let image = UIImage(data: data) else {
      return nil
    }

    return image
      .resizedMaintainingAspectRatio(to: .init(width: 200, height: 200))
      .jpegData(compressionQuality: 0.8)
    #elseif os(macOS)
    guard let image = NSImage(data: data) else {
      return nil
    }

    return image
      .resizedMaintainingAspectRatio(to: .init(width: 200, height: 200))
      .jpegData(compressionQuality: 0.8)
    #endif
  }

  static func updateParams(
    for user: User,
    username: String?,
    firstName: String?,
    lastName: String?
  ) -> User.UpdateParams? {
    func changed(_ value: String?, from current: String?) -> String? {
      guard let value, value != (current ?? "") else { return nil }
      return value
    }

    let params = User.UpdateParams(
      username: changed(username, from: user.username),
      firstName: changed(firstName, from: user.firstName),
      lastName: changed(lastName, from: user.lastName)
    )
    guard params.username != nil || params.firstName != nil || params.lastName != nil else { return nil }
    return params
  }

  private func save() async {
    guard let params = Self.updateParams(
      for: user,
      username: fieldIsShown(.username) ? username : nil,
      firstName: fieldIsShown(.firstName) ? firstName : nil,
      lastName: fieldIsShown(.lastName) ? lastName : nil
    ) else {
      dismiss()
      return
    }

    do {
      try await clerk.reverify { try await user.update(params) }
      dismiss()
    } catch {
      if error.isUserCancelledError { return }
      self.error = error
      ClerkLogger.error("Failed to update user profile", error: error)
    }
  }
}

#Preview {
  UserProfileUpdateProfileView(user: .mock)
    .clerkPreview()
    .environment(\.clerkTheme, .clerk)
}

#endif
