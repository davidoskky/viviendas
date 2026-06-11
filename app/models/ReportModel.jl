__precompile__(false)
module ReportModel

using SearchLight
using Dates
using JSON3

export Report, ReportEvent, public_geojson

const VALID_STATUSES = ["pending", "approved", "rejected", "needs_review"]
const VALID_CATEGORIES = ["suspected_tourist_flat", "licensed_tourist_flat",
    "empty_flat", "empty_building", "other"]
const VALID_SOURCES = ["neighbour_report", "platform_listing",
    "field_observation", "public_register", "other"]

mutable struct Report <: AbstractModel
    id::DbId
    status::String
    category::String
    address::Union{String,Nothing}
    latitude::Union{Float64,Nothing}
    longitude::Union{Float64,Nothing}
    osm_building_id::Union{Int64,Nothing}
    public_description::Union{String,Nothing}
    internal_notes::Union{String,Nothing}
    source_type::Union{String,Nothing}
    evidence_url::Union{String,Nothing}
    submitter_email::Union{String,Nothing}
    submitter_ip_hash::Union{String,Nothing}
    confidence::Union{Int,Nothing}
    created_at::DateTime
    updated_at::DateTime
    reviewed_at::Union{DateTime,Nothing}
    reviewed_by::Union{String,Nothing}  # UUID stored as string; Union{DbId,Nothing} breaks SearchLight hydration

    Report(;
        id=DbId(),
        status="pending",
        category="other",
        address=nothing,
        latitude=nothing,
        longitude=nothing,
        osm_building_id=nothing,
        public_description=nothing,
        internal_notes=nothing,
        source_type=nothing,
        evidence_url=nothing,
        submitter_email=nothing,
        submitter_ip_hash=nothing,
        confidence=nothing,
        created_at=now(),
        updated_at=now(),
        reviewed_at=nothing,
        reviewed_by=nothing,
    ) = new(id, status, category, address, latitude, longitude, osm_building_id,
        public_description, internal_notes, source_type, evidence_url,
        submitter_email, submitter_ip_hash, confidence,
        created_at, updated_at, reviewed_at, reviewed_by)
end

SearchLight.table(::Type{Report}) = "reports"

mutable struct ReportEvent <: AbstractModel
    id::DbId
    report_id::DbId
    user_id::Union{String,Nothing}  # UUID stored as string; Union{DbId,Nothing} breaks SearchLight hydration
    event_type::String
    old_status::Union{String,Nothing}
    new_status::Union{String,Nothing}
    note::Union{String,Nothing}
    created_at::DateTime

    ReportEvent(;
        id=DbId(),
        report_id=DbId(),
        user_id=nothing,
        event_type="",
        old_status=nothing,
        new_status=nothing,
        note=nothing,
        created_at=now(),
    ) = new(id, report_id, user_id, event_type, old_status, new_status, note, created_at)
end

SearchLight.table(::Type{ReportEvent}) = "report_events"

function public_geojson(reports::Vector{Report})::String
    features = map(reports) do r
        Dict(
            "type" => "Feature",
            "geometry" => Dict(
                "type" => "Point",
                "coordinates" => [r.longitude, r.latitude],
            ),
            "properties" => Dict(
                "id" => string(r.id),
                "category" => r.category,
                "label" => category_label(r.category),
                "address" => something(r.address, ""),
                "description" => something(r.public_description, ""),
                "confidence" => r.confidence,
                "reviewed_at" => isnothing(r.reviewed_at) ? nothing : string(r.reviewed_at),
            ),
        )
    end
    JSON3.write(Dict("type" => "FeatureCollection", "features" => features))
end

function category_label(cat::String)::String
    labels = Dict(
        "suspected_tourist_flat" => "Piso turístico sen licenza",
        "licensed_tourist_flat" => "Piso turístico con licenza",
        "empty_flat" => "Piso baleiro",
        "empty_building" => "Edificio baleiro",
        "other" => "Outro",
    )
    get(labels, cat, cat)
end

end
