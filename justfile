# Server to deploy to. Override on the command line: just host=user@myserver deploy
# The app runs as the dedicated `viviendas` user: no sudo, lingering enabled so
# its rootless containers start at boot (podman-restart.service).
host    := "viviendas@asclepius"
# Path on the server where the repo lives (home dir — no sudo needed)
dir     := "~/viviendas"
# Git remote
repo    := "git@github.com:davide-grheco/viviendas.git"
# Container engine
compose := "podman compose"

# List available recipes
default:
    @just --list

# ── Develop ──────────────────────────────────────────────────────────────────

# Format all Julia source in place with Runic (matches the CI format check)
fmt:
    julia -e 'using Pkg; Pkg.activate(temp=true); Pkg.add(name="Runic", version="1"); using Runic; exit(Runic.main(["--inplace", "."]))'

# ── Deploy ─────────────────────────────────────────────────────────────────────

# The image is pinned to the commit (`sha-<commit>`), never `latest`: `latest`
# is whichever CI build finished last, which need not be the commit deployed.
# Push main, wait for CI to publish its image, then pull it on the server and restart
deploy: ci-wait
    just _run-image "sha-$(git rev-parse --short=7 HEAD)" "$(git rev-parse HEAD)"

# The server's code is not changed, only the app image.
# Run an already-published image, e.g. to roll back: just deploy-tag sha-a310dfa
deploy-tag tag:
    just _run-image {{tag}}

# Pull an image tag on the server and replace the running stack with it.
# - With a commit, first check the server's checkout is at that commit, so the
#   compose file and db/init match the image.
# - `down` before `up` because podman-compose otherwise reuses the old container.
# - podman-compose exits 0 even when a container fails to start, so success
#   means the app answers HTTP; otherwise print its logs and fail.
# - Then keep only this image and the previous one (layers are shared, but
#   every deploy pulls a new sha- tag and the disk is small).
# The deployed tag is recorded in .deployed-tag for manual compose commands
# (APP_TAG=$(cat .deployed-tag) podman compose ...).
_run-image tag commit="" down_flags="":
    #!/usr/bin/env bash
    set -euo pipefail
    ssh {{host}} bash -s -- "{{tag}}" "{{commit}}" "{{down_flags}}" <<'EOF'
    set -euo pipefail
    # ssh joins arguments into one command line, so empty ones disappear
    tag=$1 commit=${2:-} down_flags=${3:-}
    repo=ghcr.io/davide-grheco/viviendas
    cd {{dir}}
    git pull -q
    if [ -n "$commit" ] && [ "$(git rev-parse HEAD)" != "$commit" ]; then
        echo "server checkout is at $(git rev-parse --short HEAD), not ${commit:0:7}"; exit 1
    fi
    prev=$(cat .deployed-tag 2>/dev/null || true)
    export APP_TAG=$tag
    # Pull with podman itself: podman-compose exits 0 even when a pull fails
    # (e.g. disk full), and `up` would then fall back to building on the server.
    podman pull -q "$repo:$tag" >/dev/null
    {{compose}} down $down_flags
    {{compose}} up -d --no-build
    echo "waiting for the app to answer…"
    for _ in $(seq 1 60); do
        running=$(podman inspect -f '{{{{.State.Running}}' viviendas_app_1 2>/dev/null || echo false)
        if [ "$running" = true ] && curl -fsS -o /dev/null http://localhost:8000/map; then
            echo "$tag" > .deployed-tag
            echo "running $repo:$tag"
            podman images --format '{{{{.Repository}}:{{{{.Tag}}' "$repo" |
                grep -vxF -e "$repo:$tag" -e "$repo:${prev:-none}" |
                xargs -r podman rmi >/dev/null 2>&1 || true
            podman image prune -f >/dev/null
            df -h / | awk 'NR==2 {print "disk: " $4 " free"}'
            exit 0
        fi
        sleep 5
    done
    echo "app did not answer within 5 minutes; last log lines:"
    {{compose}} logs --tail 40 app
    exit 1
    EOF

