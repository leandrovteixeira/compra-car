param([string]$Container = 'bootsy-s28-pg17')
$ErrorActionPreference = 'Stop'
function Invoke-FixtureSql([string]$Sql) {
  $result = $Sql | docker exec -i $Container psql -U postgres -X -qAt -v ON_ERROR_STOP=1
  if ($LASTEXITCODE -ne 0) { throw 'Fixture SQL failed' }
  return $result
}

Invoke-FixtureSql @'
insert into qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,reason)
values('SUPERVISED',false,100,0.5,1,3,1,'{}','Concurrent balance fixture');
insert into agent_jobs(id,job_type,status,market,brand)
select ('00000000-0000-0000-0000-00000000000'||n)::uuid,agent,'RUNNING','BR','Fixture'
from (values (1,'PRICE_INTELLIGENCE'),(2,'BRAND_CONNECTOR'),(3,'SPEC_INTELLIGENCE')) x(n,agent);
insert into agent_spend_budgets(budget_key,cap_usd)
select 'qa:BR:FIXTURE:'||job_type,2 from agent_jobs;
update qa_budget_policy set enabled=true,pilot_brand='Fixture';
'@

function Invoke-ConcurrentAdmission($Number, $Agent) {
  $sql = "begin; select qa_s28_admit_job('00000000-0000-0000-0000-00000000000$Number','qa:BR:FIXTURE:$Agent','$Agent',.5); select pg_sleep(1); commit;"
  Start-Job -ArgumentList $Container,$sql -ScriptBlock {
    param($TestContainer,$TestSql)
    $TestSql | docker exec -i $TestContainer psql -U postgres -X -qAt -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw 'Concurrent session failed' }
  }
}

function Read-ConcurrentAdmissions($Sessions) {
  $output = $Sessions | Receive-Job -Wait -AutoRemoveJob
  @($output | Where-Object { $_ -match '^\{' } | ForEach-Object { $_ | ConvertFrom-Json })
}

$different = Read-ConcurrentAdmissions @(
  (Invoke-ConcurrentAdmission 1 'PRICE_INTELLIGENCE'),
  (Invoke-ConcurrentAdmission 2 'BRAND_CONNECTOR'),
  (Invoke-ConcurrentAdmission 3 'SPEC_INTELLIGENCE')
)
if (@($different | Where-Object id).Count -ne 1 -or
    @($different | Where-Object blocked -eq 'COST_BUDGET_EXHAUSTED').Count -ne 2) {
  throw "Global balance violated: $($different | ConvertTo-Json -Compress)"
}
 $winner = $different | Where-Object id | Select-Object -First 1
 $jobNumber = Invoke-FixtureSql "select right(job_id::text,1) from agent_spend_reservations where id='$($winner.id)';"
 $agent = Invoke-FixtureSql "select model from agent_spend_reservations where id='$($winner.id)';"
Invoke-FixtureSql "select qa_agent_spend_close_job(id) from agent_spend_reservations where status='PENDING';"
$duplicate = Read-ConcurrentAdmissions @(
  (Invoke-ConcurrentAdmission $jobNumber $agent),
  (Invoke-ConcurrentAdmission $jobNumber $agent),
  (Invoke-ConcurrentAdmission $jobNumber $agent)
)
$count = Invoke-FixtureSql "select count(*) from agent_spend_reservations;"
if ($count -ne 1 -or @($duplicate | Where-Object blocked -eq 'COST_JOB_ALREADY_ADMITTED').Count -ne 3) {
  throw 'Duplicate admission detected'
}
'Three independent connections: global balance and duplicate protection passed.'
