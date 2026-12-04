# Active tension-controlled back-line winch — physics proposal (WP3)

**Date:** 2026-12-04
**Status:** Draft for sign-off by Rod. No code until approved.
**Predecessors:** handover `2026-12-03-ktd-stage3-nslack-diagnosis-handover.md` §3.3 (direction agreed),
`docs/plans/2026-12-04-retire-synthetic-tilt-a1.md` (Bug A), the Bug B kite-pos snap.
**Branch:** `stage3-lifter-scale`.

## 1. Problem

Today the back line uses a rigid catenary with a bi-linear element: soft over the
bungee travel, then hard against the Dyneema length (`ring_forces.jl` `back_line_tension`,
payout a static parameter). The only winch anywhere is the depower actuator in
`run_pitch_depower!` — a payout-only trim chasing a scripted share of the maximum payout,
with a 5 kW-specific feedback constant (`T_min / 150 N`). Consequence at scale: a gust that
pulls the sky anchor downwind slams the hard stop and produces the 4-5× snatch spikes Stage 3
measured (T_max 37-50 kN on 1.5-34.3 kN systems). A lull unloads the line to zero. The
historical 5 kW passive bungee must not dictate the scaled architecture.

## 2. Architecture: one back-line model per class, dispatched

```
abstract type BacklineModel end
struct PassiveBungeeBackline <: BacklineModel ... end   # the legacy bi-linear element, bit-preserved
struct ActiveWinchBackline <: BacklineModel ... end     # drum state + two-loop controller
```

The force model dispatches on the model class in `ring_forces.jl`. The ODE carries the winch
state `(L_winch, v_winch)` — either appended to `u` or in a device struct beside
`lift_device` — and `run_canonical_sim!`, `settle_to_operational_state` and
`run_pitch_depower!` all drive it through the same two loops. Legacy 5 kW red-green tests run
`PassiveBungeeBackline` and must stay bit-identical. Stage 3 v3 runs `ActiveWinchBackline`
uniformly from 5 kW to 200 kN, one architecture per comparison.

## 3. Fast inner loop — tension regulation through the line stiffness

Winch drum state `(L_winch, v_winch)` with hard bounds `|v_winch| ≤ v_max`,
`|dv/dt| ≤ a_max`. The line is the elastic member: stretch

```
ε = (b_dist − (L0 + L_winch)) / (L0 + L_winch),      T_el = max(0, EA_back · ε)
```

and the drum velocity command is a first-order tension error against the line stiffness:

```
v_cmd = −(T_el − T_set) / c_drum,    v_winch = clamp(v_cmd, −v_max, +v_max)
```

Through a gust `T_el` rises, the drum pays out at a bounded rate and the sky anchor yields
smoothly instead of hitting a wall. Through a lull `T_el` falls and the drum reels in so
`T_el ≥ T_min > 0` holds. The payout a gust demands is small —
`ΔL ≈ ΔT · L / EA` (≈ 1 m for a 10 kN gust on a 100 m, MN-scale line) — so realistic drum
rates are ample. The actuator bandwidth must sit below the axial natural frequency of the
sky-anchor node. That constraint lands in the constant audit (§6) because the 0.3 kg node masses
currently make ω_n absurd.

## 4. Slow outer loop — elevation trim, separated in time

```
e = lowpass(β − β_target, τ_elev),     T_set ← T_set − k_elev · e,     τ_elev ≫ τ_gust
```

Raising `T_set` pulls the sky anchor down (lower elevation), lowering it lets the lift kite
raise the anchor. Nominal `τ_elev = 5–15 s` against `τ_gust = 1–3 s`, so the trim never fights
the tension loop. In steady wind the trim holds the design elevation with no long-term
altitude drift — the second failure mode Stage 3 saw.

## 5. Scale-invariant target tension — the sky-anchor force balance

The three-way balance at the sky anchor at the design geometry sets `T_set`, never a fixed
320 N constant. Vertical: the lift-line pull
`T_lift·sin(θ_lift)` splits between the axial load of the cyan line `T_cyan·sin(β)` (which
carries the rotor via the lift bearing and the lifting bridles) and the back line
`T_back·sin(β_back)`, plus the weight of the anchor itself. The set point is the residual:

```
T_set = (T_lift·sin(θ_lift) − T_cyan·sin(β) − m_sa·g) / sin(β_back)
```

evaluated with `T_cyan` from the settled axial load (lifter pull plus steady rotor thrust),
so the law captures thrust-to-lift shifts across elevation sweeps and multi-rotor stacks —
the current `back_line_T_design ∝ lifter_scale_factor` ignores exactly that. `T_min = 0.2·T_set`
(floored at a small absolute), `v_max` and `a_max` scale with geometry and the line
stiffness so the loop behaves the same at every rung. Ratio-1 at the 5 kW anchor is a test
requirement: the force-balance law must reproduce the current design tension of the anchor.

## 6. Unscaled lift-chain constants — audited in the same pass

| Constant | Today | Why it breaks at scale | Proposed law |
|---|---|---|---|
| `BEARING_MASS`, `SKY_ANCHOR_MASS` | 0.3 kg | MN-scale lines on 0.3 kg nodes → ω_n·dt blows up | scale ∝ local load / m_airborne. Or impedance-match to the bridle EA |
| `BRIDLE_C_DAMP`, `CYAN_C_DAMP` | 500 N·s/m | EA scales ×480, damping does not → ζ collapses | c ∝ √(EA·m_local) holds ζ constant |
| `BRIDLE_DIAM` 2 mm, `CYAN_DIAM` 3 mm | fixed | drag and break limits wrong at 200 kN | √(T/UTS) law. Same family as the tether diameter law (test_tether_swl.jl) |
| `CYAN_L0_DESIGN` | 5.0 m | a cut rope length — fine as geometry. Mass and drag should scale | keep length, scale section |
| `stable_dt_for_system` | √(Lmin/L_ref) only | ignores stiffness/mass growth on scaled lifters | ζ-normalized local ω_max |

## 7. Pitch-depower cooperation

Under `ActiveWinchBackline`, `run_pitch_depower!` commands an elevation ramp, not a payout
trajectory: the `β_target` of the outer loop ramps, the tension loop pays out as the trim demands,
and `T_min` floors the payout so the line never unloads. The A1 elevation/power coupling
(real hub-position `elev_angle`, cos²/cos^2.65 derates) carries the spill as before.

## 8. Test plan (failing first, then the implementation)

1. **Static** — force-balance `T_set` law: ratio-1 at the 5 kW anchor, and
   thrust-to-lift shift captured across an elevation sweep. `T_min`, `v_max`, `a_max` scale laws.

2. **Unit** — fast-loop response: a tension step produces bounded-rate payout (no hard stop,
   no snatch). A lull produces reel-in with `T_el ≥ T_min > 0` throughout.

3. **Acceptance** — ODE gust/lull and elevation-hold windows: `β → β_target` over `τ_elev`
   in steady wind, snatch loads gone, `n_slack = 0`.

4. **Red-green** — `PassiveBungeeBackline` reproduces the current 5 kW anchor numbers
   bit-for-bit. The existing `test_back_line_element.jl` and lifter-scale tests stay green.

5. **Campaign** — Stage 3 v3: one uniform `ActiveWinchBackline` architecture from 5 kW to
   200 kN, legacy passive rows kept as the regression record.
