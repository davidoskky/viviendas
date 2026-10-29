# Viviendas

A housing-signaling and moderation platform for an association in Santiago de
Compostela. Anyone can submit a report about a housing situation (suspected
tourist flat, empty building, community space…); admins moderate submissions
before they become visible. Approved reports are published as GeoJSON and
rendered on a public [uMap](https://umap.openstreetmap.fr/) layer — this app
owns the data, not the map.

The UI is bilingual: **Galician (gl, default)** and **Spanish (es)**.

## Stack

- **[Genie.jl](https://genieframework.com/) 6** (Julia 1.13) — web framework
- **PostgreSQL 18 + PostGIS 3.6** — data store with geospatial support
- **SearchLight** — ORM
- Server-rendered HTML templates; no SPA

Privacy-first: submitter email and a hash of the submitter IP are stored but
never exposed by the public GeoJSON endpoint.

## Local development

**Prerequisites:** Julia 1.13 (what the Docker image and CI run; 1.12 also
works), and Docker/Podman for the database (or a local PostgreSQL 18 with the
PostGIS extension).

1. **Configure environment:**
   ```sh
   cp .env.example .env
   # generate a real secret:
   openssl rand -hex 32   # paste into SECRET_KEY
   ```

2. **Start the database** (loads `db/init/001_initial.sql` on first run):
   ```sh
   docker compose up -d db        # or: podman compose up -d db
   ```

3. **Run the app:**
   ```sh
   julia --project -e 'using Pkg; Pkg.instantiate()'   # first time only
   julia --project startup.jl
   ```
   The app serves on http://localhost:8000 (`/` redirects to `/map`). On first
   boot it seeds an admin user from `ADMIN_EMAIL` / `ADMIN_INITIAL_PASSWORD`.

   Alternatively, run the whole stack in containers: `docker compose up --build`.

### Tests

```sh
julia --project test/runtests.jl
```

The integration tests connect to PostgreSQL and **self-skip** unless
`DATABASE_URL` is set (pure unit tests always run). To run them, point
`DATABASE_URL` at a PostGIS instance loaded with `db/init/001_initial.sql`.

### Formatting

Code is formatted with [Runic](https://github.com/fredrikekre/Runic.jl) (no
configuration, by design) and enforced in CI. Format locally with:

```sh
just fmt
```

## Database schema

`db/init/001_initial.sql` is the **single source of truth** for the schema. It
is applied automatically by the Postgres container, but **only on a fresh data
volume** (`docker-entrypoint-initdb.d` runs once).

To change the schema on a running deployment:

1. Write the change as a SQL file and apply it: `just migrate path/to/change.sql`.
2. **Also fold the same change into `db/init/001_initial.sql`** so fresh installs
   (CI, new servers) stay correct. There is no separate migrations directory.

While a deployment holds no data worth keeping, `just reset-db` is the shortcut:
it wipes the database volume and redeploys, so `001_initial.sql` runs again.
It asks for confirmation and deletes everything, including users and sessions.

## More docs

- [`PROJECT.md`](PROJECT.md) — architecture, roles, moderation workflow, schema reference
- [`DEPLOY.md`](DEPLOY.md) — production deployment, env vars, backups (uses `just`)
