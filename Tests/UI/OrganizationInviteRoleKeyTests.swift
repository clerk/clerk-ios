#if os(iOS) || os(macOS)

@testable import ClerkKitUI
import Testing

@MainActor
struct OrganizationInviteRoleKeyTests {
  @Test
  func theChosenRoleIsKeptWhileRolesReload() {
    let key = OrganizationInviteMembersView.roleKey(keeping: "org:admin", loadedKeys: nil, defaultKey: "org:member")

    #expect(key == "org:admin")
  }

  @Test
  func theChosenRoleIsKeptWhenTheReloadedRolesStillOfferIt() {
    let key = OrganizationInviteMembersView.roleKey(
      keeping: "org:admin",
      loadedKeys: ["org:admin", "org:member"],
      defaultKey: "org:member"
    )

    #expect(key == "org:admin")
  }

  @Test
  func theDefaultRoleIsChosenWhenTheChosenRoleIsNoLongerOffered() {
    let key = OrganizationInviteMembersView.roleKey(
      keeping: "org:billing",
      loadedKeys: ["org:admin", "org:member"],
      defaultKey: "org:member"
    )

    #expect(key == "org:member")
  }

  @Test
  func theDefaultRoleIsChosenWhenNoneIsChosenYet() {
    let key = OrganizationInviteMembersView.roleKey(keeping: "", loadedKeys: ["org:admin", "org:member"], defaultKey: "org:member")

    #expect(key == "org:member")
  }

  @Test
  func theOnlyRoleIsChosenWhenTheDefaultIsNotOffered() {
    let key = OrganizationInviteMembersView.roleKey(keeping: "", loadedKeys: ["org:viewer"], defaultKey: "org:member")

    #expect(key == "org:viewer")
  }

  @Test
  func noRoleIsChosenWhenSeveralAreOfferedWithoutTheDefault() {
    let key = OrganizationInviteMembersView.roleKey(keeping: "", loadedKeys: ["org:admin", "org:viewer"], defaultKey: nil)

    #expect(key.isEmpty)
  }
}

#endif
