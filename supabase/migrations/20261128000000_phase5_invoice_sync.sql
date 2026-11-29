-- Fatoora phase 5: optional, invoice-only sync contract.
-- Review/apply explicitly in a future Supabase project; this file has NOT been run remotely.

begin;

create table if not exists public.sync_tenants (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  name text not null check (length(trim(name)) between 1 and 160),
  created_at timestamptz not null default now()
);

create table if not exists public.sync_tenant_members (
  tenant_id uuid not null references public.sync_tenants(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'editor', 'viewer')),
  created_at timestamptz not null default now(),
  primary key (tenant_id, user_id)
);

create table if not exists public.sync_devices (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  user_id uuid not null,
  label text not null default '' check (length(label) <= 160),
  created_at timestamptz not null default now(),
  last_seen_at timestamptz,
  revoked_at timestamptz,
  unique (tenant_id, id),
  foreign key (tenant_id, user_id)
    references public.sync_tenant_members(tenant_id, user_id) on delete cascade
);

create table if not exists public.sync_invoices (
  tenant_id uuid not null references public.sync_tenants(id) on delete cascade,
  id uuid not null,
  document jsonb,
  version bigint not null check (version > 0),
  updated_at timestamptz not null default now(),
  updated_by_user_id uuid not null,
  updated_by_device_id uuid not null,
  deleted_at timestamptz,
  last_operation_id uuid not null,
  primary key (tenant_id, id),
  check (document is null or jsonb_typeof(document) = 'object'),
  check ((deleted_at is null and document is not null) or deleted_at is not null),
  foreign key (tenant_id, updated_by_user_id)
    references public.sync_tenant_members(tenant_id, user_id) on delete restrict,
  foreign key (tenant_id, updated_by_device_id)
    references public.sync_devices(tenant_id, id) on delete restrict
);

-- Durable receipt: retries with the same operation_id and identical request
-- return the original response; reusing the key for another request is rejected.
create table if not exists public.sync_operation_receipts (
  tenant_id uuid not null references public.sync_tenants(id) on delete cascade,
  operation_id uuid not null,
  user_id uuid not null,
  request jsonb not null check (jsonb_typeof(request) = 'object'),
  response jsonb not null check (jsonb_typeof(response) = 'object'),
  created_at timestamptz not null default now(),
  primary key (tenant_id, operation_id),
  foreign key (tenant_id, user_id)
    references public.sync_tenant_members(tenant_id, user_id) on delete restrict
);

create index if not exists sync_invoices_tenant_updated_idx
  on public.sync_invoices (tenant_id, updated_at desc);
create index if not exists sync_devices_active_idx
  on public.sync_devices (tenant_id, user_id) where revoked_at is null;

create or replace function public.sync_has_membership(
  p_tenant_id uuid,
  p_roles text[] default null
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.sync_tenant_members m
    where m.tenant_id = p_tenant_id
      and m.user_id = auth.uid()
      and (p_roles is null or m.role = any (p_roles))
  );
$$;

create or replace function public.sync_is_tenant_owner_creator(
  p_tenant_id uuid
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.sync_tenants t
    where t.id = p_tenant_id and t.owner_user_id = auth.uid()
  );
$$;

create or replace function public.sync_has_active_device(
  p_tenant_id uuid,
  p_device_id uuid
) returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.sync_devices d
    where d.tenant_id = p_tenant_id
      and d.id = p_device_id
      and d.user_id = auth.uid()
      and d.revoked_at is null
  );
$$;

alter table public.sync_tenants enable row level security;
alter table public.sync_tenant_members enable row level security;
alter table public.sync_devices enable row level security;
alter table public.sync_invoices enable row level security;
alter table public.sync_operation_receipts enable row level security;

create policy sync_tenants_member_read on public.sync_tenants
  for select to authenticated
  using (public.sync_has_membership(id));
create policy sync_tenants_owner_create on public.sync_tenants
  for insert to authenticated
  with check (owner_user_id = auth.uid());
create policy sync_members_self_or_owner_read on public.sync_tenant_members
  for select to authenticated
  using (user_id = auth.uid() or public.sync_has_membership(tenant_id, array['owner']));
create policy sync_members_owner_seed on public.sync_tenant_members
  for insert to authenticated
  with check (
    role = 'owner'
    and user_id = auth.uid()
    and public.sync_is_tenant_owner_creator(tenant_id)
  );

create policy sync_devices_member_read on public.sync_devices
  for select to authenticated
  using (
    user_id = auth.uid()
    or public.sync_has_membership(tenant_id, array['owner'])
  );
create policy sync_devices_self_register on public.sync_devices
  for insert to authenticated
  with check (
    user_id = auth.uid()
    and revoked_at is null
    and public.sync_has_membership(tenant_id, array['owner', 'editor'])
  );

create policy sync_invoices_member_read on public.sync_invoices
  for select to authenticated
  using (public.sync_has_membership(tenant_id));
-- No direct INSERT/UPDATE/DELETE policy is granted for sync_invoices.
-- Writes must use apply_invoice_change() for idempotency + version checks.
-- Receipts deliberately have no client policy and are inaccessible directly.

revoke all on public.sync_tenants, public.sync_tenant_members,
  public.sync_devices, public.sync_invoices,
  public.sync_operation_receipts from anon, authenticated;
