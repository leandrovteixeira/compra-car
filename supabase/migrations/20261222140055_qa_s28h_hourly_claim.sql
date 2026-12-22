-- Existing worker, inside the claim mutex, before the incremental early return.
do $patch$
declare def text:=pg_get_functiondef('public.claim_next_agent_job()'::regprocedure);
 anchor text:='checkpoint:=public.qa_s28e_checkpoint(p);';
begin
 if array_length(string_to_array(def,anchor),1) is distinct from 2 or position('qa_s28h_hour' in def)>0
 then raise exception 'S28H_CLAIM_SHAPE_CHANGED';end if;
 execute replace(def,anchor,'perform public.qa_s28h_hour(p);'||chr(10)||'    '||anchor);
end $patch$;
notify pgrst, 'reload schema';
