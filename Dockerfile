FROM julia:1.12

WORKDIR /app

# Copy manifests first — this layer is only invalidated when dependencies change
COPY Project.toml Manifest.toml ./
RUN julia --project -e "using Pkg; Pkg.instantiate()"

# Copy source
COPY . .

# Warm the precompilation cache so the first real request is faster
RUN julia --project -e "
    using Genie, GenieSession, GenieSessionFileSession,
          SearchLight, SearchLightPostgreSQL,
          JSON3, SHA, Dates, UUIDs, Logging
"

EXPOSE 8000

ENV JULIA_ENV=production

CMD ["julia", "--project", "startup.jl"]
