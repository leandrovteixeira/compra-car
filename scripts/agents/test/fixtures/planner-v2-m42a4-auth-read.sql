-- Observed QA auth read contract; disposable fixture only. No authorization shortcuts.
create table public.account_access_grants("user_id" uuid not null,"access_tier" text not null,"organization_id" uuid,"valid_until" timestamp with time zone,"granted_by" uuid,"granted_at" timestamp with time zone default now() not null,"updated_at" timestamp with time zone default now() not null);
alter table public.account_access_grants enable row level security;
grant select on public.account_access_grants to authenticated;
create table public.account_organization_memberships("id" uuid default gen_random_uuid() not null,"organization_id" uuid not null,"user_id" uuid not null,"member_role" text default 'member'::text not null,"status" text default 'active'::text not null,"valid_until" timestamp with time zone,"created_at" timestamp with time zone default now() not null,"updated_at" timestamp with time zone default now() not null);
alter table public.account_organization_memberships enable row level security;
grant select on public.account_organization_memberships to authenticated;
create table public.account_organizations("id" uuid default gen_random_uuid() not null,"name" text not null,"slug" text not null,"kind" text default 'corporate'::text not null,"status" text default 'active'::text not null,"created_at" timestamp with time zone default now() not null,"updated_at" timestamp with time zone default now() not null);
alter table public.account_organizations enable row level security;
grant select on public.account_organizations to authenticated;
create policy account_grants_select_own on public.account_access_grants for select to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy account_org_memberships_select_own on public.account_organization_memberships for select to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy account_orgs_select_active_for_upgrade on public.account_organizations for select to authenticated using (((status = 'active'::text) AND (kind = 'corporate'::text)));
create policy account_orgs_select_active_own on public.account_organizations for select to authenticated using ((EXISTS ( SELECT 1
   FROM account_organization_memberships m
  WHERE ((m.organization_id = account_organizations.id) AND (m.user_id = ( SELECT auth.uid() AS uid)) AND (m.status = 'active'::text) AND ((m.valid_until IS NULL) OR (m.valid_until > now()))))));
create policy profiles_select_own on public.profiles for select to authenticated using ((id = ( SELECT auth.uid() AS uid)));
