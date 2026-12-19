-- DREAMS MARKET – Store Transfer (simple version)
-- شغّل هذا الملف كاملًا مرة واحدة في Supabase: SQL Editor > New query > Run

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique not null,
  full_name text not null,
  role text not null default 'chef' check (role in ('chef','manager')));

create table public.branches (
  id uuid primary key default gen_random_uuid(),
  name_ar text not null,
  name_en text not null default '',
  active boolean not null default true);

create sequence public.transfer_seq;

create table public.transfers (
  id uuid primary key default gen_random_uuid(),
  number text unique not null default ('DM-' || lpad(nextval('public.transfer_seq')::text, 6, '0')),
  client_id uuid not null,
  created_by uuid not null references public.profiles(id),
  from_branch uuid not null references public.branches(id),
  to_branch uuid not null references public.branches(id),
  status text not null default 'PENDING' check (status in ('PENDING','APPROVED','REJECTED')),
  reject_reason text,
  decided_by uuid references public.profiles(id),
  decided_at timestamptz,
  total_weight numeric(12,3) not null default 0,
  total_units integer not null default 0,
  created_at timestamptz not null default now(),
  check (from_branch <> to_branch),
  unique (created_by, client_id));

create table public.transfer_items (
  id uuid primary key default gen_random_uuid(),
  transfer_id uuid not null references public.transfers(id) on delete cascade,
  product_name text not null check (length(btrim(product_name)) > 0),
  unit_weight numeric(10,3) not null check (unit_weight > 0),
  quantity integer not null check (quantity > 0),
  total_weight numeric(12,3) generated always as (unit_weight * quantity) stored);

-- أي مستخدم جديد يُنشأ من لوحة Supabase يصبح "شيف" تلقائيًا
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, username, full_name)
  values (new.id, split_part(new.email,'@',1), split_part(new.email,'@',1));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

create function public.is_manager() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'manager') $$;

-- إرسال طلب (حفظ الطلب وأصنافه معًا + حماية من التكرار)
create function public.submit_transfer(p_from uuid, p_to uuid, p_items jsonb, p_client_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); tid uuid; n text; it jsonb;
begin
  if not exists (select 1 from public.profiles where id = uid and role = 'chef') then
    raise exception 'not_allowed' using errcode = '42501'; end if;
  select number into n from public.transfers where created_by = uid and client_id = p_client_id;
  if found then return n; end if;
  if p_from = p_to then raise exception 'same_branch'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'no_items'; end if;
  insert into public.transfers(client_id, created_by, from_branch, to_branch)
    values (p_client_id, uid, p_from, p_to) returning id, number into tid, n;
  for it in select * from jsonb_array_elements(p_items) loop
    insert into public.transfer_items(transfer_id, product_name, unit_weight, quantity)
      values (tid, btrim(it->>'name'), (it->>'weight')::numeric, (it->>'qty')::int);
  end loop;
  update public.transfers set
    total_weight = (select sum(total_weight) from public.transfer_items where transfer_id = tid),
    total_units  = (select sum(quantity) from public.transfer_items where transfer_id = tid)
  where id = tid;
  return n;
end $$;

-- موافقة / رفض (للمدير فقط، والطلب يجب أن يكون قيد المراجعة)
create function public.decide_transfer(p_id uuid, p_approve boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.is_manager() then raise exception 'not_allowed' using errcode = '42501'; end if;
  update public.transfers set
    status = case when p_approve then 'APPROVED' else 'REJECTED' end,
    reject_reason = case when p_approve then null else nullif(btrim(coalesce(p_reason,'')),'') end,
    decided_by = auth.uid(), decided_at = now()
  where id = p_id and status = 'PENDING';
  if not found then raise exception 'not_pending'; end if;
end $$;

-- الصلاحيات
alter table public.profiles enable row level security;
alter table public.branches enable row level security;
alter table public.transfers enable row level security;
alter table public.transfer_items enable row level security;

create policy p_read on public.profiles for select to authenticated using (true);
create policy b_read on public.branches for select to authenticated using (true);
create policy b_ins on public.branches for insert to authenticated with check (public.is_manager());
create policy b_upd on public.branches for update to authenticated using (public.is_manager()) with check (public.is_manager());
create policy t_read on public.transfers for select to authenticated
  using (created_by = auth.uid() or public.is_manager());
create policy i_read on public.transfer_items for select to authenticated
  using (exists (select 1 from public.transfers t where t.id = transfer_id));

revoke all on all tables in schema public from anon, authenticated;
grant select on public.profiles, public.branches, public.transfers, public.transfer_items to authenticated;
grant insert (name_ar, name_en) on public.branches to authenticated;
grant update (active) on public.branches to authenticated;
revoke all on function public.submit_transfer(uuid,uuid,jsonb,uuid) from public, anon;
revoke all on function public.decide_transfer(uuid,boolean,text) from public, anon;
grant execute on function public.submit_transfer(uuid,uuid,jsonb,uuid) to authenticated;
grant execute on function public.decide_transfer(uuid,boolean,text) to authenticated;

-- فرعان تجريبيان (غيّر أسماءهما من التطبيق أو احذفهما)
insert into public.branches(name_ar, name_en) values ('فرع 1','Branch 1'), ('فرع 2','Branch 2');
