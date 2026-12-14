export ValidationIssue, ReserveRecord, CouplingIntervalRecord, schema_specs,
       read_trajectory_csv, read_endpoint_csv, read_reserve_csv, read_coupling_csv

struct ValidationIssue
    row::Int
    field::String
    message::String
end

struct ReserveRecord
    sample_id::String
    time::Float64
    condition::String
    response::Float64
    replicate::String
end

struct CouplingIntervalRecord
    contrast::String
    estimate::Float64
    ci_low::Float64
    ci_high::Float64
    margin::Float64
    rope_mass::Union{Nothing,Float64}
end

const SCHEMAS = (
    trajectory=(required=(:cell_id,:time,:condition,:signal), optional=(:replicate,)),
    endpoint=(required=(:model,:endpoint,:observed,:predicted), optional=(:weight,)),
    reserve=(required=(:sample_id,:time,:condition,:response), optional=(:replicate,)),
    coupling=(required=(:contrast,:estimate,:ci_low,:ci_high,:margin), optional=(:rope_mass,)),
)

schema_specs() = Dict(string(name) => (; name=string(name), spec...) for (name,spec) in pairs(SCHEMAS))

function field_text(row, field)
    hasproperty(row,field) || return ""
    value = getproperty(row,field)
    return ismissing(value) ? "" : String(value)
end

function required_text(row, field, label, index, issues)
    text = strip(field_text(row,field))
    isempty(text) && push!(issues,ValidationIssue(index,string(field),"empty $label identifier"))
    return text
end

function field_number(row, field, index, issues; blank=nothing, optional=false)
    text = field_text(row,field)
    isempty(strip(text)) && optional && return nothing
    isempty(text) && !isnothing(blank) && return blank
    value = tryparse(Float64, strip(text))
    if isnothing(value)
        push!(issues,ValidationIssue(index,string(field),"expected numeric value, got $(repr(text))"))
        return NaN
    end
    isfinite(value) || push!(issues,ValidationIssue(index,string(field),"expected finite numeric value, got $(repr(text))"))
    return value
end

function time_number(row, field, index, issues)
    time = field_number(row,field,index,issues)
    isfinite(time) && time < 0 && push!(issues,ValidationIssue(index,string(field),"time must be non-negative"))
    return time
end

function read_table(parse_row, path, kind, required, ::Type{Record}) where Record
    issues = ValidationIssue[]
    records = Record[]
    table = CSV.File(path; types=String, delim=',', normalizenames=false, ntasks=1)
    available = propertynames(table)
    for field in required
        field in available || push!(issues,ValidationIssue(0,string(field),"missing required $kind column"))
    end
    isempty(issues) || return records, issues
    for (index,row) in enumerate(table)
        push!(records,parse_row(row,index+1,issues))
    end
    return records, issues
end

function read_trajectory_csv(path; cell_id_column="cell_id", time_column="time",
                             condition_column="condition",signal_column="signal",
                             replicate_column="replicate")
    id,t,c,s,r = Symbol.((cell_id_column,time_column,condition_column,signal_column,replicate_column))
    return read_table(path,"trajectory",(id,t,c,s),Observation) do row,index,issues
        cell = required_text(row,id,"cell",index,issues)
        condition = required_text(row,c,"condition",index,issues)
        time = time_number(row,t,index,issues)
        signal = field_number(row,s,index,issues)
        Observation(condition,strip(field_text(row,r)),cell,time,signal)
    end
end

function read_endpoint_csv(path)
    return read_table(path,"endpoint",SCHEMAS.endpoint.required,EndpointRecord) do row,i,issues
        EndpointRecord(required_text(row,:model,"model",i,issues),
                       required_text(row,:endpoint,"endpoint",i,issues),
                       field_number(row,:observed,i,issues),field_number(row,:predicted,i,issues),
                       field_number(row,:weight,i,issues; blank=1.0))
    end
end

function read_reserve_csv(path)
    return read_table(path,"reserve",SCHEMAS.reserve.required,ReserveRecord) do row,i,issues
        time = time_number(row,:time,i,issues)
        ReserveRecord(required_text(row,:sample_id,"sample",i,issues),time,
                      required_text(row,:condition,"condition",i,issues),
                      field_number(row,:response,i,issues),strip(field_text(row,:replicate)))
    end
end

function read_coupling_csv(path)
    return read_table(path,"coupling",SCHEMAS.coupling.required,CouplingIntervalRecord) do row,i,issues
        margin = field_number(row,:margin,i,issues)
        isfinite(margin) && margin <= 0 && push!(issues,ValidationIssue(i,"margin","margin must be positive"))
        CouplingIntervalRecord(required_text(row,:contrast,"contrast",i,issues),
                               field_number(row,:estimate,i,issues),field_number(row,:ci_low,i,issues),
                               field_number(row,:ci_high,i,issues),margin,
                               field_number(row,:rope_mass,i,issues; optional=true))
    end
end

validation_rows(issues) = [(; x.row,x.field,x.message) for x in issues]
