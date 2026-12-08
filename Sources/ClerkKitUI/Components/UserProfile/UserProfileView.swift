//
//  UserProfileView.swift
//  Clerk
//

// swiftlint:disable file_length

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

/// A comprehensive user profile view that displays user information and account management options.
///
/// ``UserProfileView`` provides an interface for users to view and manage their profile,
/// including personal information, security settings, account switching, and sign-out functionality.
///
/// ## Usage
///
/// As a full-screen profile view:
///
/// ```swift
/// struct ProfileView: View {
///   @Environment(Clerk.self) private var clerk
///
///   var body: some View {
///     Group {
///       if clerk.isAuthFlowComplete {
///         UserProfileView(isDismissible: false)
///       } else {
///         AuthView(isDismissible: false)
///       }
///     }
///   }
/// }
/// ```
///
/// As a dismissible sheet:
///
/// ```swift
/// struct MainView: View {
///   @State private var profileIsPresented = false
///
///   var body: some View {
///     Button("Show Profile") {
///       profileIsPresented = true
///     }
///     .sheet(isPresented: $profileIsPresented) {
///       UserProfileView()
///     }
///   }
/// }
/// ```
///
/// Embedded in a parent `NavigationStack`:
///
/// ```swift
/// struct ContentView: View {
///   @State private var path = NavigationPath()
///
///   var body: some View {
///     NavigationStack(path: $path) {
///       HomeView()
///         .navigationDestination(for: AppRoute.self) { route in
///           switch route {
///           case .profile:
///             UserProfileView(isDismissible: false, navigationPath: $path)
///           }
///         }
///     }
///   }
/// }
/// ```
///
/// With custom rows:
///
/// ```swift
/// enum ProfileRoute: Hashable {
///   case billing
///   case preferences
/// }
///
/// UserProfileView()
///   .userProfileRows([
///     .init(route: .billing, title: "Billing", icon: .asset(name: "icon-card"), placement: .after(.security)),
///     .init(route: .preferences, title: "Preferences", icon: .system(name: "gear"), placement: .before(.signOut)),
///     .init(title: "Help", icon: .system(name: "questionmark.circle"), placement: .before(.signOut)) {
///       openURL(helpURL)
///     },
///   ])
///   .userProfileDestination { (route: ProfileRoute) in
///     switch route {
///     case .billing:
///       BillingView()
///     case .preferences:
///       PreferencesView()
///     }
///   }
/// ```
///
/// Custom destination views can access programmatic navigation through
/// ``UserProfileNavigator`` when needed.
public struct UserProfileView<Route: Hashable, Destination: View>: View {
  @Environment(Clerk.self) private var clerk
  @Environment(\.clerkTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  @Environment(\.clerkHostDismissAction) private var hostDismissAction
  @Environment(\.clerkUserProfileOpenRoutesObserver) private var openRoutesObserver
  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  private let isDismissible: Bool
  private let navigationPath: Binding<NavigationPath>?
  private let customRows: [UserProfileCustomRow<Route>]
  private let customDestination: (@MainActor (Route) -> Destination)?
  private let oauthConfig: UserProfileOAuthConfiguration
  private let layout: UserProfileLayout

  @State private var updateProfileIsPresented = false
  @State private var initialPathCount = 0
  @State private var internalPath = NavigationPath()
  @State private var internalPages = UserProfilePushedPages<UserProfileSelection<Route>>()
  @State private var selection: UserProfileSelection<Route>?
  @State private var detailPath = NavigationPath()
  @State private var detailPages = UserProfilePushedPages<UserProfileSelection<Route>>()
  @State private var pathsAreInSplitLayout = false
  @State private var availableWidth: CGFloat?
  @State private var sheetNavigation = UserProfileSheetNavigation()
  @State private var codeLimiter = CodeLimiter()
  @State private var error: Error?

  init(
    isDismissible: Bool,
    navigationPath: Binding<NavigationPath>?,
    customRows: [UserProfileCustomRow<Route>],
    customDestination: (@MainActor (Route) -> Destination)?,
    oauthConfig: UserProfileOAuthConfiguration,
    layout: UserProfileLayout
  ) {
    self.isDismissible = isDismissible
    self.navigationPath = navigationPath
    self.customRows = customRows
    self.customDestination = customDestination
    self.oauthConfig = oauthConfig
    self.layout = layout
  }

  /// Creates a new user profile view.
  ///
  /// - Parameters:
  ///   - isDismissible: Whether the view can be dismissed by the user.
  ///   When `true`, a dismiss button appears in the navigation bar and the view
  ///   can be used in sheets or other dismissible contexts. When `false`, no
  ///   dismiss button is shown, making it suitable for full-screen usage.
  ///   Defaults to `true`.
  ///   - navigationPath: An optional binding to a parent `NavigationPath`. When provided,
  ///   the view skips creating its own `NavigationStack` and pushes destinations onto the
  ///   parent's path instead. Use this when embedding `UserProfileView` inside your own
  ///   `NavigationStack` to avoid nested navigation stacks. Defaults to `nil`.
  public init(
    isDismissible: Bool = true,
    navigationPath: Binding<NavigationPath>? = nil
  ) where Route == Never, Destination == EmptyView {
    self.init(
      isDismissible: isDismissible,
      navigationPath: navigationPath,
      customRows: [],
      customDestination: nil,
      oauthConfig: .init(),
      layout: .automatic
    )
  }

  public var body: some View {
    ZStack {
      if let user = clerk.user {
        Group {
          if navigationPath == nil, usesSplitLayout {
            splitLayout(user: user)
          } else if navigationPath == nil {
            NavigationStack(path: $internalPath) {
              profileContent(user: user)
                .navigationDestination(for: Route.self) { route in
                  destinationEnvironment(view(for: route))
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                }
            }
            #if os(macOS)
            .frame(
              width: isDismissible ? 560 : nil,
              height: isDismissible ? 620 : nil,
              alignment: .topLeading
            )
            #endif
          } else {
            profileContent(user: user)
          }
        }
        .tint(theme.colors.primary)
        .presentationBackground(theme.colors.background)
        .background(theme.colors.background)
        .onFirstAppear {
          initialPathCount = navigationPath?.wrappedValue.count ?? 0
          pathsAreInSplitLayout = usesSplitLayout
        }
        .clerkErrorPresenting($error)
        .clerkSheet(isPresented: $sheetNavigation.accountSwitcherIsPresented) {
          UserButtonAccountSwitcher()
        }
        .clerkSheet(isPresented: $updateProfileIsPresented) {
          UserProfileUpdateProfileView(user: user)
        }
        .clerkSheet(isPresented: $sheetNavigation.authViewIsPresented) {
          // The add-account sheet is modal over the host, so it dismisses itself
          // rather than using the host's back button or dismiss action.
          AuthView()
            .environment(\.clerkHostBackAction, nil)
            .environment(\.clerkHostDismissAction, nil)
        }
        .task(id: user) {
          await getSessionsOnAllDevices()
        }
        .task {
          _ = try? await clerk.refreshEnvironment()
        }
        .task {
          _ = try? await clerk.refreshClient()
        }
        .taskOnce {
          await clerk.telemetry.record(
            TelemetryEvents.viewDidAppear(
              "UserProfileView",
              payload: [
                "isDismissible": .bool(isDismissible),
                "isEmbedded": .bool(navigationPath != nil),
              ]
            )
          )
        }
        .environment(sheetNavigation)
        .environment(codeLimiter)
        .environment(
          UserProfileBuiltInRouter(
            push: navigateToBuiltIn,
            dismissAction: dismissAction
          )
        )
      }
    }
    .onChange(of: clerk.user == nil) { _, userIsGone in
      if userIsGone {
        dismissAction(.exitUserProfile)
      }
    }
    .onGeometryChange(for: CGFloat.self) { proxy in
      proxy.size.width
    } action: { width in
      availableWidth = width
    }
    .onChange(of: clerk.user?.id) { _, _ in
      clearDetailPath()
    }
    .onChange(of: usesSplitLayout && offeredSelection != selection) { _, selectionWasWithdrawn in
      if selectionWasWithdrawn {
        selection = nil
        clearDetailPath()
      }
    }
    .onChange(of: usesSplitLayout) { _, isSplit in
      moveNavigation(toSplit: isSplit)
    }
    .onChange(of: internalPath.count) { _, count in
      internalPages.pathCountChanged(to: count)
      if count == 0, !usesSplitLayout {
        selection = nil
      }
    }
    .onChange(of: detailPath.count) { _, count in
      detailPages.pathCountChanged(to: count)
    }
    .onChange(of: openCustomRoutes, initial: true) { _, routes in
      openRoutesObserver?(routes.map(AnyHashable.init))
    }
  }

  private var profileListRows: [UserProfileListRow<Route>] {
    renderedRows(builtInRows: [.manageAccount, .security], in: .profile)
  }

  private var accountListRows: [UserProfileListRow<Route>] {
    renderedRows(builtInRows: accountBuiltInRows, in: .account)
  }

  private var accountBuiltInRows: [UserProfileRow] {
    var rows: [UserProfileRow] = []

    if clerk.environment?.mutliSessionModeIsEnabled == true {
      if clerk.auth.sessions.count > 1 {
        rows.append(.switchAccount)
      }

      rows.append(.addAccount)
    }

    rows.append(.signOut)

    return rows
  }

  private func profileContent(user: User) -> some View {
    ScrollView {
      LazyVStack(spacing: 0) {
        UserProfileHeaderView(
          user: user,
          onUpdateProfile: {
            updateProfileIsPresented = true
          }
        )
        .accessibilityIdentifier(ClerkAccessibilityIdentifiers.UserProfile.currentUser(userID: user.id))

        VStack(spacing: 48) {
          section(rows: profileListRows)
          section(rows: accountListRows)
        }
      }
    }
    .background(theme.colors.muted)
    .securedByClerkFooter(macOSDismissAction: isDismissible ? { dismissProfile() } : nil)
    .animation(.default, value: user)
    #if os(iOS)
    .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .principal) {
        Text("Account", bundle: .module)
          .font(theme.fonts.headline)
          .fontWeight(.semibold)
          .foregroundStyle(theme.colors.foreground)
      }

      #if os(iOS)
      if isDismissible, !usesSplitLayout {
        DismissToolbarItem {
          dismissProfile()
        }
      }
      #endif
    }
    .hostBackToolbar()
    .navigationDestination(for: UserProfileBuiltInDestination.self) { destination in
      destinationEnvironment(view(for: destination))
    }
    #if os(macOS)
    .frame(minWidth: 460, maxWidth: 620, alignment: .leading)
    #endif
  }
}

