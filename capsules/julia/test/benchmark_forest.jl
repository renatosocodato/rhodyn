using RhoDyn, SHA, Test

words(values) = join((reinterpret(UInt64, value) for value in values), ',')

function forest_fingerprint(cases, features, labels)
    out = IOBuffer()
    for (heldout, case) in enumerate(cases)
        fit = RhoDyn.fit_benchmark_forest_fold(features, labels, heldout)
        println(out, join((case.case_id, join(fit.classes, ','), fit.label, words(fit.probabilities),
                           join(fit.leaves .- 1, ',')), '\t'))
        for tree in fit.trees
            for i in eachindex(tree.left)
                println(out, join((tree.left[i], tree.right[i], tree.feature[i],
                                   words((tree.threshold[i],)), words(tree.values[i])), '\t'))
            end
            println(out)
        end
    end
    return bytes2hex(sha256(take!(out)))
end

@testset "Native random forest against the archived optional classifier" begin
    cases = RhoDyn.synthetic_benchmark_cases(12)
    features = [[getproperty(f, name) for name in RhoDyn.BENCHMARK_FEATURES]
                for f in (trajectory_features(case.case_id, case.records) for case in cases)]
    labels = getproperty.(cases, :truth_call)
    @test length(Set(Tuple(Float32.(vector)) for vector in features)) == 26
    expected = strip(read(joinpath(@__DIR__, "../../shared/forest-oracle.sha256"), String))
    # Includes exact thresholds, node values, leaf indices and unrounded probabilities.
    @test forest_fingerprint(cases, features, labels) == expected

    changed = copy(labels)
    changed[1] = "heldout_only"
    @test RhoDyn.fit_benchmark_forest_fold(features, labels, 1) ==
          RhoDyn.fit_benchmark_forest_fold(features, changed, 1)

    rows, _ = RhoDyn.synthetic_benchmark(12; classifier=:forest)
    forest = filter(row -> row.method == "native_random_forest_LOOCV", rows)
    @test length(forest) == 36
    @test all(row -> row.correct == 1 && row.direct_package_used == 0 && isempty(row.direct_package), forest)

    # Each small fold omits the only example of its held-out class.
    tiny, _ = RhoDyn.synthetic_benchmark(1; classifier=:forest)
    tiny_forest = filter(row -> row.method == "native_random_forest_LOOCV", tiny)
    @test length(tiny_forest) == 3 && all(row -> row.correct == 0, tiny_forest)
end

@testset "Forest probability and comparison boundaries" begin
    stump(cutoff, left, right) =
        (; left=[1, -1, -1], right=[2, -1, -1], feature=[0, -2, -2],
           threshold=[cutoff, -2.0, -2.0], values=[[0.5, 0.5], left, right])
    classes = ["a", "b"]
    rounding = stump(1.0, [1.0, 0.0], [0.0, 1.0])
    @test only(RhoDyn.benchmark_forest_prediction([rounding], Float32[1 + 2.0^-26], classes).leaves) == 2
    exact_split = stump(1 - 2.0^-26, [1.0, 0.0], [0.0, 1.0])
    @test only(RhoDyn.benchmark_forest_prediction([exact_split], Float32[1], classes).leaves) == 3
    mixed = stump(1.0, [0.51, 0.49], [1.0, 0.0])
    second = stump(1.0, [0.0, 1.0], [1.0, 0.0])
    @test RhoDyn.benchmark_forest_prediction([mixed, mixed, second], Float32[0.5], classes).label == "b"
    tied = stump(1.0, [0.5, 0.5], [0.0, 1.0])
    @test RhoDyn.benchmark_forest_prediction([tied], Float32[0.5], classes).label == "a"
end
