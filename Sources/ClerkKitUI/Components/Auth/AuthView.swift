//
//  AuthView.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import ClerkKit
import SwiftUI

/// A comprehensive authentication view that handles user sign-in and sign-up flows.
///
/// `AuthView` provides a complete authentication experience with support for multiple sign-in
/// methods, sign-up flows, multi-factor authentication, password reset, and account recovery.
/// The view can be configured for different authentication modes and automatically handles
/// navigation between authentication steps.
///
/// > Important: Mount only one `AuthView` at a time for each `Clerk` instance. A single
/// > `AuthView` can remain mounted while offscreen in a `TabView`; its in-process flow resumes
/// > when it appears again. Don't place separate `AuthView` instances in multiple tabs or present
/// > one over another retained `AuthView`.
///
/// ## Usage
///
/// Basic usage as a dismissible sheet:
///
/// ```swift
/// struct HomeView: View {
///   @Environment(Clerk.self) private var clerk
///   @State private var authIsPresented = false
///
///   var body: some View {
///     ZStack {
///       Group {
///         if clerk.user != nil {
///           UserButton()
///             .frame(width: 36, height: 36)
///         } else {
///           Button("Sign in") {
///             authIsPresented = true
///           }
///         }
///       }
///     }
///     .sheet(isPresented: $authIsPresented) {
///       AuthView()
///     }
///   }
/// }
/// ```
///
/// Full-screen authentication (non-dismissible):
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
public struct AuthView: View {
  @Environment(Clerk.self) var clerk
  @Environment(\.clerkTheme) private var theme
  @Environment(\.dismiss) var dismiss
  @Environment(\.clerkHostDismissAction) var hostDismissAction
  @State var navigation: AuthNavigation

  @State var authState: AuthState

  private let config: AuthConfig

  let onAuthComplete: @MainActor () -> Void

  @State private var error: Error?

  @State var authFlowRegistration: AuthFlowRegistration?

  /// Prevents an explicitly finished flow from reacquiring coordinator ownership.
  @State var authFlowRegistrationIsTerminated = false

  @State var reportedConflictingAuthFlowOwnerId: UUID?

  @State private var codeLimiter = CodeLimiter()

  /// The authentication mode that determines which flows are available to the user.
  public enum Mode: String {
    /// Allows users to choose between signing in to existing accounts or creating new accounts.
    /// This is the default mode that provides the most flexibility for users.
    case signInOrUp

    /// Restricts the interface to sign-in flows only. Users can only authenticate with existing accounts.
    /// Useful when you want to prevent new account creation in specific contexts.
    case signIn

    /// Restricts the interface to sign-up flows only. Users can only create new accounts.
    /// Useful for dedicated registration flows or when sign-in is handled elsewhere.
    case signUp
  }

  let isDismissible: Bool

  /// Creates a new authentication view.
  ///
  /// - Parameters:
  ///   - mode: The authentication mode that determines available flows.
  ///     Defaults to `.signInOrUp` which allows both sign-in and sign-up.
  ///   - isDismissible: Whether the view can be dismissed by the user.
  ///     When `true`, a dismiss button appears and the view automatically
  ///     dismisses on successful authentication. When `false`, no dismiss
  ///     button is shown.
  ///     Defaults to `true`.
  public init(mode: Mode = .signInOrUp, isDismissible: Bool = true) {
    self.init(
      mode: mode,
      isDismissible: isDismissible,
      config: AuthConfig(),
      onAuthComplete: {}
    )
  }

  /// Creates a new authentication view with a completion callback.
  ///
  /// `onAuthComplete` is called once when this `AuthView` reaches successful completion
  /// and all Clerk-managed post-authentication steps finish. The current session is active when
  /// the callback runs. For a dismissible `AuthView`, it runs immediately before the view
  /// dismisses itself; use the presentation's dismissal callback if work must wait until
  /// the sheet is fully closed. It is not called when the user dismisses the view before
  /// the auth flow completes.
  ///
  /// - Parameters:
  ///   - mode: The authentication mode that determines available flows.
  ///     Defaults to `.signInOrUp` which allows both sign-in and sign-up.
  ///   - isDismissible: Whether the view can be dismissed by the user.
  ///     When `true`, a dismiss button appears and the view automatically
  ///     dismisses on successful authentication. When `false`, no dismiss
  ///     button is shown.
  ///     Defaults to `true`.
  ///   - onAuthComplete: The action to perform when the auth flow completes successfully.
  public init(
    mode: Mode = .signInOrUp,
    isDismissible: Bool = true,
    onAuthComplete: @escaping @MainActor () -> Void
  ) {
    self.init(
      mode: mode,
      isDismissible: isDismissible,
      config: AuthConfig(),
      onAuthComplete: onAuthComplete
    )
  }

