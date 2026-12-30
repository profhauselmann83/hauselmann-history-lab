# Attendance setup (GitHub Pages + Supabase)

## Install (once)
1. Open `supabase-attendance.sql` (top folder of the repo). Copy it into Supabase > SQL Editor,
   replace `YOUR-EMAIL-HERE` on the last lines with your instructor sign-in email, and run it.
2. Open https://profhauselmann.org/attendance/teacher.html, sign in, add a course, paste its roster.

## Each class
Pick the course. A random password is filled in (or type your own). Tick **Show password** to copy it,
click **Open check-in**, then **Full screen**.
The password is never displayed with the QR code; say it aloud or write it on the board. Watch the roll fill in; fix any exceptions by hand.
The QR code changes every 30 seconds, so keep this page on screen; printouts and screenshots won't work.
A phone that scans a fresh code has 5 minutes to finish the form.

## Dashboard
`dashboard.html` shows every unarchived course. Students added partway through a term show as absent
for earlier class days; set those to excused on the instructor page.

## Before you rely on it
- Test with your own phone and a fake student, at the live URL.
- A student in the room can still send a just-scanned link and the password to an absent friend,
  who has to open it within a minute. The one-check-in-per-phone rule stops one phone signing in two people, but a
  private browsing window gets around it. Compare the "here" count with a head count now and then.
- A student locked out after 8 failed tries can be marked by hand in the roll.
- This stores names and attendance in your Supabase project. Check that this is
  acceptable under district FERPA / data policy before loading a real roster.
