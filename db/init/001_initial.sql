CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ── Enums ──────────────────────────────────────────────────────────────────

CREATE TYPE report_status AS ENUM (
  'pending',
  'approved',
  'rejected',
  'needs_review'
);

-- What a report points at. 'zone' is an observation about a whole area
-- (rent rises, closing shops, …) and has no point of its own.
CREATE TYPE report_scope AS ENUM (
  'flat',
  'building',
  'place',
  'zone'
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

-- ── Categories ────────────────────────────────────────────────────────────
-- Data, not an enum: the list is still evolving, and adding or retiring a
-- category is an INSERT/UPDATE here (no code change). Labels live here too
-- for the same reason. `scopes` limits which report scopes may use it.

CREATE TABLE categories (
  slug        TEXT PRIMARY KEY,
  label_gl    TEXT NOT NULL,
  label_es    TEXT NOT NULL,
  scopes      report_scope[] NOT NULL,
  color       TEXT NOT NULL DEFAULT '#7f8c8d',
  -- Map symbol: a name from public/js/map_icons.js (unknown names show "ellipsis")
  icon        TEXT NOT NULL DEFAULT 'ellipsis',
  sort_order  INTEGER NOT NULL DEFAULT 0,
  active      BOOLEAN NOT NULL DEFAULT true
);

INSERT INTO categories (slug, label_gl, label_es, scopes, color, icon, sort_order) VALUES
  ('tourist_flat_unlicensed', 'Piso turístico sen licenza',        'Piso turístico sin licencia',        '{flat,building}',            '#e74c3c', 'luggage',        10),
  ('empty_flat',              'Piso baleiro',                      'Piso vacío',                         '{flat}',                     '#3498db', 'door-closed',    20),
  ('empty_building',          'Edificio baleiro',                  'Edificio vacío',                     '{building}',                 '#8e44ad', 'building-2',     30),
  ('substandard_housing',     'Infravivenda',                      'Infravivienda',                      '{flat,building,zone}',       '#c0392b', 'triangle-alert', 40),
  ('lost_social_housing',     'Vivenda protexida desprotexida',    'Vivienda protegida desprotegida',    '{flat,building}',            '#d35400', 'shield-off',     50),
  ('rent_abuse',              'Abuso no aluguer',                  'Abuso en el alquiler',               '{flat,building,zone}',       '#e67e22', 'trending-up',    60),
  ('real_estate_agency',      'Inmobiliaria',                      'Inmobiliaria',                       '{place}',                    '#f1c40f', 'key-round',      70),
  ('touristification',        'Turistificación',                   'Turistificación',                    '{building,place,zone}',      '#e84393', 'shopping-bag',   80),
  ('community_space',         'Espazo comunitario',                'Espacio comunitario',                '{building,place}',           '#27ae60', 'users',          90),
  ('community_space_closed',  'Espazo comunitario pechado',        'Espacio comunitario cerrado',        '{building,place}',           '#16a085', 'lock',           100),
  ('other',                   'Outro',                             'Otro',                               '{flat,building,place,zone}', '#7f8c8d', 'ellipsis',       1000);

-- ── Page texts ────────────────────────────────────────────────────────────
-- About/privacy texts as edited by admins (simple format, see
-- ConfigModel.render_simple). No row: the built-in text from config/locales.jl.

CREATE TABLE page_texts (
  page        TEXT NOT NULL CHECK (page IN ('about', 'privacy')),
  locale      TEXT NOT NULL CHECK (locale IN ('gl', 'es')),
  body        TEXT NOT NULL,
  updated_at  TIMESTAMP NOT NULL DEFAULT now(),
  updated_by  UUID REFERENCES users(id) ON DELETE SET NULL,
  PRIMARY KEY (page, locale)
);

-- ── Zones ─────────────────────────────────────────────────────────────────
-- Neighbourhoods reports are grouped by. `geom` is optional for now; once
-- outlines exist, point reports can be assigned to a zone automatically.

CREATE TABLE zones (
  slug        TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  sort_order  INTEGER NOT NULL DEFAULT 0,
  geom        GEOGRAPHY(MULTIPOLYGON, 4326)
);

INSERT INTO zones (slug, name) VALUES
  ('basquinos',              'Basquiños'),
  ('belvis',                 'Belvís'),
  ('conxo',                  'Conxo'),
  ('ensanche',               'Ensanche'),
  ('figueiras-pedroso',      'Figueiras / Pedroso'),
  ('fontinas',               'Fontiñas'),
  ('galeras',                'Galeras'),
  ('larano',                 'Laraño'),
  ('meixonfrio',             'Meixonfrío'),
  ('poligono-tambre',        'Polígono do Tambre'),
  ('san-lazaro',             'San Lázaro'),
  ('san-pedro-concheiros',   'San Pedro / Concheiros'),
  ('santa-marta-campus-sur', 'Santa Marta / Campus Sur'),
  ('sar-pontepedrina',       'Sar / Pontepedriña'),
  ('vista-alegre-romano',    'Vista Alegre / Romaño'),
  ('zona-vella',             'Zona Vella');

-- ── Reports ───────────────────────────────────────────────────────────────

CREATE TABLE reports (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),

  status            report_status NOT NULL DEFAULT 'pending',
  report_scope      report_scope NOT NULL,
  category          TEXT NOT NULL REFERENCES categories(slug),
  zone              TEXT REFERENCES zones(slug),

  -- Address, split the way the field sheets and the REAT registry record it
  street            TEXT,
  street_number     TEXT,           -- text: "S/N", "2-4", "58A"
  floor             TEXT,
  door              TEXT,           -- door or letter ("B", "dereita")
  postal_code       TEXT,

  latitude          DOUBLE PRECISION,
  longitude         DOUBLE PRECISION,
  geom              GEOGRAPHY(POINT, 4326),
  osm_building_id   BIGINT,

  units_affected    INTEGER,
  license_number    TEXT,               -- REAT licence the report is about (linked by staff)
  reat_unlisted_on  DATE,               -- staff checked the REAT on this date: no licence
  months_vacant     INTEGER,
  observed_year     INTEGER CHECK (observed_year BETWEEN 1900 AND 2100),

  public_description  TEXT,
  internal_notes      TEXT,

  source_type       TEXT,
  evidence_url      TEXT,

  submitter_email   TEXT,
  submitter_ip_hash TEXT,

  created_at        TIMESTAMP NOT NULL DEFAULT now(),
  updated_at        TIMESTAMP NOT NULL DEFAULT now(),

  reviewed_at       TIMESTAMP,
  reviewed_by       UUID REFERENCES users(id),

  -- Zone observations need a zone; everything else needs a point.
  CONSTRAINT reports_location_chk CHECK (
    CASE WHEN report_scope = 'zone'
      THEN zone IS NOT NULL
      ELSE latitude IS NOT NULL AND longitude IS NOT NULL
    END
  )
);

