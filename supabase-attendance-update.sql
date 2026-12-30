-- Adds preferred names. Keeps your courses, rosters and attendance. Safe to run twice.
begin;

alter table att_students add column if not exists preferred_name text not null default '';
drop function if exists att_check_in(uuid,text,text,text,text);

-- The only way a student can write anything. Every rule is enforced here, on the server.
create or replace function att_check_in(p_session uuid, p_first_name text, p_last_name text, p_password text, p_device text, p_preferred text default '')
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

grant execute on function att_check_in(uuid,text,text,text,text,text) to anon, authenticated;
notify pgrst, 'reload schema';
commit;
