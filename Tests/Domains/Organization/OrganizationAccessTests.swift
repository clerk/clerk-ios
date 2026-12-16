#if os(iOS) || os(macOS)

@testable import ClerkKit
@testable import ClerkKitUI
import Testing

struct OrganizationAccessTests {
  @Test(arguments: [
    (domainsEnabled: false, accessAndOnboardingEnabled: false, grantsRequests: false),
    (domainsEnabled: true, accessAndOnboardingEnabled: false, grantsRequests: true),
    (domainsEnabled: false, accessAndOnboardingEnabled: true, grantsRequests: true),
    (domainsEnabled: true, accessAndOnboardingEnabled: true, grantsRequests: true),
  ])
  func adminsManageRequestsWhenDomainsOrAccessAndOnboardingIsOn(
    domainsEnabled: Bool,
    accessAndOnboardingEnabled: Bool,
    grantsRequests: Bool
  ) {
    let access = OrganizationAccess(
      membership: membership(permissions: ["org:sys_memberships:manage"]),
      environment: environment(domainsEnabled: domainsEnabled, accessAndOnboardingEnabled: accessAndOnboardingEnabled)
    )

    #expect(access.contains(.manageMembershipRequests) == grantsRequests)
  }

  @Test
  func membersWhoCannotManageMembershipsNeverManageRequests() {
    let access = OrganizationAccess(
      membership: membership(permissions: ["org:sys_memberships:read"]),
      environment: environment(domainsEnabled: true, accessAndOnboardingEnabled: true)
    )

    #expect(!access.contains(.manageMembershipRequests))
  }

  private func membership(permissions: [String]) -> OrganizationMembership {
    var membership = OrganizationMembership.mockWithUserData
    membership.permissions = permissions
    return membership
  }

  private func environment(domainsEnabled: Bool, accessAndOnboardingEnabled: Bool) -> Clerk.Environment {
    var environment = Clerk.Environment.mock
    environment.organizationSettings.domains.enabled = domainsEnabled
    environment.organizationSettings.accessAndOnboardingEnabled = accessAndOnboardingEnabled
    return environment
  }
}

#endif
