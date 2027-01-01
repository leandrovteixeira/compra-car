import { describe, expect, it } from 'vitest';
import {
  assertPlannerAuthority,
  compareAndSwapPlannerAuthority,
  legacyPlannerAuthorityToken,
  plannerAuthorityHeaders,
  configuredPlannerAuthority,
  type PlannerAuthorityState,
} from '../src/agents/planner-authority';

const initial: PlannerAuthorityState = { authority: 'V1', epoch: 1, revision: 1, phase: 'M4_1' };
describe('global authority contract', () => {
  it('accepts explicit boot configuration but never guesses a new epoch', () => {
    expect(configuredPlannerAuthority()).toEqual(legacyPlannerAuthorityToken());
    expect(configuredPlannerAuthority('V2', '3')).toMatchObject({ authority: 'V2', epoch: 3 });
    expect(() => configuredPlannerAuthority(undefined, undefined, true)).toThrow(
      'CONFIGURATION_REQUIRED',
    );
    expect(configuredPlannerAuthority('DRAINING', '4', true)).toMatchObject({
      authority: 'DRAINING',
      epoch: 4,
    });
    expect(() =>
      assertPlannerAuthority(
        { ...initial, authority: 'DRAINING', epoch: 4, phase: 'CUTOVER_REHEARSAL' },
        configuredPlannerAuthority('DRAINING', '4', true),
      ),
    ).toThrow('DRAINING');
    for (const [a, e] of [
      ['V1', undefined],
      [undefined, '2'],
      ['V1', '2.5'],
      ['V2', '9007199254740992'],
    ])
      expect(() => configuredPlannerAuthority(a, e)).toThrow();
  });
  it('pins legacy callers to V1 epoch one', () => {
    assertPlannerAuthority(initial, legacyPlannerAuthorityToken());
    const rotated = compareAndSwapPlannerAuthority(initial, initial, 'V1');
    expect(() => assertPlannerAuthority(rotated, legacyPlannerAuthorityToken())).toThrow('STALE');
    expect(() => compareAndSwapPlannerAuthority(rotated, initial, 'V1')).toThrow('CAS_CONFLICT');
  });
  it('forbids operational V2 and draining in M4.1', () => {
    for (const authority of ['V2', 'DRAINING'] as const)
      expect(() => compareAndSwapPlannerAuthority(initial, initial, authority)).toThrow(
        'FORBIDDEN',
      );
    expect(() =>
      assertPlannerAuthority(initial, { ...legacyPlannerAuthorityToken(), authority: 'V2' }),
    ).toThrow('FORBIDDEN');
  });
  it('rollback advances epoch and never revives a producer', () => {
    let state: PlannerAuthorityState = { ...initial, phase: 'CUTOVER_REHEARSAL' };
    for (const authority of ['DRAINING', 'V2', 'DRAINING', 'V1'] as const)
      state = compareAndSwapPlannerAuthority(state, state, authority);
    expect(state.epoch).toBe(5);
    expect(() => assertPlannerAuthority(state, legacyPlannerAuthorityToken())).toThrow('STALE');
  });
  it('refuses malformed tokens rather than coercing epochs', () => {
    for (const epoch of [0, -1, NaN, 1.5, Number.MAX_SAFE_INTEGER + 1])
      expect(() => plannerAuthorityHeaders({ ...legacyPlannerAuthorityToken(), epoch })).toThrow(
        'INVALID',
      );
    expect(plannerAuthorityHeaders(legacyPlannerAuthorityToken())['x-bootsy-epoch']).toBe('1');
  });
});
