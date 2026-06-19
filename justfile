# Server to deploy to. Override on the command line: just host=user@myserver deploy
host := "asclepius"
# Path on the server where the repo lives
dir  := "/opt/viviendas"
# Container engine
compose := "podman compose"

# List available recipes
default:
    @just --list

# ── Deploy ─────────────────────────────────────────────────────────────────────

# Push local commits then rebuild and restart the app on the server
deploy:
    git push
    ssh {{host}} 'cd {{dir}} && git pull && {{compose}} --profile production build app && {{compose}} --profile production up -d'

# Restart the app container without rebuilding (picks up .env changes instantly)
restart:
    ssh {{host}} 'cd {{dir}} && {{compose}} --profile production restart app'

# Apply a local SQL migration to the production database
# Usage: just migrate db/migrations/004_rework_fields.sql
migrate file:
    ssh {{host}} "cd {{dir}} && {{compose}} exec -T db psql -U viviendas -d viviendas" < {{file}}

# ── Observe ────────────────────────────────────────────────────────────────────

# Tail the app logs (Ctrl-C to stop)
logs:
    ssh {{host}} 'cd {{dir}} && {{compose}} logs -f --tail=100 app'

# Show the status of all containers
status:
    ssh {{host}} 'cd {{dir}} && {{compose}} ps'

# ── Data ───────────────────────────────────────────────────────────────────────

# Dump the production database to a timestamped local file
backup:
    #!/usr/bin/env bash
    set -euo pipefail
    file="backup_$(date +%Y%m%d_%H%M%S).sql"
    ssh {{host}} "cd {{dir}} && {{compose}} exec -T db pg_dump -U viviendas viviendas" > "$file"
    echo "Saved $file ($(du -h "$file" | cut -f1))"

# Open an interactive psql shell on the production database
psql:
    ssh -t {{host}} 'cd {{dir}} && {{compose}} exec db psql -U viviendas -d viviendas'

# ── Access ─────────────────────────────────────────────────────────────────────

# Open a shell on the server
shell:
    ssh {{host}}

# ── First-time setup (run once on a fresh server) ──────────────────────────────

# Clone the repo on the server — run once, then copy .env and run `just start`
# Usage: just setup git@github.com:org/viviendas.git
setup repo_url:
    ssh {{host}} "git clone {{repo_url}} {{dir}}"
    @echo ""
    @echo "Repo cloned. Next steps:"
    @echo "  1. Copy your .env:  scp .env {{host}}:{{dir}}/.env"
    @echo "  2. Start the stack: just start"

# Start the full production stack (db + app + caddy) — run after setup
start:
    ssh {{host}} 'cd {{dir}} && {{compose}} --profile production up -d'
    @echo ""
    @echo "Stack started. Check status with: just status"
    @echo "Tail logs with:                   just logs"
