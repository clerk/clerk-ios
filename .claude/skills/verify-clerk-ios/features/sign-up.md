# Sign up

A new user types a new email address or phone number into AuthView in sign-up mode, verifies it with a one-time code, sets a password, and ends up signed in.

## Sub-features

- `complete` accepts the code, takes a password, and signs the new user in.
- `complete-from-sheet` does the same in the sheet that the home's `Sign in` button opens, and the sheet closes itself.
- `phone` starts with a phone number, verifies it by SMS code, then collects the email and the password that the standard settings require.
- `sign-in-or-up` types a number that no user has into AuthView in `signInOrUp` mode. With phone sign-up on, AuthView signs up with it and shows the SMS code screen. With phone sign-up off, it stays on the start screen with `Couldn't find your account.`, and so does an unknown email address or username with sign-up off for it.

## How to get to it (user POV)

- Open AuthView in sign-up mode (`authMode: 'signUp'`), type a new email address, and tap Continue.
- AuthView in `signInOrUp` mode, which a launch with no `authMode` gets, also signs up an address that no user has. Its sign-in fails with `form_identifier_not_found`, so AuthView signs up with the address instead and shows the same code screen (`AuthStartView.swift`, `signIn(_:withSignUp:)`). It does that only when the instance takes that kind of identifier at sign-up (`signUpAccepts` in `Environment+Ext.swift`). Otherwise it shows the sign-in error. `sign-in-or-up` drives this with a phone number, an email address, and a username.
- Type the code, then a password, and tap Continue.
- For a phone sign-up, tap `Use phone number` on the start screen, type the number, and tap Continue. Type the SMS code, then the email address, its code, and a password.

## Driving it with verify

Preconditions:

- The standard settings allow sign-up with an email code and require a password.
- The spec gets a fresh email from `host.newEmail()`. The address is a first name and the run tag, as `maya.7c1e+clerk_test@example.com`, and the run tag is how the run finds the user the form creates.
- The standard settings take a phone number at sign-up and verify it by SMS code, but they still require an email and a password. `phone.e2e.ts` reserves a number with `host.newPhone()` and gets an email from `host.newEmail()`.

- **Request the code.** Run `e2e-tests/bin/control-clerk-ios run sign-up/complete`. The spec launches with `authMode: 'signUp'`, taps `e2e.auth.signInFullScreen` on the home, fills `clerk.auth.start.identifier`, taps `clerk.auth.start.continue`, and expects `clerk.auth.signUp.code`. Screenshot `signup-code`.
- **Complete sign-up.** The spec then fills `clerk.auth.signUp.code` with `CLERK_TEST_CODE`, waits for the first `clerk.auth.signUp.password` node, fills it with `runPassword(host.runId)`, taps `clerk.auth.signUp.continue`, and waits for the home to show `Signed in as` the new email with a user ID. Screenshot `signed-up`.
- **Complete sign-up in the sheet.** The second test of `complete.e2e.ts` launches with `authMode: 'signUp'`, taps `e2e.auth.signIn`, and does the same steps in the sheet. The home is readable only after the sheet has closed, so `Signed in as` the new email is also the proof that the sheet closed itself. Screenshot `signed-up-from-sheet`.
- **Sign up with a phone number.** Run `e2e-tests/bin/control-clerk-ios run sign-up/phone`. The spec taps `clerk.auth.start.identifierSwitcher`, fills `clerk.auth.start.phoneNumber` with the ten digits of the reserved number, taps `clerk.auth.start.continue`, and expects `Check your phone`. Screenshot `signup-phone-code`. It fills `clerk.auth.signUp.code` with `CLERK_TEST_CODE`, fills the email on the `clerk.auth.signUp.emailAddress` screen, taps `clerk.auth.signUp.continue`, expects `Check your email`, fills the code again, sets the password, and waits for the home to show `Signed in as` the email. Screenshot `signed-up-with-phone`.
- **Sign in or up with an unknown identifier.** Run `e2e-tests/bin/control-clerk-ios run sign-up/sign-in-or-up`. Each test launches with `authMode: 'signInOrUp'` and taps `e2e.auth.signIn`. The phone tests, the first and the fourth, then tap `clerk.auth.start.identifierSwitcher`, fill `clerk.auth.start.phoneNumber` with a number from `host.newPhone()`, and tap `clerk.auth.start.continue`. The first test first turns phone sign-up off with `host.useSettings({ config: { 'auth_phone.used_for_sign_up': false } })`, which the public environment shows as `user_settings.attributes.phone_number.enabled: false`, and expects `Couldn't find your account.` and no `not a valid parameter` text. Screenshot `phone-sign-in-only-unknown-number`. The second test turns email sign-up off with `'auth_email.used_for_sign_up': false` and `'auth_email.required_for_sign_up': false` (public `user_settings.attributes.email_address.enabled: false`), fills `clerk.auth.start.identifier` with an address from `host.newEmail()`, taps Continue, and expects the same error. Screenshot `email-sign-in-only-unknown-email`. The third test turns username sign-up off with `'auth_username.used_for_sign_up': false` (public `user_settings.attributes.username.enabled: false`), fills `clerk.auth.start.identifier` with `nobody`, a username no seeded user has because `host.seedUser` sets no username, taps Continue, and expects the same error. Screenshot `username-sign-in-only-unknown-username`. The fourth test keeps the standard settings and expects `Check your phone`. Screenshot `phone-sign-up-unknown-number`.
- **Proof.** The specs pass. For `complete` and `phone`, `run.json` lists the email under `identities` with the id of the user the form created. `sign-in-or-up` creates no user, so its `identities` is empty.

## Gotchas

- Sign-up mode still uses the start screen's `clerk.auth.start.identifier` field for the email. AuthView trims what is typed there, then signs up with it as an email address when it holds `@` and as a username when it does not (`AuthStartView.swift`).
- Always take the email from `host.newEmail`. The run finds the user that the form created by the run tag in that email, and `attach` refuses a run that shows a user it cannot account for.
- `clerk.auth.signUp.password` matches more than one node, because the SDK sets the identifier on the row that holds the secure field and the reveal button. The field comes first. Find it with `.first()`, wait for it to be visible, and fill that locator.
- The password field is a secure field, and the screen withholds its value. `host.fill` types the password once and cannot confirm that it landed, so assert on what the form does next.
- After a password is submitted, iOS may cover the app with its own "Save Password?" sheet. `host.expectSignedInAs`, `host.expectSignedOut`, and `host.expectVisible` tap "Not Now" when that sheet is up, and a plain `expect` does not.
- The phone field formats the number as it is typed, as in `+1 (201) 555-0142`. `host.fill` types the ten digits and compares only the digits with what the field shows. Type `phone.slice(2)`, because the field already has the `+1` of the US. The field sends the calling code of the country it shows, even for a number PhoneNumberKit rejects. On a simulator whose region is not the US, choose United States in the field first, or a 555-01xx number goes out under that region's code and is not a test number.
- Both code screens use `clerk.auth.signUp.code`. Their titles tell them apart: `Check your phone` and `Check your email`.
- The email and password screens focus their field as they appear. Find each field by its identifier with `.first()`, wait for it to be visible, and fill that locator. Do not fill `screen.getByRole('textbox')`, which is whatever text box the screen has.
- AuthView verifies what was entered before it asks for what is missing, which `handleMissingRequirements` in `Sources/ClerkKitUI/Components/Auth/AuthNavigation.swift` decides. It asks for the email before the password, which `SignUp.fieldPriority` in `Sources/ClerkKitUI/Extensions/SignUp+Ext.swift` decides.
