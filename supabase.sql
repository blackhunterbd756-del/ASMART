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
