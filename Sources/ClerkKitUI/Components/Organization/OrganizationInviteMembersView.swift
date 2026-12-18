//
//  OrganizationInviteMembersView.swift
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

struct OrganizationInviteMembersView: View {
  @Environment(Clerk.self) private var clerk
  @Environment(\.clerkTheme) private var theme
  @Environment(\.dismiss) private var dismiss

  private let exitAction: OrganizationInviteMembersExitAction
  private let onComplete: ((OrganizationInviteMembersCompletion) async -> Void)?

  @State private var rolesStore = OrganizationScopedStore { OrganizationRolesDataSource(scope: $0) }
  @State private var emailAddresses = OrganizationInviteEmailAddresses()
  @State private var selectedRoleKey = ""
  @State private var error: Error?

  private var scope: OrganizationScope? {
    OrganizationScope(clerk: clerk)
  }

  private var roles: OrganizationRolesDataSource? {
    rolesStore.content(for: scope)
  }

  private var roleOptions: [RoleResource] {
    roles?.roles ?? []
  }

  private var isLoadingRoles: Bool {
    scope != nil && roles?.isLoading != false
  }

  private var hasRoleSetMigration: Bool {
    roles?.hasRoleSetMigration ?? false
  }

  private var displayedError: Error? {
    error ?? roles?.error
  }

  private var canSubmit: Bool {
    !isLoadingRoles
      && !hasRoleSetMigration
      && !emailAddresses.submittable.isEmpty
      && roleOptions.contains { $0.key == selectedRoleKey }
  }

  private var selectedRoleName: String {
    roleOptions.first { $0.key == selectedRoleKey }?.name ?? ""
  }

  init(
    exitAction: OrganizationInviteMembersExitAction = .cancel,
    onComplete: ((OrganizationInviteMembersCompletion) async -> Void)? = nil
  ) {
    self.exitAction = exitAction
    self.onComplete = onComplete
  }

  var body: some View {
    Group {
      if isLoadingRoles {
        SpinnerView()
          .frame(width: 32, height: 32)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        inviteMembersContent
      }
    }
    .presentationBackground(theme.colors.background)
    #if os(iOS)
    .navigationBarTitleDisplayMode(.inline)
    #endif
    .preGlassSolidNavBar()
    .toolbar {
      switch exitAction {
      case .cancel:
        CancelToolbarItem {
          Task {
            await complete(.cancelled)
          }
        }
      case .skip:
        ToolbarItem(placement: .confirmationAction) {
          Button {
            Task {
              await complete(.cancelled)
            }
          } label: {
            Text("Skip", bundle: .module)
          }
          .foregroundStyle(theme.colors.primary)
        }
      }

      ToolbarItem(placement: .principal) {
        Text("Invite new members", bundle: .module)
          .font(theme.fonts.headline)
          .foregroundStyle(theme.colors.foreground)
      }
    }
    .onChange(of: emailAddresses.submittable) { _, _ in
      clearErrors()
    }
    .onChange(of: selectedRoleKey) { _, _ in
      clearErrors()
    }
    .onChange(of: roleOptions.map(\.key), initial: true) { _, keys in
      if !keys.contains(selectedRoleKey) {
        selectedRoleKey = ""
      }
      selectDefaultRoleIfNeeded()
    }
    .onChange(of: scope, initial: true) { oldScope, newScope in
      emailAddresses.clear(ifMembershipChangedFrom: oldScope, to: newScope)
      rolesStore.bind(newScope)
    }
    #if os(macOS)
    .frame(minWidth: 420, maxWidth: 520, minHeight: 320)
    #endif
  }

  private var emailField: some View {
    OrganizationInviteEmailAddressField(emailAddresses: $emailAddresses)
  }

