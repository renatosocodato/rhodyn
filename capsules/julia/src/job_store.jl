export FileJobStore, JobRetentionPolicy, submit_job!, job_metadata,
       job_result, read_job_bundle, list_jobs, storage_summary, prune_jobs!

const JOB_STORE_FORMAT = "rhodyn.file_job_store.v1"
const JOB_ID_PATTERN = r"\A[0-9a-f]{20}\z"
const JOB_MEMBERS = ("bundle_manifest.json"=>"manifest.json", "input_rows.csv"=>"input_rows.csv",
                     "parameters.json"=>"parameters.json", "report.md"=>"report.md",
                     "result.json"=>"result.json", "result_rows.csv"=>"result_rows.csv")

Base.@kwdef struct JobRetentionPolicy
    max_jobs::Union{Nothing,Int} = nothing
    max_bytes::Union{Nothing,Int} = nothing
    max_age_seconds::Union{Nothing,Float64} = nothing
end

policy_fields(::Nothing) = nothing
policy_fields(p::JobRetentionPolicy) = (; p.max_jobs, p.max_bytes, p.max_age_seconds)
retention_enabled(policy) = !isnothing(policy) && any(!isnothing, values(policy_fields(policy)))

struct FileJobStore{F}
    root::String
    retention_policy::Union{Nothing, JobRetentionPolicy}
    clock::F
    lock::ReentrantLock
end

"""Create a handle to an optional local result store. Use one service instance per store."""
function FileJobStore(root::AbstractString; retention_policy=nothing, clock=time)
    isempty(root) && throw(ArgumentError("job store directory is empty"))
    return FileJobStore(abspath(root), retention_policy, clock, ReentrantLock())
end

function stored_job_path(store, id::AbstractString)
    occursin(JOB_ID_PATTERN, id) || throw(ArgumentError("invalid stored job identifier"))
    path = joinpath(store.root, id)
    islink(path) && throw(ArgumentError("invalid stored job directory"))
    return path
end

function job_file(store, id, filename)
    path = joinpath(stored_job_path(store, id), filename)
    isfile(path) && !islink(path) || throw(KeyError("stored job file not found: $id"))
    return path
end

function job_metadata(store::FileJobStore, id::AbstractString)
    return lock(store.lock) do
        metadata = JSON3.read(read(job_file(store,id,"job.json")))
        metadata isa AbstractDict || throw(ArgumentError("stored job metadata must be an object"))
        get(metadata,"job_id",nothing) == id || throw(ArgumentError("stored job identifier mismatch"))
        get(metadata,"store_format",nothing) == JOB_STORE_FORMAT || throw(ArgumentError("invalid job store format"))
        timestamp = get(metadata,"stored_at_epoch",nothing)
        timestamp isa Real && isfinite(timestamp) || throw(ArgumentError("invalid stored job timestamp"))
        size = get(metadata,"bundle_bytes",nothing)
        size isa Integer && size >= 0 || throw(ArgumentError("invalid stored job bundle size"))
        metadata
    end
end

function job_result(store::FileJobStore, id::AbstractString)
    return lock(store.lock) do
        metadata = job_metadata(store,id)
        bytes = read(job_file(store,id,"result.json"))
        expected = only(row.sha256 for row in metadata.stored_files if row.path == "result.json")
        bytes2hex(SHA.sha256(bytes)) == expected || throw(ArgumentError("stored job result hash mismatch"))
        JSON3.read(bytes)
    end
end

function read_job_bundle(store::FileJobStore, id::AbstractString)
    return lock(store.lock) do
        metadata = job_metadata(store,id)
        data = read(job_file(store,id,"bundle.zip"))
        hash = bytes2hex(SHA.sha256(data))
        hash == metadata.bundle_sha256 || throw(ArgumentError("stored job bundle hash mismatch"))
        # Derive the HTTP file name from validated identifiers.
        operation = metadata.operation
        operation in values(ANALYSIS_ROUTES) || throw(ArgumentError("invalid stored job operation"))
        (;filename="rhodyn_$(operation)_$(id).zip",content_type="application/zip",data,sha256=hash)
    end
end

"""List complete jobs in job identifier order."""
function list_jobs(store::FileJobStore)
    return lock(store.lock) do
        isdir(store.root) || return []
        jobs = []
        for id in readdir(store.root)
            occursin(JOB_ID_PATTERN,id) || continue
            try
                push!(jobs,job_metadata(store,id))
            catch error
                error isa Union{KeyError,ArgumentError} || rethrow()
            end
        end
        jobs
    end
end

