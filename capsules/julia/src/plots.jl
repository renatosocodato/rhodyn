export plot_residence_trace, plot_coupling_interval, plot_reserve_summary,
       plot_sensitivity_curve, plot_model_residuals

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