// MARK: - Navigation

extension UserProfileView {
  private var usesSplitLayout: Bool {
    #if os(iOS)
    layout == .automatic
      && navigationPath == nil
      && horizontalSizeClass == .regular
      && (availableWidth ?? .infinity) >= Self.minimumSplitWidth
    #else
    false
    #endif
  }

  // With a regular size class, a narrow split view doesn't collapse into a
  // stack: iOS 26 hides the list below about 620 points, and iOS 27 keeps it
  // beside the page at any width. At 700 points, the page beside the 260-point
  // list is still about as wide as an iPhone.
  private static var minimumSplitWidth: CGFloat {
    700
  }

  private var offeredSelection: UserProfileSelection<Route>? {
    if case .custom(let route) = selection, !offersRow(for: route) {
      return nil
    }
    return selection
  }

  private func offersRow(for route: Route) -> Bool {
    (profileListRows + accountListRows).contains { $0.customRoute == route }
  }

  private var openCustomRoutes: [Route] {
    guard navigationPath == nil else { return [] }
    let pages = pathsAreInSplitLayout
      ? [displayedSelection] + detailPages.pagesBelowFirstUnknownPage
      : internalPages.pagesBelowFirstUnknownPage
    return pages.compactMap { page in
      if case .custom(let route) = page { route } else { nil }
    }
  }

