//
//  ClerkUIContextTestSupport.swift
//

#if os(macOS)

import AppKit
import ClerkKit
@testable import ClerkKitUI
import SwiftUI

struct ContextReads: Equatable {
  var clerk: ObjectIdentifier?
  var codeLimiter: ObjectIdentifier?
  var authState: ObjectIdentifier?
  var authNavigation: ObjectIdentifier?
  var userProfileSheetNavigation: ObjectIdentifier?
  var userProfileBuiltInRouter: ObjectIdentifier?
  var organizationProfileBuiltInRouter: ObjectIdentifier?
  var reverificationFlow: ObjectIdentifier?
  var themePrimary: Color

  static let empty = ContextReads(themePrimary: ClerkTheme.default.colors.primary)
}

@MainActor
final class ContextProbeLog {
  var reads: ContextReads?
}

@MainActor
struct InjectedContext {
  let clerk = Clerk()
  let codeLimiter = CodeLimiter()
  let authState = AuthState()
  let authNavigation = AuthNavigation()
  let userProfileSheetNavigation = UserProfileSheetNavigation()
  let userProfileBuiltInRouter = UserProfileBuiltInRouter(push: { _ in }, dismissAction: { _ in })
  let organizationProfileBuiltInRouter = OrganizationProfileBuiltInRouter(push: { _ in }, dismissAction: { _ in })
  let reverificationFlow = ReverificationFlow(level: .firstFactor)

  func expectedReads(themePrimary: Color) -> ContextReads {
    ContextReads(
      clerk: ObjectIdentifier(clerk),
      codeLimiter: ObjectIdentifier(codeLimiter),
      authState: ObjectIdentifier(authState),
      authNavigation: ObjectIdentifier(authNavigation),
      userProfileSheetNavigation: ObjectIdentifier(userProfileSheetNavigation),
      userProfileBuiltInRouter: ObjectIdentifier(userProfileBuiltInRouter),
      organizationProfileBuiltInRouter: ObjectIdentifier(organizationProfileBuiltInRouter),
      reverificationFlow: ObjectIdentifier(reverificationFlow),
      themePrimary: themePrimary
    )
  }
}

extension View {
  func injecting(_ context: InjectedContext) -> some View {
    environment(context.clerk)
      .environment(context.codeLimiter)
      .environment(context.authState)
      .environment(context.authNavigation)
      .environment(context.userProfileSheetNavigation)
      .environment(context.userProfileBuiltInRouter)
      .environment(context.organizationProfileBuiltInRouter)
      .environment(context.reverificationFlow)
  }
}

struct ContextProbe: View {
  let log: ContextProbeLog

  @Environment(Clerk.self) private var clerk: Clerk?
  @Environment(CodeLimiter.self) private var codeLimiter: CodeLimiter?
  @Environment(AuthState.self) private var authState: AuthState?
  @Environment(AuthNavigation.self) private var authNavigation: AuthNavigation?
  @Environment(UserProfileSheetNavigation.self) private var userProfileSheetNavigation: UserProfileSheetNavigation?
  @Environment(UserProfileBuiltInRouter.self) private var userProfileBuiltInRouter: UserProfileBuiltInRouter?
  @Environment(OrganizationProfileBuiltInRouter.self) private var organizationProfileBuiltInRouter: OrganizationProfileBuiltInRouter?
  @Environment(ReverificationFlow.self) private var reverificationFlow: ReverificationFlow?
  @Environment(\.clerkTheme) private var theme

  var body: some View {
    Color.clear
      .frame(width: 120, height: 120)
      .onAppear {
        log.reads = ContextReads(
          clerk: clerk.map(ObjectIdentifier.init),
          codeLimiter: codeLimiter.map(ObjectIdentifier.init),
          authState: authState.map(ObjectIdentifier.init),
          authNavigation: authNavigation.map(ObjectIdentifier.init),
          userProfileSheetNavigation: userProfileSheetNavigation.map(ObjectIdentifier.init),
          userProfileBuiltInRouter: userProfileBuiltInRouter.map(ObjectIdentifier.init),
          organizationProfileBuiltInRouter: organizationProfileBuiltInRouter.map(ObjectIdentifier.init),
          reverificationFlow: reverificationFlow.map(ObjectIdentifier.init),
          themePrimary: theme.colors.primary
        )
      }
  }
}

@MainActor
func hostOffscreen(_ view: some View) -> NSWindow {
  NSApplication.shared.setActivationPolicy(.prohibited)
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 320, height: 320),
    styleMask: [.titled],
    backing: .buffered,
    defer: false
  )
  window.isReleasedWhenClosed = false
  window.contentViewController = NSHostingController(rootView: view)
  window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
  window.orderFront(nil)
  return window
}

@MainActor
func runMainLoop(until condition: () -> Bool) {
  let deadline = Date.now.addingTimeInterval(5)
  while !condition(), Date.now < deadline {
    RunLoop.main.run(mode: .default, before: Date.now.addingTimeInterval(0.02))
  }
}

#endif