  init(
    mode: Mode = .signInOrUp,
    isDismissible: Bool = true,
    config: AuthConfig,
    onAuthComplete: @escaping @MainActor () -> Void
  ) {
    _navigation = State(initialValue: AuthNavigation(preferredEmailStrategy: config.preferredEmailStrategy))
    _authState = State(initialValue: AuthState(mode: mode, config: config))
    self.isDismissible = isDismissible
    self.config = config
    self.onAuthComplete = onAuthComplete
  }

  public var body: some View {
    NavigationStack(path: $navigation.path) {
      AuthStartView()
        #if os(iOS)
        .toolbar {
          dismissToolbarItem
        }
        #endif
        .hostBackToolbar()
        .clerkNavigationDestination(for: Destination.self) {
          $0.view
            #if os(iOS)
            .toolbar {
              dismissToolbarItem
            }
            #endif
            .authFooter(macOSDismissAction: showDismissButton ? { dismissAuthView() } : nil)
        }
        .authFooter(macOSDismissAction: showDismissButton ? { dismissAuthView() } : nil)
    }
    .background(theme.colors.background)
    .presentationBackground(theme.colors.background)
    #if os(macOS)
    .frame(
      width: isDismissible ? 560 : nil,
      height: isDismissible ? 620 : nil,
      alignment: .topLeading
    )
    #endif
    .tint(theme.colors.primary)
    .clerkErrorPresenting($error)
    .environment(navigation)
    .environment(authState)
    .environment(codeLimiter)
    .environment(\.authFlowRequestOwnerId, authFlowRegistration?.id)
    .onAppear {
      registerAuthFlowIfNeeded()
      adoptPendingSessionIfNeeded(clerk.session)
      if let callbackContinuation = clerk.callbackContinuation {
        resumeAuth(callbackContinuation)
      }
    }
    .task {
      let checkpoint = authState.environmentRefreshCheckpoint(for: clerk)
      _ = try? await clerk.ensureEnvironmentRefreshed(after: checkpoint)
    }
    .task {
      for await event in clerk.auth.events {
        switch event {
        case .signInNeedsContinuation(let signIn):
          resumeAuth(.signIn(signIn))
        case .signUpNeedsContinuation(let signUp):
          resumeAuth(.signUp(signUp))
        default:
          break
        }
      }
    }
    .task(id: authFlowReconciliationID) {
      registerAuthFlowIfNeeded()
      await reconcileAuthFlow()
    }
    .onChange(of: clerk.user) { _, newUser in
      guard newUser == nil else { return }

      if isDismissible, navigation.presentedAuthFlowToken != nil {
        dismissAuthView()
      } else {
        navigation.resetForNewAuthFlow()
        resetAuthFlow(owner: authFlowRegistration)
        authFlowRegistrationIsTerminated = false
        registerAuthFlowIfNeeded()
      }
    }
    .onChange(of: config) { _, newConfig in
      authState.configure(newConfig)
      navigation.preferredEmailStrategy = newConfig.preferredEmailStrategy
    }
    .onChange(of: navigation.path.isEmpty) { _, isAtStart in
      if isAtStart {
        authState.clearSensitiveFields()
      }
    }
    .onOpenURL { url in
      Task {
        do {
          try await clerk.handle(url)
        } catch {
          self.error = error
        }
      }
    }
    .taskOnce {
      await clerk.telemetry.record(
        TelemetryEvents.viewDidAppear(
          "AuthView",
          payload: [
            "mode": .string(authState.mode.rawValue),
            "isDismissible": .bool(isDismissible),
          ]
        )
      )
    }
  }
}

// MARK: - View Modifiers

