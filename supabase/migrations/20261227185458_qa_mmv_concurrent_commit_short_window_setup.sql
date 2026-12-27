-- QA-only automated concurrency regression. Every commit is rolled back in a subtransaction.
create function public.qa_mmv_resolution_concurrency_probe(p_actor uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ctx jsonb;receipt jsonb;entered_at timestamptz:=clock_timestamp();decision_at timestamptz;release_at timestamptz;
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 begin
  ctx:=public.qa_mmv_resolution_context('43003708-0fac-45e5-8402-6c43d9d916aa',null,p_actor);
  receipt:=public.qa_mmv_resolution_commit((ctx->>'findingId')::uuid,null,p_actor,jsonb_build_object(
   'action','CREATE','idempotencyKey',gen_random_uuid(),'confirmed',true,'distinctConfirmed',true,
   'sameProductConfirmed',false,'note','REGRESSAO AUTOMATIZADA COM ROLLBACK; nao constitui confirmacao humana operacional.',
   'identity',ctx->'currentIdentity','contextToken',ctx->>'contextToken',
   'findingFingerprint',ctx->>'findingFingerprint','evidenceIds',jsonb_build_array(ctx#>>'{evidence,0,id}')));
  decision_at:=clock_timestamp();
  perform pg_sleep(2);
  release_at:=clock_timestamp();
  raise exception 'QA_CONTROLLED_ROLLBACK';
 exception when raise_exception then
  if sqlerrm<>'QA_CONTROLLED_ROLLBACK' then raise;end if;
 end;
 return jsonb_build_object('result','CONCURRENT_COMMIT_ROLLED_BACK','committed',false,
  'enteredAt',entered_at,'decisionAt',decision_at,'releaseAt',release_at,'receipt',receipt);
end $$;
revoke all on function public.qa_mmv_resolution_concurrency_probe(uuid) from public,anon,authenticated,service_role;
grant execute on function public.qa_mmv_resolution_concurrency_probe(uuid) to service_role;
notify pgrst,'reload schema';
