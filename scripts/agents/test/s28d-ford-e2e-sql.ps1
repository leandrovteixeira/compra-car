$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$box='bootsy-ford-e2e-'+[guid]::NewGuid().ToString('N')
docker run --pull never --rm --detach --name $box --network none -e POSTGRES_HOST_AUTH_METHOD=trust postgres:17 | Out-Null
if($LASTEXITCODE -ne 0){throw 'Isolated PostgreSQL failed'}
try {
  for($i=0;$i -lt 30;$i++) {docker exec $box pg_isready -U postgres | Out-Null;if($LASTEXITCODE -eq 0){break};Start-Sleep -Seconds 1}
  foreach($file in @('scripts/agents/test/s28d-handoff-schema-fixture.sql','scripts/agents/test/s28d-handoff-fixture-functions.sql',
    'scripts/agents/test/s28d-handoff-brand-policy-fixture.sql','scripts/agents/test/s28d-ford-e2e-schema-fixture.sql',
    'supabase/migrations/20261214000039_qa_s28d_ford_e2e.sql','scripts/agents/test/s28d-ford-e2e-proof.sql')) {
    $sql="set check_function_bodies=false;set bootsy.synthetic_fixture='s28d-handoff';"+[Environment]::NewLine+(Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root $file))
    $sql | docker exec -i $box psql -U postgres -XqAt -v ON_ERROR_STOP=1 -f -
    if($LASTEXITCODE -ne 0){throw "Fixture failed: $file"}
  }
} finally {docker stop $box | Out-Null}
