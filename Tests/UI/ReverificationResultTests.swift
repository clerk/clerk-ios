#if os(iOS)

@testable import ClerkKitUI
import Testing

struct ReverificationResultTests {
  @Test
  func descriptionsAndMirrorHideTheNewPassword() {
    let result = ReverificationResult(passwordReset: .init(newPassword: "reset-password", signOutOfOtherSessions: true))
    var dumped = ""
    dump(result, to: &dumped)

    for rendered in [
      String(describing: result),
      String(reflecting: result),
      "\(result)",
      dumped,
    ] {
      #expect(!rendered.contains("reset-password"), "Rendered result leaked the new password: \(rendered)")
      #expect(rendered.contains("signOutOfOtherSessions"), "Rendered result dropped signOutOfOtherSessions: \(rendered)")
    }
  }
}

#endif
