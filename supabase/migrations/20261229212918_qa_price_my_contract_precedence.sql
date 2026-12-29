-- An existing applicability assessment is authoritative, including conflict/stale outcomes.
create or replace function public.qa_commercial_price_review_contract(p_finding uuid)
returns jsonb language plpgsql stable set search_path='' as $wrap$
declare recovered jsonb;begin
 if exists(select from public.qa_price_my_state where finding_id=p_finding) then
  recovered:=public.qa_price_my_contract(p_finding);
  return coalesce(recovered,'{"verified":false,"validNow":false,"reason":"PRICE_MY_SCOPE_INVALID"}'::jsonb);
 end if;
 return public.qa_price_my_previous_qa_commercial_price_review_contract(p_finding);
end $wrap$;
