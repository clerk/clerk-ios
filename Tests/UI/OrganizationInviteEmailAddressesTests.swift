#if os(iOS) || os(macOS)

@testable import ClerkKit
@testable import ClerkKitUI
import Testing

struct OrganizationInviteEmailAddressesTests {
  @Test
  func aValidDraftIsSubmittableBeforeItBecomesATag() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.draft = "ada@example.com"

    #expect(addresses.tags.isEmpty)
    #expect(addresses.submittable == ["ada@example.com"])
  }

  @Test(arguments: [",", ";", " ", "\n", "\t"])
  func aDelimiterTurnsValidAddressesIntoTagsAndKeepsInvalidFragments(delimiter: String) {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type(["ada@example.com", "not-an-email", "grace@example.com"].joined(separator: delimiter) + delimiter)

    #expect(addresses.tags == ["ada@example.com", "grace@example.com"])
    #expect(addresses.draft == "not-an-email ")
    #expect(addresses.submittable == ["ada@example.com", "grace@example.com"])
  }

  @Test
  func aRepeatedAddressIsDroppedAndNotSubmittedTwice() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@example.com, ")

    addresses.type("ada@example.com")

    #expect(addresses.submittable == ["ada@example.com"])

    addresses.type(" ")

    #expect(addresses.tags == ["ada@example.com"])
    #expect(addresses.draft.isEmpty)
  }

  @Test
  func committingTheDraftMakesItATagAndClearsTheDraft() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.draft = "  ada@example.com "

    addresses.commitDraft()

    #expect(addresses.tags == ["ada@example.com"])
    #expect(addresses.draft.isEmpty)
  }

  @Test
  func committingAnInvalidDraftLeavesItForTheUserToFix() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.draft = "ada@"

    addresses.commitDraft()

    #expect(addresses.tags.isEmpty)
    #expect(addresses.draft == "ada@")
    #expect(addresses.submittable.isEmpty)
  }

  @Test
  func removingATagRemovesItFromWhatIsSubmitted() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@example.com grace@example.com ")

    addresses.remove("ada@example.com")

    #expect(addresses.tags == ["grace@example.com"])
    #expect(addresses.submittable == ["grace@example.com"])
  }

  @Test
  func anInvalidFragmentStaysApartFromTheAddressTypedAfterIt() {
    var addresses = OrganizationInviteEmailAddresses()

    addresses.type("sales,ada@example.com")

    #expect(addresses.tags.isEmpty)
    #expect(addresses.draft == "sales ada@example.com")
    #expect(addresses.submittable == ["ada@example.com"])

    addresses.type(",")

    #expect(addresses.tags == ["ada@example.com"])
    #expect(addresses.draft == "sales ")
    #expect(addresses.submittable == ["ada@example.com"])
  }

  @Test
  func anAddressIsNotTaggedWhileItIsStillBeingTyped() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("sales, foo, ")

    for character in "ada@example.com" {
      addresses.type(String(character))
      #expect(addresses.tags.isEmpty)
    }

    #expect(addresses.draft == "sales foo ada@example.com")
    #expect(addresses.submittable == ["ada@example.com"])
  }

  @Test
  func committingTagsTheAddressAfterAnInvalidFragment() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("sales ada@example.com")

    addresses.commitDraft()

    #expect(addresses.tags == ["ada@example.com"])
    #expect(addresses.draft == "sales ")
  }

  @Test
  func pastingAddressesTagsEveryValidOne() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("sales,")

    addresses.paste("ada@example.com grace@example.com")

    #expect(addresses.tags == ["ada@example.com", "grace@example.com"])
    #expect(addresses.draft == "sales ")
  }

  @Test
  func insertingPartOfAnAddressAtOnceDoesNotFinishIt() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@")

    addresses.paste("example")

    #expect(addresses.tags.isEmpty)
    #expect(addresses.draft == "ada@example")
  }

  @Test
  func fixingAKeptFragmentInPlaceDoesNotTagItUntilItIsFinished() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("grace@example,")
    #expect(addresses.draft == "grace@example ")

    addresses.insert(".com", beforeLast: 1)

    #expect(addresses.tags.isEmpty)
    #expect(addresses.draft == "grace@example.com ")
    #expect(addresses.submittable == ["grace@example.com"])

    addresses.type(",")

    #expect(addresses.tags == ["grace@example.com"])
    #expect(addresses.draft.isEmpty)
  }

  @Test
  func aDomainKeyInsertedIntoAKeptFragmentDoesNotFinishIt() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("grace@example,")

    let oldDraft = addresses.draft
    addresses.draft.insert(contentsOf: ".com", at: addresses.draft.index(before: addresses.draft.endIndex))
    addresses.splitDraft(changedFrom: oldDraft)

    #expect(addresses.tags.isEmpty)
    #expect(addresses.draft == "grace@example.com ")
  }

  @Test
  func aDomainKeyInsertedAfterTypingDoesNotFinishTheAddress() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@example")

    addresses.paste(".com")

    #expect(addresses.tags.isEmpty)
    #expect(addresses.draft == "ada@example.com")
  }

  @Test
  func pastingOneAddressIntoAnEmptyFieldTagsIt() {
    var addresses = OrganizationInviteEmailAddresses()

    addresses.paste("ada@example.com")

    #expect(addresses.tags == ["ada@example.com"])
    #expect(addresses.draft.isEmpty)
  }

  @Test
  func pastingOverAFragmentTagsTheAddressesSoALaterPasteCannotJoinThem() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("typo,")

    let oldDraft = addresses.draft
    addresses.draft = "ada@example.com,bob@example.com"
    addresses.splitDraft(changedFrom: oldDraft)
    addresses.paste("grace@example.com")

    #expect(addresses.tags == ["ada@example.com", "bob@example.com", "grace@example.com"])
    #expect(addresses.submittable == ["ada@example.com", "bob@example.com", "grace@example.com"])
  }

  @Test
  func pastingEarlierInTheFieldDoesNotFinishTheAddressBeingTyped() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("bob@longcompany ada@example.co")

    let oldDraft = addresses.draft
    addresses.draft = addresses.draft.replacingOccurrences(of: "longcompany ", with: "example.com, ")
    addresses.splitDraft(changedFrom: oldDraft)
    addresses.type("m")

    #expect(addresses.tags == ["bob@example.com"])
    #expect(addresses.draft == "ada@example.com")
    #expect(addresses.submittable == ["bob@example.com", "ada@example.com"])
  }

  @Test
  func pastingOverTextWithTheSameLastLetterFinishesTheLastAddress() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("team")

    let oldDraft = addresses.draft
    addresses.draft = "ada@example.com,bob@example.com"
    addresses.splitDraft(changedFrom: oldDraft)
    addresses.paste("cy@example.com")

    #expect(addresses.tags == ["ada@example.com", "bob@example.com", "cy@example.com"])
    #expect(addresses.draft.isEmpty)
  }

  @Test
  func pastingAnAddressRightAfterAnUntaggedAddressKeepsThemApart() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.paste("team typo")
    var oldDraft = addresses.draft
    addresses.draft = "team ada@example.com"
    addresses.splitDraft(changedFrom: oldDraft)
    oldDraft = addresses.draft
    addresses.draft = "ada@example.com"
    addresses.splitDraft(changedFrom: oldDraft)

    addresses.paste("grace@example.com")

    #expect(addresses.tags == ["ada@example.com", "grace@example.com"])
    #expect(addresses.draft.isEmpty)
  }

  @Test
  func aDomainPastedOntoAnAddressStillCompletesIt() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@example.co")

    addresses.paste(".uk")

    #expect(addresses.tags.isEmpty)
    #expect(addresses.draft == "ada@example.co.uk")
  }

  @Test
  func pastingAnAddressBeforeTheAddressBeingTypedDoesNotFinishIt() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@example.co")

    let oldDraft = addresses.draft
    addresses.draft = "bob@example.com, " + addresses.draft
    addresses.splitDraft(changedFrom: oldDraft)
    addresses.type("m")

    #expect(addresses.tags == ["bob@example.com"])
    #expect(addresses.draft == "ada@example.com")
  }

  @Test
  func aPastedDuplicateIsNotSentAfterItsTagIsRemoved() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.paste("ada@example.com, bob@example.com, ada@example.com, typo")

    addresses.remove("ada@example.com")

    #expect(addresses.tags == ["bob@example.com"])
    #expect(addresses.draft == "typo")
    #expect(addresses.submittable == ["bob@example.com"])
  }

  @Test
  func committingADuplicateClearsIt() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@example.com,ada@example.com")

    addresses.commitDraft()

    #expect(addresses.tags == ["ada@example.com"])
    #expect(addresses.draft.isEmpty)
  }

  @Test
  func pastingAddressesOneAtATimeAfterAFragmentTagsEach() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("sales,")

    addresses.paste("ada@example.com")
    addresses.paste("grace@example.com")

    #expect(addresses.tags == ["ada@example.com", "grace@example.com"])
    #expect(addresses.draft == "sales ")
    #expect(addresses.submittable == ["ada@example.com", "grace@example.com"])
  }

  @Test
  func anAccessChangeKeepsTheAddresses() {
    var addresses = typedAddresses()

    addresses.clear(
      ifMembershipChangedFrom: scope(org: "org_a", access: [.manageMemberships]),
      to: scope(org: "org_a", access: [.manageMemberships, .manageMembershipRequests])
    )

    #expect(addresses.submittable == ["ada@example.com", "grace@example.com"])
  }

  @Test(arguments: [
    (from: "org_a", user: "user_a", to: "org_b", toUser: "user_a"),
    (from: "org_a", user: "user_a", to: "org_a", toUser: "user_b"),
  ])
  func aMembershipChangeClearsTheAddresses(change: (from: String, user: String, to: String, toUser: String)) {
    var addresses = typedAddresses()

    addresses.clear(ifMembershipChangedFrom: scope(org: change.from, user: change.user), to: scope(org: change.to, user: change.toUser))

    #expect(addresses == OrganizationInviteEmailAddresses())
  }

  @Test
  func leavingTheOrganizationClearsTheAddressesBeforeTheNextOne() {
    var addresses = typedAddresses()

    addresses.clear(ifMembershipChangedFrom: scope(org: "org_a"), to: nil)
    #expect(addresses == OrganizationInviteEmailAddresses())

    addresses.draft = "lee@example.com"
    addresses.clear(ifMembershipChangedFrom: nil, to: scope(org: "org_b"))

    #expect(addresses == OrganizationInviteEmailAddresses())
  }

  private func typedAddresses() -> OrganizationInviteEmailAddresses {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.type("ada@example.com,grace@example.com")
    return addresses
  }

  private func scope(org: String, user: String = "user_a", access: OrganizationAccess = [.manageMemberships]) -> OrganizationScope {
    var organization = Organization.mock
    organization.id = org
    return OrganizationScope(userID: user, organization: organization, access: access)
  }
}

extension OrganizationInviteEmailAddresses {
  fileprivate mutating func type(_ text: String) {
    for character in text {
      let oldDraft = draft
      draft.append(character)
      splitDraft(changedFrom: oldDraft)
    }
  }

  fileprivate mutating func insert(_ text: String, beforeLast offset: Int) {
    for character in text {
      let oldDraft = draft
      draft.insert(character, at: draft.index(draft.endIndex, offsetBy: -offset))
      splitDraft(changedFrom: oldDraft)
    }
  }

  fileprivate mutating func paste(_ text: String) {
    let oldDraft = draft
    draft += text
    splitDraft(changedFrom: oldDraft)
  }
}

#endif
