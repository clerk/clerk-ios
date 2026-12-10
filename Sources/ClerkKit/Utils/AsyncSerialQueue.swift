//
//  AsyncSerialQueue.swift
//  Clerk
//

import Foundation

@MainActor
final class AsyncSerialQueue {
  private struct Waiter {
    let id: UUID
    let continuation: CheckedContinuation<Void, Error>
  }

  private var isRunning = false
  private var waiters: [Waiter] = []

  nonisolated init() {}

  func run<T>(_ operation: @MainActor () async throws -> T) async throws -> T {
    try await waitForTurn()
    defer { finishTurn() }
    try Task.checkCancellation()
    return try await operation()
  }

  private func waitForTurn() async throws {
    guard isRunning else {
      isRunning = true
      return
    }

    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        enqueue(Waiter(id: id, continuation: continuation))
      }
    } onCancel: { [weak self] in
      Task { @MainActor in
        self?.removeWaiter(id)
      }
    }
  }

  private func enqueue(_ waiter: Waiter) {
    if Task.isCancelled {
      waiter.continuation.resume(throwing: CancellationError())
    } else {
      waiters.append(waiter)
    }
  }

  private func finishTurn() {
    guard !waiters.isEmpty else {
      isRunning = false
      return
    }
    waiters.removeFirst().continuation.resume()
  }

  private func removeWaiter(_ id: UUID) {
    guard let index = waiters.firstIndex(where: { $0.id == id }) else {
      return
    }
    waiters.remove(at: index).continuation.resume(throwing: CancellationError())
  }
}