extension AuthView {
  /// Sets the initial value for the identifier field on the auth screen.
  ///
  /// The identifier is automatically detected as a phone number or email/username
  /// and routed to the appropriate field.
  ///
  /// - Parameter identifier: The email address, username, or phone number to pre-fill.
  ///   Give a phone number its country code with a leading `+`. A number without one may not
  ///   be detected as a phone number, and otherwise uses the country the phone field has selected.
  /// - Returns: A view with the initial identifier configured.
  public func initialIdentifier(_ identifier: String) -> AuthView {
    var config = config
    config.initialIdentifier = identifier
    return configured(with: config)
  }

  /// Sets the initial value for the first name field during sign-up.
  ///
  /// - Parameter firstName: The first name to pre-fill.
  /// - Returns: A view with the initial first name configured.
  public func initialFirstName(_ firstName: String) -> AuthView {
    var config = config
    config.initialFirstName = firstName
    return configured(with: config)
  }

  /// Sets the initial value for the last name field during sign-up.
  ///
  /// - Parameter lastName: The last name to pre-fill.
  /// - Returns: A view with the initial last name configured.
  public func initialLastName(_ lastName: String) -> AuthView {
    var config = config
    config.initialLastName = lastName
    return configured(with: config)
  }

  /// Controls whether configured initial field values can be edited.
  ///
  /// When enabled, non-empty values configured with `initialIdentifier(_:)`,
  /// `initialFirstName(_:)`, or `initialLastName(_:)` are displayed as read-only fields.
  /// Fields without configured initial values remain editable.
  ///
  /// - Parameter locked: Whether to lock configured initial values.
  /// - Returns: A view with prefilled field locking configured.
  public func lockPrefilledFields(_ locked: Bool = true) -> AuthView {
    var config = config
    config.prefilledFieldsAreLocked = locked
    return configured(with: config)
  }

  /// Controls whether auth identifier values are persisted between sessions.
  ///
  /// When set to `false`, any previously stored identifiers are cleared and
  /// future changes will not be saved. The default value is `true`.
  ///
  /// - Parameter persists: Whether to persist identifier values to storage.
  /// - Returns: A view with the identifier persistence behavior configured.
  public func persistsIdentifiers(_ persists: Bool) -> AuthView {
    var config = config
    config.persistsIdentifiers = persists
    return configured(with: config)
  }

  /// Sets unsafe metadata to attach when this auth flow creates a sign-up.
  ///
  /// This value is scoped to this `AuthView` instance and is only sent with sign-up creation
  /// requests, including sign-in flows that transfer to sign-up.
  ///
  /// - Parameter metadata: The unsafe metadata to attach to created users.
  /// - Returns: A view with the unsafe metadata configured.
  public func unsafeMetadata(_ metadata: JSON?) -> AuthView {
    var config = config
    config.unsafeMetadata = metadata
    return configured(with: config)
  }

  /// Sets the preferred email strategy for sign-in and for sign-up email verification.
  ///
  /// Only `.emailCode` and `.emailLink` have an effect. For sign-in, it applies only when
  /// sign-in would start on an email strategy and the preferred one is available for the
  /// email address being signed in with. A passkey, password, phone code, or SSO first factor
  /// is never replaced. For sign-up, it applies when the instance enables the preferred
  /// strategy for email verification, and a verification that has already started keeps
  /// its strategy. Without a preference, a sign-in that starts on an email strategy uses the
  /// email link when the address can use both, and sign-up verifies with the email link when
  /// the instance offers it.
  ///
  /// - Parameter strategy: The email strategy to prefer. `nil`, the default, keeps the
  ///   default behavior.
  /// - Returns: A view with the preferred email strategy configured.
  public func preferredEmailStrategy(_ strategy: FactorStrategy?) -> AuthView {
    var config = config
    config.preferredEmailStrategy = strategy
    return configured(with: config)
  }

  private func configured(with config: AuthConfig) -> AuthView {
    AuthView(
      mode: authState.mode,
      isDismissible: isDismissible,
      config: config,
      onAuthComplete: onAuthComplete
    )
  }
}

#Preview("In sheet") {
  Color.clear
    .clerkSheet(isPresented: .constant(true)) {
      AuthView()
        .clerkPreview()
    }
}

#Preview("Not in sheet") {
  AuthView(isDismissible: false)
    .clerkPreview()
}

#endif
