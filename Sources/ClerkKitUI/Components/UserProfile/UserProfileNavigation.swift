//
//  UserProfileNavigation.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import Foundation
import SwiftUI

@MainActor
@Observable
final class UserProfileSheetNavigation {
  var accountSwitcherIsPresented = false

  var authViewIsPresented = false

  var chooseMfaTypeIsPresented = false

  var presentedAddMfaType: UserProfileAddMfaView.PresentedView?
}

/// Navigation API for navigating from custom rows to custom destinations inside
/// `UserProfileView`.
///
/// This is available in the environment when `UserProfileView` manages its own
/// `NavigationStack` (i.e., no `navigationPath` is provided). When a parent
/// `navigationPath` is supplied, the parent owns the stack and is responsible for
/// navigation — `UserProfileNavigator` is not injected in that case.
///
/// Custom destination views can read this value using:
///
/// ```swift
/// @Environment(UserProfileNavigator<MyRoute>.self) private var navigation
/// ```
@MainActor
@Observable
public final class UserProfileNavigator<Route: Hashable> {
  private let pushRow: @MainActor (Route) -> Void
  private let popAction: @MainActor () -> Void
  private let popToRootAction: @MainActor () -> Void

  init(
    push: @escaping @MainActor (Route) -> Void,
    pop: @escaping @MainActor () -> Void,
    popToRoot: @escaping @MainActor () -> Void
  ) {
    pushRow = push
    popAction = pop
    popToRootAction = popToRoot
  }

  public func push(_ route: Route) {
    pushRow(route)
  }

  /// Removes the top page from the stack `UserProfileView` is showing it in,
  /// for a host that can't hold each page's `dismiss` action (e.g. Clerk's
  /// Expo SDK). It does nothing when no page is pushed, such as on the page
  /// selected beside the list.
  @_spi(FrameworkIntegration)
  public func pop() {
    popAction()
  }

  /// Pops any pushed custom destinations and returns to the root screen of
  /// `UserProfileView`. When the view shows its list beside the selected
  /// page, it returns to the selected page instead.
  public func popToRoot() {
    popToRootAction()
  }
}

/// `NavigationPath` can't be read back, so `UserProfileView` records each page
/// it pushes to rebuild them when the layout changes.
struct UserProfilePushedPages<Page: Hashable> {
  private var pages: [Page]
  private var firstUnknownPageIndex: Int?

  init(_ pages: [Page] = []) {
    self.pages = pages
  }

  var knownPages: [Page]? {
    firstUnknownPageIndex == nil ? pages : nil
  }

  var pagesBelowFirstUnknownPage: [Page] {
    Array(pages.prefix(firstUnknownPageIndex ?? pages.count))
  }

  mutating func push(_ page: Page) {
    guard firstUnknownPageIndex == nil else { return }
    pages.append(page)
  }

  mutating func pathCountChanged(to count: Int) {
    if let firstUnknownPageIndex {
      guard count <= firstUnknownPageIndex else { return }
      self.firstUnknownPageIndex = nil
    } else if count > pages.count {
      firstUnknownPageIndex = pages.count
      return
    }
    pages = Array(pages.prefix(count))
  }
}

enum UserProfileLayoutTransition {
  static func splitDetailPages<Page: Hashable>(fromStack stackPages: [Page]?, selection: Page?) -> [Page] {
    guard let stackPages, let selection, stackPages.first == selection else { return [] }
    return Array(stackPages.dropFirst())
  }

  static func stackPages<Page: Hashable>(fromSplitDetail detailPages: [Page]?, selection: Page?) -> [Page] {
    guard let selection else { return [] }
    return [selection] + (detailPages ?? [])
  }
}

enum UserProfileBuiltInDestination: Hashable {
  case manageAccount
  case security
}

enum UserProfileDismissAction {
  case popToRoot
  case exitUserProfile
}

/// Internal built-in-only adapter for Clerk-owned child views that should not know about
/// the host app's custom `Route` type but still need to trigger profile navigation.
@MainActor
@Observable
final class UserProfileBuiltInRouter {
  private let pushDestination: @MainActor (UserProfileBuiltInDestination) -> Void
  private let dismissAction: @MainActor (UserProfileDismissAction) -> Void

  init(
    push: @escaping @MainActor (UserProfileBuiltInDestination) -> Void,
    dismissAction: @escaping @MainActor (UserProfileDismissAction) -> Void
  ) {
    pushDestination = push
    self.dismissAction = dismissAction
  }

  func push(_ destination: UserProfileBuiltInDestination) {
    pushDestination(destination)
  }

  func dismiss(_ action: UserProfileDismissAction) {
    dismissAction(action)
  }
}

#endif
