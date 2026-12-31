-- A response checkpoint is settlement, not new admission. Keep all original validators.
alter table bootsy_authority.root_fences add column disposition text not null default 'ENTRY_FENCED'
 check(disposition in ('ENTRY_FENCED','APPEND_ONLY_SETTLEMENT'));
do $restore$ declare r bootsy_authority.root_fences;d text;begin
 select * into strict r from bootsy_authority.root_fences where signature='qa_s28_flight_checkpoint(uuid,timestamp with time zone,jsonb)';
 select pg_get_functiondef(r.signature::regprocedure) into d;
 if md5(d)<>r.current_hash then raise exception 'M41_CHECKPOINT_ROOT_DRIFT';end if;
 execute r.original_definition;
 update bootsy_authority.root_fences set current_hash=md5(pg_get_functiondef(r.signature::regprocedure)),disposition='APPEND_ONLY_SETTLEMENT'
 where signature=r.signature;
 select pg_get_functiondef('bootsy_authority.guard_execution()'::regprocedure) into d;
 if position('active:= new.status' in d)=0 then raise exception 'M41_EXECUTION_GUARD_DRIFT';end if;
 d:=replace(d,'active:= new.status',
 'if tg_table_name=''agent_jobs'' then
   if old.status=''RUNNING'' and new.status=old.status and old.input->>''provider''=''flight-paid''
    and (to_jsonb(new)-array[''input'',''updated_at''])=(to_jsonb(old)-array[''input'',''updated_at''])
    and (new.input-''mmvFlight'')=(old.input-''mmvFlight'')
    and (not old.input ? ''mmvFlight'' or old.input->''mmvFlight''=new.input->''mmvFlight'')
    and jsonb_typeof(new.input->''mmvFlight'')=''object''
    and jsonb_typeof(new.input#>''{mmvFlight,diagnostic}'')=''object''
    and new.input#>>''{mmvFlight,diagnostic,clientRequestId}''=old.id::text
    and (new.input->''mmvFlight'') ? ''receipt''
    and octet_length((new.input->''mmvFlight'')::text)<=32768
    and exists(select from bootsy_authority.execution_fences f where f.execution_table=''agent_jobs'' and f.execution_id=old.id)
   then return new;end if;
  end if;
  active:= new.status');
 execute d;
end $restore$;

