// The BR FIPE manufacturer list uses a combined short and long label.
export function matchesFipeBrand(request: string, provider: string) {
  if (['volkswagen', 'vw'].includes(request)) {
    return ['vw', 'volkswagen', 'vw volkswagen', 'volkswagen vw'].includes(provider);
  }
  return (
    provider === request || provider.startsWith(request + ' ') || request.startsWith(provider + ' ')
  );
}
