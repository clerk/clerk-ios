#if os(iOS) || os(macOS)

@testable import ClerkKit
@testable import ClerkKitUI
import Testing

@MainActor
struct EmailLinkInitialSendTests {
  @Test
  func sendsTheFirstLink() {
    #expect(EmailLinkVerificationView.needsInitialLink(
      currentVerification: nil,
      lastLinkWasSentHere: false
    ))
  }

  @Test
  func sendsAfterACodeWasSentToTheSameAddress() {
    #expect(EmailLinkVerificationView.needsInitialLink(
      currentVerification: Verification(status: .unverified, strategy: .emailCode),
      lastLinkWasSentHere: true
    ))
  }

  @Test
  func sendsWhenTheLastLinkWentToAnotherAddress() {
    #expect(EmailLinkVerificationView.needsInitialLink(
      currentVerification: Verification(status: .unverified, strategy: .emailLink),
      lastLinkWasSentHere: false
    ))
  }

  @Test
  func doesNotResendWhenThisAddressHasTheCurrentLink() {
    #expect(!EmailLinkVerificationView.needsInitialLink(
      currentVerification: Verification(status: .unverified, strategy: .emailLink),
      lastLinkWasSentHere: true
    ))
  }

  @Test
  func doesNotSendOnceTheEmailIsVerified() {
    #expect(!EmailLinkVerificationView.needsInitialLink(
      currentVerification: Verification(status: .verified, strategy: .emailLink),
      lastLinkWasSentHere: false
    ))
  }
}

#endif
