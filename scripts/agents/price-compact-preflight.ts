import { guardedOpenAiFetch } from '@compra-car/adapter-openai';
import { readFile, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { buildCompactPriceRequest } from '@compra-car/adapter-openai';

type Inputs = Parameters<typeof buildCompactPriceRequest>;
const [mode, inputFile, artifactFile, expectedHash] = process.argv.slice(2);
const sha = (wire: string) => createHash('sha256').update(wire).digest('hex');

async function main() {
  if (!inputFile || !artifactFile || !['freeze','count'].includes(mode ?? '')) throw Error('PRICE_PREFLIGHT_ARGUMENTS');
  if (mode === 'freeze') {
    const { candidates, targets, connector } = JSON.parse(await readFile(inputFile,'utf8')) as {
      candidates:Inputs[0]; targets:Inputs[1]; connector:Inputs[2];
    };
    if(!candidates.length || connector.market !== 'BR')throw Error('PRICE_PREFLIGHT_SCOPE');
    const wire = JSON.stringify(buildCompactPriceRequest(candidates,targets,connector));
    await writeFile(artifactFile,wire,{flag:'wx'});
    console.log(JSON.stringify({ requestHash:sha(wire), bytes:Buffer.byteLength(wire) }));
    return;
  }
  const wire = await readFile(inputFile,'utf8');
  const requestHash = sha(wire);
  if(process.env.APP_ENV!=='qa'||process.env.SUPABASE_URL!=='https://shfsjyjxmgwnlexmdkcs.supabase.co'||
    process.env.QA_PRICE_COUNT_AUTHORIZED!=='1'||requestHash!==expectedHash)
    throw Error('PRICE_PREFLIGHT_COUNT_NOT_AUTHORIZED');
  const {model,instructions,input,text,max_output_tokens} = JSON.parse(wire) as ReturnType<typeof buildCompactPriceRequest>;
  if(model!=='gpt-5.6-luna'||max_output_tokens!==1100)throw Error('PRICE_PREFLIGHT_PROFILE_MISMATCH');
  const key=process.env.OPENAI_PRICE_AGENT_API_KEY?.trim();
  if(!key)throw Error('PRICE_PREFLIGHT_KEY_REQUIRED');
  // Exclusive marker is created before sending. A timeout or process loss is
  // intentionally not retried with the same marker.
  await writeFile(artifactFile,JSON.stringify({requestHash,status:'ATTEMPTED'}),{flag:'wx'});
  const response=await guardedOpenAiFetch('PRICE_COUNT')('https://api.openai.com/v1/responses/input_tokens',{
    method:'POST',headers:{Authorization:'Bearer '+key,'Content-Type':'application/json'},
    body:JSON.stringify({model,instructions,input,text}),signal:AbortSignal.timeout(45000),
  });
  if(!response.ok)throw Error('PRICE_PREFLIGHT_COUNT_HTTP_'+response.status);
  const {input_tokens:raw}=await response.json() as {input_tokens:number};
  if(!Number.isSafeInteger(raw)||raw<1)throw Error('PRICE_PREFLIGHT_COUNT_INVALID');
  const inputTokens=Math.ceil(raw*1.2);
  const maximumUsd=Math.ceil(inputTokens+max_output_tokens*2.4)/1_000_000;
  const result={requestHash,status:raw<=16666?'WITHIN_ENVELOPE':'OVER_LIMIT',raw,inputTokens,maximumUsd};
  await writeFile(artifactFile,JSON.stringify(result));
  console.log(JSON.stringify(result));
  if(raw>16666)process.exitCode=1;
}

main().catch(error=>{console.error(error instanceof Error?error.message:'PRICE_PREFLIGHT_FAILED');process.exitCode=1;});
