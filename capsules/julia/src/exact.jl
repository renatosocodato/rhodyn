export exact_trace_ticks, score_exact_trace, normalized_trapezoid_area

const ExactTraceInput = Union{Integer,Rational,AbstractFloat}

function exact_input(x::ExactTraceInput)
    isfinite(x) || throw(ArgumentError("exact scoring requires finite values"))
    return Rational{BigInt}(x)
end

function integer_scale(values)
    scale = reduce(lcm, denominator.(values); init=big(1))
    integers = [numerator(value) * div(scale, denominator(value)) for value in values]
    return integers, scale
end

function ordered_exact_samples(times, signals)
    length(times) == length(signals) && length(times) >= 2 ||
        throw(ArgumentError("exact scoring requires at least two aligned observations"))
    time_values = exact_input.(times)
    order = sortperm(time_values)
    sorted = time_values[order]
    all(>(0), diff(sorted)) || throw(ArgumentError("trajectory times must be unique"))
    return sorted, exact_input.(signals[order])
end

"""
    normalized_trapezoid_area(times, signals)

Return the trapezoidal area divided by the observed duration as an exact
rational, including both endpoint observations. Use rational inputs when
times or signals must retain their deposited decimal values.
"""
function normalized_trapezoid_area(times::AbstractVector{<:ExactTraceInput},
                                   signals::AbstractVector{<:ExactTraceInput})
    time_values, signal_values = ordered_exact_samples(times, signals)
    steps = diff(time_values)
    doubled_area = sum(step * (signal_values[i] + signal_values[i + 1])
                       for (i, step) in enumerate(steps))
    return doubled_area / (2 * (last(time_values) - first(time_values)))
end

"""
    exact_trace_ticks(times, signals, low, high)

Represent a trajectory and its closed window on exact integer lattices. Timestamps
are sorted and translated to start at zero. Floating-point inputs retain their
stored binary values. Pass rational inputs to specify an exact decimal quantity.
"""
function exact_trace_ticks(times::AbstractVector{<:ExactTraceInput},
                           signals::AbstractVector{<:ExactTraceInput},
                           low::ExactTraceInput, high::ExactTraceInput)
    sorted, signal_values = ordered_exact_samples(times, signals)
    window = (exact_input(low), exact_input(high))
    window[1] <= window[2] || throw(ArgumentError("window requires ordered endpoints"))
    origin = first(sorted)
    ticks, time_scale = integer_scale(sorted .- origin)
    values, signal_scale = integer_scale([signal_values; collect(window)])
    return (; ticks, signals=values[1:end-2], low=values[end-1], high=values[end],
            origin, time_scale, signal_scale)
end

"""
    score_exact_trace(times, signals, low, high)

Compute residence, dwell segments and peak in exact rational arithmetic for one
trajectory. The last sample contributes to the signal summaries. Only intervals
with a successor contribute to residence. The original scorer remains available
through `score_trace`.
"""
function score_exact_trace(times::AbstractVector{<:ExactTraceInput},
                            signals::AbstractVector{<:ExactTraceInput},
                            low::ExactTraceInput, high::ExactTraceInput)
    trace = exact_trace_ticks(times, signals, low, high)
    (; residence_time, total_time, segments) =
        residence_dwell(trace.ticks, trace.signals, x -> trace.low <= x <= trace.high)
    absolute_time(t) = trace.origin + t // trace.time_scale
    scale_signal(x) = x // trace.signal_scale
    return (; n_points=length(times), residence_fraction=residence_time // total_time,
            residence_time=residence_time // trace.time_scale,
            total_time=total_time // trace.time_scale,
            mean_signal=scale_signal(sum(trace.signals)) / length(trace.signals),
            max_signal=scale_signal(maximum(trace.signals)), min_signal=scale_signal(minimum(trace.signals)),
            segments=[(; start=absolute_time(segment.start), var"end"=absolute_time(segment.end),
                       duration=segment.duration // trace.time_scale) for segment in segments])
end

export cutoff_stability

"""
    cutoff_stability(exact_scores, approximate_scores, size)

Test whether a fixed-size top selection is invariant within the symmetric
errors observed between aligned exact and approximate scores. Pass the scores
after applying any rounding used for ranking. The certificate requires a
strict gap across the cutoff. The returned indices refer to input positions.
"""
function cutoff_stability(exact_scores::AbstractVector{<:ExactTraceInput},
                          approximate_scores::AbstractVector{<:ExactTraceInput},
                          size::Integer)
    n = length(exact_scores)
    length(approximate_scores) == n && 1 <= size <= n ||
        throw(ArgumentError("scores must share a valid list size"))
    exact = exact_input.(exact_scores)
    approximate = exact_input.(approximate_scores)
    errors = abs.(exact .- approximate)
    order = sortperm(exact; rev=true)
    selected = order[1:size]
    size == n && return (; selected, stable=true, separation=nothing, maximum_error=maximum(errors))
    excluded = order[size+1:end]
    separation = minimum(exact[selected] .- errors[selected]) -
                 maximum(exact[excluded] .+ errors[excluded])
    return (; selected, stable=separation > 0, separation, maximum_error=maximum(errors))
end
