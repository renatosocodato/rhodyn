using CSV, RhoDyn

length(ARGS) in (3, 4) || error("usage: rhodyn-benchmark.jl DRG_TRAJECTORIES.csv ERK_TRAJECTORIES.csv OUTPUT_DIR [--forest]")
drg, erk, out = ARGS[1:3]
if length(ARGS) == 4 && ARGS[4] != "--forest"
    error("unrecognized benchmark option: $(ARGS[4])")
end
classifier = length(ARGS) == 4 ? :forest : :centroid
results = replay_named_benchmark(drg, erk; classifier)
mkpath(out)
for (name, table) in pairs(results)
    CSV.write(joinpath(out, "named_benchmark_$name.csv"), table)
end
