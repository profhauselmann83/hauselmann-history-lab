-- Run once in Supabase SQL Editor, after supabase-library-catalog.sql
create table public.library_requests (
  id uuid primary key default gen_random_uuid(),
  book_id uuid not null references public.library_books(id) on delete cascade,
  name text not null,
  email text not null,
  note text,
  status text not null default 'pending' check (status in ('pending','approved','declined')),
  created_at timestamptz not null default now()
);
alter table public.library_requests enable row level security;

create policy "library owner requests" on public.library_requests for all to authenticated
  using (exists (select 1 from public.library_books b join public.library_owners o on o.user_id = b.owner_id
                 where b.id = book_id and o.user_id = auth.uid()))
  with check (exists (select 1 from public.library_books b join public.library_owners o on o.user_id = b.owner_id
                 where b.id = book_id and o.user_id = auth.uid()));
grant select, update, delete on public.library_requests to authenticated;

-- Visitors cannot read or write the table; they can only call this function
create or replace function public.library_request(p_book uuid, p_name text, p_email text, p_note text default '')
returns text language plpgsql security definer set search_path = '' as $$
declare v_email text := lower(trim(p_email)); v_name text := trim(p_name);
begin
  if v_email is null or v_email !~ '^[a-z0-9._%+-]+@my\.yosemite\.edu$' or length(v_email) > 120 then
    return 'Please use your @my.yosemite.edu email address.';
  end if;
  if v_name is null or length(v_name) not between 2 and 80 then return 'Please enter your name.'; end if;
  if not exists (select 1 from public.library_books b
      join public.library_owners o on o.user_id = b.owner_id and o.public_location = b.location
      where b.id = p_book) then return 'That book is not available to request.'; end if;
  if exists (select 1 from public.library_loans where book_id = p_book and returned_on is null) then
    return 'That book is checked out right now.';
  end if;
  if exists (select 1 from public.library_requests where book_id = p_book and email = v_email and status = 'pending') then
    return 'You have already requested this book.';
  end if;
  if (select count(*) from public.library_requests where email = v_email and status = 'pending') >= 3
     or (select count(*) from public.library_requests where status = 'pending') >= 100 then
    return 'Too many requests are waiting. Please ask Prof. Hauselmann directly.';
  end if;
  insert into public.library_requests (book_id, name, email, note) values (p_book, v_name, v_email, left(p_note, 300));
  return 'ok';
end $$;
revoke all on function public.library_request(uuid,text,text,text) from public;
grant execute on function public.library_request(uuid,text,text,text) to anon, authenticated;

-- The student page now also needs each book's id, ISBN and publisher
drop function public.library_catalog();
create function public.library_catalog()
returns table (id uuid, isbn text, publisher text, title text, authors text, year text, subjects text, cover_url text, available boolean)
language sql stable security definer set search_path = '' as $$
  select b.id, b.isbn, b.publisher, b.title, b.authors, b.year, b.subjects, b.cover_url,
    not exists (select 1 from public.library_loans l where l.book_id = b.id and l.returned_on is null)
  from public.library_books b
  join public.library_owners o on o.user_id = b.owner_id and o.public_location = b.location
  order by b.title, b.id
$$;
revoke all on function public.library_catalog() from public;
grant execute on function public.library_catalog() to anon, authenticated;
