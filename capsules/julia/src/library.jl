export validate_table, score_residence_table, decide_coupling_table, summarize_reserve_table,
       compare_endpoint_models, export_markdown_report, write_json_report,
       residence_result_from_summary, coupling_result_from_decision, coupling_result_from_tost,
       model_comparison_result_from_fits, score_trace_window_sensitivity, score_records_window_sensitivity,
       estimable_trajectory_groups, group_trajectories

backend_parameters(; kwargs...) = Dict(string(key)=>value for (key,value) in pairs((; kwargs...)))

validate_table(kind,rows;signal_column="signal") =
    run_backend_operation("validate",rows;parameters=backend_parameters(;kind,signal_column))
score_residence_table(rows;low,high,signal_column="signal") =
    run_backend_operation("score_residence",rows;parameters=backend_parameters(;low,high,signal_column))
decide_coupling_table(rows;rope_threshold=0.95) =
    run_backend_operation("decide_coupling",rows;parameters=backend_parameters(;rope_threshold))
summarize_reserve_table(rows;floor,ceiling,baseline_points=3,normalize=true) =
    run_backend_operation("summarize_reserve",rows;parameters=backend_parameters(;floor,ceiling,baseline_points,normalize))
compare_endpoint_models(rows;parameter_count=1) =
    run_backend_operation("compare_models",rows;parameters=backend_parameters(;parameter_count))
export_markdown_report(title,rows) =
    run_backend_operation("export_markdown",rows;parameters=backend_parameters(;title))

"""Write a JSON report from a result object; return its path."""
function write_json_report(path::AbstractString, payload)
    open(path,"w") do io
        emit_json(io,payload)
    end
    return path
end

function residence_result_from_summary(summary;parameters=(;),source="")
    group=group_metadata(;summary.condition,summary.cell_id,summary.replicate)
    meta=provenance("trajectory",source,parameters)
    return (;group,summary.n_points,summary.residence_fraction,summary.residence_time,
            summary.total_time,summary.mean_signal,summary.max_signal,summary.min_signal,
            segment_count=length(summary.segments),summary.segments,provenance=meta,value_kind="derived_summary")
end

function coupling_result_from_decision(contrast, decision; group=group_metadata(),
                                       parameters=(;), source="", decision_rule="interval_inside_margin_and_rope")
    meta=provenance("coupling",source,parameters)
    defaults=(;se=nothing,df=nothing,p_lower=nothing,p_upper=nothing,p_tost=nothing,
               alpha=nothing,method="",n=nothing,n_a=nothing,n_b=nothing)
    return (;contrast,group,defaults...,decision...,decision_rule,provenance=meta,value_kind="decision_rule")
end

function coupling_result_from_tost(contrast, decision; decision_rule="welch_tost_interval_rope", options...)
    return coupling_result_from_decision(contrast,decision;decision_rule,options...)
end

function model_comparison_result_from_fits(fits;parameters=(;),source="",ranking_metric="bic")
    return (;fits,best_model=isempty(fits) ? "" : first(fits).model,ranking_metric,
            provenance=provenance("endpoint",source,parameters),value_kind="model_comparison")
end

group_trajectories(records::AbstractVector{Observation}) = first(ordered_trajectory_groups(records))

"""Return valid trajectory groups in original group encounter order."""
function estimable_trajectory_groups(records::AbstractVector{Observation})
    groups, keys_in_order=ordered_trajectory_groups(records)
    for rows in values(groups)
        sort!(rows;by=r -> r.time)
    end
    return [(key,groups[key]) for key in keys_in_order if isnothing(rejection(groups[key]))]
end

function score_trace_window_sensitivity(records,windows;min_residence_fraction=0.0,parameters=(;),source="")
    estimate=window_sensitivity(records,windows;min_residence_fraction)
    row=argmin(r -> r.time,records)
    group=group_metadata(;row.condition,row.replicate,row.cell_id)
    meta=provenance("trajectory",source,
                    merge(Dict("min_residence_fraction"=>min_residence_fraction),
                          Dict(string(k)=>v for (k,v) in pairs(parameters))))
    return (;group,estimate...,provenance=meta,value_kind="sensitivity_curve")
end

function score_records_window_sensitivity(records,windows;options...)
    return [score_trace_window_sensitivity(rows,windows;options...)
            for (_,rows) in estimable_trajectory_groups(records)]
end
