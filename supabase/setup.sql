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
  curriculum text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.peerbridge_tutors
  ADD COLUMN IF NOT EXISTS curriculum text NOT NULL DEFAULT '';

CREATE OR REPLACE VIEW public.peerbridge_public_tutors
WITH (security_invoker = false) AS
  SELECT id, name, subject, curriculum
  FROM public.peerbridge_tutors;

REVOKE ALL ON public.peerbridge_public_tutors FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.peerbridge_public_tutors TO anon, authenticated;

CREATE TABLE IF NOT EXISTS public.peerbridge_helped_students (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  student_email text NOT NULL,
  helped_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS peerbridge_helped_students_owner_email_idx
  ON public.peerbridge_helped_students (owner_id, lower(student_email));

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
        SELECT count(DISTINCT lower(student_email))::integer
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
