//
//  UserProfileCustomRow.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import SwiftUI

/// A custom row displayed alongside Clerk's built-in rows in ``UserProfileView``.
///
/// A row either opens a page for its route or runs an action when it's tapped.
public struct UserProfileCustomRow<Route: Hashable> {
  enum Target {
    case route(Route)
    case action(@MainActor () async -> Void)
  }

  let target: Target
  let title: LocalizedStringKey
  let icon: UserProfileRowIcon
  let placement: UserProfileCustomRowPlacement

  var route: Route? {
    if case .route(let route) = target {
      route
    } else {
      nil
    }
  }

  func actionRow<NewRoute: Hashable>(for _: NewRoute.Type = NewRoute.self) -> UserProfileCustomRow<NewRoute>? {
    guard case .action(let action) = target else { return nil }
    return UserProfileCustomRow<NewRoute>(title: title, icon: icon, placement: placement, action: action)
  }

  /// Creates a custom row for ``UserProfileView``.
  ///
  /// Rows that share the same placement are displayed in the order they appear in the
  /// array passed to ``UserProfileView/userProfileRows(_:)``.
  ///
  /// - Parameters:
  ///   - route: The route that should be pushed when the row is tapped.
  ///   - title: The row title.
  ///   - icon: The icon displayed for the row.
  ///   - placement: The insertion point relative to Clerk's built-in rows.
  public init(
    route: Route,
    title: LocalizedStringKey,
    icon: UserProfileRowIcon,
    placement: UserProfileCustomRowPlacement = .sectionEnd(.profile)
  ) {
    target = .route(route)
    self.title = title
    self.icon = icon
    self.placement = placement
  }

  /// Creates a custom row for ``UserProfileView`` using a plain string title.
  ///
  /// Rows that share the same placement are displayed in the order they appear in the
  /// array passed to ``UserProfileView/userProfileRows(_:)``.
  ///
  /// - Parameters:
  ///   - route: The route that should be pushed when the row is tapped.
  ///   - title: The row title.
  ///   - icon: The icon displayed for the row.
  ///   - placement: The insertion point relative to Clerk's built-in rows.
  public init(
    route: Route,
    title: String,
    icon: UserProfileRowIcon,
    placement: UserProfileCustomRowPlacement = .sectionEnd(.profile)
  ) {
    self.init(
      route: route,
      title: LocalizedStringKey(title),
      icon: icon,
      placement: placement
    )
  }

  /// Creates a custom row for ``UserProfileView`` that runs an action instead of opening a page,
  /// such as opening a link in the browser.
  ///
  /// The row works like Clerk's Sign out row: it shows progress while `action` runs, and
  /// it's never selected when the profile shows its list beside the selected page.
  ///
  /// Rows that share the same placement are displayed in the order they appear in the
  /// array passed to ``UserProfileView/userProfileRows(_:)``. When every row is an action
  /// row, name the route type, such as `UserProfileCustomRow<Never>`.
  ///
  /// - Parameters:
  ///   - title: The row title.
  ///   - icon: The icon displayed for the row.
  ///   - placement: The insertion point relative to Clerk's built-in rows.
  ///   - action: The action to run when the row is tapped.
  public init(
    title: LocalizedStringKey,
    icon: UserProfileRowIcon,
    placement: UserProfileCustomRowPlacement = .sectionEnd(.profile),
    action: @escaping @MainActor () async -> Void
  ) {
    target = .action(action)
    self.title = title
    self.icon = icon
    self.placement = placement
  }

  /// Creates a custom row for ``UserProfileView`` that runs an action instead of opening a page,
  /// using a plain string title.
  ///
  /// The row works like Clerk's Sign out row: it shows progress while `action` runs, and
  /// it's never selected when the profile shows its list beside the selected page.
  ///
  /// Rows that share the same placement are displayed in the order they appear in the
  /// array passed to ``UserProfileView/userProfileRows(_:)``. When every row is an action
  /// row, name the route type, such as `UserProfileCustomRow<Never>`.
  ///
  /// - Parameters:
  ///   - title: The row title.
  ///   - icon: The icon displayed for the row.
  ///   - placement: The insertion point relative to Clerk's built-in rows.
  ///   - action: The action to run when the row is tapped.
  public init(
    title: String,
    icon: UserProfileRowIcon,
    placement: UserProfileCustomRowPlacement = .sectionEnd(.profile),
    action: @escaping @MainActor () async -> Void
  ) {
    self.init(
      title: LocalizedStringKey(title),
      icon: icon,
      placement: placement,
      action: action
    )
  }
}

/// The icon displayed by a user profile row.
public enum UserProfileRowIcon: Hashable, Sendable {
  /// A template-rendered asset from either the SDK bundle or the host app bundle.
  ///
  /// Use `width` and `height` to tune the rendered icon size within the fixed row icon slot.
  case asset(name: String, width: CGFloat = 24, height: CGFloat = 24)
  case system(name: String)
}

/// The placement of a custom row in ``UserProfileView``.
public enum UserProfileCustomRowPlacement: Sendable {
  case sectionStart(UserProfileSection)
  case sectionEnd(UserProfileSection)
  case before(UserProfileRow)
  case after(UserProfileRow)
}

/// A root-level section in ``UserProfileView``.
public enum UserProfileSection: Sendable {
  case profile
  case account
}

/// A built-in root-level row in ``UserProfileView``.
public enum UserProfileRow: Hashable, Sendable {
  case manageAccount
  case security
  case switchAccount
  case addAccount
  case signOut
}

// MARK: - Internal Helpers

extension UserProfileCustomRowPlacement {
  var section: UserProfileSection {
    switch self {
    case .sectionStart(let section):
      section
    case .sectionEnd(let section):
      section
    case .before(let row):
      row.section
    case .after(let row):
      row.section
    }
  }

  var isSectionStart: Bool {
    switch self {
    case .sectionStart:
      true
    default:
      false
    }
  }

  var isSectionEnd: Bool {
    switch self {
    case .sectionEnd:
      true
    default:
      false
    }
  }
}

extension UserProfileRow {
  var section: UserProfileSection {
    switch self {
    case .manageAccount, .security:
      .profile
    case .switchAccount, .addAccount, .signOut:
      .account
    }
  }

  var icon: String {
    switch self {
    case .manageAccount:
      "icon-profile"
    case .security:
      "icon-security"
    case .switchAccount:
      "icon-switch"
    case .addAccount:
      "icon-plus"
    case .signOut:
      "icon-sign-out"
    }
  }

  var title: LocalizedStringKey {
    switch self {
    case .manageAccount:
      "Manage account"
    case .security:
      "Security"
    case .switchAccount:
      "Switch account"
    case .addAccount:
      "Add account"
    case .signOut:
      "Sign out"
    }
  }

  var accessibilityIdentifier: String {
    switch self {
    case .manageAccount:
      ClerkAccessibilityIdentifiers.UserProfile.Row.manageAccount
    case .security:
      ClerkAccessibilityIdentifiers.UserProfile.Row.security
    case .switchAccount:
      ClerkAccessibilityIdentifiers.UserProfile.Row.switchAccount
    case .addAccount:
      ClerkAccessibilityIdentifiers.UserProfile.Row.addAccount
    case .signOut:
      ClerkAccessibilityIdentifiers.UserProfile.Row.signOut
    }
  }
}

#endif
