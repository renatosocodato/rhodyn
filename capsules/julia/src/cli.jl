const COMMAND_OPTIONS = Dict(
    "validate"=>("kind","signal-column"),
    "score-residence"=>("low","high","signal-column"),
    "shortlist"=>("low","high","signal-column","size","digits","out"),
    "decide-coupling"=>("rope-threshold",),
    "summarize-reserve"=>("floor","ceiling","baseline-points","normalize","no-normalize"),
    "export-markdown"=>("title",),
    "compare"=>("parameters",),
    "simulate"=>("duration","dt"),
    "paper-case-study"=>("data-root",),
    "ctc-to-trajectory"=>("lineage","signal","condition","replicate","output"),
    "ctc-lineage-to-trajectory"=>("signal","condition","replicate","max-tracks","output"),
    "sensitivity"=>("low-min","low-max","high-min","high-max","steps","min-residence-fraction","signal-column"),
)
const CLI_HELP = """rhodyn.jl COMMAND [CSV] [--option VALUE]

Commands: validate, score-residence, shortlist, decide-coupling,
          summarize-reserve, compare, simulate, sensitivity, export-markdown,
          ctc-to-trajectory, ctc-lineage-to-trajectory, paper-case-study

Examples:
  score-residence tracks.csv --low 0.7623 --high 1e12
  shortlist tracks.csv --low 0.7623 --high 1e12 --size 45 --digits 6 --out results
  validate endpoints.csv --kind endpoint
  decide-coupling intervals.csv --rope-threshold 0.95
  summarize-reserve responses.csv --floor 0 --ceiling 1 --no-normalize
  compare endpoints.csv --parameters 2
  simulate --duration 10 --dt 0.5
  sensitivity tracks.csv --low-min 0 --low-max 1 --high-min 1 --high-max 2
"""

function cli_arguments(command, args)
    options = Dict{String,String}()
    positional = String[]
    i = 1
    while i <= length(args)
        token = args[i]
        if startswith(token,"--")
            field = token[3:end]
            field in COMMAND_OPTIONS[command] || throw(ArgumentError("unknown option $token"))
            if field in ("normalize","no-normalize")
                options["normalize"] = field == "normalize" ? "true" : "false"
            else
                i += 1
                (i <= length(args) && !startswith(args[i],"--")) ||
                    throw(ArgumentError("option $token requires a value"))
                options[field] = args[i]
            end
        else
            push!(positional,token)
        end
        i += 1
    end
    length(positional) == (command in ("simulate", "paper-case-study") ? 0 : 1) ||
        throw(ArgumentError("wrong number of input files"))
    return isempty(positional) ? "" : only(positional),options
end

function cli_option(options, field, default=nothing)
    haskey(options,field) && return options[field]
    isnothing(default) && throw(ArgumentError("missing --$field"))
    return string(default)
end

cli_number(::Type{T},options,field,default=nothing) where T = parse(T,cli_option(options,field,default))

function cli_read(kind,path,options)
    kind=="trajectory" && return read_trajectory_csv(path;signal_column=get(options,"signal-column","signal"))
    kind=="endpoint" && return read_endpoint_csv(path)
    kind=="reserve" && return read_reserve_csv(path)
    kind=="coupling" && return read_coupling_csv(path)
    throw(ArgumentError("unknown input kind $kind"))
end

function emit_json(stream,data)
    JSON3.write(stream,data)
    println(stream)
end

