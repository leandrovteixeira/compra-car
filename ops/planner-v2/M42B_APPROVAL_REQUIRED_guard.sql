\set ON_ERROR_STOP on
-- Prepared administrative asset, NOT an applied migration. M4.2B approval is required.
-- Supply: approval_reference, guard_action (OPEN/CLOSE), expected_epoch,
-- expected_revision, expected_guard_hash. No defaults or current-epoch adoption.
begin;
set local lock_timeout='2s';
set local statement_timeout='8s';
select set_config('bootsy.release.approval', :'approval_reference', true),
 set_config('bootsy.release.action', :'guard_action', true),
 set_config('bootsy.release.epoch', :'expected_epoch', true),
 set_config('bootsy.release.revision', :'expected_revision', true),
 set_config('bootsy.release.guard_hash', :'expected_guard_hash', true);
do $approval$
declare c bootsy_authority.control;action text:=current_setting('bootsy.release.action');begin
 if current_user<>'postgres' or length(btrim(current_setting('bootsy.release.approval'))) not between 8 and 500
 then raise exception 'M42B_ADMINISTRATIVE_APPROVAL_REQUIRED';end if;
 select * into strict c from bootsy_authority.control where singleton for update;
 if c.authority<>'DRAINING' or c.epoch<>current_setting('bootsy.release.epoch')::bigint
  or c.revision<>current_setting('bootsy.release.revision')::bigint
 then raise exception 'M42B_EXPECTED_DRAIN_FRAME_REQUIRED' using errcode='40001';end if;
 if md5(pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure))
  is distinct from current_setting('bootsy.release.guard_hash')
 then raise exception 'M42B_OPERATIONAL_GUARD_DRIFT';end if;
 if action='OPEN' then
  execute $ddl$create or replace function bootsy_planner_v2.assert_operational() returns bigint
   language plpgsql security definer set search_path='' as $guard$
   begin return bootsy_planner_v2.validated_operational_epoch();end $guard$;$ddl$;
 elsif action='CLOSE' then
  execute $ddl$create or replace function bootsy_planner_v2.assert_operational() returns bigint
   language plpgsql security definer set search_path='' as $guard$
   begin raise exception 'M42A_V2_OPERATIONAL_EXECUTION_FORBIDDEN' using errcode='55000';end $guard$;$ddl$;
 else raise exception 'M42B_GUARD_ACTION_INVALID';end if;
end $approval$;
select jsonb_build_object('version','M42B_PREPARED_GUARD_ASSET_V1',
 'approvalReference',current_setting('bootsy.release.approval'),
 'action',current_setting('bootsy.release.action'),
 'authority',(select to_jsonb(c) from bootsy_authority.control c where singleton),
 'guardHash',md5(pg_get_functiondef('bootsy_planner_v2.assert_operational()'::regprocedure)),
 'jobsCreated',0,'reservationsCreated',0,'sends',0);
commit;