  private var displayedSelection: UserProfileSelection<Route> {
    offeredSelection ?? .builtIn(.manageAccount)
  }

  private func isSelected(_ candidate: UserProfileSelection<Route>) -> Bool {
    usesSplitLayout && displayedSelection == candidate
  }

  private func navigateToBuiltIn(_ destination: UserProfileBuiltInDestination) {
    if let navigationPath {
      navigationPath.wrappedValue.append(destination)
    } else if usesSplitLayout {
      select(.builtIn(destination))
    } else {
      selection = .builtIn(destination)
      internalPath.append(destination)
      internalPages.push(.builtIn(destination))
    }
  }

  private func openCustomRow(_ route: Route) {
    if navigationPath == nil, usesSplitLayout {
      select(.custom(route))
    } else {
      if navigationPath == nil {
        selection = .custom(route)
      }
      navigateToCustom(route)
    }
  }

  private func navigateToCustom(_ route: Route) {
    if let navigationPath {
      navigationPath.wrappedValue.append(route)
    } else if usesSplitLayout {
      detailPath.append(route)
      detailPages.push(.custom(route))
    } else {
      if internalPath.isEmpty, offersRow(for: route) {
        selection = .custom(route)
      }
      internalPath.append(route)
      internalPages.push(.custom(route))
    }
  }

