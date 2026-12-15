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
        lean_rows = get(ENV, "RHODYN_LEAN_RANK_KEYS", nothing)
        certification_rows = String[]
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

            # Match the table components issued to Lean's exact count model.
            duration = [RhoDyn.decimal_round(s.residence_fraction, 6) for s in scores]
            peak = [s.max_signal for s in scores]
            places = cld(count, 4)
            a, b = RhoDyn.cutoff_sets(duration, places), RhoDyn.cutoff_sets(peak, places)
            excluded_a, excluded_b = .!(a.fixed .| a.tied), .!(b.fixed .| b.tied)
            # Compare at the declared ranking precision without first casting the exact fraction to Float64.
            groups, _ = RhoDyn.ordered_trajectory_groups(data)
            scale = big(10)^6
            exact_scores = [score_exact_trace(getproperty.(trace, :time), getproperty.(trace, :signal), lower, 1e12)
                            for trace in (groups[(s.condition, s.replicate, s.cell_id)] for s in scores)]
            exact_duration = [round(BigInt, s.residence_fraction * scale) for s in exact_scores]
            if lean_rows !== nothing
                for (score, exact_score, key) in zip(scores, exact_scores, exact_duration)
                    trace = groups[(score.condition, score.replicate, score.cell_id)]
                    lattice = exact_trace_ticks(getproperty.(trace, :time), getproperty.(trace, :signal), lower, 1e12)
                    fraction = exact_score.residence_fraction
                    push!(certification_rows, join((dataset, score.condition, score.replicate,
                        score.cell_id, lattice.low, lattice.high, lattice.time_scale, lattice.signal_scale,
                        join(lattice.ticks, ','),
                        join(lattice.signals, ','), numerator(fraction), denominator(fraction),
                        numerator(exact_score.max_signal), denominator(exact_score.max_signal), key), '\t'))
                end
            end
            @test exact_duration == round.(BigInt, duration .* scale)
            @test [s.max_signal for s in exact_scores] == Rational{BigInt}.(peak)
            @test RhoDyn.cutoff_sets(exact_duration, places) == a
            @test RhoDyn.cutoff_sets([s.max_signal for s in exact_scores], places) == b
            @test (sum(a.fixed), sum(a.tied), a.slots) ==
                (dataset == "erk" ? (44, 2, 1) : (74, 286, 16))
            @test joint_exchange_bounds(exact_duration, [s.max_signal for s in exact_scores], places) ==
                joint_exchange_bounds(duration, peak, places)
            certificate = cutoff_stability(exact_duration .// scale, duration, places)
            @test !certificate.stable
            @test dataset == "drg" ? iszero(certificate.separation) : certificate.separation < 0
            capacity = (a.slots, b.slots, sum(a.tied .& b.fixed), sum(a.fixed .& b.tied),
                        sum(a.tied .& b.tied), sum(a.tied .& excluded_b), sum(excluded_a .& b.tied),
                        sum(a.fixed .& b.fixed), sum(a.fixed .& excluded_b))
            if dataset == "drg"
                @test capacity == (16, 1, 15, 0, 1, 270, 0, 74, 0)
                @test joint_exchange_bounds(duration, peak, places) == (minimum=0, maximum=16)
            else
                @test capacity == (1, 1, 0, 1, 0, 2, 0, 33, 10)
                @test joint_exchange_bounds(duration, peak, places) == (minimum=11, maximum=11)
            end
        end
        if lean_rows !== nothing
            write(lean_rows, join(certification_rows, "\n") * "\n")
        end
    end
end

@testset "Exact scoring and affine time scales" begin
    ticks = exact_trace_ticks([1//10, -1//5, 0//1, 3//10], [2, 1, 1, 5], 1, 1)
    @test ticks.ticks == [0, 2, 3, 5]
    @test ticks.time_scale == 10
    @test ticks.origin == -1//5
    @test ticks.signals == [1, 1, 2, 5]

    exact = score_exact_trace([1//10, -1//5, 0//1, 3//10], [2, 1, 1, 5], 1, 1)
    @test exact.residence_fraction == 3//5
    @test exact.segments == [(; start=-1//5, var"end"=1//10, duration=3//10)]
    @test exact.max_signal == 5
    @test isempty(score_exact_trace([0,1], [1,1], 2, 2).segments)

    scaled = score_exact_trace([11//10, -1//10, 7//10, 19//10], [8, 5, 5, 17], 5, 5)
    @test scaled.residence_fraction == exact.residence_fraction
    @test scaled.residence_time == 4 * exact.residence_time
    @test scaled.segments[1].duration == 4 * exact.segments[1].duration

    # A finite Float64 example in which subtraction and the final rounding can each lose the distinction.
    times = [0.0, 1.0, 2.0^54]
    a = score_exact_trace(times, [0, 1, 1], 1, 1)
    b = score_exact_trace(times, [1, 1, 1], 1, 1)
    @test a.residence_fraction == (big(2)^54 - 1) // big(2)^54
    @test a.residence_fraction < b.residence_fraction
    @test joint_exchange_bounds([a.residence_fraction,b.residence_fraction], [1,2], 1) ==
        (minimum=0, maximum=0)
    @test Float64(a.residence_fraction) == Float64(b.residence_fraction) == 1.0
    @test score_trace([Observation("c","r","i",x,y) for (x,y) in zip(times,[0,1,1])],
        ResidenceWindow(1,1)).residence_fraction == 1.0

    @test_throws ArgumentError exact_trace_ticks([0.0,Inf], [0,1], 0,1)
    @test_throws ArgumentError exact_trace_ticks([0,0], [1,1], 0,1)
    @test_throws ArgumentError exact_trace_ticks([0,1], [1], 0,1)
    @test_throws ArgumentError exact_trace_ticks([0,1], [1,1], 2,1)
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

@testset "Passage, interval decisions and fit summaries" begin
    @test first_passage_time([0,2,4], [1,3,2], 3) == 2
    @test first_passage_time([0,2,4], [3,2,0], 2; direction=:below) == 2
    @test isnothing(first_passage_time([0,2], [1,3], 4))
    @test first_passage_time([0, 5], [0, 2], 1) == 5
    @test first_passage_time([0, 2, 4], [3, 11, 7], 11) ==
        first_passage_time([0, 2, 4], [1, 3, 2], 3)
    @test first_passage_time([0, 2, 4], [1, 3, 2], 1) <
        first_passage_time([0, 2, 4], [1, 3, 2], 3)
    offset = 2.0^53
    @test first_passage_time([0, 1], [0.0, 1.0], 1.0) == 1
    @test first_passage_time([0, 1], [0.0, 1.0] .+ offset, 1.0 + offset) == 0
    @test_throws ArgumentError first_passage_time([0], [1,2], 1)
    @test equivalence_from_interval(0,-0.5,0.5,0.5).interval_inside_margin
    @test !equivalence_from_interval(0,-0.6,0.5,0.5).interval_inside_margin
    @test rope_decision([-1.0, -0.5, 0, 0.5, 1.0], 0.5).rope_mass == 0.6
    @test pearson_correlation([1,2,3], [3,2,1]) ≈ -1
    rows = [EndpointRecord("shifted","a",2,3,4), EndpointRecord("exact","a",2,2)]
    @test residual_sum_squares(rows) == 4
    @test getproperty.(rank_model_fits(rows), :model) == ["exact","shifted"]
    @test fit_model_rows(rows[1:1]).rmse == 1

    floored = [EndpointRecord("wide", "e", 0, 2.0e-7),
               EndpointRecord("narrow", "e", 0, 1.0e-7)]
    fits = rank_model_fits(floored)
    @test fits[1].bic == fits[2].bic
    @test getproperty.(fits, :model) == ["narrow", "wide"]

    zero_weight = fit_model_rows([EndpointRecord("zero", "e", 0, 1, 0)])
    @test (zero_weight.n, zero_weight.rss, zero_weight.rmse) == (1, 0, 1)
    signed_weights = fit_model_rows([EndpointRecord("signed", "a", 0, 1, 1),
                                     EndpointRecord("signed", "b", 0, 1, -1)])
    @test (signed_weights.rss, signed_weights.rmse) == (0, 1)
end

@testset "Exhaustive ties for four identities" begin
    scores = [collect(tuple) for tuple in Iterators.product(ntuple(_ -> 0:2, 4)...)]
    for k in 1:4
        masks = filter(mask -> count_ones(mask) == k, 0:15)
        permissible(values) = filter(masks) do mask
            chosen = [values[i] for i in 1:4 if mask & (1 << (i-1)) != 0]
            other = [values[i] for i in 1:4 if mask & (1 << (i-1)) == 0]
            isempty(other) || minimum(chosen) >= maximum(other)
        end
        choices = permissible.(scores)
        for (i,a) in enumerate(scores), (j,b) in enumerate(scores)
            exchanges = (count_ones(u & ~v) for u in choices[i] for v in choices[j])
            lo, hi = extrema(exchanges)
            @test joint_exchange_bounds(a,b,k) == (minimum=lo, maximum=hi)
            totals = (sum(b[id] for id in 1:4 if u & (1 << (id-1)) != 0) for u in choices[i])
            lo, hi = extrema(totals)
            @test endpoint_sums(a,b,k) == (minimum=lo, maximum=hi)
        end
    end
end

@testset "Grouped resampling and equivalence" begin
    sample = [0.0,0.0,9.0]
    labels = ["a","a","b"]
    result = bootstrap_interval(sample; group_labels=labels, n_resamples=512, seed=7)
    @test result.interval.estimate == 3.0
    @test Set(result.distribution) == Set([0.0,3.0,9.0])
    @test result.diagnostics.unit_count == 2
    @test result.distribution == bootstrap_interval(sample; group_labels=labels, n_resamples=512, seed=7).distribution
    lengths = bootstrap_interval(sample; statistic=length,group_labels=labels,n_resamples=512,seed=7)
    @test Set(lengths.distribution) == Set([2,3,4])
    @test (result.interval.lower, result.interval.upper) == (0,9)
    stats = permutation_test(sample, [0.0,0.0]; group_labels_a=labels, group_labels_b=["a","c"], seed=8)
    @test (stats.n_units_a,stats.n_units_b,stats.observed) == (2,2,4.5)
    @test Set(stats.null_distribution) == Set([-4.5,4.5])
    @test stats.p_value == 1
    tail = permutation_test(sample, [0.,0.]; group_labels_a=labels,group_labels_b=["a","c"],seed=8,alternative="greater")
    @test tail.null_distribution == stats.null_distribution
    @test tail.p_value == (count(>=(tail.observed), tail.null_distribution)+1)/1001
    @test_throws ArgumentError permutation_test(sample,[0.,0.];group_labels_a=labels)
    @test_throws ArgumentError bootstrap_interval(sample; group_labels=["a"])
    @test_throws ArgumentError bootstrap_interval([NaN,0])
    @test_throws ArgumentError bootstrap_interval(sample; n_resamples=0)

    x = [-.4,-.23,-.1,.02,.08,.2,.3,.38]
    y = [-.36,-.16,-.02,.08,.14,.15,.22]
    # Frozen rc5 Python oracles, using SciPy t and statistics.NormalDist respectively.
    for (pref, expected_one, expected_welch) in (
        (true, (-0.14710499780689637, 0.20960499780689637, 0.012259673115969502),
               (-0.19203509117520037, 0.24024937688948608, 0.020834105467865082)),
        (false, (-0.12359597168144545, 0.18609597168144545, 0.0021531911297716032),
                (-0.1764414502550974, 0.2246557359693831, 0.01182370137436323)))
        one = one_sample_tost(x,.3; prefer_scipy=pref)
        welch = two_sample_welch_tost(x,y,.3; prefer_scipy=pref)
        for (calculated, reference) in ((one,expected_one),(welch,expected_welch))
            @test all(isapprox.((calculated.ci_low,calculated.ci_high,calculated.p_tost),reference; atol=1e-10,rtol=0))
            @test calculated.passes
        end
        @test welch.df ≈ 12.828175810581433
    end
    @test !one_sample_tost(x,.3;rope_samples=[0.,1.]).passes
    @test_throws ArgumentError one_sample_tost([1.,1.],0.5)
    @test_throws ArgumentError two_sample_welch_tost([1.,1.],[2.,2.],0.5)
end

mutable struct ReplayUniform
    values::Vector{Float64}
    next::Int
end
ReplayUniform(values) = ReplayUniform(values,1)
function Base.rand(rng::ReplayUniform)
    x = rng.values[rng.next]
    rng.next += 1
    return x
end

@testset "Deterministic and stochastic dynamics" begin
    initial = Dict("x"=>0.0,"y"=>0.0)
    birth = Reaction("birth",Dict("x"=>1.0),_ -> 2.0)
    product = Reaction("product",Dict("y"=>1.0),s -> s["x"])
    silent = Reaction("silent",Dict("x"=>99.0),_ -> 0.0)
    direct = RhoDyn.gillespie_path(initial,[birth,product],0.15,ReplayUniform([0.5,0.1]))
    @test direct[end][1] ≈ log(2)/2
    @test direct[end][2]["x"] == 1
    @test length(gillespie(initial,[silent];duration=5,seed=1)) == 1
    @test RhoDyn.gillespie_path(initial,[silent,birth],0.15,ReplayUniform([0.5,0.0]))[end][2]["x"] == 1
    uniforms = [0.8,0.4,0.2,0.8,0.4,0.2]
    leaps = RhoDyn.tau_leap_path(initial,[birth,product],0.5,1.0,ReplayUniform(uniforms))
    reversed_order = RhoDyn.tau_leap_path(initial,[product,birth],0.5,1.0,ReplayUniform(uniforms))
    @test leaps[end] == (1.0,Dict("x"=>2.0,"y"=>2.0))
    @test reversed_order[end] == (1.0,Dict("x"=>2.0,"y"=>0.0))
    @test tau_leap(initial,[birth,product];duration=2,tau=0.5,seed=1) ==
        tau_leap(initial,[birth,product];duration=2,tau=0.5,seed=1)
    @test first(leaps)[2] == initial
    rng = RhoDyn.resampling_rng(8)
    @test RhoDyn.poisson_count(1e-20,rng) >= 0
    fast = Reaction("fast",Dict("x"=>1.0),_ -> 100_000.0)
    _, final = last(tau_leap(initial,[fast];duration=1,tau=1,seed=8))
    # Less than six standard deviations from the analytic mean.
    @test abs(final["x"]-100_000) < 6*sqrt(100_000)
    @test_throws ArgumentError tau_leap(initial,[birth];duration=1,tau=0)
    @test_throws ArgumentError gillespie(initial,[birth];duration=Inf)
    @test eltype(simulate_controller()) <: NamedTuple
    @test length(simulate_controller(duration=0.3,dt=0.1)) == 3
    if haskey(ENV,"RHODYN_RC5_FIXTURES")
        folder = ENV["RHODYN_RC5_FIXTURES"]
        for (name, observed) in (
            ("default",simulate_controller()),
            ("nonintegral",simulate_controller(duration=0.3,dt=0.1)),
            ("clipped",simulate_controller(duration=3,dt=1,initial_reserve=1.5,
                        params=ControllerParams(reserve_recovery=0,reserve_decay=10))))
            expected = rows(folder,"controller",name)
            @test length(observed) == length(expected)
            for (record, reference) in zip(observed,expected)
                @test all(isapprox.(collect(values(record)),parse.(Float64,reference); atol=1e-12,rtol=0))
            end
        end
        for (name, observed) in (("direct",direct),("tau",leaps))
            expected = rows(folder,"stochastic",name)
            @test length(observed) == length(expected)
            for ((time, state), reference) in zip(observed,expected)
                @test all(isapprox.([time,state["x"],state["y"]],parse.(Float64,reference); atol=1e-12,rtol=0))
            end
        end
    end
end

@testset "CTC tracks and TIFF masks" begin
    @test ctc_track_cell_id(" 03 ";sequence=" 00 ") == "sequence_00_track_03"
    @test ctc_sequence_replicate("r";sequence="00") == "r_sequence_00"
    track = [CtcFeatureRecord("1",4,3.,4.,5.,nothing,"00"),
             CtcFeatureRecord("1",2,0.,0.,5.,3.,"00"),
             CtcFeatureRecord("1",3,2.,3.,5.,4.,"01")]
    converted = ctc_features_to_trajectory_records(track)
    @test getproperty.(converted,:signal) == [0,2.5,0]
    @test getproperty.(converted,:replicate) == ["sequence_00","sequence_00","sequence_01"]
    @test_throws ArgumentError ctc_features_to_trajectory_records(track;signal="intensity")
    @test_throws ArgumentError ctc_features_to_trajectory_records([track;first(track)])
    lineage=[CtcLineageRecord("a",2,4,"0"),CtcLineageRecord("b",4,4,"a")]
    expanded=ctc_lineage_to_trajectory_records(lineage)
    @test getproperty.(expanded,:signal) == [0,.5,1,0]
    @test getproperty.(expanded,:time) == [2,3,4,4]
    @test getproperty.(ctc_lineage_to_trajectory_records(lineage;signal="duration"),:signal) == [3,3,3,1]
    @test ctc_lineage_coverage_issues(track,lineage)[1].field=="track_id"
    mktempdir() do directory
        csv=joinpath(directory,"out.csv")
        write_trajectory_csv(expanded,csv)
        result,issues=read_trajectory_csv(csv)
        @test isempty(issues)
        @test getproperty.(result,:cell_id) == getproperty.(expanded,:cell_id)
        write_trajectory_csv(Observation[],csv)
        @test read_trajectory_csv(csv) == (Observation[],ValidationIssue[])
    end
    if haskey(ENV,"RHODYN_RC5_FIXTURES")
        folder=ENV["RHODYN_RC5_FIXTURES"]
        for tag in ("little","big")
            bytes=read(joinpath(folder,"ctc-$tag-mask.tif"))
            image=read_uncompressed_grayscale_tiff(bytes)
            raw=read_uncompressed_grayscale_tiff(read(joinpath(folder,"ctc-$tag-intensity.tif")))
            @test image.pixels == [0,257,257,2,2,2]
            @test raw.pixels == [10,20,30,100,110,120]
            features=ctc_mask_to_feature_records(image;frame=5,sequence="03",intensity_image=raw)
            expected=rows(folder,"ctc-$tag","features")
            @test length(features) == length(expected)
            for (record,reference) in zip(features,expected)
                @test (record.track_id,record.sequence) == (reference[1],reference[7])
                @test [record.frame,record.x,record.y,record.area,record.intensity] == parse.(Float64,reference[2:6])
            end
            subset=ctc_mask_to_feature_records(image;frame=0,allowed_track_ids=Set(["257"]))
            @test only(subset).track_id=="257"
            @test_throws ArgumentError read_uncompressed_grayscale_tiff(bytes[1:end-1])
            multipage=copy(bytes)
            multipage[8+2+9*12+1]=0x01
            @test_throws ArgumentError read_uncompressed_grayscale_tiff(multipage)
        end
    end
end

if haskey(ENV,"RHODYN_RC5_FIXTURES")
    @testset "Frozen named baselines and method decisions" begin
        folder=ENV["RHODYN_RC5_FIXTURES"]
        construct(rows)=[Observation(String(r.condition),String(r.replicate),String(r.cell_id),r.time,r.signal) for r in rows]
        same_values(a,b) = if a isa NamedTuple
            all(same_values(getproperty(a,k),b[k]) for k in keys(a))
        elseif a isa AbstractFloat
            b isa Real && isapprox(a,b; atol=1e-10,rtol=0)
        else
            a==b
        end
        for line in eachline(joinpath(folder,"named-baselines.jsonl"))
            example=RhoDyn.JSON3.read(line)
            features=trajectory_features(String(example.case),construct(example.rows))
            @test same_values(features,example.features)
            calls=named_baseline_decisions(features)
            @test length(calls)==length(example.decisions)==11
            for (decision, expected) in zip(calls,example.decisions)
                @test all(same_values(getproperty(decision,k),expected[k]) for k in keys(expected))
                @test !decision.direct_package_used
            end
        end
        for example in RhoDyn.JSON3.read(read(joinpath(folder,"method-decisions.json"),String))
            a=example.arguments
            if example.kind=="trace"
                decision=trajectory_method_decision("trace",construct(a.records),ResidenceWindow(a.window...);
                                                     comparator=String(a.comparator),uncertainty_width=a.uncertainty_width)
            elseif example.kind=="reserve"
                decision=reserve_method_decision("reserve",a.value;uncertainty_width=a.width)
            elseif example.kind=="coupling"
                decision=coupling_method_decision("coupling",a)
            else
                decision=routed_output_method_decision("routed",a)
            end
            @test all(same_values(getproperty(decision,k),example.expected[k]) for k in keys(example.expected))
        end
    end
end


@testset "Benchmark rank and classifier tie rules" begin
    for (n,k) in [(1,1),(2,1),(6,2),(10,2),(14,4)]
        @test RhoDyn.top_benchmark_quartile(ones(n)) == Set(1:k)
    end
    @test RhoDyn.top_benchmark_quartile([0.0,9.0,8.0,8.0,2.0,1.0]) == Set([2,3])
    @test RhoDyn.top_benchmark_quartile([-0.0,0.0,0.0,0.0]) == Set([1])
    @test_throws ArgumentError RhoDyn.top_benchmark_quartile([NaN,0])
    @test RhoDyn.leave_one_out_centroid([[0.0],[-1.0],[1.0]],["held","first","second"])[1]=="first"
end

@testset "Exact cutoff stability" begin
    result = cutoff_stability([4//5, 4//5, 1//2], [79//100, 4//5, 51//100], 2)
    @test result.stable
    @test Set(result.selected) == Set([1, 2])
    @test result.separation == 7//25
    @test !cutoff_stability([2, 0], [1, 1], 1).stable
    @test !cutoff_stability([1, 1], [1, 1], 1).stable
    @test cutoff_stability([1, 1], [1, 1], 2).stable
    @test_throws ArgumentError cutoff_stability([1, 2], [1], 1)
    @test_throws ArgumentError cutoff_stability([1], [Inf], 1)
end

@testset "Cutoff classes at the observed ranking precision" begin
    exact = [5, 4, 3, 3, 1]
    expected = RhoDyn.cutoff_sets(exact, 3)
    @test expected == (; fixed=[true, true, false, false, false],
                        tied=[false, false, true, true, false], slots=1)
    @test RhoDyn.cutoff_sets([4.0, 5.0, 3.0, 3.0, 1.0], 3) == expected
    @test RhoDyn.cutoff_sets([5.0, 4.0, 3.0, prevfloat(3.0), 1.0], 3) != expected
    large = Int64(1) << 54
    values = [large + 1, large, large - 8]
    @test count(RhoDyn.cutoff_sets(values, 1).tied) == 1
    @test count(RhoDyn.cutoff_sets(Float64.(values), 1).tied) == 2
end
