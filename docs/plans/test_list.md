# test_list.md — the live test list

**Rule.** Write this list before the first test. Update it at the end of every
cycle with the edge cases and the unstated requirements that the cycle found. The
list is the spec for the current item. The written tests are not.

**Scope.** One item at a time, named below. When the item lands, the ticked list
stays in git history and this file resets for the next item.

**Colour.**

- `TODO` — the row exists, the test does not.
- `RED` — the test exists and fails. The row carries the failure reason.
- `GREEN` — the test passes. The row names the command that proves it.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | _example row: a non-finite FoS cannot pass the hard floor_ | `test_fos_guard.jl` | GREEN 2026-08-22 | `scripts/ktd-test-one test_fos_guard` |

## Current item

**Correct the TRPT over-twist criterion to Tulloch (4.34).**
Plan: `docs/plans/2026-09-25-trpt-tulloch-criterion-correction.md`.
Audit: `docs/validation/2026-09-25-trpt-tulloch-model-crosscheck.md`.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | δcrit is (4.34). It reproduces Fig 5.25, the 90° asymptote and the 180° boundary. | `test_trpt_twist_limit.jl` | GREEN 2026-09-25 | `scripts/ktd-test-one test_trpt_twist_limit` |
| 2 | The δcrit angle is the torque maximum of the operating curve. | `test_trpt_twist_limit.jl` | GREEN 2026-09-25 | same run |
| 3 | A tether shorter than the sum of its ring radii has no limit at all. | `test_trpt_twist_limit.jl` | GREEN 2026-09-25 | same run |
| 4 | Capacity follows (4.31) at δcrit, in both held-quantity forms. | `test_trpt_twist_limit.jl` | GREEN 2026-09-25 | same run |
| 5 | The ODE torque ceiling equals the authority on a wound segment. | not written | RED | WP2 owes this test |
| 6 | An ODE window holds 70-100° twist with no ceiling. | not written | RED | WP3b. This test decides the ϕ < 2 rule |
| 7 | The moment of a force about the shaft axis, against hand cases. | `test_trpt_drag_torque.jl` | GREEN 2026-09-26 | `scripts/ktd-test-one test_trpt_drag_torque` |
| 8 | The tether drag moment reaches the ring spin. Every intermediate ring gains it, it opposes the rotation, and it grows with the square of the spin rate. | `test_trpt_drag_torque.jl` | GREEN 2026-09-26 | same run |
| 9 | The drag torque at the operating point: it reaches the spin, opposes the rotation, stays below the rotor torque, and sits in the large-radius rings. Baseline −22.771 N·m, 7.8 % of the rotor torque, ω 13.452 rad/s. | `test/test_trpt_drag_torque_balance.jl` | GREEN 2026-09-26 | `scripts/ktd-test-one test_trpt_drag_torque_balance`, and in `test/acceptance_runtests.jl` |
| 10 | The tether drag coefficient is a per-case setting (Ruling 3). Three named values with the printed meaning of each, a reader that returns the name with the value, an unknown name refused, and the drag linear in the coefficient in both the ODE and the screen (the 7.5:1 increment ratio). | `test/test_trpt_drag_coefficient.jl` | GREEN 2026-09-26 | `scripts/ktd-test-one test_trpt_drag_coefficient` |

Found in this cycle: the authority needs a per-segment tether length at every call site.
The placed state carries it as `chord`. The ODE carries it as `line_restlen`. The
state-form gate carries neither and must read it from the system.

## Current item (2026-10-02): project the Betz ceiling onto the wind-normal plane

