\set ON_ERROR_STOP on
-- Administrative psql, never Web/Worker credentials. Always supply all expected values.
-- No current-epoch lookup, default, reset, grant, or operational-gate override.
select bootsy_authority.cas(:'expected_authority', :'expected_epoch'::bigint,
 :'expected_revision'::bigint, :'next_authority', :'reason');
