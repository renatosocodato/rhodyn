export plot_residence_trace, plot_coupling_interval, plot_reserve_summary,
       plot_sensitivity_curve, plot_model_residuals

export extra_plan

const CAIROMAKIE_ID = Base.PkgId(Base.UUID("13f3f980-e62b-5c42-98c6-ff1f3baf88f0"), "CairoMakie")

"""Describe the Julia plotting extension without importing optional packages."""
function extra_plan()
    discoverable = Base.identify_package(CAIROMAKIE_ID.name) == CAIROMAKIE_ID &&
                   Base.locate_package(CAIROMAKIE_ID) !== nothing
    return [(; name="plots", packages=("CairoMakie",),
             purpose="diagnostic plots for residence, reserve, coupling, and model comparison",
             first_uses=("residence traces", "coupling intervals", "reserve summaries",
                         "window sensitivity curves", "model residual plots"),
             environment="capsules/julia/diagnostics",
             discoverable,
             loaded=Base.get_extension(@__MODULE__, :RhoDynCairoMakieExt) !== nothing)]
end

"""Plot measured observations and an optional residence window. Load CairoMakie to enable plotting."""
function plot_residence_trace end

"""Plot an estimated contrast, its interval and the declared equivalence margin."""
function plot_coupling_interval end

"""Plot derived reserve coordinates in supplied label order."""
function plot_reserve_summary end

"""Plot derived residence fractions at the zero-based window indices."""
function plot_sensitivity_curve end

"""Plot the model-level RMSE values in supplied order."""
function plot_model_residuals end