CREATE INDEX reports_status_idx ON reports(status);
CREATE INDEX reports_zone_idx ON reports(zone);
CREATE INDEX reports_license_idx ON reports(license_number);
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

-- ── Registered tourist accommodation (REAT) ───────────────────────────────
-- Reference copy of Turismo de Galicia's monthly REAT accommodation directory
-- (scripts/import_reat.jl replaces it wholesale). Not moderated and not public
-- as-is: `name` is often a private owner for VUTs. Used to check reports'
-- licence numbers and addresses. VUT rows carry no coordinates in the source.

CREATE TABLE registered_accommodations (
  license_number  TEXT PRIMARY KEY,   -- REAT "signatura", e.g. VUT-CO-011222
  snapshot        DATE NOT NULL,      -- REAT "Fecha de referencia"
  type            TEXT NOT NULL,      -- "VIVIENDAS USO TURÍSTICO", "HOTELES", …
  category        TEXT,
  name            TEXT,
  rooms           INTEGER,
  beds            INTEGER,
  address         TEXT,               -- raw REAT "direccion"
  parish          TEXT,
  locality        TEXT,
  postal_code     TEXT,
  municipality    TEXT NOT NULL,
  latitude        DOUBLE PRECISION,
  longitude       DOUBLE PRECISION,
  geom            GEOGRAPHY(POINT, 4326),
  imported_at     TIMESTAMP NOT NULL DEFAULT now()
);

