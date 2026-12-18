//
//  ClerkTextField.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import SwiftUI

struct ClerkTextField: View {
  @Environment(\.clerkTheme) private var theme
  @State private var reservedHeight: CGFloat?
  @State private var revealText = false
  @State private var secureFieldRefresh = SecureFieldRefresh()
  @FocusState private var focused: Field?

  enum Field {
    case regular, secure
  }

  enum FieldState {
    case `default`, error
  }

  let titleKey: LocalizedStringKey
  @Binding var text: String
  let isSecure: Bool
  let isNewPassword: Bool
  let fieldState: FieldState
  let isEnabled: Bool
  let accessibilityIdentifier: String

  init(
    _ titleKey: LocalizedStringKey,
    text: Binding<String>,
    isSecure: Bool = false,
    isNewPassword: Bool = false,
    fieldState: FieldState = .default,
    isEnabled: Bool = true,
    accessibilityIdentifier: String = ""
  ) {
    self.titleKey = titleKey
    _text = text
    self.isSecure = isSecure
    self.isNewPassword = isNewPassword
    self.fieldState = fieldState
    self.isEnabled = isEnabled
    self.accessibilityIdentifier = accessibilityIdentifier
  }

  var isFocusedOrFilled: Bool {
    focused != nil || !text.isEmpty
  }

  var offsetAmount: CGFloat {
    guard let reservedHeight else { return 0 }
    return reservedHeight * 0.333
  }

  private var secureFieldText: Binding<String> {
    Binding(
      get: { secureFieldRefresh.displayedText(text) },
      set: { text = $0 }
    )
  }

  var body: some View {
    HStack(spacing: 8) {
      ZStack(alignment: .leading) {
        VStack(alignment: .leading, spacing: 2) {
          Text(titleKey, bundle: .module)
            .lineLimit(1)
            .font(theme.fonts.caption)
            .foregroundStyle(theme.colors.foreground)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(0)
            .accessibilityHidden(true)

          ZStack {
            TextField("", text: $text)
              .accessibilityLabel(Text(titleKey, bundle: .module))
              .accessibilityHidden(isSecure && !revealText)
              .zIndex(revealText ? 1 : 0)
              .focused($focused, equals: .regular)
              .animation(.default) {
                $0.opacity(!isSecure || revealText ? 1 : 0)
              }

            if isSecure {
              SecureField("", text: secureFieldText)
                .accessibilityLabel(Text(titleKey, bundle: .module))
                .accessibilityHidden(revealText)
                .zIndex(revealText ? 0 : 1)
                .focused($focused, equals: .secure)
                .disabled(secureFieldRefresh.isSwapped)
                .task(id: secureFieldRefresh.isSwapped) {
                  guard secureFieldRefresh.isSwapped else { return }
                  try? await Task.sleep(for: .milliseconds(50))
                  secureFieldRefresh.finishRefresh()
                }
                .animation(.default) {
                  $0.opacity(isSecure && !revealText ? 1 : 0)
                }
            }
          }
          .lineLimit(1)
          .font(theme.fonts.body)
          .foregroundStyle(theme.colors.inputForeground)
          .frame(minHeight: 22)
          .animation(.default.delay(0.2)) {
            $0.tint(isFocusedOrFilled ? theme.colors.primary : .clear)
          }
          .onChange(of: focused) { _, newValue in
            if newValue != nil {
              focused = revealText ? .regular : .secure
            }
            secureFieldRefresh.refreshIfNeeded(isFocused: newValue != nil)
          }
          .onChange(of: text) { oldValue, newValue in
            guard isSecure, isNewPassword else { return }
            secureFieldRefresh.textChanged(from: oldValue, to: newValue)
            secureFieldRefresh.refreshIfNeeded(isFocused: focused != nil)
          }
          .onChange(of: revealText) { _, _ in
            if focused == .regular {
              focused = .secure
            } else if focused == .secure {
              focused = .regular
            }
          }
        }
        .onGeometryChange(for: CGFloat.self) { geometry in
          geometry.size.height
        } action: { newValue in
          reservedHeight = newValue
        }

        Text(titleKey, bundle: .module)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
          .font(theme.fonts.body)
          .foregroundStyle(theme.colors.mutedForeground)
          .frame(maxWidth: .infinity, alignment: .leading)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
          .offset(y: isFocusedOrFilled ? -offsetAmount : 0)
          .scaleEffect(isFocusedOrFilled ? (12 / 17) : 1, anchor: .topLeading)
          .animation(.default, value: isFocusedOrFilled)
      }
      .accessibilityIdentifier(accessibilityIdentifier)

      if isSecure {
        Button {
          revealText.toggle()
        } label: {
          Image(systemName: revealText ? "eye.fill" : "eye.slash.fill")
            .resizable()
            .scaledToFit()
            .frame(width: 18)
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(theme.colors.mutedForeground)
        }
        .frame(width: 24)
        .accessibilityLabel(
          Text(revealText ? "Hide password" : "Show password", bundle: .module)
        )
        .accessibilityIdentifier(ClerkAccessibilityIdentifiers.visibilityToggle(for: accessibilityIdentifier))
      }
    }
    .opacity(isEnabled ? 1 : 0.6)
    .padding(.horizontal, 16)
    .padding(.vertical, 6)
    .frame(minHeight: 56)
    .contentShape(.rect)
    .onTapGesture {
      if isSecure {
        focused = revealText ? .regular : .secure
      } else {
        focused = .regular
      }
    }
    .disabled(!isEnabled)
    .background(
      theme.colors.input,
      in: .rect(cornerRadius: theme.design.borderRadius)
    )
    .clerkFocusedBorder(
      isFocused: focused != nil,
      state: fieldState == .error ? .error : .default
    )
  }
}

