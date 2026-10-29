# Deployment Guide

## Prerequisites

- A Linux server with Docker and Docker Compose v2 installed
- A domain name with an A record pointing to the server's public IP
- Ports 80 and 443 open in the server firewall

## First deployment

### 1. Clone the repo

```sh
git clone <repo-url> viviendas
cd viviendas
```

### 2. Configure environment

```sh
cp .env.example .env
```

Edit `.env` and fill in every value:

| Variable | Description |
|---|---|
| `DB_PASSWORD` | Password for the PostgreSQL user — choose something strong |
| `SECRET_KEY` | Session/CSRF secret — generate with `openssl rand -hex 32` |
| `ADMIN_EMAIL` | Email of the first admin account (created on first boot) |
| `ADMIN_INITIAL_PASSWORD` | Password for that first admin (change it after first login) |
| `APP_DOMAIN` | The domain name, e.g. `viviendas.example.com` — no `https://` |

The `DATABASE_URL` line in `.env.example` is for local development only; remove it or leave it commented in production.

### 2b. Log in to the image registry (once)

CI publishes the app image to `ghcr.io/davide-grheco/viviendas`, a private
package, so the server needs read access. Create a **classic** personal access
token at <https://github.com/settings/tokens> with only the `read:packages`
scope, then on the server:

```sh
podman login ghcr.io -u davide-grheco --authfile ~/.config/containers/auth.json
```

and paste the token as the password. The explicit `--authfile` keeps the login
across reboots; podman's default location is a tmpfs.

### 3. Start the stack

```sh
docker compose --profile production up -d
```

This starts three containers: `db` (PostgreSQL + PostGIS), `app` (Genie.jl), and `caddy` (reverse proxy + TLS).

On first boot the database schema is applied automatically from `db/init/`. Caddy requests a Let's Encrypt certificate for `APP_DOMAIN` — this requires the domain to resolve to the server before you run the command.

### 4. Verify

```sh
# App is running
docker compose ps

# TLS is working
curl -I https://your-domain.com/map

# Admin seed was applied (look for "Admin user ready" in logs)
docker compose logs app | grep -i admin
```

Open `https://your-domain.com/admin/login` and log in with `ADMIN_EMAIL` / `ADMIN_INITIAL_PASSWORD`. Change the password immediately via **Mi perfil / O meu perfil** in the nav.

## Creating staff accounts

Log in as admin, go to **Admin → Utentes → Novo utente**. Staff members can change their own password at any time from the nav menu.

## Updates

Images are built by CI, not on the server. Every push to `main` runs the
format and test jobs, and if they pass, the `image` job publishes
`ghcr.io/davide-grheco/viviendas:latest` and `:sha-<commit>`. It keeps the
5 most recent versions.

From a local checkout on `main`:

```sh
just deploy        # push, wait for CI, then pull the image on the server and restart
just deploy-build  # fallback: build on the server instead (slow; CI/ghcr.io down)
```

Deploys pin the image to the commit (`sha-<commit>`), never `latest`, which is
just whichever CI build finished last. The running tag is recorded in
`.deployed-tag` on the server. To roll back, or run any published build:

```sh
just deploy-tag sha-<commit>
```

Manual compose commands on the server must pass the tag, or they fall back to
`latest`: `APP_TAG=$(cat .deployed-tag) podman compose up -d`.

The full database schema lives in `db/init/001_initial.sql`, which the `db`
container loads automatically when a fresh volume is initialized. To rebuild
from scratch, drop the DB volume and bring the stack back up. To apply an
ad-hoc SQL file manually:

```sh
docker compose exec -T db psql -U viviendas -d viviendas < /path/to/file.sql
```

## Backups

```sh
docker compose exec db pg_dump -U viviendas viviendas > backup_$(date +%Y%m%d).sql
```

## Troubleshooting

- **Caddy can't get a certificate**: Make sure the domain's DNS A record points to this server and ports 80/443 are open.
- **App fails to start**: Check `docker compose logs app` — most likely a missing or wrong `.env` variable.
- **Database not initialised**: The init scripts in `db/init/` only run on the very first `docker compose up` when the `db_data` volume is empty. To re-initialise: `docker compose down -v` (destroys all data) then `docker compose --profile production up -d`.
