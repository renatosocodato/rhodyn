using Test, RhoDyn

@test only(extra_plan()).discoverable
@test !only(extra_plan()).loaded

using CairoMakie

@testset "Diagnostic plots" begin
    plots = only(extra_plan())
    @test plots.discoverable && plots.loaded
    records = [Observation("c", "r", "x", t, x) for (t,x) in [(2,0.2),(0,0.8),(1,1.1),(3,0.9)]]
    window = ResidenceWindow(0.7, 1e12)
    curve = window_sensitivity(records, [ResidenceWindow(0.6, 1.2), ResidenceWindow(0.9, 1.2)])
    decision = (; estimate=0.01, ci_low=-0.08, ci_high=0.052, margin=0.1)
    fits = [(;model="reference",rmse=0.1), (;model="alternative",rmse=0.25)]

    f, a = plot_residence_trace(records, window)
    @test a.xlabel[] == "Time"
    @test a.ylabel[] == "Signal"
    @test to_value(a.scene.plots[end][1]) == Point2d.([0,1,2,3],[0.8,1.1,0.2,0.9])

    panel = Figure(; size=(1140, 665))
    axs = [Axis(panel[r,c]) for r in 1:2 for c in 1:3]
    @test plot_residence_trace(records, window; ax=axs[1]) == (panel, axs[1])
    @test plot_coupling_interval(decision; ax=axs[2]) == (panel, axs[2])
    @test plot_reserve_summary(["R1", "R2"], [0.35, 0.9]; ax=axs[3]) == (panel, axs[3])
    @test plot_sensitivity_curve(curve; ax=axs[4]) == (panel, axs[4])
    @test plot_model_residuals(fits; ax=axs[5]) == (panel, axs[5])
    @test axs[3].limits[][2] == (0,1)
    @test axs[4].limits[][2] == (0,1)
    @test to_value(axs[4].scene.plots[end][1]) == Point2d.([0,1], getproperty.(curve.points, :residence_fraction))
    @test axs[5].xticklabelrotation[] ≈ π/6
    @test axs[5].xticks[] == ([1,2], ["reference", "alternative"])
    @test_throws ArgumentError plot_residence_trace(Observation[])
    @test_throws ArgumentError plot_model_residuals([])
    @test_throws ArgumentError plot_reserve_summary(["R1"], Float64[])
    plot_reserve_summary(String[],Float64[]; ax=axs[6])

    mktempdir() do directory
        png = joinpath(directory, "diagnostics.png")
        svg = joinpath(directory, "diagnostics.svg")
        save(png, panel)
        save(svg, f)
        @test filesize(png) > 0
        @test occursin("<svg", read(svg, String))
    end
end
