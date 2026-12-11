# clerk-ios verification map

This directory is the maintained source for verifying the user-facing behavior of the clerk-ios SDK UI (ClerkKitUI) through the E2EHost example app. Read this index before driving the app, then use the matching feature file as the recipe. Every recipe runs through the `control-clerk-ios` CLI and the specs under `specs/features/<feature>/`.

## Baseline preconditions

`.claude/skills/verify-clerk-ios/SKILL.md` under Launch has the setup and the commands. These facts hold for every recipe here.

- The standard settings have every auth method and signed-in feature that these recipes use. The `settings` check of `doctor` compares the live instance with the standard file once the worktree holds an application.
- Every launch gets a new `verifyStorageScope`, so no spec inherits a session from another spec. A launch with `keepStorage: true` reuses the scope of the launch before it in the same test.
- `down` deletes this worktree's application, and with it every user and organization a run created, including users created through the sign-up form.
- The screen tree leaves out what a sheet covers, so the home is readable only after the sheet has closed.

### Test users and sign-in

Clerk's test mode makes these identities safe to type into the real app.

| Identity | What to use |
| --- | --- |
| Email | Any address that contains `+clerk_test@`. Clerk sends no mail to it and accepts the code below. `host.seedUser()` and `host.newEmail()` mint an address such as `maya.7c1e+clerk_test@example.com`, a first name and the run tag, new for each test of the run |
| Phone | A US number from 555-0100 to 555-0199, typed as ten digits such as `2015550142`. Get one from `host.seedUser({ phone: true })`, or from `host.newPhone()` for a sign-up, instead of picking one by hand. Both give `+1` and the ten digits |
| One-time code | `424242` verifies every email code and SMS code for a test address or number. Specs use the constant `CLERK_TEST_CODE` |
| Password | The standard settings require a password at sign-up. Fill it with `runPassword(host.runId)` from `@clerk/internal-mobile-e2e/specs/support/clerk`, such as `Otter-Lamp-3917`. For a password sign-in, seed the user with `host.seedUser({ password: true })` and fill the field with `host.fill(field, user.password!)` |
| Authenticator code | Read the setup key from `clerk.auth.sessionTask.totp.secret` and compute the 6-digit RFC 6238 code (SHA-1, 30-second step). `totp` in `specs/totp.ts` computes it |

| Step | SDK identifier |
| --- | --- |
| Identifier field (email or username) | `clerk.auth.start.identifier` |
| Switch between email and phone | `clerk.auth.start.identifierSwitcher` |
| Phone field | `clerk.auth.start.phoneNumber` |
| Continue on the start screen | `clerk.auth.start.continue` |
| Sign-in code field | `clerk.auth.signIn.code` |
| Sign-in password field | `clerk.auth.signIn.password` |
| Try another method on a code or password screen | `clerk.auth.signIn.useAnotherMethod` |
| Try another method on the email link screen, which has no identifier and is off on the standard settings | `screen.getByRole('button', { name: 'Use another method' })` |
| Pick a method from the list | `clerk.auth.signIn.alternativeMethod.<strategy>`, for example `clerk.auth.signIn.alternativeMethod.email_code` |
| Sign-up email, password, continue | `clerk.auth.signUp.emailAddress`, `clerk.auth.signUp.password`, `clerk.auth.signUp.continue` |
| Sign-up code field | `clerk.auth.signUp.code` |
| Legal consent, when shown | `clerk.auth.signUp.legalAccepted` |
| MFA setup choices | `clerk.auth.sessionTask.setupMfa.smsCode`, `clerk.auth.sessionTask.setupMfa.authenticatorApp` |

The source of truth for these names is `Sources/ClerkKitUI/Components/Auth/ClerkAccessibilityIdentifiers.swift`. Keep this table in sync with it. The identifiers are internal test hooks, not public API, and they can change.

On the standard settings an email sign-in for a user with no password goes straight to the email code screen. The email link is off there. With it on, the sign-in starts on the email-link screen unless the app prefers the email code, as [Sign in with an email code](./sign-in-email-code.md) describes. Sign-up mode uses the start screen's `clerk.auth.start.identifier` field for the email.

## Driving conventions

- Input reaches the app only through specs. To look at any screen past launch, write a spec, `run` it, then run `screen`.
- Prefer SDK identifiers (`screen.getByTestId('clerk....')`) and the locators of the home in `host.app`. Fall back to visible text only where the SDK has no identifier.

## Proof

