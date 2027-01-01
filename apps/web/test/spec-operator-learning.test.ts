import { describe, expect, it } from 'vitest';
import { allowsOperatorSpecLearning } from '../src/application/admin/spec-operator-learning';

const document = {
  source: 'document' as const, kind: 'binary', ambiguous: false,
  selectedSpecId: 268, verifiedConfiguratorAliasSpecId: null,
};
const configurator = {
  ...document, source: 'configurator' as const, verifiedConfiguratorAliasSpecId: 268,
};

describe('Spec operator learning availability', () => {
  it('preserves unambiguous document learning and rejects ambiguous values or scale options', () => {
    expect(allowsOperatorSpecLearning(document)).toBe(true);
    expect(allowsOperatorSpecLearning({ ...document, ambiguous: true })).toBe(false);
    expect(allowsOperatorSpecLearning({ ...document, kind: 'scale' })).toBe(false);
  });

  it('requires the exact server-verified target for configurator learning', () => {
    expect(allowsOperatorSpecLearning(configurator)).toBe(true);
    expect(allowsOperatorSpecLearning({ ...configurator, verifiedConfiguratorAliasSpecId: null })).toBe(false);
    expect(allowsOperatorSpecLearning({ ...configurator, selectedSpecId: 269 })).toBe(false);
    expect(allowsOperatorSpecLearning({ ...configurator, ambiguous: true })).toBe(false);
  });
});
