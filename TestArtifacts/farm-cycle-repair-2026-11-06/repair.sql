BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '15s';
-- Serialize the one-time correction; the guard is restored before commit.
LOCK TABLE public.farms IN ACCESS EXCLUSIVE MODE;
DO $$
BEGIN
 IF (SELECT active_cycle_number FROM public.farms WHERE id='39485cea-1cb5-46d2-bcaa-af7e0bdbba7b') <> 2
 THEN RAISE EXCEPTION 'Farm changed since inspection'; END IF;
 IF EXISTS (SELECT 1 FROM public.farm_touches WHERE farm_id='39485cea-1cb5-46d2-bcaa-af7e0bdbba7b' AND cycle_number NOT IN (1,2,3))
 THEN RAISE EXCEPTION 'Unexpected cycle'; END IF;
END $$;
UPDATE public.farm_touches SET cycle_number=1, updated_at=now()
WHERE farm_id='39485cea-1cb5-46d2-bcaa-af7e0bdbba7b' AND cycle_number IN (2,3);
ALTER TABLE public.farms DISABLE TRIGGER guard_farm_active_cycle;
UPDATE public.farms SET active_cycle_number=1, updated_at=now()
WHERE id='39485cea-1cb5-46d2-bcaa-af7e0bdbba7b';
ALTER TABLE public.farms ENABLE TRIGGER guard_farm_active_cycle;
COMMIT;
SELECT active_cycle_number FROM public.farms WHERE id='39485cea-1cb5-46d2-bcaa-af7e0bdbba7b';
