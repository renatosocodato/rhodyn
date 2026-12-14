export first_passage_time, equivalence_from_interval, rope_mass, rope_decision,
       pearson_correlation, EndpointRecord, residual_sum_squares, fit_model_rows, rank_model_fits

function first_passage_time(times, values, threshold; direction=:above)
    length(times) == length(values) || throw(ArgumentError("times and values must share a length"))
    direction in (:above, :below) || throw(ArgumentError("direction must be :above or :below"))
    crossed = direction == :above ? >=(threshold) : <=(threshold)
    for (time, value) in zip(times, values)
        crossed(value) && return time
    end
    return nothing
end

function equivalence_from_interval(estimate, ci_low, ci_high, margin;
                                   rope_mass=nothing, rope_threshold=0.95)
    margin > 0 || throw(ArgumentError("margin must be positive"))
    interval_inside_margin = -margin <= ci_low && ci_high <= margin
    return (; estimate, ci_low, ci_high, margin, interval_inside_margin, rope_mass, rope_threshold,
            passes=interval_inside_margin && (isnothing(rope_mass) || rope_mass >= rope_threshold))
end

function rope_mass(samples, margin)
    isempty(samples) && throw(ArgumentError("samples cannot be empty"))
    margin > 0 || throw(ArgumentError("margin must be positive"))
    return count(value -> -margin <= value <= margin, samples) / length(samples)
end

function rope_decision(samples, margin; threshold=0.95)
    length(samples) >= 2 || throw(ArgumentError("rope_decision requires at least two values"))
    mass = rope_mass(samples, margin)
    ordered = sort(Float64.(samples))
    last_index = length(ordered) - 1
    lo = ordered[1 + floor(Int, 0.05 * last_index)]
    hi = ordered[1 + floor(Int, 0.95 * last_index)]
    return equivalence_from_interval(exact_binary_mean(ordered), lo, hi, margin;
                                     rope_mass=mass, rope_threshold=threshold)
end

function pearson_correlation(x, y)
    length(x) == length(y) && length(x) >= 2 ||
        throw(ArgumentError("x and y must have the same length of at least two"))
    centered_x = Float64.(x) .- exact_binary_mean(Float64.(x))
    centered_y = Float64.(y) .- exact_binary_mean(Float64.(y))
    denom_x, denom_y = sqrt(sum(abs2, centered_x)), sqrt(sum(abs2, centered_y))
    denom_x > 0 && denom_y > 0 || throw(ArgumentError("correlation requires varying inputs"))
    return sum(centered_x .* centered_y) / (denom_x * denom_y)
end

struct EndpointRecord
    model::String
    endpoint::String
    observed::Float64
    predicted::Float64
    weight::Float64
end
EndpointRecord(model, endpoint, observed, predicted) =
    EndpointRecord(model, endpoint, observed, predicted, 1.0)

residual_sum_squares(rows::AbstractVector{EndpointRecord}) =
    sum(row -> row.weight * (row.observed - row.predicted)^2, rows; init=0.0)

function fit_model_rows(rows::AbstractVector{EndpointRecord}; parameter_count::Integer=1)
    isempty(rows) && throw(ArgumentError("fit_model_rows requires at least one row"))
    model = first(rows).model
    n = length(rows)
    rss = residual_sum_squares(rows)
    residual_score = n * log(max(rss, 1e-12) / n)
    rmse = sqrt(exact_binary_mean([(row.observed - row.predicted)^2 for row in rows]))
    return (; model, n, rss, rmse, aic=residual_score + 2 * parameter_count,
            bic=residual_score + parameter_count * log(n))
end

function rank_model_fits(rows::AbstractVector{EndpointRecord}; parameter_count::Integer=1)
    groups = Dict{String,Vector{EndpointRecord}}()
    model_order = String[]
    for row in rows
        if !haskey(groups, row.model)
            groups[row.model] = EndpointRecord[]
            push!(model_order, row.model)
        end
        push!(groups[row.model], row)
    end
    fits = [fit_model_rows(groups[model]; parameter_count) for model in model_order]
    return sort!(fits; by=fit -> (fit.bic, fit.rss))
end
