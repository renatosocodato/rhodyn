export residence_window_grid, window_sensitivity, ff_over_f0, reserve_coordinate, endpoint_sums

function linear_grid(start::Real, stop::Real, steps::Integer)
    steps > 0 || throw(ArgumentError("steps must be positive"))
    steps == 1 && return [Float64(start)]
    stride = (Float64(stop) - Float64(start)) / (steps - 1)
    return [Float64(start) + i * stride for i in 0:(steps-1)]
end

function residence_window_grid(; low_min, low_max, high_min, high_max, steps::Integer)
    windows = [ResidenceWindow(lo, hi) for lo in linear_grid(low_min, low_max, steps)
               for hi in linear_grid(high_min, high_max, steps) if lo < hi]
    isempty(windows) && throw(ArgumentError("window grid contains no valid low < high windows"))
    return windows
end

function window_sensitivity(records, windows; min_residence_fraction::Real=0)
    isempty(records) && throw(ArgumentError("expected at least one observation"))
    0 <= min_residence_fraction <= 1 || throw(ArgumentError("fraction must be in [0,1]"))
    points = map(windows) do w
        s = score_trace(records, w)
        (; low=w.low, high=w.high, s.residence_fraction, s.residence_time,
           s.mean_signal, s.max_signal, s.min_signal, segment_count=length(s.segments))
    end
    return (; points, qualifying_window_count=count(p -> p.residence_fraction >= min_residence_fraction, points))
end

function ff_over_f0(values::AbstractVector{<:Real}, baseline_points::Integer=3)
    isempty(values) && return Float64[]
    baseline_points > 0 || throw(ArgumentError("baseline_points must be positive"))
    selected = Float64.(values[1:min(end,baseline_points)])
    baseline = Float64(sum(Rational{BigInt}.(selected)) / length(selected))
    baseline != 0 || throw(ArgumentError("baseline mean is zero"))
    return Float64.(values) ./ baseline
end

function reserve_coordinate(values::AbstractVector{<:Real}; floor::Real, ceiling::Real)
    isempty(values) && throw(ArgumentError("expected at least one value"))
    ceiling > floor || throw(ArgumentError("ceiling must exceed floor"))
    return clamp(1.0 - (maximum(values) - floor)/(ceiling - floor), 0.0, 1.0)
end

function endpoint_sums(scores::AbstractVector, endpoint::AbstractVector, size::Integer)
    length(scores) == length(endpoint) && 1 <= size <= length(scores) ||
        throw(ArgumentError("scores and endpoint require aligned lengths and a valid list size"))
    all(isfinite, scores) && all(isfinite, endpoint) || throw(ArgumentError("expected finite values"))
    cutoff = cutoff_sets(scores, size)
    tied_values = sort(endpoint[cutoff.tied])
    fixed = sum(endpoint[cutoff.fixed])
    return (; minimum=fixed+sum(first(tied_values,cutoff.slots)),
            maximum=fixed+sum(last(tied_values,cutoff.slots)))
end
