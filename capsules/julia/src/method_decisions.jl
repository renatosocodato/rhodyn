export MethodObjectSpec, trajectory_method_decision, coupling_method_decision,
       reserve_method_decision, routed_output_method_decision, decision_to_row

Base.@kwdef struct MethodObjectSpec
    residence_fraction_min::Float64=0.60
    amplitude_high_min::Float64=0.85
    uncertainty_width_max::Float64=0.25
    reserve_high_min::Float64=0.70
    reserve_low_max::Float64=0.30
    bic_delta_min::Float64=10.0
    rope_threshold::Float64=0.95
end

function method_decision(case_id,component,call,rationale,interpretation_boundary,parameters; fields...)
    defaults=(;decision_divergence=nothing,residence_score=nothing,baseline_score=nothing,
              estimate=nothing,interval_low=nothing,interval_high=nothing,margin=nothing,rope_mass=nothing,
              uncertainty_width=nothing,best_model="",runner_up_model="",model_delta=nothing)
    return (;case_id,component,call,defaults...,fields...,rationale,interpretation_boundary,parameters)
end

function trajectory_method_decision(case_id,records,window::ResidenceWindow;
                                    spec::MethodObjectSpec=MethodObjectSpec(),comparator="peak",uncertainty_width=0.0)
    summary=score_trace(records,window)
    baseline=if comparator=="peak"
        summary.max_signal
    elseif comparator=="mean"
        summary.mean_signal
    elseif comparator=="endpoint"
        records[argmax(getproperty.(records,:time))].signal
    else
        throw(ArgumentError("unsupported comparator: $comparator"))
    end
    divergence=Float64(summary.residence_fraction>=spec.residence_fraction_min) -
               Float64(baseline>=spec.amplitude_high_min)
    call,rationale=if uncertainty_width>spec.uncertainty_width_max
        CALL_UNCERTAIN,"uncertainty width exceeds the declared decision limit"
    elseif divergence>0
        CALL_ADDED,"residence passes while the amplitude comparator does not"
    elseif divergence<0
        CALL_BASELINE,"amplitude comparator passes while residence does not"
    else
        CALL_ALIGNED,"residence and amplitude comparator give the same binary call"
    end
    parameters=(;window_low=window.low,window_high=window.high,spec.residence_fraction_min,
                spec.amplitude_high_min,spec.uncertainty_width_max,comparator)
    return method_decision(case_id,"trajectory_residence_vs_comparator",call,rationale,
        "Decision divergence depends on the declared residence window and comparator.",
        parameters;decision_divergence=divergence,residence_score=summary.residence_fraction,
        baseline_score=baseline,uncertainty_width)
end

function coupling_method_decision(case_id,decision;spec::MethodObjectSpec=MethodObjectSpec())
    rope_ok=isnothing(decision.rope_mass) || decision.rope_mass>=spec.rope_threshold
    call,rationale=if decision.interval_inside_margin && rope_ok
        "bounded_coupling_within_margin","interval and ROPE evidence remain inside the declared margin"
    elseif decision.ci_low<=decision.margin && decision.ci_high>=-decision.margin
        CALL_UNCERTAIN,"the interval does not support a bounded-coupling decision"
    else
        "coupling_shift_exceeds_margin","the interval is outside the declared equivalence region"
    end
    return method_decision(case_id,"bounded_coupling",call,rationale,
        "Bounded coupling is scoped to the declared margin, uncertainty and measurement context.",
        (;spec.rope_threshold);decision.estimate,interval_low=decision.ci_low,interval_high=decision.ci_high,
        decision.margin,decision.rope_mass)
end

function reserve_method_decision(case_id,reserve_value;spec::MethodObjectSpec=MethodObjectSpec(),uncertainty_width=0.0)
    call,rationale=if uncertainty_width>spec.uncertainty_width_max
        CALL_UNCERTAIN,"reserve-like endpoint uncertainty exceeds the declared decision limit"
    elseif reserve_value>=spec.reserve_high_min
        "reserve_like_buffered","reserve-like coordinate remains above the declared buffered region"
    elseif reserve_value<=spec.reserve_low_max
        "reserve_like_fragile","reserve-like coordinate lies in the declared fragile region"
    else
        CALL_UNCERTAIN,"reserve-like coordinate lies between buffered and fragile regions"
    end
    return method_decision(case_id,"reserve_like_endpoint",call,rationale,
        "Reserve-like calls are scoped to the measured endpoint and scaling.",
        (;spec.reserve_high_min,spec.reserve_low_max,spec.uncertainty_width_max);
        estimate=reserve_value,uncertainty_width)
end

function routed_output_method_decision(case_id,fits;spec::MethodObjectSpec=MethodObjectSpec(),routed_model_name="routed")
    length(fits)>=2 || throw(ArgumentError("routed_output_method_decision requires at least two model fits"))
    best,runner=fits[1],fits[2]
    delta=runner.bic-best.bic
    call,rationale=if delta<spec.bic_delta_min
        CALL_UNCERTAIN,"top models remain too close under the declared BIC-delta rule"
    elseif best.model==routed_model_name
        "routed_architecture_selected","routed architecture is selected over reduced alternatives"
    else
        "reduced_architecture_selected","a reduced architecture is selected over the routed alternative"
    end
    return method_decision(case_id,"routed_output_model_comparison",call,rationale,
        "Architecture selection ranks the tested readout alternatives.",
        (;spec.bic_delta_min,ranking_metric="bic");
        best_model=best.model,runner_up_model=runner.model,model_delta=delta)
end

function decision_to_row(decision)
    fields=Base.structdiff(decision,(;parameters=nothing))
    return NamedTuple{keys(fields)}(map(x -> isnothing(x) ? "" : x,values(fields)))
end
