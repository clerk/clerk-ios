//
//  ClerkOptions.swift
//  Clerk
//

import Foundation

extension Clerk {
  /// A configuration object that can be passed to `Clerk.configure()` to customize various aspects of the Clerk SDK behavior.
  public struct Options: Sendable {
    /// Configuration object that customizes keychain behavior.
    public struct KeychainConfig: Sendable {
      /// Name of the service under which to save items. Defaults to the bundle identifier.
      public let service: String

      /// Keychain access group that stores the session. Apps and extensions that use the same service
      /// and access group share one session. Other Clerk data stays private to each app.
      public let accessGroup: String?

      /// Initializes a ``KeychainConfig`` instance.
      /// - Parameters:
      ///   - service: Name of the service under which to save items. Defaults to the bundle identifier.
      ///   - accessGroup: Keychain access group that stores the session, shared by every app and extension
      ///     that uses the same service and access group.
      public init(
        service: String = Bundle.main.bundleIdentifier ?? "",
        accessGroup: String? = nil
      ) {
        self.service = service
        self.accessGroup = accessGroup
      }

      private(set) var prefersDataProtectionForDeviceToken = false

      #if os(macOS)
      /// Uses the app's private data protection keychain for the device token when available.
      /// Existing tokens are read from the file-based keychain on first use. Older builds
      /// cannot read tokens subsequently rotated in the data protection keychain.
      public init(service: String, prefersDataProtectionForDeviceToken: Bool) {
        self.init(service: service)
        self.prefersDataProtectionForDeviceToken = prefersDataProtectionForDeviceToken
      }
      #endif

      var normalizedAccessGroup: String? {
        guard let accessGroup = accessGroup?.trimmingCharacters(in: .whitespacesAndNewlines),
              !accessGroup.isEmpty
        else {
          return nil
        }
        return accessGroup
      }
    }

    /// Configuration object that customizes redirect behavior for OAuth flows and deep linking.
    public struct RedirectConfig: Sendable {
      /// The URL that OAuth providers should redirect to after authentication. Defaults to "{bundleIdentifier}://callback".
      public let redirectUrl: String

      /// The URL scheme used for handling callbacks from OAuth providers. Defaults to the bundle identifier.
      public let callbackUrlScheme: String

      /// Initializes a ``RedirectConfig`` instance.
      /// - Parameters:
      ///   - redirectUrl: The URL that OAuth providers should redirect to after authentication. Defaults to "{bundleIdentifier}://callback".
      ///   - callbackUrlScheme: The URL scheme used for handling callbacks from OAuth providers. Defaults to the bundle identifier.
      public init(
        redirectUrl: String = "\(Bundle.main.bundleIdentifier ?? "")://callback",
        callbackUrlScheme: String = Bundle.main.bundleIdentifier ?? ""
      ) {
        self.redirectUrl = redirectUrl
        self.callbackUrlScheme = callbackUrlScheme
      }
    }

    /// Middleware configuration for networking requests and responses.
    public struct MiddlewareConfig: Sendable {
      /// Middleware to run as the final step before sending a request.
      public let request: [any ClerkRequestMiddleware]

      /// Middleware to run immediately after receiving a response.
      /// Custom response middleware runs before Clerk's built-in response middleware.
      public let response: [any ClerkResponseMiddleware]

      /// Initializes a ``MiddlewareConfig`` instance.
      /// - Parameters:
      ///   - request: Middleware to run as the final step before sending a request. Defaults to an empty array.
      ///   - response: Middleware to run immediately after receiving a response. Custom response middleware runs before Clerk's built-in response middleware. Defaults to an empty array.
      public init(
        request: [any ClerkRequestMiddleware] = [],
        response: [any ClerkResponseMiddleware] = []
      ) {
        self.request = request
        self.response = response
      }
    }

    /// The minimum log level for SDK logging. Defaults to `.error` (minimal logging).
    public let logLevel: LogLevel

    /// Enable development telemetry collection. Defaults to true.
    public let telemetryEnabled: Bool

    /// Configuration for keychain storage behavior.
    public let keychainConfig: KeychainConfig

    /// Your Clerk app's proxy URL. Required for applications that run behind a reverse proxy. Must be a full URL (for example, https://proxy.example.com/__clerk).
    public let proxyUrl: URL?

    /// The proxy URL exactly as the app passed it, so configuration can reject a value it can't use.
    let proxyUrlInput: String?

    /// Configuration for OAuth redirect URLs and callback handling.
    public let redirectConfig: RedirectConfig

