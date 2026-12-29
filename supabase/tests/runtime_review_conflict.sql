-- Exercise the existing human-review transaction and optimistic conflict guard.
-- DEFER only; no approval/publication, no persistent decision; all effects rolled back.
begin;
do $test$
declare fid uuid:='86cf5d3e-1619-4ed2-8118-95e1b833133f';fp text;prior uuid;receipt jsonb;blocked boolean:=false;
 prices bigint;reviews bigint;policy jsonb;
begin
 select to_jsonb(p) into strict policy from public.qa_execution_policy_revisions p order by version desc limit 1;
 perform set_config('request.jwt.claim.sub',policy->>'actor_id',true);
 select fingerprint into strict fp from public.agent_findings where id=fid;
 select id into prior from public.agent_reviews where finding_id=fid order by created_at desc,id desc limit 1;
 select count(*) into prices from public.product_public_prices;
 select count(*) into reviews from public.agent_reviews where finding_id=fid;
 receipt:=public.s28_decide_price_finding(fid,fp,prior,'DEFER');
 assert receipt->>'status'='POSTPONED','ELIGIBLE_HUMAN_REVIEW_CONTRACT';
 begin perform public.s28_decide_price_finding(fid,fp,prior,'DEFER');
 exception when raise_exception then blocked:=sqlerrm='S28_PRICE_REVIEW_STALE';end;
 assert blocked,'TWO_DECISIONS_CANNOT_USE_SAME_REVIEW_VERSION';
 assert (select count(*) from public.product_public_prices)=prices,'NO_PRICE_PUBLICATION';
 assert (select count(*) from public.agent_reviews where finding_id=fid)=reviews+1,'ONE_TRANSACTIONAL_REVIEW_ONLY';
end $test$;
select 'PASS common review eligibility, same-version decision conflict and no publication; DEFER rolled back' result;
rollback;
