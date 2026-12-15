using CSV
using RhoDyn
using Statistics: median
using Test

@testset "Fra-1 calibration is independent of endpoint pairing" begin
    frames = [1 2 100 0; 1 2 100 -1; 1 2 100 NaN]
    well = paired_well_rankings(frames, [0.0, 1.0, NaN, 5.0]; minimum_pairs=2)
    @test well.complete == [1, 2, 3]
    @test well.paired == [1, 2]
    @test well.analysis.threshold == 100
    @test well.analysis.duration == [0, 0]
    @test isnothing(paired_well_rankings(frames, [1.0, 1.0, 1.0, NaN]; minimum_pairs=2).analysis)
end

identity(row) = (string(row.plate), string(row.well), String(row.condition))
archived_table(root, table) = CSV.File(joinpath(root, "FRA1_" * table * ".csv"))

function load_cells(folder)
    cells = CSV.File(joinpath(folder, "cells.tsv"); delim='\t',
        types=Dict(:row=>Int, :plate=>String, :well=>String, :treatment=>String, :fra1=>Float64))
    frames = open(joinpath(folder, "erk.f64le"), "r") do io
        words = read!(io, Matrix{UInt64}(undef, 190, length(cells)))
        @test eof(io)
        reinterpret(Float64, ltoh.(words))
    end
    outcomes = [ismissing(row.fra1) ? NaN : row.fra1 for row in cells]
    grouped = Dict{Tuple{String,String,String},Vector{Int}}()
    for (index, row) in enumerate(cells)
        @test row.row == index
        any(ismissing, (row.plate, row.well, row.treatment)) && continue
        key = (String(row.plate), String(row.well), String(row.treatment))
        any(isempty, key) && continue
        push!(get!(grouped, key, Int[]), index)
    end
    return frames, outcomes, grouped
end

const discrete_contrast = (:residence_tie_count, :residence_slots_from_tie, :reference_tie_count,
                           :reference_slots_from_tie, :minimum_exchanges, :maximum_exchanges)
const printed_contrast = (:deterministic_exchange_fraction, :deterministic_exchanged_cell_difference,
                          :difference, :difference_low, :difference_high)

function check_contrast(actual, archived)
    for field in discrete_contrast
        @test getproperty(actual, field) == getproperty(archived, field)
    end
    for field in printed_contrast
        value = getproperty(actual, field)
        expected = getproperty(archived, field)
        @test ismissing(expected) ? isnan(value) : isapprox(value, expected; atol=1e-10, rtol=0)
    end
    @test actual.difference_low - 1e-12 ≤ actual.difference ≤ actual.difference_high + 1e-12
    if actual.deterministic_exchange_fraction > 0
        @test isapprox(actual.difference,
                       actual.deterministic_exchange_fraction * actual.deterministic_exchanged_cell_difference;
                       atol=1e-10, rtol=0)
    end
end

function check_plates(wells, reference)
    for plate in reference
        group = [r for (key, r) in wells if key[1] == string(plate.plate) && key[4] == String(plate.reference)]
        @test length(group) == plate.strata
        total = sum(r.cells for r in group)
        @test total == plate.cells
        @test count(r -> r.difference_low > 0, group) == plate.wells_strictly_residence
        @test count(r -> r.difference_high < 0, group) == plate.wells_strictly_reference
        @test count(r -> r.difference_low <= 0 <= r.difference_high, group) == plate.wells_with_zero_in_bounds
        for (field, expected) in (
            (:minimum_exchanges, plate.median_minimum_exchanges),
            (:maximum_exchanges, plate.median_maximum_exchanges),
            (:deterministic_exchange_fraction, plate.median_deterministic_exchange_fraction),
            (:deterministic_exchanged_cell_difference, plate.median_exchanged_cell_difference),
        )
            @test isapprox(median(getproperty.(group, field)), expected; atol=1e-10, rtol=0)
        end
        for (field, unweighted, weighted) in (
            (:difference, plate.mean_difference, plate.cell_weighted_difference),
            (:difference_low, plate.mean_difference_low, plate.cell_weighted_low),
            (:difference_high, plate.mean_difference_high, plate.cell_weighted_high),
        )
            @test isapprox(sum(r -> getproperty(r, field), group) / length(group), unweighted; atol=1e-10, rtol=0)
            @test isapprox(sum(r -> r.cells * getproperty(r, field), group) / total, weighted; atol=1e-10, rtol=0)
        end
    end
