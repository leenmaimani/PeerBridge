CREATE TABLE IF NOT EXISTS public.peerbridge_owners (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.peerbridge_live_stats (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  tutor_count integer NOT NULL DEFAULT 0,
  students_helped integer NOT NULL DEFAULT 0
);

INSERT INTO public.peerbridge_live_stats (id)
VALUES (true)
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.peerbridge_tutors (
  id text PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  name text NOT NULL,
  subject text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.peerbridge_helped_students (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  student_email text,
  student_phone text,
  helped_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.peerbridge_helped_students
  ALTER COLUMN student_email DROP NOT NULL;
ALTER TABLE public.peerbridge_helped_students
  ADD COLUMN IF NOT EXISTS student_phone text;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'peerbridge_helped_students_one_contact'
      AND conrelid = 'public.peerbridge_helped_students'::regclass
  ) THEN
    ALTER TABLE public.peerbridge_helped_students
      ADD CONSTRAINT peerbridge_helped_students_one_contact
      CHECK ((student_email IS NOT NULL)::integer + (student_phone IS NOT NULL)::integer = 1);
  END IF;
END;
$$;

CREATE UNIQUE INDEX IF NOT EXISTS peerbridge_helped_students_owner_email_idx
  ON public.peerbridge_helped_students (owner_id, lower(student_email));
CREATE UNIQUE INDEX IF NOT EXISTS peerbridge_helped_students_owner_phone_idx
  ON public.peerbridge_helped_students (owner_id, lower(student_phone))
  WHERE student_phone IS NOT NULL;

ALTER TABLE public.peerbridge_owners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.peerbridge_live_stats ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.peerbridge_tutors ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.peerbridge_helped_students ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.peerbridge_owners FROM anon, authenticated;
REVOKE ALL ON public.peerbridge_live_stats FROM anon, authenticated;
REVOKE ALL ON public.peerbridge_tutors FROM anon, authenticated;
REVOKE ALL ON public.peerbridge_helped_students FROM anon, authenticated;

GRANT SELECT ON public.peerbridge_owners TO authenticated;
GRANT SELECT ON public.peerbridge_live_stats TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.peerbridge_tutors TO authenticated;

DROP POLICY IF EXISTS peerbridge_owner_reads_own_membership ON public.peerbridge_owners;
CREATE POLICY peerbridge_owner_reads_own_membership
  ON public.peerbridge_owners FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS peerbridge_stats_are_publicly_readable ON public.peerbridge_live_stats;
CREATE POLICY peerbridge_stats_are_publicly_readable
  ON public.peerbridge_live_stats FOR SELECT TO anon, authenticated
  USING (true);

CREATE OR REPLACE FUNCTION public.peerbridge_is_owner()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.peerbridge_owners
    WHERE user_id = (SELECT auth.uid())
  );
$$;

REVOKE ALL ON FUNCTION public.peerbridge_is_owner() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peerbridge_is_owner() TO authenticated;

DROP POLICY IF EXISTS peerbridge_owner_manages_tutors ON public.peerbridge_tutors;
CREATE POLICY peerbridge_owner_manages_tutors
  ON public.peerbridge_tutors FOR ALL TO authenticated
  USING (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
  WITH CHECK (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner());

CREATE OR REPLACE FUNCTION public.peerbridge_refresh_live_stats()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  UPDATE public.peerbridge_live_stats
  SET tutor_count = (SELECT count(*)::integer FROM public.peerbridge_tutors),
      students_helped = (
        SELECT (
          count(DISTINCT lower(student_email)) FILTER (WHERE student_email IS NOT NULL) +
          count(DISTINCT lower(student_phone)) FILTER (WHERE student_phone IS NOT NULL)
        )::integer
        FROM public.peerbridge_helped_students
      )
  WHERE id = true;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.peerbridge_refresh_live_stats() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS peerbridge_refresh_stats_from_tutors ON public.peerbridge_tutors;
CREATE TRIGGER peerbridge_refresh_stats_from_tutors
  AFTER INSERT OR UPDATE OR DELETE ON public.peerbridge_tutors
  FOR EACH STATEMENT EXECUTE FUNCTION public.peerbridge_refresh_live_stats();

DROP TRIGGER IF EXISTS peerbridge_refresh_stats_from_helped_students ON public.peerbridge_helped_students;
CREATE TRIGGER peerbridge_refresh_stats_from_helped_students
  AFTER INSERT OR UPDATE OR DELETE ON public.peerbridge_helped_students
  FOR EACH STATEMENT EXECUTE FUNCTION public.peerbridge_refresh_live_stats();

CREATE OR REPLACE FUNCTION public.peerbridge_mark_student_helped(p_student_email text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.peerbridge_is_owner() THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;
  IF p_student_email IS NULL OR position('@' IN trim(p_student_email)) < 2 THEN
    RAISE EXCEPTION 'A valid student email is required';
  END IF;
  INSERT INTO public.peerbridge_helped_students (owner_id, student_email)
  VALUES ((SELECT auth.uid()), lower(trim(p_student_email)))
  ON CONFLICT (owner_id, lower(student_email)) DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION public.peerbridge_mark_student_helped(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peerbridge_mark_student_helped(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.peerbridge_mark_student_helped_by_phone(p_student_phone text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.peerbridge_is_owner() THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;
  IF p_student_phone IS NULL OR trim(p_student_phone) !~ '^\+9665[0-9]{8}$' THEN
    RAISE EXCEPTION 'A valid Saudi mobile number in +9665XXXXXXXX format is required';
  END IF;
  INSERT INTO public.peerbridge_helped_students (owner_id, student_phone)
  VALUES ((SELECT auth.uid()), trim(p_student_phone))
  ON CONFLICT (owner_id, (lower(student_phone))) WHERE student_phone IS NOT NULL DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION public.peerbridge_mark_student_helped_by_phone(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peerbridge_mark_student_helped_by_phone(text) TO authenticated;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'peerbridge_live_stats'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.peerbridge_live_stats;
  END IF;
END;
$$;
