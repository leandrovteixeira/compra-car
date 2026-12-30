-- Narrow server-only facade. The existing canonical service remains private.
create function public.qa_register_incremental_identity(p_identity jsonb,p_actor uuid,p_command uuid) returns jsonb
language plpgsql security definer set search_path='' as $fn$
begin
 perform public.qa_mmv_resolution_actor(p_actor);
 if p_command is null or jsonb_typeof(p_identity) is distinct from 'object' then raise exception 'MMV_IDENTITY_INVALID';end if;
 return public.qa_canonical_identity_apply(p_identity,'ENSURE',null,p_actor,'{"origin":"MANUAL_INCREMENTAL"}'::jsonb,p_command);
end $fn$;
revoke all on function public.qa_register_incremental_identity(jsonb,uuid,uuid) from public,anon,authenticated;
grant execute on function public.qa_register_incremental_identity(jsonb,uuid,uuid) to service_role;
