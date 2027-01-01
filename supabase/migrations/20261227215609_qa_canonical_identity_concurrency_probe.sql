-- Temporary QA-only rollback probe. Removed by the immediately following migration.
create function public.qa_canonical_identity_concurrency_probe(p_actor uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare entered timestamptz:=clock_timestamp();decided timestamptz;released timestamptz;receipt jsonb;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if p_actor is distinct from(select actor_id from public.qa_execution_policy_revisions order by version desc limit 1) then raise exception 'QA_ACTOR_REQUIRED';end if;
 begin
  receipt:=public.qa_canonical_identity_apply('{"brand":"GWM","model":"CONTROLLED CONCURRENT MM","version":"CONTROLLED TRIM"}',
   'CREATE',null,p_actor,'{"origin":"CONTROLLED_CONCURRENT_ROLLBACK_ONLY"}',gen_random_uuid());
  decided:=clock_timestamp();
  perform pg_sleep(2);
  released:=clock_timestamp();
  raise exception using errcode='P0999',message='CONTROLLED_ROLLBACK';
 exception when sqlstate 'P0999' then null;
 end;
 return jsonb_build_object('result','CONCURRENT_COMMIT_ROLLED_BACK','committed',false,'enteredAt',entered,'decisionAt',decided,'releaseAt',released,
  'identityLevel',receipt->>'identityLevel');
end $$;
revoke all on function public.qa_canonical_identity_concurrency_probe(uuid) from public,anon,authenticated;
grant execute on function public.qa_canonical_identity_concurrency_probe(uuid) to service_role;
notify pgrst,'reload schema';
