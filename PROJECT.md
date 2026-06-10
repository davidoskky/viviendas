# Viviendas — Housing Signalation and Moderation Platform

A web application for an association in Santiago de Compostela to collect, moderate, and publish reports about housing situations (tourist flats, empty buildings, etc.). Members of the public submit signalations; admins review and approve them before they appear on a public map.

> **Note:** This document is the working design reference. The database schema, routes, and architecture are proposals subject to change as the project evolves.

---

## Goal

Build a system where:

- Anyone can submit a housing signalation through a public form
- Admins review submissions before they are visible to anyone
- Approved reports are exposed as GeoJSON, consumed by uMap
- uMap renders the public map (the app is not the map — it controls the data)

---

## Architecture

```
Public user
  ↓
Genie.jl submission form
  ↓
PostgreSQL + PostGIS database
  ↓
Admin moderation panel in Genie
  ↓
Approved public GeoJSON endpoint
  ↓
uMap remote data layer
  ↓
Embedded public map on association website
```

---

## Tech Stack

| Component               | Choice                                        |
|------------------------|-----------------------------------------------|
| Backend/web app         | Genie.jl                                     |
| Language                | Julia                                         |
| Database                | PostgreSQL with PostGIS                       |
| Map display             | uMap                                          |
| Basemap                 | OpenStreetMap                                 |
| Geo output              | GeoJSON                                       |
| Map picker (submission) | Leaflet.js + OSM tiles + Nominatim geocoding  |
| Frontend                | Genie templates, HTML/CSS, optionally htmx   |
| UI language             | Bilingual: galego (default) + castellano      |
| Deployment              | Docker Compose                                |

---

## User Roles

### `anonymous_user`
- Can submit a new signalation
- Cannot see pending or rejected submissions
- Cannot see private fields
- Cannot approve or reject reports

### `admin`
- Can log in
- Can see pending reports
- Can approve, reject, or mark reports as needing more information
- Can edit public fields before approval
- Can see internal notes and evidence metadata
- Can view audit/history records

### `reviewer` _(optional future role)_
- Can review and comment
- May not have full admin privileges

---

## Submission Workflow

A public visitor fills out a form at `/submit`. On submission:

- A report is created with `status = pending`
- The timestamp is stored
- The submitter email (if provided) is stored privately
- A minimal IP hash may be stored for anti-abuse purposes
- The report is **not** published

### Form Fields

| Field              | Type/Options                                                                   | Notes                        |
|--------------------|--------------------------------------------------------------------------------|------------------------------|
| `category`         | `suspected_tourist_flat`, `licensed_tourist_flat`, `empty_flat`, `empty_building`, `other` | Required. Displayed with bilingual labels (see Language section). |
| `address`          | Free text                                                                      | Required                     |
| `location` (lat/lon) | Leaflet map picker (v1, required)                                            | User clicks on OSM map to drop a pin; coordinates set automatically. Nominatim address search helps locate the building. Hidden `latitude`/`longitude` fields store the values. A soft warning appears if the pin is placed far outside the comarca. |
| `description`      | Text                                                                           | Public-facing                |
| `evidence_url`     | URL                                                                            | Optional                     |
| `source_type`      | `neighbour_report`, `platform_listing`, `field_observation`, `public_register`, `other` | |
| `submitter_email`  | Email                                                                          | Optional, private, follow-up only |
| `consent_checkbox` | Boolean                                                                        | Required, good-faith declaration |

---

## Moderation Workflow

Admin interface at `/admin/reports`.

### Report Statuses

| Status         | Meaning                                     |
|----------------|---------------------------------------------|
| `pending`      | Submitted, awaiting review                  |
| `approved`     | Reviewed and published on the public map    |
| `rejected`     | Reviewed and not published                  |
| `needs_review` | Flagged for additional information or review |

### Admin Views

- Pending reports
- Approved reports
- Rejected reports
- Needs-review reports

### Admin Actions

- Approve / reject / mark as needs_review
- Edit category, public description, address, lat/lon, confidence score
- Add internal notes
- View status history

