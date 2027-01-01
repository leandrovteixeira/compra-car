param([Parameter(Mandatory=$true)][string]$BackendWorktree,[scriptblock]$BrowserCheck)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$backend=(Resolve-Path -LiteralPath $BackendWorktree).Path
$prefix=if($BrowserCheck){'bootsy-s28c-browser-'}else{'bootsy-s28c-pg17-'}
$container=$prefix+[guid]::NewGuid().ToString('N')

function Invoke-Fixture([string]$Path) {
  Get-Content -Raw -Encoding UTF8 -LiteralPath $Path |
    docker exec -i $container psql -U postgres -X -qAt -v ON_ERROR_STOP=1
  if($LASTEXITCODE -ne 0){throw "PostgreSQL fixture failed: $Path"}
}
function Invoke-LocalSql([string]$Query) {
  $Query | docker exec -i $container psql -U postgres -X -qAt -v ON_ERROR_STOP=1
  if($LASTEXITCODE -ne 0){throw 'Local SQL failed'}
}

docker run --pull never --rm --detach --name $container --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:17 | Out-Null
if($LASTEXITCODE -ne 0){throw 'Could not start disposable PostgreSQL 17'}
try {
  $ready=$false
  for($i=0;$i -lt 25;$i++){
    docker exec $container pg_isready -h 127.0.0.1 -U postgres | Out-Null
    if($LASTEXITCODE -eq 0){$ready=$true;break}
    Start-Sleep -Seconds 1
  }
  if(!$ready){throw 'Disposable PostgreSQL did not finish initialization'}
  foreach($file in @(
    'scripts/agents/test/s28-postgres-fixture.sql',
    'supabase/migrations/20261009180000_sprint_22_5_agent_spend_budget.sql',
    'supabase/migrations/20261029192400_sprint_26_qa_spend_reconciliation.sql',
    'supabase/migrations/20261208160000_qa_agent_budget_job_ledger.sql',
    'supabase/migrations/20261208181000_qa_s28_budget_control.sql',
    'supabase/migrations/20261208183000_qa_s28_execution_policies.sql',
    'supabase/migrations/20261208184500_qa_s28_financial_baseline.sql',
    'supabase/migrations/20261208190000_qa_s28_global_ai_gate.sql'
  )){Invoke-Fixture (Join-Path $backend $file)}
  Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root 'supabase/migrations/20261211160000_qa_s28c_flight_policy_edit.sql') |
    docker exec -i $container psql -U postgres -X -qAt -v ON_ERROR_STOP=1 --single-transaction -f -
  if($LASTEXITCODE -ne 0){throw 'Flight policy migration failed'}
  if($BrowserCheck){
    Invoke-LocalSql 'alter role service_role bypassrls;'
    Invoke-LocalSql "insert into profiles values('10000000-0000-4000-8000-000000000001','active','admin');"
    & $BrowserCheck $container $root
    return
  }
  Invoke-Fixture (Join-Path $root 'scripts/agents/test/s28c-flight-policy.sql')

  Invoke-LocalSql "insert into profiles values('00000000-0000-0000-0000-000000000011','active','admin');"
  $edit=@"
select qa_s28_edit_flight_policy(1,'00000000-0000-0000-0000-000000000011','Parallel edit fixture','{"mode":"SHADOW","paused":true}');
"@
  $jobs=@(1..2 | ForEach-Object {
    Start-Job -ArgumentList $container,$edit -ScriptBlock {
      param($box,$statement)
      ("begin; " + $statement + " select pg_sleep(1); commit;") |
        docker exec -i $box psql -U postgres -X -qAt -v ON_ERROR_STOP=1 2>&1
    }
  })
  try {
    $results=@($jobs | Receive-Job -Wait)
    $revisions=Invoke-LocalSql 'select count(*) from qa_execution_policy_revisions;'
    if($revisions -ne '2' -or ($results -join " ") -notmatch 'COST_POLICY_STALE'){
      throw "Concurrent revisions did not resolve to one winner and one stale request: $results"
    }
    Write-Output 'Two sessions editing revision 1: one commit and one stale rejection.'
  } finally { $jobs | Remove-Job -Force }
} finally {
  docker stop $container | Out-Null
}
