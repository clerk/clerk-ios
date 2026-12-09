import Foundation
import Testing

/// Waits for `task` to finish. If it hasn't within `timeout`, records an issue and calls
/// `unblock`, so a task stuck behind something the test holds fails the test instead of hanging it.
@MainActor
func result<Success: Sendable>(
  of task: Task<Success, any Error>,
  within timeout: Duration = .seconds(1),
  unblockingOnTimeout unblock: () -> Void,
  sourceLocation: SourceLocation = #_sourceLocation
) async -> Result<Success, any Error> {
  let finished = FinishedFlag()
  let watcher = Task { @MainActor in
    _ = await task.result
    finished.value = true
  }
  let deadline = ContinuousClock.now + timeout
  while !finished.value, ContinuousClock.now < deadline {
    try? await Task.sleep(for: .milliseconds(5))
  }
  if !finished.value {
    Issue.record("The task didn't finish within \(timeout).", sourceLocation: sourceLocation)
    unblock()
  }
  await watcher.value
  return await task.result
}

@MainActor
private final class FinishedFlag {
  var value = false
}
