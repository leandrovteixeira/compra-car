import { createHash } from 'node:crypto';
import { fetchSourceObservation, type SourceTransportReceipt } from './source-monitor-transport';
import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';
import { CanonicalMmvSupabaseAdapter } from '@compra-car/adapter-supabase';
import { BrandConnectorSupabaseAdapter } from '@compra-car/adapter-supabase/brand-connectors';

import {
  SourceMonitorSupabaseAdapter,
  type SourceSnapshotRow as SnapshotRow,
} from '@compra-car/adapter-supabase/source-monitor';
import {
  extractSourceDocument,
  classifySourceChange,
  officialVersionArticleLinks,
  type SourceDocument,
} from '@compra-car/core/agents';

export interface SourceMonitorResult {
  readonly checked: number;
  readonly baselined: number;
  readonly changed: number;
  readonly unavailable: number;
  readonly receipts: readonly (SourceTransportReceipt & {
    snapshotId: string | null;
    previousSnapshotId: string | null;
    evidenceState: string;
  })[];
}

function sha256(value: string | Uint8Array): string {
  return createHash('sha256').update(value).digest('hex');
}

export function normalizeSourceHtml(input: string): string {
  return input
    .replace(new RegExp('<!--[\\s\\S]*?-->', 'gu'), ' ')
    .replace(new RegExp('<script\\b[^>]*>[\\s\\S]*?<\\/script>', 'giu'), ' ')
    .replace(new RegExp('<style\\b[^>]*>[\\s\\S]*?<\\/style>', 'giu'), ' ')
    .replace(new RegExp('<svg\\b[^>]*>[\\s\\S]*?<\\/svg>', 'giu'), ' ')
    .replace(new RegExp('<noscript\\b[^>]*>[\\s\\S]*?<\\/noscript>', 'giu'), ' ')
    .replace(
      /\s(?:nonce|integrity|crossorigin|data-reactroot|data-reactid)=("[^"]*"|'[^']*'|[^\s>]+)/giu,
      ' ',
    )
    .replace(/<[^>]+>/gu, ' ')
    .replace(/&nbsp;/giu, ' ')
    .replace(/&amp;/giu, '&')
    .replace(/&#39;/giu, "'")
    .replace(/&quot;/giu, '"')
    .replace(/\s+/gu, ' ')
    .trim();
}

function isComparable(snapshot: SnapshotRow | null): boolean {
  return Boolean(
    snapshot &&
    snapshot.http_status !== null &&
    snapshot.http_status >= 200 &&
    snapshot.http_status < 400 &&
    snapshot.normalized_sha256,
  );
}

function snapshotSignature(snapshot: SnapshotRow): string {
  return isComparable(snapshot)
    ? 'hash:' + snapshot.normalized_sha256
    : 'status:' + String(snapshot.http_status ?? 599);
}

function effectiveStatusForNotModified(previous: SnapshotRow): number {
  if (previous.http_status === 304 || previous.http_status === null) return 200;
  return previous.http_status;
}

function classifyChange(previous: SnapshotRow | null, current: SnapshotRow) {
  if (!previous) return isComparable(current) ? ('FIRST_OBSERVATION' as const) : null;
  if (!isComparable(previous)) return isComparable(current) ? ('FIRST_OBSERVATION' as const) : null;
  if (!isComparable(current)) return 'SOURCE_UNAVAILABLE' as const;
  if (
    previous.semantic_document?.fingerprint !== current.semantic_document?.fingerprint &&
    current.semantic_document?.vehicles.length
  )
    return 'CONTENT_CHANGED' as const;
  if (previous.normalized_sha256 !== current.normalized_sha256) return 'CONTENT_CHANGED' as const;
  return null;
}

export async function monitorBrandSources(
  client: LegacySupabaseClient,
  brand: string,
  market = 'BR',
  options: {
    sourceUrls?: readonly string[];
    watcherModel?: string;
    maximumEntries?: number;
    technicalPriority?: boolean;
    researchModel?: string;
    onObservation?: (receipt: SourceMonitorResult['receipts'][number]) => Promise<void>;
  } = {},
): Promise<SourceMonitorResult> {
  const repository = new BrandConnectorSupabaseAdapter(client);
  const identity = await repository.resolveBrandIdentity(brand, market);
  const canonicalBrand = identity?.canonicalName ?? brand;
  const connector =
    (await repository.getActiveConnector(canonicalBrand, market)) ??
    (identity
      ? ((
          await Promise.all(
            identity.aliases.map((alias) => repository.getActiveConnector(alias, market)),
          )
        ).find(Boolean) ?? null)
      : null);

  if (!connector) throw new Error('BRAND_CONNECTOR_REQUIRED');

  const persistence = new SourceMonitorSupabaseAdapter(client, canonicalBrand, market);
  const allEntries = [
    ...new Map(connector.sourceEntries.map((entry) => [entry.url, entry])).values(),
  ];
  const permittedArticle = (url: string) =>
    options.watcherModel
      ? allEntries.find((root) => {
          if (root.type !== 'MEDIA_CENTER') return false;
          try {
            const candidate = new URL(url),
              base = new URL(root.url);
            return (
              candidate.origin === base.origin &&
              candidate.protocol === 'https:' &&
              !candidate.username &&
              !candidate.password &&
              !candidate.search &&
              !candidate.hash &&
              candidate.pathname.startsWith(base.pathname.replace(/\/$/, '') + '/news/') &&
              /^[a-zA-Z0-9_/-]+$/.test(candidate.pathname)
            );
          } catch {
            return false;
          }
        })
      : undefined;
  if (
    options.sourceUrls &&
    (!options.sourceUrls.length ||
      options.sourceUrls.length > 20 ||
      options.sourceUrls.some(
        (url) => !allEntries.some((entry) => entry.url === url) && !permittedArticle(url),
      ))
  )
    throw new Error('SOURCE_MONITOR_SCOPE_INVALID');
  const entries = options.sourceUrls
    ? options.sourceUrls.map(
        (url) =>
          allEntries.find((entry) => entry.url === url) ?? { ...permittedArticle(url)!, url },
      )
    : allEntries;
  if (options.watcherModel)
    entries.sort((a, b) => Number(b.type === 'MEDIA_CENTER') - Number(a.type === 'MEDIA_CENTER'));
  if (options.maximumEntries !== undefined) {
    if (
      !Number.isInteger(options.maximumEntries) ||
      options.maximumEntries < 1 ||
      options.maximumEntries > 20
    )
      throw Error('SOURCE_MONITOR_SCOPE_INVALID');
    if (options.technicalPriority)
      entries.sort(
        (a, b) =>
          Number(['TECHNICAL_SHEET', 'MODEL_PAGE', 'CONFIGURATOR'].includes(b.type)) -
          Number(['TECHNICAL_SHEET', 'MODEL_PAGE', 'CONFIGURATOR'].includes(a.type)),
      );
    if (options.researchModel) {
      const words = options.researchModel.toLowerCase().match(/[a-z0-9]+/gu) ?? [];
      const score = (url: string) => words.filter(w => url.toLowerCase().includes(w)).length;
      // Scheduling hint only; URL tokens never establish commercial identity/MY.
      entries.sort((a, b) => score(b.url) - score(a.url));
    }
    entries.splice(options.maximumEntries);
  }
  const knownModels = entries.some((e) => ['MODEL_PAGE', 'MEDIA_CENTER'].includes(e.type))
    ? [
        ...new Set(
          (
            await new CanonicalMmvSupabaseAdapter(client).listCanonicalMmvs({
              brand: canonicalBrand,
              market,
              status: 'ACTIVE',
            })
          ).map((m) => m.model),
        ),
      ]
    : [];
  const receipts: SourceMonitorResult['receipts'][number][] = [];
  let baselined = 0;
  let changed = 0;
  let unavailable = 0;

  for (const entry of entries) {
    const previous = await persistence.latestSnapshot(entry.url);
    const headers = new Headers({
      'user-agent': 'CompraCarSourceMonitor/1.0',
      accept: 'text/html,application/json,text/plain,application/pdf;q=0.5,*/*;q=0.1',
    });
    const needsColumns = previous?.semantic_document?.vehicles.some(
      (v) => v.locator.startsWith('price-heading:') && !v.rows,
    );
    if (
      !options.watcherModel &&
      !needsColumns &&
      previous &&
      isComparable(previous) &&
      previous.etag
    )
      headers.set('if-none-match', previous.etag);
    if (
      !options.watcherModel &&
      !needsColumns &&
      previous &&
      isComparable(previous) &&
      previous.last_modified
    )
      headers.set('if-modified-since', previous.last_modified);

    let status = 599;
    let etag: string | null = null;
    let lastModified: string | null = null;
    let contentLength: number | null = null;
    let rawHash: string | null = null;
    let normalizedHash: string | null = null;
    let semanticDocument: SourceDocument | null = null;

    const observation = await fetchSourceObservation(entry.url, headers, fetch, {
      allowedDomains: connector.allowedDomains,
    });
    const { response, bytes, receipt } = observation;
    status = receipt.httpStatus ?? 599;
    if (response) {
      etag = response.headers.get('etag');
      lastModified = response.headers.get('last-modified');
      const length = response.headers.get('content-length');
      contentLength = length && /^\d+$/u.test(length) ? Number(length) : null;
    }
    if (receipt.code) unavailable++;
    if (
      options.watcherModel &&
      entry.type === 'MEDIA_CENTER' &&
      allEntries.some((e) => e.url === entry.url) &&
      bytes &&
      bytes.length <= 3_000_000 &&
      status === 200 &&
      !receipt.code &&
      response &&
      new URL(response.url || entry.url).origin === new URL(entry.url).origin
    ) {
      const links = officialVersionArticleLinks(
        new TextDecoder().decode(bytes),
        entry.url,
        options.watcherModel,
      );
      for (const url of links)
        if (!entries.some((e) => e.url === url)) entries.push({ ...entry, url });
    }
    if (status === 304 && previous && isComparable(previous) && !receipt.code) {
      status = effectiveStatusForNotModified(previous);
      rawHash = previous.content_sha256;
      normalizedHash = previous.normalized_sha256;
      semanticDocument = previous.semantic_document ?? null;
      etag = etag ?? previous.etag;
      lastModified = lastModified ?? previous.last_modified;
      contentLength = null;
    } else if (bytes) {
      rawHash = receipt.contentSha256;
      normalizedHash = /text|html|json|xml|javascript/iu.test(receipt.contentType ?? '')
        ? sha256(normalizeSourceHtml(new TextDecoder().decode(bytes)))
        : rawHash;
    }

    if (
      bytes &&
      receipt.httpStatus !== 304 &&
      !receipt.code &&
      /html|text/iu.test(receipt.contentType ?? '')
    ) {
      semanticDocument = extractSourceDocument({
        html: new TextDecoder().decode(bytes),
        brand: canonicalBrand,
        url: entry.url,
        sourceType: entry.type,
        knownModels,
        observedAt: new Date().toISOString(),
      });
    }
    if (
      bytes &&
      bytes.length <= 8_000_000 &&
      status === 200 &&
      !receipt.code &&
      /application\/pdf/iu.test(receipt.contentType ?? '') &&
      ['TECHNICAL_SHEET', 'MEDIA_CENTER', 'OTHER_OFFICIAL', 'MODEL_PAGE'].includes(entry.type)
    ) {
      try {
        const { getDocumentProxy } = await import('unpdf');
        const pdf = await getDocumentProxy(bytes.slice());
        try {
          let text = '';
          if (pdf.numPages <= 100) {
            for (let page = 1; page <= pdf.numPages && text.length <= 300_000; page++) {
              const sheet = await pdf.getPage(page);
              const content = await sheet.getTextContent();
              text += content.items.map((item) => ('str' in item ? item.str : '')).join(' ') + '\n';
              sheet.cleanup();
            }
            text = text.trim();
            if (text && text.length <= 300_000)
              semanticDocument = {
                revision: '28G.1',
                text,
                vehicles: [],
                fingerprint: sha256(text),
              };
          }
        } finally {
          await pdf.loadingTask.destroy();
        }
      } catch {
        // Unreadable PDFs retain the transport receipt but supply no MY evidence.
        semanticDocument = null;
      }
    }
    let inserted: SnapshotRow;
    try {
      inserted = await persistence.insertSnapshot({
        market,
        brand_identity_id: identity?.id ?? null,
        brand: canonicalBrand,
        source_url: entry.url,
        source_type: entry.type,
        http_status: status,
        etag,
        last_modified: lastModified,
        content_length: contentLength,
        content_sha256: rawHash,
        normalized_sha256: normalizedHash,
        semantic_document: semanticDocument,
      });
    } catch {
      await options.onObservation?.({
        ...receipt,
        snapshotId: null,
        previousSnapshotId: previous?.id ?? null,
        evidenceState: 'SNAPSHOT_WRITE_FAILED',
      });
      throw new Error('SOURCE_MONITOR_SNAPSHOT_WRITE_FAILED');
    }

    const current = inserted;
    const safeReceipt = {
      ...receipt,
      snapshotId: current.id,
      previousSnapshotId: previous?.id ?? null,
      evidenceState:
        classifyChange(previous, current) ??
        (isComparable(current) ? 'KNOWN_EVIDENCE' : 'UNUSABLE_EVIDENCE'),
    };
    receipts.push(safeReceipt);
    await options.onObservation?.(safeReceipt);
    const pending = await persistence.pendingChange(entry.url);

    if (pending) {
      const baseline = pending.previous_snapshot_id
        ? await persistence.snapshotById(pending.previous_snapshot_id)
        : null;
      const currentSignature = snapshotSignature(current);
      const baselineSignature = baseline ? snapshotSignature(baseline) : null;
      const oldEnough = Date.now() - Date.parse(pending.detected_at) >= 5 * 60 * 1000;

      if (baselineSignature !== null && currentSignature === baselineSignature) {
        await persistence.updateEvent(pending.id, {
          confirmation_status: 'DISMISSED',
          semantic_state: 'IRRELEVANT',
          semantic_reason: 'TRANSIENT_CHANGE_REVERTED',
          handoff_status: 'DISCARDED',
        });
        continue;
      }

      // Dynamic page furniture can change between requests. Require a second
      // identical model document, including every cell and commercial condition.
      const repeatedColumns =
        previous &&
        snapshotSignature(previous) === pending.candidate_hash &&
        current.http_status === 200 &&
        previous.http_status === 200 &&
        current.semantic_document?.vehicles.some((v) => v.rows?.length) &&
        JSON.stringify(previous.semantic_document) === JSON.stringify(current.semantic_document);
      if (currentSignature === pending.candidate_hash || repeatedColumns) {
        if (!oldEnough) continue;
        const decision = classifySourceChange({
          changeType: 'CONTENT_CHANGED',
          sourceType: entry.type,
          previous: baseline?.semantic_document ?? null,
          current: current.semantic_document ?? null,
        });
        await persistence.updateEvent(pending.id, {
          confirmation_status: 'CONFIRMED',
          confirmed_at: new Date().toISOString(),
          current_snapshot_id: current.id,
          semantic_state: decision.state,
          semantic_reason: decision.reason,
        });
        changed++;
        continue;
      }

      await persistence.updateEvent(pending.id, {
        confirmation_status: 'DISMISSED',
        semantic_state: 'IRRELEVANT',
        semantic_reason: 'SUPERSEDED_TRANSIENT_OBSERVATION',
        handoff_status: 'DISCARDED',
      });

      const stableBaseline = baseline ?? previous;
      const replacementType = classifyChange(stableBaseline, current);
      if (!replacementType || replacementType === 'FIRST_OBSERVATION') continue;

      await persistence.insertEvent({
        market,
        brand_identity_id: identity?.id ?? null,
        brand: canonicalBrand,
        source_url: entry.url,
        source_type: entry.type,
        change_type: replacementType,
        previous_snapshot_id: stableBaseline?.id ?? null,
        current_snapshot_id: current.id,
        confirmation_status: 'PENDING',
        candidate_hash: currentSignature,
      });
      continue;
    }

    const changeType = classifyChange(previous, current);
    if (!changeType) continue;

    const firstObservation = changeType === 'FIRST_OBSERVATION';
    const decision = classifySourceChange({
      changeType,
      sourceType: entry.type,
      previous: previous?.semantic_document ?? null,
      current: current.semantic_document ?? null,
    });
    await persistence.insertEvent({
      market,
      brand_identity_id: identity?.id ?? null,
      brand: canonicalBrand,
      source_url: entry.url,
      source_type: entry.type,
      change_type: changeType,
      previous_snapshot_id: previous?.id ?? null,
      current_snapshot_id: current.id,
      confirmation_status: firstObservation ? 'CONFIRMED' : 'PENDING',
      candidate_hash: firstObservation ? null : snapshotSignature(current),
      confirmed_at: firstObservation ? new Date().toISOString() : null,
      semantic_state: decision.state,
      semantic_reason: decision.reason,
    });

    if (firstObservation) baselined++;
  }

  return { checked: entries.length, baselined, changed, unavailable, receipts };
}
