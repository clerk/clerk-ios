import { test, expect, CLERK_TEST_CODE } from '../../fixtures.ts';
import { runPassword } from '@clerk/internal-mobile-e2e/specs/support/clerk';

const emailLinkAndCode = {
  config: {
    'auth_email.sign_in_strategies': ['email_code', 'email_link'],
    'auth_email.verification_strategies': ['email_code', 'email_link'],
  },
};

test('an email sign-up verifies with the email link when the app prefers no email strategy', async ({ host, screen }) => {
  await host.useSettings(emailLinkAndCode);
  const email = await host.newEmail();
  await host.launch({ authMode: 'signUp' });
  await host.tap(host.app.signInFullScreen);
  await host.evidence('sign up with a new email and no preferred email strategy', async () => {
    await host.fill(screen.getByTestId('clerk.auth.start.identifier'), email);
    await host.tap(screen.getByTestId('clerk.auth.start.continue'));
    const openEmailApp = screen.getByRole('button', { name: 'Open email app' });
    await expect(openEmailApp).toBeVisible({ timeout: 20_000 });
    await new Promise((resolve) => setTimeout(resolve, 3000));
    await expect(openEmailApp).toBeVisible();
    await expect(screen.getByText(email)).toBeVisible();
  });
  await host.screenshot('sign-up-no-preference');
});

test('an email sign-up verifies with the email code when the app prefers it', async ({ host, screen }) => {
  await host.useSettings(emailLinkAndCode);
  const email = await host.newEmail();
  await host.launch({ authMode: 'signUp' });
  await host.tap(screen.getByTestId('e2e.auth.signInPreferringEmailCode'));
  await host.evidence('sign up with a new email while preferring the email code', async () => {
    await host.fill(screen.getByTestId('clerk.auth.start.identifier'), email);
    await host.tap(screen.getByTestId('clerk.auth.start.continue'));
    const code = screen.getByTestId('clerk.auth.signUp.code');
    await expect(code).toBeVisible({ timeout: 20_000 });
    await new Promise((resolve) => setTimeout(resolve, 3000));
    await expect(code).toBeVisible();
    await expect(screen.getByText(email)).toBeVisible();
    await host.screenshot('sign-up-email-code-preferred');
    await host.fill(code, CLERK_TEST_CODE);
    const password = screen.getByTestId('clerk.auth.signUp.password').first();
    await expect(password).toBeVisible({ timeout: 20_000 });
    await host.fill(password, runPassword(host.runId));
    await host.tap(screen.getByTestId('clerk.auth.signUp.continue'));
    await host.expectSignedInAs(email, 30_000);
  });
  await host.screenshot('sign-up-email-code-signed-up');
});
