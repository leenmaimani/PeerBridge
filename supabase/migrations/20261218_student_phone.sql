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

CREATE UNIQUE INDEX IF NOT EXISTS peerbridge_helped_students_owner_phone_idx
  ON public.peerbridge_helped_students (owner_id, lower(student_phone))
  WHERE student_phone IS NOT NULL;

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

UPDATE public.peerbridge_live_stats
SET students_helped = (
  SELECT (
    count(DISTINCT lower(student_email)) FILTER (WHERE student_email IS NOT NULL) +
    count(DISTINCT lower(student_phone)) FILTER (WHERE student_phone IS NOT NULL)
  )::integer
  FROM public.peerbridge_helped_students
)
WHERE id = true;
