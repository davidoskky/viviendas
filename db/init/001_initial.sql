CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ── Enums ──────────────────────────────────────────────────────────────────

CREATE TYPE report_status AS ENUM (
  'pending',
  'approved',
  'rejected',
  'needs_review'
);

CREATE TYPE report_category AS ENUM (
  'suspected_tourist_flat',
  'licensed_tourist_flat',
  'empty_flat',
  'empty_building',
  'community_space',
  'cultural_point',
  'other'
);

-- ── Users ─────────────────────────────────────────────────────────────────

CREATE TABLE users (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name          TEXT NOT NULL DEFAULT '',
  email         TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  role          TEXT NOT NULL DEFAULT 'member',
  created_at    TIMESTAMP NOT NULL DEFAULT now()
);

-- ── Reports ───────────────────────────────────────────────────────────────

CREATE TABLE reports (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),

  status            report_status NOT NULL DEFAULT 'pending',
  category          report_category NOT NULL,
  report_scope      TEXT,

  address           TEXT,
  floor_unit        TEXT,
  units_affected    INTEGER,
  license_number    TEXT,
  months_vacant     INTEGER,
  latitude          DOUBLE PRECISION,
  longitude         DOUBLE PRECISION,
  geom              GEOGRAPHY(POINT, 4326),
  osm_building_id   BIGINT,

  public_description  TEXT,
  internal_notes      TEXT,

  source_type       TEXT,
  evidence_url      TEXT,

  submitter_email   TEXT,
  submitter_ip_hash TEXT,

  created_at        TIMESTAMP NOT NULL DEFAULT now(),
  updated_at        TIMESTAMP NOT NULL DEFAULT now(),

  reviewed_at       TIMESTAMP,
  reviewed_by       UUID REFERENCES users(id)
);

CREATE INDEX reports_status_idx ON reports(status);
CREATE INDEX reports_geom_idx ON reports USING GIST(geom);

-- ── Report events (audit log) ─────────────────────────────────────────────

CREATE TABLE report_events (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id   UUID NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  user_id     UUID REFERENCES users(id),
  event_type  TEXT NOT NULL,
  old_status  TEXT,
  new_status  TEXT,
  note        TEXT,
  created_at  TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX report_events_report_idx ON report_events(report_id);

-- ── Auto-update updated_at ─────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION touch_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER reports_updated_at
  BEFORE UPDATE ON reports
  FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- ── Auto-populate geom from latitude/longitude ─────────────────────────────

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

CREATE TRIGGER reports_sync_geom
  BEFORE INSERT OR UPDATE ON reports
  FOR EACH ROW EXECUTE FUNCTION sync_geom_from_latlon();
