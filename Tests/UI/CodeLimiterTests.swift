#if os(iOS) || os(macOS)

@testable import ClerkKitUI
import Foundation
import os
import Testing

@MainActor
struct CodeLimiterTests {
  @Test
  func countdownUpdatesUntilItsOwnCooldownEnds() {
    var currentDate = Date(timeIntervalSinceReferenceDate: 0)
    var tick: (@MainActor () -> Bool)?
    let limiter = CodeLimiter(currentDate: { currentDate }) { onTick in
      tick = onTick
      return { tick = nil }
    }
    limiter.recordCodeSent(for: "identifier", cooldown: 5)

    for remainingCooldown in (0 ..< 5).reversed() {
      currentDate += 1
      #expect(publishesUpdate(when: { _ = tick?() }) { limiter.remainingCooldown(for: "identifier") })
      #expect(limiter.remainingCooldown(for: "identifier") == remainingCooldown)
    }
    #expect(tick == nil)
  }

  @Test
  func remembersWhichIdentifierWasSentLast() {
    let limiter = CodeLimiter(startTicking: { _ in {} })
    #expect(limiter.lastCodeSentIdentifier == nil)

    limiter.recordCodeSent(for: "phone_a")
    limiter.recordCodeSent(for: "phone_b")

    #expect(limiter.lastCodeSentIdentifier == "phone_b")
  }

  @Test
  func forgettingTheLastCodeLeavesTheCooldown() {
    let limiter = CodeLimiter(startTicking: { _ in {} })
    limiter.recordCodeSent(for: "email")

    limiter.forgetLastCodeSent()

    #expect(limiter.lastCodeSentIdentifier == nil)
    #expect(!limiter.isFirstRequest(for: "email"))
  }

  @Test
  func aSendThatOverlapsNoOtherMarksItsIdentifier() {
    let limiter = CodeLimiter(startTicking: { _ in {} })

    let send = limiter.beginCodeSend()
    limiter.endCodeSend(send, deliveredTo: "email_a")

    #expect(limiter.lastCodeSentIdentifier == "email_a")
    #expect(!limiter.isFirstRequest(for: "email_a"))
  }

  @Test(arguments: [false, true])
  func overlappingSendsMarkNeitherIdentifierButStartBothCooldowns(laterSendEndsFirst: Bool) {
    let limiter = CodeLimiter(startTicking: { _ in {} })

    let first = limiter.beginCodeSend()
    let second = limiter.beginCodeSend()
    if laterSendEndsFirst {
      limiter.endCodeSend(second, deliveredTo: "email_b")
      limiter.endCodeSend(first, deliveredTo: "email_a")
    } else {
      limiter.endCodeSend(first, deliveredTo: "email_a")
      limiter.endCodeSend(second, deliveredTo: "email_b")
    }

    #expect(limiter.lastCodeSentIdentifier == nil)
    #expect(!limiter.isFirstRequest(for: "email_a"))
    #expect(!limiter.isFirstRequest(for: "email_b"))
  }

  @Test
  func aSendThatOutlivesAnotherVerificationDoesNotMarkItsIdentifier() {
    let limiter = CodeLimiter(startTicking: { _ in {} })

    let send = limiter.beginCodeSend()
    limiter.forgetLastCodeSent()
    limiter.endCodeSend(send, deliveredTo: "email_a")

    #expect(limiter.lastCodeSentIdentifier == nil)
  }

  @Test
  func aFailedSendDoesNotMakeTheNextOneOverlap() {
    let limiter = CodeLimiter(startTicking: { _ in {} })

    limiter.endCodeSend(limiter.beginCodeSend(), deliveredTo: nil)
    let send = limiter.beginCodeSend()
    limiter.endCodeSend(send, deliveredTo: "phone_a")

    #expect(limiter.isFirstRequest(for: "email_a"))
    #expect(limiter.lastCodeSentIdentifier == "phone_a")
  }

  private func publishesUpdate(when change: () -> Void, _ read: () -> Int) -> Bool {
    let didChange = OSAllocatedUnfairLock(initialState: false)
    _ = withObservationTracking(read) {
      didChange.withLock { $0 = true }
    }
    change()
    return didChange.withLock { $0 }
  }
}

#endif
