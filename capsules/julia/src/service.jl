export run_backend_operation, service_handler, serve_rhodyn

const ANALYSIS_ROUTES = Dict(
    "/schemas/validate"=>"validate", "/residence/score"=>"score_residence",
    "/coupling/decide"=>"decide_coupling", "/reserve/summarize"=>"summarize_reserve",
    "/models/compare"=>"compare_models", "/reports/markdown"=>"export_markdown",
)
const API_SOURCE = "api_payload"

function api_rows(rows)
    rows isa AbstractVector || throw(ArgumentError("rows must be a list of row dictionaries"))
    for (i,row) in enumerate(rows)
        row isa AbstractDict || throw(ArgumentError("rows[$(i-1)] must be a dictionary"))
    end
    return rows
end

rowfield(row,name,default=nothing)=haskey(row,name) ? row[name] : get(row,Symbol(name),default)
function csv_value(row,name)
    value=rowfield(row,name,missing)
    return isnothing(value) ? missing : value
end

function submitted_csv(kind,rows)
    schema=get(schema_specs(),kind,nothing)
    isnothing(schema) && throw(ArgumentError("unsupported table kind: $kind"))
    names=isempty(rows) ? Symbol[schema.required...;schema.optional...] :
        unique([Symbol(k) for row in rows for k in keys(row)])
    isempty(names) && return IOBuffer()
    content=IOBuffer()
    if isempty(rows)
        println(content,join(names,","))
    else
        values=[NamedTuple{Tuple(names)}(Tuple(csv_value(row,string(name)) for name in names)) for row in rows]
        CSV.write(content,values)
    end
    return seekstart(content)
end

function backend_csv_payload(kind,rows,signal_column)
    if !isempty(rows) && all(isempty,rows)
        schema=schema_specs()[kind]
        names=map(k->k==:signal ? Symbol(signal_column) : k,schema.required)
        return [],[ValidationIssue(0,string(field),"missing required $kind column") for field in names]
    end
    return cli_read(kind,submitted_csv(kind,rows),Dict("signal-column"=>signal_column))
end

function canonical_json(io, value)
    if value isa AbstractDict || value isa NamedTuple
        entries=sort!(collect(pairs(value));by=entry->string(first(entry)))
        print(io,'{')
        for (i,(key,val)) in enumerate(entries)
            i>1 && print(io,',')
            JSON3.write(io,string(key))
            print(io,':')
            canonical_json(io,val)
        end
        print(io,'}')
    elseif value isa AbstractVector || value isa Tuple
        print(io,'[')
        for (i,item) in enumerate(value)
            i>1 && print(io,',')
            canonical_json(io,item)
        end
        print(io,']')
    else
        JSON3.write(io,value)
    end
end

function content_digest(value)
    io=IOBuffer()
    canonical_json(io,value)
    return bytes2hex(SHA.sha256(take!(io)))
end

function job_metadata(operation,kind,rows,parameters)
    args=(;operation,kind,input_rows=length(rows),input_hash=content_digest(rows),parameters,
           software_version=string(Base.pkgversion(@__MODULE__)))
    id=content_digest((;encoding="rhodyn.julia.json.v1",args...))[1:20]
    return (;job_id=id,args...)
end

function report_from_rows(title,rows)
    isempty(rows) && return "# $title\n\nNo rows.\n"
    columns=collect(keys(first(rows)))
    escape_markup(x)=replace(string(x),'|' => "\\|",'\n'=>"<br>",'\r'=>"")
    row_line(xs)="| "*join(escape_markup.(xs)," | ")*" |"
    lines=["# $title","",row_line(columns),row_line(fill("---",length(columns)))]
    for row in rows
        cells=[rowfield(row,string(name),"") for name in columns]
        push!(lines,row_line([isnothing(x) ? "None" : string(x) for x in cells]))
    end
    return join(lines,"\n")*"\n"
end

api_float(x::Real)=Float64(x)
api_float(x::AbstractString)=parse(Float64,x)
api_float(x)=throw(ArgumentError("expected numeric parameter"))
api_int(x::Real)=trunc(Int,x)
api_int(x::AbstractString)=parse(Int,x)
api_int(x)=throw(ArgumentError("expected integer parameter"))
api_bool(x::Bool)=x
api_bool(x::Real)=!iszero(x)
api_bool(x::AbstractString)=!isempty(x)
api_bool(::Nothing)=false
api_bool(x)=throw(ArgumentError("expected Boolean parameter"))
required_parameter(params,k)=haskey(params,k) ? params[k] : throw(ArgumentError("missing required parameter '$k'"))

function backend_spec(operation,params)
    if operation=="score_residence"
        return "score-residence","trajectory",(;low=api_float(required_parameter(params,"low")),
            high=api_float(required_parameter(params,"high")),signal_column=string(get(params,"signal_column","signal")))
    elseif operation=="decide_coupling"
        return "decide-coupling","coupling",(;rope_threshold=api_float(get(params,"rope_threshold",0.95)))
    elseif operation=="summarize_reserve"
        return "summarize-reserve","reserve",(;floor=api_float(required_parameter(params,"floor")),
            ceiling=api_float(required_parameter(params,"ceiling")),baseline_points=api_int(get(params,"baseline_points",3)),
            normalize=api_bool(get(params,"normalize",true)))
    elseif operation=="compare_models"
        return "compare","endpoint",(;parameter_count=api_int(get(params,"parameter_count",1)))
    elseif operation=="validate"
        kind=string(get(params,"kind","trajectory"))
        haskey(schema_specs(),kind) || throw(ArgumentError("unsupported table kind: $kind"))
        p=kind=="trajectory" ? (;signal_column=string(get(params,"signal_column","signal"))) : (;)
        return "validate",kind,p
    elseif operation=="export_markdown"
        return "export-markdown","report",(;title=string(get(params,"title","RhoDyn report")))
    end
    known=sort!(collect(values(ANALYSIS_ROUTES)))
    throw(ArgumentError("unsupported backend operation $(repr(operation)); known operations are $(join(known,", "))"))
