#if os(iOS)

@testable import ClerkKitUI
import Testing

struct UserProfilePushedPagesTests {
  @Test
  func pushedPagesAreKnown() {
    var pages = UserProfilePushedPages<String>()
    pages.push("billing")
    pages.push("invoices")
    pages.pathCountChanged(to: 2)

    #expect(pages.knownPages == ["billing", "invoices"])
  }

  @Test
  func poppingDropsTheTopPages() {
    var pages = UserProfilePushedPages(["billing", "invoices", "invoice"])

    pages.pathCountChanged(to: 1)

    #expect(pages.knownPages == ["billing"])
  }

  @Test
  func aPageTheViewDidNotPushMakesThePagesUnknown() {
    var pages = UserProfilePushedPages(["billing"])

    pages.pathCountChanged(to: 2)

    #expect(pages.knownPages == nil)
  }

  @Test
  func poppingTheUnknownPageMakesThePagesKnownAgain() {
    var pages = UserProfilePushedPages(["billing"])
    pages.pathCountChanged(to: 2)

    pages.pathCountChanged(to: 1)

    #expect(pages.knownPages == ["billing"])
  }

  @Test
  func pagesPushedAboveAnUnknownPageStayUnknownUntilItIsPopped() {
    var pages = UserProfilePushedPages(["billing"])
    pages.pathCountChanged(to: 2)
    pages.push("invoices")
    pages.pathCountChanged(to: 3)

    pages.pathCountChanged(to: 2)
    #expect(pages.knownPages == nil)

    pages.pathCountChanged(to: 1)
    #expect(pages.knownPages == ["billing"])
  }

  @Test
  func pagesBelowAnUnknownPageStayReportable() {
    var pages = UserProfilePushedPages(["billing"])
    pages.pathCountChanged(to: 2)
    pages.push("invoices")
    pages.pathCountChanged(to: 3)

    #expect(pages.pagesBelowFirstUnknownPage == ["billing"])
  }

  @Test
  func enteringTheSplitMovesThePagesAboveTheSelectionToTheRightColumn() {
    let detail = UserProfileLayoutTransition.splitDetailPages(
      fromStack: ["billing", "invoices", "invoice"],
      selection: "billing"
    )

    #expect(detail == ["invoices", "invoice"])
  }

  @Test
  func enteringTheSplitWithUnknownPagesKeepsOnlyTheSelection() {
    let detail = UserProfileLayoutTransition.splitDetailPages(fromStack: nil, selection: "billing")

    #expect(detail.isEmpty)
  }

  @Test
  func enteringTheSplitFromAStackNotStartingAtTheSelectionKeepsOnlyTheSelection() {
    let detail = UserProfileLayoutTransition.splitDetailPages(
      fromStack: ["billing", "invoices"],
      selection: "security"
    )

    #expect(detail.isEmpty)
  }

  @Test
  func leavingTheSplitStacksTheSelectionUnderTheRightColumnsPages() {
    let stack = UserProfileLayoutTransition.stackPages(
      fromSplitDetail: ["invoices", "invoice"],
      selection: "billing"
    )

    #expect(stack == ["billing", "invoices", "invoice"])
  }

  @Test
  func leavingTheSplitWithUnknownPagesKeepsOnlyTheSelection() {
    let stack = UserProfileLayoutTransition.stackPages(fromSplitDetail: nil, selection: "billing")

    #expect(stack == ["billing"])
  }

  @Test
  func leavingTheSplitWithoutASelectionShowsTheList() {
    let stack = UserProfileLayoutTransition.stackPages(fromSplitDetail: ["invoices"], selection: String?.none)

    #expect(stack.isEmpty)
  }
}

#endif
