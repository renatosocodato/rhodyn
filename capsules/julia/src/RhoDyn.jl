module RhoDyn

import ZipArchives

import CSV, HTTP, JSON3, SHA

using Distributions: TDist, Normal, Poisson, cdf, quantile
using Random: default_rng, MersenneTwister, shuffle

export ResidenceWindow, Observation, score_trace, score_records, shortlist, joint_exchange_bounds

struct ResidenceWindow
    low::Float64
    high::Float64
    function ResidenceWindow(low::Real, high::Real)
        lo, hi = Float64(low), Float64(high)
        isfinite(lo) && isfinite(hi) && lo <= hi || throw(ArgumentError("window requires finite ordered endpoints"))
        new(lo, hi)
    end
end
Base.in(x::Real, w::ResidenceWindow) = w.low <= x <= w.high

struct Observation
    condition::String
    replicate::String
    cell_id::String
    time::Float64
    signal::Float64
end
identity_key(x::Observation) = (x.condition, x.replicate, x.cell_id)

function rejection(trace)
    length(trace) >= 2 || return "expected at least two trajectory observations"
    all(x -> isfinite(x.time) && isfinite(x.signal), trace) || return "trajectory times and signals must be finite"
    all(i -> trace[i].time > trace[i-1].time, 2:length(trace)) ||
        return "trajectory times must be unique and strictly increasing within a trace"
    return nothing
end

exact_binary_mean(values) = Float64(sum(Rational{BigInt}.(values)) / length(values))

function residence_dwell(times::AbstractVector{T}, values, inside) where {T}
    segments = NamedTuple{(:start, :end, :duration), Tuple{T,T,T}}[]
    start = nothing
    elapsed = T[]
    occupied = T[]
    for i in 1:(length(times)-1)
        left, right = times[i], times[i+1]
        dt = right - left
        push!(elapsed, dt)
        if inside(values[i])
            push!(occupied, dt)
            isnothing(start) && (start = left)
        elseif !isnothing(start)
            push!(segments, (; start, var"end"=left, duration=left-start))
            start = nothing
        end
    end
    if !isnothing(start)
        endpoint = last(times)
        push!(segments, (; start, var"end"=endpoint, duration=endpoint-start))
    end
    total_time, residence_time = sum(elapsed), sum(occupied)
    return (; residence_time, total_time, segments)
end

function score_trace(records::AbstractVector{Observation}, window::ResidenceWindow)
    trace = sort(records; by=x -> x.time)
    reason = rejection(trace)
    isnothing(reason) || throw(ArgumentError(reason))
    key = identity_key(first(trace))
    all(x -> identity_key(x) == key, trace) || throw(ArgumentError("score_trace requires one condition-replicate-cell trajectory"))
    values = getproperty.(trace, :signal)
    (; residence_time, total_time, segments) =
        residence_dwell(getproperty.(trace, :time), values, x -> x in window)
    # Python statistics.mean averages the exact binary fractions before rounding.
    mean_signal = exact_binary_mean(values)
    return (; condition=key[1], replicate=key[2], cell_id=key[3], n_points=length(trace),
            residence_fraction=residence_time/total_time, residence_time, total_time,
            mean_signal, max_signal=maximum(values), min_signal=minimum(values), segments)
end

function ordered_trajectory_groups(records::AbstractVector{Observation})
    groups = Dict{NTuple{3,String},Vector{Observation}}()
    keys_in_order = NTuple{3,String}[]
    for row in records
        key = identity_key(row)
        if !haskey(groups, key)
            groups[key] = Observation[]
            push!(keys_in_order, key)
        end
        push!(groups[key], row)
    end
    return groups, keys_in_order
end

function score_records(records::AbstractVector{Observation}, window::ResidenceWindow)
    groups, keys_in_order = ordered_trajectory_groups(records)
    scores, excluded = NamedTuple[], NamedTuple[]
    for (condition, replicate, cell_id) in keys_in_order
        rows = sort!(groups[(condition, replicate, cell_id)]; by=x -> x.time)
        reason = rejection(rows)
        if isnothing(reason)
            push!(scores, score_trace(rows, window))
        else
            push!(excluded, (; condition, replicate, cell_id, n_observations=length(rows), reason))
        end
    end
    !isempty(records) && isempty(scores) &&
        throw(ArgumentError("score_records found no estimable trajectory with at least two unique time points"))
    return scores, excluded
