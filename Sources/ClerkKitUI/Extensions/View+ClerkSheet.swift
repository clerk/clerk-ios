//
//  View+ClerkSheet.swift
//  Clerk
//

#if os(iOS) || os(macOS)

import SwiftUI

private struct ClerkSheetModifier<SheetContent: View>: ViewModifier {
  @Binding var isPresented: Bool
  let onDismiss: (() -> Void)?
  let sheetContent: () -> SheetContent
  private var context = ClerkUIContext()

  init(isPresented: Binding<Bool>, onDismiss: (() -> Void)?, sheetContent: @escaping () -> SheetContent) {
    _isPresented = isPresented
    self.onDismiss = onDismiss
    self.sheetContent = sheetContent
  }

  func body(content: Content) -> some View {
    content.sheet(isPresented: $isPresented, onDismiss: onDismiss) {
      context.carry(into: sheetContent())
        .environment(\.presentedSheetDismiss, nil)
        .environment(\.securedByClerkFooterIsHidden, false)
    }
  }
}

private struct ClerkItemSheetModifier<Item: Identifiable, SheetContent: View>: ViewModifier {
  @Binding var item: Item?
  let onDismiss: (() -> Void)?
  let sheetContent: (Item) -> SheetContent
  private var context = ClerkUIContext()

  init(item: Binding<Item?>, onDismiss: (() -> Void)?, sheetContent: @escaping (Item) -> SheetContent) {
    _item = item
    self.onDismiss = onDismiss
    self.sheetContent = sheetContent
  }

  func body(content: Content) -> some View {
    content.sheet(item: $item, onDismiss: onDismiss) { item in
      context.carry(into: sheetContent(item))
        .environment(\.presentedSheetDismiss, nil)
        .environment(\.securedByClerkFooterIsHidden, false)
    }
  }
}

extension View {
  func clerkSheet(
    isPresented: Binding<Bool>,
    onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping () -> some View
  ) -> some View {
    modifier(ClerkSheetModifier(isPresented: isPresented, onDismiss: onDismiss, sheetContent: content))
  }

  func clerkSheet<Item: Identifiable>(
    item: Binding<Item?>,
    onDismiss: (() -> Void)? = nil,
    @ViewBuilder content: @escaping (Item) -> some View
  ) -> some View {
    modifier(ClerkItemSheetModifier(item: item, onDismiss: onDismiss, sheetContent: content))
  }
}

#endif