Only reports with `status = approved` are exposed through the public GeoJSON endpoint.

---

## Privacy and Safety

This project handles sensitive housing information. The public GeoJSON endpoint must **never** expose:

- Owner or submitter names
- Submitter email addresses
- Internal notes or admin comments
- Raw private evidence
- Unapproved accusations
- Precise flat-door details unless explicitly marked public-safe

The public GeoJSON **may** expose:

- Report ID
- Category
- Public description (neutral wording)
- Approximate or exact coordinates (depending on report settings)
- Confidence level
- Last reviewed date
- Public status label

Use neutral wording in public fields, e.g.:
> "Reported tourist-use activity, pending verification"

---

## Database Schema _(working proposal)_

```sql
CREATE EXTENSION IF NOT EXISTS postgis;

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
  'other'
);

CREATE TABLE users (
  id UUID PRIMARY KEY,
  email TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'admin',
  created_at TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE reports (
  id UUID PRIMARY KEY,

  status report_status NOT NULL DEFAULT 'pending',
  category report_category NOT NULL,

  address TEXT,
  geom GEOGRAPHY(POINT, 4326),

  public_description TEXT,
  internal_notes TEXT,

  source_type TEXT,
  evidence_url TEXT,

  submitter_email TEXT,
  submitter_ip_hash TEXT,

  confidence INTEGER CHECK (confidence >= 0 AND confidence <= 100),

  created_at TIMESTAMP NOT NULL DEFAULT now(),
  updated_at TIMESTAMP NOT NULL DEFAULT now(),

  reviewed_at TIMESTAMP,
  reviewed_by UUID REFERENCES users(id)
);

CREATE TABLE report_events (
  id UUID PRIMARY KEY,
  report_id UUID NOT NULL REFERENCES reports(id) ON DELETE CASCADE,
  user_id UUID REFERENCES users(id),
  event_type TEXT NOT NULL,
  old_status TEXT,
  new_status TEXT,
  note TEXT,
  created_at TIMESTAMP NOT NULL DEFAULT now()
);
```

The coding implementation may adjust this schema to match Genie/ORM conventions, but the concepts should remain.

---

## Routes

### Public

| Method | Path                  | Description                          |
|--------|-----------------------|--------------------------------------|
| GET    | `/`                   | Landing page                         |
| GET    | `/submit`             | Submission form                      |
| POST   | `/submit`             | Handle form submission               |
| GET    | `/thanks`             | Post-submission confirmation page    |
| GET    | `/map`                | Page embedding the uMap iframe       |
| GET    | `/map/public.geojson` | GeoJSON endpoint for uMap            |

### Admin

| Method | Path                             | Description                      |
|--------|----------------------------------|----------------------------------|
| GET    | `/admin/login`                   | Login form                       |
| POST   | `/admin/login`                   | Handle login                     |
| POST   | `/admin/logout`                  | Logout                           |
| GET    | `/admin/reports`                 | Report list with filters         |
| GET    | `/admin/reports/:id`             | Report detail                    |
| POST   | `/admin/reports/:id/approve`     | Approve report                   |
| POST   | `/admin/reports/:id/reject`      | Reject report                    |
| POST   | `/admin/reports/:id/needs-review`| Mark as needs review             |
| POST   | `/admin/reports/:id/update`      | Save edits                       |

### Optional Future Routes

```
GET /map/members.geojson
GET /admin/export.csv
GET /admin/audit
```

---

## Public GeoJSON Endpoint

`GET /map/public.geojson`

Returns a valid GeoJSON FeatureCollection containing only approved records. This is the endpoint uMap consumes as a remote data layer.

```json
{
  "type": "FeatureCollection",
  "features": [
    {
      "type": "Feature",
      "geometry": {
        "type": "Point",
        "coordinates": [-8.544844, 42.878213]
      },
      "properties": {
        "id": "uuid-here",
        "category": "suspected_tourist_flat",
        "label": "Reported tourist-use activity",
        "description": "Public-safe description here",
        "confidence": 70,
        "reviewed_at": "2026-06-10T12:00:00Z"
      }
    }
  ]
}
```

