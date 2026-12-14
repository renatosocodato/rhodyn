export mean_difference, bootstrap_interval, permutation_test

function finite_sample(values)
    sample = Float64.(values)
    isempty(sample) && throw(ArgumentError("values cannot be empty"))
    all(isfinite, sample) || throw(ArgumentError("values must be finite"))
    return sample
end

function mean_difference(a, b)
    return exact_binary_mean(finite_sample(a)) - exact_binary_mean(finite_sample(b))
end

function linear_percentile(sorted, fraction)
    position = fraction * (length(sorted) - 1)
    lower = floor(Int, position)
    upper = min(lower + 1, length(sorted) - 1)
    weight = position - lower
    return sorted[lower+1] * (1-weight) + sorted[upper+1] * weight
end

function group_observations(values, labels)
    length(values) == length(labels) || throw(ArgumentError("group_labels must match values length"))
    positions = Dict{String,Int}()
    groups = Vector{Float64}[]
    for (value, label) in zip(values, labels)
        key = string(label)
        isempty(key) && throw(ArgumentError("group labels cannot be empty"))
        position = get!(positions, key) do
            push!(groups, Float64[])
            return length(groups)
        end
        push!(groups[position], value)
    end
    return groups
end

resampling_rng(seed) = isnothing(seed) ? default_rng() : MersenneTwister(seed)

"""
Percentile bootstrap using observation draws or whole groups drawn with replacement.
Grouped resampling retains every observation of each group drawn, including repeated draws.
"""
function bootstrap_interval(values; statistic=exact_binary_mean, n_resamples::Integer=1000,
                            confidence_level::Real=0.95, seed=nothing, group_labels=nothing)
    sample = finite_sample(values)
    n_resamples > 0 || throw(ArgumentError("n_resamples must be positive"))
    0 < confidence_level < 1 || throw(ArgumentError("confidence_level must be between 0 and 1"))
    rng = resampling_rng(seed)
    level = isnothing(group_labels) ? "observation" : "group"
    groups = isnothing(group_labels) ? [[value] for value in sample] : group_observations(sample, group_labels)
    distribution = Vector{Float64}(undef, n_resamples)
    for index in eachindex(distribution)
        resample = Float64[]
        for group in rand(rng, 1:length(groups), length(groups))
            append!(resample, groups[group])
        end
        distribution[index] = statistic(resample)
    end
    ordered = sort(distribution)
    alpha = 1 - confidence_level
    summary = (; method="percentile_bootstrap", estimate=Float64(statistic(sample)),
               lower=linear_percentile(ordered, alpha/2),
               upper=linear_percentile(ordered, 1-alpha/2), confidence_level, n=length(sample))
    return (; interval=summary, distribution, resample_level=level,
            diagnostics=(; unit_count=length(groups), seed, n_resamples))
end

"""
Permutation comparison of two samples. With labels, compute one arithmetic mean
per group separately within each arm and permute the pooled group means.
"""
function permutation_test(a, b; statistic=mean_difference, n_resamples::Integer=1000,
                          seed=nothing, alternative="two-sided", group_labels_a=nothing, group_labels_b=nothing)
    sample_a, sample_b = finite_sample(a), finite_sample(b)
    n_resamples > 0 || throw(ArgumentError("n_resamples must be positive"))
    alternative in ("two-sided", "greater", "less") || throw(ArgumentError("invalid alternative"))
    grouped = !isnothing(group_labels_a)
    grouped == !isnothing(group_labels_b) || throw(ArgumentError("both arms must use the same exchangeability level"))
    units_a = grouped ? exact_binary_mean.(group_observations(sample_a, group_labels_a)) : sample_a
    units_b = grouped ? exact_binary_mean.(group_observations(sample_b, group_labels_b)) : sample_b
    n_a, n_b = length(units_a), length(units_b)
    min(n_a, n_b) >= 2 || throw(ArgumentError("at least two exchangeable units are required per arm"))
    observed = Float64(statistic(units_a, units_b))
    pooled = vcat(units_a, units_b)
    rng = resampling_rng(seed)
    null_distribution = map(1:n_resamples) do _
        shuffled = shuffle(rng, pooled)
        Float64(statistic(shuffled[1:n_a], shuffled[n_a+1:end]))
    end
    extreme = if alternative == "greater"
        count(>=(observed), null_distribution)
    elseif alternative == "less"
        count(<=(observed), null_distribution)
    else
        count(value -> abs(value) >= abs(observed), null_distribution)
    end
    return (; observed, p_value=(extreme+1)/(n_resamples+1), null_distribution, alternative,
            exchangeability_level=grouped ? "group" : "observation", n_units_a=n_a, n_units_b=n_b,
            diagnostics=(; seed, n_resamples))
end

export one_sample_tost, two_sample_welch_tost

function checked_variance(values)
    length(values) >= 2 || throw(ArgumentError("sample requires at least two values"))
    exact = Rational{BigInt}.(values)
    mean = sum(exact) / length(exact)
    return Float64(sum(value -> (value-mean)^2, exact) / (length(exact)-1))
end

function tost_from_summary(estimate, se, df, margin; alpha, n, n_a=nothing, n_b=nothing,
                           rope_samples, rope_threshold, prefer_scipy)
    se > 0 || throw(ArgumentError("standard error must be positive"))
    0 < alpha < 0.5 || throw(ArgumentError("alpha must be between 0 and 0.5"))
    distribution = prefer_scipy ? TDist(df) : Normal()
    method = prefer_scipy ? "student_t" : "normal_approximation"
    critical = quantile(distribution, 1-alpha)
    ci_low, ci_high = estimate - critical*se, estimate + critical*se
    mass = isnothing(rope_samples) ? nothing : rope_mass(rope_samples, margin)
    result = equivalence_from_interval(estimate, ci_low, ci_high, margin;
                                       rope_mass=mass, rope_threshold)
    p_lower = 1 - cdf(distribution, (estimate+margin)/se)
    p_upper = cdf(distribution, (estimate-margin)/se)
    p_tost = max(p_lower, p_upper)
    return (; result..., passes=result.passes && p_tost < alpha, se, df, p_lower, p_upper,
            p_tost, alpha, method, n, n_a, n_b)
end

"""
One-sample TOST. The Python option name `prefer_scipy` is retained for caller
parity. Julia uses Distributions.jl for the Student t or normal calculation.
"""
function one_sample_tost(values, margin; target=0.0, alpha=0.05, rope_samples=nothing,
                         rope_threshold=0.95, prefer_scipy=true)
    sample = finite_sample(values)
    n = length(sample)
    se = sqrt(checked_variance(sample)/n)
    return tost_from_summary(exact_binary_mean(sample)-target, se, n-1, margin;
                             alpha, n, rope_samples, rope_threshold, prefer_scipy)
end

function two_sample_welch_tost(a, b, margin; alpha=0.05, rope_samples=nothing,
                               rope_threshold=0.95, prefer_scipy=true)
    sample_a, sample_b = finite_sample(a), finite_sample(b)
    n_a, n_b = length(sample_a), length(sample_b)
    term_a, term_b = checked_variance(sample_a)/n_a, checked_variance(sample_b)/n_b
    variance_total = term_a + term_b
    denominator = term_a^2/(n_a-1) + term_b^2/(n_b-1)
    denominator > 0 || throw(ArgumentError("Welch degrees of freedom are undefined for zero variance inputs"))
    return tost_from_summary(mean_difference(sample_a, sample_b), sqrt(variance_total),
                             variance_total^2/denominator, margin; alpha, n=n_a+n_b, n_a, n_b,
                             rope_samples, rope_threshold, prefer_scipy)
end