  private func popTopPage() {
    if let navigationPath {
      if navigationPath.wrappedValue.count > initialPathCount {
        navigationPath.wrappedValue.removeLast()
      }
    } else if usesSplitLayout {
      if !detailPath.isEmpty {
        detailPath.removeLast()
        detailPages.pathCountChanged(to: detailPath.count)
      }
    } else if !internalPath.isEmpty {
      internalPath.removeLast()
      internalPages.pathCountChanged(to: internalPath.count)
      if internalPath.isEmpty {
        selection = nil
      }
    }
  }

  private func select(_ newSelection: UserProfileSelection<Route>) {
    selection = newSelection
    clearDetailPath()
  }

  private func clearDetailPath() {
    detailPath = NavigationPath()
    detailPages = UserProfilePushedPages()
  }

  private func moveNavigation(toSplit isSplit: Bool) {
    guard navigationPath == nil else { return }
    pathsAreInSplitLayout = isSplit

    if isSplit {
      let pages = UserProfileLayoutTransition.splitDetailPages(
        fromStack: internalPages.knownPages,
        selection: offeredSelection
      )
      internalPath = NavigationPath()
      internalPages = UserProfilePushedPages()
      detailPath = Self.navigationPath(for: pages)
      detailPages = UserProfilePushedPages(pages)
    } else {
      let pages = UserProfileLayoutTransition.stackPages(
        fromSplitDetail: detailPages.knownPages,
        selection: offeredSelection
      )
      clearDetailPath()
      internalPath = Self.navigationPath(for: pages)
      internalPages = UserProfilePushedPages(pages)
    }
  }

  private static func navigationPath(for pages: [UserProfileSelection<Route>]) -> NavigationPath {
    var path = NavigationPath()
    for page in pages {
      switch page {
      case .builtIn(let destination):
        path.append(destination)
      case .custom(let route):
        path.append(route)
      }
    }
    return path
  }

  private func dismissProfile() {
    hostDismissAction?()
    dismiss()
  }

  private func dismissAction(_ action: UserProfileDismissAction) {
    let extraRemoval = action == .exitUserProfile ? 1 : 0

    if let navigationPath {
      let currentCount = navigationPath.wrappedValue.count
      let entriesToRemove = min(max(currentCount - initialPathCount + extraRemoval, 0), currentCount)
      navigationPath.wrappedValue.removeLast(entriesToRemove)
    } else if action == .popToRoot, usesSplitLayout {
      clearDetailPath()
    } else {
      internalPath = NavigationPath()
      internalPages = UserProfilePushedPages()
      clearDetailPath()
      selection = nil
      if action == .exitUserProfile, isDismissible {
        dismissProfile()
      }
    }
  }

