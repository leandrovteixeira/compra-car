import { describe, expect, it } from 'vitest';
import {
  classifySupervisedSpecClaims27,
  type SupervisedSpecClaim27,
} from '../src/agents/spec-agent-supervised-candidates';

const rows = [
  ['Comprimento do veículo', '4404', 'mm', 'DM_0001'],
  ['Largura do veículo', '1819', 'mm', 'DM_0002'],
  ['Altura do veículo', '1632', 'mm', 'DM_0003'],
  ['Capacidade do porta-malas', '476', 'litros', 'DM_0006'],
  ['Capacidade do porta-malas com banco traseiro rebatido', '1180', 'litros', 'DM_0007'],
  ['Potência', '176', 'cv', 'PW_0011'],
  ['Torque', '270', 'Nm', 'PW_0012'],
] as const;
const traction = ['PW_0039', 'PW_0040', 'PW_0041'];
const classify = (
  label: string,
  rawValue: string,
  unit: string | null,
  kind: SupervisedSpecClaim27['kind'],
) =>
  classifySupervisedSpecClaims27({
    brand: 'Jeep',
    model: 'Compass',
    version: 'Sport Flex 2027',
    modelYear: 2027,
    documentSha256: 'a'.repeat(64),
    aliases: [],
    claims: [{ ordinal: 1, page: 1, label, rawValue, unit, kind }],
    catalog: [
      ...rows.map(([name, , , code], index) => ({
        id: code,
        code,
        label: name + ' (catálogo)',
        kind: 'numeric' as const,
        unit: ['mm', 'mm', 'mm', 'L', 'L', 'cv', 'Nm'][index],
      })),
      ...traction.map((code) => ({ id: code, code, label: 'Tração', kind: 'scale' as const })),
    ],
  })[0];

describe('Compass supervised canonical suggestions', () => {
  it.each(rows)('suggests the active code for %s', (label, value, unit, code) => {
    expect(classify(label, value, unit, 'numeric')).toMatchObject({
      candidateCodes: [code],
      requiresReview: true,
    });
  });

  it.each([
    ['4x2', 'scale', []],
    ['FWD', 'numeric', []],
    ['dianteira', 'scale', ['PW_0039']],
    ['RWD', 'scale', ['PW_0040']],
    ['integral', 'scale', ['PW_0041']],
  ] as const)('requires an explicit axle and compatible kind for %s', (value, kind, codes) => {
    expect(classify('Tração', value, null, kind)).toMatchObject({
      status: 'SPEC_AMBIGUOUS',
      candidateCodes: codes,
    });
  });
});
