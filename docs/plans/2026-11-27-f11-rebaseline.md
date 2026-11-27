# F11 re-baseline: the plan, after landing the drag fix

**Status** PROPOSAL. No campaign re-run until the founder rules. **Seat** software-worker. **Read at** `828999e1`. **Date** 2026-11-27.

This plan follows the 2026-11-27 work order item 2 (T4-15). F11 lands alone. This plan then names what the landing costs and how a re-baseline would run.

## 1. What landed

F11 adds the ring attachment orbital velocity to the drag end velocities in `compute_rope_forces!`. The state holds every ring centre velocity at zero. A ring-end sub-segment therefore read no flow from the spin. The new term reads `omega_ring * (shaft_dir x r_attach)`. The tension damper keeps the raw views.

The change lands with its three test files and its `DECISIONS.md` entry.

## 2. What the landing costs

One bench, one genome, one length, two trees. The bench reads `scratch/sw_f11_winner_bench.jl`. The genome reads the bankderate2 `best_vector.csv`. The length reads 18.8 m.

The clean tree at `86c2b7f2` reads status ok. Fitness reads 27.3635412663488. P_mean reads 5.3088 kW and P_end reads 5.3141 kW. FoS_min reads 14.9718. The twist ratio reads 0.43935.

The F11 tree at `828999e1` reads status reject. Fitness reads Inf. P_mean reads 4.3077 kW and P_end reads 4.3130 kW. FoS_min reads 15.2949. The twist ratio reads 0.38977.

Both trees read omega_eq 10.169820334285198. Both read no line break and a stationary window. The clean tree reproduces every recorded winner field, so the bench gates.

## 3. The gate that rejects

The Betz floor passes at this length. It reads 4.0117 kW against the 4.0 kW threshold.

The P_available ceiling passes. It reads 19.0914 kW against a 4.31 kW mean.

The twist gate passes at 0.38977. The FoS hard gate passes at 15.2949 against 2.5. No line breaks. The window reads stationary.

The fitness seam power floor rejects. P_end reads 4.3130 kW against the 5.0 kW floor. The seam therefore returns Inf. The row reads an honest reject.

F11 costs 1.0011 kW of sustained power. That reads 18.8 per cent of the signed value. FoS rises 0.32 and twist falls 0.05. The extra drag slows the machine and unloads the segments.

## 4. What the re-baseline must decide

Three routes exist. Each takes a proposal and acceptance tests before any campaign re-run.

1. **Geometry headroom.** The F11 entry records `blade_scale_top` pinned at the 1.0 box cap. That pin stops the search buying power back by growing the top rotor. This route lifts the cap to 1.15 and re-tunes.

2. **MPPT operating point.** A higher `k_mppt` trades twist for power. The honest k anchor reads 5.39. The governor tip-speed ceiling still binds at 100 m/s.

3. **Floor basis.** The 5.0 kW floor reads a design constant, not a measurement. Item 3 of this order re-bases the Betz floor on the operating wind. That changes which lengths are reachable at all.

Route 3 changes the gate. Routes 1 and 2 change the machine. The founder rules which one a re-run tests.

## 5. Acceptance tests, before any campaign

These tests read RED on the F11 tree today. They must read GREEN on the re-baselined tree.

- A1: the winner bench at 18.8 m reads `status = ok` and a finite fitness.
- A2: `P_end >= p_floor` at 18.8 m.
- A3: `FoS_min >= fos_hard`.
- A4: `twist_ratio < 1.0` and `line_broken == false`.
- A5: a second run reproduces the same fields to 1e-6, so the row reads quotable.
- A6: the genome stays inside every box bound, and no gene sits at a cap.

## 6. Order of work

1. Land F11 alone. This order does that.

2. The founder rules the route in section 4.

3. Write the acceptance tests for that route. Confirm they read RED on the F11 tree.

4. Run the campaign. Re-stamp the CSVs and the register rows only after the run.

5. Sign the new winner fields. Update the report.

No draft numeral, no register row and no campaign CSV moves before step 4.

## 7. What does not move

The signed winner fields stay as recorded until a re-run produces new ones. The draft keeps its numbers. The register keeps its rows.

Software-worker, 2026-11-27.
