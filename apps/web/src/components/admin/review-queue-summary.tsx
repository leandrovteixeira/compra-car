import type { ReviewInboxRow } from '@/application/admin/agent-review-inbox';

/** The operator summary contains current business evidence only, never discovery diagnostics. */
export function ReviewQueueSummary({
  row,
  expanded,
  onReview,
}: {
  row: ReviewInboxRow;
  expanded: boolean;
  onReview: () => void;
}) {
  const price = row.priceReview;
  const day = (value: string | null | undefined) => value?.split('-').reverse().join('/');
  const validity = price?.startsOn
    ? [day(price.startsOn), day(price.endsOn)].filter(Boolean).join(' a ')
    : price?.endsOn
      ? 'Até ' + day(price.endsOn)
      : '—';
  return (
    <div className="grid items-start gap-3 text-sm sm:grid-cols-[2fr_1fr_1fr_1fr_auto]">
      <p className="font-semibold">
        {[row.brand, row.model, row.version].filter(Boolean).join(' · ')}
        {price?.identity || row.sourceValidity ? (
          <span className="block text-xs">
            MY {price?.identity?.modelYear ?? row.sourceValidity?.modelYear}
          </span>
        ) : null}
      </p>
      <p>{row.specDisplayValue ?? row.fipeCandidate?.code ?? '—'}</p>
      <p>{validity}</p>
      {row.primaryEvidenceUrl ? (
        <a
          href={row.primaryEvidenceUrl}
          target="_blank"
          rel="noopener noreferrer"
          className="break-all underline"
        >
          Fonte
        </a>
      ) : (
        <span>—</span>
      )}
      <button
        type="button"
        className="ui-button ui-button--secondary"
        aria-expanded={expanded}
        onClick={onReview}
      >
        Revisar
      </button>
    </div>
  );
}
