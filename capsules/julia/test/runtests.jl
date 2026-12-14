using Test, RhoDyn

@testset "Left hold and trajectory identity" begin
    sample(t,x; rep="first") = Observation("condition", rep, "cell", t, x)
    trace = [sample(5,2), sample(0,1), sample(2,0), sample(6,1), sample(9,8)]
    window = ResidenceWindow(1,2)
    s = score_trace(trace, window)
    @test s.max_signal == 8
    @test s.residence_time == 6
    @test s.residence_fraction ≈ 2/3
    @test getproperty.(s.segments,:duration) == [2,4]
    @test getproperty.(s.segments,:end) == [2,9]
    @test_throws ArgumentError score_trace([trace; sample(9,1)], window)
    @test_throws ArgumentError score_trace([trace; sample(11,1;rep="second")], window)
    valid, excluded = score_records([trace; sample(0,1;rep="second")], window)
    @test length(valid) == length(excluded) == 1
    @test excluded[1].replicate == "second"
    @test_throws ArgumentError score_records([sample(0,1)], window)
    @test_throws ArgumentError ResidenceWindow(2,1)
    @test_throws ArgumentError ResidenceWindow(0,Inf)
end

@testset "Both lists may tie" begin
    @test joint_exchange_bounds([1,0,0,0],[4,3,2,1],2) == (minimum=0,maximum=1)
    @test joint_exchange_bounds([1,1,1],[1,1,1],2) == (minimum=0,maximum=1)
end

rows(folder, dataset, kind) = split.(readlines(joinpath(folder,"$dataset-$kind.tsv"))[2:end], '\t'; keepempty=true)
if haskey(ENV,"RHODYN_RC5_FIXTURES")
    @testset "Frozen rc5 public cohorts" begin
        folder = ENV["RHODYN_RC5_FIXTURES"]
        for (dataset, lower, count) in (("erk", .7623, 180), ("drg", 10, 360))
            data = [Observation(r[1],r[2],r[3],parse(Float64,r[4]),parse(Float64,r[5])) for r in rows(folder,dataset,"input")]
            scores, excluded = score_records(data, ResidenceWindow(lower,1e12))
            @test isempty(excluded)
            @test length(scores) == count
            lookup = Dict((s.condition,s.replicate,s.cell_id) => s for s in scores)
            for r in rows(folder,dataset,"scores")
                s = lookup[Tuple(r[1:3])]
                @test s.n_points == parse(Int,r[4])
                for (j, f) in enumerate((:residence_time,:residence_fraction,:total_time,:mean_signal,:max_signal,:min_signal))
                    @test isapprox(getproperty(s,f), parse(Float64,r[j+4]); atol=1e-10,rtol=0)
                end
                expected = isempty(r[11]) ? [] : split(r[11],',')
                @test length(s.segments) == length(expected)
                for (segment, values) in zip(s.segments, expected)
                    @test all(isapprox.(collect(segment), parse.(Float64,split(values,':')); atol=1e-10,rtol=0))
                end
            end
            rank = shortlist(scores; digits=6)
            membership = rows(folder,dataset,"membership")
            @test rank.peak_list == Set(Tuple(r[1:3]) for r in membership if r[4]=="1")
            @test rank.residence_list == Set(Tuple(r[1:3]) for r in membership if r[5]=="1")
            @test [rank.identifier_order_discordance, rank.admissible_discordance_minimum,
                   rank.admissible_discordance_maximum] == parse.(Int,only(rows(folder,dataset,"discordance")))
        end
    end
end

@testset "Sensitivity, reserve and paired endpoints" begin
    w = residence_window_grid(low_min=0,low_max=1,high_min=1,high_max=2,steps=2)
    @test length(w) == 3
    data = [Observation("x","r","c",0,1), Observation("x","r","c",1,2), Observation("x","r","c",3,3)]
    result = window_sensitivity(data,w;min_residence_fraction=0.5)
    @test result.qualifying_window_count == 2
    @test ff_over_f0([1,3,6], 2) == [0.5,1.5,3.0]
    @test reserve_coordinate([1,3];floor=0,ceiling=4) == 0.25
    @test endpoint_sums([5,2,2,2],[4,6,1,3],3) == (minimum=8,maximum=13)
end
