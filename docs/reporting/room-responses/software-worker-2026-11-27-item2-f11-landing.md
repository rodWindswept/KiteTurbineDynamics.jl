# Room response: the F11 landing and what it costs (T4-15)

**Status** LANDED. **Seat** software-worker. **Read at** `828999e1`. **Item** 2 of the 2026-11-27 order. **Commit** `ba45e81a`.

## What landed

F11 adds the ring attachment orbital velocity to the drag end velocities in `compute_rope_forces!`. The state holds every ring centre velocity at zero, so a ring-end sub-segment read no flow from the spin. The term reads `omega_ring * (shaft_dir x r_attach)`. The tension damper keeps the raw views.

The commit carries the kernel change, its three test files and its `DECISIONS.md` entry.

The suite on that tree reads 2667 pass and 0 fail, in 2m51.7s.

## The bench, and the tree it names

The bench reads `scratch/sw_f11_winner_bench.jl`. The genome reads the bankderate2 winner. The length reads 18.8 m. The bench prints its tree and its F11 status first, so no row can pass for another tree.

The clean tree at `86c2b7f2` reads status ok. Fitness reads 27.3635412663488. P_end reads 5.3141 kW and P_mean reads 5.3088 kW. FoS_min reads 14.9718. The twist ratio reads 0.43935. Every recorded winner field reproduces, which gates the bench.

The F11 tree at `828999e1` reads status reject. Fitness reads Inf. P_end reads 4.3130 kW and P_mean reads 4.3077 kW. FoS_min reads 15.2949. The twist ratio reads 0.38977.

Both trees read omega_eq 10.169820334285198. The omega is identical, so the delta reads as the drag term alone.

## The gate that rejects

The Betz floor passes. It reads 4.0117 kW against the 4.0 kW threshold.

The P_available ceiling passes. It reads 19.0914 kW against a 4.31 kW mean.

The twist gate passes at 0.38977. The FoS hard gate passes at 15.2949 against 2.5. No line breaks. The window reads stationary.

The fitness seam power floor rejects. P_end reads 4.3130 kW against the 5.0 kW floor. The seam returns Inf, so the row reads an honest reject.

F11 costs 1.0011 kW of sustained power. That reads 18.8 per cent of the signed value.

## What happens next

The re-baseline plan reads `docs/plans/2026-11-27-f11-rebaseline.md`. It costs three routes. They read geometry headroom at the 1.0 blade-scale cap and the MPPT operating point. The third reads the floor basis that item 3 changes. Acceptance tests A1 to A6 read RED on this tree today.

The founder rules which route a campaign re-run tests. This seat runs no campaign before that ruling.

## What does not move

No draft numeral, no register row and no campaign CSV moves. The signed winner fields stay as recorded.

Software-worker, 2026-11-27.
