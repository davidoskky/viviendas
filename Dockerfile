FROM julia:1.13

# Run as a non-root user. The Julia depot lives under the user's home so the
# packages installed at build time are readable at runtime (instantiate runs as
# this same user — installing as root would leave the depot unreadable here).
RUN useradd --create-home --uid 1000 app
ENV JULIA_DEPOT_PATH=/home/app/.julia
# Precompile for generic x86-64 targets (the set official Julia binaries use),
# not the build machine's CPU. The image is built in CI and run on the server;
# with native-only caches the server recompiled every package at startup.
ENV JULIA_CPU_TARGET="generic;sandybridge,-xsaveopt,clone_all;haswell,-rdrnd,base(1);x86-64-v4,-rdrnd,base(1)"

WORKDIR /app
RUN chown app:app /app
USER app

# Layer 1: install dependencies — only rebuilt when Project.toml/Manifest.toml change
COPY --chown=app:app Project.toml Manifest.toml ./
RUN julia --project -e 'using Pkg; Pkg.instantiate()'

# Layer 2: precompile packages — only rebuilt when deps change, NOT on app code changes
RUN julia --project -e 'using Genie, GenieAuthentication, GenieSession, GenieSessionFileSession, HTTP, SearchLight, SearchLightPostgreSQL, JSON3, SHA, TimeZones, Dates, Logging'

# Layer 3: app source — changes here skip layers 1 and 2
COPY --chown=app:app . .

# Session files are written here; create it so the mounted volume inherits the
# app user's ownership instead of root's.
RUN mkdir -p /app/sessions

EXPOSE 8000

ENV JULIA_ENV=production

CMD ["julia", "--project", "startup.jl"]
