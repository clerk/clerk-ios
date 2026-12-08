//
//  View+ClerkNavigationDestination.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import SwiftUI

private struct ClerkNavigationDestinationModifier<Data: Hashable, Destination: View>: ViewModifier {
  let destination: (Data) -> Destination
  private var context = ClerkUIContext()

  init(destination: @escaping (Data) -> Destination) {
    self.destination = destination
  }

  func body(content: Content) -> some View {
    let carried = context.resolved
    content.navigationDestination(for: Data.self) { value in
      carried.carry(into: destination(value))
    }
  }
}

private struct ClerkPresentedDestinationModifier<Destination: View>: ViewModifier {
  @Binding var isPresented: Bool
  let destination: Destination
  private var context = ClerkUIContext()

  init(isPresented: Binding<Bool>, destination: Destination) {
    _isPresented = isPresented
    self.destination = destination
  }

  func body(content: Content) -> some View {
    let carried = context.resolved
    content.navigationDestination(isPresented: $isPresented) {
      carried.carry(into: destination)
    }
  }
}

extension View {
  func clerkNavigationDestination<Data: Hashable>(
    for _: Data.Type,
    @ViewBuilder destination: @escaping (Data) -> some View
  ) -> some View {
    modifier(ClerkNavigationDestinationModifier(destination: destination))
  }

  func clerkNavigationDestination(
    isPresented: Binding<Bool>,
    @ViewBuilder destination: () -> some View
  ) -> some View {
    modifier(ClerkPresentedDestinationModifier(isPresented: isPresented, destination: destination()))
  }
}

#endif
