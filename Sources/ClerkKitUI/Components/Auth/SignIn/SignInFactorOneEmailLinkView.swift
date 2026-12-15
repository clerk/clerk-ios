//
//  SignInFactorOneEmailLinkView.swift
//  Clerk
//

#if os(iOS) || os(macOS)

#if os(macOS)
import AppKit
#endif
import ClerkKit
import SwiftUI

struct EmailLinkVerificationView: View {
  @Environment(Clerk.self) private var clerk
  @Environment(\.clerkTheme) private var theme
  @Environment(AuthNavigation.self) private var navigation
  @Environment(AuthState.self) private var authState
  @Environment(CodeLimiter.self) private var codeLimiter
  @Environment(\.authFlowRequestOwnerId) private var authFlowRequestOwnerId
  @Environment(\.openURL) private var openURL

  @State private var deliveryState = DeliveryState.idle
  @State private var error: Error?

  let mode: Mode

  private var emailAddress: String? {
    switch mode {
    case .signIn(let factor), .signInClientTrust(let factor):
      factor.safeIdentifier
    case .signUp:
      clerk.auth.currentSignUp?.emailAddress
    }
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        headerSection

        if case .signInClientTrust = mode {
          SignInClientTrustWarningView()
            .padding(.bottom, 32)
        }

        inputSection

        SecuredByClerkView()
          .padding(.top, 32)
      }
      .padding(16)
    }
    .clerkErrorPresenting($error)
    .background(theme.colors.background)
    .task {
      await AuthFlowRequestScope.withOwner(authFlowRequestOwnerId) {
        await sendInitialLinkIfNeeded()
      }
    }
  }
}

// MARK: - Types

extension EmailLinkVerificationView {
  enum Mode {
    case signIn(Factor)
    case signInClientTrust(Factor)
    case signUp
  }

  enum DeliveryState {
    case idle
    case sending
    case sent
    case failed(Error)
  }
}

// MARK: - Subviews

extension EmailLinkVerificationView {
  private var headerSection: some View {
    VStack(spacing: 8) {
      HeaderView(style: .title, text: "Check your email")
      HeaderView(style: .subtitle, text: subtitleString)

      if let emailAddress {
        IdentityPreviewView(
          label: emailAddress,
          isEnabled: !authState.authStartIdentifierIsLocked
        ) {
          authState.authStartPhoneNumberFieldIsActive = false
          navigation.path = []
        }
      }
    }
    .padding(.bottom, 32)
  }

  private var subtitleString: LocalizedStringKey {
    if let appName = clerk.environment?.displayConfig.applicationName {
      "to continue to \(appName)"
    } else {
      "to continue"
    }
  }

  private var inputSection: some View {
    VStack(spacing: 24) {
      openEmailAppButton

      resendSection

      switch mode {
      case .signIn(let factor):
        if SignInFactorMode.firstFactor.showsUseAnotherMethod(
          signIn: clerk.auth.currentSignIn,
          currentFactor: factor,
          socialProviders: clerk.environment?.authenticatableSocialProviders ?? []
        ) {
          useAnotherMethodButton(
            destination: SignInFactorMode.firstFactor.alternativeMethodsDestination(currentFactor: factor)
          )
        }
      case .signInClientTrust(let factor):
        if SignInFactorMode.clientTrust.showsUseAnotherMethod(
          signIn: clerk.auth.currentSignIn,
          currentFactor: factor,
          socialProviders: []
        ) {
          useAnotherMethodButton(
            destination: SignInFactorMode.clientTrust.alternativeMethodsDestination(currentFactor: factor)
          )
        }
      case .signUp:
        EmptyView()
      }
    }
  }

  private var openEmailAppButton: some View {
    Button {
      openEmailApp()
    } label: {
      Text("Open email app", bundle: .module)
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(
      .secondary(
        config: .init(
          emphasis: .high,
          size: .large
        )
      )
    )
    .disabled(isSendingLink)
    .simultaneousGesture(TapGesture())
  }

  private var resendSection: some View {
    AsyncButton {
      await sendLink()
    } label: { isRunning in
      HStack(spacing: 2) {
        Text("Didn't receive an email?", bundle: .module)
        Text("Resend", bundle: .module)
          .foregroundStyle(theme.colors.primary)
      }
      .overlayProgressView(isActive: isRunning)
      .frame(maxWidth: .infinity)
    }
    .buttonStyle(
      .secondary(
        config: .init(
          emphasis: .none,
          size: .small
        )
      )
    )
    .disabled(isSendingLink)
    .simultaneousGesture(TapGesture())
  }

  private func useAnotherMethodButton(destination: AuthView.Destination) -> some View {
    Button {
      navigation.path.append(destination)
    } label: {
      Text("Use another method", bundle: .module)
    }
    .buttonStyle(
      .primary(
        config: .init(
          emphasis: .none,
          size: .small
        )
      )
    )
    .simultaneousGesture(TapGesture())
  }
}

// MARK: - Helpers

extension EmailLinkVerificationView {
  private var codeLimiterIdentifier: String? {
    guard let signIn = clerk.auth.currentSignIn else { return nil }
    switch mode {
    case .signIn(let factor):
      return [signIn.id, FactorStrategy.emailLink.rawValue, factor.emailAddressId ?? factor.safeIdentifier ?? ""]
        .joined(separator: ":")
    case .signInClientTrust(let factor):
      return [signIn.id, "client_trust", FactorStrategy.emailLink.rawValue, factor.emailAddressId ?? factor.safeIdentifier ?? ""]
        .joined(separator: ":")
    case .signUp:
      return nil
    }
  }

