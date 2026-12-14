export paper_case_study_metadata, expected_case_study_inputs, discover_case_study_inputs,
       read_case_study_tables, inspect_case_study_root

const CASE_STUDY_ROLES = (
    (name="trajectory_tables", kind="trajectory", description="tidy FRET or live-cell signal trajectories",
     pattern=r"trajectory|fret|live.*cell|^trajectory_tables/"),
    (name="reserve_tables", kind="reserve", description="calcium or other reserve-like response summaries",
     pattern=r"reserve|calcium|^reserve_tables/"),
    (name="endpoint_tables", kind="endpoint", description="observed-versus-predicted endpoint summaries",
     pattern=r"endpoint|^endpoint_tables/"),
    (name="model_output_tables", kind="endpoint",
     description="controller simulation or reduced-model comparison outputs already summarized as endpoint rows",
     pattern=r"model.*output|model.*comparison|^model_outputs/"),
    (name="coupling_tables", kind="coupling", description="bounded-coupling interval or ROPE summaries",
     pattern=r"coupling|equivalence|^coupling_tables/"),
)

"""Metadata for the optional, separately archived case-study source."""
function paper_case_study_metadata()
    return (;
        repository="https://github.com/renatosocodato/windowed_rhoA_model",
        release_commit="e63cc93a4b23d8b3d27cf25136b00d53fa6144f4",
        software_doi="10.5281/zenodo.19796404",
        data_doi="10.5281/zenodo.19796406",
        boundary="The manuscript repository and Zenodo data package are optional case-study inputs. " *
            "They are not runtime dependencies, and RhoDyn did not generate the manuscript results.",
    )
end

expected_case_study_inputs() = Dict(role.name => role.description for role in CASE_STUDY_ROLES)

function case_study_csv_paths(root)
    paths = String[]
    isdir(root) || return paths
    for (folder, _, files) in walkdir(root)
        for file in files
            endswith(file, ".csv") && !startswith(file, ".") || continue
            path = joinpath(folder, file)
            isfile(path) && push!(paths, relpath(path, root))
        end
    end
    return sort!(paths; by=path -> Tuple(splitpath(path)))
end

function read_case_study_roles(root, describe)
    paths = case_study_csv_paths(root)
    options = Dict{String,String}()
    return Dict(role.name => [describe(role, path, cli_read(role.kind, joinpath(root, path), options)...)
                              for path in paths if occursin(role.pattern, lowercase(join(splitpath(path), "/")))]
                for role in CASE_STUDY_ROLES)
end

"""Summarize each discovered table and its schema issues."""
function discover_case_study_inputs(root::AbstractString)
    return read_case_study_roles(root, (spec, path, rows, issues) ->
        (; role=spec.name, schema_kind=spec.kind, path=join(splitpath(path), "/"),
           rows=length(rows), issues=validation_rows(issues)))
end

"""Read readable, schema-valid case-study tables by their declared roles."""
function read_case_study_tables(root::AbstractString)
    groups = read_case_study_roles(root, (_, _, rows, issues) -> isempty(issues) ? rows : nothing)
    return Dict(role => filter(!isnothing, tables) for (role, tables) in groups)
end

"""Report local folder presence and table schemas without fetching any source."""
function inspect_case_study_root(root::AbstractString)
    base = isempty(root) ? "." : normpath(root)
    expected = ("source_data", "supplementary", "results", "manuscript")
    return (;
        metadata=paper_case_study_metadata(), root=base, exists=ispath(base),
        expected_roles=expected_case_study_inputs(),
        folder_status=Dict(folder => ispath(joinpath(base, folder)) for folder in expected),
        discovered_tables=discover_case_study_inputs(base),
        boundary="Discovered tables are local case-study inputs supplied by the user. " *
            "They do not make the manuscript repository a RhoDyn dependency, and they do not imply " *
            "that RhoDyn generated the manuscript results.",
    )
end
