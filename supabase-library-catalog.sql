-- Run once in Supabase SQL Editor, after supabase-library.sql
alter table public.library_books add column if not exists subjects text;
alter table public.library_owners add column if not exists public_location text not null default 'Home office'
  check (public_location in ('Home office','Work office','none'));

create policy "owner updates own entry" on public.library_owners for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());
grant update (public_location) on public.library_owners to authenticated;

-- The only thing visitors can read. No borrower names, notes or shelf locations.
create or replace function public.library_catalog()
returns table (title text, authors text, year text, subjects text, cover_url text, available boolean)
language sql stable security definer set search_path = '' as $$
  select b.title, b.authors, b.year, b.subjects, b.cover_url,
    not exists (select 1 from public.library_loans l where l.book_id = b.id and l.returned_on is null)
  from public.library_books b
  join public.library_owners o on o.user_id = b.owner_id and o.public_location = b.location
  order by b.title, b.id
$$;
revoke all on function public.library_catalog() from public;
grant execute on function public.library_catalog() to anon, authenticated;
