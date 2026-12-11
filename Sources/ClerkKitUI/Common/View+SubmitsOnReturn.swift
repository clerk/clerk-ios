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
  let label: SubmitLabel
  @State private var returnKeySubmissions = 0

  func body(content: Content) -> some View {
    content
      .submitLabel(label)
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
  func submitsOnReturn(_ label: SubmitLabel = .continue) -> some View {
    if returnKeySubmitsForms {
      modifier(SubmitsOnReturn(label: label))
    } else {
      self
    }
  }

  func returnMovesFocus<Field: Hashable>(_ focus: FocusState<Field?>.Binding, to nextField: Field?) -> some View {
    submitLabel(nextField == nil ? .done : .next)
      .onSubmit {
        if nextField != nil || !returnKeySubmitsForms {
          focus.wrappedValue = nextField
        }
      }
      .submitScope(nextField != nil || !returnKeySubmitsForms)
  }
}

#endif
