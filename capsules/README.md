# RhoDyn Julia and Lean 4 capsules

The [December 2026 manuscript archive](https://doi.org/10.5281/zenodo.25123507) fixes the analysis reference at rc5 commit `4f1d99bb3a31c2fc73bc1eb0898b87529129f851`. GitHub v0.1.0 and the Python main branch are separate software references. Their historical interval handling must not be used as the manuscript oracle.

| Directory | Responsibility |
|---|---|
| `julia/` | Native Julia package with the rc5 numerical contract. |
| `lean/` | Lean 4 library for exact discrete-time mathematics. |
| `shared/` | Versioned fixture export from the archived Python reference. |

The capsules install separately. The Julia package has no Python runtime dependency. Parity and some encodings of archived fixtures use Python. The Lean library uses the pinned standard library. The manuscript's R figure scripts remain in its reproduction archive.

## Reproduce the checks

1. Extract the frozen source archive inside the [December reproduction package](https://doi.org/10.5281/zenodo.25123507).
2. Generate fixtures into a new directory. The exporter reads the included HeLa and DRG trace tables and the archived Python scorer. Files use tab-separated scalar fields and an ordered segment field.
3. Run the package tests and Lean build from the repository root with [Julia 1.10.14](https://julialang.org/downloads/oldreleases/) and the Lean version in `lean/lean-toolchain`. The two Julia manifests pin the core dependencies and optional diagnostic environment separately.

```sh
python3 capsules/shared/export_rc5.py /path/to/rhodyn-jcs-tools-resources-rc5 /tmp/rhodyn-fixtures
julia --startup-file=no --project=capsules/julia -e 'using Pkg; Pkg.instantiate()'
RHODYN_RC5_FIXTURES=/tmp/rhodyn-fixtures julia --startup-file=no --project=capsules/julia capsules/julia/test/runtests.jl
(cd capsules/lean && lake build)
```

Local Julia verification covered 180 HeLa ERK cells and 360 DRG calcium episodes. Membership and integer bounds must match exactly. Scalar and segment comparisons allow absolute differences of up to 1e-10. At six decimal places the ERK disagreement is 22 memberships with a fixed peak list, and DRG permits 0–32. One exchange changes two memberships. The Julia fixtures also check the exact class counts passed to the Lean model. With both cutoffs free to tie, these archived examples give 11 exchanges for ERK and 0–16 for DRG.

## Port and proof map

| Area | Julia target | Lean target and evidence |
|---|---|---|
| Validation and trajectory grouping | In-memory observations, stable group order, duplicate-time rejection and exclusions implemented. The capsule reads the four tidy CSV schemas and provides residence, shortlist, sensitivity, coupling, reserve, endpoint comparison, controller and report commands. | Proved composite-key membership, disjointness and conservation of row multiplicity after selecting and sorting one group with its complement. CSV decoding and time validation are executable checks. |
| Residence and amplitude | Left-hold residence, peak and dwell intervals implemented and checked on the two archived cohorts. | Proved terminal signal independence for the interval construction, additivity of residence across interval lists, residence bounded by total duration, monotonicity under nested windows and dwell sum conservation. Proved that a nonempty in-window block of positive intervals between out-of-window neighbours emits exactly one dwell. Each dwell is positive and bounded by total residence. For ordered exact timestamps the interval sum equals the endpoint difference. |
| Shortlists and paired outcomes | Deterministic reference, exact count bounds, joint tie bounds and endpoint extrema implemented. Checked joint and endpoint bounds by enumerating every admissible list for all pairs of four-element ternary score vectors at every list size. | Proved the admissible overlap interval, constructive realization by sublists of the disjoint cutoff groups, and the discordance bounds for selections of equal size on a shared roster. Proved the joint-cutoff greedy optimum and complement extrema in the exact cutoff table, with explicit witnesses for identities in the shared tied class. Proved that sorting and taking either end gives attainable minimal and maximal sums for integer endpoints, including negative values and duplicates. |
| Window sensitivity and reserve | Grid, single-trace sweep and two scalar reserve helpers implemented. Extend cohort and output parity. | Prove clipping and invariance properties under explicit baseline and scale hypotheses. |
| Coupling, simulations and models | Implemented interval equivalence, ROPE mass and summaries, Pearson correlation, first observed threshold passage, and weighted endpoint model ranking. Implemented one-sample and Welch TOST, grouped percentile bootstrap and permutation tests. Implemented the direct stochastic method, sequential tau-leap and the deterministic controller. Ported the Cell Tracking Challenge feature, lineage and uncompressed TIFF adapters. Ported the eleven deterministic baseline comparators and the trajectory, coupling, reserve and architecture decision rules. The five Python diagnostics also have native Julia versions through an optional CairoMakie extension. The capsule replays the archived deterministic feature benchmark on its synthetic and public inputs. | Proved grouped resample length, split sizes and multiset conservation for permutations, the bounds and monotonicity of the add-one simulated tail count, and ordered interval containment. Also proved exact scaled clipping, conservation for a balanced two-component reaction, and fixed-step time bounds. Coverage, exchangeability and model adequacy depend on the experimental design. |
| I/O and application | The local JSON service exposes the six analytical operations, the synchronous job route and deterministic analysis ZIP export. Both synchronous routes accept raw UTF-8 CSV uploads. The optional local store supports submission, retrieval and oldest-first retention. | Proved round trips for the six operation names and rejection independent of the analysis callback when schema issues are present. The bundle manifest proof gives coverage and uniqueness for the declared member paths. The retention proof gives a prefix/suffix partition and bounds for the abstract plan. HTTP, JSON, ZIP serialization, checksums and restart behavior are executable checks. |

The exact Lean model uses nonnegative time ticks and signed integer signals. Lean proves how positive affine scales change intervals and dwell durations while preserving the exact window test and order of residence fractions. Julia exposes an exact-input interface and tests it on the frozen trajectories. The proof covers exact arithmetic. General agreement with the legacy Float64 path would require a separate rounding analysis. The theorem reports list standard Lean principles. No project-specific axioms have been added.

Astra 6.3 reviewed the frozen reference and parity contract. Fable 5.2 reviewed the Lean statements and identified the remaining proof obligations for run structure, finite sets and numeric refinement. Each proof passes the Lean checker independently of those reviews.

## Julia command line

```sh
julia --project=capsules/julia capsules/julia/bin/rhodyn.jl --help
julia --project=capsules/julia capsules/julia/bin/rhodyn.jl score-residence tracks.csv --low 0.7623 --high 1e12
julia --project=capsules/julia capsules/julia/bin/rhodyn.jl shortlist tracks.csv --low 0.7623 --high 1e12 --size 45 --digits 6 --out shortlist
python3 capsules/shared/check_cli.py /path/to/rhodyn-jcs-tools-resources-rc5
```

The same input file can be used with the Python and Julia commands. The comparison tests cover eleven commands, including validation for each schema, and compare the complete shortlist tables from the public ERK and DRG cases. Membership export is sorted by condition, replicate, and cell identifier. Tie ordering remains condition, cell identifier, and replicate. Raw residence and rounded ranking scores have separate columns. The statistical provenance records identify the Julia version. Sensitivity reports also record their source path.

The Julia reader uses CSV.jl for UTF-8 CSV and preserves numeric-looking IDs as strings. Parser recovery for malformed quoting and duplicate headers and the accepted syntax for unusual numeric tokens can differ from Python. Use unique headers and standard decimal or scientific notation. Reserve summaries retain the legacy condition and sample ID grouping. To keep reserve measurements from independent replicates separate, use distinct sample IDs or separate reserve tables.

## Julia library entry points

The Julia package also exposes direct table functions such as `validate_table`, `score_residence_table`, `summarize_reserve_table`, `decide_coupling_table` and `compare_endpoint_models`. They call the analytical core without starting a service. Julia returns named tuples carrying the same measurement, grouping and provenance fields used by the CLI and service. `score_records_window_sensitivity` reports the estimated curves for eligible groups, and `write_json_report` writes a serializable result.

## Exact residence scores

```julia
using RhoDyn
trace = score_exact_trace([-1//5, 0//1, 1//10, 3//10], [1, 1, 2, 5], 1, 1)
trace.residence_fraction  # 3//5
```

Use rationals for exact decimal inputs. Passing finite floats preserves their stored values before subtracting timestamps. `exact_trace_ticks` exposes the time origin, lattice scales and integer inputs to the discrete model. Compare exact fractions and reconstructed peak values without converting to Float64. `joint_exchange_bounds` accepts exact rational scores. To round an exact fraction for ranking at six decimal places, use `round(BigInt, fraction * 10^6)`. The ordinary scoring API and the paper replay retain the archived numeric path.

### Stability at a ranking cutoff

Use `cutoff_stability(exact_scores, approximate_scores, size)` on aligned scores at the actual ranking precision. This computes each absolute error as an exact rational and reports the gap between the lowest possible selected score and the highest possible excluded score. A positive gap guarantees the same membership under all score values inside those symmetric error bounds. The Lean proof uses integer scores on a common positive scale. The certificate concerns membership for the supplied comparisons. A tie across the boundary calls for the existing exchange bounds. At the six-decimal residence cutoff, the archived ERK and DRG cases both fail strict separation. Their admissible exchange counts are 11 for ERK and 0–16 for DRG.

Lean also proves that agreement in comparisons with the respective cutoff scores preserves the identities above and tied at the cutoff, the rank covered by the tie block, and every admissible fixed-size membership. The Julia tests compare these classes directly on the same roster, using exact rational integration of the stored samples followed by six-decimal rounding and the native binary64 score path. Both residence and peak cutoff classes agree on the archived cohorts. ERK has 44 trajectories above the residence cutoff and two tied for one slot. DRG has 74 above and 286 tied for 16 slots. These checks cover the archived score representations at the stated precision. The strict-separation certificate addresses a different question about possible changes to the scores.

The fixture exporter supplies the binary64 words of the archived samples independently of Julia. Lean decodes those words as signed integer multiples of 2⁻¹⁰⁷⁴ and checks each Julia time tick relative to the first timestamp, signal count and window bound by cross-multiplication. The checker then recomputes the residence fraction from the left-held intervals and rounds it at six decimal places, choosing the even key at a midpoint. This check covers 76,320 time/signal pairs in 540 ERK and DRG trajectories. It starts from the binary64 values read from the frozen source, including the final observation in each trace. [Binary64 format](https://docs.oracle.com/cd/E19957-01/806-3568/ncg_math.html)

The proofs establish that positive scaling preserves window membership and that a shared time origin cancels in durations. A positive affine change of units, applied also to the signal window, preserves the integer residence ranking key. The archived replay checks the supplied sample values. The proof begins after decimal parsing and covers the exact arithmetic path. The decimal-lattice theorem establishes exact membership after decoding and shows that appending trailing zeros leaves the integer key unchanged.

From those same samples, Lean also recomputes each peak, including the final observation, and forms the peak and residence shortlists using the archived identity order. It checks every selected identity and derives the joint cutoff table directly from the paired roster. The peak shortlist is unique in both cohorts. In ERK, the peak and residence shortlists differ by 22 memberships for every admissible tie resolution. In DRG, identifier order yields 32 differences and the admissible range is 0–32. For a roster of distinct identities, Lean proves both that each admissible pair lies within the bounds and that each endpoint is attained by admissible masks. The two rankings may resolve ties independently. The ERK and DRG replay constructs and checks one concrete list at each endpoint. A test swaps two DRG identities tied at the cutoff while preserving the number selected and verifies that the check rejects the swap.

Set `RHODYN_LEAN_RANK_KEYS=/tmp/rhodyn-ranking-keys.tsv` when running the Julia fixture tests, then run `lake env lean --run CheckRankingKeys.lean /tmp/rhodyn-fixtures/binary64-input.tsv /tmp/rhodyn-ranking-keys.tsv /tmp/rhodyn-fixtures` from the Lean directory after building.

### Reproduce the ERK comparisons within each recording

The separate recording replay checks the three original mixed-dose recordings and five additional recordings. In each recording it uses a top-quarter list and compares residence with both peak and normalised trapezoid area. The scorer reconstructs the deposited 3.5-minute grid and the four-decimal signal lattice. It checks the full 2.5–83 min window, keeps the exploratory 27–83 min window separate, and verifies the 83 min counts from rankings scored through 79.5 min in the five additional recordings. The reference table transcribes Figure 2C–E and Table S3 of the [rc5 manuscript companion](https://doi.org/10.5281/zenodo.25202794). The Julia exporter verifies the [original Figure_3.zip](https://zenodo.org/records/5836623/files/Figure_3.zip) by SHA-256 and compares all original-cell samples with the frozen rc5 files.

Julia computes normalised trapezoid area as an exact rational, including both endpoint samples. Lean proves that, for matched positive cadence and number of intervals, its ordering is the ordering of the integer sum of adjacent endpoint heights. With a unique comparator cutoff, Lean constructs an admissible list for every reported exchange count. These checks reproduce the within-recording selections. Each ligand appears in specific recordings and dates.

```sh
julia --startup-file=no --project=capsules/julia capsules/julia/bin/erk-recordings.jl /path/to/Figure_3.zip /path/to/rhodyn-jcs-tools-resources-rc5 capsules/shared/erk-recordings-reference.tsv /tmp/erk-recordings.tsv
julia --startup-file=no --project=capsules/julia capsules/julia/test/erk_recordings.jl /tmp/erk-recordings.tsv capsules/shared/erk-recordings-reference.tsv
(cd capsules/lean && lake env lean --run CheckERKRecordings.lean /tmp/erk-recordings.tsv ../shared/erk-recordings-reference.tsv)
```

### Reproduce the DRG calcium traces from the deposited inputs

Use the trace and metadata CSVs from the [DRG deposit](https://doi.org/10.5281/zenodo.14907827). Julia verifies the input digests, preserves the first 120 cells in source order and keeps their mouse, ganglion and ROI labels. It reconstructs the three 200-frame episodes per cell, checks each of 72,000 rows against the frozen six-significant-digit table, and then scores the reconstructed traces. At 90 places, the reproduced peak and residence rankings permit 0–16 exchanges, or 0–32 differing memberships.

```sh
julia --startup-file=no --project=capsules/julia capsules/julia/bin/drg-traces.jl /path/to/sstlineage_ly_drg_traces.csv /path/to/sstlineage_ly_drg_info.csv /path/to/drg_calcium_tidy_trajectories.csv /tmp/rhodyn-native-drg.csv
```

The third argument is the archived table in `case_studies/stage7_public_signaling/` of the frozen rc5 source. Each episode has its own relative time grid. The three episodes remain observations of the same cell.

### Reproduce the Raichu-RhoA example

The RhoA replay starts with the archived ratio table and flags, normalises each of the 20 trajectories by its own mean over the 10 baseline frames, and verifies all 300 trace scores and 15 threshold-window summaries. The primary window is 0–10.5 min. The longer comparison uses adjacent valid half-minute intervals for 39 min of exposure. The gap-hold sensitivity spans 44 min and is checked separately. Peak includes the terminal and isolated valid samples. Lean proves that bridging gaps or appending observations can only add absolute residence time when the scores and threshold are held fixed.

For the declared ±0.0005 peak-score sensitivity, Lean proves that a proposed top list is feasible exactly when every selected upper bound is at least every excluded lower bound. The replay holds residence fixed and checks the two feasible peak lists at the two reference thresholds. The uncertainty box concerns the reported normalised peaks. It represents a sensitivity calculation on recorded trajectories. The [frozen reproduction companion](https://doi.org/10.5281/zenodo.25232125) supplies the raw-ratio table and the R reference outputs. The [source worksheet](https://doi.org/10.5281/zenodo.19796406) is deposited independently.

```sh
julia --startup-file=no --project=capsules/julia capsules/julia/bin/rhoa-fixtures.jl /path/to/RhoDyn-rc5-reproduction-20261215-verified-rankings.zip /tmp/rhoa-fixtures
julia --startup-file=no --project=capsules/julia capsules/julia/test/rhoa_replay.jl /tmp/rhoa-fixtures
(cd capsules/lean && lake env lean --run CheckRhoA.lean /tmp/rhoa-fixtures)
```

### Reproduce the paired ERK–Fra-1 analysis

Julia's `paired_well_rankings` accepts a regular-cadence trace matrix with one cell per column and aligned nuclear Fra-1 intensities. It calibrates an inclusive 75th-percentile reporter threshold on complete traces before pairing with finite endpoints. The comparison uses the top quarter within each well and treatment, and standardises endpoint contrasts by the sample SD across paired cells in that well. The full replay verifies 484 well–reference contrasts across 242 eligible wells on three plates, with equal-well summaries and separate cell-weighted summaries. It also checks that exact trapezoid sums and the archived binary64 calculation yield the same area cutoff classes.

Lean proves that the difference between two independently tie-resolved endpoint sums attains both bounds. Its executable reads the paired identities and scores exported by Julia, independently computes exact sums from the binary64 Fra-1 values, and checks cutoff counts, exchange bounds, and the archived standardised differences. The Julia replay checks the upstream worksheet conversion, well eligibility and plate summaries. The bounds describe admissible selections on these observed cells.

Use the [Figshare SourceData.zip](https://doi.org/10.6084/m9.figshare.27047617.v1) and the [rc5 reproduction companion](https://doi.org/10.5281/zenodo.25234109). Set `reference` to the companion's `rc5/reproducibility` directory. The Julia reader verifies the three workbook digests, streams worksheet rows and retains each observed value at its explicit spreadsheet column. It pairs the workbooks by their deposited row order. It verifies all three outputs byte for byte against the original Python conversion before moving them to the requested directory. The Lean sparse-row specification starts from decoded column indices and proves that a present value stays at its own coordinate and an omitted column stays missing.

```sh
julia --startup-file=no --project=capsules/julia capsules/julia/bin/fra1-workbooks.jl /path/to/SourceData.zip /tmp/fra1-fixtures "$reference/FRA1_WELLS.csv"
julia --startup-file=no --project=capsules/julia capsules/julia/test/fra1_replay.jl /tmp/fra1-fixtures "$reference" /tmp/fra1-lean.tsv
(cd capsules/lean && lake env lean --run CheckFra1Endpoints.lean /tmp/fra1-lean.tsv /tmp/fra1-fixtures/reference.tsv)
```

The capsule workflow runs a small calibration check on each change. Select `full_fra1` when running the workflow manually to include the full source-archive replay.

### Reproduce the ERK and division counts

The Table S7 replay covers 2,798 complete and eligible cells across four MCF10A cohorts and one RPE cohort. Each ranking uses an eight-hour window and the top quarter of eligible cells. MCF10A division labels come from the source file partitions. The RPE analysis excludes cells with a division flagged during the scoring window and reads the outcome from later frames.

Julia verifies ten input digests before reading the CSVs. It pools all scoring frames within each cohort for the type-7 75th percentile, includes the last observation in peak and trapezoidal area, and uses only frames with a successor for residence. It checks all 15 archived endpoint rows, including the minimum and maximum division counts allowed by ties. An independent R replay provides the five area cutoff-class digests. Each digest hashes the space-separated cutoff signs in source order, with no trailing space or newline. The residence diagnostics use interval counts. Lean recomputes the quartile, residence and area on a decimal lattice from the Julia-exported scoring frames, and verifies the endpoint limits for the supplied cell identities and labels. These limits describe rankings in the recorded cohorts. Their interpretation depends on the source eligibility and outcome definitions.

From the repository root, follow the commands below. The original source tables are downloaded from the [pinned code and data revision](https://github.com/GauravPandeyLab/predicting-cell-division/tree/0ca529bead17300a6d60e6c08213c4a0f1bca0ae/data/raw).

```sh
source_dir=$(mktemp -d)
origin=https://raw.githubusercontent.com/GauravPandeyLab/predicting-cell-division/0ca529bead17300a6d60e6c08213c4a0f1bca0ae
while read -r digest file; do
  mkdir -p "$source_dir/$(dirname "$file")" || exit 1
  curl -fLsS "$origin/$file" -o "$source_dir/$file" || exit 1
done < capsules/shared/division-source.sha256
julia --startup-file=no --project=capsules/julia capsules/julia/test/division_replay.jl "$source_dir" "$source_dir/tracks.tsv"
(cd capsules/lean && lake env lean --run CheckDivision.lean "$source_dir/tracks.tsv" ../shared/division-cohorts.tsv ../shared/division-bounds.tsv)
```

## Optional diagnostic plots

Run `julia --project=capsules/julia capsules/julia/bin/rhodyn.jl extras` to see the optional plotting group. The JSON reports whether CairoMakie is discoverable on the current load path and whether the extension is loaded in that Julia process. The command leaves the environment untouched.

Use the locked environment in `capsules/julia/diagnostics` to load RhoDyn and CairoMakie together. The five diagnostic functions return a figure and axis. They accept an existing axis via `ax` and leave the legend off by default in that mode. New plots put the legend above the data. The trace connects observed samples for display and shades the declared window within the measured-signal view. The manuscript figure scripts remain in R.

```julia
using RhoDyn, CairoMakie
figure, axis = plot_residence_trace(records, ResidenceWindow(0.7, 1e12))
CairoMakie.save("trace-diagnostic.svg", figure)
```

From the repository root, render the diagnostic tests with the pinned environment.

```sh
julia --project=capsules/julia/diagnostics -e 'using Pkg; Pkg.instantiate()'
julia --project=capsules/julia/diagnostics capsules/julia/test/plots.jl
```

## Optional case-study discovery

```sh
julia --project=capsules/julia capsules/julia/bin/rhodyn.jl paper-case-study --data-root /path/to/local/tables
```

This command reports table roles, accepted row counts and schema issues in a local directory. Omit the directory to print the archived source metadata. To load tables programmatically, use `read_case_study_tables`, which returns only valid tables by role. These workflows use the same schema readers as the analytical commands and make no network requests.

## Julia service

```sh
julia --project=capsules/julia capsules/julia/bin/rhodyn-service.jl 8000
python3 capsules/shared/check_service.py /path/to/rhodyn-jcs-tools-resources-rc5
```

The service binds to loopback. It accepts tidy rows as JSON and uses the same analysis functions as the command line. The parity check sends archived and edge-case requests over HTTP and compares response fields and numerical results. Julia identifies each request with a digest of sorted-key JSON and identifies the Julia software version in job metadata. The digest scheme gives the same Julia job ID for the direct and generic routes with identical effective inputs. Python job IDs keep their original meaning.

Send the same generic request to `POST /jobs/bundle` to receive a ZIP with submitted inputs, results, effective parameters and per-member SHA-256 digests. The response carries the ZIP SHA-256. The JSON structure and analytical fields can be compared with the archived Python bundle. The Julia archive bytes, ZIP headers and job identifiers are specific to the Julia implementation. Use `build_analysis_bundle` for direct use or `write_analysis_bundle` to write the ZIP on disk. The shared checker verifies the direct entry points, HTTP response and a CSV upload. For CSV, send the body to `/jobs/upload/run` or `/jobs/upload/bundle` with `operation` and optional `parameters_json` query fields.

```sh
python3 capsules/shared/check_bundles.py /path/to/rhodyn-jcs-tools-resources-rc5
```

### Persistent local jobs

```sh
RHODYN_JOB_STORE_DIR=/path/to/local/job-store \
  julia --project=capsules/julia capsules/julia/bin/rhodyn-service.jl 8000
```

With a store configured, submit JSON to `/jobs/submit` or raw CSV to `/jobs/upload/submit`. Use `/jobs`, `/jobs/summary` and `/jobs/{id}` for metadata. Append `/result` or `/bundle` to retrieve the stored bytes with integrity checks. Repeating an identical submission checks the stored ZIP and retains its original timestamp.

Configure `RHODYN_JOB_RETENTION_MAX_AGE_SECONDS`, `RHODYN_JOB_RETENTION_MAX_JOBS` or `RHODYN_JOB_RETENTION_MAX_BYTES` for optional expiry and oldest-first retention. The byte limit counts ZIP bytes. Send `{"dry_run":true}` to `POST /jobs/prune` to preview removals. Each store belongs to one service instance. Julia and Python use different job identifiers and should use separate store roots.

The server binds to loopback. It accepts optional comma-separated keys in `RHODYN_API_KEYS`. When set, submit a key in `X-RhoDyn-API-Key` or as a Bearer token. `RHODYN_MAX_ROWS` and `RHODYN_MAX_UPLOAD_BYTES` cap the rows and accepted CSV payload size. These checks occur before analysis.

## Cell Tracking Challenge tracks

```sh
julia --project=capsules/julia capsules/julia/bin/rhodyn.jl ctc-to-trajectory features.csv --lineage man_track.txt --signal speed --output tracks.csv
julia --project=capsules/julia capsules/julia/bin/rhodyn.jl ctc-lineage-to-trajectory man_track.txt --signal normalized_track_age --max-tracks 10
```

Features use the frame number as time, with speed in coordinate units per frame. The first speed value is zero by convention. Displacement uses the first position as the origin. A lineage interval gives all integer frames from start through end, inclusive. The duration signal counts those frames. Normalized age instead divides age by the number of frame intervals, with value zero on a singleton. The Lean grid proves inclusion, length, distinctness and the bounds on that age before float conversion.

Feature conversion includes the sequence in the output identity. Use the lineage coverage check with a lineage file for its own sequence. A `man_track.txt` file has no sequence column, and the rc5 lineage-only path uses a caller-supplied replicate. These adapters retain track identities and frame coverage. Parent IDs remain available in the parsed lineage table.

The TIFF reader handles unsigned, single-plane, uncompressed 8- and 16-bit pixel data with top-left orientation, and preserves integer labels in either byte order. It reads stored intensity values without transforming photometric interpretation. For track-labelled masks, the reported area is the number of pixels with that label, which may be the marker area. Tests compare both byte orders and multistrip layouts with Python and verify rejection of truncated and multipage files.

## Statistical semantics

The bootstrap draws as many groups as there are distinct labels and carries all observations from each draw, including repeated draws. The permutation test instead reduces every group to one arithmetic mean within its arm and rearranges those means. With unequal group sizes, the default statistics therefore weight observations and groups differently. Where a physical unit contributes to both arms, a paired design requires a different permutation procedure.

Seeded runs reproduce within Julia with a fixed software environment. Julia and Python use different random streams and rearrangement algorithms. The tests compare the support of a small grouped design and check the add-one formula directly. The Monte Carlo minimum of 1/(B+1) depends on the draw count B. The minimum over all assignments depends on the experimental design.

Julia uses Distributions.jl for the Student t calculation and the normal approximation. The tests compare both paths against archived Python values for one-sample and unequal-size Welch examples. Lean represents ordered intervals with exact integer endpoints. Its proofs do not establish numerical agreement for every input or validate a statistical design.

## Simulation conventions

Both stochastic routines record the first step crossing the horizon, as in rc5. Tau-leap evaluates channels sequentially against the latest state. The deterministic controller observes each row before updating, and reserve uses the updated Src state. Tests compare all fields and time points with the Python output. Stochastic comparisons replay supplied uniform draws on two small schedules. Seeds reproduce within the same Julia environment.

The Julia direct method skips zero-rate channels, rejects nonfinite propensities and checks that the floating-point clock advances. It keeps the rc5 convention of clipping negative propensities to zero. At extreme Poisson rates Julia uses Distributions.jl, avoiding the underflow and loss of precision of the rc5 Knuth loop. Julia also requires a positive finite controller slope. These differences are outside the ordinary-rate replay contract.

The Lean model proves that the direct reaction selector finds the first positive channel whose exact cumulative endpoint reaches the target. For equally likely integer draws from 1 through the total rate, each channel receives as many draws as its rate. A supplied draw of zero instead selects the first positive channel. Agreement on the cumulative comparisons is sufficient for the Julia and Lean indices to match. The replay compares all 2,218 targets for one to four small integer rates, including zero and the right endpoint. A separate binary64 example rounds an intermediate cumulative value up and selects an earlier channel. The exact model describes channel selection after a draw is given. Waiting-time generation and floating-point sampling are checked separately by the numerical tests.

Lean also proves linear conservation for sequences of exact integer reaction updates when each change has zero weighted total. A component stays nonnegative if its current stock covers the signed change from the sampled firing count. A fixed leap can conserve a total while producing a negative component. The time-grid and reserve proofs apply to exact ticks and scaled integers.

For threshold passage, the exact model returns the first sample satisfying the inclusive threshold in acquisition order. The first sample can already satisfy the criterion. Relaxing the criterion can only keep or advance the sample index. Applying the same positive integer gain and integer offset exactly to signals and threshold preserves the returned time. Binary64 rounding can alter this result, as the numerical boundary test shows.

## Baseline and decision checks

The numerical parity tests compare every exposed feature and all eleven decision calls on 540 public trajectories plus five edge cases. They also compare 20 cases covering threshold equality, uncertainty, equivalence and model ranking. The named feature-family proxies run their declared formulas in Julia. Package labels record the comparator family. The tests make no claim to run SciPy, catch22, tsfresh, sktime, ruptures, or hmmlearn, and the proxy metadata records that it did not call an external package.

The Lean rules formalize branch precedence, abstention above the width limit, alignment of equal indicators, interval containment, selection beyond the margin for ordered intervals, and the inclusive BIC difference threshold. They reason about computed guards and exact values. Floating-point feature agreement is checked numerically against the frozen rc5 data.

The exact residual model uses integer observations and nonnegative integer weights. It proves that zero weighted loss requires zero residual at each positive-weight row and that a common affine transformation with fixed weights scales the loss by the squared gain. The strict and non-strict ranking rules assume the same nondecreasing score transform for every model and use raw loss to resolve score ties, including ties at the score floor. For the Julia BIC summary, compare models on the same endpoints with the same weights and parameter count. Zero-weight rows still enter the observation count and the unweighted RMSE, and legacy signed weights can cancel residual contributions. The proof concerns exact arithmetic, and numerical checks exercise the Julia score and tie-break.

## Deterministic named benchmark

```sh
julia --project=capsules/julia capsules/julia/bin/rhodyn-benchmark.jl \
  /path/to/drg_calcium_tidy_trajectories.csv /path/to/erk_gpcr_tidy_trajectories.csv /path/to/output
python3 capsules/shared/check_named_benchmark.py /path/to/rhodyn-jcs-tools-resources-rc5
```

The runner writes the individual synthetic calls, synthetic feature values, their accuracy counts, and the 18 public overlap rows. The default compares the archived nearest-centroid fallback and deterministic proxies. Pass `--forest` as the fourth argument to fit the optional leave-one-out random forest in Julia. The library equivalent is `replay_named_benchmark(drg_path, erk_path; classifier=:forest)`.

For the 36 frozen synthetic cases, the forest verification compares all 2,880 fitted trees, their held-out leaves, unrounded class probabilities and predictions with the NumPy 2.3.5 and scikit-learn 1.8.0 reference. The native implementation handles the benchmark's finite nine-feature vectors and fixed forest parameters. The exact fingerprint is in `capsules/shared/forest-oracle.sha256`. The reference can be regenerated with `python3 capsules/shared/export_forest_oracle.py /path/to/rc5`. The Lean specification proves that path agreement preserves a fitted tree's leaf value and that changing an excluded row preserves the ordered training list. The fingerprint verifies tree fitting and floating-point aggregation on the archived cases. These 36 traces yield 26 distinct feature vectors at forest precision. Their leave-one-out agreement measures software reproduction on the synthetic cases.

Public cutoff ties retain first trajectory order in the source files. The retrospective public comparison reports overlap and discordance among selections. Synthetic labels come from the trace generator. Only the RhoDyn decision takes the assigned uncertainty width, so the accuracy counts describe those benchmark inputs.

## Release and manuscript integration

The capsule snapshots accompany the manuscript reproduction archive on the existing [GitHub v0.1.0 release](https://github.com/renatosocodato/rhodyn/releases/tag/v0.1.0) and [Zenodo DOI series](https://doi.org/10.5281/zenodo.21036615). The archive identifies the capsule commit separately from the archived Python scorer. Data and resource availability in the manuscript cites the archive and scopes the proofs to the discrete mathematical model.
