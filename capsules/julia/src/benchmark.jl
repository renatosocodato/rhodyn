export replay_named_benchmark

const SYNTHETIC_WINDOW = ResidenceWindow(0.35,0.75)
const BENCHMARK_FEATURES = (:endpoint,:peak,:mean_signal,:auc_per_time,:high_fraction,
                            :variance,:lag1_autocorrelation,:slope,:changepoint_delta)

function synthetic_benchmark_cases(per_regime::Int)
    per_regime > 0 || throw(ArgumentError("provide at least one case per regime"))
    regimes = ("residence_regime"=>CALL_ADDED, "amplitude_regime"=>CALL_BASELINE, "ambiguous_regime"=>CALL_UNCERTAIN)
    return map(Iterators.product(0:per_regime-1, regimes)) do (i,(regime,truth_call))
        case_id=regime*"_"*lpad(i,2,'0')
        uncertainty_width = regime == "ambiguous_regime" ? 0.38 : 0.05
        signal(t) = if regime=="residence_regime"
            0.52 + 0.08*sin((t+i)/3.0) + 0.01*(i%3)
        elseif regime=="amplitude_regime"
            t in (2+i%2,7,12-i%3) ? 0.92+0.02*(i%4) : 0.14+0.02*((t+i)%3)
        else
            0.34+0.42*((t+i)%2)+0.02*sin(t)
        end
        records=[Observation(regime,"synthetic_$(i%4)",case_id,Float64(t),signal(t)) for t in 0:15]
        (;case_id,regime,truth_call,uncertainty_width,records)
    end |> vec
end

function benchmark_call(case, method, method_family, call, score; direct_package="",
                        implementation, interpretation_boundary)
    return (; input_type="synthetic_known_truth",case.case_id,case.regime,method_family,method,case.truth_call,
            call,correct=Int(call==case.truth_call),score=decimal_round(Float64(score),6),
            direct_package,direct_package_available=0,direct_package_used=0,implementation,interpretation_boundary)
end

function leave_one_out_centroid(features,labels)
    return map(eachindex(features)) do heldout
        training = filter(!=(heldout),eachindex(features))
        levels = unique(labels[training])
        point = features[heldout]
        distances = map(levels) do label
            members = filter(i -> labels[i] == label, training)
            center = sum(features[i] for i in members) ./ length(members)
            sum(abs2, point .- center)
        end
        levels[argmin(distances)]
    end
end

function synthetic_benchmark(per_regime)
    cases=synthetic_benchmark_cases(per_regime)
    features=[trajectory_features(c.case_id,c.records) for c in cases]
    residence=[score_trace(c.records,SYNTHETIC_WINDOW) for c in cases]
    rows = NamedTuple[]
    feature_rows = NamedTuple[]
    for (c,f,r) in zip(cases,features,residence)
        decision = trajectory_method_decision(c.case_id,c.records,SYNTHETIC_WINDOW; c.uncertainty_width)
        push!(rows,benchmark_call(c,"RhoDyn_method_object","rhodyn_method_object",decision.call,
            decision.decision_divergence;implementation="rhodyn_julia_api",decision.interpretation_boundary))
        for b in named_baseline_decisions(f)
            push!(rows,benchmark_call(c,b.method,b.method_family,b.call,b.score;
                b.direct_package,b.implementation,b.interpretation_boundary))
        end
        push!(feature_rows,(;c.case_id,c.regime,c.truth_call,r.residence_fraction,r.residence_time,
            segment_count=length(r.segments),f.peak,f.endpoint,f.mean_signal,f.auc_per_time,c.uncertainty_width))
    end
    vectors = [[getproperty(f,key) for key in BENCHMARK_FEATURES] for f in features]
    predictions=leave_one_out_centroid(vectors,getproperty.(cases,:truth_call))
    for (c,prediction) in zip(cases,predictions)
        push!(rows,benchmark_call(c,"nearest_centroid_feature_classifier","scikit_learn_feature_classifier",
            prediction,Int(prediction==c.truth_call);direct_package="sklearn",
            implementation="julia_nearest_centroid",
            interpretation_boundary="Classifier agreement describes recovery of the supplied synthetic labels."))
    end
    return rows,feature_rows
