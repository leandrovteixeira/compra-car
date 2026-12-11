param([Parameter(Mandatory=$true)][string]$BackendWorktree,[switch]$BatchCheck,[switch]$RecoveryCheck)
$ErrorActionPreference='Stop'
$backend=(Resolve-Path -LiteralPath $BackendWorktree).Path
$callback={
  param($container,$root)
  function LoadSql([string]$file) {
    Get-Content -Raw -Encoding UTF8 -LiteralPath $file |
      docker exec -i $container psql -U postgres -XqAt -v ON_ERROR_STOP=1 --single-transaction -f -
    if($LASTEXITCODE -ne 0){throw "Fixture failed: $file"}
  }
  foreach($file in @(
    'scripts/agents/test/s28b-dispatch-fixture.sql',
    'supabase/migrations/20261031162000_s26_my_pending_fipe_mapping_gate.sql',
    'supabase/migrations/20261102211200_qa_fix_fipe_dispatch_alias.sql',
    'supabase/migrations/20261209160000_qa_s28b_planner_dispatch.sql'
  )){LoadSql (Join-Path $backend $file)}
  @'
alter table public.agent_runs add column run_mode text;
alter table public.agent_jobs add column created_at timestamptz default now();
create table public.watcher_schedule_jobs(id uuid,status text,window_utc timestamptz,claimed_at timestamptz);
create table public.watcher_sources(id text,definition jsonb,config_version bigint);
create table public.watcher_source_state(source_id text,lease_token uuid,lease_owner text,lease_expires_at timestamptz,
  consecutive_failures integer,last_failure_code text,state_version bigint);
'@ | docker exec -i $container psql -U postgres -XqAt -v ON_ERROR_STOP=1
  if($LASTEXITCODE -ne 0){throw 'Watcher and NG fixture failed'}
  LoadSql (Join-Path $root 'supabase/migrations/20261211190000_qa_s28_agent_controls_fipe_pilot.sql')
  Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root 'scripts/agents/test/s28-agent-controls.sql') |
    docker exec -i $container psql -U postgres -XqAt -v ON_ERROR_STOP=1
  if($LASTEXITCODE -ne 0){throw 'Agent controls transaction failed'}
  if($BatchCheck){
    LoadSql (Join-Path $root 'supabase/migrations/20261211195000_qa_s28b_deterministic_fipe_batch.sql')
    Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root 'scripts/agents/test/s28-fipe-batch.sql') |
      docker exec -i $container psql -U postgres -XqAt -v ON_ERROR_STOP=1
    if($LASTEXITCODE -ne 0){throw 'Autonomous batch transaction failed'}
    $claims=1..2 | ForEach-Object {
      Start-Job -ArgumentList $container -ScriptBlock {
        param($box)
        "select id from public.claim_next_agent_job();" |
          docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1
        if($LASTEXITCODE -ne 0){throw 'Concurrent FIPE claim failed'}
      }
    }
    try {
      $claimed=@($claims | Receive-Job -Wait)
      if($claimed.Count -ne 1 -or $claimed[0] -notmatch '^[a-f0-9-]{36}$'){
        throw "Concurrent FIPE claims produced unexpected output: $claimed"
      }
      'Two connections contending for the autonomous batch produced a single claim.'
    } finally {
      $claims | Remove-Job -Force
    }
    if($RecoveryCheck){
      LoadSql (Join-Path $root 'supabase/migrations/20261211201500_qa_s28b_fipe_transient_recovery.sql')
      Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root 'scripts/agents/test/s28-fipe-recovery.sql') |
        docker exec -i $container psql -U postgres -XqAt -v ON_ERROR_STOP=1
      if($LASTEXITCODE -ne 0){throw 'FIPE recovery transaction failed'}
    }
  }
}.GetNewClosure()
& (Join-Path $PSScriptRoot 's28c-flight-policy.ps1') -BackendWorktree $backend -BrowserCheck $callback
