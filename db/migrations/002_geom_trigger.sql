-- Apply to existing databases that were initialised before the geom trigger was added.
-- Safe to run multiple times (uses CREATE OR REPLACE + IF NOT EXISTS pattern).

CREATE OR REPLACE FUNCTION sync_geom_from_latlon()
RETURNS TRIGGER AS $$
BEGIN
  IF NEW.latitude IS NOT NULL AND NEW.longitude IS NOT NULL THEN
    NEW.geom = ST_SetSRID(ST_MakePoint(NEW.longitude, NEW.latitude), 4326)::geography;
  ELSE
    NEW.geom = NULL;
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger WHERE tgname = 'reports_sync_geom'
  ) THEN
    CREATE TRIGGER reports_sync_geom
      BEFORE INSERT OR UPDATE ON reports
      FOR EACH ROW EXECUTE FUNCTION sync_geom_from_latlon();
  END IF;
END;
$$;

-- Backfill geom for any rows that already have lat/lon
UPDATE reports
SET geom = ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)::geography
WHERE latitude IS NOT NULL AND longitude IS NOT NULL AND geom IS NULL;
