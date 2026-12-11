//
//  View+SubmitsOnReturn.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import SwiftUI

#if os(macOS) || targetEnvironment(macCatalyst)
private let returnKeySubmitsForms = true
#else
private let returnKeySubmitsForms = false
#endif

extension EnvironmentValues {
  @Entry var returnKeySubmissions = 0
}

private struct SubmitsOnReturn: ViewModifier {
  @State private var returnKeySubmissions = 0

  func body(content: Content) -> some View {
    content
      .onSubmit { returnKeySubmissions += 1 }
      .submitScope()
      .environment(\.returnKeySubmissions, returnKeySubmissions)
  }
}

private struct RunsOnReturn: ViewModifier {
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.returnKeySubmissions) private var returnKeySubmissions
  let action: () -> Void

  func body(content: Content) -> some View {
    content
      .onChange(of: returnKeySubmissions) {
        if isEnabled { action() }
      }
  }
}

extension View {
  func runsOnReturn(perform action: @escaping () -> Void) -> some View {
    modifier(RunsOnReturn(action: action))
  }

  @ViewBuilder
  func submitsOnReturn() -> some View {
    if returnKeySubmitsForms {
      modifier(SubmitsOnReturn())
    } else {
      self
    }
  }

  @ViewBuilder
  func returnMovesFocus<Field: Hashable>(_ focus: FocusState<Field?>.Binding, to nextField: Field?) -> some View {
    if returnKeySubmitsForms {
      self
    } else {
      submitLabel(nextField == nil ? .return : .next)
        .onSubmit { focus.wrappedValue = nextField }
        .submitScope()
    }
  }
}

#endif