function write_shortlist(path, scores, excluded, window, size, digits)
    ranking = shortlist(scores; size, digits)
    ordered = sort(scores; by=s -> (s.condition,s.replicate,s.cell_id))
    members = map(ordered) do s
        key = (s.condition,s.replicate,s.cell_id)
        rank_score = isnothing(digits) ? s.residence_fraction : decimal_round(s.residence_fraction,digits)
        (; s.condition,s.replicate,s.cell_id,peak=s.max_signal,s.residence_fraction,
           residence_ranking_score=rank_score,peak_selected=Int(key in ranking.peak_list),
           residence_selected=Int(key in ranking.residence_list),
           tied_at_residence_cutoff=Int(rank_score==ranking.residence_cutoff))
    end
    summary = (; trajectory_count=length(scores),shortlist_size=size,ranking.peak_cutoff,
                ranking.peak_cutoff_tie_spans_boundary,ranking.residence_cutoff,
                count_above_residence_cutoff=count(m -> m.residence_ranking_score>ranking.residence_cutoff,members),
                count_tied_at_residence_cutoff=ranking.tied,slots_from_residence_cutoff=ranking.slots,
                residence_selection_identifiable=ranking.slots==ranking.tied,
                zero_cutoff_with_unresolved_membership=ranking.residence_cutoff==0 && ranking.slots<ranking.tied,
                ranking.identifier_order_discordance,ranking.admissible_discordance_minimum,
                ranking.admissible_discordance_maximum,window=[window.low,window.high],
                residence_ranking_decimals=digits,peak_tie_policy="condition, cell ID, replicate",
                residence_tie_policy="bounds conditional on the fixed peak list",
                excluded_trajectory_count=length(excluded),excluded_trajectories=excluded)
    mkpath(path)
    # Stage both outputs before replacing existing reports.
    mktempdir(path) do work
        csv, json = "shortlist_membership.csv","shortlist_summary.json"
        CSV.write(joinpath(work,csv),members)
        open(io -> emit_json(io,summary),joinpath(work,json),"w")
        for file in (csv,json)
            mv(joinpath(work,file),joinpath(path,file); force=true)
        end
    end
    return summary
end

function group_metadata(;condition="",cell_id="",sample_id="",replicate="")
    group=(;condition,cell_id,sample_id,replicate,field="",well="",donor="",batch="",experiment="")
    return (;group...,extra=Dict{String,String}(),grouping_levels=[string(k) for (k,v) in pairs(group) if !isempty(v)])
end

provenance(kind,path,parameters) =
    (; schema_kind=kind,parameters,software_version=string(Base.pkgversion(@__MODULE__)),source=path)

function residence_payload(summary,source,window,signal_column)
    group=group_metadata(;summary.condition,summary.cell_id,summary.replicate)
    meta=provenance("trajectory",source,(; window.low,window.high,signal_column))
    return (;group,summary.n_points,summary.residence_fraction,summary.residence_time,
            summary.total_time,summary.mean_signal,summary.max_signal,summary.min_signal,
            segment_count=length(summary.segments),summary.segments,provenance=meta,value_kind="derived_summary")
end

function markdown_summary(path,title)
    table=CSV.File(path;types=String,delim=',',ntasks=1)
    isempty(table) && return "# $title\n\nNo rows.\n"
    columns=propertynames(table)
    escape_markup(x)=replace(x,'|'=>"\\|",'\n'=>"<br>",'\r'=>"")
    row_line(values)="| "*join(escape_markup.(values)," | ")*" |"
    lines=["# $title","",row_line(string.(columns)),row_line(fill("---",length(columns)))]
    for row in table
        push!(lines,row_line([field_text(row,column) for column in columns]))
    end
    return join(lines,"\n")*"\n"
end

function reserve_summaries(records; low,high,baseline_points,normalize)
    groups=Dict{Tuple{String,String},Vector{ReserveRecord}}()
    for row in records
        push!(get!(() -> ReserveRecord[],groups,(row.condition,row.sample_id)),row)
    end
    return map(sort!(collect(keys(groups)))) do (condition,sample_id)
        ordered=sort!(groups[(condition,sample_id)];by=row -> row.time)
        x=getproperty.(ordered,:response)
        values=normalize ? ff_over_f0(x,baseline_points) : x
        (; condition,sample_id,replicate=first(ordered).replicate,n_points=length(x),
           peak_response=maximum(values),reserve=reserve_coordinate(values;floor=low,ceiling=high))
    end
end

