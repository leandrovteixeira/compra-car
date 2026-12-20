-- Complete the existing FIPE downstream dispatcher without changing policy or admission.
do $patch$
declare definition text;
begin
 select pg_get_functiondef('public.qa_s28b_reassess_completed_job(uuid)'::regprocedure) into definition;
 if position('if j.job_type=''FIPE_DISCOVERY'' then actor:=j.created_by; end if;' in definition)=0 then
  if position('  if j.job_type=''PRICE_INTELLIGENCE'' then' in definition)=0 then raise exception 'S28G_REASSESS_SHAPE_CHANGED';end if;
  definition:=replace(definition,'  if j.job_type=''PRICE_INTELLIGENCE'' then',
   '  if j.job_type=''FIPE_DISCOVERY'' then actor:=j.created_by; end if;'||chr(10)||'  if j.job_type=''PRICE_INTELLIGENCE'' then');
  execute definition;
 end if;
end $patch$;
notify pgrst, 'reload schema';