end

function exact_area_keys(frames)
    doubled_area = [2sum(Rational{BigInt}, values) - Rational{BigInt}(first(values)) -
                    Rational{BigInt}(last(values)) for values in eachcol(frames)]
    scale = maximum(denominator, doubled_area)
    return [numerator(value) * div(scale, denominator(value)) for value in doubled_area]
end

function replay(folder, reference, scores_path)
    frames, outcomes, grouped = load_cells(folder)
    counts = Dict(identity(row)=>row for row in archived_table(reference, "ELIGIBILITY"))
    rows = Dict((identity(row)..., String(row.reference))=>row for row in archived_table(reference, "WELLS"))
    @test Set(keys(grouped)) == Set(keys(counts))
    observed = Dict{Tuple{String,String,String,String},NamedTuple}()
    export_rows = String[]
    total_complete = total_paired = 0
    for key in sort!(collect(keys(grouped)))
        cells = grouped[key]
        well = paired_well_rankings(view(frames, :, cells), outcomes[cells])
        expected = counts[key]
        @test (length(cells), length(well.complete), length(well.paired), !isnothing(well.analysis)) ==
            (expected.deposited, expected.complete_erk, expected.paired_cells, expected.analysed)
        total_complete += length(well.complete)
        total_paired += length(well.paired)
        isnothing(well.analysis) && continue
        fit = well.analysis
        for (label, contrast) in (("normalised area", fit.contrasts.area), ("peak", fit.contrasts.peak))
            archived = rows[(key..., label)]
            @test fit.shortlist_size == archived.shortlist_size
            @test isapprox(fit.threshold, archived.threshold; atol=1e-10, rtol=0)
            @test isapprox(fit.endpoint_sd, archived.fra1_sd; atol=1e-10, rtol=0)
            check_contrast(contrast, archived)
            observed[(key..., label)] = (; cells=length(well.paired), contrast...)
        end
        area_keys = exact_area_keys(view(frames, :, cells[well.paired]))
        @test RhoDyn.cutoff_sets(area_keys, fit.shortlist_size) == RhoDyn.cutoff_sets(fit.area, fit.shortlist_size)
        if scores_path !== nothing
            for (i, cell) in enumerate(well.paired)
                row = cells[cell]
                push!(export_rows, join((key..., row, fit.duration[i], area_keys[i],
                    reinterpret(UInt64, fit.peak[i]), reinterpret(UInt64, outcomes[row])), '\t'))
            end
        end
    end
    expected_input = only(archived_table(reference, "INPUTS"))
    @test (length(outcomes), sum(length, values(grouped)), total_complete, total_paired) ==
        (expected_input.deposited, expected_input.complete_identifiers, expected_input.complete_erk, expected_input.finite_paired)
    @test Set(keys(observed)) == Set(keys(rows))
    @test length(observed) == 484
    check_plates(observed, archived_table(reference, "PLATES"))
    if scores_path !== nothing
        open(scores_path, "w") do stream
            println(stream, "plate\twell\ttreatment\trow\tresidence\tarea_key\tpeak_word\tfra1_word")
            for row in export_rows
                println(stream, row)
            end
        end
    end
end

if length(ARGS) in (2, 3)
    @testset "Archived MCF10A nuclear Fra-1 contrasts" begin
        replay(ARGS[1], ARGS[2], get(ARGS, 3, nothing))
    end
elseif !isempty(ARGS)
    error("Expected the converted Fra-1 data, reference folder and optional Lean output path")
end