end

function summarize_benchmark_accuracy(rows)
    groups=Dict{Tuple{String,String},Vector{NamedTuple}}()
    for row in rows
        push!(get!(()->NamedTuple[],groups,(row.method_family,row.method)),row)
    end
    return map(sort!(collect(keys(groups)))) do (method_family,method)
        results=groups[(method_family,method)]
        by_regime(regime)=sum((r.correct for r in results if r.regime==regime);init=0)
        correct=sum(r.correct for r in results)
        total=length(results)
        (;input_type="synthetic_known_truth",method_family,method,correct,total,
          accuracy=decimal_round(correct/total,6),residence_regime_correct=by_regime("residence_regime"),
          amplitude_regime_correct=by_regime("amplitude_regime"),ambiguous_regime_correct=by_regime("ambiguous_regime"))
    end
end

function public_benchmark_trace(key,trace,threshold)
    summary=score_trace(trace,ResidenceWindow(threshold,1e12))
    f=trajectory_features(join(key,"|"),trace;high_threshold=threshold)
    return (;
        RhoDyn_residence_fraction=summary.residence_fraction,
        peak_amplitude=f.peak,
        mean_activity_auc=f.auc_per_time,
        peak_event_proxy=f.peak*(1+f.sign_changes/max(f.n_points-1,1)),
        lag1_stability_proxy=f.lag1_autocorrelation-sqrt(max(f.variance,0.0)),
        aggregate_feature_proxy=0.45*f.auc_per_time+0.35*f.peak+0.20*abs(f.slope),
        interval_change_proxy=0.35*f.sign_changes+0.25*f.threshold_crossings+0.20*abs(f.changepoint_delta)+0.20*f.peak,
        single_changepoint_proxy=abs(f.changepoint_delta),
        state_separation_proxy=max(0.0,f.peak-min(f.endpoint,f.mean_signal)),
    )
end

function top_benchmark_quartile(scores)
    !isempty(scores) && all(isfinite,scores) || throw(ArgumentError("provide finite scores for public ranking"))
    count=max(1,round(Int,length(scores)/4))
    return Set(sortperm(scores;by=x -> iszero(x) ? 0.0 : -x)[1:count])
end

function public_benchmark(path,dataset,threshold)
    records,issues=read_trajectory_csv(path)
    isempty(issues) || throw(ArgumentError("$(dataset) trajectory schema failed: $(first(issues).message)"))
    isempty(records) && throw(ArgumentError("no rows in $(dataset)"))
    groups,keys_in_order=ordered_trajectory_groups(records)
    scores=[public_benchmark_trace(key,groups[key],threshold) for key in keys_in_order]
    top(method)=top_benchmark_quartile(getproperty.(scores,method))
    residence=top(:RhoDyn_residence_fraction)
    amplitude=top(:peak_amplitude)
    return map(collect(keys(first(scores)))) do key
        selected=top(key)
        method=string(key)
        (;dataset,method_family=method,method,n_traces=length(scores),n_rows=length(records),
          top_quartile_count=length(selected),overlap_with_rhodyn_residence_top_quartile=length(intersect(selected,residence)),
          overlap_with_amplitude_top_quartile=length(intersect(selected,amplitude)),
          discordance_with_rhodyn_count=length(symdiff(selected,residence)),
          interpretation_boundary="Public comparisons report agreement between trace selections with no truth labels.")
    end
end

"""
    replay_named_benchmark(drg_path, erk_path; per_regime=12)

Replay deterministic feature comparators and the nearest-centroid fallback of the
archived benchmark. Observed traces provide ranking comparisons. Only synthetic
cases have labels. This native replay uses no Python packages.
"""
function replay_named_benchmark(drg_path::AbstractString,erk_path::AbstractString;per_regime::Int=12)
    cases,features=synthetic_benchmark(per_regime)
    accuracy=summarize_benchmark_accuracy(cases)
    public_rows=[public_benchmark(drg_path,"drg_calcium",10.0);public_benchmark(erk_path,"erk_gpcr",0.7623)]
    return (;cases,features,accuracy,public_rows)
end
