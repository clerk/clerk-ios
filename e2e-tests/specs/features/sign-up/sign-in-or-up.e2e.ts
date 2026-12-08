import { test, expect } from '../../fixtures.ts';

const phoneSignInOnly = {
  config: { 'auth_phone.used_for_sign_up': false },
  environment: { 'user_settings.attributes.phone_number.enabled': false },
};

test('with phone sign-in only, an unknown number says the account was not found', async ({ host, screen }) => {
  await host.useSettings(phoneSignInOnly);
  await host.launch({ authMode: 'signInOrUp' });
  const phone = await host.newPhone();
  await host.tap(host.app.signIn);
  await host.tap(screen.getByTestId('clerk.auth.start.identifierSwitcher'));
  await host.fill(screen.getByTestId('clerk.auth.start.phoneNumber'), phone.slice(2));
  await host.tap(screen.getByTestId('clerk.auth.start.continue'));
  await expect(screen.getByText(/Couldn.t find your account/)).toBeVisible({ timeout: 20_000 });
  await expect(screen.getByText(/not a valid parameter/)).toBeHidden();
  await host.screenshot('phone-sign-in-only-unknown-number');
});

test('with email sign-in only, an unknown email address says the account was not found', async ({ host, screen }) => {
  await host.useSettings({
    config: { 'auth_email.used_for_sign_up': false, 'auth_email.required_for_sign_up': false },
    environment: { 'user_settings.attributes.email_address.enabled': false },
  });
  await host.launch({ authMode: 'signInOrUp' });
  const email = await host.newEmail();
  await host.tap(host.app.signIn);
  await host.fill(screen.getByTestId('clerk.auth.start.identifier'), email);
  await host.tap(screen.getByTestId('clerk.auth.start.continue'));
  await expect(screen.getByText(/Couldn.t find your account/)).toBeVisible({ timeout: 20_000 });
  await expect(screen.getByText(/not a valid parameter/)).toBeHidden();
  await host.screenshot('email-sign-in-only-unknown-email');
});

test('with username sign-in only, an unknown username says the account was not found', async ({ host, screen }) => {
  await host.useSettings({
    config: { 'auth_username.used_for_sign_up': false },
    environment: { 'user_settings.attributes.username.enabled': false },
  });
  await host.launch({ authMode: 'signInOrUp' });
  await host.tap(host.app.signIn);
  await host.fill(screen.getByTestId('clerk.auth.start.identifier'), `nobody${host.runId.slice(-4)}`);
  await host.tap(screen.getByTestId('clerk.auth.start.continue'));
  await expect(screen.getByText(/Couldn.t find your account/)).toBeVisible({ timeout: 20_000 });
  await expect(screen.getByText(/not a valid parameter/)).toBeHidden();
  await host.screenshot('username-sign-in-only-unknown-username');
});

test('with phone sign-up on, an unknown number still starts a sign-up', async ({ host, screen }) => {
  await host.launch({ authMode: 'signInOrUp' });
  const phone = await host.newPhone();
  await host.tap(host.app.signIn);
  await host.tap(screen.getByTestId('clerk.auth.start.identifierSwitcher'));
  await host.fill(screen.getByTestId('clerk.auth.start.phoneNumber'), phone.slice(2));
  await host.tap(screen.getByTestId('clerk.auth.start.continue'));
  await expect(screen.getByText('Check your phone')).toBeVisible({ timeout: 20_000 });
  await host.screenshot('phone-sign-up-unknown-number');
});
