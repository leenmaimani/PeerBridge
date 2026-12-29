CREATE TABLE IF NOT EXISTS public.peerbridge_tutor_subjects (
  tutor_id text NOT NULL REFERENCES public.peerbridge_tutors(id) ON DELETE CASCADE,
  subject_id uuid NOT NULL REFERENCES public.peerbridge_subjects(id) ON DELETE RESTRICT,
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  PRIMARY KEY (tutor_id, subject_id)
);

INSERT INTO public.peerbridge_tutor_subjects (tutor_id, subject_id, owner_id)
SELECT tutor.id, tutor.subject_id, tutor.owner_id
FROM public.peerbridge_tutors AS tutor
WHERE tutor.subject_id IS NOT NULL
ON CONFLICT DO NOTHING;

ALTER TABLE public.peerbridge_tutor_subjects ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.peerbridge_tutor_subjects FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.peerbridge_tutor_subjects TO authenticated;

DROP POLICY IF EXISTS peerbridge_owner_and_tutor_read_tutor_subjects
  ON public.peerbridge_tutor_subjects;
CREATE POLICY peerbridge_owner_and_tutor_read_tutor_subjects
  ON public.peerbridge_tutor_subjects FOR SELECT TO authenticated
  USING (
    (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
    OR EXISTS (
      SELECT 1
      FROM public.peerbridge_tutors AS tutor
      WHERE tutor.id = tutor_id
        AND lower(tutor.email) = lower((SELECT auth.jwt() ->> 'email'))
    )
  );

DROP POLICY IF EXISTS peerbridge_owner_manages_tutor_subjects
  ON public.peerbridge_tutor_subjects;
CREATE POLICY peerbridge_owner_manages_tutor_subjects
  ON public.peerbridge_tutor_subjects FOR ALL TO authenticated
  USING (owner_id = (SELECT auth.uid()) AND public.peerbridge_is_owner())
  WITH CHECK (
    owner_id = (SELECT auth.uid())
    AND public.peerbridge_is_owner()
    AND EXISTS (
      SELECT 1
      FROM public.peerbridge_tutors AS tutor
      JOIN public.peerbridge_subjects AS subject
        ON subject.id = public.peerbridge_tutor_subjects.subject_id
      WHERE tutor.id = public.peerbridge_tutor_subjects.tutor_id
        AND tutor.owner_id = public.peerbridge_tutor_subjects.owner_id
        AND subject.owner_id = public.peerbridge_tutor_subjects.owner_id
    )
  );

CREATE OR REPLACE FUNCTION public.peerbridge_set_tutor_subjects(
  p_tutor_id text,
  p_subject_ids uuid[]
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  tutor_owner_id uuid;
  requested_count integer;
  valid_count integer;
BEGIN
  IF NOT public.peerbridge_is_owner() THEN
    RAISE EXCEPTION 'Owner access required';
  END IF;

  SELECT owner_id INTO tutor_owner_id
  FROM public.peerbridge_tutors
  WHERE id = p_tutor_id;

  IF tutor_owner_id IS DISTINCT FROM (SELECT auth.uid()) THEN
    RAISE EXCEPTION 'Tutor profile not found for this owner';
  END IF;

  requested_count := coalesce(cardinality(p_subject_ids), 0);
  IF requested_count = 0 THEN
    RAISE EXCEPTION 'Select at least one subject';
  END IF;

  SELECT count(DISTINCT requested.subject_id) INTO valid_count
  FROM unnest(p_subject_ids) AS requested(subject_id)
  JOIN public.peerbridge_subjects AS subject
    ON subject.id = requested.subject_id
   AND subject.owner_id = tutor_owner_id;

  IF valid_count <> requested_count THEN
    RAISE EXCEPTION 'Every selected subject must belong to this owner';
  END IF;

  DELETE FROM public.peerbridge_tutor_subjects
  WHERE tutor_id = p_tutor_id;

  INSERT INTO public.peerbridge_tutor_subjects (tutor_id, subject_id, owner_id)
  SELECT p_tutor_id, requested.subject_id, tutor_owner_id
  FROM unnest(p_subject_ids) AS requested(subject_id)
  ON CONFLICT DO NOTHING;
END;
$$;

REVOKE ALL ON FUNCTION public.peerbridge_set_tutor_subjects(text, uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peerbridge_set_tutor_subjects(text, uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.peerbridge_is_tutor_for_subject(p_subject_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.peerbridge_tutor_subjects AS assignment
    JOIN public.peerbridge_tutors AS tutor ON tutor.id = assignment.tutor_id
    WHERE assignment.subject_id = p_subject_id
      AND lower(tutor.email) = lower((SELECT auth.jwt() ->> 'email'))
  );
$$;

REVOKE ALL ON FUNCTION public.peerbridge_is_tutor_for_subject(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.peerbridge_is_tutor_for_subject(uuid) TO authenticated;