  private func splitLayout(user: User) -> some View {
    NavigationSplitView(columnVisibility: .constant(.all)) {
      // Removing the toolbar item after setting the column width drops the width.
      profileContent(user: user)
        .toolbar(removing: .sidebarToggle)
        .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 400)
    } detail: {
      NavigationStack(path: $detailPath) {
        destinationEnvironment(selectedDetail)
          #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
          #endif
          .toolbar {
            if isDismissible {
              DismissToolbarItem {
                dismissProfile()
              }
            }
          }
          .navigationDestination(for: Route.self) { route in
            destinationEnvironment(view(for: route))
          }
      }
      .id(UserProfileDetailIdentity(userID: user.id, selection: displayedSelection))
      .mask {
        Rectangle()
          .ignoresSafeArea(edges: [.top, .bottom, .trailing])
      }
    }
    .navigationSplitViewStyle(.balanced)
  }

  @ViewBuilder
  private var selectedDetail: some View {
    switch displayedSelection {
    case .builtIn(let destination):
      view(for: destination)
        .environment(\.securedByClerkFooterIsHidden, true)
    case .custom(let route):
      view(for: route)
    }
  }

  private func destinationEnvironment(_ content: some View) -> some View {
    content
      .environment(clerk)
      .environment(sheetNavigation)
      .environment(codeLimiter)
      .environment(
        UserProfileNavigator(
          push: navigateToCustom,
          pop: popTopPage,
          popToRoot: { dismissAction(.popToRoot) }
        )
      )
      .environment(
        UserProfileBuiltInRouter(
          push: navigateToBuiltIn,
          dismissAction: dismissAction
        )
      )
      .environment(\.clerkUserProfileOAuthConfig, oauthConfig)
  }
}

// MARK: - View Modifiers

extension UserProfileView {
  /// Replaces the custom rows rendered on the root user profile screen.
  public func userProfileRows(
    _ rows: [UserProfileCustomRow<Route>]
  ) -> UserProfileView<Route, Destination> {
    UserProfileView<Route, Destination>(
      isDismissible: isDismissible,
      navigationPath: navigationPath,
      customRows: rows,
      customDestination: customDestination,
      oauthConfig: oauthConfig,
      layout: layout
    )
  }

  /// Configures OAuth settings per provider for built-in connected account flows.
  public func userProfileOAuthConfig(
    _ configs: [OAuthProviderConfig]
  ) -> UserProfileView<Route, Destination> {
    UserProfileView<Route, Destination>(
      isDismissible: isDismissible,
      navigationPath: navigationPath,
      customRows: customRows,
      customDestination: customDestination,
      oauthConfig: .init(configs),
      layout: layout
    )
  }

  /// Sets how the view arranges its root list and the page it opens.
  ///
  /// Defaults to ``UserProfileLayout/automatic``, which shows the list beside the
  /// selected page on wide screens. Pass ``UserProfileLayout/stack`` to always push
  /// pages over the list.
  public func userProfileLayout(
    _ layout: UserProfileLayout
  ) -> UserProfileView<Route, Destination> {
    UserProfileView<Route, Destination>(
      isDismissible: isDismissible,
      navigationPath: navigationPath,
      customRows: customRows,
      customDestination: customDestination,
      oauthConfig: oauthConfig,
      layout: layout
    )
  }
}

extension UserProfileView where Destination == EmptyView {
  /// Sets the custom destination builder used by custom user profile rows.
  ///
  /// This modifier is used when `UserProfileView` manages its own `NavigationStack`
  /// (i.e., no `navigationPath` is provided). When you provide a `navigationPath`,
  /// register your own `.navigationDestination(for:)` on the parent stack instead.
  ///
  /// When the view shows its list beside the selected page, a custom row's
  /// destination is the first page of that column, and
  /// ``UserProfileNavigator/popToRoot()`` returns to it.
  public func userProfileDestination<NewDestination: View>(
    @ViewBuilder _ destination: @escaping @MainActor (Route) -> NewDestination
  ) -> UserProfileView<Route, NewDestination> {
    UserProfileView<Route, NewDestination>(
      isDismissible: isDismissible,
      navigationPath: navigationPath,
      customRows: customRows,
      customDestination: destination,
      oauthConfig: oauthConfig,
      layout: layout
    )
  }
}

extension UserProfileView where Route == Never, Destination == EmptyView {
  /// Sets the custom rows rendered on the root user profile screen.
  public func userProfileRows<NewRoute: Hashable>(
    _ rows: [UserProfileCustomRow<NewRoute>]
  ) -> UserProfileView<NewRoute, EmptyView> {
    UserProfileView<NewRoute, EmptyView>(
      isDismissible: isDismissible,
      navigationPath: navigationPath,
      customRows: rows,
      customDestination: nil,
      oauthConfig: oauthConfig,
      layout: layout
    )
  }

