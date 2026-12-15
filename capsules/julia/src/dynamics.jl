export Reaction, gillespie, tau_leap, ControllerParams, sigmoid, window_gate, simulate_controller

struct Reaction{F}
    name::String
    change::Dict{String,Float64}
    propensity::F
end

function Reaction(name::AbstractString, change::AbstractDict, propensity)
    return Reaction(String(name), Dict{String,Float64}(change), propensity)
end

function stochastic_state(initial, duration)
    isfinite(duration) || throw(ArgumentError("duration must be finite"))
    state = Dict{String,Float64}(initial)
    all(isfinite, values(state)) || throw(ArgumentError("initial state must be finite"))
    return state
end

function propensity_rate(reaction, state)
    rate = Float64(reaction.propensity(state))
    isfinite(rate) || throw(ArgumentError("propensity must be finite"))
    return max(0.0, rate)
end

function apply_reaction!(state, reaction, count)
    for (key, delta) in reaction.change
        next = get(state,key,0.0) + count*delta
        isfinite(next) || throw(ArgumentError("reaction produced a nonfinite state"))
        state[key] = next
    end
    return state
end

function advance_clock(time, dt)
    next = time + dt
    isfinite(next) && next > time || throw(ArgumentError("step must advance the finite simulation clock"))
    return next
end

"""
Direct stochastic simulation with the rc5 crossing convention. An event is
recorded when the clock first crosses the requested horizon, and termination
occurs earlier if all propensities vanish. A seed is local to Julia.
"""
function gillespie(initial::AbstractDict, reactions::AbstractVector; duration::Real,
                   seed=nothing)
    return gillespie_path(initial,reactions,duration,resampling_rng(seed))
end

function gillespie_path(initial, reactions, duration, rng)
    state = stochastic_state(initial,duration)
    time = 0.0
    rows = [(time,copy(state))]
    while time < duration
        rates = [propensity_rate(reaction,state) for reaction in reactions]
        total = sum(rates; init=0.0)
        isfinite(total) || throw(ArgumentError("total propensity must be finite"))
        total == 0 && break
        time = advance_clock(time,-log(max(rand(rng),1e-12))/total)
        target = rand(rng)*total
        chosen = positive_rate_channel(rates, target)
        apply_reaction!(state,reactions[chosen],1)
        push!(rows,(time,copy(state)))
    end
    return rows
end

# Use the sequential binary64 sum and keep the last positive channel as
# fallback if the rounded target is beyond the sequential total.
function positive_rate_channel(rates, target)
    cumulative = 0.0
    for (index, rate) in enumerate(rates)
        cumulative += rate
        if rate > 0 && target <= cumulative
            return index
        end
    end
    return findlast(>(0), rates)
end

# Match the rc5 Knuth draws at ordinary rates. Use the Distributions sampler
# at extreme rates to avoid loss of precision or underflow of exp(-rate).
function poisson_count(rate, rng)
    isfinite(rate) || throw(ArgumentError("expected a finite Poisson rate"))
    rate == 0 && return 0
    if !(1e-8 <= rate < 700)
        return rand(rng,Poisson(rate))
    end
    product, count, limit = 1.0, 0, exp(-rate)
    while product > limit
        count += 1
        product *= rand(rng)
    end
    return max(0,count-1)
end

"""
Sequential tau-leap approximation. Each reaction sees the state left by
the preceding reaction in that step. The final step may cross the horizon.
"""
function tau_leap(initial::AbstractDict, reactions::AbstractVector; duration::Real,
                  tau::Real, seed=nothing)
    return tau_leap_path(initial,reactions,duration,tau,resampling_rng(seed))
end

function tau_leap_path(initial,reactions,duration,tau,rng)
    isfinite(tau) && tau > 0 || throw(ArgumentError("tau must be finite and positive"))
    state = stochastic_state(initial,duration)
    time = 0.0
    rows = [(time,copy(state))]
    while time < duration
        for reaction in reactions
            count = poisson_count(propensity_rate(reaction,state)*tau,rng)
            apply_reaction!(state,reaction,count)
        end
        time = advance_clock(time,Float64(tau))
        push!(rows,(time,copy(state)))
    end
    return rows
end

Base.@kwdef struct ControllerParams
    rhoa_input::Float64 = 0.08
    rhoa_decay::Float64 = 0.04
    window_low::Float64 = 0.35
    window_high::Float64 = 0.75
    window_slope::Float64 = 0.05
    src_drive::Float64 = 0.15
    src_decay::Float64 = 0.08
    reserve_decay::Float64 = 0.06
    reserve_recovery::Float64 = 0.02
    myh9_gain::Float64 = 0.20
    myh10_gain::Float64 = 0.25
end

sigmoid(value::Real) = inv(1.0 + exp(-value))

function window_gate(rhoa::Real, params::ControllerParams)
    lower = sigmoid((rhoa - params.window_low)/params.window_slope)
    upper = sigmoid((params.window_high - rhoa)/params.window_slope)
    return lower*upper
end

"""
Deterministic rc5 controller with sequential Euler updates. The gate uses
the old RhoA state and the reserve update uses the new Src state.
"""
function simulate_controller(; duration::Real=20.0, dt::Real=0.5,
                             params::ControllerParams=ControllerParams(),
                             initial_rhoa::Real=0.45, initial_src::Real=0.20,
                             initial_reserve::Real=0.80)
    isfinite(dt) && isfinite(duration) && dt > 0 && duration >= 0 ||
        throw(ArgumentError("duration must be finite and nonnegative and dt finite and positive"))
    isfinite(params.window_slope) && params.window_slope > 0 ||
        throw(ArgumentError("window slope must be finite and positive"))
    rhoa, src, reserve = Float64(initial_rhoa), Float64(initial_src), Float64(initial_reserve)
    rows = NamedTuple[]
    for step in 0:floor(Int, Float64(duration)/Float64(dt))
        time = step*dt
        gate = window_gate(rhoa,params)
        myh9_route = params.myh9_gain*rhoa
        myh10_route = params.myh10_gain*src*(1.0-reserve)
        burden = src*(1.0-reserve)
        push!(rows,(; time,rhoa,window_gate=gate,src,reserve,myh9_route,myh10_route,burden))
        rhoa += dt*(params.rhoa_input-params.rhoa_decay*rhoa)
        src += dt*(params.src_drive*(1.0-gate)-params.src_decay*src)
        reserve = clamp(reserve+dt*(params.reserve_recovery*gate-params.reserve_decay*src*reserve),0.0,1.0)
    end
    return rows
end
