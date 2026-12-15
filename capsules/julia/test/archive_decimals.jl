using Test
include(joinpath(@__DIR__, "../bin/archive-decimals.jl"))

@testset "Archived decimal reporter grids" begin
    @test archive_units("0.7623", 10000) == 7623
    @test archive_units("-2.5", 2) == -5
    @test archive_units("5e-04", 2000) == 1
    @test archive_units("1.2e+2", 1) == 120
    @test archive_units("0.000802007840056351", 10^18) == 802007840056351
    @test_throws ErrorException archive_units("0.76231", 10000)
    @test_throws ErrorException archive_units("NaN", 1)
    @test_throws ErrorException archive_units("0.7623\n", 10000)
end
