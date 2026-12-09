#if os(iOS) || os(macOS)

import ClerkKit
@testable import ClerkKitUI
import Foundation
import Testing

struct EmailLinkVerificationDeliveryTests {
  @Test(arguments: [
    CancellationError() as any Error,
    URLError(.cancelled) as any Error,
  ])
  func cancelledSendReturnsToIdle(error: any Error) {
    guard case .idle = EmailLinkVerificationView.DeliveryState.afterFailedSend(error) else {
      Issue.record("A cancelled send should not be shown as a failed send.")
      return
    }
  }

  @Test(arguments: [
    ClerkAPIError.mock as any Error,
    URLError(.timedOut) as any Error,
  ])
  func failedSendIsShownAsFailed(error: any Error) {
    guard case .failed = EmailLinkVerificationView.DeliveryState.afterFailedSend(error) else {
      Issue.record("A failed send should be shown as failed.")
      return
    }
  }
}

#endif
