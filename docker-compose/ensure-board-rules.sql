-- Match OWAnalytics v1.0.1 docs/board-venue-uniqueness-postgresql.sql.
-- Compare normalized PostgreSQL definitions, not just object names.
BEGIN;
SET LOCAL lock_timeout = '10s';
LOCK TABLE public.boards IN ACCESS EXCLUSIVE MODE;
CREATE TEMP TABLE expected_board_rules ON COMMIT DROP AS
    SELECT venuelist FROM public.boards WITH NO DATA;
ALTER TABLE expected_board_rules ADD CONSTRAINT boards_single_venue_valid CHECK (
    (CASE WHEN jsonb_typeof(venuelist::jsonb) = 'array'
          THEN jsonb_array_length(venuelist::jsonb) = 1
          ELSE false END
     AND (venuelist::jsonb->0->>'id') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') IS TRUE
);
CREATE UNIQUE INDEX boards_one_primary_venue_idx ON expected_board_rules
    ((lower(venuelist::jsonb->0->>'id')));

DO $rules$
DECLARE
    check_def text;
    index_def text;
BEGIN
    SELECT pg_get_constraintdef(oid) INTO STRICT check_def FROM pg_constraint
      WHERE conrelid = 'pg_temp.expected_board_rules'::regclass AND conname = 'boards_single_venue_valid';
    SELECT pg_get_indexdef('pg_temp.boards_one_primary_venue_idx'::regclass, 1, false) INTO index_def;

    IF NOT EXISTS (SELECT FROM pg_constraint WHERE conrelid = 'public.boards'::regclass
                   AND conname = 'boards_single_venue_valid') THEN
        EXECUTE 'ALTER TABLE public.boards ADD CONSTRAINT boards_single_venue_valid ' || check_def;
    END IF;
    IF to_regclass('public.boards_one_primary_venue_idx') IS NULL THEN
        EXECUTE 'CREATE UNIQUE INDEX boards_one_primary_venue_idx ON public.boards ((' || index_def || '))';
    END IF;

    IF NOT EXISTS (SELECT FROM pg_constraint WHERE conrelid = 'public.boards'::regclass
                   AND conname = 'boards_single_venue_valid' AND contype = 'c'
                   AND convalidated AND pg_get_constraintdef(oid) = check_def)
       OR NOT EXISTS (SELECT FROM pg_index WHERE indrelid = 'public.boards'::regclass
                      AND indexrelid = 'public.boards_one_primary_venue_idx'::regclass
                      AND indisunique AND indisvalid AND indisready AND indimmediate
                      AND indpred IS NULL AND indnkeyatts = 1
                      AND pg_get_indexdef(indexrelid, 1, false) = index_def) THEN
        RAISE EXCEPTION 'Unexpected board rules. Inspect public.boards before retrying.';
    END IF;
END;
$rules$;
COMMIT;
