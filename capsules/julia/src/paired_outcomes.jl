export paired_well_rankings

function endpoint_ranking(scores, endpoint, size)
    membership = RhoDyn.cutoff_sets(scores, size)
    chosen = sortperm(scores; lt=(a, b) -> a > b)[1:size]
    bounds = endpoint_sums(scores, endpoint, size)
    return (; chosen, ties=count(membership.tied), membership.slots,
        average=sum(endpoint[chosen]) / size, low=bounds.minimum / size, high=bounds.maximum / size)
end

function endpoint_contrast(duration, reference, outcome, size, endpoint_sd)
    changes = joint_exchange_bounds(duration, reference, size)
    a = endpoint_ranking(duration, outcome, size)
    b = endpoint_ranking(reference, outcome, size)
    residence_only = setdiff(a.chosen, b.chosen)
    reference_only = setdiff(b.chosen, a.chosen)
    count_only = length(residence_only)
    exchanged_difference = if iszero(count_only)
        NaN
    else
        (sum(outcome[residence_only]) - sum(outcome[reference_only])) / (count_only * endpoint_sd)
    end
    return (;
        deterministic_exchange_fraction=count_only / size,
        deterministic_exchanged_cell_difference=exchanged_difference,
        residence_tie_count=a.ties,
        residence_slots_from_tie=a.slots,
        reference_tie_count=b.ties,
        reference_slots_from_tie=b.slots,
        minimum_exchanges=changes.minimum,
        maximum_exchanges=changes.maximum,
        difference=(a.average - b.average) / endpoint_sd,
        difference_low=(a.low - b.high) / endpoint_sd,
        difference_high=(a.high - b.low) / endpoint_sd,
    )
end

"""
    paired_well_rankings(frames, endpoint; minimum_pairs=20)

Rank regular-cadence traces within one well and treatment, with one column per
cell in spreadsheet order. Calibrate the inclusive 75th-percentile reporter
threshold on all complete traces before pairing with finite endpoints.
Compare the top quarter by six-decimal residence fraction with peak and
normalised trapezoid area. Report endpoint differences in units of the sample
standard deviation among all paired cells. Tie bounds hold the observed well
fixed and allow ties in either ranking to resolve independently.
"""
function paired_well_rankings(frames::AbstractMatrix{<:Real},
                              endpoint::AbstractVector{<:Real}; minimum_pairs::Integer=20)
    size(frames, 2) == length(endpoint) || throw(ArgumentError("cells and endpoints must be aligned"))
    size(frames, 1) >= 2 || throw(ArgumentError("at least two frames are required"))
    minimum_pairs >= 2 || throw(ArgumentError("at least two paired endpoints are required"))
    complete = findall(cell -> all(isfinite, cell), eachcol(frames))
    paired = filter(i -> isfinite(endpoint[i]), complete)
    skipped = (; complete, paired, analysis=nothing)
    length(paired) >= minimum_pairs || return skipped
    outcome = endpoint[paired]
    all(==(first(outcome)), outcome) && return skipped
    center = sum(outcome) / length(outcome)
    endpoint_sd = sqrt(sum(y -> abs2(y - center), outcome) / (length(outcome) - 1))
    isfinite(endpoint_sd) && endpoint_sd > 0 || return skipped

    calibration = vec(frames[:, complete])
    threshold = partialsort!(calibration, cld(3 * length(calibration), 4))
    cells = eachcol(view(frames, :, paired))
    intervals = size(frames, 1) - 1
    duration = [round(Int, (count(>=(threshold), @view cell[1:end-1]) // intervals) * 1_000_000) for cell in cells]
    area = [(sum(cell) - (first(cell) + last(cell)) / 2) / intervals for cell in cells]
    peak = maximum.(cells)
    shortlist_size = cld(length(paired), 4)
    contrasts = (;
        area=endpoint_contrast(duration, area, outcome, shortlist_size, endpoint_sd),
        peak=endpoint_contrast(duration, peak, outcome, shortlist_size, endpoint_sd),
    )
    return (; complete, paired, analysis=(; threshold, shortlist_size, endpoint_sd, duration, area, peak, contrasts))
end
