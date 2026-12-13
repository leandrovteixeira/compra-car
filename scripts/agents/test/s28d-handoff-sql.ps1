$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$box='bootsy-s28d-handoff-'+[guid]::NewGuid().ToString('N')
docker run --pull never --rm --detach --name $box --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:17 | Out-Null
if($LASTEXITCODE -ne 0){throw 'Isolated PostgreSQL failed'}
try {
  $ready=$false
  for($i=0;$i -lt 30;$i++){
    docker exec $box pg_isready -U postgres | Out-Null
    if($LASTEXITCODE -eq 0){$ready=$true;break}
    Start-Sleep -Seconds 1
  }
  if(!$ready){throw 'PostgreSQL readiness timeout'}
  foreach($file in @('scripts/agents/test/s28d-handoff-schema-fixture.sql','scripts/agents/test/s28d-handoff-fixture-functions.sql','scripts/agents/test/s28d-handoff-brand-policy-fixture.sql','supabase/migrations/20261213214652_qa_s28d_brand_mmv_canonical_handoff.sql','scripts/agents/test/s28d-handoff-atomic-proof.sql','scripts/agents/test/s28d-handoff-dispatch-proof.sql')) {
    $sql="set check_function_bodies=false;set bootsy.synthetic_fixture='s28d-handoff';"+[Environment]::NewLine+(Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root $file))
    $sql | docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1 -f -
    if($LASTEXITCODE -ne 0){throw "Fixture failed: $file"}
  }
  Write-Output 'PASS isolated PostgreSQL: canonical transaction, idempotence, receipts, MY handoff, stale/actor/pause rejection, no financial or human-review writes.'
} finally {docker stop $box | Out-Null}

