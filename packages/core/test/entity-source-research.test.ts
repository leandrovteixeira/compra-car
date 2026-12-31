import { describe, it, expect } from 'vitest';
import { validateEntitySourceResearch as validate } from '../src/agents/entity-source-research';
const scope = {
  version: 'ENTITY_SOURCE_RESEARCH_V1',
  kind: 'MM',
  id: '00000000-0000-0000-0000-000000000001',
  goal: 'PRICE_RESEARCH',
};
describe('entity research contract', () => {
  it('supports MM/MMV research without MY or product independently', () => {
    for (const kind of ['MM', 'MMV'])
      for (const goal of ['PRICE_RESEARCH', 'SPEC_RESEARCH'])
        expect(validate({ ...scope, kind, goal })).toEqual({ ...scope, kind, goal });
  });
  it('supports unresolved opportunity and product identity research without application', () => {
    expect(validate({ ...scope, kind: 'SOURCE_OPPORTUNITY', goal: 'RESOLVE_IDENTITY' }).kind).toBe(
      'SOURCE_OPPORTUNITY',
    );
    expect(validate({ ...scope, kind: 'PRODUCT', id: '1173', goal: 'MM' }).goal).toBe('MM');
  });
  it('never accepts application, fabricated product or mismatched scope', () => {
    for (const v of [
      { ...scope, productId: 0 },
      { ...scope, modelYear: 2027 },
      { ...scope, publish: false },
      { ...scope, amount: 169990 },
      { ...scope, goal: 'PRICE' },
      { ...scope, id: 'rumor' },
      { ...scope, kind: 'SOURCE_OPPORTUNITY', goal: 'PRICE_RESEARCH' },
    ])
      expect(() => validate(v)).toThrow('SCOPE_INVALID');
  });
});
