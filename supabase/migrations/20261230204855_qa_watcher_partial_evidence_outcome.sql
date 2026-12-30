CREATE OR REPLACE FUNCTION public.qa_watcher_apply_flight(j agent_jobs, rid uuid, assessment text, i integer, o integer, cost numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c jsonb;e jsonb;v_events jsonb:='[]';rejected integer:=0;valid boolean;v text;rev uuid:=(j.input->>'watcherRevisionId')::uuid;
begin
 c:=public.qa_watcher_flight_candidate(rev,j.brand);
 if c is null or c->>'hash'<>j.input->>'hash' then raise exception 'WATCHER_SOURCE_CHANGED';end if;
 if jsonb_typeof(assessment::jsonb->'events') is distinct from 'array'
 or jsonb_array_length(assessment::jsonb->'events')>3 then raise exception 'WATCHER_EVENTS_INVALID';end if;
 for e in select value from jsonb_array_elements(assessment::jsonb->'events') loop
  valid:=jsonb_typeof(e)='object' and e->>'category' in('NEW_MODEL','NEW_VERSION','MODEL_YEAR','POWERTRAIN','FACELIFT','MSRP','PROMOTION','MARKET_ENTRY','INDUSTRIAL','CORPORATE','EDUCATIONAL','OTHER')
   and jsonb_typeof(e->'uncertain')='boolean' and e->>'market' in('BR','FOREIGN','UNKNOWN')
   and length(e->>'evidence') between 10 and 1000 and position(e->>'evidence' in c->>'sourceText')>0;
  foreach v in array array['brand','model','version'] loop
   valid:=coalesce(valid,false) and (e->v='null'::jsonb or (jsonb_typeof(e->v)='string' and length(btrim(e->>v)) between 1 and 200
    and position(lower(e->>v) in lower(c->>'sourceText'))>0));
  end loop;
  if e->>'brand' is not null then valid:=valid and c->'brands' ? public.qa_s28f_key(e->>'brand');end if;
  if e->>'market'='BR' and c->>'sourceText' !~* '(^|[^[:alpha:]])(brasil|brazil|brasileir[oa]s?)([^[:alpha:]]|$)' then
   e:=e||'{"market":"UNKNOWN","uncertain":true}'::jsonb;
  end if;
  if coalesce(valid,false) then v_events:=v_events||jsonb_build_array(jsonb_build_object(
   'category',e->'category','brand',e->'brand','model',e->'model','version',e->'version',
   'market',e->'market','evidence',e->'evidence','uncertain',e->'uncertain'));else rejected:=rejected+1;end if;
 end loop;
 update public.watcher_ai_revision_jobs set state='COMPLETED',finished_at=now(),events=v_events,launches='[]',
  rejected_claims=rejected,input_tokens=i,output_tokens=o,estimated_cost_usd=cost
 where revision_id=rev and worker_job_id=j.id and state='RUNNING';
 if not found then raise exception 'WATCHER_ANALYSIS_CLAIM_CHANGED';end if;
 update public.qa_watcher_flight_state set state=case when rejected>0 then 'INVESTIGATING' else 'COMPLETED' end,reason=case when rejected>0 then 'INSUFFICIENT_LITERAL_EVIDENCE' when jsonb_array_length(v_events)>0 then 'VERIFIED_LITERAL_EVENTS' else 'VERIFIED_NO_ACTIONABLE_EVENT' end,
  recovery=case when rejected>0 then 'NEW_VERIFIED_SOURCE_OR_MANUAL_COMPLEMENT_NO_PAID_REPLAY' else 'NEW_SOURCE_REVISION_ONLY' end,retry_at=null,checked_at=now(),details=details||jsonb_build_object('runId',rid,
  'events',jsonb_array_length(v_events),'rejectedClaims',rejected,'actualUsd',cost) where revision_id=rev;
 return jsonb_build_object('state',case when rejected>0 then 'INSUFFICIENT_LITERAL_EVIDENCE' when jsonb_array_length(v_events)>0 then 'VERIFIED_LITERAL_EVENTS' else 'VERIFIED_NO_ACTIONABLE_EVENT' end,
  'watcherRevisionId',rev,'events',jsonb_array_length(v_events),'rejectedClaims',rejected,'canonicalUpdates',0);
end $function$
;
