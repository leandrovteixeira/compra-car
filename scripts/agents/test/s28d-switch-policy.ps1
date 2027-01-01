$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$box='bootsy-s28d-policy-'+[guid]::NewGuid().ToString('N')
docker run --pull never --rm --detach --name $box --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:17 | Out-Null
if($LASTEXITCODE -ne 0){throw 'PostgreSQL fixture failed to start'}
try {
  $ready=$false
  for($i=0;$i -lt 30;$i++){
    docker exec $box pg_isready -U postgres | Out-Null
    if($LASTEXITCODE -eq 0){$ready=$true;break}
    Start-Sleep -Seconds 1
  }
  if(!$ready){throw 'PostgreSQL readiness timeout'}
  foreach($file in @('scripts/agents/test/s28c-policy-schema-fixture.sql','supabase/migrations/20261213132852_qa_s28c_brand_operational_policy.sql','supabase/migrations/20261213133301_qa_s28c_brand_backlog_projection.sql','supabase/migrations/20261213134428_qa_s28c_replan_diagnostics.sql','supabase/migrations/20261213181007_qa_s28d_simple_policies_dispatch.sql','scripts/agents/test/s28d-switch-policy.sql')) {
    $sql='set check_function_bodies=false;' + [Environment]::NewLine + (Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root $file))
    if($file -eq 'scripts/agents/test/s28d-switch-policy.sql') { $sql | docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1 -f - }
    else { $sql | docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1 --single-transaction -f - }
    if($LASTEXITCODE -ne 0){throw "SQL failed: $file"}
  }
  Write-Output 'S28D SQL policy, actor, revision, precedence, matrix, limits and ACL proofs passed (synthetic, rollback).'
  @'
insert into public.profiles(id,status,role) values('10000000-0000-4000-8000-000000000001','active','admin');
insert into public.qa_budget_policy(singleton,enabled) values(true,false);
insert into public.brand_connector_targets(brand) values('Volkswagen');
insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,reason)
values('DISABLED',true,10,1,.5,1,1,'{}','Synthetic concurrent baseline');
'@ | docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1
  if($LASTEXITCODE -ne 0){throw 'Concurrent fixture seed failed'}
  $revision=('select max(version) from public.qa_execution_policy_revisions;' | docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1).Trim()
  if($revision -notmatch '^[0-9]+$'){throw 'Invalid fixture revision'}
  $query="begin; set local role service_role; select public.qa_s28_edit_brand_control($revision,'10000000-0000-4000-8000-000000000001','Volkswagen',true,'WATCH',array['FIPE_DISCOVERY']); select pg_sleep(0.2); commit;"
  $sessions=@(1..2 | ForEach-Object { Start-Job -ArgumentList $box,$query -ScriptBlock { param($target,$statement) $statement | docker exec -i $target psql -U postgres -XqAt -v ON_ERROR_STOP=1 2>&1 } })
  try {
    $results=@($sessions | Receive-Job -Wait)
    $count=('select count(*) from public.qa_execution_policy_revisions;' | docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1).Trim()
    if($count -ne '2' -or ($results -join ' ') -notmatch 'COST_POLICY_STALE'){throw 'Concurrent edit did not produce exactly one commit and one stale rejection'}
    Write-Output 'Two actual PostgreSQL sessions: one committed brand revision, one stale rejection.'
  } finally { $sessions | Remove-Job -Force }
} finally {docker stop $box | Out-Null}





