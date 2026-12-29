# PeerBridge

PeerBridge lets students request tutoring by subject. Tutors assigned to that subject can sign in and contact students to arrange a time.

## Supabase setup

1. For a new Supabase project, run [`supabase/setup.sql`](supabase/setup.sql) in the SQL Editor. For the existing project, the baseline and tutor-profile migrations should already be applied.
2. Run [`supabase/migrations/20261229_subject_requests_google_tutors.sql`](supabase/migrations/20261229_subject_requests_google_tutors.sql), then [`supabase/migrations/20261230_tutor_multiple_subjects.sql`](supabase/migrations/20261230_tutor_multiple_subjects.sql) in the SQL Editor.
3. In **Authentication → Users**, create the owner's email/password account. Copy that user's UUID and register it:

   ```sql
   INSERT INTO public.peerbridge_owners (user_id)
   VALUES ('OWNER_AUTH_USER_UUID');
   ```

4. Enable Google under **Authentication → Sign In / Providers** in Supabase. Configure the OAuth client in Google Cloud with Supabase's callback URL. In Supabase's **URL Configuration**, allow the published site URL `https://leenmaimani.github.io/PeerBridge/` as a redirect URL (and any local development URL you use).
5. Publish `index.html`. The Supabase project URL and publishable key are configured in the page; never put a Supabase service-role key in the website.
6. Sign in to **Owner Portal**, add subjects, then add tutors or edit existing tutor profiles with each tutor's Google email and one or more subjects. Existing tutors must be assigned at least one subject and an email before they can sign in.

## How it works

Students provide their name, email, Saudi mobile number (`+9665XXXXXXXX`), subject, subtopic, curriculum, and grade. Their request is stored in Supabase; the selected subject's tutors can view it and contact the student to arrange a time. Student contact information is visible only to the owner and tutors assigned to that subject.

The public counters are backed by Supabase. Tutor count reflects tutor profiles; “students helped” counts distinct email addresses after a request is marked completed. The phone number is for tutor contact and does not affect the student count.

The publishable key is intended for browser use. Keep all service-role keys and OAuth client secrets out of the website repository.
