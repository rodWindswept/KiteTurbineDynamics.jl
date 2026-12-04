# Plan: lifter-scale line stiffness and back-anchor placement (Stage 3 Fix 3)

- **Date:** 2026-12-03
- **Branch:** `stage3-lifter-scale`
- **Ruling:** Rod, 2026-12-03 (chat). The back-line downwind ground-anchor
  offset scales with the turbine tether length. This keeps the back-line
  angle geometry. All four laws anchor at ratio 1 on the 5 kW machine. The
  bankderate2 winner and the acceptance trio reproduce themselves.
- **Handoff:** `/mnt/Windswept Energy/_hermes_brain/SESSIONS/2026-12-03-ktd-stage3-refactor-handoff.md`,
  friction point 3.

## The defect

Four load-path quantities are fixed constants sized for the 5 kW machine.

| Quantity | Fixed today | Failure at lifter scale (4 to 200 kN) |
|---|---|---|
| Back-line design tension | `BACK_LINE_T_DESIGN_N = 320 N` | The design point sits thousands of newtons past the hard stop. The line reads permanently broken. |
| Bridle stiffness | `BRIDLE_EA = 500 kN` (2 mm Dyneema) | A 2 mm bridle carries far more than its own load. |
| Lift-line stiffness | `line_EA = 200 kN` (4 mm Dyneema) | At 34 kN the 25 m line stretches about 4 m. |
| Back-anchor offset | `back_anchor_fwd_x = 11.0 m` | With a long tether the anchor sits nearly under the sky anchor. The back line steepens and the balance drifts. |

## The scaling laws

One scale authority rules all four laws. It is the design tension of the
sized lifter at the design wind, `T_ref`. The anchor is the 5 kW acceptance
machine, the S2-fold seed. Its closed-form airborne mass is 26.553470 kg.

```
T_LIFT_REF_5KW_N = 1.5 * 26.553470 * 9.81 / sind(70°) = 415.810767483185 N
s(dev, p)        = dev === nothing ? 1.0 : T_ref(dev, p) / T_LIFT_REF_5KW_N
```

1. **Back-line design tension.** `T_design = BACK_LINE_T_DESIGN_N * s(dev, p)`.
   The bi-linear element gains a fifth argument named `T_design`. It defaults
   to `BACK_LINE_T_DESIGN_N`. Existing 4-argument calls keep their behaviour.
   The ODE site in `ring_forces.jl` passes the scaled value.
2. **Bridle stiffness.** `EA_bridle = BRIDLE_EA_DESIGN * s(dev, p)`. The
   design preload applies it at the bridle build and the bridle rest-length
   sites in `initialization.jl`. The cyan splice uses the same law.
3. **Lift-line stiffness.** `sized_lifter_for` defaults `line_EA` to
   `LIFT_LINE_EA_DESIGN_N * (T_ref / T_LIFT_REF_5KW_N)` when the caller does
   not pass one. `LIFT_LINE_EA_DESIGN_N = 200_000.0`.
4. **Back-anchor offset.** The placement helper
   `scaled_back_anchor_fwd_x(p)` scales the offset with
   `tether_length * sin(elevation)`. The anchor is the 5 kW campaign build:
   `BACK_ANCHOR_REF_L_M = 18.8`, `BACK_ANCHOR_REF_ELEV_RAD = pi / 6`,
   `fwd_x = 11.0 m`. The helper replaces the raw field at every geometry
   site. It preserves the back-line angle for any tether length and
   elevation. It returns exactly 11.0 m at the 5 kW build.

Law 4 retires the 2026-09-22 field ruling for lifter scale only. That ruling
kept the forward offset fixed. It recorded a failure at 6.901 m.

The failure happened when the anchor moved but the design tension stayed
pinned at 320 N. Law 1 moves the design tension with the balance. That
failure mode cannot recur the same way. The 5 kW build keeps
`fwd_x = 11.0 m` exactly.

## Acceptance

- `test/test_lifter_scale_stiffness.jl` is new and sits in the fast suite.
- The 5 kW machine reproduces itself. Each law reads ratio 1 at the anchor.
- Each law scales linearly with `T_ref` or the tether length.
- The bi-linear element honours the passed `T_design`.
- Source guards check that the ODE and the placement sites read the helpers.
  They do not read the fixed constants.
- The full fast suite stays green. The 5 kW anchor of the acceptance trio
  must not move.
- Stage 3 re-run: Suite B ladder rows at 4 kN and above must stop failing
  with blind ROPE_BROKEN. All five fixes must land before the
  campaign-level acceptance check.
