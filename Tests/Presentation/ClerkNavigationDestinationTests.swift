//
//  ClerkNavigationDestinationTests.swift
//

#if os(macOS)

import AppKit
import ClerkKit
@testable import ClerkKitUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized)
struct ClerkNavigationDestinationTests {
  @Test
  func pushedDestinationReadsTheContextSetAboveTheStack() {
    let context = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(
      PushingStack(probe: probe)
        .environment(\.clerkTheme.colors.primary, .red)
        .injecting(context)
    )
    defer { window.close() }

    runMainLoop { probe.reads != nil }

    #expect(probe.reads == context.expectedReads(themePrimary: .red))
  }

  @Test
  func presentedDestinationReadsTheContextSetAboveTheStack() {
    let context = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(
      PresentingStack(probe: probe)
        .environment(\.clerkTheme.colors.primary, .red)
        .injecting(context)
    )
    defer { window.close() }

    runMainLoop { probe.reads != nil }

    #expect(probe.reads == context.expectedReads(themePrimary: .red))
  }

  @Test
  func pushedDestinationReadsTheContextSetOnTheStackRoot() {
    let context = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(RootInjectingStack(context: context, probe: probe))
    defer { window.close() }

    runMainLoop { probe.reads != nil }

    #expect(probe.reads == context.expectedReads(themePrimary: ClerkTheme.default.colors.primary))
  }

  @Test
  func presentedDestinationReadsTheContextSetOnTheStackRoot() {
    let context = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(RootInjectingPresentingStack(context: context, probe: probe))
    defer { window.close() }

    runMainLoop { probe.reads != nil }

    #expect(probe.reads == context.expectedReads(themePrimary: ClerkTheme.default.colors.primary))
  }

  @Test
  func destinationOwnedContextOverridesTheCarriedContext() {
    let carried = InjectedContext()
    let owned = InjectedContext()
    let probe = ContextProbeLog()
    let window = hostOffscreen(
      PushingStack(probe: probe, destinationContext: owned)
        .injecting(carried)
    )
    defer { window.close() }

    runMainLoop { probe.reads != nil }

    #expect(probe.reads == owned.expectedReads(themePrimary: ClerkTheme.default.colors.primary))
  }

  @Test
  func stackWithOnlyClerkDoesNotRequireUnrelatedModels() {
    let clerk = Clerk()
    let probe = ContextProbeLog()
    let window = hostOffscreen(PushingStack(probe: probe).environment(clerk))
    defer { window.close() }

    runMainLoop { probe.reads != nil }

    #expect(probe.reads == ContextReads(clerk: ObjectIdentifier(clerk), themePrimary: ClerkTheme.default.colors.primary))
  }
}

private struct PushingStack: View {
  let probe: ContextProbeLog
  var destinationContext: InjectedContext?
  @State private var path = NavigationPath()

  var body: some View {
    NavigationStack(path: $path) {
      Color.clear
        .frame(width: 200, height: 200)
        .clerkNavigationDestination(for: Int.self) { _ in
          if let destinationContext {
            ContextProbe(log: probe).injecting(destinationContext)
          } else {
            ContextProbe(log: probe)
          }
        }
        .onAppear {
          if path.isEmpty { path.append(1) }
        }
    }
  }
}

private struct PresentingStack: View {
  let probe: ContextProbeLog
  @State private var isPresented = false

  var body: some View {
    NavigationStack {
      Color.clear
        .frame(width: 200, height: 200)
        .clerkNavigationDestination(isPresented: $isPresented) {
          ContextProbe(log: probe)
        }
        .onAppear { isPresented = true }
    }
  }
}

private struct RootInjectingStack: View {
  let context: InjectedContext
  let probe: ContextProbeLog
  @State private var path = NavigationPath()

  var body: some View {
    NavigationStack(path: $path) {
      Color.clear
        .frame(width: 200, height: 200)
        .clerkNavigationDestination(for: Int.self) { _ in
          ContextProbe(log: probe)
        }
        .injecting(context)
        .onAppear {
          if path.isEmpty { path.append(1) }
        }
    }
  }
}

private struct RootInjectingPresentingStack: View {
  let context: InjectedContext
  let probe: ContextProbeLog
  @State private var isPresented = false

  var body: some View {
    NavigationStack {
      Color.clear
        .frame(width: 200, height: 200)
        .clerkNavigationDestination(isPresented: $isPresented) {
          ContextProbe(log: probe)
        }
        .injecting(context)
        .onAppear { isPresented = true }
    }
  }
}

#endif
