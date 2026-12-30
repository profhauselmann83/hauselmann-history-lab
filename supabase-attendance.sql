-- Attendance system. Run once in the Supabase SQL Editor.
-- All tables are prefixed att_ so they won't collide with your course tables.

create table att_teachers (user_id uuid primary key references auth.users(id) on delete cascade);

create table att_courses (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,                       -- e.g. "HIST 101 (MW 9:35)"
  term        text not null default '',
  days        int[] not null default '{}',         -- 0=Sun ... 6=Sat
  start_time  time not null,
  end_time    time not null,
  open_before int  not null default 10,            -- minutes before start
  late_after  int  not null default 10,            -- minutes after start
  tz          text not null default 'America/Los_Angeles',
  archived    boolean not null default false,
  check (end_time > start_time)
);

-- Lets "José  Núñez" match "jose nunez": ignores capitals, accents, extra spaces and punctuation.
create function att_norm(t text) returns text language sql immutable as $$
  select regexp_replace(translate(lower(coalesce(t,'')), 'áàâäãéèêëíìîïóòôöõúùûüñçÁÀÂÄÃÉÈÊËÍÌÎÏÓÒÔÖÕÚÙÛÜÑÇ',
                                  'aaaaaeeeeiiiiooooouuuuncaaaaaeeeeiiiiooooouuuunc'), '[^a-z0-9]', '', 'g')
$$;

create table att_students (
  id         uuid primary key default gen_random_uuid(),
  course_id  uuid not null references att_courses(id) on delete cascade,
  last_name  text not null,
  first_name text not null,
  preferred_name text not null default '',  -- set by the student
  active     boolean not null default true,        -- false = dropped
  name_key   text generated always as (att_norm(first_name) || '|' || att_norm(last_name)) stored,
  unique (course_id, name_key)
);

create table att_sessions (
  id         uuid primary key default gen_random_uuid(),  -- goes in the QR code
  course_id  uuid not null references att_courses(id) on delete cascade,
  class_date date not null,
  opens_at   timestamptz not null,
  late_at    timestamptz not null,
  closes_at  timestamptz not null,
  password   text not null,
  secret     text not null default gen_random_uuid()::text,  -- drives the changing QR code
  unique (course_id, class_date)
);

create table att_records (
  session_id    uuid not null references att_sessions(id) on delete cascade,
  student_ref   uuid not null references att_students(id) on delete cascade,
  status        text not null check (status in ('present','late','absent','excused')),
  device_id     text,
  checked_in_at timestamptz not null default now(),
  primary key (session_id, student_ref)
);
create unique index att_one_per_device on att_records (session_id, device_id) where device_id is not null;

create table att_attempts (               -- failed tries, to stop password guessing
  session_id uuid not null references att_sessions(id) on delete cascade,
  device_id  text not null,
  name_key   text not null,
  at         timestamptz not null default now()
);

create table att_passes (                 -- phones that scanned a fresh code
  session_id uuid not null references att_sessions(id) on delete cascade,
  device_id  text not null,
  expires_at timestamptz not null,
  primary key (session_id, device_id)
);

create function att_is_teacher() returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from att_teachers where user_id = auth.uid()) $$;

-- Only you can read or change anything directly. Students get no table access.
alter table att_teachers enable row level security;
alter table att_courses  enable row level security;
alter table att_students enable row level security;
alter table att_sessions enable row level security;
alter table att_records  enable row level security;
alter table att_attempts enable row level security;
alter table att_passes   enable row level security;

create policy teacher_all on att_courses  for all to authenticated using (att_is_teacher()) with check (att_is_teacher());
create policy teacher_all on att_students for all to authenticated using (att_is_teacher()) with check (att_is_teacher());
create policy teacher_all on att_sessions for all to authenticated using (att_is_teacher()) with check (att_is_teacher());
create policy teacher_all on att_records  for all to authenticated using (att_is_teacher()) with check (att_is_teacher());

grant select, insert, update, delete on att_courses, att_students, att_sessions, att_records to authenticated;

-- Open (or update) today's check-in for a course.
create function att_open_session(p_course uuid, p_password text, p_start time, p_end time)
returns att_sessions language plpgsql security invoker set search_path = public as $$
declare c att_courses; d date; s att_sessions; t0 timestamptz;
begin
  select * into c from att_courses where id = p_course;
  if not found then raise exception 'Course not found'; end if;
  if length(trim(p_password)) < 4 then raise exception 'Password needs at least 4 characters'; end if;
  if p_end <= p_start then raise exception 'End time must be after start time'; end if;
  d  := (now() at time zone c.tz)::date;
  t0 := (d + p_start) at time zone c.tz;
  insert into att_sessions (course_id, class_date, opens_at, late_at, closes_at, password)
  values (c.id, d, t0 - make_interval(mins => c.open_before), t0 + make_interval(mins => c.late_after),
          (d + p_end) at time zone c.tz, trim(p_password))
  on conflict (course_id, class_date) do update
    set opens_at = excluded.opens_at, late_at = excluded.late_at,
        closes_at = excluded.closes_at, password = excluded.password
  returning * into s;
  return s;
end $$;

-- The QR code for one 30-second step.
create function att_code(secret text, step bigint) returns text language sql immutable as
$$ select substr(encode(sha256(convert_to(secret || ':' || step, 'UTF8')), 'hex'), 1, 10) $$;

