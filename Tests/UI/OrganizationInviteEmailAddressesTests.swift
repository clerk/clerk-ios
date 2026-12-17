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
    addresses.draft = ["ada@example.com", "not-an-email", "grace@example.com"].joined(separator: delimiter) + delimiter

    addresses.splitDraft()

    #expect(addresses.tags == ["ada@example.com", "grace@example.com"])
    #expect(addresses.draft == "not-an-email")
    #expect(addresses.submittable == ["ada@example.com", "grace@example.com"])
  }

  @Test
  func aRepeatedAddressStaysInTheDraftAndIsNotSubmittedTwice() {
    var addresses = OrganizationInviteEmailAddresses()
    addresses.draft = "ada@example.com, "
    addresses.splitDraft()

    addresses.draft = "ada@example.com"

    #expect(addresses.submittable == ["ada@example.com"])

    addresses.draft = "ada@example.com "
    addresses.splitDraft()

    #expect(addresses.tags == ["ada@example.com"])
    #expect(addresses.draft == "ada@example.com")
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
    addresses.draft = "ada@example.com grace@example.com "
    addresses.splitDraft()

    addresses.remove("ada@example.com")

    #expect(addresses.tags == ["grace@example.com"])
    #expect(addresses.submittable == ["grace@example.com"])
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
    addresses.draft = "ada@example.com,"
    addresses.splitDraft()
    addresses.draft = "grace@example.com"
    return addresses
  }

  private func scope(org: String, user: String = "user_a", access: OrganizationAccess = [.manageMemberships]) -> OrganizationScope {
    var organization = Organization.mock
    organization.id = org
    return OrganizationScope(userID: user, organization: organization, access: access)
  }
}

#endif
