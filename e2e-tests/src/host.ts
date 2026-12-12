import { cpSync, existsSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { run } from '@clerk/internal-mobile-e2e/core/exec';
import { withoutClerkKeys } from '@clerk/internal-mobile-e2e/core/keys';
import { remoteBackend } from '@clerk/internal-mobile-e2e/core/remote/backend';
import { VerifyFailure, type HostAdapter, type ScratchPath } from '@clerk/internal-mobile-e2e/core/types';
import { localIosBackend } from './platform/ios/local.ts';
import { APP_ID, app } from '../specs/app.ts';
import { BUILD_HOST, BUILD_INPUTS, builtHost } from './host-app.ts';

const PACKAGE_DIR = fileURLToPath(new URL('../', import.meta.url));
const WORKTREE = fileURLToPath(new URL('../../', import.meta.url));
const GITHUB_REPO = 'clerk/clerk-ios';

export const host: HostAdapter = {
  repo: 'clerk-ios',
  cli: 'e2e-tests/bin/control-clerk-ios',
  platforms: ['ios'],
  githubRepo: GITHUB_REPO,
  appId: app.id,
  buildInputs: () => BUILD_INPUTS,
  async build(platform, key, into) {
    const path = join(into, 'E2EHost.app') as ScratchPath;
    const prebuilt = process.env.VERIFY_PREBUILT_APP?.trim() ?? '';
    if (prebuilt !== '' && existsSync(prebuilt)) {
      rmSync(path, { recursive: true, force: true });
      cpSync(prebuilt, path, { recursive: true, verbatimSymlinks: true });
      return { platform, key, appId: APP_ID, path, source: 'local' };
    }
    const derived = join(into, '..', 'derived');
    const result = await run('xcodebuild', [...BUILD_HOST, derived], { cwd: WORKTREE, env: withoutClerkKeys(process.env) });
    if (result.code !== 0) {
      const tail = `${result.stdout}\n${result.stderr}`.split('\n').filter((line) => line.trim().length > 0).slice(-15).join('\n');
      throw new VerifyFailure('BUILD_FAILED', `xcodebuild exited ${result.code}:\n${tail}`, 'fix the build error above, then rerun {cli} up');
    }
    rmSync(path, { recursive: true, force: true });
    cpSync(builtHost(derived), path, { recursive: true, verbatimSymlinks: true });
    return { platform, key, appId: APP_ID, path, source: 'local' };
  },
  backends: [
    localIosBackend(),
    remoteBackend({
      platform: 'ios',
      repo: GITHUB_REPO,
      workflow: 'verify-remote.yml',
      sessionsDir: join(PACKAGE_DIR, '.verify', 'remote'),
      runner: 'xcode-27',
      plumbingRunner: 'ubuntu-latest',
      device: 'iPhone Air',
      idleMinutes: 15,
      capMinutes: 60,
      requirement: 'a pushed branch and access to GitHub Actions on clerk/clerk-ios',
    }),
  ],
};
