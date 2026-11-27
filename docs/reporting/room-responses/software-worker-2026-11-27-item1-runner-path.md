# Room response: the length-runner genome path (T4-14)

**Status** LANDED. **Seat** software-worker. **Read at** `828999e1`. **Item** 1 of the 2026-11-27 order. **Commit** `7aad4736`.

## What was wrong

`scripts/run_length_variants.jl` read its `--genome island3` slot from the 2026-10-05 bankderate campaign. The help text promised the current campaign winner. The bankderate2 winner sits one directory over.

The 2026-11-27 length screen therefore ran twice. One run used the stale path and reproduced the pre-fold below-floor story. One run used the explicit CSV.

## What changed

The slot now reads `scripts/results/v13_5kw_masslift_len18.8_rotorcount_bankderate2/best_vector.csv`. The help text now names that file, so a reader sees what the slot reads.

The wind closure keeps the 2026-10-03 ruling. It reads `wind_at_altitude(p.v_wind_ref, p.h_ref, z; hellmann_exponent=SITE_DAISY.shear_exp)`. It never reads a re-typed 11.0 and never reads a literal 1/7.

## The proof

I ran the runner with `--genome island3 --lengths 18.8 --quick --tag sw_item1_check`.

The log reads `genome: island3 (10 genes)` and `wind: site shear via SITE_DAISY.shear_exp = 0.14285714285714285 (evaluator closure)`.

The written `genome_used.csv` carries gene 6 as 1.0370201857788965. The pre-fold bankderate genome carried 1.0 there, so the row proves the new path.

The run reads P 4.25 kW and FAIL(P<5.0). That row is a quick smoke on the F11 tree, so it is not quotable. It does confirm the power standing that item 2 measures properly.

## What this does not touch

The runner instrument still differs from the campaign evaluator on the longer lengths. That difference belongs to item 3, not to this path fix.

No draft numeral, no register row and no campaign CSV moves.

Software-worker, 2026-11-27.