- A proof is a passing `run` whose run directory holds `video.mp4`, `screenshots/`, `app.log`, and `e2e/report.json`.
- Name the specs you ran in the PR, and say what you did not run. If the evidence is not attached, name the run id and say why. A change that `AGENTS.md` says needs device evidence stays a draft until the description has that evidence, or says why the change could not run on a device. Attach with `e2e-tests/bin/control-clerk-ios attach <run-id> --pr <n>` and `--screenshot <label>` for a still change or `--video` for behavior or a flow, with the part that shows the change inside `host.evidence`. Add `--before <run-id>` when the change is to something that exists. `SKILL.md` has the choice under Evidence.
- Report an unreachable path with the attempted command and the unmet precondition.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior, then four H2 sections in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with verify`, and `Gotchas`. `Driving it with verify` starts with `Preconditions:` and names the specs that prove each sub-feature. A feature with states that no spec can reach has a `States a spec cannot reach` section before `Gotchas`, which names each state, where the app decides it, and what it takes.

## Features

- [Auth start](./auth-start.md) covers opening AuthView from the home in a sheet and full screen, dismissing it, and opening it with an initial identifier.
- [Sign in with an email code](./sign-in-email-code.md) covers requesting and entering the email code, and which of the email link and the email code a sign-in starts on when the instance offers both, with and without `AuthView`'s `preferredEmailStrategy`.
- [Sign in with an SMS code](./sign-in-phone-code.md) covers requesting and entering the SMS code from the AuthView sheet the home opens.
- [Custom sign-in flow](./custom-flow-sign-in.md) covers E2EHost's own form on `clerk.auth.signInWithPhoneCode(phoneNumber:)`.
- [Custom reverification flow](./custom-flow-reverification.md) covers E2EHost's own form that reverifies the session with a reset password email code and a new password, then signs in through AuthView with that password.
- [Reverification](./reverification.md) covers ReverificationView at each level with a password, email and SMS codes, an authenticator app, and a backup code, closing it, and `clerk.reverify` around an action from the home and from inside a sheet, and it lists the states no spec reaches.
- [Sign up](./sign-up.md) covers requesting the sign-up code, completing sign-up with a password from the full-screen AuthView and from the AuthView sheet the home opens, signing up with a phone number, and what sign-in-or-up mode does with a number, email address, or username that no user has when sign-up with it is off, and with a number when phone sign-up is on.
- [Session persistence](./session-persistence.md) covers a session that survives a restart of the app.
- [User button and profile](./user-button-and-profile.md) covers UserButton, UserProfileView, its Manage account and Security screens, sign-out, and deleting the account, and it lists the states no spec reaches.
- [Session tasks](./session-tasks.md) covers the setup-MFA and choose-organization tasks after sign-in, the setup-MFA task after sign-up, the setup-MFA task that offers only SMS when the authenticator app is off, and finishing the setup-MFA task with an authenticator code.
- [Organizations](./organizations.md) covers creating an organization from OrganizationSwitcher and from an account list embedded in a tab, and an embedded account list that follows an account switch and a sign-out.
- [Organization profile](./organization-profile.md) covers the profile that `Manage` opens from OrganizationSwitcher: its rows, the Members tabs and search, sending an invitation, verified domains, renaming, and leaving or deleting the organization. It covers a member who can read domains but not manage them, a request to join on the Requests tab, and a profile embedded in a tab that follows an organization switch, with organizations that specs seed, and it lists the states no spec reaches.
- [Update required](./update-required.md) covers the update screen for a signed-in and a signed-out user on a build below the minimum, the same session returning once the minimum is lowered, and a build at the minimum, and it lists the states no spec reaches.
- [Native to Web SSO](./native-to-web-sso.md) covers E2EHost's own screen that loads the Account Portal in a web view with `clerk.auth.loadInWebView`, signed in as the native user, and a transfer refused with `feature_not_enabled` when session transfers are off, and it lists the states no spec reaches.

Not mapped yet: password sign-in past the password screen, including forgot password and setting a new password (`SignInFactorOneForgotPasswordView.swift`, `SignInSetNewPasswordView.swift`), the second factor at sign-in, including a backup code (`SignInFactorTwoView.swift`, `SignInFactorTwoBackupCodeView.swift`), the new-device check at sign-in (`SignInClientTrustView.swift`), the `Get help` screen that AuthView shows when a sign-in or a sign-up has a status the SDK cannot continue from, when a sign-in step has no factor to start with, or when a sign-up needs a field AuthView cannot collect (`GetHelpView.swift`, from `AuthNavigation.swift`), the email link past the screen a sign-in starts on (off on the standard settings, and a test address gets no mail to follow), the sign-up email-link screen, which AuthView shows in place of the sign-up code screen when the instance verifies sign-up emails by link (`AuthNavigation.swift`, `signUpEmailLink`; off on the standard settings, and a test address gets no mail to follow), sign-up with a username and the sign-up screen that asks for a name (`clerk.auth.signUp.username`, `SignUpCompleteProfileView.swift`), the profile's own flows past its first screens (editing the profile, adding an email address or a phone number, changing the password, adding a second factor, and switching between signed-in accounts), deleting the account while another account is still signed in, which returns the profile to its list and opens the account switcher, and the delete confirmation closing itself when another account becomes current while no deletion runs, or, after a deletion fails, when the current account changed during it (otherwise it stays open with the error) (`UserProfileDeleteAccountConfirmationView.swift`, `isDeleting` and `deleteAccount`; the spec signs in one account only), the organization profile's verified-domain flows past the `Verified domains` list: adding a domain, verifying it with an affiliation email and code, changing its enrollment mode, and deleting it (`OrganizationAddDomainView.swift`, `OrganizationDomainEmailAddressView.swift`, `OrganizationDomainVerifyCodeView.swift`, `OrganizationDomainEnrollmentModeView.swift`, `OrganizationDomainDeleteConfirmationView.swift`), completing the setup-MFA task with an SMS code, the reset-password session task, the `Get help` screen that a session task shows when the SDK does not know the task or when the setup-MFA task has neither SMS codes nor an authenticator app to offer (`SessionTaskStartView.swift`, `SessionTaskMfaSetupView.swift`), the choose-organization task's list of memberships, invitations, and suggestions, and its `You must belong to an organization` screen for a user with no membership who cannot create one (`SessionTaskChooseOrganizationView.swift`), organization invitations in the switcher (the harness cannot seed them; the Requests test in [Organization profile](./organization-profile.md) covers a suggestion), social providers (no real OAuth on simulators), enterprise SSO, which the start screen opens in a web sheet when the identifier's email domain has an enterprise connection (`AuthStartView.swift`, `startsEnterpriseSSO`; the standard settings have no enterprise connection, and the sheet needs a real identity provider), the create form that OrganizationListView shows in place of the list when the user has no memberships, invitations, or suggestions, may create an organization, and has the personal account hidden (`OrganizationListView.swift`, `shouldStartCreateOrganizationFlow`; E2EHost never passes `hidePersonal`, and the standard settings leave `force_organization_selection` off), switching to another organization or to the personal account from the switcher's `Switch account` list, which sets it active and closes the sheet (`OrganizationListView.swift`, `selectOrganization` and `selectPersonalAccount`; the `embedded-profile` test in [Organization profile](./organization-profile.md) switches only from the embedded list, which does not close), custom rows on the profile and the organization profile, including the profile's action rows that run a closure in place of opening a page, which E2EHost never adds (`UserProfileCustomRow(title:icon:placement:action:)`, `userProfileRows(_:)` on `UserProfileView` and `UserButton`, `UserProfileCustomRow.swift`, `organizationProfileRows(_:)` on `OrganizationProfileView`, `OrganizationProfileCustomRow.swift`), the start screen's `Last used` badge, which AuthView shows only when it remembers identifiers, and E2EHost turns that off with `persistsIdentifiers(false)` (`AuthStartView.swift`, `lastUsedAuth`), `AuthView.lockPrefilledFields(_:)`, which E2EHost never calls (`AuthView.swift`), `userProfileLayout(_:)` on `UserProfileView`, which E2EHost never calls (`UserProfileLayout.swift`), the vertical toolbar of an iPhone Duo on iOS 27.1 and later, which shows `Cancel`, `Done`, and the embedded back button as icons in a side bar (`VerticalToolbarLabel.swift`, gated on `toolbarVerticalEdge`; the template simulator is an iPhone Air, and the remote runner's simulator is on iOS 27.0), submitting a step with the keyboard's Return key, which reads `Continue` (`Done` on the new-password screen) and runs the step's own button on the start screen, the password screen, the backup code screen, the new-password screen, and the sign-up steps that collect a field or complete the profile (`View+SubmitsOnReturn.swift`, `AsyncButton.runsOnReturn()`; every spec taps the button instead), and passkeys and biometrics (no associated domains or Secure Enclave on the simulator).
