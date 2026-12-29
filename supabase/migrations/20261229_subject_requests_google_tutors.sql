CREATE TABLE IF NOT EXISTS public.peerbridge_subjects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS peerbridge_subjects_owner_name_idx
  ON public.peerbridge_subjects (owner_id, lower(name));

ALTER TABLE public.peerbridge_tutors
  ADD COLUMN IF NOT EXISTS email text,
  ADD COLUMN IF NOT EXISTS subject_id uuid;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'peerbridge_tutors_subject_id_fkey'
      AND conrelid = 'public.peerbridge_tutors'::regclass
  ) THEN
    ALTER TABLE public.peerbridge_tutors
      ADD CONSTRAINT peerbridge_tutors_subject_id_fkey
      FOREIGN KEY (subject_id) REFERENCES public.peerbridge_subjects(id) ON DELETE RESTRICT;
  END IF;
END;
$$;

INSERT INTO public.peerbridge_subjects (owner_id, name)
SELECT DISTINCT owner_id, trim(subject)
FROM public.peerbridge_tutors
WHERE nullif(trim(subject), '') IS NOT NULL
ON CONFLICT DO NOTHING;

UPDATE public.peerbridge_tutors AS tutor
SET subject_id = subject.id
FROM public.peerbridge_subjects AS subject
WHERE tutor.subject_id IS NULL
  AND tutor.owner_id = subject.owner_id
  AND lower(trim(tutor.subject)) = lower(subject.name);

