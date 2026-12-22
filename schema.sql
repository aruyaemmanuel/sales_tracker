-- Sales Tracker: multi-business schema for Supabase (Postgres + Auth + RLS)
-- Run once in Supabase: SQL Editor > New query > paste > Run.
-- Every business's rows are isolated by business_id and Row Level Security.

create extension if not exists pgcrypto;

-- ---------- tables ----------
create table businesses(
  id uuid primary key default gen_random_uuid(),
  name text not null, currency text not null default '',
  vat numeric(5,2) not null default 0, svc numeric(5,2) not null default 0,
  created_at timestamptz not null default now());

create table members(
  business_id uuid not null references businesses on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role text not null check (role in ('owner','manager','staff')),
  primary key (business_id, user_id));

create table categories(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  name text not null, icon text, unique (business_id, name), unique (id, business_id));

create table items(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  category_id uuid, name text not null,
  price numeric(12,2) not null check (price >= 0), cost numeric(12,2),
  track_stock boolean not null default false, unique (id, business_id),
  foreign key (category_id, business_id) references categories (id, business_id));

create table stock_moves(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  item_id uuid not null, qty int not null,
  kind text not null check (kind in ('opening','sale','void_return','adjustment')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (item_id, business_id) references items (id, business_id) on delete cascade);

create table bills(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  n int not null, label text, vat numeric(5,2) not null default 0, svc numeric(5,2) not null default 0,
  walkout_reason text, created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (id, business_id));   -- bill numbers can repeat across offline devices

create table sales(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  bill_id uuid not null, item_id uuid, name text not null,
  price numeric(12,2) not null, cost numeric(12,2),
  adj_type text check (adj_type in ('void','comp','discount')),
  adj_amount numeric(12,2), adj_reason text, adj_by uuid, adj_at timestamptz,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (bill_id, business_id) references bills (id, business_id) on delete cascade);

create table payments(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  bill_id uuid not null, method text not null, amount numeric(12,2) not null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (bill_id, business_id) references bills (id, business_id) on delete cascade);

create table audit_log(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  kind text not null, reason text, detail text, amount numeric(12,2) not null default 0,
  created_by uuid default auth.uid(), created_at timestamptz not null default now());

create table shifts(
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses on delete cascade,
  report text not null, closed_by uuid default auth.uid(), closed_at timestamptz not null default now());

-- ---------- helpers ----------
create function is_member(b uuid) returns boolean language sql stable security definer set search_path = public as
$$ select exists (select 1 from members where business_id = b and user_id = auth.uid()) $$;

create function has_role(b uuid, r text[]) returns boolean language sql stable security definer set search_path = public as
$$ select exists (select 1 from members where business_id = b and user_id = auth.uid() and role = any(r)) $$;

-- Called right after sign-up: creates the business and makes the caller its owner.
create function create_business(p_name text, p_currency text default '') returns uuid
language plpgsql security definer set search_path = public as $$
declare b uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into businesses(name, currency) values (trim(p_name), coalesce(p_currency,'')) returning id into b;
  insert into members values (b, auth.uid(), 'owner');
  return b;
end $$;

-- ---------- row level security ----------
do $$ declare t text; begin
  foreach t in array array['businesses','members','categories','items','stock_moves','bills','sales','payments','audit_log','shifts'] loop
    execute format('alter table %I enable row level security', t);
  end loop;
  foreach t in array array['members','categories','items','stock_moves','bills','sales','payments','audit_log','shifts'] loop
    execute format('create index on %I (business_id)', t);
  end loop;
end $$;

-- businesses (created only through create_business)
create policy biz_read   on businesses for select using (is_member(id));
create policy biz_update on businesses for update using (has_role(id, '{owner,manager}'));

-- members: everyone in a business sees the team; only owners manage it
create policy mem_read   on members for select using (is_member(business_id));
create policy mem_write  on members for all using (has_role(business_id, '{owner}')) with check (has_role(business_id, '{owner}'));

-- menu: everyone reads, managers and owners edit
create policy cat_read on categories for select using (is_member(business_id));
create policy cat_edit on categories for all using (has_role(business_id, '{owner,manager}')) with check (has_role(business_id, '{owner,manager}'));
create policy itm_read on items for select using (is_member(business_id));
create policy itm_edit on items for all using (has_role(business_id, '{owner,manager}')) with check (has_role(business_id, '{owner,manager}'));

-- selling: any member can add; nobody can delete
create policy stk_read on stock_moves for select using (is_member(business_id));
create policy stk_add  on stock_moves for insert with check (is_member(business_id));
create policy bil_read on bills for select using (is_member(business_id));
create policy bil_add  on bills for insert with check (is_member(business_id));
create policy bil_upd  on bills for update using (is_member(business_id));
create policy sal_read on sales for select using (is_member(business_id));
create policy sal_add  on sales for insert with check (is_member(business_id));
create policy sal_adj  on sales for update using (has_role(business_id, '{owner,manager}'));   -- voids, comps, discounts
create policy pay_read on payments for select using (is_member(business_id));
create policy pay_add  on payments for insert with check (is_member(business_id));

-- audit + shift history: members write, managers read
create policy aud_add  on audit_log for insert with check (is_member(business_id));
create policy aud_read on audit_log for select using (has_role(business_id, '{owner,manager}'));
create policy shf_read on shifts for select using (has_role(business_id, '{owner,manager}'));
create policy shf_add  on shifts for insert with check (has_role(business_id, '{owner,manager}'));

-- ---------- sync support ----------
-- synced_at is set by the server on every insert/update so devices can ask "what changed since I last synced?"
create function touch_synced() returns trigger language plpgsql as $$ begin new.synced_at = now(); return new; end $$;
do $$ declare t text; begin
  foreach t in array array['bills','sales','stock_moves','payments','audit_log','shifts'] loop
    execute format('alter table %I add column synced_at timestamptz not null default now()', t);
    execute format('create trigger touch_%1$s before insert or update on %1$I for each row execute function touch_synced()', t);
    execute format('create index on %I (business_id, synced_at)', t);
  end loop;
end $$;

-- ---------- team management (owners only) ----------
create function add_member(p_business uuid, p_email text, p_role text) returns void
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  if not has_role(p_business, '{owner}') then raise exception 'Only the owner can add team members'; end if;
  if p_role not in ('manager','staff') then raise exception 'Role must be manager or staff'; end if;
  select id into u from auth.users where lower(email) = lower(trim(p_email));
  if u is null then raise exception 'That person must sign up first'; end if;
  insert into members values (p_business, u, p_role) on conflict (business_id, user_id) do update set role = excluded.role;
end $$;

create function list_members(p_business uuid) returns table(user_id uuid, email text, role text)
language sql stable security definer set search_path = public as $$
  select m.user_id, u.email::text, m.role from members m join auth.users u on u.id = m.user_id
  where m.business_id = p_business and is_member(p_business) $$;

revoke execute on function create_business(text,text), add_member(uuid,text,text), list_members(uuid) from public, anon;
grant  execute on function create_business(text,text), add_member(uuid,text,text), list_members(uuid) to authenticated;
