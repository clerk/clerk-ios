#if os(iOS)

@testable import ClerkKit
@testable import ClerkKitUI
import SwiftUI
import Testing
import UIKit

@MainActor
@Suite(.serialized)
struct UserProfileDeleteAccountConfirmationTests {
  init() {
    configureClerkForTesting()
  }

  @Test
  func switchingAccountsClosesTheConfirmation() async throws {
    let clerk = Clerk.mock
    let presentation = ConfirmationPresentation()
    let host = UIHostingController(rootView: ConfirmationHost(presentation: presentation).environment(clerk))
    let window = show(host)
    defer { hide(window) }
    try await layout(window, host) { presentation.confirmationAppeared }
    #expect(presentation.confirmationAppeared)

    var client = Client.mock
    client.lastActiveSessionId = Session.mock2.id
    clerk.setClientFromIdentityController(client)

    try await layout(window, host) { !presentation.isPresented }
    #expect(!presentation.isPresented)
  }

  @Test
  func theSameAccountKeepsTheConfirmationOpen() async throws {
    let clerk = Clerk.mock
    let presentation = ConfirmationPresentation()
    let host = UIHostingController(rootView: ConfirmationHost(presentation: presentation).environment(clerk))
    let window = show(host)
    defer { hide(window) }
    try await layout(window, host) { presentation.confirmationAppeared }

    clerk.setClientFromIdentityController(.mock)

    try await layout(window, host)
    #expect(presentation.isPresented)
  }

  private func show(_ host: UIViewController) -> UIWindow {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    window.rootViewController = host
    window.isHidden = false
    return window
  }

  private func hide(_ window: UIWindow) {
    window.rootViewController?.presentedViewController?.view.removeFromSuperview()
    window.isHidden = true
    window.rootViewController = nil
  }

  /// Lays the window out until `condition` holds, or for one second when it never does.
  private func layout(
    _ window: UIWindow,
    _ host: UIViewController,
    until condition: () -> Bool = { false }
  ) async throws {
    for _ in 0 ..< 100 where !condition() {
      window.layoutIfNeeded()
      if let presented = host.presentedViewController {
        // The package runner has no window scene to attach presentations automatically.
        if presented.view.superview !== window {
          window.addSubview(presented.view)
          presented.view.frame = window.bounds
        }
        presented.view.layoutIfNeeded()
      }
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}

@MainActor
private final class ConfirmationPresentation {
  var isPresented = true
  var confirmationAppeared = false
}

private struct ConfirmationHost: View {
  let presentation: ConfirmationPresentation

  @State private var confirmationIsPresented = true

  var body: some View {
    Color.clear
      .sheet(isPresented: $confirmationIsPresented) {
        UserProfileDeleteAccountConfirmationView()
          .environment(UserProfileSheetNavigation())
          .environment(UserProfileBuiltInRouter(push: { _ in }, dismissAction: { _ in }))
          .onAppear { presentation.confirmationAppeared = true }
      }
      .onChange(of: confirmationIsPresented) { _, isPresented in
        presentation.isPresented = isPresented
      }
  }
}

#endif
