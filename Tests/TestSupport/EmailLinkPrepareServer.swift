@testable import ClerkKit
import Foundation

/// Answers email link prepares like a server that keeps the challenge of the last prepare it finishes.
/// The first prepare is held until the test releases it, so a later prepare can overtake it.
@MainActor
final class EmailLinkPrepareServer {
  private let gate = ResponseGate()
  private(set) var receivedChallenges: [String] = []
  private(set) var keptChallenge: String?

  func prepare(_ body: JSON?) async {
    let challenge = body?["code_challenge"]?.stringValue ?? ""
    receivedChallenges.append(challenge)
    if receivedChallenges.count == 1 {
      await gate.wait("first")
    }
    keptChallenge = challenge
  }

  func releaseFirstPrepare() {
    gate.open("first")
  }

  /// Starts `second` while the prepare `first` sent is held, then lets both finish.
  func overlap(
    _ first: @escaping @MainActor () async throws -> Void,
    with second: @escaping @MainActor () async throws -> Void
  ) async throws {
    let firstSend = Task { try await first() }
    guard await waitForPrepares(1) else {
      firstSend.cancel()
      throw ClerkClientError(message: "Timed out waiting for the first email link prepare.")
    }
    let secondSend = Task { try await second() }
    await waitForPrepares(2, timeout: .milliseconds(200))
    releaseFirstPrepare()
    try await firstSend.value
    try await secondSend.value
  }

  @discardableResult
  func waitForPrepares(_ count: Int, timeout: Duration = .seconds(1)) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while receivedChallenges.count < count, ContinuousClock.now < deadline {
      try? await Task.sleep(for: .milliseconds(5))
    }
    return receivedChallenges.count >= count
  }
}