  private var inviteMembersContent: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        Text(
          "Enter or paste one or more email addresses, separated by spaces or commas.",
          bundle: .module
        )
        .font(theme.fonts.subheadline)
        .foregroundStyle(theme.colors.mutedForeground)
        .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 12) {
          emailField
          rolePicker
        }

        if let error = displayedError {
          ErrorText(error: error, alignment: .leading)
            .font(theme.fonts.subheadline)
            .transition(.blurReplace.animation(.default))
            .id(error.localizedDescription)
        }

        AsyncButton {
          await submit()
        } label: { isRunning in
          HStack(spacing: 4) {
            Text("Send invitations", bundle: .module)
            Image("icon-triangle-right", bundle: .module)
              .foregroundStyle(theme.colors.primaryForeground)
              .opacity(0.6)
          }
          .frame(maxWidth: .infinity)
          .overlayProgressView(isActive: isRunning) {
            SpinnerView(color: theme.colors.primaryForeground)
          }
        }
        .buttonStyle(.primary())
        .disabled(!canSubmit)
      }
      .padding(24)
    }
  }

  private var rolePicker: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        Text("Role", bundle: .module)
          .font(theme.fonts.subheadline)
          .foregroundStyle(theme.colors.mutedForeground)

        Menu {
          ForEach(roleOptions) { role in
            Button {
              selectedRoleKey = role.key
            } label: {
              Text(verbatim: role.name)
            }
          }
        } label: {
          HStack(spacing: 4) {
            Text(verbatim: selectedRoleName)
              .font(theme.fonts.subheadline)
              .foregroundStyle(theme.colors.foreground)

            Image(systemName: "chevron.down")
              .font(theme.fonts.caption)
              .foregroundStyle(theme.colors.mutedForeground)
          }
          .padding(.horizontal, 14)
          .frame(height: 32)
          .background(
            theme.colors.background,
            in: .rect(cornerRadius: theme.design.borderRadius)
          )
          .overlay {
            RoundedRectangle(cornerRadius: theme.design.borderRadius)
              .strokeBorder(theme.colors.buttonBorder, lineWidth: 1)
          }
          .shadow(color: theme.colors.buttonBorder, radius: 1, x: 0, y: 1)
        }
        .tint(theme.colors.primary)
        .disabled(roleOptions.isEmpty || hasRoleSetMigration)
        .menuIndicator(.hidden)
      }

      if roleOptions.isEmpty {
        Text("No roles available", bundle: .module)
          .font(theme.fonts.subheadline)
          .foregroundStyle(theme.colors.mutedForeground)
      } else if hasRoleSetMigration {
        WarningText(
          "We are updating the available roles. Once that's done, you'll be able to invite members again.",
          bundle: .module
        )
      }
    }
  }

  @MainActor
  private func submit() async {
    error = nil

    let submittedEmailAddresses = emailAddresses.submittable
    guard !submittedEmailAddresses.isEmpty, roleOptions.contains(where: { $0.key == selectedRoleKey }) else { return }
    guard let organization = roles?.scope.organization else {
      error = ClerkClientError(message: "Unable to send invitations without an active organization.", localizationBundle: .module)
      return
    }

    do {
      try await organization.inviteMembers(emailAddresses: submittedEmailAddresses, role: selectedRoleKey)
      await complete(.sentInvitations)
    } catch {
      self.error = error
    }
  }

  @MainActor
  private func complete(_ completion: OrganizationInviteMembersCompletion) async {
    if let onComplete {
      await onComplete(completion)
    } else {
      dismiss()
    }
  }

  private func clearErrors() {
    error = nil
    roles?.error = nil
  }

  private func selectDefaultRoleIfNeeded() {
    guard selectedRoleKey.isEmpty else { return }

    let defaultRoleKey = clerk.environment?.organizationSettings.domains.defaultRole
    if let defaultRoleKey, roleOptions.contains(where: { $0.key == defaultRoleKey }) {
      selectedRoleKey = defaultRoleKey
    } else if roleOptions.count == 1, let role = roleOptions.first {
      selectedRoleKey = role.key
    }
  }
}

enum OrganizationInviteMembersExitAction {
  case cancel
  case skip
}

enum OrganizationInviteMembersCompletion {
  case cancelled
  case sentInvitations
}

struct OrganizationInviteEmailAddresses: Equatable {
  private(set) var tags: [String] = []
  var draft = ""

  private static let delimiters = CharacterSet(charactersIn: ",;\n\t ")

  var submittable: [String] {
    draftPieces.reduce(into: tags) { addresses, piece in
      if Self.isValid(piece), !addresses.contains(piece) {
        addresses.append(piece)
      }
    }
  }

  mutating func splitDraft(changedFrom oldDraft: String) {
    let insertion = draft.insertion(replacing: oldDraft)
    let wasInsertedAtOnce = insertion.count > 1
    let insertedADelimiter = insertion.unicodeScalars.contains { Self.delimiters.contains($0) }
    let appendedAfterADelimiter = draft.hasPrefix(oldDraft)
      && (oldDraft.unicodeScalars.last.map { Self.delimiters.contains($0) } ?? true)
    let insertedAPiece = appendedAfterADelimiter && wasInsertedAtOnce
    let appendedAnotherAddress = wasInsertedAtOnce
      && draft.hasPrefix(oldDraft)
      && Self.firstPiece(of: insertion).contains("@")
      && Self.lastPiece(of: oldDraft).contains("@")
    guard insertedADelimiter || insertedAPiece || appendedAnotherAddress else { return }

    let endedWithADelimiter = insertion.unicodeScalars.last.map { Self.delimiters.contains($0) } ?? false
    let reachedTheLastPiece = !endedWithADelimiter
      && !draft[insertion.endIndex...].unicodeScalars.contains { Self.delimiters.contains($0) }
    if appendedAnotherAddress {
      draft = oldDraft + " " + insertion
    }
    split(lastPieceIsFinished: wasInsertedAtOnce && reachedTheLastPiece)
  }