CREATE INDEX registered_accommodations_type_idx ON registered_accommodations(type);
CREATE INDEX registered_accommodations_geom_idx
  ON registered_accommodations USING GIST(geom);

-- Every imported snapshot, kept: the table above only mirrors the latest one,
-- and the Xunta does not publish past files. One row per licence per month
-- (~900 rows), whole, so later analyses (openings, closures, moves) need no
-- re-download. Written by the import in the same transaction.
CREATE TABLE reat_history (
  snapshot        DATE NOT NULL,
  license_number  TEXT NOT NULL,
  type            TEXT NOT NULL,
  category        TEXT,
  name            TEXT,
  rooms           INTEGER,
  beds            INTEGER,
  address         TEXT,
  parish          TEXT,
  locality        TEXT,
  postal_code     TEXT,
  municipality    TEXT NOT NULL,
  latitude        DOUBLE PRECISION,
  longitude       DOUBLE PRECISION,
  PRIMARY KEY (snapshot, license_number)
);

-- ── Accommodation positions ───────────────────────────────────────────────
-- Map positions for registry entries the REAT publishes without coordinates
-- (all VUTs), plus staff corrections. Kept apart from registered_accommodations,
-- which every import replaces, so they survive: keyed by licence number, with
-- no foreign key, so a licence that drops out of the REAT keeps its row.
--   source 'photon': geocoded during the import; geocoded again only when the
--                    REAT address changes (compared with geocoded_address).
--   source 'manual': set by staff in admin; imports never overwrite it.
--   accuracy: 'house' (building), 'approximate' (street or place), or 'none'
--             (the geocoder found nothing; not retried until the address changes).

CREATE TABLE accommodation_positions (
  license_number    TEXT PRIMARY KEY,
  source            TEXT NOT NULL CHECK (source IN ('photon', 'manual')),
  accuracy          TEXT NOT NULL CHECK (accuracy IN ('house', 'approximate', 'none')),
  latitude          DOUBLE PRECISION,
  longitude         DOUBLE PRECISION,
  geom              GEOGRAPHY(POINT, 4326),
  geocoded_address  TEXT,
  updated_at        TIMESTAMP NOT NULL DEFAULT now(),
  updated_by        UUID REFERENCES users(id) ON DELETE SET NULL,
  CHECK ((accuracy = 'none') = (latitude IS NULL OR longitude IS NULL))
);

-- What the map shows for each registry entry: a staff correction first, then
-- the REAT's own coordinates, then the geocoded position.
CREATE VIEW accommodation_map AS
SELECT
  a.license_number, a.snapshot, a.type, a.category, a.name, a.rooms, a.beds,
  a.address, a.parish, a.locality, a.postal_code,
  CASE
    WHEN p.source = 'manual'    THEN 'manual'
    WHEN a.latitude IS NOT NULL THEN 'reat'
    WHEN p.latitude IS NOT NULL THEN 'photon'
  END AS position_source,
  CASE
    WHEN p.source = 'manual' OR a.latitude IS NOT NULL THEN 'house'
    ELSE p.accuracy
  END AS position_accuracy,
  CASE WHEN p.source = 'manual' THEN p.latitude  ELSE COALESCE(a.latitude,  p.latitude)  END AS latitude,
  CASE WHEN p.source = 'manual' THEN p.longitude ELSE COALESCE(a.longitude, p.longitude) END AS longitude
FROM registered_accommodations a
LEFT JOIN accommodation_positions p USING (license_number);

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

CREATE TRIGGER registered_accommodations_sync_geom
  BEFORE INSERT OR UPDATE ON registered_accommodations
  FOR EACH ROW EXECUTE FUNCTION sync_geom_from_latlon();

CREATE TRIGGER accommodation_positions_sync_geom
  BEFORE INSERT OR UPDATE ON accommodation_positions
  FOR EACH ROW EXECUTE FUNCTION sync_geom_from_latlon();

CREATE TRIGGER accommodation_positions_updated_at
  BEFORE UPDATE ON accommodation_positions
  FOR EACH ROW EXECUTE FUNCTION touch_updated_at();
