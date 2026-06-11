-- SearchLight's to_model cannot convert ZonedDateTime (TIMESTAMPTZ) to Julia DateTime.
-- Change all timestamp columns to TIMESTAMP WITHOUT TIME ZONE.
-- Safe to run multiple times (ALTER TABLE is idempotent when the type is already correct).

ALTER TABLE users         ALTER COLUMN created_at  TYPE TIMESTAMP USING created_at  AT TIME ZONE 'UTC';
ALTER TABLE reports       ALTER COLUMN created_at  TYPE TIMESTAMP USING created_at  AT TIME ZONE 'UTC';
ALTER TABLE reports       ALTER COLUMN updated_at  TYPE TIMESTAMP USING updated_at  AT TIME ZONE 'UTC';
ALTER TABLE reports       ALTER COLUMN reviewed_at TYPE TIMESTAMP USING reviewed_at AT TIME ZONE 'UTC';
ALTER TABLE report_events ALTER COLUMN created_at  TYPE TIMESTAMP USING created_at  AT TIME ZONE 'UTC';
