# PeerBridge

PeerBridge lets students request tutoring by subject. The owner reviews requests, sees the tutors assigned to each subject, and contacts the student and tutor to arrange a time.

## Supabase setup

1. For a new Supabase project, run [`supabase/setup.sql`](supabase/setup.sql) in the SQL Editor. For the existing project, the baseline and tutor-profile migrations should already be applied.
2. Run [`supabase/migrations/20261229_subject_requests_google_tutors.sql`](supabase/migrations/20261229_subject_requests_google_tutors.sql), then [`supabase/migrations/20261230_tutor_multiple_subjects.sql`](supabase/migrations/20261230_tutor_multiple_subjects.sql) in the SQL Editor.
3. In **Authentication → Users**, create the owner's email/password account. Copy that user's UUID and register it:

   ```sql
   INSERT INTO public.peerbridge_owners (user_id)
   VALUES ('OWNER_AUTH_USER_UUID');
   ```

4. In Supabase's **URL Configuration**, allow the published site URL `https://leenmaimani.github.io/PeerBridge/` as a redirect URL (and any local development URL you use).
5. Publish `index.html`. The Supabase project URL and publishable key are configured in the page; never put a Supabase service-role key in the website.
6. Sign in to **Owner Portal**, add subjects, then add tutors or edit existing tutor profiles with each tutor's name, curriculum, and one or more subjects. Tutors do not need an email or a portal login.

## How it works

Students provide their name, email, Saudi mobile number (`+9665XXXXXXXX`), subject, subtopic, curriculum, and grade. Their request is stored in Supabase and appears in the Owner Portal with the tutors assigned to that subject. The owner contacts the student and tutor to arrange a time. The owner portal is the website's request-management interface.

The public counters are backed by Supabase. Tutor count reflects tutor profiles; “students helped” counts distinct email addresses after a request is marked completed. The phone number is for tutor contact and does not affect the student count.

The publishable key is intended for browser use. Keep all service-role keys and OAuth client secrets out of the website repository.
