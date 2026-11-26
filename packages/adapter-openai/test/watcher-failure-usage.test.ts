import {beforeEach,describe,expect,it,vi} from 'vitest';
const {create}=vi.hoisted(()=>({create:vi.fn()}));
vi.mock('openai',()=>({default:class {responses={create};}}));
import {extractWatcherNewsWithOpenAi} from '../src/watcher-news-extraction';
import {extractWatcherLaunchesWithOpenAi} from '../src/watcher-launch-extraction';

const input={apiKey:'offline-only',model:'gpt-5.4-mini' as const,text:'MG confirma novo modelo'};
const usage={input_tokens:120,output_tokens:40};
const known={inputTokens:120,outputTokens:40};

describe('Watcher usage before fail-closed output validation (mock provider only)',()=>{
 beforeEach(()=>create.mockReset());
 it('observes usage even if news evidence is rejected',async()=>{
  create.mockResolvedValue({status:'completed',usage,output_text:JSON.stringify({events:[
   {category:'NEW_MODEL',brand:'MG',model:null,version:null,market:'UNKNOWN',
    evidence:'invented quote',uncertain:false},
  ]})});
  const onUsage=vi.fn();
  await expect(extractWatcherNewsWithOpenAi({...input,onUsage})).rejects.toThrow('WATCHER_AI_EVIDENCE_INVALID');
  expect(onUsage).toHaveBeenCalledExactlyOnceWith(known);
  expect(create).toHaveBeenCalledTimes(1);
 });
 it('observes usage even if launch output is invalid',async()=>{
  create.mockResolvedValue({status:'completed',usage,output_text:JSON.stringify({launches:null})});
  const onUsage=vi.fn();
  await expect(extractWatcherLaunchesWithOpenAi({...input,onUsage})).rejects.toThrow('WATCHER_LAUNCH_AI_INVALID_OUTPUT');
  expect(onUsage).toHaveBeenCalledExactlyOnceWith(known);
  expect(create).toHaveBeenCalledTimes(1);
 });
 it('preserves the successful news result and does not double count',async()=>{
  create.mockResolvedValue({status:'completed',usage,output_text:'{"events":[]}'});
  const onUsage=vi.fn();
  await expect(extractWatcherNewsWithOpenAi({...input,onUsage})).resolves.toEqual({events:[],...known});
  expect(onUsage).toHaveBeenCalledExactlyOnceWith(known);
 });
 it('preserves the successful launch result',async()=>{
  create.mockResolvedValue({status:'completed',usage,output_text:'{"launches":[]}'});
  const onUsage=vi.fn();
  await expect(extractWatcherLaunchesWithOpenAi({...input,onUsage})).resolves.toEqual({launches:[],rejected:0,...known});
  expect(onUsage).toHaveBeenCalledExactlyOnceWith(known);
 });
 it('does not invent usage when the provider fails without a response',async()=>{
  const failure=new Error('mock transport failure');
  create.mockImplementation(async()=>{throw failure;});
  const onUsage=vi.fn();
  const result=await extractWatcherNewsWithOpenAi({...input,onUsage}).then(
   ()=>({ok:true}),error=>({ok:false,error}),
  );
  expect(result).toEqual({ok:false,error:failure});
  expect(onUsage).not.toHaveBeenCalled();
  expect(create).toHaveBeenCalledTimes(1);
 });
 it('does not invent usage when an incomplete response has no usage',async()=>{
  create.mockResolvedValue({status:'incomplete',output_text:''});
  const onUsage=vi.fn();
  await expect(extractWatcherLaunchesWithOpenAi({...input,onUsage})).rejects.toThrow('WATCHER_LAUNCH_AI_INCOMPLETE');
  expect(onUsage).not.toHaveBeenCalled();
 });
});
