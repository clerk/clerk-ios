//
//  AsyncSerialQueueTests.swift
//

@testable import ClerkKit
import Foundation
import Testing

@MainActor
@Suite(.serialized)
struct AsyncSerialQueueTests {
  @Test
  func runsOperationsOneAtATimeInOrder() async throws {
    let queue = AsyncSerialQueue()
    let firstGate = Gate()
    var events: [String] = []

    let first = Task { @MainActor in
      try await queue.run {
        events.append("first started")
        await firstGate.wait()
        events.append("first finished")
      }
    }
    await waitUntil { events == ["first started"] }

    let second = Task { @MainActor in
      try await queue.run { events.append("second") }
    }
    await Task.yield()
    #expect(events == ["first started"])

    firstGate.open()
    try await first.value
    try await second.value

    #expect(events == ["first started", "first finished", "second"])
  }

  @Test
  func aWaiterCancelledWhileQueuedThrowsAndTheNextOneStillRuns() async throws {
    let queue = AsyncSerialQueue()
    let firstGate = Gate()
    var events: [String] = []

    let first = Task { @MainActor in
      try await queue.run {
        events.append("first")
        await firstGate.wait()
      }
    }
    await waitUntil { events == ["first"] }

    let cancelled = Task { @MainActor in
      try await queue.run { events.append("cancelled ran") }
    }
    let third = Task { @MainActor in
      try await queue.run { events.append("third") }
    }
    await Task.yield()
    cancelled.cancel()

    let cancelledResult = await result(of: cancelled, unblockingOnTimeout: firstGate.open)
    #expect(throws: CancellationError.self) {
      try cancelledResult.get()
    }

    firstGate.open()
    try await first.value
    try await third.value

    #expect(events == ["first", "third"])
  }

  @Test
  func theQueueFreesUpAfterAnOperationThrows() async throws {
    let queue = AsyncSerialQueue()

    await #expect(throws: SampleError.self) {
      try await queue.run { throw SampleError() }
    }

    let value = try await queue.run { "next" }
    #expect(value == "next")
  }

  private struct SampleError: Error {}

  @MainActor
  private final class Gate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
      guard !isOpen else { return }
      await withCheckedContinuation { continuation = $0 }
    }

    func open() {
      isOpen = true
      continuation?.resume()
      continuation = nil
    }
  }

  private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0 ..< 200 where !condition() {
      await Task.yield()
    }
  }
}
