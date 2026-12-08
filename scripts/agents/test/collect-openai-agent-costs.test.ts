import {describe,expect,it,vi} from 'vitest';
import {costRows,fetchOrganizationBuckets,minuteRows} from '../collect-openai-agent-costs';

const start=Date.parse('2026-12-07T00:00:00Z')/1000;
describe('OpenAI organization financial collector',()=>{
  it('keeps minute usage separate from billed daily cost',()=>{
    const usage=minuteRows([{start_time:start,end_time:start+60,results:[
      {api_key_id:'key-brand-1',project_id:'proj-qa',model:'gpt-5.6-luna',
        input_tokens:1000,output_tokens:200,input_cached_tokens:300,num_model_requests:1},
    ]}]);
    expect(usage[0]).toMatchObject({api_key_id:'key-brand-1',input_tokens:1000,
      output_tokens:200,cached_input_tokens:300,requests:1});
    expect(usage[0]).not.toHaveProperty('confirmed_usd');
    const costs=costRows([{start_time:start,end_time:start+86400,results:[
      {api_key_id:'key-brand-1',project_id:'proj-qa',amount:{currency:'usd',value:0.02}},
      {api_key_id:'key-brand-1',project_id:'proj-qa',amount:{currency:'usd',value:0.03}},
    ]}]);
    expect(costs).toHaveLength(1);
    expect(costs[0].confirmed_usd).toBeCloseTo(0.05);
    expect(costs[0]).not.toHaveProperty('job_id');
  });
  it('rejects wrong time buckets, non-USD and negative values',()=>{
    expect(()=>minuteRows([{start_time:start,end_time:start+3600,results:[{}]}]))
      .toThrow('OPENAI_USAGE_WRONG_BUCKET');
    expect(()=>costRows([{start_time:start,end_time:start+86400,
      results:[{amount:{currency:'eur',value:1}}]}])).toThrow('OPENAI_COST_NOT_USD');
    expect(()=>costRows([{start_time:start,end_time:start+86400,
      results:[{amount:{currency:'usd',value:-1}}]}])).toThrow('OPENAI_COST_INVALID_AMOUNT');
  });
  it('preserves source pagination and grouping throughout',async()=>{
    const fetcher=vi.fn()
      .mockResolvedValueOnce({ok:true,json:async()=>({data:[],has_more:true,next_page:'p2'})})
      .mockResolvedValueOnce({ok:true,json:async()=>({data:[],has_more:false})});
    await fetchOrganizationBuckets(fetcher as unknown as typeof fetch,'test-admin',
      'usage/completions',start,start+86400);
    expect(fetcher).toHaveBeenCalledTimes(2);
    const first=new URL(String(fetcher.mock.calls[0][0]));
    const second=new URL(String(fetcher.mock.calls[1][0]));
    expect(first.searchParams.getAll('group_by')).toEqual(['api_key_id','project_id','model']);
    expect(first.searchParams.get('bucket_width')).toBe('1m');
    expect(second.searchParams.get('page')).toBe('p2');
  });
  it('fails closed when pagination loops',async()=>{
    const fetcher=vi.fn().mockResolvedValue({ok:true,
      json:async()=>({data:[],has_more:true,next_page:'same'})});
    await expect(fetchOrganizationBuckets(fetcher as unknown as typeof fetch,
      'test-admin','costs',start,start+86400)).rejects.toThrow('OPENAI_ORG_USAGE_INVALID_PAGINATION');
  });
  it('recovers after throttling and a timeout',async()=>{
    const fetcher=vi.fn()
      .mockResolvedValueOnce(new Response(null,{status:429}))
      .mockRejectedValueOnce(new DOMException('Timeout','TimeoutError'))
      .mockResolvedValueOnce(Response.json({data:[],has_more:false}));
    await expect(fetchOrganizationBuckets(fetcher,'test-admin','costs',start,start+86400))
      .resolves.toEqual([]);
    expect(fetcher).toHaveBeenCalledTimes(3);
  });
});
