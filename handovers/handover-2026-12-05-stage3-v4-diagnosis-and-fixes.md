# Handover 2026-12-05: Stage 3 v4 diagnosis, three winch fixes, Stage 4 sweep

Hermes wrote this handover after it took over from a stalled agent. That agent
ran out of credit. I checked all facts below at handoff time. Read this file
first.

## Repo state (checked 2026-12-05)

- **KiteTurbineDynamics.jl**: `master` at `b1212907` (merge of
  `stage3-lifter-scale` `9b18eefe`), then the fix commit this handover records.

- The branch is ahead of origin. Nobody has pushed these commits. The tracked
  working tree is clean. The ~1,000 untracked `scratch/` files are normal
  noise. Leave them alone.

- **awes-tension-performance**: `main` at `bf72633` (Campaign v4 CSVs and
  runner). The branch is ahead of origin. Nobody has pushed these commits.

- Rod decides when to push (presence-based authority, parallel laptop
  workflow).

- Julia always runs through `scripts/ktd-julia` with `DISPLAY=:77`. The desktop
  owns that X server. Restart it with
  `Xvfb :77 -screen 0 1920x1080x24 -nolisten tcp &` if it dies.

## What the diagnostic found (v3 to v4 campaign shifts)

The three-point diagnostic (`diag_v4.jl` and `diag_v4_part2.jl` in
`~/.hermes/cache/scratch/`, run on engine `b1212907`) measured all three shifts
by ablation. No guesses.

**Q1: the 11 to 22 per cent power drop on the 20 to 200 kN rows.** Rotating
top-hub bridle drag, not the static back line. The `lift_chain_diameter =
d_ref*sqrt(s)` law scaled the 2 mm handling reference (factor of safety about
42 at the anchor) into 18.2 mm bridles on Falcon (tether 5.5 mm) and 43.9 mm
at 200 kN (tether 12 mm).

Measured: Falcon 36.87 to 32.63 kW (minus 11.5 per cent). With 2 mm bridles
restored, 37.34 kW (plus 1.3 per cent). At 200 kN: 103.03 to 80.71 kW (minus
21.7 per cent). With 2 mm bridles, 104.81 kW (plus 1.7 per cent).

With strength-sized bridles (`d_b = tether_d`): 36.27 kW (minus 1.6 per cent)
and 98.15 kW (minus 4.7 per cent). That residual is the honest cost of real
lines.

**Q2: mid-rung elevation drop and the `ladder_1.5kN_v11` ring factor of safety
crash (15.94 to 3.34).** Two winch effects, not cubic mass scaling.

1. During settle the drum regulated to `back_line_T_design` (1,154 N on
   `ladder_1.5kN_v11` against a settled balance of 692 N). On `anchor_5kw_th60`
   it regulated to 253 N against 114 N. It reeled in 2.0 to 2.3 m. That pulled
   the hub down 5 to 10 degrees.

2. After handoff, `beta_target` was the sky anchor (28.1 degrees) while
   `beta_live` reads the hub (25.1 degrees). That permanent 3-degree error bled
   `T_set` down (692 to 558 N). It collapsed the top-ring factor of safety.
   With `beta_target = hub` the bleed stops (692 to 689 N). The factor of
   safety recovers to 7.42 (anchor: 4.45).

**Q3: residual slack.** No permanently slack segments anywhere (`always = 0`).
For `falcon_v8_th60/70/75`, the slack sits in bay 1 (and bays 7 to 8 at
th70/75). It rotates with the lines. It comes from the Suite C fixed heavy
10 mm tether at low wind or steep lift elevation. `anchor_5kw_th75` is clean
(0/0/0/0). At `th75` the bridle tension dips to 0 N. That is a real
steep-angle floor, not a winch fault.

## The three fixes (landed 2026-12-05, the fix commit this handover records)

1. **Strength-sized lift chain**: `src/active_winch.jl` `lift_chain_diameter`
   now uses the per-leg FoS-2 HMPE area law (`TETHER_ALLOWABLE_PA`, the tether
   family law). It floors at the 2 mm and 3 mm handling references. Ratio-1
   (bit-preserved) at the 5 kW anchor.

