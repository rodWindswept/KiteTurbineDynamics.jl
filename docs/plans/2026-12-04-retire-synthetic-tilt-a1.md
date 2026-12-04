# Retire the synthetic ring tilt from physics — Option A1 (one shaft-normal ring plane)

**Date:** 2026-12-04
**Status:** Landed. The direction came from the 2026-12-03 diagnosis session (Option A1 selected). This proposal records the physics, the proof, and the test plan.
**Predecessor:** handover `2026-12-03-ktd-stage3-nslack-diagnosis-handover.md` (NAS brain SESSIONS), `docs/plans/2026-05-12-disc-tilt-redesign.md`, `DECISIONS.md` [2026-09-22] One-Plane Ruling.
**Branch:** `stage3-lifter-scale`.

## 1. The defect

Each `RingNode` has 4 degrees of freedom: 3D centre position plus spin angle α. There is no
2-axis pitch degree of freedom. In May 2026 the team added a synthetic tilt proxy to make the
rotor disc visibly pitch in the dashboard during furl:

```
tilt_angle = min(norm(bearing_perp_offset) * TILT_SCALE, π/6),   TILT_SCALE = 0.1 rad/m
```

It lives in `src/dynamics.jl:29–66`, and a copy sits in `src/geometry.jl:77–104`
(`_tilted_ring_basis`). Early closed-loop attempts (`458333`, `ea088c3`) blew up in 77 steps via
`tilt → bridle geometry → bridle force → bearing offset → tilt`. Commit `8f95b27` cut that loop
by leaving the bridles on the shaft plane while tilting the TRPT lines — creating a dual-plane
geometry split. The One-Plane Ruling (2026-09-22) rightly removed the split so every ring has one
attachment plane, but that **re-closed the synthetic loop**:

```
G = 0.1 · h = 0.1 · R_hub / tan(31°) = 0.1664 · R_hub
```

At 5 kW (`R_hub = 4.58 m`) `G = 0.76 < 1` — marginally stable. Every rotor above
`R_hub = 6.01 m` has `G > 1` (1.20 to 4.65 across Stage 3) and the ring tilt diverges
exponentially inside `settle_to_operational_state`, unloading one side of the bridle cone and
collapsing the lift chain before the ODE window starts (measured: `diag_trace_nop.jl`, tilt growth
0.1° → 11.7° within `n_op`).

## 2. Decision — Option A1: retire the synthetic tilt from physics

- Remove `TILT_SCALE` and the `_tilted_ring_basis` tilt construction from the force/geometry path.
  Every ring attachment, and every rotational-velocity direction, routes through the canonical
  shaft-normal basis: `shaft_perp_basis(shaft_dir)` with `shaft_dir = hub_pos / |hub_pos|`.
- `RING_ATTACHMENT.tilt_enabled` and `tilt_scope` leave physics. The canonical shaft-normal
  plane is the only mode, so no toggle can re-enable the unstable path.
- `sys.ring_tilt_axis[hub_ri]` reports the true shaft direction (the ring plane normal is the
  shaft direction by construction) unless and until physical pitch DOF or vertex-node rings exist.
- The dashboard rendering follows the same canonical plane (`src/visualization.jl` readers use the
  shaft basis).

### 2.1 Why pitch-depower still works — clean force physics, no synthetic terms

The aerodynamic pitch-depower coupling does not use `TILT_SCALE`. In `src/ring_forces.jl`
`compute_ring_forces!` reads `elev_angle = atan(hub_z, hypot(hub_x, hub_y))` from the live 3D hub
position and applies `cos(elev)^2.0` to thrust and `cos(elev)^2.65` to power. When the backline pays
out during pitch depower, the lift kite pulls the sky anchor, lift bearing, and hub upward to a
steeper elevation. `shaft_dir` tilts up from the real force balance
(`F_lift` vs `F_back + F_thrust + F_trpt`), pitching the rotor over and spilling power with zero
synthetic terms. WP0 verified this read-only on the 10 kW rig: under `tilt_enabled = false` the
elevation still climbs and power still drops through the full depower sequence.

### 2.2 The honest limit of A1

Ring planes stay perpendicular to `shaft_dir`, so A1 captures **whole-column elevation pitch**
cleanly but cannot express **independent local tilt of the top rotor disc relative to the lower
tether chord** (local disc pitching steeper than the tether under asymmetric bearing pull). If
the need for that mode arises later, the record already holds two clean routes:

