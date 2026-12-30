alter table public.library_books add column if not exists call_number text;

drop function public.library_catalog();
create function public.library_catalog()
returns table (id uuid, isbn text, publisher text, title text, authors text, year text, subjects text, cover_url text, available boolean, call_number text)
language sql stable security definer set search_path = '' as $$
  select b.id, b.isbn, b.publisher, b.title, b.authors, b.year, b.subjects, b.cover_url,
    not exists (select 1 from public.library_loans l where l.book_id = b.id and l.returned_on is null),
    b.call_number
  from public.library_books b
  join public.library_owners o on o.user_id = b.owner_id and o.public_location = b.location
  order by b.title, b.id
$$;
revoke all on function public.library_catalog() from public;
grant execute on function public.library_catalog() to anon, authenticated;