Ruling: @aero-worker, 2026-10-02 (bank is not elevation; one cos per projection in
the ceiling, cos^2.65 kept in the power). Code verified against the working tree by
@aero-validator; two gate sites, not one (@software-worker found the inlined fifth
site). Test: `test/test_betz_ceiling_projection.jl`.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | `main_rotor_bank_projected_area(sys)` is the offset-form projected annulus (`BEM.annulus_area` with the rotor's bank), and the un-fold reproduces the decoder's own `r_hub` to 1e-9. | `test_betz_ceiling_projection.jl` | GREEN 2026-10-02 (§1 geometry) | `scripts/ktd-test-one test_betz_ceiling_projection` — measured r_hub error -4.4e-16 (10-D winner) / 0.0 (14-D winner) |
| 2 | `betz_wind_normal_area(sys, p)` = (projected main + expansion annuli) · cos(elevation) — ONE cos per projection, never summed into an exponent. | `test_betz_ceiling_projection.jl` | RED 2026-10-02 | same run — `betz_wind_normal_area — UndefVarError: UndefVarError` (testset 7 / testset 4 `@test false`) |
| 3 | The per-rotor Betz gate charges the projected area: the inlined `π*(sys.rotor.radius^2-sys.rotor.blade_hub_radius^2)` at `objective_evaluator.jl:871` is retired, and both aggregate ceilings route through the contract. | `test_betz_ceiling_projection.jl` | RED 2026-10-02 | same run — testset 6: `!(occursin("π*(sys.rotor.radius^2-sys.rotor.blade_hub_radius^2)", flat))`, `count("betz_wind_normal_area", flat) >= 2` |
| 4 | `main_rotor_swept_area` stays raw and bank-agnostic — the four call sites (`ring_forces.jl:205/220/285`, `initialization.jl:1323`) are bit-identical before and after. | `test_betz_ceiling_projection.jl` | GREEN 2026-10-02 | same run — testset 5, 2/2 pass on HEAD (the regression pin, not the RED) |
| 5 | The published A_ZY reconciles: `main_rotor_swept_area · cos(30°)` = 30.1175 m² for the island-3 winner, and the correct ceiling basis is 29.5559 m². | `test_betz_ceiling_projection.jl` | GREEN 2026-10-02 | same run — testset 4, 6/7 pass |

Measured leniency of the current gate (raw annulus vs wind-normal projection):
bank-derate winner (bank 10.7399°) **1.9 %** from bank alone, **17.7 %** with the
30° elevation term; pre-derate winner (bank 19.9469°) **6.8 %** / **23.3 %** — the
"~23 %" quoted in the room is the 20°-bank machine. Neither winner has expansion
rotors, so both `A_total`s are the main annulus alone.

## Discovered, not yet written

_Findings from the last cycle that are not rows yet: edge cases, API quirks,
unstated constraints. Move each one to a row above or to an issue before the item
closes._

## Landed item (2026-12-03): tether safe working load scales with tether diameter

Fix 1 of the Stage 3 lifter-scale refactor. The handoff lives at
`/mnt/Windswept Energy/_hermes_brain/SESSIONS/2026-12-03-ktd-stage3-refactor-handoff.md`.
This fix replaces the fixed `TETHER_SWL = 3500 N` with the Stage 3 convention.
The convention reads `SWL(d) = 7.0e8 Pa * (pi/4) * d^2`. That is FoS 2 on the
1.4 GPa braided HMPE SK78 UTS. The code threads the SWL from `p.tether_diameter`
(default 0.003 m). At 3 mm the SWL reads 4948.0 N. The retired constant read
3500 N.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | `tether_swl(d)` follows the Stage 3 convention. FoS 2 on 1.4 GPa braided SK78. Quadratic in d. It reads 4948.0084 N at 3 mm. It reads 26939.157 N at 7 mm. | `test_tether_swl.jl` | GREEN 2026-12-03 | RED first: UndefVarError tether_swl, line 21. GREEN: `scripts/ktd-test-one test_tether_swl` PASS |
| 2 | The breaking load is 2 x the SWL. It stays within 3 % of the Marlow SK78 table at 3 mm and 7 mm. | `test_tether_swl.jl` | GREEN 2026-12-03 | same run |
| 3 | The ODE frame and the evaluator gate read the diameter. They use the function. The fixed constant is gone from both files. | `test_tether_swl.jl` | GREEN 2026-12-03 | same run |
| 4 | The SWL is positive. It grows with the diameter. | `test_tether_swl.jl` | GREEN 2026-12-03 | same run |
| 5 | The dashboard label formatter takes the SWL as a parameter. The smoke test re-pins at the 3 mm value. | `test_dashboard_smoke.jl` | GREEN 2026-12-03 | `scripts/ktd-test-one test_dashboard_smoke` PASS |

## Current item (2026-12-03): size_beams_closed_form reads the elevation and lifter angles from params

Fix 2 of the Stage 3 lifter-scale refactor. The closed-form sizer hardcoded
two angles. The elevation read pi over 6 (30 degrees). The lifter floor read
sind(70.0). A design sized at 50 degrees elevation came back identical to the
30 degree build. The fix reads p.elevation_angle and p.lifter_elevation. Both
fields are in radians. The Stage 3 script sets them with override_params.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | The sizer reads the elevation from p.elevation_angle. A 50 degree build differs from the 30 degree build. | `test_beam_sizing_closed_form.jl` | GREEN 2026-12-03 | RED first: line 182, s50.T equal to s30.T. GREEN: `scripts/ktd-test-one test_beam_sizing_closed_form` PASS |
| 2 | The lifter floor reads p.lifter_elevation. A 45 degree floor sits above the 70 degree floor. | `test_beam_sizing_closed_form.jl` | GREEN 2026-12-03 | same run |
| 3 | The sizing function carries no hardcoded angle. | `test_beam_sizing_closed_form.jl` | GREEN 2026-12-03 | same run |

## Current item (2026-12-03): the lift chain scales with the design lift tension

Fix 3 of the Stage 3 lifter-scale refactor. Four fixed quantities scale with
the sized lifter's design tension. Each law is ratio 1 at the 5 kW machine.
The back-line design tension scales from the 320 N anchor. The bridle and
cyan stiffness scale from 500 kN. The lift-line stiffness scales from 200 kN.
The back-anchor offset scales with tether length to preserve the back-line
angle. The founder ruled this on 2026-12-03. Plan:
`docs/plans/2026-12-03-lifter-scale-line-stiffness.md`.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | The 5 kW machine reproduces itself. Each law reads ratio 1 at the anchor. | `test_lifter_scale_stiffness.jl` | GREEN 2026-12-03 | RED first: UndefVarError T_LIFT_REF_5KW_N, line 42. GREEN: `scripts/ktd-test-one test_lifter_scale_stiffness` PASS |
| 2 | Each law scales linearly with the lift tension. | `test_lifter_scale_stiffness.jl` | GREEN 2026-12-03 | same run |
| 3 | The back-anchor offset preserves the back-line angle at any tether length. | `test_lifter_scale_stiffness.jl` | GREEN 2026-12-03 | same run |
| 4 | The ODE and the placement sites read the helpers. They do not read the fixed constants. | `test_lifter_scale_stiffness.jl` | GREEN 2026-12-03 | same run |

## Current item (2026-12-03): the ODE flies the n-surface (Call 7, BEM.cp_ode)

Fix 4 of the Stage 3 lifter-scale refactor. The ODE read the n = 3 anchor
only. The line count moved mass and drag but never power. The Call 7 ruling
teaches the ODE the n-surface. The acceptance file sat at 1,745 green and 1
red since 2026-11-17. That red gate is the landing. Proposal and aero
counter-read: `docs/reporting/room-responses/`.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | `BEM.cp_ode(n, lambda)` corrects the anchor's positive branch only. It reproduces the reference definition bit for bit. | `test_call7_nsurface.jl` | GREEN 2026-12-03 | RED first: A11 line 195, isdefined(BEM, :cp_ode). GREEN: `scripts/ktd-test-one test_call7_nsurface` PASS |
| 2 | The n = 3 identity is exact. The measured ratio table reproduces at all eight knots. | `test_call7_nsurface.jl` | GREEN 2026-12-03 | same run |
| 3 | The peak and the zero crossing move down with n as the data put them. | `test_call7_nsurface.jl` | GREEN 2026-12-03 | same run |
| 4 | No positive power past the anchor zero. The brake band survives. No Betz clamp fires. | `test_call7_nsurface.jl` | GREEN 2026-12-03 | same run |
| 5 | The four disc-power sites read cp_ode. The clamped sizing read stays off the ODE torque path. CT does not move. | `test_call7_nsurface.jl` | GREEN 2026-12-03 | same run |

## Current item (2026-12-03): stacked rotors fly the disc model (Fix 5)

Fix 5 of the Stage 3 lifter-scale refactor. The ODE flew the stacked rotors
through the banked alpha/induction model. That model brakes at high
solidity. The Suite D diagnostic broke on all three rows. One disc
authority, `disc_rotor_forces`, now serves the ODE and the settle scan.
Power carries the cos(bank)^2.65 derate alone. Thrust carries no bank
derate. The raw annulus feeds both. This resolves the §4.0.1 open question.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | Power carries the 2.65 bank derate alone. Thrust carries no bank derate. | `test_disc_stacked_rotor.jl` | GREEN 2026-12-03 | RED first: UndefVarError disc_rotor_forces, line 38. GREEN: `scripts/ktd-test-one test_disc_stacked_rotor` PASS |
| 2 | The thrust is the disc form on the raw annulus. The torque is the disc power over the shaft speed. | `test_disc_stacked_rotor.jl` | GREEN 2026-12-03 | same run |
| 3 | The ODE and the settle read the one authority. The alpha model is off the ODE expansion loop. The settle's linear-cosd term is gone. | `test_disc_stacked_rotor.jl` | GREEN 2026-12-03 | same run |

## Current item (2026-12-06): stacked-rotor elevation-cosine derates and ODE-aligned thrust-budget sizing

Align `disc_rotor_forces` with main-rotor shaft elevation derates (`cos(elev)^2.0` thrust, `cos(elev)^2.65` power) on both ODE and settle paths. Align `BEM.annulus_span_for_thrust` and `_decode_v10_14` with raw-annulus disc thrust (`f = cos(elev)^2.0`, no bank derate). Record: `docs/plans/2026-12-06-disc-stacked-elevation-and-thrust-sizing.md`.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | `disc_rotor_forces` scales thrust by `cos(elev)^2.0` and power by `cos(elev)^2.65` (0° vs 30°, past-zenith zero clamp). Both callers pass elevation explicitly. | `test_disc_stacked_rotor.jl` | GREEN 2026-12-06 | RED first on unpatched `src/`. GREEN: `xvfb-run -a scripts/ktd-test-one test_disc_stacked_rotor` PASS (18/18) |
| 2 | `settle_aero_power` passes `pc.elevation_angle` into `disc_rotor_forces`. It matches the raw-annulus `cos(elev)^2.65 * cosd(bank)^2.65` formula. | `test_settle_blocking_2026_09.jl` | GREEN 2026-12-06 | RED first on unpatched `src/`. GREEN: `xvfb-run -a scripts/ktd-test-one test_settle_blocking_2026_09` PASS |
| 3 | `annulus_span_for_thrust` and `_decode_v10_14` use raw annulus area and `cos(elev)^2.0`. Output stays bank-invariant and matches `disc_rotor_forces` axial thrust. | `test_thrust_budget_sizing.jl` | GREEN 2026-12-06 | RED first on unpatched `src/`. GREEN: `xvfb-run -a scripts/ktd-test-one test_thrust_budget_sizing` PASS (36/36) |
| 4 | Re-sized `S2_FOLD_SEED` (`r_hub = 2.62`, `blade_scale = 1.0`) passes the fast unit suite and `test_active_winch_wiring` (`n_slack = 29 < 30`, error `2.0%`). | `test/runtests.jl` | GREEN 2026-12-07 | `xvfb-run -a scripts/ktd-julia test/runtests.jl` PASS |
| 5 | All 10 slow acceptance files pass on the re-sized seed. Zero-drag settle pin updates to `13.9094 rad/s` in `test_settle_drag_alignment.jl`. | `test/acceptance_runtests.jl` | GREEN 2026-12-07 | `xvfb-run -a scripts/ktd-julia test/acceptance_runtests.jl` PASS (10/10) |

## Current item (2026-12-09): ontology CI bridge synced to Windswept Ontology Core v0.7.0 (R61-R67)

Refresh the vendored JSON-LD to v0.7.0 (CC BY 4.0, `sources_sha256` `4eb3267582d3`). Enforce provenance drift, `scope: trpt` filtering, and all eleven TRPT axioms. Added axioms cover ring buckling (`FoS_ring`), tether strength (`T_swl`, `T_break`), and tip speed (`V_tip`).

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | Cases B1 to B17 test all eleven TRPT axioms, multi-scope backline checks, skips, and provenance drift. | `test/test_ontology_bridge.jl` | GREEN 2026-12-09 | `julia --project=. test/test_ontology_bridge.jl` PASS (37/37) |
| 2 | Live ODE gate export (`S2_FOLD_SEED`) passes all eleven scoped axioms with zero skips. | `scripts/export_ontology_telemetry.jl` + `scripts/test_ontology_invariants.py` | GREEN 2026-12-09 | `export_ontology_telemetry.jl` + `test_ontology_invariants.py` PASS (11/11, `FoS_ring=6.65`, `T_peak=754.2 N`, `V_tip=57.77 m/s`) |
| 3 | `trpt_torque_margin` matches exact R61/R63 peak ratios. `min_twist_margin_deg` keeps alias parity with `min_collapse_margin`. | `test/test_trpt_twist_limit.jl` | GREEN 2026-12-09 | `xvfb-run -a julia --project=. test/test_trpt_twist_limit.jl` PASS |
| 4 | `rotor_axis_tilt_angle` matches `cos(elev) * cos(yaw)` and drives state-aware `betz_wind_normal_area(u, sys, p)`. | `test/test_betz_ceiling_projection.jl` | GREEN 2026-12-09 | `xvfb-run -a julia --project=. test/test_betz_ceiling_projection.jl` PASS |

## Closed item: one word, one sense for FoS (2026-10-21)

The tether panel printed `TETHER_SWL / T_max` under the word FoS. The frame
rendered 1.1 beside the report floor of 2.5. Six sites now name the quantity
for what it is.

`visualization.jl` 595, 632 and 1029. `dashboard_panels.jl` 351 and 360.
`dashboard_v2.jl` 411. The ring sites keep the word beside `FoS_design = 3`.

| # | Behaviour under test | Test file | Colour | Evidence |
|---|---|---|---|---|
| 1 | No frame visible label prints `TETHER_SWL / T_max` under the word FoS. The ring panel keeps the word beside its design value. | `test_documented_claims.jl` | GREEN 2026-10-21 | 25 of 25 pass. RED ran first on the parent bytes: the same predicates over `321edcf^` returned 2 passed and 6 failed. |
| 2 | The dashboard still builds and renders after the label change. | `test_dashboard_smoke.jl` | GREEN 2026-10-21 | 3 of 3 pass in 20.8 s. |

Two overflows fell out of the same check. The frame sliced the Lift Device
line at `CL/CD = 5`.

A re-render at HEAD leaves a 16 px gutter. The word FoS appears once, in the
ring panel.