function sensitivity_results(records,options,path)
    parameters=(;low_min=cli_number(Float64,options,"low-min"),
        low_max=cli_number(Float64,options,"low-max"),high_min=cli_number(Float64,options,"high-min"),
        high_max=cli_number(Float64,options,"high-max"),steps=cli_number(Int,options,"steps",5))
    windows=residence_window_grid(;parameters...)
    fraction=cli_number(Float64,options,"min-residence-fraction",0.0)
    groups, keys_in_order=ordered_trajectory_groups(records)
    curves=NamedTuple[]
    for key in keys_in_order
        rows=sort!(groups[key];by=r -> r.time)
        isnothing(rejection(rows)) || continue
        estimate=window_sensitivity(rows,windows;min_residence_fraction=fraction)
        group=group_metadata(;condition=key[1],replicate=key[2],cell_id=key[3])
        meta=provenance("trajectory",path,(;min_residence_fraction=fraction,parameters...,
                         signal_column=get(options,"signal-column","signal")))
        push!(curves,(;group,estimate...,provenance=meta,value_kind="sensitivity_curve"))
    end
    return (;status="pass",window_count=length(windows),min_residence_fraction=fraction,curves)
end

function ctc_cli(command,path,options)
    condition=get(options,"condition","mlci_tracking")
    replicate=get(options,"replicate","")
    output=get(options,"output","")
    if command=="ctc-to-trajectory"
        signal=get(options,"signal","speed")
        features,issues=read_ctc_feature_csv(path)
        lineage=CtcLineageRecord[]
        if haskey(options,"lineage") && !isempty(options["lineage"])
            lineage,lineage_issues=read_ctc_lineage(options["lineage"])
            append!(issues,lineage_issues)
            isempty(lineage_issues) && append!(issues,ctc_lineage_coverage_issues(features,lineage))
        end
        isempty(issues) || return (;status="fail",issues=validation_rows(issues))
        records=ctc_features_to_trajectory_records(features;signal,condition,replicate)
        provenance=(;input_rows=length(features),lineage_rows=length(lineage))
    else
        signal=get(options,"signal","normalized_track_age")
        lineage,issues=read_ctc_lineage(path)
        isempty(issues) || return (;status="fail",issues=validation_rows(issues))
        max_tracks=haskey(options,"max-tracks") ? cli_number(Int,options,"max-tracks") : nothing
        records=ctc_lineage_to_trajectory_records(lineage;signal,condition,replicate,max_tracks)
        provenance=(;lineage_rows=length(lineage),max_tracks)
    end
    isempty(output) || write_trajectory_csv(records,output)
    rows=isempty(output) ? [(;r.cell_id,r.time,r.condition,r.signal,r.replicate) for r in records] : []
    return (;status="pass",provenance...,trajectory_rows=length(records),signal,condition,replicate,output,rows)
end

function analysis_parameters(command,options)
    if command=="score-residence"
        return (;low=cli_number(Float64,options,"low"),high=cli_number(Float64,options,"high"),
                signal_column=get(options,"signal-column","signal"))
    elseif command=="compare"
        return (;parameter_count=cli_number(Int,options,"parameters",1))
    elseif command=="decide-coupling"
        return (;rope_threshold=cli_number(Float64,options,"rope-threshold",0.95))
    elseif command=="summarize-reserve"
        return (;floor=cli_number(Float64,options,"floor"),ceiling=cli_number(Float64,options,"ceiling"),
                baseline_points=cli_number(Int,options,"baseline-points",3),
                normalize=get(options,"normalize","true")=="true")
    end
    throw(ArgumentError("unsupported analysis command $command"))
end

