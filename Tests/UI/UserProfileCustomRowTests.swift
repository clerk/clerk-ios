#if os(iOS)

@testable import ClerkKitUI
import SwiftUI
import Testing

@MainActor
struct UserProfileCustomRowTests {
  @Test
  func routeRowsOpenTheirRoute() {
    let row = UserProfileCustomRow(route: "billing", title: "Billing", icon: .system(name: "creditcard"))

    #expect(row.route == "billing")
  }

  @Test
  func actionRowsRunTheirActionAndHaveNoRoute() async {
    var runCount = 0
    let row = UserProfileCustomRow<String>(title: "Docs", icon: .system(name: "book")) {
      runCount += 1
    }

    #expect(row.route == nil)
    guard case .action(let action) = row.target else {
      Issue.record("Expected an action row")
      return
    }
    await action()
    #expect(runCount == 1)
  }

  @Test
  func actionRowsKeepTheirPlacement() {
    let row = UserProfileCustomRow<Never>(
      title: "Help",
      icon: .system(name: "questionmark.circle"),
      placement: .before(.signOut)
    ) {}

    guard case .before(let anchor) = row.placement else {
      Issue.record("Expected the row to be placed before an anchor")
      return
    }
    #expect(anchor == .signOut)
  }

  @Test
  func actionRowsKeepTheirActionAndPlacementUnderANewRouteType() async {
    var runCount = 0
    let row = UserProfileCustomRow<Never>(
      title: "Help",
      icon: .system(name: "questionmark.circle"),
      placement: .before(.signOut)
    ) {
      runCount += 1
    }

    let converted = row.actionRow(for: String.self)

    guard case .action(let action) = converted?.target else {
      Issue.record("Expected the converted row to run an action")
      return
    }
    await action()
    #expect(runCount == 1)
    guard case .before(let anchor) = converted?.placement else {
      Issue.record("Expected the converted row to keep its placement")
      return
    }
    #expect(anchor == .signOut)
  }

  @Test
  func routeRowsDoNotConvertToANewRouteType() {
    let row = UserProfileCustomRow(route: "billing", title: "Billing", icon: .system(name: "creditcard"))

    #expect(row.actionRow(for: Int.self) == nil)
  }
}

#endif
