using RhoDyn, Test

function write_channel_cases(out)
    println(out, "rates\tdraw\tindex")
    for width in 1:4, rates in Iterators.product(ntuple(_ -> 0:3, width)...)
        binary64 = Float64[rate for rate in rates]
        for draw in 0:sum(rates)
            chosen = RhoDyn.positive_rate_channel(binary64, Float64(draw))
            println(out, join((join(rates, ','), draw, isnothing(chosen) ? "-" : chosen - 1), '\t'))
        end
    end
end

@testset "Gillespie rounding boundary" begin
    rates = [1.0, 3 * 2.0^-54, 1.0]
    target = nextfloat(1.0)
    @test 1.0 + rates[2] == target
    exact = Rational{BigInt}.(rates)
    @test sum(exact[1:2]) < Rational{BigInt}(target) <= sum(exact)
    @test RhoDyn.positive_rate_channel(rates, target) == 2

    # A target above the sequential total exercises the Float64 fallback.
    @test RhoDyn.positive_rate_channel([0.0, 1.0, 0.0], nextfloat(1.0)) == 2
end

@testset "Conservation does not prevent leap depletion" begin
    initial = Dict("precursor" => 2.0, "product" => 0.0)
    split = Reaction("split", Dict("precursor" => -1.0, "product" => 2.0), _ -> 1.0)
    mass(state) = 2 * state["precursor"] + state["product"]
    admissible = RhoDyn.apply_reaction!(copy(initial), split, 2)
    overshoot = RhoDyn.apply_reaction!(copy(initial), split, 3)
    @test mass(admissible) == mass(overshoot) == mass(initial) == 4.0
    @test admissible["precursor"] == 0.0
    @test overshoot["precursor"] == -1.0
end

length(ARGS) == 1 || error("usage: weighted_channel.jl NEW_CHANNEL_CASES_TSV")
ispath(only(ARGS)) && error("Channel cases already exist")
open(write_channel_cases, only(ARGS), "w")
