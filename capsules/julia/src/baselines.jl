export trajectory_features, named_baseline_decisions, simple_summary_decisions,
       scipy_peak_decision, catch22_style_decision, tsfresh_style_decision,
       minirocket_style_decision, changepoint_style_decision, hmm_state_style_decision

const CALL_ADDED = "residence_added_information"
const CALL_BASELINE = "baseline_or_amplitude_sufficient"
const CALL_ALIGNED = "residence_baseline_aligned"
const CALL_UNCERTAIN = "inconclusive"

function lag1_autocorrelation(values)
    length(values)<3 && return 0.0
    left,right=values[1:end-1],values[2:end]
    centered_left=left .- exact_binary_mean(left)
    centered_right=right .- exact_binary_mean(right)
    denom=sqrt(sum(abs2,centered_left)*sum(abs2,centered_right))
    return denom>0 && isfinite(denom) ? sum(centered_left .* centered_right)/denom : 0.0
end

function single_changepoint(values)
    best_index=nothing
    best_delta=0.0
    prefix=cumsum(Rational{BigInt}.(values))
    for i in 2:(length(values)-2)
        left=Float64(prefix[i]/i)
        right=Float64((last(prefix)-prefix[i])/(length(values)-i))
        delta=right-left
        if abs(delta)>abs(best_delta)
            best_index,best_delta=i,delta
        end
    end
    return best_index,best_delta
end

function trajectory_features(case_id,records::AbstractVector{Observation};high_threshold=0.80)
    isempty(records) && throw(ArgumentError("trajectory_features requires at least one record"))
    ordered=sort(records;by=x -> x.time)
    times=getproperty.(ordered,:time)
    values=getproperty.(ordered,:signal)
    all(isfinite,times) && all(isfinite,values) || throw(ArgumentError("features require finite inputs"))
    n_points=length(values)
    endpoint=last(values)
    peak=maximum(values)
    mean_signal=exact_binary_mean(values)
    if n_points==1
        auc_per_time=endpoint
        time_to_peak=only(times)
        variance=lag1=slope=changepoint_delta=0.0
        changepoint_index=nothing
    else
        total=max(last(times)-first(times),1e-12)
        area=0.0
        for i in 1:(n_points-1)
            area+=max(0.0,times[i+1]-times[i])*(values[i]+values[i+1])/2
        end
        auc_per_time=area/total
        time_to_peak=times[findfirst(==(peak),values)]-first(times)
        variance=sum(value -> (value-mean_signal)^2,values)/(n_points-1)
        lag1=lag1_autocorrelation(values)
        slope=(last(values)-first(values))/total
        changepoint_index,changepoint_delta=single_changepoint(values)
    end
    deltas=diff(values)
    high=values .>= high_threshold
    sign_changes=count(i -> !iszero(deltas[i]) && !iszero(deltas[i+1]) &&
                       (deltas[i]>0)!=(deltas[i+1]>0),1:(length(deltas)-1))
    threshold_crossings=count(i -> high[i]!=high[i+1],1:(n_points-1))
    return (;case_id,n_points,endpoint,peak,mean_signal,auc_per_time,time_to_peak,
            high_fraction=count(high)/n_points,threshold_crossings,variance,lag1_autocorrelation=lag1,
            slope,abs_energy=sum(abs2,values),sign_changes,changepoint_index,changepoint_delta)
end

function baseline_decision(features,method_family,method,call,score,parameters;
                           direct_package="",implementation="rhodyn_internal")
    return (; features.case_id,method_family,method,call,score,parameters,direct_package,
            direct_package_available=false,direct_package_used=false,implementation,
            interpretation_boundary="The comparator uses a declared generic summary on the same input.")
end

