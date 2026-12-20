-- AS MART: দোকানের তথ্য ও ছবি রাখার ব্যবস্থা
-- Supabase → SQL Editor-এ পুরোটা পেস্ট করে একবার Run চাপুন।
create table if not exists public.shop_admins (email text primary key);
alter table public.shop_admins enable row level security;
insert into public.shop_admins (email) select lower(email) from auth.users where email is not null on conflict do nothing;

create or replace function public.is_shop_admin() returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from public.shop_admins where email = lower(coalesce(auth.jwt() ->> 'email', '')))
$$;
revoke all on function public.is_shop_admin() from public, anon;
grant execute on function public.is_shop_admin() to authenticated;

create table if not exists public.asmart_site (
  key text primary key,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.asmart_site enable row level security;
drop policy if exists "asmart read" on public.asmart_site;
create policy "asmart read" on public.asmart_site for select to anon, authenticated using (true);
drop policy if exists "asmart write" on public.asmart_site;
create policy "asmart write" on public.asmart_site for all to authenticated
  using (public.is_shop_admin()) with check (key = 'main' and public.is_shop_admin());

insert into storage.buckets (id, name, public) values ('asmart', 'asmart', true) on conflict (id) do nothing;
drop policy if exists "asmart img upload" on storage.objects;
create policy "asmart img upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'asmart' and public.is_shop_admin());
drop policy if exists "asmart img delete" on storage.objects;
create policy "asmart img delete" on storage.objects for delete to authenticated
  using (bucket_id = 'asmart' and public.is_shop_admin());

-- ====== কাস্টমার অ্যাকাউন্ট ও অর্ডার (পরে যোগ) ======
create table if not exists public.asmart_orders (
  id bigint generated always as identity primary key,
  uid uuid not null default auth.uid(),
  name text not null check (char_length(name) between 1 and 100),
  phone text not null check (char_length(phone) between 6 and 20),
  address text not null check (char_length(address) between 1 and 400),
  items jsonb not null,
  total integer not null check (total >= 0),
  status text not null default 'new' check (status in ('new','confirmed','delivered','cancelled')),
  created_at timestamptz not null default now()
);
alter table public.asmart_orders enable row level security;
drop policy if exists "order insert own" on public.asmart_orders;
create policy "order insert own" on public.asmart_orders for insert to authenticated
  with check (uid = auth.uid() and status = 'new');
drop policy if exists "order read own or admin" on public.asmart_orders;
create policy "order read own or admin" on public.asmart_orders for select to authenticated
  using (uid = auth.uid() or public.is_shop_admin());
drop policy if exists "order admin update" on public.asmart_orders;
create policy "order admin update" on public.asmart_orders for update to authenticated
  using (public.is_shop_admin()) with check (public.is_shop_admin());
grant select, insert, update on public.asmart_orders to authenticated;

-- ক্লাবের নোটিশ প্রস্তাব যেন কাস্টমাররা পাঠাতে না পারে
drop policy if exists "member can propose" on public.notice_proposals;
create policy "member can propose" on public.notice_proposals for insert to authenticated
  with check (status = 'pending' and author = lower(coalesce(auth.jwt() ->> 'email', ''))
              and lower(coalesce(auth.jwt() ->> 'email', '')) not like '%@customer.asmart.bd');