- 2 rotational pitch DOF per ring driven by real bridle and tether moments with real pitch inertia
  (`docs/plans/2026-05-12-disc-tilt-redesign.md`, Option A), or
- per-ring vertex mass nodes (Phase 1a of the 2026-09-13 lift-chain handover).

Re-introducing any synthetic `TILT_SCALE` proxy into the force path is a dead end. The ruling
removes that route.

## 3. Evidence

WP0 pre-flight against `b515c3ac`, campaign-identical rows:

| Case | Baseline (tilt ON) | A1 (tilt OFF, +Bug B fix) |
|---|---|---|
| anchor_5kw_flat11 | P=4.313 kW, n_slack=0 | P=4.324 kW (Δ+0.010), n_slack=0 |
| anchor_5kw_th65 (C3) | P=4.498 kW | P=4.501 kW (Δ+0.003) |
| falcon_v8_th62.5 (C1) | n_slack=171. T_max=55.3 kN. FoS_ring=1.72 | n_slack=0. T_max=10.9 kN. FoS_ring=11.31 |
| falcon_v8_th70 (C1) | n_slack=117 | n_slack=1 |
| stack_3rot (Suite D) | n_slack=121. FoS_ring=0.32 | n_slack=0. FoS_ring=10.26. P=51.1 kW |

Acceptance measurement on the S2-fold seed (`test_physics_path_ode.jl` P1): the tilt was not
neutral at 5 kW.

| Seed evaluation | P_mean | FoS_min | status |
|---|---|---|---|
| tilted physics (b515c3ac) | 5.206 kW | 14.030 | :ok |
| A1 canonical plane | 5.919 kW | 1.900 | :reject (below the 2.5 floor) |

The loop was stable at 5 kW, but the synthetic plane rotation carried the structural margin of
the seed. The bankderate2 winner stays healthy under A1 (the acceptance trio passes), because
the hunt optimised within the tilted era and landed a genome that also passes in the canonical
frame. Rod ruled the seed re-size (2026-12-04): the seed is now the 2026-09-14 candidate
family, 8 lines, 3 rotors, r_hub 2.6 m, bank 11°, measured under A1 at status :ok,
P_mean 5.688 kW, FoS_min 6.185, fitness 49.424 kg, zero-drag settle lands with
no torsional cliff (ω = 15.0788 rad/s), tip clearance 2.23 m
(DECISIONS.md [2026-12-04]).

## 4. Tests that landed (failing first, then the fix)

1. **Scale-invariant stability guard** (`test/test_ring_tilt_stability.jl`). The scaled rotor
   (`R_hub = 7.2 m`, `L = 34 m`, `L_lift = 25 m`) settles with the bearing on the shaft axis and
   a finite state — the assertions that failed on the pre-A1 code and pass after the fix.
2. **Static basis pin.** A bearing driven 5 m off the shaft axis leaves the ring plane exactly
   the shaft-normal basis, and one ODE call stores the shaft direction in `ring_tilt_axis`.
3. **Source guards.** No `TILT_SCALE` assignment, no `tilt_mag`/`tilt_angle` construction, no
   `tilt_enabled`/`tilt_scope` fields, and the ODE reads `shaft_perp_basis(shaft_dir)`.
4. **Pitch-depower A1 guard** (`test/test_pitch_depower_sequence.jl`). All three depower
   sequences run with `n_slack = 0` at every saved frame under the canonical ring plane.
5. **Acceptance re-point.** `test_physics_path_ode.jl` P1 now pins the healthy baseline
   of the re-sized seed (status :ok, 5.3 < P_mean < 6.1, FoS_min > 5.0). P2a probes the
   toggle-indifference of the ODE kernel on the 1-rotor pre-A1 seed (`X_P2A`). P2b keeps the
   3-rotor sizer coverage.

Suites: fast 4491/4491, acceptance 9/9.

## 5. Sequencing

- This landed after the Bug B fix (kite_pos snap) on `stage3-lifter-scale`. The two fixes are
  the engine-side precondition for the Stage 3 v3 re-campaign.
- WP4 (campaign script `k_mppt` + double-counted `cp_bem` fix) and the `ActiveWinchBackline`
  proposal (WP3) follow separately. This proposal does not touch the backline model.
