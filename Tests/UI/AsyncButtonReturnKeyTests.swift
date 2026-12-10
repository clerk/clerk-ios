// The iOS package tests run without a host app, so UIKit can't deliver Return
// to a SwiftUI text field there. iOS is covered by the device evidence instead.
#if os(macOS)

import AppKit
@testable import ClerkKitUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized)
struct AsyncButtonReturnKeyTests {
  @Test(arguments: [false, true])
  func returnRunsTheButtonAction(isSecure: Bool) async throws {
    let model = FormModel(text: "secret")
    let host = try await ReturnKeyHost(Form(model: model, isSecure: isSecure), isSecure: isSecure)
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == 1)
  }

  @Test(arguments: [false, true])
  func returnDoesNothingWhileTheButtonIsDisabled(isSecure: Bool) async throws {
    let model = FormModel(text: "")
    let host = try await ReturnKeyHost(Form(model: model, isSecure: isSecure), isSecure: isSecure)
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == 0)
  }

  @Test
  func returnDoesNotRunTheActionAgainWhileItIsRunning() async throws {
    let model = FormModel(text: "secret", holdsFirstRun: true)
    let host = try await ReturnKeyHost(Form(model: model, isSecure: false), isSecure: false)
    defer { host.close() }

    try await pressReturn(in: host)
    try await pressReturn(in: host)
    #expect(model.runs == 1)

    model.finishFirstRun()
    try await host.settle()
    try await pressReturn(in: host)

    #expect(model.runs == 2)
  }

  private func pressReturn(in host: ReturnKeyHost) async throws {
    try host.pressReturnInTextField()
    try await host.settle()
  }

  @MainActor
  @Observable
  final class FormModel {
    var text: String
    var runs = 0
    let holdsFirstRun: Bool
    private var heldFirstRun: CheckedContinuation<Void, Never>?

    init(text: String, holdsFirstRun: Bool = false) {
      self.text = text
      self.holdsFirstRun = holdsFirstRun
    }

    func run() async {
      runs += 1
      guard holdsFirstRun, runs == 1 else { return }
      await withCheckedContinuation { heldFirstRun = $0 }
    }

    func finishFirstRun() {
      heldFirstRun?.resume()
      heldFirstRun = nil
    }
  }

  private struct Form: View {
    @Bindable var model: FormModel
    let isSecure: Bool
    @State private var returnKeySubmits = 0

    var body: some View {
      VStack {
        ClerkTextField("Password", text: $model.text, isSecure: isSecure)
          .onSubmit { returnKeySubmits += 1 }

        AsyncButton {
          await model.run()
        } label: { _ in
          Text(verbatim: "Continue")
        }
        .runs(onChangeOf: returnKeySubmits)
        .disabled(model.text.isEmpty)
      }
    }
  }
}

@MainActor
private final class ReturnKeyHost {
  private let isSecure: Bool
  private let window = NSWindow(
    contentRect: CGRect(x: 0, y: 0, width: 390, height: 844),
    styleMask: [.titled],
    backing: .buffered,
    defer: false
  )

  init(_ view: some View, isSecure: Bool) async throws {
    self.isSecure = isSecure
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    window.makeKeyAndOrderFront(nil)
    try await settle()
  }

  func pressReturnInTextField() throws {
    let contentView = try #require(window.contentView)
    let textField = try #require(Self.textFields(in: contentView).first { field in
      field.isEditable && (field is NSSecureTextField) == isSecure
    })
    #expect(window.makeFirstResponder(textField))
    let fieldEditor = try #require(textField.currentEditor())
    fieldEditor.insertNewline(nil)
  }

  func settle() async throws {
    for _ in 0 ..< 10 {
      try await Task.sleep(for: .milliseconds(50))
      window.contentView?.layoutSubtreeIfNeeded()
    }
  }

  func close() {
    window.close()
  }

  private static func textFields(in view: NSView) -> [NSTextField] {
    view.subviews.flatMap { subview in
      (subview as? NSTextField).map { [$0] } ?? textFields(in: subview)
    }
  }
}

#endif