function simple_summary_decisions(f;amplitude_high_min=0.85,high_fraction_min=0.35,auc_min=0.62)
    rules=[
        ("endpoint_value",f.endpoint,f.endpoint>=amplitude_high_min,(;amplitude_high_min)),
        ("peak_amplitude",f.peak,f.peak>=amplitude_high_min,(;amplitude_high_min)),
        ("mean_activity_auc",f.auc_per_time,f.auc_per_time>=auc_min,(;auc_min)),
        ("threshold_occupancy",f.high_fraction,f.high_fraction>=high_fraction_min,(;high_fraction_min)),
        ("latency_to_peak",f.time_to_peak,f.peak>=amplitude_high_min && f.time_to_peak<=2.0,
         (;amplitude_high_min,early_peak_time_max=2.0)),
    ]
    return [baseline_decision(f,"internal_simple_summary",name,pass ? CALL_BASELINE : CALL_UNCERTAIN,value,parameters)
            for (name,value,pass,parameters) in rules]
end

proxy_call(amplitude,residence) = amplitude ? CALL_BASELINE : residence ? CALL_ADDED : CALL_UNCERTAIN

function proxy(f,family,name,score,package,parameters;amplitude,residence=false)
    return baseline_decision(f,family,name,proxy_call(amplitude,residence),score,parameters;
                             direct_package=package,implementation="deterministic_feature_proxy")
end

function scipy_peak_decision(f)
    score=f.peak*(1.0+f.sign_changes/max(f.n_points-1,1))
    return proxy(f,"scipy_signal_peak_detection","peak_event_proxy",score,"scipy",
                 (;peak_like_score_min=0.95);amplitude=score>=0.95)
end

function catch22_style_decision(f)
    score=f.lag1_autocorrelation-sqrt(max(f.variance,0.0))
    return proxy(f,"catch22_feature_family","lag1_stability_proxy",score,"pycatch22",
                 (;stability_score_min=0.55);amplitude=f.peak>=0.90 && f.sign_changes>=3,
                 residence=score>=0.55 && f.auc_per_time<0.75)
end

function tsfresh_style_decision(f)
    score=0.45*f.auc_per_time+0.35*f.peak+0.20*abs(f.slope)
    return proxy(f,"tsfresh_feature_family","aggregate_feature_proxy",score,"tsfresh",
                 (;feature_score_min=0.74);amplitude=score>=0.74,
                 residence=f.lag1_autocorrelation>=0.75 && f.high_fraction<0.25)
end

function minirocket_style_decision(f)
    score=0.35*f.sign_changes+0.25*f.threshold_crossings+0.20*abs(f.changepoint_delta)+0.20*f.peak
    return proxy(f,"rocket_interval_kernel_family","interval_change_proxy",score,"sktime",
                 (;kernel_score_min=1.45);amplitude=score>=1.45,
                 residence=0.35<=f.mean_signal<=0.75 && f.sign_changes<=2)
end

function changepoint_style_decision(f)
    magnitude=abs(f.changepoint_delta)
    return proxy(f,"ruptures_changepoint_family","single_changepoint_proxy",magnitude,"ruptures",
                 (;large_changepoint_min=0.45,stable_changepoint_max=0.12);amplitude=magnitude>=0.45,
                 residence=magnitude<=0.12 && 0.35<=f.mean_signal<=0.75)
end

function hmm_state_style_decision(f)
    separation=max(0.0,f.peak-min(f.endpoint,f.mean_signal))
    return proxy(f,"hmmlearn_gaussian_hmm_family","state_separation_proxy",separation,"hmmlearn",
                 (;state_separation_min=0.35);amplitude=f.high_fraction>=0.25 && separation>=0.35,
                 residence=f.lag1_autocorrelation>=0.70 && f.high_fraction<0.20)
end

function named_baseline_decisions(features)
    return [simple_summary_decisions(features); scipy_peak_decision(features);
            catch22_style_decision(features); tsfresh_style_decision(features);
            minirocket_style_decision(features); changepoint_style_decision(features);
            hmm_state_style_decision(features)]
end
