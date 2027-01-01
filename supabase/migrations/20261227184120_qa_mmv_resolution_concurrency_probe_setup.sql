-- QA-only temporary concurrency harness; removed by the cleanup migration.
create function public.qa_mmv_resolution_concurrency_probe(p_actor uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ctx jsonb;receipt jsonb;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if not pg_try_advisory_xact_lock(hashtextextended('qa_s28e_claim',0)) then
  return jsonb_build_object('result','BLOCKED_CONCURRENT_DECISION','committed',false,'at',clock_timestamp());
 end if;
 begin
  ctx:=public.qa_mmv_resolution_context('43003708-0fac-45e5-8402-6c43d9d916aa',null,p_actor);
  receipt:=public.qa_mmv_resolution_commit((ctx->>'findingId')::uuid,null,p_actor,jsonb_build_object(
   'action','CREATE','idempotencyKey',gen_random_uuid(),'confirmed',true,'distinctConfirmed',true,
   'sameProductConfirmed',false,'note','HOMOLOGACAO CONCORRENTE COM ROLLBACK; nao certifica identidade documental.',
   'identity',ctx->'currentIdentity','contextToken',ctx->>'contextToken',
   'findingFingerprint',ctx->>'findingFingerprint','evidenceIds',jsonb_build_array(ctx#>>'{evidence,0,id}')));
  perform pg_sleep(5);
  raise exception 'QA_CONTROLLED_ROLLBACK';
 exception when raise_exception then
  if sqlerrm<>'QA_CONTROLLED_ROLLBACK' then raise;end if;
 end;
 return jsonb_build_object('result','CONTROLLED_DECISION_ROLLED_BACK','committed',false,'receipt',receipt,'at',clock_timestamp());
end $$;
revoke all on function public.qa_mmv_resolution_concurrency_probe(uuid) from public,anon,authenticated,service_role;
grant execute on function public.qa_mmv_resolution_concurrency_probe(uuid) to service_role;
notify pgrst,'reload schema';
