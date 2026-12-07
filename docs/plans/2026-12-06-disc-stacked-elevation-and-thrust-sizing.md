# Elevation-cosine derates on stacked rotors and ODE-aligned thrust-budget sizing

**Date:** 2026-12-06 (seed closeout 2026-12-07)
**Status:** Implemented and verified. Both the fast unit suite and the slow acceptance suite pass.
**Predecessors:** `DECISIONS.md` [2026-12-03] Fix 5 (`disc_rotor_forces`), [2026-12-04] Option A1, and [2026-12-06] Stage 6 thrust-budget sizing. See `docs/agents/physics-topology.md` §4.0.1.

## 1. Defects

1. **Stacked-rotor disc forces omitted shaft elevation-cosine derates.** In `src/ring_forces.jl`, the main rotor scales axial thrust by `cos(elev_angle)^2.0`. It scales power by `cos(elev_angle)^2.65 * cosd(bank)^2.65` using live `elev_angle`. In contrast, `disc_rotor_forces` in `src/expansion_rotor.jl` omitted both `cos(elev_angle)` factors. At 30° shaft elevation, each stacked rotor over-predicted thrust by `1.333×` and power by `1.466×`.
2. **Thrust-budget sizing diverged from ODE disc thrust physics.** `BEM.annulus_span_for_thrust` in `src/bem.jl` divided the solved span by `cosd(bank_deg)`. Meanwhile, `_decode_v10_14` in `src/objective_v10.jl` passed `cosd(bank)^2.65 * cos(elev)^2.65`. That call double-projected the bank angle and applied the 2.65 power exponent to thrust. The ODE disc thrust law uses raw annulus area and `cos(elev)^2.0` with no bank derate.

## 2. Decision and Implementation

1. **Elevation-cosine derates in `disc_rotor_forces` (`src/expansion_rotor.jl`, `src/ring_forces.jl`, `src/initialization.jl`):**
   - Add an optional 7th argument `elev_angle::Float64=p.elevation_angle` to `disc_rotor_forces`.
   - Compute `c_elev = max(cos(elev_angle), 0.0)`. Multiply `F_axial` by `c_elev^2.0` and `P` by `c_elev^2.65`.
   - Keep `cosd(er.bank_angle_deg)^2.65`, raw annulus area, and un-banked mean radius.
   - Pass live `elev_angle` from `src/ring_forces.jl` on the ODE path. Pass `p.elevation_angle` from `settle_aero_power` in `src/initialization.jl`.
   - Source audit confirms only those two runtime sites call `disc_rotor_forces`. Elevation cosine enters once on each path.
2. **ODE-aligned thrust-budget sizing (`src/bem.jl`, `src/objective_v10.jl`):**
   - Solve the raw 70/30 annulus quadratic in `BEM.annulus_span_for_thrust` without dividing by `cosd(bank_deg)`. Keep `bank_deg::Float64=0.0` as a no-op keyword for caller compatibility.
   - Pass `f = cos(p.elevation_angle)^2.0` into `BEM.annulus_span_for_thrust` at both thrust-budget sites in `_decode_v10_14`. Leave the legacy power-share decode (`BEM.rotor_radius_for_power`) unchanged.

## 3. Guards

- `test/test_disc_stacked_rotor.jl`: checks `cos(elev)^2.0` thrust and `cos(elev)^2.65` power ratios (0° vs 30°). Checks past-zenith zero clamp, bank invariance on thrust, and `cos(bank)^2.65` on power. Verifies source wiring in `src/ring_forces.jl` and `src/initialization.jl`.
- `test/test_settle_blocking_2026_09.jl`: passes `pc.elevation_angle` in `ref_power` and checks the raw-annulus `cos(elev)^2.65 * cosd(bank)^2.65` formula.
- `test/test_thrust_budget_sizing.jl`: aligns `thrust_of` with raw annulus area and `cos(p.elevation_angle)^2.0`. Verifies bank invariance (`0°` vs `20°`) and matches `disc_rotor_forces` axial thrust.

## 4. Measured Effect on the 2026-12-04 5 kW Seed

The two stacked rotors on the 2026-12-04 seed (`r_hub = 2.6 m`, `blade_scale = 0.8`, `n_lines = 8`, `bank = 11°`) now pay `cos(30°)^2.65 = 0.6820` on power and `cos(30°)^2.0 = 0.75` on thrust. That seed drops below the 5.0 kW floor while staying structurally healthy:

- `test_physics_path_ode.jl` P1 (`relax = 5 s, window = 5 s`): `status = :reject`, `P_mean = 4.918 kW`, `FoS_min = 5.145`, `twist_crossed = false`.
- `test_evaluator_v13.jl` B3 and `test_settle_lowk_honest.jl` A3 (`relax = 5 s, window = 20 s`): `status = :reject`, `P_end = 4.742 kW`, `FoS_min = 4.950`.
- `test_active_winch_wiring.jl:151` short 1 s + 1 s smoke: `n_slack = 70` (passive baseline `64`). Full-protocol `test_active_winch_ode.jl` passes with `n_slack = 0`.

## 5. Seed Re-Size Closeout (2026-12-07)

We re-sized `S2_FOLD_SEED` in `scripts/compute_seeds.jl` within canonical bounds to restore margin above 5.0 kW:

```julia
const S2_FOLD_SEED = [2.62, 0.5751086853804245, 2.0, 8.0, 0.0, 3.0, 11.0, 11.0, 1.0, 1.0]
```

This raises `blade_scale` from 0.8 to 1.0 and widens `r_hub` from 2.60 m to 2.62 m. It keeps `target_Lr = 2.0`, `n_lines = 8`, and the 11° bank angle.

Measured results on the re-sized seed:

- `test_physics_path_ode.jl` P1 (5 s + 5 s): `status = :ok`, `P_mean = 5.555 kW`, `FoS_min = 5.012`, `fitness = 73.925`. Unmodified P1 bounds (`5.3 < P_mean < 6.1` and `FoS_min > 5.0`) hold.
- `test_evaluator_v13.jl` B3 and B6 (5 s + 20 s, `X_WINNER13 = seed_genome(5.0)`): `status = :ok`, `P_mean = 5.138 kW`, `P_end = 5.169 kW`, `FoS_min = 5.659`, `twist_ratio = 0.316`, `fitness = 71.133`.
- `test_settle_lowk_honest.jl` A3 (`k_mppt = 2.24`): `status = :ok`, `P_end = 5.169 kW`, `FoS_min = 5.659` (13 / 13 pass).
- `test_gate_v13.jl` A1-A5: `ok = true`, `P_gen_final = 6.195 kW`, `ω_gnd = 14.04 rad/s`, `clearance = 1.99 m`, `max_twist_ratio = 0.312`.
- `test_settle_drag_alignment.jl` B: zero-drag settle pin updates from `15.0788` to `13.9094 rad/s` (9 / 9 pass).
- `test_rope_break.jl` R3: `ω_gnd = 13.98 rad/s`, `broken = false`.
- `test_active_winch_wiring.jl`: `n_slack = 29` (`< 30`), tracking error `2.0%` (`< 10%`), `T_set0 = 641.8 N`, `broken = false`.
- `test_active_winch_ode.jl` W1-W4: 25 / 25 pass (`W4` active Falcon `n_slack = 0`, `T_max = 9736.3 N`).
