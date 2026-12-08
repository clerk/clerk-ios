//
//  ClerkSheetTests.swift
//

#if os(macOS)

import AppKit
import ClerkKit
@testable import ClerkKitUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized)
struct ClerkSheetTests {
  @Test
  func sheetContentReadsTheClerkContextAndTheme() {
    let context = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(
      SheetPresenter(probe: probe)
        .environment(\.clerkTheme.colors.primary, .red)
        .injecting(context)
    )
    defer { window.close() }

    runMainLoop { probe.reads != nil && !window.sheets.isEmpty }

    #expect(window.sheets.count == 1)
    #expect(probe.reads == context.expectedReads(themePrimary: .red))
  }

  @Test
  func carriedContextReachesContentHostedOutsideThePresenter() throws {
    let context = InjectedContext()
    let carriedProbe = ContextProbeLog()
    let carried = CarriedContentSlot()
    let presenterWindow = hostOffscreen(
      ContextCarrier(slot: carried, probe: carriedProbe)
        .injecting(context)
    )
    defer { presenterWindow.close() }
    runMainLoop { carried.view != nil }
    let carriedView = try #require(carried.view)

    let uncarriedProbe = ContextProbeLog()
    let uncarriedWindow = hostOffscreen(ContextProbe(log: uncarriedProbe))
    defer { uncarriedWindow.close() }
    runMainLoop { uncarriedProbe.reads != nil }
    #expect(uncarriedProbe.reads == ContextReads.empty)

    let carriedWindow = hostOffscreen(carriedView)
    defer { carriedWindow.close() }
    runMainLoop { carriedProbe.reads != nil }
    #expect(carriedProbe.reads == context.expectedReads(themePrimary: ClerkTheme.default.colors.primary))
  }

  @Test
  func itemSheetFromPushedDestinationReadsTheClerkContextAndTheme() {
    let context = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(PushedSheetPresenter(context: context, probe: probe))
    defer { window.close() }

    runMainLoop { probe.reads != nil && !window.sheets.isEmpty }

    #expect(window.sheets.count == 1)
    #expect(probe.reads == context.expectedReads(themePrimary: .red))
  }

  @Test
  func sheetOwnedContextOverridesAbsentPresenterContext() {
    let context = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(SheetOwnedContextPresenter(context: context, probe: probe))
    defer { window.close() }

    runMainLoop { probe.reads != nil && !window.sheets.isEmpty }

    #expect(window.sheets.count == 1)
    #expect(probe.reads == context.expectedReads(themePrimary: ClerkTheme.default.colors.primary))
  }

  @Test
  func presenterWithOnlyClerkDoesNotRequireUnrelatedModels() {
    let clerk = Clerk()
    let probe = ContextProbeLog()
    let window = hostOffscreen(SheetPresenter(probe: probe).environment(clerk))
    defer { window.close() }

    runMainLoop { probe.reads != nil && !window.sheets.isEmpty }

    #expect(window.sheets.count == 1)
    #expect(probe.reads == ContextReads(clerk: ObjectIdentifier(clerk), themePrimary: ClerkTheme.default.colors.primary))
  }

  @Test
  func sheetShowsTheFooterWhenItsPresenterHidesIt() {
    let log = FooterVisibilityLog()
    let window = hostOffscreen(FooterHidingSheetPresenter(log: log))
    defer { window.close() }

    runMainLoop { log.isHidden != nil && !window.sheets.isEmpty }

    #expect(window.sheets.count == 1)
    #expect(log.isHidden == false)
  }
}

private struct SheetPresenter: View {
  let probe: ContextProbeLog
  @State private var isPresented = false

  var body: some View {
    Color.clear
      .frame(width: 200, height: 200)
      .clerkSheet(isPresented: $isPresented) {
        ContextProbe(log: probe)
      }
      .onAppear { isPresented = true }
  }
}

private struct PushedSheetPresenter: View {
  let context: InjectedContext
  let probe: ContextProbeLog
  @State private var path = NavigationPath()

  var body: some View {
    NavigationStack(path: $path) {
      Color.clear
        .frame(width: 200, height: 200)
        .navigationDestination(for: Int.self) { _ in
          ItemSheetPresenter(probe: probe)
            .injecting(context)
        }
        .onAppear {
          if path.isEmpty { path.append(1) }
        }
    }
    .environment(\.clerkTheme.colors.primary, .red)
  }
}

private struct ItemSheetPresenter: View {
  struct Item: Identifiable {
    let id = 1
  }

  let probe: ContextProbeLog
  @State private var item: Item?

  var body: some View {
    Color.clear
      .frame(width: 200, height: 200)
      .clerkSheet(item: $item) { _ in
        ContextProbe(log: probe)
      }
      .onAppear { item = Item() }
  }
}

private struct SheetOwnedContextPresenter: View {
  let context: InjectedContext
  let probe: ContextProbeLog
  @State private var isPresented = false

  var body: some View {
    Color.clear
      .frame(width: 200, height: 200)
      .clerkSheet(isPresented: $isPresented) {
        ContextProbe(log: probe).injecting(context)
      }
      .onAppear { isPresented = true }
  }
}

@MainActor
private final class FooterVisibilityLog {
  var isHidden: Bool?
}

private struct FooterVisibilityProbe: View {
  let log: FooterVisibilityLog
  @Environment(\.securedByClerkFooterIsHidden) private var isHidden

  var body: some View {
    Color.clear
      .onAppear { log.isHidden = isHidden }
  }
}

private struct FooterHidingSheetPresenter: View {
  let log: FooterVisibilityLog
  @State private var isPresented = false

  var body: some View {
    Color.clear
      .frame(width: 200, height: 200)
      .clerkSheet(isPresented: $isPresented) {
        FooterVisibilityProbe(log: log)
      }
      .environment(\.securedByClerkFooterIsHidden, true)
      .onAppear { isPresented = true }
  }
}

@MainActor
private final class CarriedContentSlot {
  var view: AnyView?
}

private struct ContextCarrier: View {
  let slot: CarriedContentSlot
  let probe: ContextProbeLog
  private var context = ClerkUIContext()

  init(slot: CarriedContentSlot, probe: ContextProbeLog) {
    self.slot = slot
    self.probe = probe
  }

  var body: some View {
    Color.clear
      .frame(width: 200, height: 200)
      .onAppear {
        slot.view = AnyView(context.carry(into: ContextProbe(log: probe)))
      }
  }
}

#endif
