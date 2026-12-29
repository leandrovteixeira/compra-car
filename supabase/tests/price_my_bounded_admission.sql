-- QA only. Fair admission and bounded real claim, with every effect rolled back.
begin;
set local statement_timeout='40s';
set local lock_timeout='3s';
do $fair$
declare p public.qa_execution_policy_revisions;s jsonb;seen text[]:='{}';i integer;
begin
 select * into strict p from public.qa_execution_policy_revisions where version=696;
 for i in 1..5 loop
  s:=public.qa_price_my_next_admission(p,'PRICE_ADMISSION');
  assert s->>'agent'='PRICE_INTELLIGENCE','PRICE_ADMISSION_AGENT';
  assert not (s->>'brand'=any(seen)),'PRICE_ADMISSION_FAIRNESS';
  seen:=array_append(seen,s->>'brand');
 end loop;
 assert cardinality(seen)=5,'FIVE_ENABLED_BRANDS';
 seen:='{}';
 for i in 1..20 loop
  s:=public.qa_price_my_next_admission(p,'OTHER_PAID_ADMISSION');
  assert s->>'agent'<>'PRICE_INTELLIGENCE','NO_DUPLICATE_PRICE_ADMISSION';
  assert not (s::text=any(seen)),'STAGE_BRAND_ADMISSION_FAIRNESS';
  seen:=array_append(seen,s::text);
 end loop;
 assert cardinality(seen)=20,'FOUR_OTHER_STAGES_FIVE_BRANDS';
end $fair$;
rollback;