grant select, insert on public.sync_tenants to authenticated;
grant select, insert on public.sync_tenant_members to authenticated;
grant select, insert on public.sync_devices to authenticated;
grant select on public.sync_invoices to authenticated;

revoke all on function public.sync_has_membership(uuid, text[]) from public, anon;
revoke all on function public.sync_is_tenant_owner_creator(uuid) from public, anon;
revoke all on function public.sync_has_active_device(uuid, uuid) from public, anon;
grant execute on function public.sync_has_membership(uuid, text[]) to authenticated;
grant execute on function public.sync_is_tenant_owner_creator(uuid) to authenticated;
grant execute on function public.sync_has_active_device(uuid, uuid) to authenticated;

create or replace function public.apply_invoice_change(
  p_tenant_id uuid,
  p_invoice_id uuid,
  p_operation_id uuid,
  p_device_id uuid,
  p_base_version bigint,
  p_deleted boolean,
  p_document jsonb
) returns jsonb
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_user_id uuid := auth.uid();
  v_request jsonb;
  v_existing_request jsonb;
  v_response jsonb;
  v_current_version bigint := 0;
  v_current_document jsonb;
  v_deleted_at timestamptz;
  v_row_found boolean := false;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  if p_tenant_id is null or p_invoice_id is null or p_operation_id is null
     or p_device_id is null or p_base_version is null or p_base_version < 0 then
    raise exception 'invalid sync identifiers or version' using errcode = '22023';
  end if;
  if (p_deleted and p_document is not null)
     or (not p_deleted and (p_document is null or jsonb_typeof(p_document) <> 'object')) then
    raise exception 'invalid invoice document/tombstone' using errcode = '22023';
  end if;
  if p_document is not null and pg_column_size(p_document) > 1048576 then
    raise exception 'invoice document exceeds size limit' using errcode = '22023';
  end if;
  if not public.sync_has_membership(
    p_tenant_id, array['owner', 'editor']
  ) then
    raise exception 'tenant write permission denied' using errcode = '42501';
  end if;
  if not public.sync_has_active_device(p_tenant_id, p_device_id) then
    raise exception 'device is not active for this user and tenant' using errcode = '42501';
  end if;
  update public.sync_devices
    set last_seen_at = now()
    where tenant_id = p_tenant_id and id = p_device_id;

  v_request := jsonb_build_object(
    'invoice_id', p_invoice_id,
    'device_id', p_device_id,
    'base_version', p_base_version,
    'deleted', p_deleted,
    'document', p_document
  );

  -- Serialize duplicate operation keys and concurrent writes to one invoice.
  perform pg_advisory_xact_lock(
    hashtextextended(p_tenant_id::text || ':' || p_operation_id::text, 0)
  );
  select r.request, r.response into v_existing_request, v_response
    from public.sync_operation_receipts r
    where r.tenant_id = p_tenant_id and r.operation_id = p_operation_id;
  if found then
    if v_existing_request <> v_request then
      raise exception 'idempotency key reused with different request'
        using errcode = '22023';
    end if;
    return v_response;
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended(p_tenant_id::text || ':' || p_invoice_id::text, 1)
  );
  select i.version, i.document, i.deleted_at
    into v_current_version, v_current_document, v_deleted_at
    from public.sync_invoices i
    where i.tenant_id = p_tenant_id and i.id = p_invoice_id
    for update;
  v_row_found := found;
  if not v_row_found then
    v_current_version := 0;
    v_current_document := null;
    v_deleted_at := null;
  end if;

  if p_base_version <> v_current_version then
    v_response := jsonb_build_object(
      'outcome', 'conflict',
      'server_version', v_current_version,
      'document', v_current_document,
      'deleted_at', v_deleted_at
    );
  else
    v_current_version := v_current_version + 1;
    if v_row_found then
      update public.sync_invoices
        set document = case when p_deleted then null else p_document end,
            version = v_current_version,
            updated_at = now(),
            updated_by_user_id = v_user_id,
            updated_by_device_id = p_device_id,
            deleted_at = case when p_deleted then now() else null end,
            last_operation_id = p_operation_id
        where tenant_id = p_tenant_id and id = p_invoice_id;
    else
      insert into public.sync_invoices (
        tenant_id, id, document, version, updated_at,
        updated_by_user_id, updated_by_device_id, deleted_at, last_operation_id
      ) values (
        p_tenant_id, p_invoice_id,
        case when p_deleted then null else p_document end,
        v_current_version, now(), v_user_id, p_device_id,
        case when p_deleted then now() else null end,
        p_operation_id
      );
    end if;
    v_response := jsonb_build_object(
      'outcome', 'applied',
      'server_version', v_current_version,
      'deleted_at', case when p_deleted then now() else null end
    );
  end if;

  insert into public.sync_operation_receipts (
    tenant_id, operation_id, user_id, request, response
  ) values (p_tenant_id, p_operation_id, v_user_id, v_request, v_response);
  return v_response;
end;
$$;

revoke all on function public.apply_invoice_change(
  uuid, uuid, uuid, uuid, bigint, boolean, jsonb
) from public, anon;
grant execute on function public.apply_invoice_change(
  uuid, uuid, uuid, uuid, bigint, boolean, jsonb
) to authenticated;

commit;
