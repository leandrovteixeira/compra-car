import type { SupabaseClient } from '@supabase/supabase-js';
import type { SourceDocument } from '@compra-car/core/agents';

export type SourceSnapshotRow = {
  id: string;
  http_status: number | null;
  etag: string | null;
  last_modified: string | null;
  content_sha256: string | null;
  normalized_sha256: string | null;
  semantic_document?: SourceDocument | null;
};
export type PendingSourceChangeRow = {
  id: string;
  previous_snapshot_id: string | null;
  candidate_hash: string | null;
  detected_at: string;
};
const columns =
  'id,http_status,etag,last_modified,content_sha256,normalized_sha256,semantic_document';

export class SourceMonitorSupabaseAdapter {
  constructor(
    private readonly client: SupabaseClient,
    private readonly brand: string,
    private readonly market: string,
  ) {}
  async latestSnapshot(url: string): Promise<SourceSnapshotRow | null> {
    const { data, error } = await this.client
      .from('agent_source_snapshots')
      .select(columns)
      .eq('market', this.market)
      .eq('brand', this.brand)
      .eq('source_url', url)
      .order('observed_at', { ascending: false })
      .limit(1)
      .maybeSingle();
    if (error) throw Error('SOURCE_MONITOR_SNAPSHOT_READ_FAILED');
    return data as SourceSnapshotRow | null;
  }
  async snapshotById(id: string): Promise<SourceSnapshotRow | null> {
    const { data, error } = await this.client
      .from('agent_source_snapshots')
      .select(columns)
      .eq('id', id)
      .eq('brand', this.brand)
      .eq('market', this.market)
      .maybeSingle();
    if (error) throw Error('SOURCE_MONITOR_SNAPSHOT_READ_FAILED');
    return data as SourceSnapshotRow | null;
  }
  async pendingChange(url: string): Promise<PendingSourceChangeRow | null> {
    const { data, error } = await this.client
      .from('agent_source_change_events')
      .select('id,previous_snapshot_id,candidate_hash,detected_at')
      .eq('brand', this.brand)
      .eq('market', this.market)
      .eq('source_url', url)
      .eq('confirmation_status', 'PENDING')
      .order('detected_at', { ascending: false })
      .limit(1)
      .maybeSingle();
    if (error) throw Error('SOURCE_MONITOR_EVENT_READ_FAILED');
    return data as PendingSourceChangeRow | null;
  }
  async insertSnapshot(value: Record<string, unknown>): Promise<SourceSnapshotRow> {
    const { data, error } = await this.client
      .from('agent_source_snapshots')
      .insert(value)
      .select(columns)
      .single();
    if (error || !data) throw Error('SOURCE_MONITOR_SNAPSHOT_WRITE_FAILED');
    return data as SourceSnapshotRow;
  }
  async updateEvent(id: string, value: Record<string, unknown>) {
    const { error } = await this.client
      .from('agent_source_change_events')
      .update(value)
      .eq('id', id)
      .eq('brand', this.brand)
      .eq('market', this.market);
    if (error) throw Error('SOURCE_MONITOR_EVENT_WRITE_FAILED');
  }
  async insertEvent(value: Record<string, unknown>) {
    const { error } = await this.client.from('agent_source_change_events').insert(value);
    if (error) throw Error('SOURCE_MONITOR_EVENT_WRITE_FAILED');
  }
}
