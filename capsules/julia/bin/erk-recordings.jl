using CSV, SHA, ZipArchives
include("archive-decimals.jl")

const ERK_SOURCE_SHA = "c99308f4918d5caf9fedfbeb4d1ca6cf9855acb82fbc0cad20c0c3934d0d9d76"
const ERK_DOSES = (("His", "28.6"), ("S1P", "650"), ("UK", "3.7"))
const ERK_TICKS = collect(5:7:166)
const RecordingTraces = Dict{NTuple{3,String},Vector{Tuple{Int,Int}}}

function frozen_erk(root)
    file = joinpath(root, "case_studies/stage7_public_signaling/erk_gpcr_tidy_trajectories.csv")
    bytes = read(file)
    bytes2hex(sha256(bytes)) == "60cfc64f95f529f72c05fff7ba523ac9d1ca0d804999273b8b6a5126bdbb3fb7" ||
        error("Frozen ERK observations SHA-256 mismatch")
    samples = RecordingTraces()
    for row in CSV.File(bytes; delim=',', types=String, missingstring=nothing, strict=true)
        key = (String(row.ligand), String(row.experiment), String(row.source_object))
        push!(get!(Vector{Tuple{Int,Int}}, samples, key), (Int(archive_units(row.time, 2)), Int(archive_units(row.signal, 10000))))
    end
    foreach(sort!, values(samples))
    return samples
end

function deposited_erk(bytes, frozen, references)
    bytes2hex(sha256(bytes)) == ERK_SOURCE_SHA || error("Figure_3.zip SHA-256 mismatch")
    archive = ZipReader(bytes)
    traces = RecordingTraces()
    for (ligand, dose) in ERK_DOSES
        raw = zip_readentry(archive, "Figure_3/Data/ALL_$ligand.csv")
        columns = ["Experiment", "Inhibitor", "Unique_Unique_Object", "Condition", "Time_in_min", "CN_ERK"]
        for row in CSV.File(raw; delim=',', types=String, missingstring=nothing, strict=true, select=columns)
            group = (ligand, String(row.Experiment))
            reference = get(references, group, nothing)
            isnothing(reference) && continue
            row.Inhibitor == "DMSO" || continue
            key = (group..., String(row.Unique_Unique_Object))
            if reference.original
                haskey(frozen, key) || continue
            else
                row.Condition == dose || continue
            end
            push!(get!(Vector{Tuple{Int,Int}}, traces, key),
                  (Int(archive_units(row.Time_in_min, 2)), Int(archive_units(row.CN_ERK, 10000))))
        end
    end
    return traces
end

function write_recordings(out, traces, frozen, references)
    observed = Dict{Tuple{String,String},Int}()
    println(out, "ligand\texperiment\tcell\ttime_half_minutes\tsignal_1e4")
    for key in sort!(collect(keys(traces)))
        samples = sort!(traces[key])
        first.(samples) == ERK_TICKS || error("Unexpected time grid for $key")
        !haskey(frozen, key) || samples == frozen[key] || error("Frozen source disagreement for $key")
        group = (key[1], key[2])
        observed[group] = get(observed, group, 0) + 1
        println(out, join((key..., join(ERK_TICKS, ','), join(last.(samples), ',')), '\t'))
    end
    observed == Dict(key=>reference.cells for (key,reference) in references) ||
        error("Unexpected cohort counts")
    all(haskey(traces, key) for key in keys(frozen)) || error("Missing frozen traces")
end

function export_erk(archive, original, reference, output)
    reference_bytes = read(reference)
    bytes2hex(sha256(reference_bytes)) == "9963bf7a41f8e48a43605b8f7cf5b964577472486f1172427f97265f8210de1c" ||
        error("ERK recording reference SHA-256 mismatch")
    rows = CSV.File(reference_bytes; delim='\t', types=String, missingstring=nothing, strict=true)
    references = Dict((String(row.ligand), String(row.experiment)) =>
                      (; original=row.original == "TRUE", cells=parse(Int, row.cells))
                      for row in rows if row.first_frame == "1")
    frozen = frozen_erk(original)
    traces = deposited_erk(read(archive), frozen, references)
    report = IOBuffer()
    write_recordings(report, traces, frozen, references)
    ispath(output) && error("Output already exists")
    contents = take!(report)
    bytes2hex(sha256(contents)) == "28f75bcd6ef11a5151021833bae8a329a2b82efc2b14b4a02156b87be3cda0bd" ||
        error("Native ERK output differs from the frozen conversion")
    write(output, contents)
end
length(ARGS) == 4 || error("usage: erk-recordings.jl FIGURE_3_ZIP RC5_SOURCE REFERENCE_TSV NEW_OUTPUT")
export_erk(ARGS...)