CREATE UNIQUE INDEX IF NOT EXISTS peerbridge_tutors_email_idx
  ON public.peerbridge_tutors (lower(email))
  WHERE email IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.peerbridge_session_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  subject_id uuid NOT NULL REFERENCES public.peerbridge_subjects(id) ON DELETE RESTRICT,
  student_name text NOT NULL,
  student_email text NOT NULL,
  student_phone text NOT NULL,
  subtopic text NOT NULL,
  curriculum text NOT NULL,
  grade text NOT NULL CHECK (grade IN ('Grade 9', 'Grade 10', 'Grade 11', 'Grade 12')),
  status text NOT NULL DEFAULT 'Pending' CHECK (status IN ('Pending', 'Confirmed', 'Completed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (position('@' IN trim(student_email)) > 1),
  CHECK (trim(student_phone) ~ '^\+9665[0-9]{8}$')
);

CREATE INDEX IF NOT EXISTS peerbridge_session_requests_owner_created_idx
  ON public.peerbridge_session_requests (owner_id, created_at DESC);
CREATE INDEX IF NOT EXISTS peerbridge_session_requests_subject_created_idx
  ON public.peerbridge_session_requests (subject_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.peerbridge_validate_tutor_subject()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.subject_id IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.peerbridge_subjects
    WHERE id = NEW.subject_id AND owner_id = NEW.owner_id
  ) THEN
    RAISE EXCEPTION 'Tutor subject must belong to the same owner';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS peerbridge_validate_tutor_subject ON public.peerbridge_tutors;
CREATE TRIGGER peerbridge_validate_tutor_subject
  BEFORE INSERT OR UPDATE OF owner_id, subject_id ON public.peerbridge_tutors
  FOR EACH ROW EXECUTE FUNCTION public.peerbridge_validate_tutor_subject();

CREATE OR REPLACE FUNCTION public.peerbridge_assign_request_owner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  SELECT owner_id INTO NEW.owner_id
  FROM public.peerbridge_subjects
  WHERE id = NEW.subject_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Subject not found';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS peerbridge_assign_request_owner ON public.peerbridge_session_requests;
CREATE TRIGGER peerbridge_assign_request_owner
  BEFORE INSERT ON public.peerbridge_session_requests
  FOR EACH ROW EXECUTE FUNCTION public.peerbridge_assign_request_owner();

ALTER TABLE public.peerbridge_subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.peerbridge_session_requests ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.peerbridge_subjects FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.peerbridge_session_requests FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.peerbridge_subjects TO authenticated;
GRANT SELECT, INSERT, DELETE ON public.peerbridge_session_requests TO authenticated;
GRANT INSERT ON public.peerbridge_session_requests TO anon;

DROP POLICY IF EXISTS peerbridge_owner_manages_subjects ON public.peerbridge_subjects;
CREATE POLICY peerbridge_owner_manages_subjects
  ON public.peerbridge_subjects FOR ALL TO authenticated
  USING (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
  WITH CHECK (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner());

DROP POLICY IF EXISTS peerbridge_tutors_read_own_profile ON public.peerbridge_tutors;
CREATE POLICY peerbridge_tutors_read_own_profile
  ON public.peerbridge_tutors FOR SELECT TO authenticated
  USING (
    lower(email) = lower((SELECT auth.jwt() ->> 'email'))
    OR (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
  );

CREATE OR REPLACE VIEW public.peerbridge_public_subjects
WITH (security_invoker = false) AS
  SELECT id, name
  FROM public.peerbridge_subjects;

REVOKE ALL ON public.peerbridge_public_subjects FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.peerbridge_public_subjects TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.peerbridge_is_tutor_for_subject(p_subject_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.peerbridge_tutors
    WHERE subject_id = p_subject_id
      AND lower(email) = lower((SELECT auth.jwt() ->> 'email'))
  );
$$;

REVOKE ALL ON FUNCTION public.peerbridge_is_tutor_for_subject(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peerbridge_is_tutor_for_subject(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.peerbridge_subject_is_public(p_owner_id uuid, p_subject_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.peerbridge_subjects
    WHERE id = p_subject_id AND owner_id = p_owner_id
  );
$$;

REVOKE ALL ON FUNCTION public.peerbridge_subject_is_public(uuid, uuid) FROM PUBLIC, authenticated;
GRANT EXECUTE ON FUNCTION public.peerbridge_subject_is_public(uuid, uuid) TO anon, authenticated;

DROP POLICY IF EXISTS peerbridge_public_creates_session_requests ON public.peerbridge_session_requests;
CREATE POLICY peerbridge_public_creates_session_requests
  ON public.peerbridge_session_requests FOR INSERT TO anon, authenticated
  WITH CHECK (
    status = 'Pending'
    AND public.peerbridge_subject_is_public(owner_id, subject_id)
  );

DROP POLICY IF EXISTS peerbridge_owner_and_subject_tutors_read_requests ON public.peerbridge_session_requests;
CREATE POLICY peerbridge_owner_and_subject_tutors_read_requests
  ON public.peerbridge_session_requests FOR SELECT TO authenticated
  USING (
    (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
    OR public.peerbridge_is_tutor_for_subject(subject_id)
  );

DROP POLICY IF EXISTS peerbridge_owner_and_subject_tutors_delete_requests ON public.peerbridge_session_requests;
CREATE POLICY peerbridge_owner_and_subject_tutors_delete_requests
  ON public.peerbridge_session_requests FOR DELETE TO authenticated
  USING (
    (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
    OR public.peerbridge_is_tutor_for_subject(subject_id)
  );

CREATE OR REPLACE FUNCTION public.peerbridge_set_session_request_status(
  p_request_id uuid,
  p_status text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  request_row public.peerbridge_session_requests%ROWTYPE;
BEGIN
  IF p_status NOT IN ('Confirmed', 'Completed') THEN
    RAISE EXCEPTION 'Unsupported session request status';
  END IF;

  SELECT * INTO request_row
  FROM public.peerbridge_session_requests
  WHERE id = p_request_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session request not found';
  END IF;

  IF NOT (
    (request_row.owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
    OR public.peerbridge_is_tutor_for_subject(request_row.subject_id)
  ) THEN
    RAISE EXCEPTION 'Owner or assigned tutor access required';
  END IF;

  IF NOT (
    (request_row.status = 'Pending' AND p_status = 'Confirmed')
    OR (request_row.status = 'Confirmed' AND p_status = 'Completed')
  ) THEN
    RAISE EXCEPTION 'Session request must be confirmed before it can be completed';
  END IF;

  IF p_status = 'Completed' THEN
    INSERT INTO public.peerbridge_helped_students (owner_id, student_email)
    VALUES (request_row.owner_id, lower(trim(request_row.student_email)))
    ON CONFLICT (owner_id, lower(student_email)) DO NOTHING;
  END IF;

  UPDATE public.peerbridge_session_requests
  SET status = p_status
  WHERE id = p_request_id;
END;
$$;

REVOKE ALL ON FUNCTION public.peerbridge_set_session_request_status(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peerbridge_set_session_request_status(uuid, text) TO authenticated;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'peerbridge_session_requests'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.peerbridge_session_requests;
  END IF;
END;
$$;
