-- Expired or superseded prices must not block a genuinely different period.
-- Keep terminal reviews immutable. Reuse only a matching, still open finding.
do $patch$
declare def text; target text;
begin
 def:=pg_get_functiondef('public.qa_s28h_record_price(public.products,jsonb,uuid,jsonb)'::regprocedure);
 target:='if f.id is not null and (exists(select from public.agent_reviews where finding_id=f.id)';
 if position(target in def)=0 then raise exception 'PRICE_LINK_SHAPE_CHANGED';end if;
 def:=replace(def,target,$body$
 if f.id is not null and exists(select from public.agent_reviews rv
    where rv.finding_id=f.id and rv.decision in ('ACCEPT','REJECT'))
   and (f.proposal->>'amount')::numeric is distinct from amount_brl
   and not exists(select from public.agent_findings pending
      where pending.id<>f.id and pending.subject->>'productId'=pr.id::text
      and pending.finding_type in ('NEW_PRICE','PRICE_CHANGE') and pending.requires_review
      and not exists(select from public.agent_reviews where finding_id=pending.id))
 then f.id:=null;end if;
 $body$||target);
 execute def;
 def:=pg_get_functiondef('public.qa_s28h_apply(public.qa_execution_policy_revisions,public.products,text,jsonb,text,jsonb)'::regprocedure);
 target:='perform 1 from public.products product';
 if position(target in def)=0 then raise exception 'APPLY_SHAPE_CHANGED';end if;
 execute replace(def,target,$body$
 if not exists(select from public.profiles where id=p.actor_id and status='active' and lower(role::text) in ('admin','master'))
 then raise exception 'COST_POLICY_ACTOR_DENIED';end if;
 $body$||target);
end $patch$;