---

## Map Integration

The Genie app does **not** build a custom map UI.

1. Create a uMap map manually at umap.openstreetmap.fr (or self-hosted uMap)
2. Configure uMap to use `/map/public.geojson` as a remote data layer
3. Set the default uMap viewport to the comarca of Santiago de Compostela (center ~42.878°N, -8.544°W; zoom ~12–13)
4. Embed the uMap iframe in the Genie `/map` page or directly on the association website

The comarca of Santiago de Compostela is the intended geographic scope. Submissions from outside this area are not blocked, but the map and form default to this region.

### Submission form map picker (v1)

The submission form embeds a **Leaflet.js map** with OSM tiles. The picker works as follows:

1. Map loads centered on the comarca (zoom ~13)
2. A building footprint layer is loaded from the **Overpass API** for the visible area
3. User clicks on a building → pin snaps to the building's centroid
4. Address fields are auto-filled from OSM tags (`addr:street`, `addr:housenumber`, `addr:city`) if available
5. Users can also click anywhere on the map (outside a building) to drop a free pin
6. A soft warning appears if the pin is placed far outside the comarca

This allows non-technical users to locate a building by clicking on it rather than entering coordinates manually.

---

## Admin UI Requirements (Minimum)

### Report list columns
- Status, category, address, submitted date, confidence, source type, actions

### Report detail page
- All public fields
- All private fields
- Status history
- Approve / reject buttons
- Editable public description
- Editable internal notes
- Editable coordinates

---

## Language

The application is bilingual: **galego** (default) and **castellano**.

- All public-facing strings — form labels, buttons, error messages, consent text, category names — must be available in both languages
- The default language is galego; users can switch to castellano via a toggle
- The admin UI may use galego only in v1 for simplicity
- String management: key/value translation files (approach to be finalised during implementation)

Bilingual category labels:

| Enum value              | Galego                            | Castellano                          |
|-------------------------|-----------------------------------|-------------------------------------|
| `suspected_tourist_flat`| Piso turístico sen licenza        | Piso turístico sin licencia         |
| `licensed_tourist_flat` | Piso turístico con licenza        | Piso turístico con licencia         |
| `empty_flat`            | Piso baleiro                      | Piso vacío                          |
| `empty_building`        | Edificio baleiro                  | Edificio vacío                      |
| `other`                 | Outro                             | Otro                                |

---

## Security Requirements

- Admin login with password hashing
- CSRF protection on all forms
- Server-side validation of all inputs
- Rate limiting or anti-spam for public submissions (if practical)
- No private fields in the public GeoJSON endpoint
- Basic audit trail for all moderation actions (`report_events` table)
- Secrets and database URL via environment variables only

---

## Deployment

Docker Compose with two services:

- `app` — Genie.jl application
- `db` — PostgreSQL with PostGIS

### Environment Variables

| Variable                 | Purpose                                 |
|--------------------------|-----------------------------------------|
| `DATABASE_URL`           | PostgreSQL connection string            |
| `SECRET_KEY`             | Session/CSRF secret                     |
| `ADMIN_EMAIL`            | Initial admin account email             |
| `ADMIN_INITIAL_PASSWORD` | Initial admin account password          |
| `APP_BASE_URL`           | Public base URL of the application      |

---

## Initial Seed

On first setup, create one admin user from `ADMIN_EMAIL` and `ADMIN_INITIAL_PASSWORD`. If the admin already exists, do not recreate it.

---

## Non-Goals for v1

- Full custom map editor
- Replacing uMap
- Complex role hierarchy
- Public user accounts
- File uploads
- Owner database
- Catastro imports
- Automatic Airbnb scraping
- Machine learning classification

---

## Future Extensions

- File uploads for evidence attachments
- Member-only GeoJSON endpoint with additional fields
- Reviewer role with limited permissions
- CSV/GeoJSON export for admins
- Audit log UI
