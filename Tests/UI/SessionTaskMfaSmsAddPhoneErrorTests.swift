#if os(iOS) || os(macOS)

import ClerkKit
@testable import ClerkKitUI
import Foundation
import Testing

@MainActor
struct SessionTaskMfaSmsAddPhoneErrorTests {
  @Test
  func failedCodeSendAfterTheNumberIsAddedIsPresentedByTheChooser() {
    #expect(
      SessionTaskMfaSmsChooseNumberView.chooserPresentsAddPhoneError(
        ClerkAPIError.mock,
        hasAvailablePhoneNumbers: true,
        isReservingForSecondFactor: false
      )
    )
  }

  @Test
  func failureBeforeAnyNumberIsAvailableIsLeftToTheAddPhoneForm() {
    #expect(
      !SessionTaskMfaSmsChooseNumberView.chooserPresentsAddPhoneError(
        ClerkAPIError.mock,
        hasAvailablePhoneNumbers: false,
        isReservingForSecondFactor: false
      )
    )
  }

  @Test
  func userCancellationIsNotPresented() {
    #expect(
      !SessionTaskMfaSmsChooseNumberView.chooserPresentsAddPhoneError(
        ReverificationCancelledError(),
        hasAvailablePhoneNumbers: true,
        isReservingForSecondFactor: false
      )
    )
  }
}

#endif
