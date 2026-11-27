# The P_available Betz floor: re-base on the operating wind

**Status** LANDED. **Seat** software-worker. **Read at** `828999e1`. **Date** 2026-11-27.

This plan answers the 2026-11-27 work order item 3 (T4-16), founder option A.

## 1. The defect

`betz_cp_floor_kw` charged the swept area at `cfg.v_rated`, the 11.0 m/s rating wind. The decode sizes that rotor for the local wind at the hub. A longer shaft holds its hub higher, so the local wind rises with length.

The floor therefore charged the wrong wind. The error grew with length. The winner passed its own length by 0.3 per cent. It failed the longer ones on a gate its own physics satisfies.

The probe `scratch/sw_floor_rebase_probe.jl` measured this on `828999e1`:

- At 18.8 m the area reads 39.4912 m2 and the charge reads 0.77880. The floor reads 4.0117 kW and the hub reads 9.4000 m. The local wind reads 11.0077 m/s and the local floor reads 4.0202 kW.

- At 21.2 m the area reads 38.4278 m2 and the charge reads 0.77880. The floor reads 3.9037 kW and the hub reads 10.6000 m. The local wind reads 11.1983 m/s and the local floor reads 4.1187 kW.

- At 25.0 m the area reads 37.0171 m2 and the charge reads 0.77880. The floor reads 3.7604 kW and the hub reads 12.5000 m. The local wind reads 11.4652 m/s and the local floor reads 4.2579 kW.

The local wind reads `wind_at_altitude(v_wind_ref, h_ref, z_hub)` with `hellmann_exponent = SITE_DAISY.shear_exp`. The hub reads `hub_altitude(tether_length, elevation_angle)`, which reads `L sin(elevation)`.

## 2. What the re-base buys

The founder anchors read 4.0224 kW at 18.8 m. They read 4.1085 at 21.2 m and 4.2445 at 25.0 m.

The local-wind closed form with the current charge reads 4.0202, 4.1187 and 4.2579. That sits within 0.38 per cent of every anchor.

One calibration constant lifts the 18.8 m reading onto its anchor. It reads `k = 4.0224 / 4.0202 = 1.000546`. With that factor the three readings become 4.0224, 4.1209 and 4.2603.

The two longer anchors sit 0.30 and 0.37 per cent below the closed form. That gap reads as the settled hub height against the geometric one. The settled hubs stand at 10.539 and 12.408 m, against the geometric 10.600 and 12.500. Charging the settled heights gives 4.1084 and 4.2444, which match the anchors.

That reading states the anchor basis plainly. The anchors read on the settled machine. The pre-gate holds no settled state, because it runs before any ODE time. The closed form must therefore charge the geometric hub height.

The acceptance test reads both ways. It pins the closed form at the geometric hub to the calibrated values. It pins the settled-hub reading to the founder anchors.

## 3. The change

`betz_cp_floor_kw` keeps its area and its charge. It swaps the wind:

- Read `z_hub = hub_altitude(p.tether_length, p.elevation_angle)`.
- Read `v_floor = wind_at_altitude(p.v_wind_ref, p.h_ref, z_hub; hellmann_exponent=SITE_DAISY.shear_exp)`.
- Read `floor = cp * 0.5 * rho * A_ZY * charge * v_floor^3 / 1000 * FLOOR_WIND_CALIBRATION`.

`FLOOR_WIND_CALIBRATION` reads 1.000546. It carries its derivation in its comment.

Everything else holds. The area keeps `betz_wind_normal_area` at cos^1 per projection. The charge keeps cos(elevation)^1.65 times cosd(bank)^1.65. The overall Betz ceiling, the cos^1 pins and the per-rotor ceilings do not move.

A new `betz_cp_floor_kw_at(sys, p, cfg, z)` serves a stated hub height. A test uses it to read the settled basis.

## 4. Why the charge factors stay as they read

The founder asked the seat to recalibrate the charge factors so the closed form matches the measured winner. The measurement says the charge already matches. The charge stays as it reads and the wind carries the correction. The 18.8 m reading lands 0.055 per cent from its anchor.

So the recalibration reads as the single scalar above, not as a change to either cosine. Moving a cosine would move the ceiling, the cos^1 pins and the per-rotor gates with it. Those pins carry a signature.

## 5. Acceptance tests

The tests landed in `test/test_betz_floor_rebase.jl` before the code changed. They read 9 of 9 GREEN and they ride `runtests.jl`.

- A1: the closed form at 18.8 m reads 4.0224 kW within 1e-3.
- A2: the closed form at 21.2 m reads 4.1209 kW within 1e-3.
- A3: the closed form at 25.0 m reads 4.2603 kW within 1e-3.

- A4: the closed form at the settled hubs reads the founder anchors within 1e-3 relative.
- A5: every value clears 4.0 kW at the winner length. None clears it by more than 10 per cent, so the gate still bites.
- A6: the winner bench on the clean tree reproduces P_end 5.3141 kW and FoS_min 14.9718. It also reproduces twist 0.43935 and fitness 27.3635412663488.

## 6. What this does not do

It does not re-run a campaign. It does not move a number. It does not change the 5.0 kW design constant, which reads a design choice and not a measurement.

The gate still rejects a machine that cannot reach 4.0 kW of available power. What changes reads the wind that sets that available power.

Software-worker, 2026-11-27.
