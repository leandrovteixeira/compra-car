import {describe,expect,it,vi} from 'vitest';
import {
  agentPilotBudgetKey,needsAgentBudget,reserveAgentPilotBudget,
  finishAgentPilotBudget,GWM_PILOT_RESERVATION_USD,
} from '../agent-pilot-budget';
const job=(type:string,input:Record<string,string>={})=>({
  job_type:type,market:'BR',brand:'GWM',input,
});
describe('Sprint 26 GWM capped pilot',()=>{
  it('sets a conservative $2 reservation for every paid brand agent',()=>{
    expect(GWM_PILOT_RESERVATION_USD).toBe(2);
    expect(agentPilotBudgetKey(job('BRAND_CONNECTOR'))).toBe('qa:BR:GWM:BRAND_CONNECTOR');
    expect(agentPilotBudgetKey(job('MMV_DISCOVERY'))).toBe('qa:BR:GWM:MMV_DISCOVERY');
    expect(agentPilotBudgetKey(job('PRODUCT_YEAR'))).toBe('qa:BR:GWM:PRODUCT_YEAR');
    expect(agentPilotBudgetKey(job('PRICE_INTELLIGENCE'))).toBe('qa:BR:GWM:PRICE_INTELLIGENCE');
  });
  it('charges no reservation for deterministic Price or reused MY run',()=>{
    expect(needsAgentBudget(job('PRICE_INTELLIGENCE'),{})).toBe(false);
    expect(needsAgentBudget(job('PRICE_INTELLIGENCE',{provider:'source-first'}),{PRICE_AGENT_LLM_ENABLED:'1'})).toBe(false);
    expect(needsAgentBudget(job('PRICE_INTELLIGENCE'),{PRICE_AGENT_LLM_ENABLED:'1'})).toBe(true);
    expect(needsAgentBudget(job('PRODUCT_YEAR',{parentRunId:'prior-mmv-id'}),{})).toBe(false);
    expect(needsAgentBudget(job('PRODUCT_YEAR',{provider:'reused-evidence'}),{})).toBe(false);
    expect(needsAgentBudget(job('PRODUCT_YEAR'),{})).toBe(true);
    expect(needsAgentBudget(job('SOURCE_MONITOR'),{})).toBe(false);
    expect(needsAgentBudget(job('MMV_DISCOVERY'),{})).toBe(true);
  });
  it('requires DB reservation prior to dispatch and conservatively holds reserve',async()=>{
    const rpc=vi.fn(async(name:string)=>({
      data:name==='agent_spend_reserve_remaining'
        ?{id:'reserved-id',reservedUsd:1.99}:null,error:null,
    }));
    const c={rpc};
    const r=await reserveAgentPilotBudget(c,job('BRAND_CONNECTOR'));
    expect(r).toMatchObject({id:'reserved-id',reservedUsd:1.99});
    expect(rpc).toHaveBeenCalledWith('agent_spend_reserve_remaining',{
      p_budget_key:'qa:BR:GWM:BRAND_CONNECTOR',p_model:'BRAND_CONNECTOR',
      p_max_amount_usd:2,
    });
    await finishAgentPilotBudget(c,r);
    expect(rpc).toHaveBeenCalledWith('agent_spend_complete',{
      p_id:'reserved-id',p_usage_known:false,
    });
  });
  it('rejects an invalid or too-small reservation response',async()=>{
    for(const data of [null,{id:'test',reservedUsd:0},{id:'test',reservedUsd:2.5}]){
      const c={rpc:vi.fn(async()=>({data,error:null}))};
      await expect(reserveAgentPilotBudget(c,job('BRAND_CONNECTOR')))
        .rejects.toThrow('COST_ADMISSION_FAILED');
    }
  });
  it('fails closed on missing budget or exhausted capacity',async()=>{
    for(const code of ['COST_BUDGET_NOT_CONFIGURED','COST_BUDGET_EXHAUSTED']){
      const c={rpc:vi.fn(async()=>({data:null,error:{message:code}}))};
      await expect(reserveAgentPilotBudget(c,job('MMV_DISCOVERY'))).rejects.toThrow(code);
    }
  });
  it('rejects invalid scope instead of dispatching an unknown paid job',()=>{
    expect(agentPilotBudgetKey(job('SPEC_INTELLIGENCE'))).toBe('qa:BR:GWM:SPEC_INTELLIGENCE');
    expect(()=>agentPilotBudgetKey({job_type:'MMV_DISCOVERY',market:'USA',brand:'GWM'}))
      .toThrow('COST_INVALID_SCOPE');
  });
  it('binds admission and closing to the worker job',async()=>{
    const rpc=vi.fn(async(name:string)=>({
      data:name==='qa_agent_spend_admit_job'?{id:'reservation',reservedUsd:2}:'UNKNOWN',
      error:null,
    }));
    const reservation=await reserveAgentPilotBudget({rpc},{...job('BRAND_CONNECTOR'),id:'job-id'});
    expect(rpc).toHaveBeenCalledWith('qa_agent_spend_admit_job',{
      p_job_id:'job-id',p_budget_key:'qa:BR:GWM:BRAND_CONNECTOR',
      p_model:'BRAND_CONNECTOR',p_max_amount_usd:2,
    });
    await finishAgentPilotBudget({rpc},reservation);
    expect(rpc).toHaveBeenLastCalledWith('qa_agent_spend_close_job',{p_id:'reservation'});
  });
  it('rejects a duplicate admitted job before it can call the provider',async()=>{
    const rpc=vi.fn(async()=>({data:null,error:{message:'COST_JOB_ALREADY_ADMITTED'}}));
    await expect(reserveAgentPilotBudget({rpc},{...job('BRAND_CONNECTOR'),id:'job-id'}))
      .rejects.toThrow('COST_JOB_ALREADY_ADMITTED');
  });
  it('fails closed before reserving when no execution envelope fits the opt-in contract',async()=>{
    vi.stubEnv('QA_S28_BUDGET_CONTROL','1');
    try{
      const rpc=vi.fn(async()=>({data:null,error:null}));
      for(const candidate of [job('BRAND_CONNECTOR'),job('MMV_DISCOVERY'),job('PRODUCT_YEAR'),
        job('SPEC_INTELLIGENCE'),job('PRICE_INTELLIGENCE',{provider:'compact-match'})]){
        await expect(reserveAgentPilotBudget({rpc},{...candidate,id:'job-id'}))
          .rejects.toThrow('COST_EXECUTION_ENVELOPE_UNPROVEN');
      }
      expect(rpc).not.toHaveBeenCalled();
    }finally{
      vi.unstubAllEnvs();
    }
  });
});
