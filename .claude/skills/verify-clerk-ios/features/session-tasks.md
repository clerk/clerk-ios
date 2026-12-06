# Session tasks

After sign-in, an instance can require more steps before the session becomes active. AuthView keeps the user on a session task screen until the task is done: set up MFA, or choose or create an organization.

## Sub-features

- `setup-mfa` stops a new session on the MFA setup screen and offers SMS and authenticator app.
- `complete-setup-mfa` enrolls an authenticator app, shows backup codes, and activates the session.
- `sign-up-setup-mfa` ends a sign-up on the MFA setup screen, with no second sign-in, and finishes it with an authenticator code.
- `choose-organization` stops a new session on the organization task when the instance forces organization selection.
- `setup-mfa-sms-only` turns MFA on and the authenticator app off while the app runs, relaunches, and ends a sign-up on the MFA setup screen with only SMS.

## How to get to it (user POV)

- Sign in on an instance that requires MFA. AuthView shows the MFA setup screen instead of closing.
- Sign up on an instance that requires MFA. AuthView shows the MFA setup screen after the password step.
- Sign in on an instance that forces organization selection. AuthView asks the user to create or choose an organization.

## Driving it with verify

Preconditions:

- `setup-mfa`, `complete-setup-mfa`, and `sign-up-setup-mfa` require MFA at sign-up. Each test starts with `await host.useSettings({ config: { 'auth_multi_factor.required_for_sign_up': true }, environment: { 'user_settings.sign_up.mfa.required': true } })`.
- `choose-organization` forces organization selection. Its test starts with `await host.useSettings({ config: { 'organization_settings.force_organization_selection': true }, environment: { 'organization_settings.force_organization_selection': true } })`. `.claude/skills/verify-clerk-ios/references/instances.md` describes `host.useSettings`.
- Each spec except `sign-up-setup-mfa` and `setup-mfa-sms-only` seeds a user and launches with a sign-in ticket for that user. The session stays pending, so the home shows `Signed out`, and the launch names that with `landsOn: host.app.signedOut`. The spec then taps `e2e.auth.signInFullScreen`, and AuthView adopts the pending session and shows the task. `sign-up-setup-mfa` and `setup-mfa-sms-only` seed nobody. Each gets an email from `host.newEmail()` and signs up through the form.

- **Setup MFA.** Run `e2e-tests/bin/control-clerk-ios run session-tasks/setup-mfa`. After the tap AuthView shows `clerk.auth.sessionTask.setupMfa.authenticatorApp`, and the spec expects `clerk.auth.sessionTask.setupMfa.smsCode` beside it. Screenshot `session-task`. It then taps the task view's UserButton, `clerk.userButton.profile`, and expects the seeded user's email in the account sheet. Screenshot `session-task-account`.
- **Complete MFA setup.** Run `e2e-tests/bin/control-clerk-ios run session-tasks/complete-setup-mfa`. It expects both choices of the setup-MFA task (screenshot `session-task-before-totp`), taps the authenticator app choice, reads `clerk.auth.sessionTask.totp.secret`, takes screenshot `totp-secret`, taps `clerk.auth.sessionTask.totp.continue`, fills `clerk.auth.sessionTask.totp.code` with the code that `totp` in `specs/totp.ts` computes, scrolls to `clerk.auth.sessionTask.backupCodes.continue` and taps it, and waits for the home to show `Signed in as` the seeded user's email with that user's ID. Screenshot `task-complete`.
- **Sign up into the task.** Run `e2e-tests/bin/control-clerk-ios run session-tasks/sign-up-setup-mfa`. It launches with `authMode: 'signUp'`, taps `e2e.auth.signInFullScreen`, signs up with that email, the test code, and a run password, and expects `clerk.auth.sessionTask.setupMfa.authenticatorApp` and `clerk.auth.sessionTask.setupMfa.smsCode` with no further step. Screenshot `sign-up-session-task`. It then enrolls an authenticator app the same way as `complete-setup-mfa`, scrolls to `clerk.auth.sessionTask.backupCodes.continue` and taps it, and waits for the home to show `Signed in as` the new email with a user ID. Screenshot `sign-up-task-complete`.
- **SMS only.** Run `e2e-tests/bin/control-clerk-ios run session-tasks/setup-mfa-sms-only`. It launches with `authMode: 'signUp'`, calls `host.useSettings` with `config: { 'auth_multi_factor.required_for_sign_up': true, 'auth_multi_factor.authenticator_app.enabled': false }` and `environment: { 'user_settings.sign_up.mfa.required': true, 'user_settings.attributes.authenticator_app.enabled': false }`, and launches again. It signs up through the form as `sign-up-setup-mfa` does, expects `clerk.auth.sessionTask.setupMfa.smsCode`, and expects no `clerk.auth.sessionTask.setupMfa.authenticatorApp`. Screenshot `sms-only-session-task`. The CLI puts both config leaves back when the test ends, so `setup-mfa`, which runs next, sees the authenticator app again.
- **Choose organization.** Run `e2e-tests/bin/control-clerk-ios run session-tasks/choose-organization`. After the tap AuthView shows the organization form field `clerk.organization.profileForm.name`. Screenshot `choose-organization-task`. The spec then taps the task view's UserButton and expects the seeded user's email in the account sheet.
- **Proof.** The screenshots show each task screen. The account sheet names the user whose session is pending, and the home names the user whose task is done.

## Gotchas

- A task view is the proof that the session is pending. AuthView shows one only for a pending session, and the home shows `Signed in as` only for an active one.
- The home treats a pending session as signed out and does not present the task by itself. Pass `landsOn: host.app.signedOut` to the launch, then open AuthView from the home.
- The organization task has no identifier of its own. It shows the same form as `Create organization` in the switcher. Above the form, the task also shows the heading `Create organization` and the line `Enter your organization details to continue`, which the switcher's form does not show. The switcher's form has `Create organization` as its navigation title instead. Only a task view has the UserButton in its toolbar.
- The account sheet that the task view's UserButton opens is not the profile. It shows the user's email and one `Sign out` row (`UserButton.swift`, `handleTap`, the `.sessionTaskToolbar` case, and `UserButtonSignOutView.swift`). Tapping `Sign out` ends the pending session and closes the sheet, and the full-screen AuthView goes back to its start screen, `clerk.auth.start.identifier`. No committed spec taps it.
- The TOTP code depends on the clock. A failure right at a 30 second boundary can be a clock edge, so rerun once before you debug.
