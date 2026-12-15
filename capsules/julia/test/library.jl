using Test, RhoDyn, JSON3

@testset "Public Julia result constructors and analysis entry points" begin
    rows = [Dict("condition"=>"c", "cell_id"=>"001", "time"=>0, "signal"=>1),
            Dict("condition"=>"c", "cell_id"=>"001", "time"=>1, "signal"=>0)]
    summary = score_residence_table(rows;low=1,high=2)
    @test summary.status=="pass"
    @test only(summary.summaries).residence_fraction==1
    @test validate_table("trajectory",rows).rows==2
    @test compare_endpoint_models([Dict("model"=>"fit","endpoint"=>"e","observed"=>10,"predicted"=>9)]).typed_result.best_model=="fit"
    @test occursin("One",export_markdown_report("One",[Dict("x"=>1)]).markdown)

    decision=one_sample_tost([0.0,0.01,-0.01,0.02],0.2;prefer_scipy=false)
    typed=coupling_result_from_tost("a",decision;source="synthetic",parameters=(;alpha=0.05))
    @test typed.provenance.source=="synthetic" && typed.method=="normal_approximation"
    @test typed.p_tost==decision.p_tost && typed.decision_rule=="welch_tost_interval_rope"
    @test typed.se==decision.se

    records = [Observation("c","001","valid",1,2),Observation("c","002","singleton",0,1),
               Observation("c","001","valid",0,1)]
    windows = [ResidenceWindow(1,1),ResidenceWindow(2,2)]
    @test length(group_trajectories(records))==2
    curve=only(score_records_window_sensitivity(records,windows;parameters=(;declared_grid="example")))
    @test curve.group.cell_id=="valid" && curve.group.replicate=="001"
    @test curve.provenance.parameters["declared_grid"]=="example"
    @test [x.residence_fraction for x in curve.points] == [1,0]
    mktempdir() do directory
        filename=joinpath(directory,"curve.json")
        @test write_json_report(filename,curve)==filename
        @test JSON3.read(read(filename)).group.cell_id=="valid"
    end
end

@testset "CLI optional Julia dependencies" begin
    output = IOBuffer()
    @test RhoDyn.run_cli(["extras"]; output) == 0
    payload = JSON3.read(take!(output))
    @test payload.status == "pass"
    plots = only(payload.extras)
    @test plots.name == "plots"
    @test plots.packages == ["CairoMakie"]
    @test plots.environment == "capsules/julia/diagnostics"
    @test plots.discoverable == (Base.find_package("CairoMakie") !== nothing)
    @test !plots.loaded
    @test RhoDyn.run_cli(["extras", "unexpected.csv"]; output) != 0
end
