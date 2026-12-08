import { test, expect, CLERK_TEST_CODE } from '../../fixtures.ts';

const emailLinkAndCode = {
  config: {
    'auth_email.sign_in_strategies': ['email_code', 'email_link'],
    'auth_email.verification_strategies': ['email_code', 'email_link'],
  },
};

test('an email sign-in starts on the email link when the app prefers no email strategy', async ({ host, screen }) => {
  await host.useSettings(emailLinkAndCode);
  const user = await host.seedUser();
  await host.launch({ authMode: 'signIn' });
  await host.tap(host.app.signInFullScreen);
  await host.fill(screen.getByTestId('clerk.auth.start.identifier'), user.email);
  await host.tap(screen.getByTestId('clerk.auth.start.continue'));
  const openEmailApp = screen.getByRole('button', { name: 'Open email app' });
  await expect(openEmailApp).toBeVisible({ timeout: 20_000 });
  await new Promise((resolve) => setTimeout(resolve, 3000));
  await expect(openEmailApp).toBeVisible();
  await expect(screen.getByText(user.email)).toBeVisible();
  await host.screenshot('no-preference');
});

test('an email sign-in starts on the email code when the app prefers it', async ({ host, screen }) => {
  await host.useSettings(emailLinkAndCode);
  const user = await host.seedUser();
  await host.launch({ authMode: 'signIn' });
  await host.tap(screen.getByTestId('e2e.auth.signInPreferringEmailCode'));
  await host.fill(screen.getByTestId('clerk.auth.start.identifier'), user.email);
  await host.tap(screen.getByTestId('clerk.auth.start.continue'));
  const code = screen.getByTestId('clerk.auth.signIn.code');
  await expect(code).toBeVisible({ timeout: 20_000 });
  await new Promise((resolve) => setTimeout(resolve, 3000));
  await expect(code).toBeVisible();
  await expect(screen.getByText(user.email)).toBeVisible();
  await host.screenshot('email-code-preferred');
  await host.fill(code, CLERK_TEST_CODE);
  await host.expectSignedInAs(user, 30_000);
});

test('a user with a password still starts on the password when the app prefers the email code', async ({ host, screen }) => {
  await host.useSettings(emailLinkAndCode);
  const user = await host.seedUser({ password: true });
  await host.launch({ authMode: 'signIn' });
  await host.tap(screen.getByTestId('e2e.auth.signInPreferringEmailCode'));
  await host.fill(screen.getByTestId('clerk.auth.start.identifier'), user.email);
  await host.tap(screen.getByTestId('clerk.auth.start.continue'));
  await expect(screen.getByTestId('clerk.auth.signIn.password').first()).toBeVisible({ timeout: 20_000 });
  await host.screenshot('email-code-preferred-with-password');
});
