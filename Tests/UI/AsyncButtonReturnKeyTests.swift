#if os(iOS) || os(macOS)

@testable import ClerkKitUI
import SwiftUI
import Testing
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@MainActor
@Suite(.serialized)
struct AsyncButtonReturnKeyTests {
  @Test
  func returnRunsTheButtonAction() async throws {
    let model = FormModel(text: "secret")
    let host = try await ReturnKeyHost(Form(model: model))
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == 1)
  }

  @Test
  func returnDoesNothingWhileTheButtonIsDisabled() async throws {
    let model = FormModel(text: "")
    let host = try await ReturnKeyHost(Form(model: model))
    defer { host.close() }

    try await pressReturn(in: host)

    #expect(model.runs == 0)
  }

  @Test
  func returnDoesNotRunTheActionAgainWhileItIsRunning() async throws {
    let model = FormModel(text: "secret", holdsAction: true)
    let host = try await ReturnKeyHost(Form(model: model))
    defer { host.close() }

    try await pressReturn(in: host)
    try await pressReturn(in: host)
    #expect(model.runs == 1)

    model.finishAction()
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
    let holdsAction: Bool
    private var pendingAction: CheckedContinuation<Void, Never>?

    init(text: String, holdsAction: Bool = false) {
      self.text = text
      self.holdsAction = holdsAction
    }

    func run() async {
      runs += 1
      guard holdsAction else { return }
      await withCheckedContinuation { pendingAction = $0 }
    }

    func finishAction() {
      pendingAction?.resume()
      pendingAction = nil
    }
  }

  private struct Form: View {
    @Bindable var model: FormModel
    @State private var returnKeySubmits = 0

    var body: some View {
      VStack {
        ClerkTextField("Password", text: $model.text)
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
  #if os(iOS)
  private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
  private let controller: UIHostingController<AnyView>

  init(_ view: some View) async throws {
    controller = UIHostingController(rootView: AnyView(view))
    window.rootViewController = controller
    window.makeKeyAndVisible()
    try await settle()
  }

  func pressReturnInTextField() throws {
    let textField = try #require(Self.textFields(in: controller.view).first)
    _ = textField.delegate?.textFieldShouldReturn?(textField)
  }

  func settle() async throws {
    for _ in 0 ..< 10 {
      try await Task.sleep(for: .milliseconds(50))
      controller.view.layoutIfNeeded()
    }
  }

  func close() {
    window.isHidden = true
  }

  private static func textFields(in view: UIView) -> [UITextField] {
    view.subviews.flatMap { subview in
      (subview as? UITextField).map { [$0] } ?? textFields(in: subview)
    }
  }
  #else
  private let window = NSWindow(
    contentRect: CGRect(x: 0, y: 0, width: 390, height: 844),
    styleMask: [.titled],
    backing: .buffered,
    defer: false
  )

  init(_ view: some View) async throws {
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    window.makeKeyAndOrderFront(nil)
    try await settle()
  }

  func pressReturnInTextField() throws {
    let contentView = try #require(window.contentView)
    let textField = try #require(Self.textFields(in: contentView).first { $0.isEditable })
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
  #endif
}

#endif