# Slow, and memory-hungry on a small server (Julia precompilation).
# Fallback when CI or ghcr.io is unavailable: build the image on the server
deploy-build:
    git push
    ssh {{host}} 'cd {{dir}} && git pull && {{compose}} down && {{compose}} up --build -d'

# The init SQL only runs on an empty volume, so a schema rewrite needs this.
# Deletes all reports, users and sessions; the admin is re-seeded from .env.
# DESTRUCTIVE: deploy and recreate the database from db/init/001_initial.sql
[confirm("This DELETES the production database and sessions on the server. Continue?")]
reset-db: ci-wait
    just _run-image "sha-$(git rev-parse --short=7 HEAD)" "$(git rev-parse HEAD)" -v

# Push main and wait until CI has passed and published the image for HEAD
ci-wait:
    #!/usr/bin/env bash
    set -euo pipefail
    branch=$(git rev-parse --abbrev-ref HEAD)
    [ "$branch" = main ] || { echo "Deploys are built from main (you are on $branch)"; exit 1; }
    git push
    sha=$(git rev-parse HEAD)
    echo "Waiting for CI on ${sha:0:7} (tests, then image build)…"
    id=""
    for _ in $(seq 1 24); do
        id=$(gh run list --workflow ci.yml --commit "$sha" --event push --json databaseId -q '.[0].databaseId')
        [ -n "$id" ] && break
        sleep 5
    done
    [ -n "$id" ] || { echo "No CI run found for ${sha:0:7}"; exit 1; }
    gh run watch "$id" --exit-status --interval 15 > /dev/null ||
        { echo "CI failed for ${sha:0:7}: gh run view $id --log-failed"; exit 1; }
    echo "CI passed; image ghcr.io/davide-grheco/viviendas:sha-${sha:0:7} published"

# Pull latest code on server and restart without rebuilding (fast, for config/env changes)
update:
    ssh {{host}} 'cd {{dir}} && git pull && {{compose}} restart app'

# Restart the app container only — no pull, no rebuild (e.g. after editing .env directly)
restart:
    ssh {{host}} 'cd {{dir}} && {{compose}} restart app'

# Apply a local SQL file to the production database
# Usage: just migrate path/to/file.sql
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

# Refresh the REAT registry (monthly). Flags: --regeocode redoes geocoded positions
import-reat *flags:
    ssh {{host}} 'cd {{dir}} && {{compose}} exec -T app julia --project scripts/import_reat.jl {{flags}}'

# Install or update the monthly REAT import timer (systemd user units)
install-reat-timer:
    ssh {{host}} 'mkdir -p ~/.config/systemd/user'
    scp deploy/systemd/viviendas-reat.service deploy/systemd/viviendas-reat.timer {{host}}:.config/systemd/user/
    ssh {{host}} 'systemctl --user daemon-reload && systemctl --user enable --now viviendas-reat.timer && systemctl --user list-timers viviendas-reat.timer --no-pager'

# When the REAT import last ran and runs next, with its last log lines
reat-status:
    ssh {{host}} 'systemctl --user list-timers viviendas-reat.timer --no-pager; journalctl --user -u viviendas-reat -n 15 --no-pager'

# Import a mapping sheet (CSV) as reports. Flags: --dry-run, --approve (already validated)
import-sheet file *flags:
    ssh {{host}} 'podman exec -i viviendas_app_1 julia --project scripts/import_sheet.jl {{flags}} --name={{file_name(file)}} -' < {{file}}

# Open an interactive psql shell on the production database
psql:
    ssh -t {{host}} 'cd {{dir}} && {{compose}} exec db psql -U viviendas -d viviendas'

# ── Access ─────────────────────────────────────────────────────────────────────

# Open a shell on the server
shell:
    ssh {{host}}

# ── First-time setup (run once on a fresh server) ──────────────────────────────

# Clone the repo on the server — run once, then copy .env and run `just deploy`
setup:
    ssh {{host}} "git clone {{repo}} {{dir}}"
    @echo ""
    @echo "Repo cloned. Next steps:"
    @echo "  1. Copy your .env:  scp .env {{host}}:{{dir}}/.env"
    @echo "  2. Deploy:          just deploy"
