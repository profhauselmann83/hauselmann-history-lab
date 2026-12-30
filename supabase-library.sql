-- Run once in Supabase: SQL Editor > New query > paste > Run
-- Only accounts listed here can use the library. Students share this project,
-- so being signed in is not enough.
create table public.library_owners (user_id uuid primary key references auth.users(id) on delete cascade);
alter table public.library_owners enable row level security;
create policy "see own entry" on public.library_owners for select to authenticated
  using (user_id = auth.uid());
grant select on public.library_owners to authenticated;

create table public.library_books (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  isbn text,
  title text not null,
  authors text,
  publisher text,
  year text,
  cover_url text,
  location text not null default 'Home office',
  bookcase text,
  shelf text,
  notes text,
  created_at timestamptz not null default now()
);

create table public.library_loans (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  book_id uuid not null references public.library_books(id) on delete cascade,
  borrower text not null,
  borrowed_on date not null default current_date,
  due_on date,
  returned_on date
);

-- A copy can only be out to one person at a time
create unique index library_one_open_loan on public.library_loans(book_id) where returned_on is null;

alter table public.library_books enable row level security;
alter table public.library_loans enable row level security;

create policy "library owner books" on public.library_books for all to authenticated
  using (owner_id = auth.uid() and exists (select 1 from public.library_owners o where o.user_id = auth.uid()))
  with check (owner_id = auth.uid() and exists (select 1 from public.library_owners o where o.user_id = auth.uid()));

create policy "library owner loans" on public.library_loans for all to authenticated
  using (owner_id = auth.uid() and exists (select 1 from public.library_owners o where o.user_id = auth.uid()))
  with check (owner_id = auth.uid()
    and exists (select 1 from public.library_owners o where o.user_id = auth.uid())
    and exists (select 1 from public.library_books b where b.id = book_id and b.owner_id = auth.uid()));

grant select, insert, update, delete on public.library_books, public.library_loans to authenticated;

-- LAST STEP: put your sign-in email between the quotes before running.
insert into public.library_owners (user_id)
  select id from auth.users where lower(email) = lower('YOUR-EMAIL-HERE');