  mutating func commitDraft() {
    split(lastPieceIsFinished: true)
  }

  mutating func remove(_ emailAddress: String) {
    tags.removeAll { $0 == emailAddress }
  }

  mutating func clear(ifMembershipChangedFrom oldScope: OrganizationScope?, to newScope: OrganizationScope?) {
    if oldScope?.membership != newScope?.membership {
      self = Self()
    }
  }

  private var draftPieces: [String] {
    draft
      .components(separatedBy: Self.delimiters)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  private mutating func split(lastPieceIsFinished: Bool) {
    var finishedPieces = draft
      .components(separatedBy: Self.delimiters)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    var unfinishedPiece = finishedPieces.removeLast()
    if lastPieceIsFinished, Self.isValid(unfinishedPiece) {
      finishedPieces.append(unfinishedPiece)
      unfinishedPiece = ""
    }

    var keptPieces: [String] = []
    for piece in finishedPieces where !piece.isEmpty {
      if isNewTag(piece) {
        tags.append(piece)
      } else if !tags.contains(piece) {
        keptPieces.append(piece)
      }
    }

    let newDraft = keptPieces.map { $0 + " " }.joined() + unfinishedPiece
    if newDraft != draft {
      draft = newDraft
    }
  }

  private static func firstPiece(of text: some StringProtocol) -> String {
    String(text).components(separatedBy: delimiters).first ?? ""
  }

  private static func lastPiece(of text: String) -> String {
    text.components(separatedBy: delimiters).last ?? ""
  }

  private func isNewTag(_ emailAddress: String) -> Bool {
    Self.isValid(emailAddress) && !tags.contains(emailAddress)
  }

  private static func isValid(_ emailAddress: String) -> Bool {
    emailAddress.range(of: #"^\S+@\S+\.\S+$"#, options: .regularExpression) != nil
  }
}

private struct OrganizationInviteEmailAddressField: View {
  @Environment(\.clerkTheme) private var theme

  @Binding var emailAddresses: OrganizationInviteEmailAddresses

  @FocusState private var emailFieldIsFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Enter email addresses", bundle: .module)
        .font(theme.fonts.caption)
        .foregroundStyle(theme.colors.mutedForeground)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)

      WrappingHStack(alignment: .leading, spacing: 6, lineSpacing: 6) {
        ForEach(emailAddresses.tags, id: \.self) { emailAddress in
          OrganizationInviteEmailTagView(emailAddress: emailAddress) {
            emailAddresses.remove(emailAddress)
            emailFieldIsFocused = true
          }
        }

        TextField("", text: $emailAddresses.draft)
          .accessibilityLabel(Text("Enter email addresses", bundle: .module))
          .font(theme.fonts.body)
          .foregroundStyle(theme.colors.inputForeground)
          .tint(theme.colors.primary)
          .textContentType(.emailAddress)
          #if os(iOS)
          .keyboardType(.emailAddress)
          .textInputAutocapitalization(.never)
          #endif
          .autocorrectionDisabled()
          .focused($emailFieldIsFocused)
          .frame(minWidth: 24, minHeight: 24, alignment: .leading)
          .onSubmit {
            emailAddresses.commitDraft()
          }
          .onFirstAppear {
            emailFieldIsFocused = true
          }
      }
      .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .frame(minHeight: 112, alignment: .topLeading)
    .background(
      theme.colors.input,
      in: .rect(cornerRadius: theme.design.borderRadius)
    )
    .clerkFocusedBorder(isFocused: emailFieldIsFocused)
    .contentShape(.rect)
    .onTapGesture {
      emailFieldIsFocused = true
    }
    .onChange(of: emailAddresses.draft) { oldDraft, _ in
      emailAddresses.splitDraft(changedFrom: oldDraft)
    }
  }
}

private struct OrganizationInviteEmailTagView: View {
  @Environment(\.clerkTheme) private var theme

  let emailAddress: String
  let onRemove: () -> Void

  var body: some View {
    Button {
      onRemove()
    } label: {
      HStack(spacing: 4) {
        Text(verbatim: emailAddress)
          .lineLimit(1)
          .truncationMode(.middle)
          .frame(maxWidth: 220)

        Image(systemName: "xmark")
          .font(.system(size: 10, weight: .semibold))
          .foregroundStyle(theme.colors.mutedForeground)
      }
      .font(theme.fonts.subheadline)
      .foregroundStyle(theme.colors.primary)
      .padding(.leading, 10)
      .padding(.trailing, 8)
      .frame(height: 26)
      .background(theme.colors.muted, in: .rect(cornerRadius: theme.design.borderRadius))
      .overlay {
        RoundedRectangle(cornerRadius: theme.design.borderRadius)
          .strokeBorder(theme.colors.border, lineWidth: 1)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Remove email address", bundle: .module))
    .accessibilityValue(Text(verbatim: emailAddress))
  }
}

#endif