function analysis_payload(command,records,path,parameters)
    status="pass"
    return if command=="score-residence"
        window=ResidenceWindow(parameters.low,parameters.high)
        summaries,excluded=score_records(records,window)
        typed_results=[residence_payload(s,path,window,parameters.signal_column) for s in summaries]
        base=(;status,window=(;window.low,window.high),summaries,typed_results)
        isempty(excluded) ? base : (;base...,excluded_trajectories=excluded)
    elseif command=="compare"
        parameter_count=parameters.parameter_count
        fits=rank_model_fits(records;parameter_count)
        typed_result=(;fits,best_model=isempty(fits) ? "" : first(fits).model,ranking_metric="bic",
                       provenance=provenance("endpoint",path,(;parameter_count)),value_kind="model_comparison")
        (;status,fits,typed_result)
    elseif command=="decide-coupling"
        threshold=parameters.rope_threshold
        decisions=[equivalence_from_interval(x.estimate,x.ci_low,x.ci_high,x.margin;
                   rope_mass=x.rope_mass,rope_threshold=threshold) for x in records]
        data=[(;x.contrast,x.estimate,x.ci_low,x.ci_high,x.margin,x.rope_mass) for x in records]
        meta=provenance("coupling",path,(;rope_threshold=threshold))
        typed_results=[(;r.contrast,group=group_metadata(),d...,decision_rule="interval_inside_margin_and_rope",
            provenance=meta,se=nothing,df=nothing,p_lower=nothing,p_upper=nothing,p_tost=nothing,
            alpha=nothing,method="",n=nothing,n_a=nothing,n_b=nothing,value_kind="decision_rule")
            for (r,d) in zip(records,decisions)]
        decision_table=[Base.structdiff(d,(;passes=nothing)) for d in decisions]
        (;status,records=data,decisions=decision_table,typed_results)
    elseif command=="summarize-reserve"
        (;floor,ceiling,baseline_points,normalize)=parameters
        summaries=reserve_summaries(records;low=floor,high=ceiling,baseline_points,normalize)
        meta=provenance("reserve",path,(;floor,ceiling,baseline_points,normalize))
        typed_results=[(;group=group_metadata(;s.condition,s.sample_id,s.replicate),s.reserve,s.peak_response,
                        s.n_points,provenance=meta,value_kind="derived_summary") for s in summaries]
        (;status,summaries,typed_results)
    else
        throw(ArgumentError("unsupported analysis command $command"))
    end
end

function run_cli(args=ARGS; output=stdout)
    if isempty(args) || first(args) in ("--help","-h") || "--help" in args[2:end]
        println(output,CLI_HELP)
        return isempty(args) ? 2 : 0
    end
    command=first(args)
    try
        haskey(COMMAND_OPTIONS,command) || throw(ArgumentError("unknown command $command"))
        path,options=cli_arguments(command,args[2:end])
        if startswith(command,"ctc-")
            result=ctc_cli(command,path,options)
            emit_json(output,result)
            return result.status=="pass" ? 0 : 1
        end
        if command=="paper-case-study"
            root=get(options,"data-root","")
            meta=paper_case_study_metadata()
            payload=isempty(root) ? meta : (;meta...,local_data_root=inspect_case_study_root(root))
            emit_json(output,payload)
            return 0
        end
        if command=="simulate"
            rows=simulate_controller(;duration=cli_number(Float64,options,"duration",20.0),
                dt=cli_number(Float64,options,"dt",0.5))
            emit_json(output,(;status="pass",rows))
            return 0
        end
        if command=="export-markdown"
            emit_json(output,(;status="pass",markdown=markdown_summary(path,get(options,"title","RhoDyn report"))))
            return 0
        end
        kind=get(Dict("validate"=>get(options,"kind","trajectory"),"compare"=>"endpoint",
                      "decide-coupling"=>"coupling","summarize-reserve"=>"reserve"),command,"trajectory")
        records,issues=cli_read(kind,path,options)
        status=isempty(issues) ? "pass" : "fail"
        if command=="validate"
            emit_json(output,(;status,kind,schema=schema_specs()[kind],rows=length(records),issues=validation_rows(issues)))
            return isempty(issues) ? 0 : 1
        end
        if !isempty(issues)
            emit_json(output,(;status,issues=validation_rows(issues)))
            return 1
        end
        result=if command=="shortlist"
            window=ResidenceWindow(cli_number(Float64,options,"low"),cli_number(Float64,options,"high"))
            summaries,excluded=score_records(records,window)
            size=cli_number(Int,options,"size",cld(length(summaries),4))
            digits=haskey(options,"digits") ? cli_number(Int,options,"digits") : nothing
            write_shortlist(cli_option(options,"out"),summaries,excluded,window,size,digits)
            return 0
        elseif command=="sensitivity"
            sensitivity_results(records,options,path)
        else
            analysis_payload(command,records,path,analysis_parameters(command,options))
        end
        emit_json(output,result)
        return 0
    catch err
        if err isa ArgumentError || err isa SystemError || err isa CSV.Error
            emit_json(output,(;status="fail",error=sprint(showerror,err)))
            return 1
        end
        rethrow()
    end
end
