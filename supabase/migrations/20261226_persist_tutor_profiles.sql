ALTER TABLE public.peerbridge_tutors
  ADD COLUMN IF NOT EXISTS curriculum text NOT NULL DEFAULT '';

CREATE OR REPLACE VIEW public.peerbridge_public_tutors
WITH (security_invoker = false) AS
  SELECT id, name, subject, curriculum
  FROM public.peerbridge_tutors;

REVOKE ALL ON public.peerbridge_public_tutors FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.peerbridge_public_tutors TO anon, authenticated;