end

"""Execute one of the six analysis operations on submitted JSON-compatible rows."""
function run_backend_operation(operation::AbstractString,submitted_rows;parameters=Dict{String,Any}())
    rows=api_rows(submitted_rows)
    parameters isa AbstractDict || throw(ArgumentError("parameters must be an object"))
    command,kind,options=backend_spec(operation,parameters)
    job=job_metadata(operation,kind,rows,options)
    if operation=="export_markdown"
        return (;status="pass",job,markdown=report_from_rows(options.title,rows))
    end
    records,issues=backend_csv_payload(kind,rows,get(options,:signal_column,"signal"))
    status=isempty(issues) ? "pass" : "fail"
    if operation=="validate"
        return (;status,job,kind,schema=schema_specs()[kind],rows=length(records),issues=validation_rows(issues))
    end
    isempty(issues) || return (;status,job,issues=validation_rows(issues))
    return (;job,analysis_payload(command,records,API_SOURCE,options)...)
end

function submitted_parameters(payload,operation,generic)
    nested=get(payload,"parameters",nothing)
    (isnothing(nested) || nested isa AbstractDict) || throw(ArgumentError("parameters must be an object"))
    parameters=isnothing(nested) ? Dict{String,Any}() : Dict{String,Any}(string(k)=>v for (k,v) in pairs(nested))
    generic && return parameters
    fields=if operation=="validate"
        ("signal_column",)
    elseif operation=="score_residence"
        ("low","high","signal_column")
    elseif operation=="decide_coupling"
        ("rope_threshold",)
    elseif operation=="summarize_reserve"
        ("floor","ceiling","baseline_points","normalize")
    elseif operation=="compare_models"
        ("parameter_count",)
    else
        ("title",)
    end
    for field in fields
        haskey(payload,field) && (parameters[field]=payload[field])
    end
    operation=="validate" && (parameters["kind"]=get(payload,"kind","trajectory"))
    return parameters
end

function uploaded_csv_rows(body)
    text = String(copy(body))
    isvalid(text) || throw(ArgumentError("CSV upload must be UTF-8"))
    text = replace(text, r"^\ufeff" => ""; count=1)
    isempty(strip(text)) && throw(ArgumentError("CSV upload is empty"))
    table = CSV.File(IOBuffer(text); types=String, delim=',', ntasks=1)
    columns = propertynames(table)
    isempty(columns) && throw(ArgumentError("CSV upload must include a header row"))
    raw = [NamedTuple{Tuple(columns)}(Tuple(field_text(row,k) for k in columns))
           for row in table]
    return JSON3.read(JSON3.write(raw))
end

function upload_inputs(request)
    query = HTTP.queryparams(HTTP.URI(request.target))
    operation = get(query, "operation", "")
    text = get(query, "parameters_json", "")
    parameters = isempty(text) ? Dict{String,Any}() : JSON3.read(text)
    parameters isa AbstractDict || throw(ArgumentError("parameters_json must decode to a JSON object"))
    return operation, uploaded_csv_rows(request.body), parameters
end

function submitted_inputs(request, path, generic)
    payload = JSON3.read(request.body)
    payload isa AbstractDict || throw(ArgumentError("request body must be an object"))
    operation = generic ? string(get(payload, "operation", "")) : ANALYSIS_ROUTES[path]
    return operation, get(payload, "rows", nothing), submitted_parameters(payload, operation, generic)
end

json_response(code,data)=HTTP.Response(code,["Content-Type"=>"application/json; charset=utf-8"],JSON3.write(data))

"""HTTP handler for the local analysis API. Uses the same analysis functions as the CLI."""
function service_handler(request)
    path=first(split(request.target,'?';limit=2))
    if request.method=="GET" && path=="/health"
        return json_response(200,(;status="pass",software_version=string(Base.pkgversion(@__MODULE__)),
            durable_job_storage=false,retention_policy=nothing,service_limits=nothing,authentication_required=false))
    elseif request.method=="GET" && path=="/schemas"
        return json_response(200,(;status="pass",schemas=schema_specs()))
    end
    upload = path in ("/jobs/upload/run", "/jobs/upload/bundle")
    bundle = path in ("/jobs/bundle", "/jobs/upload/bundle")
    generic = path == "/jobs/run" || bundle
    (upload || generic || haskey(ANALYSIS_ROUTES,path)) || return json_response(404,(;detail="Not Found"))
    request.method=="POST" || return json_response(405,(;detail="Method Not Allowed"))
    bad_request = upload || bundle
    try
        operation, rows, parameters = upload ? upload_inputs(request) : submitted_inputs(request, path, generic)
        bad_request = bundle
        bundle && return bundle_response(build_analysis_bundle(operation,rows;parameters))
        result=run_backend_operation(operation,rows;parameters)
        return json_response(200,result)
    catch err
        if err isa ArgumentError || err isa SystemError || err isa CSV.Error ||
           err isa InexactError || err isa OverflowError
            # The Python synchronous analysis endpoints encode domain errors in JSON.
            return json_response(bad_request ? 400 : 200,(;status="fail",error=sprint(showerror,err)))
        end
        rethrow()
    end
end

serve_rhodyn(port::Integer=8000)=HTTP.serve(service_handler,"127.0.0.1",port)
