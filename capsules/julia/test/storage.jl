using Test, RhoDyn, HTTP, JSON3

@testset "Stored result and bundle survive a service restart" begin
    mktempdir() do directory
        rows = [Dict("label"=>"route report","value"=>"1")]
        submitted = (;operation="export_markdown",rows,parameters=(;title="Stored report"))
        headers = ["Content-Type"=>"application/json"]
        payload=JSON3.write(submitted)
        function with_http(action, store)
            handler = request -> service_handler(request;store)
            server=HTTP.serve!(handler,"127.0.0.1",0;listenany=true,verbose=-1)
            try
                action("http://127.0.0.1:$(HTTP.Servers.port(server))")
            finally
                close(server)
            end
        end
        job, zip = with_http(FileJobStore(directory;clock=()->42.0)) do base
            post(path, body) = HTTP.post(base*path,headers,body;retry=false,status_exception=false)
            get_path(path) = HTTP.get(base*path;retry=false,status_exception=false)
            first = post("/jobs/submit",payload)
            @test first.status==200
            data = JSON3.read(first.body)
            @test data.stored_job.stored_at_epoch==42.0
            @test length(data.stored_job.stored_files)==7
            @test JSON3.read(post("/jobs/submit",payload).body) == data
            @test JSON3.read(get_path("/jobs/summary").body).summary.job_count==1
            id=data.stored_job.job_id
            path="/jobs/"*id*"/bundle"
            @test get_path(path).body==post("/jobs/bundle",payload).body
            response=get_path(path)
            @test HTTP.header(response,"X-RhoDyn-Bundle-SHA256")==data.stored_job.bundle_sha256
            @test JSON3.read(get_path("/health").body).durable_job_storage
            @test !any(startswith(".rhodyn-stage-"),readdir(directory))
            data, response.body
        end
        with_http(FileJobStore(directory;clock=()->99.0)) do base
            path="/jobs/"*job.stored_job.job_id
            response=HTTP.get(base*path*"/result";retry=false)
            @test JSON3.read(response.body).result == job.result
            @test HTTP.get(base*path*"/bundle";retry=false).body == zip
            @test JSON3.read(HTTP.get(base*path;retry=false).body).stored_job.stored_at_epoch==42.0

            query = HTTP.URI(;query=["operation"=>"export_markdown","parameters_json"=>"{\"title\":\"Upload\"}"]).query
            uploaded=HTTP.post(base*"/jobs/upload/submit?"*query,["Content-Type"=>"text/csv"],
                "label,value\nlocal,2\n";retry=false)
            @test JSON3.read(uploaded.body).result.status=="pass"
            @test length(JSON3.read(HTTP.get(base*"/jobs";retry=false).body).jobs)==2
            dry = JSON3.read(HTTP.post(base*"/jobs/prune",headers,"{\"dry_run\":true}";retry=false).body)
            @test dry.prune.dry_run && isempty(dry.prune.removed_jobs)
        end
        store=FileJobStore(directory)
        id=job.stored_job.job_id
        @test_throws ArgumentError job_result(store,"../other")
        append_path=joinpath(directory,id,"bundle.zip")
        open(io->write(io,"changed"), append_path, "a")
        @test_throws ArgumentError read_job_bundle(store,id)
        write(joinpath(directory,id,"result.json"), "{}")
        @test_throws ArgumentError job_result(store,id)
    end
    @test service_handler(HTTP.Request("GET","/jobs")).status==503
    @test service_handler(HTTP.Request("GET","/jobs/submit")).status==405
    @test service_handler(HTTP.Request("GET","/unexpected")).status==404
end

@testset "Retention uses age, count, byte caps and deterministic ties" begin
    mktempdir() do directory
        now=Ref(0.0)
        store=FileJobStore(directory;clock=()->now[])
        save(value) = submit_job!(store,"export_markdown",[Dict("value"=>value)]).metadata
        a=save("a")
        now[]=10.0
        b=save("b")
        c=save("c")
        smallest, largest = sort([b.job_id,c.job_id])
        policy=JobRetentionPolicy(max_jobs=1,max_age_seconds=10.0)
        dry=prune_jobs!(store;retention_policy=policy,dry_run=true)
        @test dry.removed_jobs==sort([a.job_id,smallest])
        @test dry.kept_jobs==[largest]
        @test length(list_jobs(store))==3
        @test length(prune_jobs!(store;retention_policy=JobRetentionPolicy(max_age_seconds=10.0),
                                now_epoch=10.0,dry_run=true).kept_jobs)==3
        byte_policy=JobRetentionPolicy(max_bytes=only(job.bundle_bytes for job in (b,c) if job.job_id==largest))
        @test prune_jobs!(store;retention_policy=byte_policy,dry_run=true).kept_jobs==[largest]
        actual=prune_jobs!(store;retention_policy=policy)
        @test actual.removed_jobs==dry.removed_jobs
        @test actual.kept_jobs==dry.kept_jobs
        @test_throws KeyError job_metadata(store,a.job_id)
        strict=FileJobStore(directory;retention_policy=JobRetentionPolicy(max_jobs=0))
        job=submit_job!(strict,"export_markdown",[Dict("label"=>"transient")])
        @test job.result.status=="pass"
        @test isempty(list_jobs(strict))
    end
end

@testset "Optional local API access and limits" begin
    key="test-only-token"
    limits=BackendServiceLimits(max_rows=1,max_upload_bytes=12)
    call(req) = service_handler(req;limits,api_keys=(key,))
    public_health=JSON3.read(call(HTTP.Request("GET","/health")).body)
    @test public_health.authentication_required
    @test public_health.service_limits.max_upload_bytes==12
    @test call(HTTP.Request("GET","/schemas")).status==200

    payload=JSON3.write((;operation="export_markdown",rows=[(;x=1),(;x=2)]))
    no_key=call(HTTP.Request("POST","/jobs/run",[],payload))
    @test no_key.status==401 && HTTP.header(no_key,"WWW-Authenticate")=="Bearer"
    @test call(HTTP.Request("POST","/jobs/run",["Authorization"=>"Bearer $key"],payload)).status==413
    @test call(HTTP.Request("POST","/jobs/upload/run?operation=export_markdown",
        ["X-RhoDyn-API-Key"=>key], "label,value\nA,B\n")).status==413
    allowed=call(HTTP.Request("POST","/jobs/run",["X-RhoDyn-API-Key"=>key],
        JSON3.write((;operation="export_markdown",rows=[(;x=1)]))))
    @test allowed.status==200 && JSON3.read(allowed.body).status=="pass"
end
