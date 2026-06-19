FROM julia:1.12

WORKDIR /app

# Layer 1: install dependencies — only rebuilt when Project.toml/Manifest.toml change
COPY Project.toml Manifest.toml ./
RUN julia --project -e 'using Pkg; Pkg.instantiate()'

# Layer 2: precompile packages — only rebuilt when deps change, NOT on app code changes
RUN julia --project -e 'using Genie, GenieSession, GenieSessionFileSession, SearchLight, SearchLightPostgreSQL, JSON3, SHA, Dates, UUIDs, Logging'

# Layer 3: app source — changes here skip layers 1 and 2
COPY . .

EXPOSE 8000

ENV JULIA_ENV=production

CMD ["julia", "--project", "startup.jl"]
