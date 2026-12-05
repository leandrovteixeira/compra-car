-- REVIEW ONLY: install solely in a disposable clone before both RPC drafts.
-- Existing aliases are audited, never rewritten. Historical spellings are compared canonically.
create or replace function public.s27_global_alias_key(label text)
returns text language sql stable strict set search_path = pg_catalog, public as $$
  select btrim(regexp_replace(lower(public.unaccent(label)), '[^a-z0-9]+', ' ', 'g'))
$$;

create or replace function public.s27_require_review_actor(actor uuid)
returns void language plpgsql security invoker set search_path = pg_catalog, public as $$
begin
  -- A UUID argument and a service key alone are not an authenticated human.
  -- Fail closed until the server has an actor-bound, signed invoking credential.
  if auth.uid() is null or auth.uid() is distinct from actor then
    raise exception 'S27_ACTOR_IDENTITY_MISMATCH';
  end if;
  if not exists (select 1 from public.profiles p where p.id=actor
    and p.status='active' and lower(p.role::text) in ('admin','master') for share)
  then raise exception 'S27_ADMIN_REQUIRED'; end if;
end;
$$;

create or replace function public.s27_lock_global_alias(label text, target bigint)
returns text language plpgsql security invoker set search_path = pg_catalog, public as $$
declare k text;
begin
  k := public.s27_global_alias_key(label);
  if k is null or length(k) not between 1 and 250 then raise exception 'S27_INVALID_ALIAS_LABEL'; end if;
  -- Deliberately excludes category and type: one global phrase cannot name two concepts.
  perform pg_advisory_xact_lock(hashtextextended('S27_GLOBAL_SPEC_ALIAS:'||k, 2702));
  if exists (select 1 from public.spec_field_aliases a
    where a.status='CONFIRMED' and a.source_context_key='GLOBAL'
      and (public.s27_global_alias_key(a.alias)=k or public.s27_global_alias_key(a.alias_key)=k)
      and a.target_spec_id is distinct from target)
  then raise exception 'S27_ALIAS_CONFLICT'; end if;
  return k;
end;
$$;

create or replace function public.s27_guard_global_alias_write()
returns trigger language plpgsql security invoker set search_path = pg_catalog, public as $$
begin
  if new.status='CONFIRMED' and new.source_context_key='GLOBAL' then
    new.alias_key := public.s27_lock_global_alias(new.alias,new.target_spec_id);
  end if;
  return new;
end;
$$;
-- Protect direct/legacy writers as well as the two review paths.
create trigger s27_global_alias_guard before insert or update on public.spec_field_aliases
for each row execute function public.s27_guard_global_alias_write();
revoke all on function public.s27_global_alias_key(text),
  public.s27_require_review_actor(uuid), public.s27_lock_global_alias(text,bigint),
  public.s27_guard_global_alias_write() from public, anon, authenticated;
grant execute on function public.s27_global_alias_key(text),
  public.s27_require_review_actor(uuid), public.s27_lock_global_alias(text,bigint),
  public.s27_guard_global_alias_write() to service_role;