2. **`beta_target` = hub ring**: `initialize_active_winch!` reads
   `sys.rotor.node_id`, the same node `beta_live` reads in `ring_forces.jl`.

3. **Pre-settle handoff**: `settle_to_operational_state` hands the winch off on
   the pre-settle (placed) state. The drum then regulates to the measured
   force balance during settle, not the design constant. The end-of-settle
   handoff still re-anchors. The drum stays LIVE through the settle. The
   2026-12-04 freeze experiment showed a locked drum pins the anchor onto a
   slack branch. Do not re-freeze it.
   Refinement (same day): at the placed geometry the cyan line reads ~zero, so
   the pre-settle handoff now carries the DESIGN cyan preload
   (`design_preload_from_sky_anchor`) through a `cyan_T` kwarg. The
   end-of-settle re-anchor keeps the live read.

Unit tests updated: `test/test_active_winch_audit.jl` (the diameter law has a
new signature `lift_chain_diameter(d_ref, T_N, n_legs)`) and
`test/test_active_winch_wiring.jl` (beta_target reads the hub). Full fast suite
on the fixed engine: 4628/4628 PASS (4m02s). The acceptance file
`test_active_winch_ode.jl` has not re-run yet. Run it before any merge.

## Daisy April 29 2020 mast test: the tension channel (Rod correction applied)

- The Arduino log exists in the data folder:
  `~/Documents/kites/Test Data/2020 April 29 Mast Mount 6 rotor test/29April
  all data.csv` (and `29April mast maount control.csv`). Its
  `Ten-g_genA_TTR_TTRset` channel is **tension measured at the PTO on the
  ground station** (Rod, 2026-12-05). It is NOT the lifter line. The weight
  in the bucket (hung over the pulley at the top of the mast) fixed the
  lifter-side tension. The field reading was rough but useful.
  More detail: the test-data folder, the PhD thesis of Oliver Faull, or the
  records that Rod keeps.

- Range 2,938 to 108,118 grams-force. Median 78,508 g, mean 73,455 g. That is
  about 770 N median, 720 N mean, 28.8 N to 1,060 N. It rises with wind: 707 N
  at 6.25 m/s, 872 N at 8.25 m/s. The analysis workbook also carries `Av Tens
  kg` and `AV Torque Nm` pivot averages.

- `scripts/report/parse_april29.py` now parses the Arduino log into
  `scripts/results/april29_pto.csv` (2,047 rows). Columns: `pto_tension_g` and
  `pto_tension_N` plus tip speed, TSR, TSR set, genA, TTR, TTR set, Amax.

- Rod decides whether this point sits in the 100 to 500 N low-tension anchor
  table. The mean and median sit above that bracket.

## Next up (in order)

1. Run the acceptance suite (`test/acceptance_runtests.jl`) on the fixed
   engine.

2. Re-run any affected Campaign v4 rows. Re-stamp the CSVs (candidate v5) with
   the fix commit hash.

3. The Stage 4 Mode B optimisation sweep runs next. Runner:
   `awes-tension-performance/simulations/run_stage4_mode_b_sweep.jl`. Plan:
   `awes-tension-performance/STAGE4_PLAN.md`. Merge the slice CSVs when they
   finish and commit them on `main`.

4. Then Stages 4 to 6 per `awes-tension-performance/METHODOLOGY.md` (cross-mode
   sweep, sensitivity audit, figures, paper).

## Numbers to keep

- Diagnostic part 2 (engine `b1212907`): Falcon `d_b=tether_d` 36.27 kW. At
  200 kN, 98.15 kW. Passive settle reference: `ladder_1.5kN_v11` hub 30.0
  degrees, b_dist 25.98 m against L0 26.01 m (dL minus 0.03 m).

- `falcon_v8_th70.0`: n_slack 21, bays [1: 9, 7: 8, 8: 4]. `th75.0`: n_slack
  19, bays [1: 12, 7: 3, 8: 4]. `anchor_5kw_th75`: 0 slack.

- Campaign v4 (committed `bf72633`): 41/41 PASS across Suites A/B 15/15, C
  23/23, D 3/3.
