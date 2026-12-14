export build_analysis_bundle, write_analysis_bundle

const ANALYSIS_BUNDLE_FORMAT = "rhodyn.analysis_bundle.v1"
const BUNDLE_GROUP_KEYS = ("condition", "cell_id", "sample_id", "replicate", "field",
                           "well", "donor", "batch", "experiment", "contrast", "model", "endpoint")

function table_columns(rows)
    return unique(Symbol(k) for row in rows for k in keys(row))
end

function bundle_schema(kind, rows)
    spec = get(schema_specs(), kind, nothing)
    required = isnothing(spec) ? Symbol[] : spec.required
    optional = isnothing(spec) ? Symbol[] : spec.optional
    submitted = isempty(rows) ? Symbol[required...; optional...] : table_columns(rows)
    return (; kind, required, optional, submitted_fields=submitted, recognized=!isnothing(spec))
end

function compact_groups(kind, columns, result)
    levels = Set{String}()
    groups = []
    for row in get(result, "typed_results", [])
        group = get(row, "group", (;))
        union!(levels, filter(!isempty, get(group, "grouping_levels", String[])))
        present = Dict(k => v for (k,v) in pairs(group) if string(k) != "grouping_levels" &&
                       !isnothing(v) && !(v isa Union{AbstractString,AbstractDict,AbstractVector} && isempty(v)))
        isempty(present) || push!(groups, present)
    end
    return (; schema_kind=kind,
            observed_grouping_fields=[k for k in string.(columns) if k in BUNDLE_GROUP_KEYS],
            result_grouping_levels=sort!(collect(levels)),
            result_group_count=length(groups), example_groups=first(groups, min(length(groups),5)))
end

function result_summary_rows(result)
    for column in ("summaries", "fits", "typed_results", "decisions", "records")
        data = get(result, column, nothing)
        data isa AbstractVector && all(x -> x isa AbstractDict, data) && return data
    end
    typed = get(result, "typed_result", nothing)
    return isnothing(typed) ? [Dict("status"=>result.status, "operation"=>result.job.operation)] : [typed]
end

function bundle_json_text(value; newline=false)
    stream = IOBuffer()
    canonical_json(stream, value)
    newline && println(stream)
    return String(take!(stream))
end

function bundle_csv(rows, columns; input=false)
    if isempty(columns)
        return input ? repeat("\n", length(rows)+1) : ""
    end
    isempty(rows) && return join(columns, ",") * "\n"
    cell(row, key) = begin
        value = rowfield(row, string(key))
        if value isa Union{AbstractDict,AbstractVector}
            return bundle_json_text(value)
        end
        return isnothing(value) ? missing : value
    end
    table = [NamedTuple{Tuple(columns)}(Tuple(cell(row,key) for key in columns)) for row in rows]
    stream = IOBuffer()
    CSV.write(stream, table)
    return String(take!(stream))
end

function parameter_provenance_markdown(p)
    return join(["# RhoDyn parameter provenance", "",
        "Operation: `$(p.operation)`", "Status: `$(p.status)`", "Job ID: `$(p.job_id)`",
        "Software version: `$(p.software_version)`", "Input rows: `$(p.input_rows)`",
        "Input hash: `$(p.input_hash)`",
        "", "## Input schema", "", bundle_json_text(p.input_schema),
        "", "## Grouping", "", bundle_json_text(p.grouping),
        "", "## Submitted parameters", "", bundle_json_text(p.submitted_parameters),
        "", "## Effective parameters", "", bundle_json_text(p.effective_parameters),
        "", p.interpretation_boundary, ""], "\n")
end

function bundle_readme(p)
    return """
    # RhoDyn analysis bundle

    Operation: `$(p.operation)`
    Status: `$(p.status)`
    Job ID: `$(p.job_id)`
    Software version: `$(p.software_version)`

    The submitted rows, analysis parameters, result and payload SHA-256 checksums
    are included. The analysis uses the same Julia core as the local API and CLI.

    Input rows: `$(p.input_rows)`
    Input hash: `$(p.input_hash)`

    A passing bounded-coupling decision supports equivalence within the
    declared biological margin. Coupling can be nonzero within that margin.
    """
end

"""Build a deterministically ordered analysis archive from submitted rows."""
function build_analysis_bundle(operation::AbstractString, submitted_rows; parameters=Dict{String,Any}())
    rows = api_rows(submitted_rows)
    result = run_backend_operation(operation, rows; parameters)
    job = result.job
    plain = JSON3.read(JSON3.write(result))
    input_schema = bundle_schema(job.kind, rows)
    grouping = compact_groups(job.kind, input_schema.submitted_fields, plain)
    provenance = (; operation, status=result.status, job.job_id, job.software_version,
        job.input_rows, job.input_hash, input_schema, grouping, submitted_parameters=parameters,
        effective_parameters=job.parameters, source="submitted_rows",
        interpretation_boundary="Parameter provenance records the declared analysis choices for this run. " *
            "It does not change the submitted measurements or upgrade derived summaries into direct biological mechanisms.")
    summary_rows = result_summary_rows(plain)
    payloads = Dict(
        "README.md"=>bundle_readme(provenance),
        "input_rows.csv"=>bundle_csv(rows, input_schema.submitted_fields; input=true),
        "parameters.json"=>bundle_json_text(parameters; newline=true),
        "parameter_provenance.json"=>bundle_json_text(provenance; newline=true),
        "parameter_provenance.md"=>parameter_provenance_markdown(provenance),
        "result.json"=>bundle_json_text(result; newline=true),
        "result_rows.csv"=>bundle_csv(summary_rows, table_columns(summary_rows)),
        "report.md"=>report_from_rows("RhoDyn $operation result", summary_rows),
    )
    files = [(; path, bytes=ncodeunits(payloads[path]), sha256=bytes2hex(SHA.sha256(payloads[path])))
             for path in sort!(collect(keys(payloads)))]
    manifest = (; bundle_format=ANALYSIS_BUNDLE_FORMAT, operation, status=result.status,
        job, parameter_provenance=provenance, input_schema, grouping, files,
        interpretation_boundary="Results are scoped to submitted rows and declared parameters. " *
            "No backend bundle upgrades an association, interval, or model fit into a direct biological mechanism.")
    payloads["manifest.json"] = bundle_json_text(manifest; newline=true)
    buffer = IOBuffer()
    ZipArchives.ZipWriter(buffer) do archive
        for path in sort!(collect(keys(payloads)))
            ZipArchives.zip_newfile(archive, path; compress=true, external_attrs=UInt32(0o644)<<16)
            write(archive, payloads[path])
        end
    end
    data = take!(buffer)
    return (; filename="rhodyn_$(operation)_$(job.job_id).zip",
            content_type="application/zip", data, sha256=bytes2hex(SHA.sha256(data)), manifest)
end

function write_analysis_bundle(path::AbstractString, operation::AbstractString, rows; parameters=Dict{String,Any}())
    bundle = build_analysis_bundle(operation, rows; parameters)
    folder = dirname(abspath(path))
    mkpath(folder)
    mktemp(folder) do temporary, io
        write(io, bundle.data)
        close(io)
        Base.Filesystem.rename(temporary, path)
    end
    return bundle
end

function bundle_response(bundle)
    return HTTP.Response(200, ["Content-Type"=>bundle.content_type,
        "Content-Disposition"=>"attachment; filename=\"$(bundle.filename)\"",
        "X-RhoDyn-Bundle-SHA256"=>bundle.sha256], bundle.data)
end
