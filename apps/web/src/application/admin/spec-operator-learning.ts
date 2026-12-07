export function allowsOperatorSpecLearning(input: {
  source: 'document' | 'configurator';
  kind: string | null;
  ambiguous: boolean;
  selectedSpecId: number | undefined;
  verifiedConfiguratorAliasSpecId: number | null;
}): boolean {
  return Boolean(input.selectedSpecId) && (input.kind === 'numeric' || input.kind === 'binary')
    && !input.ambiguous && (input.source === 'document'
      || input.selectedSpecId === input.verifiedConfiguratorAliasSpecId);
}
