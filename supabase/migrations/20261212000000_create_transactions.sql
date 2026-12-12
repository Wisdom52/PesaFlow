-- PesaFlow: transactions extracted on the phone.
-- The original SMS text is deliberately not stored here. It stays on the phone.

create table public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  -- Identifies the same transaction across scans, so syncing again never makes duplicates
  dedupe_key text not null,
  transaction_id text,
  provider text not null,
  transaction_type text not null,
  amount numeric(14, 2) not null,
  fee numeric(14, 2) not null default 0,
  balance numeric(14, 2),
  recipient text,
  sender text,
  phone text,
  account_number text,
  category text not null default 'General',
  -- Date and time as written in the SMS
  date_str text,
  time_str text,
  -- When the phone received the SMS
  occurred_at timestamptz not null,
  created_at timestamptz not null default now(),
  unique (user_id, dedupe_key)
);

-- Each signed-in user can reach only their own rows. Visitors who are not signed in get nothing.
alter table public.transactions enable row level security;

revoke all on public.transactions from anon, authenticated;
grant select, insert, update, delete on public.transactions to authenticated;

create policy "Users read their own transactions" on public.transactions
  for select to authenticated using ((select auth.uid()) = user_id);

create policy "Users add their own transactions" on public.transactions
  for insert to authenticated with check ((select auth.uid()) = user_id);

create policy "Users update their own transactions" on public.transactions
  for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create policy "Users delete their own transactions" on public.transactions
  for delete to authenticated using ((select auth.uid()) = user_id);
