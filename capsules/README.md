# RhoDyn Julia and Lean 4 capsules

The [December 2026 manuscript archive](https://doi.org/10.5281/zenodo.25123507) fixes the analysis reference at rc5 commit `4f1d99bb3a31c2fc73bc1eb0898b87529129f851`. GitHub v0.1.0 and the Python main branch are separate software references. Their historical interval handling must not be used as the manuscript oracle.

| Directory | Responsibility |
|---|---|
| `julia/` | Native Julia package with the rc5 numerical contract. |
| `lean/` | Lean 4 library for exact discrete-time mathematics. |
| `shared/` | Versioned fixture export from the archived Python reference. |

The capsules install separately. Only the parity job runs Python. The Julia package has no Python runtime dependency, and the Lean library uses the pinned standard library. The manuscript's R figure scripts remain in its reproduction archive.

## Reproduce the checks

1. Extract the frozen source archive inside the [December reproduction package](https://doi.org/10.5281/zenodo.25123507).
2. Generate fixtures into a new directory. The exporter reads the included HeLa and DRG trace tables and the archived Python scorer. Files use tab-separated scalar fields and an ordered segment field.
3. Run the package tests and Lean build from the repository root.

```sh
python3 capsules/shared/export_rc5.py /path/to/rhodyn-jcs-tools-resources-rc5 /tmp/rhodyn-fixtures
RHODYN_RC5_FIXTURES=/tmp/rhodyn-fixtures julia --startup-file=no --project=capsules/julia capsules/julia/test/runtests.jl
(cd capsules/lean && lake build)
```

Local Julia verification covered 180 HeLa ERK cells and 360 DRG calcium episodes. Membership and integer bounds must match exactly. Scalar and segment comparisons allow absolute differences of up to 1e-10. At six decimal places the ERK disagreement is 22 memberships with a fixed peak list, and DRG permits 0–32. One exchange changes two memberships.

## Port and proof map

| Area | Julia target | Lean target and evidence |
|---|---|---|
| Validation and trajectory grouping | In-memory observations, stable group order, duplicate-time rejection and exclusions implemented. Still port the general CSV schemas, result serialization and CLI. | Prove adjacency and total-time properties under strictly increasing exact timestamps. |
| Residence and amplitude | Left-hold residence, peak and dwell intervals implemented and checked on the two archived cohorts. | Proved terminal signal independence for the interval construction, additivity of residence across interval lists, residence bounded by total duration, monotonicity under nested windows and dwell sum conservation. Proved positivity of emitted dwell durations. Maximal consecutive run structure and endpoint correctness still require proofs. |
| Shortlists and paired outcomes | Deterministic reference, exact count bounds, joint tie bounds and endpoint extrema implemented. Checked joint and endpoint bounds by enumerating every admissible list for all pairs of four-element ternary score vectors at every list size. | Proved the admissible overlap interval, constructive realization by sublists of the disjoint cutoff groups, and the discordance bounds for selections of equal size on a shared roster. The joint-cutoff and endpoint algorithms still require proofs. |
| Window sensitivity and reserve | Grid, single-trace sweep and two scalar reserve helpers implemented. Extend cohort and output parity. | Prove clipping and invariance properties under explicit baseline and scale hypotheses. |
| Coupling, simulations and models | Implemented interval equivalence, ROPE mass and summaries, Pearson correlation, first observed threshold passage, and weighted endpoint model ranking. Still port TOST, confidence intervals, resampling, stochastic dynamics, controller models, and remaining baselines. Compare seeded decisions and deterministic fixtures. For different RNGs compare distributional quantities under stated tolerances. | Specify the hypotheses and law for each numerical method before proving feasibility, invariance, monotonicity or error bounds. Model adequacy is tested on data. |
| I/O and application | Port scientific adapters, reports, CLI and plotting as independent adapters around the Julia core. Preserve the existing Python API/dashboard. Build a Julia service adapter where it can preserve the documented scientific behavior. | Preserve explicit schema and total functions where possible. Software integration remains an executable check. |

The exact Lean model uses nonnegative time ticks and signed integer signals. Uniform scales preserve order in exact arithmetic. A formal correspondence with Float64 still needs either an exact-input interface or a rounding analysis that covers cutoff equality, identifier ordering and adjacent timestamp differences. The theorem reports list standard Lean principles. No project-specific axioms have been added.

Astra 6.3 reviewed the frozen reference and parity contract. Fable 5.2 reviewed the Lean statements and identified the remaining proof obligations for run structure, finite sets and numeric refinement. Each proof passes the Lean checker independently of those reviews.

## Release and manuscript integration

An eventual release asset can carry both capsule trees, toolchain versions, reference archive digest and verification instructions in a single ZIP on the existing v0.1.0 release. Identify the capsule commit separately from the scorer commit. The paper can retain its original analysis and figures, with one sentence under Data and resource availability linking to the verified capsule revision and identifying the exact mathematical scope of the Lean results. The capsule work should not change the estimates or turn finite fixture agreement into a claim of formal verification of Python or Julia.
