# @__DIR__ is config/initializers/ — go up two levels to reach project root
const _PROJECT_ROOT = abspath(joinpath(@__DIR__, "..", ".."))

for dir in (joinpath(_PROJECT_ROOT, "app", "controllers"),
            joinpath(_PROJECT_ROOT, "app", "models"))
  isdir(dir) && dir ∉ LOAD_PATH && push!(LOAD_PATH, dir)
end