-- Your screen asks this for the code to display.
create function att_qr(p_session uuid) returns jsonb
language sql volatile security invoker set search_path = public as $$
  select jsonb_build_object(
    'code', att_code(secret, floor(extract(epoch from clock_timestamp()) / 30)::bigint),
    'seconds_left', 30 - mod(floor(extract(epoch from clock_timestamp()))::bigint, 30))
  from att_sessions where id = p_session
$$;

-- A phone presents the scanned code. A fresh one earns that phone 5 minutes to fill in the form.
create function att_scan(p_session uuid, p_code text, p_device text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  s att_sessions; v_step bigint := floor(extract(epoch from now()) / 30)::bigint;
  v_dev text := left(coalesce(p_device,''), 64);
begin
  select * into s from att_sessions where id = p_session;
  if not found then return jsonb_build_object('state','missing'); end if;
  if now() < s.opens_at then return jsonb_build_object('state','early'); end if;
  if now() > s.closes_at then return jsonb_build_object('state','closed'); end if;

  -- accept the code on screen now, or the one just before it
  if length(v_dev) >= 8 and p_code in (att_code(s.secret, v_step), att_code(s.secret, v_step - 1)) then
    insert into att_passes values (s.id, v_dev, now() + interval '5 minutes')
    on conflict (session_id, device_id) do update set expires_at = excluded.expires_at;
  elsif not exists (select 1 from att_passes where session_id = s.id and device_id = v_dev and expires_at > now()) then
    return jsonb_build_object('state','stale');
  end if;

  return jsonb_build_object('state','open', 'choices',
    (select jsonb_agg(jsonb_build_object('id', o.id, 'course', c.name) order by c.name)
       from att_sessions o join att_courses c on c.id = o.course_id
      where now() between o.opens_at and o.closes_at));
end $$;

-- The only way a student can write anything. Every rule is enforced here, on the server.
create function att_check_in(p_session uuid, p_first_name text, p_last_name text, p_password text, p_device text, p_preferred text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  s att_sessions; st att_students; v_status text;
  v_key text := left(att_norm(p_first_name) || '|' || att_norm(p_last_name), 100);
  v_dev text := left(coalesce(p_device,''), 64);
  v_pref text := left(trim(coalesce(p_preferred,'')), 40);
begin
  select * into s from att_sessions where id = p_session;
  if not found or now() < s.opens_at or now() > s.closes_at then
    return jsonb_build_object('ok', false, 'message', 'Check-in is not open right now.');
  end if;
  if length(v_dev) < 8 then
    return jsonb_build_object('ok', false, 'message', 'Please reload the page and try again.');
  end if;

  if not exists (select 1 from att_passes where session_id = s.id and device_id = v_dev and expires_at > now()) then
    return jsonb_build_object('ok', false, 'message', 'Scan the code on screen in your classroom again, and pick that class.');
  end if;

  -- one request at a time per session, so the limits below can't be raced
  perform pg_advisory_xact_lock(hashtext(p_session::text));

  if (select count(*) from att_attempts where session_id = s.id and (device_id = v_dev or name_key = v_key)) >= 8
     or (select count(*) from att_attempts where session_id = s.id) >= 300 then
    return jsonb_build_object('ok', false, 'message', 'Too many failed tries. Please see your instructor.');
  end if;

  select * into st from att_students
   where course_id = s.course_id and active and name_key = v_key;

  if st.id is null or lower(trim(coalesce(p_password,''))) <> lower(s.password) then
    insert into att_attempts (session_id, device_id, name_key) values (s.id, v_dev, v_key);
    return jsonb_build_object('ok', false, 'message', 'That didn''t match. Check your name, course, and today''s password.');
  end if;

  if v_pref <> '' then
    update att_students set preferred_name = v_pref where id = st.id;
    st.preferred_name := v_pref;
  end if;

  if exists (select 1 from att_records where session_id = s.id and student_ref = st.id) then
    return jsonb_build_object('ok', true, 'message', 'Your attendance is already recorded for today. Questions? See your instructor.');
  end if;
  if exists (select 1 from att_records where session_id = s.id and device_id = v_dev) then
    return jsonb_build_object('ok', false, 'message', 'This phone already checked in another student. Please see your instructor.');
  end if;

  v_status := case when now() > s.late_at then 'late' else 'present' end;
  insert into att_records (session_id, student_ref, status, device_id) values (s.id, st.id, v_status, v_dev);
  return jsonb_build_object('ok', true, 'message',
    'Thanks, ' || coalesce(nullif(st.preferred_name,''), st.first_name) || '. You are marked ' || v_status || '.');
end $$;

revoke execute on function att_open_session(uuid,text,time,time) from public, anon;
grant  execute on function att_open_session(uuid,text,time,time) to authenticated;
revoke execute on function att_qr(uuid) from public, anon;
grant  execute on function att_qr(uuid) to authenticated;
grant  execute on function att_scan(uuid,text,text) to anon, authenticated;
grant  execute on function att_check_in(uuid,text,text,text,text,text) to anon, authenticated;

-- LAST STEP: put your sign-in email between the quotes before running.
insert into att_teachers
  select id from auth.users where lower(email) = lower('YOUR-EMAIL-HERE')
  on conflict do nothing;
