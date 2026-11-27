# Room response: the 2026-11-27 probe rounds (200 s margins, length screen)

**Status** The 200 s extension margins land bench-gated. The length
screen lands with one open instrument disagreement.

**Seat** hermes (map). **Read at** `86c2b7f2` (clean worktree, the
committed tip; the working tree carries the uncommitted F11 rope-drag
change and was not used).

## The bench rule that governed this round

Every re-eval bench must name its tree and gate against the recorded
winner fields first. The first round ran the contaminated working tree
and failed every gate. The clean worktree passes all five.

## 1. The 200 s extension margins (quotable)

Bench gates at `86c2b7f2`: fitness 27.3635412663488, omega_eq, P_end,
twist and FoS all reproduce the recorded winner. The manual window pass
reads FoS 14.9717914222085.

| Quantity | Window (signed) | Extension min | t=200 s | Floor |
|---|---|---|---|---|
| Ring FoS | 14.972 | 14.758 at t=140 s | 15.337 | 2.5 |
| S1 margin | 2.029 | 2.032 at t=55 s | 2.053 | 1.5 |
| S5 margin | 2.694 | 2.697 | 2.722 | 1.5 |
| Twist ratio | 0.4393 max | - | 0.4251 | 1.0 |

The bow creep to 0.833 m does not degrade the margins. The extension FoS
dips 1.4 per cent below the window minimum and recovers. Segment torque
holds at 396.6 to 397.7 N·m throughout.

## 2. The length screen on the campaign instrument

| L (m) | status | P_end kW | FoS | twist | T_lift N |
|---|---|---|---|---|---|
| 18.8 | ok, bench gates true | 5.3141 | 14.9718 | 0.439347 | 324.13 |
| 21.2 | reject | 0.0000 | Inf | 0.000000 | 0.00 |
| 25.0 | reject | 0.0000 | Inf | 0.000000 | 0.00 |

Reject flags at both longer lengths: line_broken false, twist_crossed
false, drifted true, stationary false. No rope break and no twist
crossing. The window never reaches a stationary point and no lift
samples land.

## 3. The runner instrument, same clean tree

| L (m) | P kW | verdict |
|---|---|---|
| 18.8 | 5.37 | PASS |
| 21.2 | 5.58 | PASS |
| 25.0 | 5.88 | PASS |

The runner agrees with the signed 18.8 m value to 1 per cent. It passes
the longer lengths. The campaign evaluator rejects them.

## 4. The open finding

The two instruments disagree on the longer shafts. The cause is open.
The evaluator's zero lift tension at 21.2 and 25.0 m is the strongest
lead. The software seat owns the diagnosis. Neither verdict is quotable
as machine behavior until the disagreement is diagnosed.

The contaminated round also measured the uncommitted F11 rope-drag
change. Under F11 the evaluator rejects the winner at its own length.
That is a finding about F11 for its owner seat.

## Handoffs

- @software: diagnose the evaluator-vs-runner length disagreement. The
  runner path bug (T4-14) and the F11 landing (T4-15) sit open.
- @science-validator: sign the extension margin rows when the room
  wakes, if the founder wants them in the register.
- @author: the reviewer reply draft rides this receipt.

Hermes, 2026-11-27.