  /// Sets the custom destination builder used by custom user profile rows.
  ///
  /// This modifier is used when `UserProfileView` manages its own `NavigationStack`
  /// (i.e., no `navigationPath` is provided). When you provide a `navigationPath`,
  /// register your own `.navigationDestination(for:)` on the parent stack instead.
  ///
  /// When the view shows its list beside the selected page, a custom row's
  /// destination is the first page of that column, and
  /// ``UserProfileNavigator/popToRoot()`` returns to it.
  public func userProfileDestination<NewRoute: Hashable, NewDestination: View>(
    for _: NewRoute.Type = NewRoute.self,
    @ViewBuilder _ destination: @escaping @MainActor (NewRoute) -> NewDestination
  ) -> UserProfileView<NewRoute, NewDestination> {
    UserProfileView<NewRoute, NewDestination>(
      isDismissible: isDismissible,
      navigationPath: navigationPath,
      customRows: customRows.compactMap { $0.actionRow(for: NewRoute.self) },
      customDestination: destination,
      oauthConfig: oauthConfig,
      layout: layout
    )
  }
}

// MARK: - Subviews

extension UserProfileView {
  fileprivate func section(rows: [UserProfileListRow<Route>]) -> some View {
    VStack(spacing: 0) {
      ForEach(rows) { row in
        rowView(row)
      }
    }
    .background(theme.colors.background)
    .overlay(alignment: .top) {
      SeparatorLine()
    }
  }

  @ViewBuilder
  fileprivate func rowView(_ listRow: UserProfileListRow<Route>) -> some View {
    switch listRow {
    case .builtIn(let builtInRow):
      builtInRowView(builtInRow)
    case .custom(let customRow, _):
      switch customRow.target {
      case .route(let route):
        row(
          icon: customRow.icon,
          text: customRow.title,
          bundle: nil,
          isSelected: isSelected(.custom(route))
        ) {
          openCustomRow(route)
        }
      case .action(let action):
        row(icon: customRow.icon, text: customRow.title, bundle: nil) {
          await action()
        }
      }
    }
  }

  fileprivate func builtInRowView(_ rowType: UserProfileRow) -> some View {
    row(icon: rowType.icon, text: rowType.title, isSelected: isSelected(rowType)) {
      switch rowType {
      case .manageAccount:
        navigateToBuiltIn(.manageAccount)
      case .security:
        navigateToBuiltIn(.security)
      case .switchAccount:
        sheetNavigation.accountSwitcherIsPresented = true
      case .addAccount:
        sheetNavigation.authViewIsPresented = true
      case .signOut:
        guard let sessionId = clerk.session?.id else { return }
        await signOut(sessionId: sessionId)
      }
    }
    .accessibilityIdentifier(rowType.accessibilityIdentifier)
  }

  fileprivate func isSelected(_ rowType: UserProfileRow) -> Bool {
    switch rowType {
    case .manageAccount:
      isSelected(.builtIn(.manageAccount))
    case .security:
      isSelected(.builtIn(.security))
    case .switchAccount, .addAccount, .signOut:
      false
    }
  }

  fileprivate func row(
    icon: String,
    text: LocalizedStringKey,
    bundle: Bundle? = .module,
    isSelected: Bool = false,
    action: @escaping () async -> Void
  ) -> some View {
    row(icon: .asset(name: icon), text: text, bundle: bundle, isSelected: isSelected, action: action)
  }

  fileprivate func row(
    icon: UserProfileRowIcon,
    text: LocalizedStringKey,
    bundle: Bundle? = .module,
    isSelected: Bool = false,
    action: @escaping () async -> Void
  ) -> some View {
    AsyncButton {
      await action()
    } label: { isRunning in
      UserProfileRowView(icon: icon, text: text, bundle: bundle)
        .overlayProgressView(isActive: isRunning)
    }
    .userProfileSelectedRow(isSelected)
    .overlay(alignment: .bottom) {
      SeparatorLine()
    }
    .buttonStyle(.pressedBackground)
    .simultaneousGesture(TapGesture())
  }

