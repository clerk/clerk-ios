# Sign in with an email code

An existing user types their email address into AuthView, receives a one-time code, types it, and ends up signed in with an active session. On an instance that also offers the email link, the sign-in starts on the link unless the app sets `AuthView`'s `preferredEmailStrategy(.emailCode)`.

## Sub-features

- `complete` accepts the code and signs the user in.
- `preferred-email-strategy` turns the email link on beside the email code. With no preferred email strategy the sign-in starts on the email link. With the email code preferred it starts on the code, and a user with a password still starts on the password.

## How to get to it (user POV)

- Open AuthView in sign-in mode, type the email address, and tap Continue.
- On the standard settings a user with no password lands on the email code screen ("Check your email"). Type the code from the email into the code field.
- With the email link on, the same steps land on the email-link screen. From the home's `Sign in preferring the email code` they land on the email code screen.

## Driving it with verify

Preconditions:

- The standard settings have the `email_code` strategy on.
- The spec seeds its own `+clerk_test` user through `host.seedUser`.

- **Request the code.** Run `e2e-tests/bin/control-clerk-ios run sign-in-email-code/complete`. The spec launches with `authMode: 'signIn'`, taps `e2e.auth.signInFullScreen` on the home, fills `clerk.auth.start.identifier` with the seeded email, taps `clerk.auth.start.continue`, and expects `clerk.auth.signIn.code` and the email text. Screenshot `code-screen-before-fill`.
- **Enter the code.** The spec then fills `clerk.auth.signIn.code` with `CLERK_TEST_CODE` and waits for the home to show `Signed in as` the seeded user's email with that user's ID. Screenshot `signed-in`.
- **Proof.** The spec passes.
- **Preferred email strategy.** Run `e2e-tests/bin/control-clerk-ios run sign-in-email-code/preferred-email-strategy`. Each of its three tests sets `auth_email.sign_in_strategies` and `auth_email.verification_strategies` to the email code and the email link with `host.useSettings`, seeds a user, and launches with `authMode: 'signIn'`. The first taps `e2e.auth.signInFullScreen`, continues with the email, expects the `Open email app` button, and expects it still on screen 3 seconds later, with the email on the email-link screen. Screenshot `no-preference`. The second taps `e2e.auth.signInPreferringEmailCode`, continues with the email, expects `clerk.auth.signIn.code` with the email, and expects it still on screen 3 seconds later. Screenshot `email-code-preferred`. It then fills `CLERK_TEST_CODE` and waits for the home to show the user signed in. The third seeds the user with a password, taps `e2e.auth.signInPreferringEmailCode`, continues with the email, and expects `clerk.auth.signIn.password`. Screenshot `email-code-preferred-with-password`.

## Gotchas

- The test code works only for `+clerk_test` emails. Any other address sends a real email.
- The standard settings have the email link off, because a test address gets no mail, so a run has no link to follow. With the link on, AuthView opens the email-link screen first ("Check your email", "Open email app"), which has no code field, and a spec that expects `clerk.auth.signIn.code` right after Continue times out with match count 0. A test that needs the link sets `auth_email.sign_in_strategies` and `auth_email.verification_strategies` with `host.useSettings`.
- The email-link screen has no identifier of its own, so `preferred-email-strategy` finds it by its `Open email app` button.
- `preferred-email-strategy` never follows the link, so it proves which screen the sign-in starts on and nothing past the email-link screen.
