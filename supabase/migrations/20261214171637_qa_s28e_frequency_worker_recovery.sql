-- Keep the existing cursor, policy trigger and tick. All intervals divide 24.
CREATE OR REPLACE FUNCTION public.qa_s28e_next(t timestamp with time zone, frequency integer, h integer)
 RETURNS timestamp with time zone
 LANGUAGE sql
 STABLE STRICT
 SET search_path TO ''
AS $function$
 with local_time as (select t at time zone 'America/Sao_Paulo' as local_now,24/nullif(frequency,0) step)
 select (date_trunc('hour',local_now)+make_interval(hours=>step-mod(extract(hour from local_now)::int-h+24,step)))
   at time zone 'America/Sao_Paulo' from local_time where frequency in (1,2,3,4,6,8,12,24) and h between 0 and 23
$function$;

CREATE OR REPLACE FUNCTION public.qa_s28e_schedule(p_expected bigint, p_actor uuid, p_agent text, p_frequency integer, p_hour integer, p_auto boolean)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.qa_execution_policy_revisions; cfg jsonb; v bigint;
begin
 perform 1 from public.qa_budget_policy where singleton for update;
 perform 1 from public.profiles where id=p_actor and status='active' and lower(role::text) in ('admin','master') for share;
 if not found then raise exception 'COST_POLICY_ACTOR_DENIED'; end if;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 if p.version is distinct from p_expected then raise exception 'COST_POLICY_STALE'; end if;
 if p_agent is null or public.qa_s28_controlled_agent(p_agent) is distinct from p_agent
   or p_frequency is null or p_frequency not in (0,1,2,3,4,6,8,12,24) or p_hour is null or p_hour not between 0 and 23 or p_auto is null
 then raise exception 'COST_POLICY_EDIT_INVALID'; end if;
 cfg:=jsonb_build_object('frequency',p_frequency,'hour',p_hour,'autoRun',p_auto);
 if p.profiles#>array['agentSchedules',p_agent]=cfg then return p.version; end if;
 insert into public.qa_execution_policy_revisions(mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles,actor_id,reason)
 values(p.mode,p.paused,p.month_usd,p.day_usd,p.agent_day_usd,p.global_slots,p.brand_slots,
 p.profiles||jsonb_build_object('agentSchedules',coalesce(p.profiles->'agentSchedules','{}')||jsonb_build_object(p_agent,cfg)),
 p_actor,'Flight Control / agenda / '||p_agent) returning version into v;
 return v;
end $function$;

create or replace function public.qa_s28e_worker_policy()
returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('version',p.version,'mode',p.mode,'paused',p.paused,'enabled',b.enabled,
 'slots',p.global_slots,'brandSlots',p.brand_slots,'month',p.month_usd,'day',p.day_usd,'agentDay',p.agent_day_usd)
 from public.qa_execution_policy_revisions p cross join public.qa_budget_policy b
 where b.singleton order by p.version desc limit 1
$$;
revoke all on function public.qa_s28e_worker_policy() from public,anon,authenticated;
grant execute on function public.qa_s28e_worker_policy() to service_role;

-- Resume only the final acknowledgement. Never replay a source fetch or infer a result.
create or replace function public.qa_s28e_recover_brand(p_boot timestamptz)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j public.agent_jobs; r public.agent_runs; p public.qa_execution_policy_revisions;
 receipt jsonb; source jsonb; history jsonb;
begin
 if p_boot is null or p_boot>clock_timestamp()+interval '5 seconds' then raise exception 'INVALID_BOOT'; end if;
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then return '{"status":"WAITING"}'; end if;
 perform 1 from public.qa_budget_policy where singleton for update;
 select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
 select * into j from public.agent_jobs where status='RUNNING' and claimed_at<p_boot
   and job_type='BRAND_CONNECTOR' and market='BR' and brand='Ford'
   and input->>'provider'='classified-sources' and input->>'fordConfigurator'='true'
   order by claimed_at limit 1 for update;
 if not found then return '{"status":"IDLE"}'; end if;
 if greatest(j.claimed_at,j.updated_at)>clock_timestamp()-interval '60 seconds' then
   return '{"status":"WAITING"}';
 end if;
 if j.run_id is not null or public.qa_s28_job_start_allowed(p,j) is not true
   or public.qa_s28e_open(p,j) is not true or jsonb_typeof(j.input->'s28Planner') is distinct from 'object'
   or exists(select from public.agent_spend_reservations where job_id=j.id)
 then return jsonb_build_object('status','POLICY_OR_RESERVATION_BLOCK','jobId',j.id); end if;
 select * into r from public.agent_runs where id::text=j.input#>>'{brandHandoffBundle,run,id}' for share;
 receipt:=j.input#>'{sourceReceipts,0}';
 source:=j.input#>'{classifiedSources,0}';
 if not found or r.created_at<j.claimed_at or r.status is distinct from 'COMPLETED'
   or (r.agent_type,r.brand,r.market,r.provider,r.run_mode) is distinct from
     (j.job_type,j.brand,j.market,'classified-sources'::text,'DETERMINISTIC_CANONICAL_HANDOFF'::text)
   or r.summary->>'aiCalls' is distinct from '0' or r.input is distinct from j.input#>'{brandHandoffBundle,run,input}'
   or r.summary is distinct from j.input#>'{brandHandoffBundle,run,summary}'
   or r.input->'classifiedSources' is distinct from j.input->'classifiedSources'
   or j.input->'sourceReceipts' is distinct from jsonb_build_array(receipt)
   or j.input->'classifiedSources' is distinct from jsonb_build_array(source)
   or receipt->>'stage' is distinct from 'COMPLETE' or receipt->>'responseReceived' is distinct from 'true'
   or receipt->>'httpStatus' is distinct from '200' or receipt->>'sourceUrl' is distinct from source->>'url'
   or receipt->>'contentSha256' is distinct from source->>'sha256'
   or not exists(select from public.agent_source_snapshots s where s.content_sha256=source->>'sha256'
     and s.source_url=source->>'url' and s.observed_at>=j.claimed_at)
   or exists(select from public.agent_jobs where run_id=r.id)
 then return jsonb_build_object('status','UNVERIFIED_COMMIT','jobId',j.id); end if;
 history:=jsonb_build_object('reason','INTERRUPTED_BEFORE_ACK','claimedAt',j.claimed_at,
   'previousError',j.error,'workerBoot',p_boot,'reconciledAt',clock_timestamp(),
   'outcome','REUSED_COMMITTED_RUN','runId',r.id,'sha256',source->>'sha256');
 update public.agent_jobs set input=jsonb_set(input,'{s28Planner,recoveryHistory}',
   coalesce(input#>'{s28Planner,recoveryHistory}','[]')||jsonb_build_array(history)) where id=j.id;
 perform public.complete_agent_job(j.id,r.id);
 return jsonb_build_object('status','REUSED_COMMITTED_RUN','jobId',j.id,'runId',r.id);
end $$;
revoke all on function public.qa_s28e_recover_brand(timestamptz) from public,anon,authenticated;
grant execute on function public.qa_s28e_recover_brand(timestamptz) to service_role;