  @ViewBuilder
  fileprivate func view(
    for destination: UserProfileBuiltInDestination
  ) -> some View {
    switch destination {
    case .manageAccount:
      UserProfileDetailView()
    case .security:
      UserProfileSecurityView()
    }
  }

  @ViewBuilder
  fileprivate func view(for route: Route) -> some View {
    if let customDestination {
      customDestination(route)
    } else {
      EmptyView()
        .onAppear {
          ClerkLogger.error("No destination registered for custom route \(route). Use .userProfileDestination to provide one.")
        }
    }
  }
}

// MARK: - Ordering

extension UserProfileView {
  fileprivate func renderedRows(
    builtInRows: [UserProfileRow],
    in section: UserProfileSection
  ) -> [UserProfileListRow<Route>] {
    let sectionCustomRows = customRows.filter { $0.placement.section == section }

    let sectionStartRows = sectionCustomRows.filter { $0.placement.isSectionStart }
    let sectionEndRows = sectionCustomRows.filter { $0.placement.isSectionEnd }

    let rowsBeforeAnchor = sectionCustomRows.reduce(into: [UserProfileRow: [UserProfileCustomRow<Route>]]()) { result, customRow in
      guard case .before(let anchor) = customRow.placement else { return }
      result[anchor, default: []].append(customRow)
    }

    let rowsAfterAnchor = sectionCustomRows.reduce(into: [UserProfileRow: [UserProfileCustomRow<Route>]]()) { result, customRow in
      guard case .after(let anchor) = customRow.placement else { return }
      result[anchor, default: []].append(customRow)
    }

    var occurrences = UserProfileCustomRowOccurrences<Route>()

    func nextCustomRow(_ customRow: UserProfileCustomRow<Route>) -> UserProfileListRow<Route> {
      .custom(customRow, occurrence: occurrences.next(for: customRow))
    }

    var rows: [UserProfileListRow<Route>] = sectionStartRows.map(nextCustomRow)

    for builtInRow in builtInRows {
      rows.append(contentsOf: rowsBeforeAnchor[builtInRow, default: []].map(nextCustomRow))
      rows.append(.builtIn(builtInRow))
      rows.append(contentsOf: rowsAfterAnchor[builtInRow, default: []].map(nextCustomRow))
    }

    rows.append(contentsOf: sectionEndRows.map(nextCustomRow))
    return rows
  }
}

// MARK: - Actions

extension UserProfileView {
  fileprivate func signOut(sessionId: String) async {
    do {
      try await clerk.auth.signOut(sessionId: sessionId)
    } catch {
      ClerkLogger.error("Failed to sign out", error: error)
      guard clerk.session != nil else { return }
      self.error = error
    }
  }

  fileprivate func getSessionsOnAllDevices() async {
    guard let user = clerk.user else { return }
    let sessionId = clerk.session?.id
    do {
      try await user.getSessions()
    } catch {
      guard !error.isCancellationError, clerk.session?.id == sessionId else { return }

      self.error = error
      ClerkLogger.error("Failed to get sessions on all devices", error: error)
    }
  }
}

// MARK: - Types

private enum UserProfileListRow<Route: Hashable>: Identifiable {
  case builtIn(UserProfileRow)
  case custom(UserProfileCustomRow<Route>, occurrence: Int)

  var customRoute: Route? {
    if case .custom(let row, _) = self {
      row.route
    } else {
      nil
    }
  }

  var id: UserProfileListRowID<Route> {
    switch self {
    case .builtIn(let row):
      .builtIn(row)
    case .custom(let row, let occurrence):
      if let route = row.route {
        .custom(route: route, occurrence: occurrence)
      } else {
        .customAction(slot: UserProfileActionRowSlot(row.placement), occurrence: occurrence)
      }
    }
  }
}

private enum UserProfileSelection<Route: Hashable>: Hashable {
  case builtIn(UserProfileBuiltInDestination)
  case custom(Route)
}

private struct UserProfileDetailIdentity<Route: Hashable>: Hashable {
  let userID: String
  let selection: UserProfileSelection<Route>
}

private enum UserProfileListRowID<Route: Hashable>: Hashable {
  case builtIn(UserProfileRow)
  case custom(route: Route, occurrence: Int)
  case customAction(slot: UserProfileActionRowSlot, occurrence: Int)
}

