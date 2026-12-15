using CSV, Printf, RhoDyn, SHA

function pinned(path, expected)
    bytes2hex(open(sha256, path)) == expected || error("Unexpected DRG source file: $path")
    return path
end

function drg_grid(trace_path, info_path, oracle_path, output)
    pinned(trace_path, "923985a34a81e5f4d2b3252e28e5b145f5eef3cedc397890e05315e5c092f8c5")
    pinned(info_path, "23eb2dda1cd5bb69c440699302319a69057a71427341a2e4e592b6f5efb5a8be")
    pinned(oracle_path, "af46b43ec114ed5bd07caff46081e4cb80e2d5c3205f44791b8cfa500cd14604")
    rows = CSV.File(info_path; types=String, delim=',', missingstring=nothing)
    metadata = Dict(strip(row[1]) => (;mouse=strip(row.mouse), ganglion=strip(row.ganglion), roi=strip(row.roi))
                    for row in rows if !isempty(strip(row[1])))
    scores = CSV.Rows(trace_path; reusebuffer=true, types=String, delim=',', missingstring=nothing)
    columns = propertynames(first(scores))
    numbered = filter(n -> occursin(r"^[0-9]+$", String(n)), columns)
    episodes = 3
    frames = Symbol.(string.(0:(episodes * 200 - 1)))
    numbered == frames || error("Unexpected DRG frame columns")
    refs = CSV.File(oracle_path; types=String, delim=',', missingstring=nothing)
    cell_count = observed = 0
    cells = Set{String}()
    report = IOBuffer()
    println(report, join(propertynames(refs), ','))
    for row in scores
        cell_count == 120 && break
        id = String(strip(row[1]))
        isempty(id) && continue
        id in cells && error("Duplicate DRG cell: $id")
        push!(cells, id)
        cell_count += 1
        attributes = metadata[id]
        replicate = isempty(attributes.mouse) ? attributes.ganglion : attributes.mouse
        isempty(replicate) && (replicate = "unknown_mouse")
        for episode in 1:episodes, position in 0:199
            value = row[frames[(episode-1)*200+position+1]]
            isempty(value) && error("Missing observation in the frozen DRG grid")
            signal = parse(Float64, value)
            isfinite(signal) || error("Nonfinite observation in the frozen DRG grid")
            observed += 1
            r = refs[observed]
            current = ("drg_calcium_vonbuchholtz2025", "deltaF_over_F0_calcium", "seconds", "deltaF_over_F0",
                       "drg_calcium_episode_$episode", id, @sprintf("%.6g",position*0.2),
                       @sprintf("%.6g",signal), replicate, attributes.mouse,
                       attributes.ganglion, attributes.roi)
            Tuple(r) == current || error("DRG row $observed differs from the frozen trajectory table")
            println(report, join(current, ','))
        end
    end
    (cell_count, observed) == (120, 72000) && observed == length(refs) ||
        error("Unexpected DRG cell or observation count")
    output = normpath(abspath(output))
    ispath(output) && error("Output already exists")
    mktempdir(dirname(output)) do temporary
        candidate = joinpath(temporary, "drg.csv")
        write(candidate, take!(report))
        records, issues = RhoDyn.read_trajectory_csv(candidate)
        isempty(issues) || error("Generated DRG trajectories failed schema checks")
        scores, excluded = score_records(records, ResidenceWindow(10, 1e12))
        isempty(excluded) && length(scores) == 360 || error("Unexpected DRG scoring roster")
        rank = shortlist(scores; size=90, digits=6)
        (rank.admissible_discordance_minimum, rank.admissible_discordance_maximum,
         rank.identifier_order_discordance) == (0, 32, 32) || error("DRG bounds disagree with rc5")
        mv(candidate, output)
    end
    println("DRG: $observed source rows match the frozen input. Admissible discordance: 0–32 memberships.")
end

length(ARGS) == 4 || error("usage: drg-traces.jl TRACE_CSV INFO_CSV FROZEN_TIDY_CSV NEW_OUTPUT_CSV")
drg_grid(ARGS...)
