-- AS MART BD Customer Chat setup
-- Run this whole file in Supabase > SQL Editor.
-- IMPORTANT: Before running, replace the email in the final INSERT with the EXISTING admin login email.
create table if not exists public.asmart_chat_admins (
  email text primary key
);
alter table public.asmart_chat_admins enable row level security;
revoke all on public.asmart_chat_admins from anon, authenticated;

create table if not exists public.asmart_chats (
  id uuid primary key default gen_random_uuid(),
  customer_token uuid not null,
  customer_name text not null check (char_length(customer_name) between 1 and 80),
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.asmart_chat_messages (
  id bigint generated always as identity primary key,
  chat_id uuid not null references public.asmart_chats(id) on delete cascade,
  sender text not null check (sender in ('customer','admin','bot')),
  body text not null check (char_length(body) between 1 and 1500),
  created_at timestamptz not null default now()
);
alter table public.asmart_chats enable row level security;
alter table public.asmart_chat_messages enable row level security;
revoke all on public.asmart_chats, public.asmart_chat_messages from anon, authenticated;

create or replace function public.is_asmart_chat_admin()
returns boolean language sql security definer stable set search_path=public as $$
  select exists (
    select 1 from public.asmart_chat_admins
    where email = lower(coalesce(auth.jwt()->>'email',''))
  )
$$;
revoke all on function public.is_asmart_chat_admin() from public, anon;
grant execute on function public.is_asmart_chat_admin() to authenticated;

create or replace function public.asmart_chat_start(p_name text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_id uuid; v_token uuid;
begin
  if char_length(trim(coalesce(p_name,''))) not between 1 and 80 then
    raise exception 'নাম ১ থেকে ৮০ অক্ষরের মধ্যে দিন';
  end if;
  v_token := gen_random_uuid();
  insert into public.asmart_chats(customer_token,customer_name)
  values(v_token,trim(p_name)) returning id into v_id;
  return jsonb_build_object('chat_id',v_id,'token',v_token);
end $$;

create or replace function public.asmart_chat_send(p_chat_id uuid,p_token uuid,p_body text)
returns boolean language plpgsql security definer set search_path=public as $$
begin
  if char_length(trim(coalesce(p_body,''))) not between 1 and 1500 then
    raise exception 'মেসেজ ১ থেকে ১৫০০ অক্ষরের মধ্যে দিন';
  end if;
  if not exists(select 1 from public.asmart_chats where id=p_chat_id and customer_token=p_token and status='open') then
    raise exception 'চ্যাট পাওয়া যায়নি';
  end if;
  insert into public.asmart_chat_messages(chat_id,sender,body)
  values(p_chat_id,'customer',trim(p_body));
  -- Basic FAQ auto-reply (not generative AI)
  if lower(p_body) like '%দাম%' or lower(p_body) like '%price%' then
    insert into public.asmart_chat_messages(chat_id,sender,body) values(p_chat_id,'bot','পণ্যের বর্তমান দাম জানতে পণ্যের নাম লিখুন। বিস্তারিত জানতে অ্যাডমিন শিগগিরই উত্তর দেবেন।');
  elsif lower(p_body) like '%ডেলিভারি%' or lower(p_body) like '%delivery%' then
    insert into public.asmart_chat_messages(chat_id,sender,body) values(p_chat_id,'bot','ডেলিভারি চার্জ ও সময় এলাকা অনুযায়ী ভিন্ন হতে পারে। আপনার এলাকা লিখুন, অ্যাডমিন নিশ্চিত করবেন।');
  elsif lower(p_body) like '%রিটার্ন%' or lower(p_body) like '%ফেরত%' or lower(p_body) like '%return%' then
    insert into public.asmart_chat_messages(chat_id,sender,body) values(p_chat_id,'bot','রিটার্ন/রিফান্ডের নিয়ম জানতে অর্ডার নম্বরসহ লিখুন। অ্যাডমিন নীতিমালা অনুযায়ী সাহায্য করবেন।');
  elsif lower(p_body) like '%পেমেন্ট%' or lower(p_body) like '%payment%' or lower(p_body) like '%বিকাশ%' or lower(p_body) like '%নগদ%' then
    insert into public.asmart_chat_messages(chat_id,sender,body) values(p_chat_id,'bot','পেমেন্ট পদ্ধতি নিশ্চিত করতে আপনার অর্ডারের তথ্য লিখুন। অ্যাডমিন উত্তর দেবেন।');
  end if;
  update public.asmart_chats set updated_at=now() where id=p_chat_id;
  return true;
end $$;

create or replace function public.asmart_chat_messages(p_chat_id uuid,p_token uuid)
returns table(id bigint,sender text,body text,created_at timestamptz)
language sql security definer set search_path=public as $$
  select m.id,m.sender,m.body,m.created_at
  from public.asmart_chat_messages m
  join public.asmart_chats c on c.id=m.chat_id
  where c.id=p_chat_id and c.customer_token=p_token
  order by m.id asc limit 200
$$;

create or replace function public.asmart_chat_admin_list()
returns table(id uuid,customer_name text,status text,created_at timestamptz,updated_at timestamptz)
language plpgsql security definer set search_path=public as $$
begin
  if not public.is_asmart_chat_admin() then raise exception 'অনুমতি নেই'; end if;
  return query select c.id,c.customer_name,c.status,c.created_at,c.updated_at
  from public.asmart_chats c order by c.updated_at desc limit 100;
end $$;

create or replace function public.asmart_chat_admin_messages(p_chat_id uuid)
returns table(id bigint,sender text,body text,created_at timestamptz)
language plpgsql security definer set search_path=public as $$
begin
  if not public.is_asmart_chat_admin() then raise exception 'অনুমতি নেই'; end if;
  return query select m.id,m.sender,m.body,m.created_at
  from public.asmart_chat_messages m where m.chat_id=p_chat_id order by m.id asc limit 300;
end $$;

create or replace function public.asmart_chat_admin_reply(p_chat_id uuid,p_body text)
returns boolean language plpgsql security definer set search_path=public as $$
begin
  if not public.is_asmart_chat_admin() then raise exception 'অনুমতি নেই'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 1500 then
    raise exception 'উত্তর ১ থেকে ১৫০০ অক্ষরের মধ্যে দিন';
  end if;
  if not exists(select 1 from public.asmart_chats where id=p_chat_id) then raise exception 'চ্যাট পাওয়া যায়নি'; end if;
  insert into public.asmart_chat_messages(chat_id,sender,body) values(p_chat_id,'admin',trim(p_body));
  update public.asmart_chats set updated_at=now() where id=p_chat_id;
  return true;
end $$;

create or replace function public.asmart_chat_admin_close(p_chat_id uuid)
returns boolean language plpgsql security definer set search_path=public as $$
begin
  if not public.is_asmart_chat_admin() then raise exception 'অনুমতি নেই'; end if;
  update public.asmart_chats set status='closed',updated_at=now() where id=p_chat_id;
  return found;
end $$;

revoke all on function public.asmart_chat_start(text) from public, authenticated;
revoke all on function public.asmart_chat_send(uuid,uuid,text) from public, authenticated;
revoke all on function public.asmart_chat_messages(uuid,uuid) from public, authenticated;
grant execute on function public.asmart_chat_start(text) to anon;
grant execute on function public.asmart_chat_send(uuid,uuid,text) to anon;
grant execute on function public.asmart_chat_messages(uuid,uuid) to anon;
revoke all on function public.asmart_chat_admin_list() from public, anon;
revoke all on function public.asmart_chat_admin_messages(uuid) from public, anon;
revoke all on function public.asmart_chat_admin_reply(uuid,text) from public, anon;
revoke all on function public.asmart_chat_admin_close(uuid) from public, anon;
grant execute on function public.asmart_chat_admin_list() to authenticated;
grant execute on function public.asmart_chat_admin_messages(uuid) to authenticated;
grant execute on function public.asmart_chat_admin_reply(uuid,text) to authenticated;
grant execute on function public.asmart_chat_admin_close(uuid) to authenticated;

-- Replace this email with the SAME email used for the existing AS MART BD admin login.
-- Do not put your password here.
insert into public.asmart_chat_admins(email) values (lower('sksagorvaibd907@gmail.com')) on conflict (email) do nothing;
