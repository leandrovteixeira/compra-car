import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validateProfile } from './diagnostic.mjs';

const base = {
  BOOTSY_ARTIFACT_CERTIFICATION: 'INERT_ONLY',
  BOOTSY_PLANNER_REQUIRE_EXPLICIT: 'true',
};
test('all literal profiles accepted without adopting an epoch', () => {
  for (const profile of ['V1/1', 'DRAINING/2', 'V2/3', 'DRAINING/4', 'V1/5']) {
    const [authority, epoch] = profile.split('/');
    assert.equal(
      validateProfile({
        ...base,
        BOOTSY_PLANNER_AUTHORITY: authority,
        BOOTSY_PLANNER_EPOCH: epoch,
        BOOTSY_CERT_EXPECTED_PROFILE: profile,
      }),
      profile,
    );
  }
});
test('rollback V1/5 rejects an old pin before initialization', () => {
  assert.throws(
    () =>
      validateProfile({
        ...base,
        BOOTSY_PLANNER_AUTHORITY: 'V1',
        BOOTSY_PLANNER_EPOCH: '1',
        BOOTSY_CERT_EXPECTED_PROFILE: 'V1/5',
      }),
    /PROFILE_REJECTED/u,
  );
});
test('operational credentials and endpoints rejected', () => {
  for (const extra of [
    { SUPABASE_SERVER_KEY: 'forbidden' },
    { TARGET: 'https://example.invalid' },
    { NODE_OPTIONS: '--import=anything' },
  ])
    assert.throws(
      () =>
        validateProfile({
          ...base,
          BOOTSY_PLANNER_AUTHORITY: 'V1',
          BOOTSY_PLANNER_EPOCH: '1',
          BOOTSY_CERT_EXPECTED_PROFILE: 'V1/1',
          ...extra,
        }),
      /ENV_REJECTED/u,
    );
});
