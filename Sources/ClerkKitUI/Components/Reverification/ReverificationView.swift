//
//  ReverificationView.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

struct ReverificationView: View {
  @Environment(Clerk.self) private var clerk
  @Environment(\.clerkTheme) private var theme
  private var dismiss = ClerkDismissAction()

  @State private var flow: ReverificationFlow
  @State private var codeLimiter = CodeLimiter()
  @State private var failure: Error?

  private let onComplete: @MainActor (_ verifiedSessionId: String?, ReverificationResult) -> Void

  init(
    level: SessionVerification.Level = .secondFactor,
    callerPasswordReset: ReverificationResult.PasswordReset? = nil,
    onComplete: @escaping @MainActor (_ verifiedSessionId: String?, ReverificationResult) -> Void = { _, _ in }
  ) {
    _flow = State(initialValue: ReverificationFlow(level: level, callerPasswordReset: callerPasswordReset))
    self.onComplete = onComplete
  }

  var body: some View {
    NavigationStack(path: $flow.path) {
      rootContent
        #if os(iOS)
        .toolbar {
          dismissToolbarItem
        }
        #endif
        .clerkNavigationDestination(for: ReverificationFlow.Destination.self) { destination in
          ReverificationDestinationView(destination: destination)
            #if os(iOS)
            .toolbar {
              dismissToolbarItem
            }
            #endif
            .authFooter(macOSDismissAction: { dismiss() })
        }
        .authFooter(macOSDismissAction: { dismiss() })
    }
    .background(theme.colors.background)
    .presentationBackground(theme.colors.background)
    #if os(macOS)
    .frame(width: 560, height: 620, alignment: .topLeading)
    #endif
    .tint(theme.colors.primary)
    .environment(flow)
    .environment(codeLimiter)
    .task {
      await flow.start(
        session: clerk.session,
        hasLocalBiometricCredential: clerk.biometricCredentials.currentUserCanReverifyLocally()
      )
    }
    .onChange(of: flow.isComplete) { _, isComplete in
      guard isComplete else { return }
      onComplete(flow.session?.id, ReverificationResult(passwordReset: flow.passwordReset))
      dismiss()
    }
    .onChange(of: flow.failure != nil) { _, failed in
      if failed {
        failure = flow.failure
      }
    }
    .clerkErrorPresenting($failure, onDismiss: { _ in
      dismiss()
    })
    .onChange(of: clerk.session?.id) {
      dismiss()
    }
    .taskOnce {
      await clerk.telemetry.record(
        TelemetryEvents.viewDidAppear(
          "ReverificationView",
          payload: ["level": .string(flow.level.rawValue)]
        )
      )
    }
  }

  private var dismissToolbarItem: some ToolbarContent {
    DismissToolbarItem {
      dismiss()
    }
  }

  @ViewBuilder
  private var rootContent: some View {
    switch flow.phase {
    case .starting, .complete:
      SpinnerView()
        .frame(width: 32, height: 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.colors.background)
    case .ready(let root):
      ReverificationDestinationView(destination: root)
        .id(root)
    case .failed:
      theme.colors.background
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

struct ReverificationDestinationView: View {
  let destination: ReverificationFlow.Destination

  var body: some View {
    switch destination {
    case .factor(let factor, let stage):
      switch factor.strategy {
      case .password:
        ReverificationPasswordView(factor: factor)
      case .passkey:
        ReverificationPasskeyView(factor: factor, stage: stage)
      case .biometricCredential:
        ReverificationBiometricView(factor: factor, stage: stage)
      case .backupCode:
        ReverificationBackupCodeView(factor: factor)
      default:
        ReverificationCodeView(factor: factor, stage: stage)
      }
    case .alternativeMethods(let currentFactor, let stage):
      ReverificationAlternativeMethodsView(currentFactor: currentFactor, stage: stage)
    case .newPassword(let resetFactor, let reason):
      ReverificationNewPasswordView(resetFactor: resetFactor, reason: reason)
    case .getHelp:
      GetHelpView(context: .reverification)
    }
  }
}

#Preview {
  Color.clear
    .clerkSheet(isPresented: .constant(true)) {
      ReverificationView()
        .clerkPreview()
    }
}

#endif
