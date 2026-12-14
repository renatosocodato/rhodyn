using CSV, RhoDyn

length(ARGS)==3 || error("usage: rhodyn-benchmark.jl DRG_TRAJECTORIES.csv ERK_TRAJECTORIES.csv OUTPUT_DIR")
drg,erk,out=ARGS
results=replay_named_benchmark(drg,erk)
mkpath(out)
for (name,table) in pairs(results)
    CSV.write(joinpath(out,"named_benchmark_$name.csv"),table)
end
