//
//  ClerkUIContext.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

/// Sheets in Designed for iPad and Mac Catalyst apps don't inherit the presenter's observable environment objects,
/// and a navigation destination can be built without the observable objects set on its `NavigationStack`'s root view,
/// or, on iOS, without some of the ones set above the stack.
struct ClerkUIContext: DynamicProperty {
  @Environment(Clerk.self) private var clerk: Clerk?
  @Environment(CodeLimiter.self) private var codeLimiter: CodeLimiter?
  @Environment(AuthState.self) private var authState: AuthState?
  @Environment(AuthNavigation.self) private var authNavigation: AuthNavigation?
  @Environment(UserProfileSheetNavigation.self) private var userProfileSheetNavigation: UserProfileSheetNavigation?
  @Environment(UserProfileBuiltInRouter.self) private var userProfileBuiltInRouter: UserProfileBuiltInRouter?
  @Environment(OrganizationProfileBuiltInRouter.self) private var organizationProfileBuiltInRouter: OrganizationProfileBuiltInRouter?
  @Environment(ReverificationFlow.self) private var reverificationFlow: ReverificationFlow?

  var resolved: Resolved {
    Resolved(
      clerk: clerk,
      codeLimiter: codeLimiter,
      authState: authState,
      authNavigation: authNavigation,
      userProfileSheetNavigation: userProfileSheetNavigation,
      userProfileBuiltInRouter: userProfileBuiltInRouter,
      organizationProfileBuiltInRouter: organizationProfileBuiltInRouter,
      reverificationFlow: reverificationFlow
    )
  }

  func carry(into content: some View) -> some View {
    resolved.carry(into: content)
  }

  struct Resolved {
    let clerk: Clerk?
    let codeLimiter: CodeLimiter?
    let authState: AuthState?
    let authNavigation: AuthNavigation?
    let userProfileSheetNavigation: UserProfileSheetNavigation?
    let userProfileBuiltInRouter: UserProfileBuiltInRouter?
    let organizationProfileBuiltInRouter: OrganizationProfileBuiltInRouter?
    let reverificationFlow: ReverificationFlow?

    func carry(into content: some View) -> some View {
      content
        .environment(clerk)
        .environment(codeLimiter)
        .environment(authState)
        .environment(authNavigation)
        .environment(userProfileSheetNavigation)
        .environment(userProfileBuiltInRouter)
        .environment(organizationProfileBuiltInRouter)
        .environment(reverificationFlow)
    }
  }
}

#endif
