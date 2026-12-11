//
//  View+SubmitsOnReturn.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import SwiftUI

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

extension View {
  func submitsOnReturn(_ label: SubmitLabel = .continue) -> some View {
    modifier(SubmitsOnReturn(label: label))
  }
}

#endif
