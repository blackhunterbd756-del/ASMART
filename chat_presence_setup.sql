-- AS MART BD chat presence migration
-- Run once in the AS MART BD Supabase project's SQL Editor.
create table if not exists public.asmart_chat_presence (
  id boolean primary key default true check (id = true),
  is_online boolean not null default false,
  last_seen timestamptz not null default now()
);
alter table public.asmart_chat_presence enable row level security;
revoke all on public.asmart_chat_presence from anon, authenticated;

create or replace function public.asmart_chat_admin_presence(p_online boolean)
returns boolean language plpgsql security definer set search_path=public as $$
begin
  if not public.is_asmart_chat_admin() then raise exception 'অনুমতি নেই'; end if;
  insert into public.asmart_chat_presence(id,is_online,last_seen)
  values(true,coalesce(p_online,false),now())
  on conflict(id) do update set is_online=excluded.is_online,last_seen=now();
  return true;
end $$;

create or replace function public.asmart_chat_public_presence()
returns jsonb language sql security definer set search_path=public stable as $$
  select jsonb_build_object(
    'online',coalesce((select is_online and last_seen > now()-interval '50 seconds'
      from public.asmart_chat_presence where id=true),false),
    'last_seen',(select last_seen from public.asmart_chat_presence where id=true)
  )
$$;

revoke all on function public.asmart_chat_admin_presence(boolean) from public, anon;
grant execute on function public.asmart_chat_admin_presence(boolean) to authenticated;
revoke all on function public.asmart_chat_public_presence() from public;
grant execute on function public.asmart_chat_public_presence() to anon, authenticated;