  private var isSendingLink: Bool {
    if case .sending = deliveryState {
      true
    } else {
      false
    }
  }
}

// MARK: - Actions

extension EmailLinkVerificationView {
  @MainActor
  private func sendInitialLinkIfNeeded() async {
    let currentVerification: Verification?
    let lastLinkWasSentHere: Bool
    switch mode {
    case .signIn:
      currentVerification = clerk.auth.currentSignIn?.firstFactorVerification
      lastLinkWasSentHere = codeLimiter.lastCodeSentIdentifier == codeLimiterIdentifier
    case .signInClientTrust:
      currentVerification = clerk.auth.currentSignIn?.secondFactorVerification
      lastLinkWasSentHere = codeLimiter.lastCodeSentIdentifier == codeLimiterIdentifier
    case .signUp:
      currentVerification = clerk.auth.currentSignUp?.emailVerification
      lastLinkWasSentHere = true
    }

    guard Self.needsInitialLink(currentVerification: currentVerification, lastLinkWasSentHere: lastLinkWasSentHere) else {
      deliveryState = .sent
      return
    }

    await sendLink()
  }

  static func needsInitialLink(currentVerification: Verification?, lastLinkWasSentHere: Bool) -> Bool {
    if currentVerification?.status == .verified {
      return false
    }
    guard currentVerification?.strategy == .emailLink, currentVerification?.status == .unverified else {
      return true
    }
    return !lastLinkWasSentHere
  }

  @MainActor
  private func sendLink() async {
    deliveryState = .sending
    let send = codeLimiter.beginCodeSend()
    var deliveredTo: String?
    defer { codeLimiter.endCodeSend(send, deliveredTo: deliveredTo) }

    do {
      switch mode {
      case .signIn(let factor):
        guard let signIn = clerk.auth.currentSignIn else {
          deliveryState = .idle
          navigation.path = []
          return
        }
        let recipient = codeLimiterIdentifier
        try await signIn.sendEmailLink(emailAddressId: factor.emailAddressId).ensureStatusIsKnown()
        deliveredTo = recipient

      case .signInClientTrust(let factor):
        guard let signIn = clerk.auth.currentSignIn else {
          deliveryState = .idle
          navigation.path = []
          return
        }
        let recipient = codeLimiterIdentifier
        try await signIn.sendMfaEmailLink(emailAddressId: factor.emailAddressId).ensureStatusIsKnown()
        deliveredTo = recipient

      case .signUp:
        guard let signUp = clerk.auth.currentSignUp else {
          deliveryState = .idle
          navigation.path = []
          return
        }
        try await signUp.sendEmailLink()
      }
      deliveryState = .sent
    } catch {
      guard !error.isCancellationError else {
        deliveryState = .idle
        return
      }
      deliveryState = .failed(error)
      self.error = error
      ClerkLogger.error("Failed to send email link", error: error)
    }
  }

  @MainActor
  private func openEmailApp() {
    guard let url = URL(string: "mailto:") else {
      error = ClerkClientError(message: "No email app is available on this device.", localizationBundle: .module)
      return
    }

    #if os(macOS)
    guard let mailAppURL = NSWorkspace.shared.urlForApplication(toOpen: url) else {
      error = ClerkClientError(message: "No email app is available on this device.", localizationBundle: .module)
      return
    }

    NSWorkspace.shared.openApplication(at: mailAppURL, configuration: NSWorkspace.OpenConfiguration()) { _, openError in
      if openError != nil {
        Task { @MainActor in
          error = ClerkClientError(message: "No email app is available on this device.", localizationBundle: .module)
        }
      }
    }
    #else
    let inboxURL = EmailProviderInbox.url(forEmailAddress: emailAddress)
    openFirstAcceptedURL(ArraySlice([inboxURL, url].compactMap(\.self)))
    #endif
  }

  #if os(iOS)
  @MainActor
  private func openFirstAcceptedURL(_ urls: ArraySlice<URL>) {
    guard let url = urls.first else {
      error = ClerkClientError(message: "No email app is available on this device.", localizationBundle: .module)
      return
    }

    openURL(url) { accepted in
      if !accepted {
        Task { @MainActor in
          openFirstAcceptedURL(urls.dropFirst())
        }
      }
    }
  }
  #endif
}

#Preview("Sign In") {
  EmailLinkVerificationView(
    mode: .signIn(
      Factor(
        strategy: .emailLink,
        emailAddressId: "ema_123",
        safeIdentifier: "sam@clerk.dev"
      )
    )
  )
  .clerkPreview()
}

#Preview("Client Trust") {
  EmailLinkVerificationView(
    mode: .signInClientTrust(
      Factor(
        strategy: .emailLink,
        emailAddressId: "ema_123",
        safeIdentifier: "sam@clerk.dev"
      )
    )
  )
  .clerkPreview()
}

#Preview("Sign Up") {
  EmailLinkVerificationView(mode: .signUp)
    .clerkPreview()
}

#endif