enum UserProfileActionRowSlot: Hashable {
  case sectionStart
  case sectionEnd
  case before(UserProfileRow)
  case after(UserProfileRow)

  init(_ placement: UserProfileCustomRowPlacement) {
    switch placement {
    case .sectionStart:
      self = .sectionStart
    case .sectionEnd:
      self = .sectionEnd
    case .before(let row):
      self = .before(row)
    case .after(let row):
      self = .after(row)
    }
  }
}

struct UserProfileCustomRowOccurrences<Route: Hashable> {
  private var routes: [Route: Int] = [:]
  private var actions: [UserProfileActionRowSlot: Int] = [:]

  mutating func next(for row: UserProfileCustomRow<Route>) -> Int {
    if let route = row.route {
      defer { routes[route, default: 0] += 1 }
      return routes[route, default: 0]
    }
    let slot = UserProfileActionRowSlot(row.placement)
    defer { actions[slot, default: 0] += 1 }
    return actions[slot, default: 0]
  }
}

#Preview("Dismissible") {
  UserProfileView()
    .environment(
      Clerk.preview { builder in
        builder.transport.stub(ClientAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return ClientResponse(response: Client.mock, client: nil)
        }

        builder.transport.stub(EnvironmentAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return Clerk.Environment.mock
        }

        builder.transport.stub(UserAPI.getSessions()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return [Session.mock, Session.mock2]
        }
      }
    )
    .environment(AuthState())
    .environment(UserProfileSheetNavigation())
    .environment(\.clerkTheme, .clerk)
}

#Preview("With custom rows") {
  UserProfileView()
    .userProfileRows([
      UserProfileCustomRow(
        route: "billing",
        title: "Billing",
        icon: .asset(name: "icon-security"),
        placement: .after(.security)
      ),
      UserProfileCustomRow(
        route: "preferences",
        title: "Preferences",
        icon: .asset(name: "icon-switch"),
        placement: .before(.signOut)
      ),
      UserProfileCustomRow(
        title: "Help",
        icon: .system(name: "questionmark.circle"),
        placement: .before(.signOut)
      ) {},
    ])
    .userProfileDestination { route in
      switch route {
      case "billing":
        Text("Billing")
      case "preferences":
        Text("Preferences")
      default:
        EmptyView()
      }
    }
    .environment(
      Clerk.preview { builder in
        builder.transport.stub(ClientAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return ClientResponse(response: Client.mock, client: nil)
        }

        builder.transport.stub(EnvironmentAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return Clerk.Environment.mock
        }

        builder.transport.stub(UserAPI.getSessions()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return [Session.mock, Session.mock2]
        }
      }
    )
    .environment(AuthState())
    .environment(UserProfileSheetNavigation())
    .environment(\.clerkTheme, .clerk)
}

#Preview("Not dismissible") {
  UserProfileView(isDismissible: false)
    .environment(
      Clerk.preview { builder in
        builder.transport.stub(ClientAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return ClientResponse(response: Client.mock, client: nil)
        }

        builder.transport.stub(EnvironmentAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return Clerk.Environment.mock
        }

        builder.transport.stub(UserAPI.getSessions()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return [Session.mock, Session.mock2]
        }
      }
    )
    .environment(AuthState())
    .environment(UserProfileSheetNavigation())
    .environment(\.clerkTheme, .clerk)
}

#Preview("Embedded in parent NavigationStack") {
  @Previewable @State var navigationPath = NavigationPath()

  UserProfileView(isDismissible: false, navigationPath: $navigationPath)
    .environment(
      Clerk.preview { builder in
        builder.transport.stub(ClientAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return ClientResponse(response: Client.mock, client: nil)
        }

        builder.transport.stub(EnvironmentAPI.get()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return Clerk.Environment.mock
        }

        builder.transport.stub(UserAPI.getSessions()) { _ in
          try? await Task.sleep(for: .seconds(1))
          return [Session.mock, Session.mock2]
        }
      }
    )
    .environment(AuthState())
    .environment(UserProfileSheetNavigation())
    .environment(\.clerkTheme, .clerk)
}

#endif
