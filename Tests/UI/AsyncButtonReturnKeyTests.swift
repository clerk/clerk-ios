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
  func returnRunsTheMarkedButtonOnly(isSecure: Bool) async throws {
    let model = FormModel(text: "secret")
    let host = try await ReturnKeyHost(Form(model: model, isSecure: isSecure), isSecure: isSecure)
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == 1)
    #expect(model.unmarkedRuns == 0)
  }

  @Test(arguments: [false, true])
  func returnDoesNothingWhileTheButtonIsDisabled(isSecure: Bool) async throws {
    let model = FormModel(text: "")
    let host = try await ReturnKeyHost(Form(model: model, isSecure: isSecure), isSecure: isSecure)
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == 0)
  }

  @Test(arguments: ["secret", ""])
  func returnRunsAMarkedPlainButtonOnlyWhileItIsEnabled(text: String) async throws {
    let model = FormModel(text: text)
    let host = try await ReturnKeyHost(PlainButtonForm(model: model), isSecure: false)
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == (text.isEmpty ? 0 : 1))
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

  @Test
  func returnInAScopedFieldMovesFocusAndReturnInTheLastFieldRunsTheButton() async throws {
    let model = FormModel(text: "secret")
    let host = try await ReturnKeyHost(TwoFieldForm(model: model), isSecure: false)
    defer { host.close() }

    try await pressReturn(in: host, fieldAt: 0)
    #expect(model.focusedField == .second)
    #expect(model.runs == 0)

    try await pressReturn(in: host, fieldAt: 1)
    #expect(model.runs == 1)
  }

  @Test
  func returnInAFieldWithNoNextFieldRunsTheButton() async throws {
    let model = FormModel(text: "secret", showsSecondField: false)
    let host = try await ReturnKeyHost(TwoFieldForm(model: model), isSecure: false)
    defer { host.close() }

    try await pressReturn(in: host, fieldAt: 0)

    #expect(model.runs == 1)
  }

  @Test
  func returnInTheFormDoesNotReachAnOuterSubmitHandler() async throws {
    let model = FormModel(text: "secret")
    let host = try await ReturnKeyHost(
      Form(model: model, isSecure: false).onSubmit { model.outerSubmissions += 1 },
      isSecure: false
    )
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == 1)
    #expect(model.outerSubmissions == 0)
  }

  private func pressReturn(in host: ReturnKeyHost, fieldAt index: Int = 0) async throws {
    try host.pressReturnInTextField(at: index)
    try await host.settle()
  }

  enum FormField {
    case first
    case second
  }

  @MainActor
  @Observable
  final class FormModel {
    var text: String
    var secondText = "secret"
    var runs = 0
    var unmarkedRuns = 0
    var outerSubmissions = 0
    var focusedField: FormField?
    let showsSecondField: Bool
    let holdsFirstRun: Bool
    private var heldFirstRun: CheckedContinuation<Void, Never>?

    init(text: String, showsSecondField: Bool = true, holdsFirstRun: Bool = false) {
      self.text = text
      self.showsSecondField = showsSecondField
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

    var body: some View {
      VStack {
        ClerkTextField("Password", text: $model.text, isSecure: isSecure)

        AsyncButton {
          await model.run()
        } label: { _ in
          Text(verbatim: "Continue")
        }
        .runsOnReturn()
        .disabled(model.text.isEmpty)

        AsyncButton {
          model.unmarkedRuns += 1
        } label: { _ in
          Text(verbatim: "Other")
        }
      }
      .submitsOnReturn()
    }
  }

  private struct PlainButtonForm: View {
    @Bindable var model: FormModel

    var body: some View {
      VStack {
        ClerkTextField("Password", text: $model.text)

        Button("Next") { model.runs += 1 }
          .runsOnReturn { model.runs += 1 }
          .disabled(model.text.isEmpty)
      }
      .submitsOnReturn(.next)
    }
  }

  private struct TwoFieldForm: View {
    @Bindable var model: FormModel
    @FocusState private var focusedField: FormField?

    var body: some View {
      VStack {
        ClerkTextField("New password", text: $model.text)
          .focused($focusedField, equals: .first)
          .returnMovesFocus($focusedField, to: model.showsSecondField ? .second : nil)

        if model.showsSecondField {
          ClerkTextField("Confirm password", text: $model.secondText)
            .focused($focusedField, equals: .second)
        }

        AsyncButton {
          await model.run()
        } label: { _ in
          Text(verbatim: "Reset password")
        }
        .runsOnReturn()
      }
      .submitsOnReturn(.done)
      .onChange(of: focusedField) { model.focusedField = $1 }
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

  func pressReturnInTextField(at index: Int) throws {
    let contentView = try #require(window.contentView)
    let fields = Self.textFields(in: contentView).filter { field in
      field.isEditable && (field is NSSecureTextField) == isSecure
    }
    try #require(fields.indices.contains(index))
    let textField = fields[index]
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