/// iOS draws a strong password that AutoFill inserts into a new-password field
/// with a stale dark color, so the dots turn black on a dark input. A saved
/// password that AutoFill inserts draws correctly. Setting the field's text
/// again clears it. Rebuilding the field would also clear it, but iOS takes the
/// field leaving the screen as the form being sent and offers to save the
/// password early. So the field briefly shows a value with the same number of
/// dots, and then the real text again. The field is disabled meanwhile, because
/// SwiftUI writes a focused field's text back through its binding.
struct SecureFieldRefresh {
  private(set) var isSwapped = false
  private var isPending = false

  mutating func textChanged(from oldValue: String, to newValue: String) {
    if Self.insertedCount(from: oldValue, to: newValue) > 1 {
      isPending = true
    }
  }

  mutating func refreshIfNeeded(isFocused: Bool) {
    guard isPending, !isFocused else { return }
    isPending = false
    isSwapped = true
  }

  mutating func finishRefresh() {
    isSwapped = false
  }

  func displayedText(_ text: String) -> String {
    guard isSwapped, let last = text.last else { return text }
    let replacement = last == "a" ? "b" : String(repeating: "a", count: last.utf16.count)
    return text.dropLast() + replacement
  }

  private static func insertedCount(from oldValue: String, to newValue: String) -> Int {
    let old = Array(oldValue)
    let new = Array(newValue)
    var prefix = 0
    while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] {
      prefix += 1
    }
    var suffix = 0
    while suffix < old.count - prefix, suffix < new.count - prefix,
          old[old.count - 1 - suffix] == new[new.count - 1 - suffix]
    {
      suffix += 1
    }
    return new.count - prefix - suffix
  }
}

#Preview {
  @Previewable @State var emptyEmail = ""
  @Previewable @State var filledEmail = "user@example.com"

  VStack(spacing: 20) {
    ClerkTextField("Enter your email", text: $emptyEmail)
    ClerkTextField("Enter your email", text: $filledEmail)
    ClerkTextField("Enter your password", text: $filledEmail, isSecure: true)
  }
  .padding()
}

#endif