function storage_summary(store::FileJobStore)
    jobs=list_jobs(store)
    return (;store_format=JOB_STORE_FORMAT,storage_backend="filesystem",job_count=length(jobs),
            total_bundle_bytes=sum((job.bundle_bytes for job in jobs);init=0),
            retention_policy=policy_fields(store.retention_policy),job_ids=[job.job_id for job in jobs])
end

function retention_view(jobs, policy, now)
    oldest = sort(jobs; by=job -> (job.stored_at_epoch, job.job_id))
    remaining = isnothing(policy.max_age_seconds) ? oldest :
        filter(job -> now - job.stored_at_epoch <= policy.max_age_seconds, oldest)
    max_jobs = policy.max_jobs
    # Match the archived behavior of ignoring negative count or byte caps.
    skip = isnothing(max_jobs) || max_jobs < 0 ? 0 : max(length(remaining)-max_jobs, 0)
    max_bytes = policy.max_bytes
    if !isnothing(max_bytes) && max_bytes >= 0
        total = sum((job.bundle_bytes for job in @view remaining[skip+1:end]); init=0)
        while total > max_bytes
            skip += 1
            total -= remaining[skip].bundle_bytes
        end
    end
    kept = [job.job_id for job in @view remaining[skip+1:end]]
    removed = sort!(setdiff([job.job_id for job in oldest],kept))
    return (;removed, kept)
end

"""Apply retention by age, then count, then ZIP bytes. Dry runs leave the store intact."""
function prune_jobs!(store::FileJobStore; retention_policy=store.retention_policy, now_epoch=nothing, dry_run=false)
    return lock(store.lock) do
        jobs = list_jobs(store)
        common = (;status="pass",dry_run,retention_policy=policy_fields(retention_policy))
        if !retention_enabled(retention_policy)
            return (;common...,removed_jobs=String[],kept_jobs=[job.job_id for job in jobs],
                    reason="no retention limits configured")
        end
        now = isnothing(now_epoch) ? store.clock() : Float64(now_epoch)
        isfinite(now) || throw(ArgumentError("storage clock must be finite"))
        plan = retention_view(jobs,retention_policy,now)
        if !dry_run
            for id in plan.removed
                mktempdir(store.root;prefix=".rhodyn-prune-") do retired
                    Base.Filesystem.rename(stored_job_path(store,id),joinpath(retired,id))
                end
            end
        end
        kept = dry_run ? plan.kept : [job.job_id for job in list_jobs(store)]
        return (;common...,removed_jobs=plan.removed,kept_jobs=kept)
    end
end

function extract_stored_payloads(bundle)
    archive=ZipArchives.ZipReader(bundle.data)
    return [name=>ZipArchives.zip_readentry(archive, member) for (name,member) in JOB_MEMBERS]
end

"""Submit one locally computed job and atomically publish its complete directory."""
function submit_job!(store::FileJobStore, operation::AbstractString, rows; parameters=Dict{String,Any}())
    bundle=build_analysis_bundle(operation,rows;parameters)
    id=bundle.manifest.job.job_id
    return lock(store.lock) do
        target=stored_job_path(store,id)
        policy=store.retention_policy
        retention_enabled(policy) && prune_jobs!(store)
        if ispath(target)
            metadata=job_metadata(store,id)
            metadata.bundle_sha256==bundle.sha256 || throw(ArgumentError("stored job $id has a conflicting bundle hash"))
            read_job_bundle(store,id)
            return (;metadata,result=job_result(store,id))
        end
        now = Float64(store.clock())
        isfinite(now) || throw(ArgumentError("storage clock must be finite"))
        extracted = extract_stored_payloads(bundle)
        files = [extracted; "bundle.zip"=>bundle.data]
        stored_files = [(; path,bytes=length(data),sha256=bytes2hex(SHA.sha256(data))) for (path,data) in files]
        result = JSON3.read(only(bytes for (name,bytes) in extracted if name=="result.json"))
        metadata = (;store_format=JOB_STORE_FORMAT,job_id=id,operation,status=result.status,
            job=bundle.manifest.job,bundle_filename=bundle.filename,bundle_sha256=bundle.sha256,
            bundle_bytes=length(bundle.data),stored_at_epoch=now,retention_policy=policy_fields(policy),stored_files,
            interpretation_boundary="Stored jobs preserve submitted rows, declared parameters, exact result JSON, " *
            "and the downloadable bundle. Reading a stored job does not re-run analysis or " *
            "upgrade a result into a biological mechanism.")
        mkpath(store.root)
        mktempdir(store.root;prefix=".rhodyn-stage-") do staging
            for (file,data) in files
                write(joinpath(staging,file),data)
            end
            write(joinpath(staging,"job.json"),bundle_json_text(metadata;newline=true))
            Base.Filesystem.rename(staging,target)
        end
        retention_enabled(policy) && prune_jobs!(store)
        return (;metadata,result)
    end
end
