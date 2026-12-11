# User button and profile

A signed-in user opens their profile from UserButton, sees their own account, and can sign out or delete the account.

## Sub-features

- `user-button` opens UserProfileView for the signed-in user from the home UserButton.
- `sections-and-back` opens Manage account and Security from the profile, and returns to the profile with back from each.
- `add-account` opens AuthView from the profile's `Add account` row while the first session stays signed in.
- `sign-out` ends the session from the home screen.
- `sign-out-profile` ends the session from the profile's `Sign out` row.
- `delete-account` deletes the account from the profile's Security screen.

## How to get to it (user POV)

- Tap the avatar UserButton on the home screen.
- In the profile, tap `Manage account` or `Security`, then tap the back button. When the profile shows its list beside the page, there's no back button; tap another row in the list instead.
- Tap `Sign out` on the home screen, or the `Sign out` row in the profile.
- Open the profile, tap `Security`, tap `Delete account`, type `DELETE`, and confirm.

## Driving it with verify

Preconditions:

- Each test seeds a `+clerk_test` user on the standard settings and signs in with a ticket on the home (`host.launch({ signedInAs })`). The launch lands when the home shows that user's email and user ID.

- **Profile.** Run `e2e-tests/bin/control-clerk-ios run user-button-and-profile/profile` for the five tests below, or `run user-button-and-profile` for those and the deletion test. The first test taps `clerk.userButton.profile`, expects `Edit profile` and `clerk.userProfile.currentUser.<userId>`, taps `clerk.userProfile.row.manageAccount`, and expects the user's email. Screenshots `user-button-profile` and `profile`.
- **Sections and back.** The second test seeds a user with a phone and opens the profile the same way. Screenshot `profile-before-sections`. It taps `clerk.userProfile.row.manageAccount` and expects the user's email, `PHONE NUMBERS`, the user's number as Clerk shows it, and `CONNECTED ACCOUNTS`. Screenshot `manage-account-sections`. It goes back with `host.back()` and expects `Edit profile`. It taps `clerk.userProfile.row.security`, expects `ACTIVE DEVICES`, goes back, and expects `Edit profile` with no `ACTIVE DEVICES`. Screenshot `profile-after-back`.
- **Add account.** The third test opens the profile the same way, taps `clerk.userProfile.row.addAccount`, and expects `clerk.auth.start.identifier` in the sheet. Screenshot `add-account`.
- **Sign out.** The fourth test taps `e2e.auth.signOut` and waits for the home to show `Signed out` with no user ID and no session ID, then expects `e2e.auth.signIn`. Screenshot `signed-out`.
- **Sign out from the profile.** The fifth test opens the profile, taps `clerk.userProfile.row.signOut`, and waits for the same signed-out home. The profile's sheet closes when the user is gone.
- **Delete account.** Run `e2e-tests/bin/control-clerk-ios run user-button-and-profile/delete-account`. The spec launches with `authMode: 'signIn'`, opens the profile, taps `clerk.userProfile.row.security`, scrolls to `clerk.userProfile.security.deleteAccount` and taps it, fills the first `clerk.userProfile.deleteAccount.confirmation` node with `DELETE`, and taps `clerk.userProfile.deleteAccount.confirm`. It waits for the home to show `Signed out`. It then opens the sign-in sheet, enters the deleted user's email, taps `clerk.auth.start.continue`, and expects `Couldn't find your account.`. Screenshot `account-deleted`.
- **Proof.** `specs/features/user-button-and-profile/profile.e2e.ts` and `delete-account.e2e.ts` pass. The video shows the home name the seeded user before each test opens the profile, and `Signed out` after each sign-out.

## States a spec cannot reach

| State | Where the app decides | What it takes |
| --- | --- | --- |
| The profile's list beside the selected page on a wide screen | `UserProfileView.swift`, `usesSplitLayout` | `UserProfileView` with the automatic layout and no `navigationPath`, given at least 700 points with a regular width: full screen on an iPad, an open iPhone Duo or a large iPhone in landscape, a page-sized sheet on a 13-inch iPad, or UserButton's sheet on a large iPhone in landscape. E2EHost opens the profile only from UserButton's sheet. CLI runs and remote sessions use an iPhone Air in portrait and the harness can't rotate it, so that sheet has a compact width and the profile keeps one stack. A run by hand (`e2e-tests/README.md`) takes any booted simulator in `CLERK_E2E_DEVICE`, so a large iPhone turned to landscape before the run can reach the split. |
| The error that the profile shows after its `Sign out` row fails, or the sheet closing without one | `UserProfileView.swift`, `signOut(sessionId:)`, and `Auth.swift`, `signOut(sessionId:)` and `signOutOnDevice` | A sign-out request that fails, which needs a network failure or a local patch that makes `SessionAPI.remove` or `SessionAPI.removeAll` throw. With one signed-in account the SDK then signs out on the device, so the sheet closes with no error. The error stays on the profile only when a session is still active after the failure, as with a second signed-in account, which specs cannot add. |

## Gotchas

- A new application has reverification on, and the Platform API has no setting for it. Clerk still accepts the deletion without another verification, however long after the sign-in, because FAPI doesn't ask native clients to reverify. To see the reverification sheet on deletion, follow the local patch note in `reverification.md`.
- `clerk.userProfile.deleteAccount.confirmation` is the confirmation field, which takes focus as the sheet opens. Find it with `.first()`, wait for it to be visible, and fill that locator.
- `Signed out` after a deletion looks the same as after a sign-out. The sign-in attempt with the deleted email is what shows that the account is gone. It needs `authMode: 'signIn'`, because the default mode would start a sign-up for an unknown email.
- Manage account shows the number as `+1 (201) 555‑01xx`, with a non-breaking hyphen (U+2011) before the last four digits. `asShownByClerk` in `specs/phone.ts` builds that text.
- The section headers of Manage account and Security, and `Edit profile`, have no identifier, so those checks use text.
- The Security screen lists the active devices with the public IP address of the machine that runs the simulator. No spec takes a screenshot while that list is on screen, and the video of a run shows it.
- On the single stack, Manage account and Security open inside the profile's sheet, under a navigation bar with a `Back` button. `host.back()` taps it and returns from each to the profile. In the split, which only a by-hand run can reach, they're the first page of the right column with no `Back` button; tap another row in the list to change the page.
- The profile shows `Add account` only in multi-session mode (`UserProfileView.swift`). The standard settings turn multi-session mode on.
- A seeded user has no name, so the profile header shows only the avatar and `Edit profile`. The email appears under `Manage account`.
- The host shows a spinner while the ticket sign-in runs. `host.launch` returns once the home shows the user, and fails with the reason when the sign-in fails.