    /// Keeps the iOS app and its watchOS companion signed in as the same user: a sign-in, sign-out or clear on either reaches the other. Defaults to false.
    ///
    /// Clerk becomes the delegate of `WCSession.default` and forwards every callback to the delegate your app set before configuring Clerk, so set yours first. If your app calls `updateApplicationContext`, start from `WCSession.default.applicationContext` so you keep the keys Clerk adds.
    public let watchConnectivityEnabled: Bool

    /// A closure that receives callbacks when Clerk logs errors.
    ///
    /// Set this property to forward Clerk errors to your own logging system.
    /// The closure is invoked asynchronously and will not block the main thread.
    /// Only error-level logs will trigger the closure.
    public let loggerHandler: (@Sendable (LogEntry) -> Void)?

    /// Middleware to run around networking requests and responses.
    ///
    /// Use this to inject custom headers, diagnostics, or response validation around Clerk's networking stack.
    ///
    /// ```swift
    /// struct CustomHeaderMiddleware: ClerkRequestMiddleware {
    ///   func prepare(_ request: inout URLRequest) async throws {
    ///     request.setValue("custom-value", forHTTPHeaderField: "x-custom-header")
    ///   }
    /// }
    ///
    /// struct ResponseDiagnosticsMiddleware: ClerkResponseMiddleware {
    ///   func validate(_ response: HTTPURLResponse, data: Data, for request: URLRequest) async throws {
    ///     // Inspect response or emit diagnostics here.
    ///   }
    /// }
    ///
    /// let options = Clerk.Options(
    ///   middleware: .init(
    ///     request: [CustomHeaderMiddleware()],
    ///     response: [ResponseDiagnosticsMiddleware()]
    ///   )
    /// )
    /// ```
    public let middleware: MiddlewareConfig

    /// Presents ClerkKitUI's update-required screen over your app automatically when its version is older than the minimum set in the Clerk Dashboard. Defaults to true.
    ///
    /// The screen covers every window, in its own window on iOS and as a sheet on each main window on macOS, and can't be dismissed until the user updates.
    /// On macOS it doesn't cover panels or menu bar extra windows, so an app that lives in the menu bar should show its own UI from ``Clerk/appVersionSupportStatus``.
    /// It only appears when your app links ClerkKitUI, and only on iOS and macOS: on watchOS, tvOS and visionOS, show your own UI
    /// from ``Clerk/appVersionSupportStatus``. Set this to false to show your own UI on iOS and macOS too.
    public let updateRequiredViewEnabled: Bool

    /// Initializes a ``Options`` instance.
    /// - Parameters:
    ///   - logLevel: The minimum log level for SDK logging. Defaults to `.error` (minimal logging). Use `.debug` or `.verbose` for more detailed logs.
    ///   - telemetryEnabled: Enable development telemetry collection. Defaults to true.
    ///   - keychainConfig: Configuration for keychain storage behavior.
    ///   - proxyUrl: Your Clerk app's proxy URL. Required for applications that run behind a reverse proxy—must be a full URL (e.g. https://proxy.example.com/__clerk). Defaults to nil.
    ///   - redirectConfig: Configuration for OAuth redirect URLs and callback handling.
    ///   - watchConnectivityEnabled: Keeps the iOS app and its watchOS companion signed in as the same user. Defaults to false.
    ///   - loggerHandler: A closure that receives callbacks when Clerk logs errors. Set this to forward Clerk errors to your own logging system. Defaults to nil.
    ///   - middleware: Middleware configuration for requests and responses. Defaults to an empty configuration.
    ///   - updateRequiredViewEnabled: Presents ClerkKitUI's update-required screen over your app automatically on iOS and macOS when its version is older than the minimum set in the Clerk Dashboard. Defaults to true.
    public init(
      logLevel: LogLevel = .error,
      telemetryEnabled: Bool = true,
      keychainConfig: KeychainConfig = .init(),
      proxyUrl: String? = nil,
      redirectConfig: RedirectConfig = .init(),
      watchConnectivityEnabled: Bool = false,
      loggerHandler: (@Sendable (LogEntry) -> Void)? = nil,
      middleware: MiddlewareConfig = .init(),
      updateRequiredViewEnabled: Bool = true
    ) {
      self.logLevel = logLevel
      self.telemetryEnabled = telemetryEnabled
      self.keychainConfig = keychainConfig
      proxyUrlInput = proxyUrl
      self.proxyUrl = proxyUrl.flatMap { URL(string: $0) }
      self.redirectConfig = redirectConfig
      self.watchConnectivityEnabled = watchConnectivityEnabled
      self.loggerHandler = loggerHandler
      self.middleware = middleware
      self.updateRequiredViewEnabled = updateRequiredViewEnabled
    }
  }
}
