using RhoDyn
using Test

@testset "Exact normalised trapezoid area" begin
    @test normalized_trapezoid_area([3, 0, 1], [3, 0, 2]) == 2
    @test normalized_trapezoid_area([2, 6], [-3, -1]) == -2
    @test normalized_trapezoid_area([0.0, 1.0], [0.1, 0.3]) ==
        (Rational{BigInt}(0.1) + Rational{BigInt}(0.3)) / 2
    @test_throws ArgumentError normalized_trapezoid_area([1, 1], [0, 2])
end

function terminal_counts(duration, area, high, size)
    residence_cut = RhoDyn.cutoff_sets(duration, size)
    area_cut = RhoDyn.cutoff_sets(area, size)
    @test count(area_cut.tied) == area_cut.slots
    area_count = count((area_cut.fixed .| area_cut.tied) .& high)
    fixed_high = count(residence_cut.fixed .& high)
    tied_high = count(residence_cut.tied .& high)
    tied = count(residence_cut.tied)
    lower = fixed_high + max(0, residence_cut.slots - (tied - tied_high))
    upper = fixed_high + min(residence_cut.slots, tied_high)
    return [area_count, lower, upper, tied, residence_cut.slots]
end

function check_recordings(traces_path, reference_path)
    traces = Dict{Tuple{String,String},Vector{Vector{Int}}}()
    for row in Iterators.drop(eachline(traces_path), 1)
        ligand, recording, _, ticks, values = split(row, '\t')
        @test parse.(Int, split(ticks, ',')) == collect(5:7:166)
        signal = parse.(Int, split(values, ','))
        @test length(signal) == 24
        push!(get!(traces, (ligand, recording), Vector{Int}[]), signal)
    end
    for row in Iterators.drop(eachline(reference_path), 1)
        ligand, recording, _, details... = split(row, '\t')
        from, count, size, peak_low, peak_high, area_low, area_high = parse.(Int, details[1:7])
        cohort = traces[(ligand, recording)]
        @test length(cohort) == count
        times = collect(5:7:166)[from:end]
        signals = [v[from:end] for v in cohort]
        scores = [score_exact_trace(times, v, 7623, 10^16) for v in signals]
        duration = [round(BigInt, s.residence_fraction * 10^6) for s in scores]
        peak = [s.max_signal for s in scores]
        area = [normalized_trapezoid_area(times, v) for v in signals]
        @test joint_exchange_bounds(duration, peak, size) == (minimum=peak_low, maximum=peak_high)
        @test joint_exchange_bounds(duration, area, size) == (minimum=area_low, maximum=area_high)
        if details[8] != "-"
            shortened_times = times[1:end-1]
            shortened = [v[1:end-1] for v in signals]
            short_duration = [round(BigInt, score_exact_trace(shortened_times, v, 7623, 10^16).residence_fraction * 10^6)
                              for v in shortened]
            short_area = [normalized_trapezoid_area(shortened_times, v) for v in shortened]
            @test terminal_counts(short_duration, short_area, [last(v) >= 7623 for v in signals], size) ==
                parse.(Int, details[8:12])
        end
    end
    @test length(traces) == 8
end

if length(ARGS) == 2
    @testset "Archived ERK within-recording rankings" begin
        check_recordings(ARGS[1], ARGS[2])
    end
elseif !isempty(ARGS)
    error("Expected both ERK trajectories and reference tables")
end
