using RhoDyn, Test
import CSV, SHA

const REFERENCES = joinpath(@__DIR__, "../../shared")
const GRID = 10^15

function digests(name)
    return Dict(key => digest for (digest, key) in split.(readlines(joinpath(REFERENCES, name))))
end

function decimal_tick(text)
    decimal = match(r"^(-?)([0-9]+)(?:\.([0-9]{1,15}))?$", text)
    isnothing(decimal) && error("signal outside the archived decimal grid: $text")
    sign, whole, fraction = decimal.captures
    value = parse(Int, whole) * GRID + parse(Int, rpad(something(fraction, ""), 15, '0'))
    return sign == "-" ? -value : value
end

function source_rows(root, relative, checksums; header)
    bytes = read(joinpath(root, relative))
    bytes2hex(SHA.sha256(bytes)) == get(checksums, relative, nothing) ||
        error("division input missing digest or digest mismatch: $relative")
    return CSV.File(bytes; header, types=String, strict=true,
                    missingstring=["NaN", "nan", "NA", ""])
end

function track(row, frames, source, index, divided)
    cells = [row[j] for j in frames]
    any(ismissing, cells) && return nothing
    return (; source, index, cells=decimal_tick.(cells), divided)
end

function mcf_rows(root, dose, source, checksums)
    tracks = NamedTuple[]
    for state in ("divided", "undivided")
        relative = join(("data/raw/mcf10a", dose, source, state, "ERKRatio.csv"), '/')
        rows = source_rows(root, relative, checksums; header=false)
        length(propertynames(rows)) == 198 || error("unexpected MCF10A column count")
        for (i, row) in enumerate(rows)
            cell = track(row, 7:39, state, i, state == "divided")
            isnothing(cell) || push!(tracks, cell)
        end
    end
    return tracks
end

function rpe_rows(root, checksums)
    folder = "data/raw/rpe/nodox_62point5nm"
    signals = source_rows(root, "$folder/ERK.csv", checksums; header=true)
    events = source_rows(root, "$folder/divisions.csv", checksums; header=true)
    columns = Symbol.(string.(0:577))
    propertynames(signals) == propertynames(events) == columns ||
        error("misaligned RPE source columns")
    length(signals) == length(events) == 225 || error("misaligned RPE row counts")
    input = 284:332
    followup = 333:578
    tracks = NamedTuple[]
    for (i, (signal, event)) in enumerate(zip(signals, events))
        all(j -> isequal(event[j], "0") || isequal(event[j], "1"), first(input):last(followup)) ||
            error("RPE division calls must be binary in the supplied window")
        any(j -> event[j] == "1", input) && continue
        divided = any(j -> event[j] == "1", followup)
        cell = track(signal, input, "RPE", i, divided)
        isnothing(cell) || push!(tracks, cell)
    end
    return tracks
end

function check_cohort(out, name, tracks, registry, bounds, area_digests)
    expected = only(row for row in registry if row.cohort == name)
    n = length(tracks)
    size = cld(n, 4)
    endpoint = getproperty.(tracks, :divided)
    signals = getproperty.(tracks, :cells)
    @test all(signal -> length(signal) == expected.frames, signals)
    pool = sort!(reduce(vcat, signals))
    i, r = divrem(3 * (length(pool) - 1), 4)
    # This denominator incorporates both the quarter interpolation and decimal grid.
    threshold = (4-r) * pool[i+1] + r * pool[i + 1 + (r > 0)]
    @test threshold == expected.threshold_numerator
    dwell = [count(value -> 4 * value >= threshold, @view x[1:end-1]) for x in signals]
    @test sum(dwell) == expected.residence_total
    cut = sort(dwell; rev=true)[size]
    @test (cut, size-count(>(cut), dwell)) == (expected.residence_cutoff, expected.residence_slots)
    area = [2 * sum(x) - first(x) - last(x) for x in signals]
    exact_cutoff = sort(area; rev=true)[size]
    # The archived R calculation uses binary64 inputs. Compare membership
    # classes against the digest emitted by that independent calculation.
    classes = join(cmp.(area, exact_cutoff), ' ')
    @test bytes2hex(SHA.sha256(classes)) == area_digests[name]
    for (method, keys) in (("peak", maximum.(signals)), ("area", area), ("residence", dwell))
        row = only(x for x in bounds if x.cohort == name && x.method == method)
        cutoff = sort(keys; rev=true)[size]
        limits = RhoDyn.endpoint_sums(keys, endpoint, size)
        @test (n, sum(endpoint), size, limits.minimum, limits.maximum, count(==(cutoff), keys)) ==
              (row.cells, row.positive, row.places, row.minimum, row.maximum, row.tied)
    end
    for cell in tracks
        println(out, join((name, cell.source, cell.index, Int(cell.divided),
                           join(cell.cells, ',')), '\t'))
    end
end

function replay(root, output)
    checksums = digests("division-source.sha256")
    area_digests = digests("division-area-classes.sha256")
    registry = collect(CSV.File(joinpath(REFERENCES, "division-cohorts.tsv"); delim='\t'))
    bounds = collect(CSV.File(joinpath(REFERENCES, "division-bounds.tsv"); delim='\t'))
    @testset "Archived ERK–division counts in five cohorts" begin
        @test length(checksums) == 10 && length(registry) == 5 && length(bounds) == 15 && length(area_digests) == 5
        open(output, "w") do out
            println(out, "cohort\tsource\trow\tdivided\tsignals")
            for source in ("fig2", "figs3"), dose in ("high_dose", "low_dose")
                check_cohort(out, "$dose/$source", mcf_rows(root, dose, source, checksums), registry, bounds, area_digests)
            end
            check_cohort(out, "RPE", rpe_rows(root, checksums), registry, bounds, area_digests)
        end
    end
end

length(ARGS) == 2 || error("usage: division_replay.jl SOURCE_ROOT LEAN_TSV")
replay(ARGS...)
