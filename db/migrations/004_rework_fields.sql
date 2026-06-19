-- Drop confidence; add report_scope and new descriptive fields.
-- Backfill scope from existing category values.

ALTER TABLE reports
  DROP COLUMN IF EXISTS confidence,
  ADD COLUMN IF NOT EXISTS report_scope    TEXT,
  ADD COLUMN IF NOT EXISTS floor_unit      TEXT,
  ADD COLUMN IF NOT EXISTS units_affected  INTEGER,
  ADD COLUMN IF NOT EXISTS license_number  TEXT,
  ADD COLUMN IF NOT EXISTS months_vacant   INTEGER;

-- Backfill scope for existing rows
UPDATE reports SET report_scope = 'flat'
  WHERE category IN ('suspected_tourist_flat', 'licensed_tourist_flat', 'empty_flat')
    AND report_scope IS NULL;
UPDATE reports SET report_scope = 'building'
  WHERE category = 'empty_building'
    AND report_scope IS NULL;
UPDATE reports SET report_scope = 'place'
  WHERE report_scope IS NULL;

-- Extend the category enum with place types
ALTER TYPE report_category ADD VALUE IF NOT EXISTS 'community_space';
ALTER TYPE report_category ADD VALUE IF NOT EXISTS 'cultural_point';
