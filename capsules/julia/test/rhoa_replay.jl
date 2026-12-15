using RhoDyn
using Test

fixture_rows(folder, file) = [split(line, '\t') for line in Iterators.drop(eachline(joinpath(folder, file)), 1)]

function input_matrix(folder)
    rows = fixture_rows(folder, "rhoa-source.tsv")
    ticks = [parse(Int, row[1]) for row in rows]
    @test ticks == collect(-10:90)
    raw = [value == "_" ? missing : parse(BigInt, value) for row in rows for value in row[3:end]]
    ratios = permutedims(reshape(raw, 20, length(ticks)))
    valid = [row[2] == "1" for row in rows] .& vec(all(x -> !ismissing(x) && x > 0, ratios; dims=2))
    origin = only(findall(==(0), ticks))
    @test origin == 11 && all(valid[1:origin])
    first_invalid = findnext(!, valid, origin)
    @test ticks[first_invalid - 1] == 21
    @test ticks[findall(!, valid)] == [22, 34, 63, 68, 76, 89, 90]
    baseline = sum(ratios[1:origin-1, :]; dims=1)
    @test all(>(0), baseline)
    normalize(value, total) = ismissing(value) ? missing : ((origin - 1) * value) // total
    normalized = normalize.(ratios, baseline)
    windows = (primary=collect(origin:first_invalid-1),
               common_intervals=findall((ticks .>= 0) .& valid),
               forward_hold_across_gaps=findall((ticks .>= 0) .& valid))
    return ticks, normalized, windows
end

function score_window(ticks, normalized, rows, threshold; bridge=false)
    all_left = rows[1:end-1]
    all_right = rows[2:end]
    adjacent = bridge .| (all_right .== all_left .+ 1)
    left, right = all_left[adjacent], all_right[adjacent]
    steps = ticks[right] .- ticks[left]
    above = normalized[left, :] .>= threshold
    residence = vec(sum(above .* steps; dims=1))
    peak = vec(maximum(normalized[rows, :]; dims=1))
    return (; residence, peak, duration=sum(steps))
end

function choose_rows(rows, n)
    n == 0 && return [Int[]]
    length(rows) < n && return Vector{Int}[]
    first_index, tail = first(rows), rows[2:end]
    return vcat([vcat(first_index, picked) for picked in choose_rows(tail, n - 1)], choose_rows(tail, n))
end

@testset "Raichu-RhoA frozen replay" begin
    folder = only(ARGS)
    ticks, normalized, windows = input_matrix(folder)
    computed = Dict{Tuple{Symbol,Int},NamedTuple}()
    for row in fixture_rows(folder, "rhoa-cases.tsv")
        window = Symbol(row[1])
        threshold, duration, positive, low, high, peak_lists, residence_lists = parse.(Int, row[2:end])
        scores = score_window(ticks, normalized, windows[window], threshold//40;
                              bridge=window == :forward_hold_across_gaps)
        computed[(window, threshold)] = scores
        @test scores.duration == duration
        @test count(>(0), scores.residence) == positive
        @test joint_exchange_bounds(scores.residence, scores.peak, 5) == (minimum=low, maximum=high)
        for (values, expected) in ((scores.residence, residence_lists), (scores.peak, peak_lists))
            cutoff = RhoDyn.cutoff_sets(values, 5)
            @test binomial(count(cutoff.tied), cutoff.slots) == expected
        end
    end
    for row in fixture_rows(folder, "rhoa-scores.tsv")
        window = Symbol(row[1])
        threshold, cell, printed_peak, expected_ticks = parse.(BigInt, row[2:end])
        scores = computed[(window, threshold)]
        @test scores.residence[cell] == expected_ticks
        @test abs(scores.peak[cell] - printed_peak // big(10)^16) <= 1 // big(10)^14
    end

    for row in fixture_rows(folder, "rhoa-sensitivity.tsv")
        threshold, bound, printed_gap, peak_lists, duration_lists, low, high = parse.(BigInt, row)
        scores = computed[(:primary, threshold)]
        radius = bound // 2000
        order = sort(scores.peak; rev=true)
        @test abs((order[5] - order[6]) - printed_gap // big(10)^18) <= 1 // big(10)^14
        feasible = filter(choose_rows(collect(eachindex(scores.peak)), 5)) do selected
            omitted = setdiff(eachindex(scores.peak), selected)
            minimum(scores.peak[selected]) + radius >= maximum(scores.peak[omitted]) - radius
        end
        @test length(feasible) == peak_lists
        @test Set(Tuple(s) for s in feasible) == Set([(11, 12, 13, 19, 20), (11, 12, 14, 19, 20)])
        cutoff = RhoDyn.cutoff_sets(scores.residence, 5)
        @test binomial(count(cutoff.tied), cutoff.slots) == duration_lists
        exchanges = [
            length(setdiff(selected, vcat(findall(cutoff.fixed), chosen_ties)))
            for selected in feasible for chosen_ties in choose_rows(findall(cutoff.tied), cutoff.slots)
        ]
        @test extrema(exchanges) == (low, high)
    end
end
