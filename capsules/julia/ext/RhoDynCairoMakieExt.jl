module RhoDynCairoMakieExt

using CairoMakie
import RhoDyn

const TRACE_COLOR = "#26717C"
const MARGIN_COLOR = "#A6463D"

function diagnostic_axis(axis; xlabel="", ylabel="")
    if isnothing(axis)
        figure = Figure(; size=(620, 350))
        axis = Axis(figure[1, 1]; xlabel, ylabel, xgridvisible=false,
                    ygridcolor=(:gray, 0.18), topspinevisible=false, rightspinevisible=false)
        return figure, axis
    end
    axis.xlabel = xlabel
    axis.ylabel = ylabel
    return axis.parent, axis
end

function diagnostic_legend!(figure, axis, supplied, show)
    show || return
    if isnothing(supplied)
        Legend(figure[0, 1], axis; orientation=:horizontal, framevisible=false,
               labelsize=13, tellwidth=false)
    else
        axislegend(axis)
    end
end

function trace_display!(axis, x, y, label)
    lines!(axis, x, y; color=TRACE_COLOR, linewidth=1.5)
    scatter!(axis, x, y; color=TRACE_COLOR, markersize=6, label)
end

function RhoDyn.plot_residence_trace(records::AbstractVector, window=nothing; ax=nothing, legend=isnothing(ax))
    isempty(records) && throw(ArgumentError("plot_residence_trace requires at least one record"))
    ordered = sort(records; by=row -> row.time)
    figure, axis = diagnostic_axis(ax; xlabel="Time", ylabel="Signal")
    if !isnothing(window)
        hspan!(axis, window.low, window.high; color=(TRACE_COLOR, 0.15), yautolimits=false,
               label="Declared residence window")
    end
    trace_display!(axis, getproperty.(ordered, :time), getproperty.(ordered, :signal), "Measured signal")
    diagnostic_legend!(figure, axis, ax, legend)
    return figure, axis
end

function RhoDyn.plot_coupling_interval(decision; ax=nothing, legend=isnothing(ax))
    (; estimate, ci_low, ci_high, margin) = decision
    figure, axis = diagnostic_axis(ax; xlabel="Contrast")
    hideydecorations!(axis)
    vlines!(axis, [0]; color=:black, linewidth=0.8)
    vlines!(axis, [-margin, margin]; color=MARGIN_COLOR, linestyle=:dash, label="Declared margin")
    rangebars!(axis, [0], [ci_low], [ci_high]; direction=:x, color=TRACE_COLOR, whiskerwidth=8)
    scatter!(axis, [estimate], [0]; color=TRACE_COLOR, markersize=8, label="Derived contrast")
    diagnostic_legend!(figure, axis, ax, legend)
    return figure, axis
end

function diagnostic_bars!(axis, labels, values, label)
    categories = unique(labels)
    indices = Dict(name => i for (i, name) in enumerate(categories))
    axis.xticks = (collect(eachindex(categories)), string.(categories))
    barplot!(axis, [indices[name] for name in labels], values; color=TRACE_COLOR, label)
end

function RhoDyn.plot_reserve_summary(labels::AbstractVector, reserves::AbstractVector; ax=nothing, legend=isnothing(ax))
    length(labels) == length(reserves) || throw(ArgumentError("labels and reserves must have matching length"))
    figure, axis = diagnostic_axis(ax; ylabel="Reserve")
    diagnostic_bars!(axis, labels, reserves, "Derived reserve coordinate")
    ylims!(axis, 0, 1)
    diagnostic_legend!(figure, axis, ax, legend)
    return figure, axis
end

function RhoDyn.plot_sensitivity_curve(curve; ax=nothing, legend=isnothing(ax))
    figure, axis = diagnostic_axis(ax; xlabel="Window index", ylabel="Residence fraction")
    indices = collect(0:(length(curve.points)-1))
    if !isempty(indices)
        axis.xticks = indices[1:max(1, cld(length(indices), 8)):end]
    end
    trace_display!(axis, indices, getproperty.(curve.points, :residence_fraction),
                   "Derived residence fraction")
    ylims!(axis, 0, 1)
    diagnostic_legend!(figure, axis, ax, legend)
    return figure, axis
end

function RhoDyn.plot_model_residuals(fits::Union{AbstractVector,Tuple}; ax=nothing, legend=isnothing(ax))
    isempty(fits) && throw(ArgumentError("plot_model_residuals requires at least one fit"))
    figure, axis = diagnostic_axis(ax; ylabel="RMSE")
    diagnostic_bars!(axis, [fit.model for fit in fits], [fit.rmse for fit in fits], "Model-derived RMSE")
    axis.xticklabelrotation = π / 6
    diagnostic_legend!(figure, axis, ax, legend)
    return figure, axis
end

end
