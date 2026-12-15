using CSV, SHA, ZipArchives
include("archive-decimals.jl")

const RHOA_ZIP_SHA = "8f383cc7f837251584099b167a72c3c0695bf3e0993203c4982b3d48e4267fc9"
const RHOA_SOURCE_SHA = "eb06518e10e639597438f269c491c7adab714cca732d601857ebf15099b2df82"
const RHOA_DIRECTORY = "RhoDyn-rc5-reproduction-20261215-verified-rankings/rhoa-fret"

function rhoa_table(archive, file)
    data = zip_readentry(archive, "$RHOA_DIRECTORY/$file.csv")
    if file == "rhoa_source_rows"
        bytes2hex(sha256(data)) == RHOA_SOURCE_SHA || error("Unexpected RhoA source table")
    end
    return CSV.File(data; delim=',', types=String, missingstring=nothing, strict=true)
end

function rhoa_source_matrix(archive)
    by_tick = Dict{Int,Tuple{Bool,Dict{Int,String}}}()
    for row in rhoa_table(archive, "rhoa_source_rows")
        tick, trace = Int(archive_units(row.time, 2)), parse(Int, row.trace)
        row.time_valid in ("TRUE", "FALSE") || error("Unexpected time-valid flag")
        valid = row.time_valid == "TRUE"
        flag, cells = get!(() -> (valid, Dict{Int,String}()), by_tick, tick)
        flag == valid && !haskey(cells, trace) || error("Conflicting source observations at $tick/$trace")
        cells[trace] = row.signal == "NA" ? "_" : string(archive_units(row.signal, 10^9))
    end
    sort!(collect(keys(by_tick))) == collect(-10:90) || error("Incorrect RhoA time grid")
    return map(-10:90) do tick
        flag, cells = by_tick[tick]
        sort!(collect(keys(cells))) == collect(1:20) || error("Incorrect RhoA trace roster")
        (tick, Int(flag), (cells[i] for i in 1:20)...)
    end
end

function write_rhoa_table(folder, filename, header, rows)
    open(joinpath(folder, filename), "w") do out
        println(out, join(header, '\t'))
        for row in rows
            println(out, join(row, '\t'))
        end
    end
end

function export_rhoa(path, output)
    data = read(path)
    bytes2hex(sha256(data)) == RHOA_ZIP_SHA || error("Unexpected RhoDyn archive")
    archive = ZipReader(data)
    scores = rhoa_table(archive, "rhoa_window_scores")
    cases = rhoa_table(archive, "rhoa_threshold_sensitivity")
    robustness = rhoa_table(archive, "rhoa_peak_precision_sensitivity")
    source = rhoa_source_matrix(archive)
    output = normpath(abspath(output))
    ispath(output) && error("Output already exists")
    mktempdir(dirname(output)) do temporary
        dest = mkdir(joinpath(temporary, "rhoa"))
        write_rhoa_table(dest, "rhoa-source.tsv", ("tick", "valid", 1:20...), source)
        write_rhoa_table(dest, "rhoa-scores.tsv", ("window", "threshold_40", "trace", "peak_1e16", "residence_ticks"),
           ((r.window, archive_units(r.threshold, 40), parse(Int, r.trace),
             archive_units(r.peak, 10^16), archive_units(r.residence, 2)) for r in scores))
        write_rhoa_table(dest, "rhoa-cases.tsv", ("window", "threshold_40", "total_ticks", "positive",
                                              "min_exchange", "max_exchange", "peak_lists", "residence_lists"),
           ((r.window, archive_units(r.threshold, 40), archive_units(r.total_minutes, 2), r.positive,
             r.min_exchange, r.max_exchange, r.peak_tie_lists, r.residence_tie_lists) for r in cases))
        write_rhoa_table(dest, "rhoa-sensitivity.tsv", ("threshold_40", "radius_2000", "gap_1e18",
                                                     "peak_lists", "residence_lists", "min_exchange", "max_exchange"),
           ((archive_units(r.threshold, 40), archive_units(r.peak_score_bound, 2000),
             archive_units(r.peak_cutoff_gap, 10^18), r.admissible_peak_lists, r.admissible_duration_lists,
             r.min_exchange, r.max_exchange) for r in robustness))
        mv(dest, output)
    end
end
length(ARGS) == 2 || error("usage: rhoa-fixtures.jl PINNED_COMPANION_ZIP NEW_OUTPUT_DIRECTORY")
export_rhoa(ARGS...)
