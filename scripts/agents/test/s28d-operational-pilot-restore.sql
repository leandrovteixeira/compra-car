-- Close the operational proof through existing audited policy RPCs.
begin;
do $$
declare p public.qa_execution_policy_revisions; baseline jsonb; v bigint; a text;
begin
  perform 1 from public.qa_budget_policy where singleton for update;
  select * into strict p from public.qa_execution_policy_revisions order by version desc limit 1;
  select input->'s28dBaseline' into strict baseline from public.agent_jobs where input->>'s28dOperationalPilot'='true';
  v:=public.qa_s28_edit_flight_policy(p.version,p.actor_id,'S28D: encerramento do teste operacional e restauração da pausa','{"mode":"DISABLED","paused":true,"aiGate":false}');
  v:=public.qa_s28_toggle_flight_control(v,p.actor_id,'brand','Ford',false);
  foreach a in array array['WATCHER','BRAND_CONNECTOR','MMV_DISCOVERY','GENERATION_CLASSIFIER','FIPE_DISCOVERY','PRODUCT_YEAR','SPEC_INTELLIGENCE','PRICE_INTELLIGENCE'] loop
    v:=public.qa_s28_edit_agent_control(v,p.actor_id,'S28D: restaurar switches anteriores após teste operacional',a,coalesce((baseline#>>array['agentControls',a])::boolean,true));
  end loop;
end $$;
commit;
