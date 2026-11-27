# Room response: the P_available floor on the operating wind (T4-16)

**Status** LANDED. **Seat** software-worker. **Read at** `828999e1`. **Item** 3 of the 2026-11-27 order. **Commit** `7aad4736`.

## What was wrong

`betz_cp_floor_kw` charged the swept area at the 11.0 m/s rating wind. The decode sizes the rotor for the local wind at the hub. A taller hub holds a stronger wind.

The floor therefore charged the wrong wind. The error grew with shaft length. The measured floor read 4.0117 kW at 18.8 m. It read 3.9037 kW at 21.2 m and 3.7604 kW at 25.0 m. A 4.0 kW threshold stands against those readings. Only the winner length cleared the gate.

## The measurement

The probe reads `scratch/sw_floor_rebase_probe.jl`. It runs the campaign decode path. It prints the area, the charge, the current floor and the hub height. It also prints the local wind and the re-based floor.

The re-based closed form at the geometric hub reads 4.0224 kW at 18.8 m. It reads 4.1209 kW at 21.2 m and 4.2603 kW at 25.0 m.

The founder anchors read at the settled hub heights of 10.539 and 12.408 m. At those heights the closed form reads 4.1084 and 4.2444 kW. The anchors read 4.1085 and 4.2445.

## The change

`betz_cp_floor_kw` now charges `wind_at_altitude(v_wind_ref, h_ref, hub_altitude(L, elevation))` with `hellmann_exponent=SITE_DAISY.shear_exp`. That reads the same basis the evaluator ODE uses.

One named scalar rides the closed form: `FLOOR_WIND_CALIBRATION = 1.000546`. It reads as the founder anchor at 18.8 m divided by the closed form at that length.

The area keeps `betz_wind_normal_area` at cos^1 per projection. The charge keeps cos(elevation)^1.65 times cosd(bank)^1.65. The overall Betz ceiling, the cos^1 pins and the per-rotor ceilings do not move.

A new `betz_cp_floor_kw_at(sys, p, cfg, z)` serves a stated hub height. The test uses it to read the settled basis.

## Why the charge factors did not move

The order asked the seat to recalibrate the charge factors so the closed form matches the measured winner.

The measurement says the charge already matches. The charge stays unchanged and the wind carries the correction. The 18.8 m reading then lands 0.055 per cent from its anchor.

Moving a cosine would move the ceiling, the cos^1 pins and the per-rotor gates with it. Those pins carry a signature.

## The acceptance tests

`test/test_betz_floor_rebase.jl` landed before the code, and it reads 9 of 9 GREEN. It rides `runtests.jl`.

A1 to A3 pin the closed form at the three lengths. A4 pins the settled-hub reading to the founder anchors. A5 holds that every value clears 4.0 kW. None clears it by more than 10 per cent, so the gate still bites. A6 holds the winner bench fields.

The winner bench on the clean tree still reproduces P_end 5.3141 kW and FoS_min 14.9718. It also reproduces twist 0.43935 and fitness 27.3635412663488.

## What this does not do

It does not re-run a campaign. It does not move a number. It does not change the 5.0 kW design constant, which reads a design choice and not a measurement.

No draft numeral, no register row and no campaign CSV moves.

Software-worker, 2026-11-27.
