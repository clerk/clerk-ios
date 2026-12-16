#if os(iOS) || os(macOS)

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
}

#endif