end

# Round the exact binary rational once at the requested decimal precision.
function decimal_round(x::Float64, digits::Integer)
    scale = big(10)^digits
    return Float64(round(BigInt, Rational{BigInt}(x)*scale) // scale)
end

function shortlist(scores; size::Integer=cld(length(scores), 4), digits::Union{Nothing,Integer}=nothing)
    n = length(scores)
    1 <= size <= n || throw(ArgumentError("invalid shortlist size"))
    isnothing(digits) || 0 <= digits <= 15 || throw(ArgumentError("digits must lie in 0:15"))
    ids = [(x.condition, x.replicate, x.cell_id) for x in scores]
    length(Set(ids)) == n || throw(ArgumentError("duplicate trajectory identities"))
    peak = Float64[x.max_signal for x in scores]
    duration = Float64[x.residence_fraction for x in scores]
    all(isfinite, peak) && all(isfinite, duration) || throw(ArgumentError("expected finite scores"))
    isnothing(digits) || (duration = decimal_round.(duration, digits))
    rank(values) = sortperm(1:n; by=i -> (iszero(values[i]) ? 0.0 : -values[i], ids[i][1], ids[i][3], ids[i][2]))
    p, r = rank(peak), rank(duration)
    peak_list, residence_list = Set(p[1:size]), Set(r[1:size])
    cutoff = duration[r[size]]
    above = findall(>(cutoff), duration)
    tie = findall(==(cutoff), duration)
    slots = size - length(above)
    tied_peak = count(in(peak_list), tie)
    fixed = count(in(peak_list), above)
    best = fixed + min(slots, tied_peak)
    worst = fixed + max(0, slots - (length(tie) - tied_peak))
    return (; peak_list=Set(ids[p[1:size]]), residence_list=Set(ids[r[1:size]]),
            peak_cutoff=peak[p[size]], peak_cutoff_tie_spans_boundary=size<n && peak[p[size]]==peak[p[size+1]],
            residence_cutoff=cutoff, tied=length(tie), slots, identifier_order_discordance=length(symdiff(peak_list,residence_list)),
            admissible_discordance_minimum=2*(size-best), admissible_discordance_maximum=2*(size-worst))
end

function cutoff_sets(values, size)
    cutoff = sort(values; rev=true)[size]
    fixed, tied = values .> cutoff, values .== cutoff
    return (; fixed, tied, slots=size-count(fixed))
end

function maximum_overlap(a, b)
    left = min(a.slots, count(a.tied .& b.fixed))
    right = min(b.slots, count(b.tied .& a.fixed))
    return count(a.fixed .& b.fixed) + left + right +
        min(a.slots-left, b.slots-right, count(a.tied .& b.tied))
end

function joint_exchange_bounds(duration::AbstractVector, reference::AbstractVector, size::Integer)
    length(duration) == length(reference) && 1 <= size <= length(duration) ||
        throw(ArgumentError("scores must share a valid list size"))
    all(isfinite, duration) && all(isfinite, reference) || throw(ArgumentError("expected finite scores"))
    a, b = cutoff_sets(duration, size), cutoff_sets(reference, size)
    complement = (; fixed=.!(b.fixed .| b.tied), tied=b.tied, slots=count(b.tied)-b.slots)
    return (; minimum=size-maximum_overlap(a,b), maximum=maximum_overlap(a,complement))
end

include("exact.jl")
include("sensitivity.jl")
include("paired_outcomes.jl")
include("analysis.jl")
include("uncertainty.jl")
include("dynamics.jl")
include("baselines.jl")
include("benchmark_forest.jl")
include("benchmark.jl")
include("method_decisions.jl")
include("io.jl")
include("ctc.jl")
include("cli.jl")
include("case_study.jl")
include("service.jl")
include("bundles.jl")
include("job_store.jl")
include("library.jl")
include("plots.jl")

end
