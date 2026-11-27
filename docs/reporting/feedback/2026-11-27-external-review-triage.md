# External review triage: 2026-11-27

Source: `docs/reporting/feedback/2026-11-27-external-review.md`.
Relayed verbatim. Exempt from the STE gate.
This file tracks every recommendation and its disposition.

Status keys: OPEN, DONE, DEFERRED, WONTFIX, REJECTED, STALE.
DEFERRED means a seat or a call is needed.
REJECTED means the review's claim does not hold.
STALE means the current draft already fixed the item.

Priority tiers:
- **T1 definitive errors**: wrong number or internal contradiction.
- **T2 numerical or consistency**: a number does not close, or two pages disagree.
- **T3 documentation**: a method the reader cannot reconstruct.
- **T4 minor or formatting**: typos, labels, headings, provenance strings.
- **T5 release blockers**: already flagged in the draft itself.

The dispositions were read against the draft v0.93, the signed
register, the evaluator source and the figure kit records on
2026-11-27.

**Founder calls (2026-11-27, answered 2026-11-27).** The founder ruled
option A on all five calls. T3-1 adds both references. The code batch
(T2-1, T3-7, T3-8) lands with unit tests. Both probe runs execute
(T3-5, T3-6). Row 16 seats for the visual pass (T5-3). The 57 W probe
stays open as stated (T5-1).

---

## T1: definitive errors

| ID | Item | Status |
|---|---|---|
| T1-1 | Section 5 points the length screen record at section 2.3. The record sits in section 3.3 (draft line 1241). | DONE (`838ae73e` fold, `9a5991c2` code) |
| T1-2 | The appendix fixed twist block prints tau = T r0 r1 sin(delta)/L with a constant denominator. The exact form uses the twist height h(delta). The block states tau = 0 at delta = 180 deg for l >= r0 + r1. At the equality the limit is T_N sqrt(r0 r1), not zero. The code documents the same corner (`src/trpt_twist_limit.jl:121-125`). | DONE (`838ae73e` fold, `9a5991c2` code) |
| T1-3 | Section 2.4.7 states an ok design near the twist limit scores below every reject. The charge caps at 1e12 above the 1e9 reject cost. The ok design scores above (worse than) every reject. The sentence direction is wrong. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T1-4 | The review calls the appendix notation shift between (T_N, theta, h, l) and (T, delta, L) unnamed. The shift is real. | DONE (`838ae73e` fold, `9a5991c2` code) |

## T2: numerical or consistency

| ID | Item | Status |
|---|---|---|
| T2-1 | The twist charge floors 1 - r at 1e-6. The charge caps at 1e12 kg-equivalent. The runner stamps 1e9 on rejects. A feasible design with r between 1 - 1e-4.5 and 1 ranks worse than every reject. Verified in code (`src/objective_evaluator.jl:1323`, `scripts/run_v13_5kw_masslift.jl:282`). | DONE (`9a5991c2`, test_objective_seam) |
| T2-2 | The penalty decomposition on page 26 does not close against the strip objective. The extract charges the over power term on the 2-dp P_end column. The score used full precision. The CSV carries a residual column. The printed total reads 1.6524 against the score's 1.6651 with no reason stated. | OPEN. Full precision re-mint is impossible for the six historical panels (2-dp telemetry). The caption rounding note is the fix. Figures seat. |
| T2-3 | The generation 10 caption sentence reads "at that step" after a sentence that compares generation 10 to the seed. The step numbers (mass 4.7955, penalty 4.1548) compare generation 6 to generation 10. | OPEN. Figures seat reword. |
| T2-4 | The gate table reports the torsional margin above unity (2.03, +102.9 per cent). Every other row reports above its gate. The torsional gate reads 1.5. The same margin reads 1.35 times, +35.2 per cent. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T2-5 | The report does not state the formula behind the 19.1304 kW Betz ceiling. It does not state the 9.412 m reference station. The register NR-056 holds both. The abstract basis is the untilted Betz on the wind normal area. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T2-6 | The crossing limit delta-alpha-star is stated but not derived. The report does not print its value for S1 (77.27 deg). It does not print its place among the continuum floor (72.25 deg), the peak (98.859 deg) and the zero crossing (180 deg). The limit sits below 90 deg for every geometry. It tends to 90 deg as L/r grows. The code reads L_seg as the live ring centre distance. DECISIONS [2026-09-20] carries the derivation history. | DONE (`838ae73e` fold, `9a5991c2` code) |

## T3: documentation

| ID | Item | Status |
|---|---|---|
| T3-1 | Add Wacker et al. 2023 (JPCS 2626:012011) and Sanchez-Arriaga et al. 2024 (WES 9(5):1273-1287) to section 1 and the references. One framing sentence each. The 2026-10-17 review raised Sanchez-Arriaga as T3-10. It stayed deferred. This review adds Wacker. | DONE (`838ae73e`, DOIs verified 2026-11-27) |
| T3-2 | Print the projection factor formula (cosd(bank)^2.65 times cos(elev)^2.65, `src/bem.jl:149`). Print the sizing inputs behind r_rotor. State the blade mass cubic constant and the ring spacing rule. | PARTIAL. The projection factor formula folded. The ring count rule stays open. |
| T3-3 | Print the numeric margins behind the three Betz screens (register NR-027, NR-034). | OPEN. The register read and fold wait on the next pass. |
| T3-4 | Name the k range of the heavy end plateau in section 3.2. The register NR-041 reads k 4.0 to 9.0. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T3-5 | Report the ring factor of safety and segment torque margins at the 200 s extension state. The report prints only the bow values there. | DONE. 200 s margins land bench-gated at 86c2b7f2. FoS 15.337 at t=200, extension min 14.758, margins hold above 2.03. Receipt hermes-2026-11-27-probes-200s-and-length. |
| T3-6 | Re-run the three length screen on a passing genome. The signed screen ran on a genome already below the floor. It could not isolate the length trade off. | DONE with one open finding. The winner bench-gates at 18.8 m on the campaign instrument and rejects at 21.2 and 25.0 m on the drift gate with zero lift samples. The runner instrument passes all three. The disagreement is open at the software seat. |
| T3-7 | The seam parameter that carries the window end power is named P_mean in the fitness seam signature. The evaluator names it P_score. The draft discloses the mismatch. | DONE (`9a5991c2`, test_objective_seam) |
| T3-8 | The evaluator default start mode is :warm. The report records that the warm path rejects every healthy winner. Flip the default to :cold. Pass :warm where the fast path is wanted. | DONE (`9a5991c2`, test_objective_seam) |

## T4: minor or formatting

| ID | Item | Status |
|---|---|---|
| T4-1 | "Some AWE group" reads SomeAWE (section 6.1). | DONE (`838ae73e` fold, `9a5991c2` code) |
| T4-2 | Reference 15 reads "Weber, J. and eleven others". Use "et al." or list the authors. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T4-3 | State that the island seeds are 1-indexed. They read 42, 43 and 44. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T4-4 | Section 2.5 says "all three winners" without naming them. Add "the three island winners". Note that the warm path still fails them at the FoS gate. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T4-5 | The winner figure caption repeats the ring stations, twist and scale bar in two paragraphs. | OPEN. Figures seat consolidate. |
| T4-6 | The strip caption speaks of a mean and end power pair. Each card prints one value. The kit note explains the pair. Tighten the wording. | OPEN. Figures seat reword. |
| T4-7 | The drawn legend reads "swept annulus - trapezoid". The captions read "one truncated cone". | OPEN. Figures seat re-cut or caption align. |
| T4-8 | The twist limit plate axis titles overlap the tick numerals. | OPEN. Figures seat re-cut. |
| T4-9 | Confirm the Figure 1 to Figure 10 labels render in the shipped copy. The ruling of 2026-11-01 sets the set. The review saw only Figure 10. | OPEN. Figures and builder seats at rebuild. |
| T4-10 | State the lifter mass allocation of 5.0 kg where the sizing mass appears. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T4-11 | Note that the window mean speed of 13.38 rad/s reads on the ground ring and the topmost ring. | DONE (`838ae73e` fold, `9a5991c2` code) |
| T4-12 | The Nomenclature section stays empty. Track D fills it before release. | OPEN. Track D. |
| T4-13 | Add a sub-heading for the length screen history in section 3.3. | DONE (`838ae73e` fold) |
| T4-14 | The runner script `run_length_variants.jl` reads its `--genome island3` slot from the 2026-10-05 `bankderate` campaign path, while the help text reads "current campaign winner". The bankderate2 winner lives one directory over. The 2026-11-27 length screen ran twice: once on the stale path (the pre-fold genome, reproducing the signed below-floor story) and once with the explicit CSV. | RULED 2026-11-27 (founder). Fix the path and the help text. Tasked to the software seat 2026-11-27. |
| T4-15 | The 2026-11-27 probes first ran against the working tree, which carries an uncommitted physics change in `src/rope_forces.jl` (F11, rim orbital motion added to the rope-drag end velocities, comment "landed 2026-11-10"). Under that tree the evaluator rejects the winner (fitness Inf, P_end below floor) while the settle reproduces the recorded omega. The clean probes run from a worktree at HEAD (`86c2b7f2`), which holds the committed physics the campaign scored. | RULED 2026-11-27 (founder). Commit the F11 landing. Take the consequences. The seat then benches the winner under F11 and records the reject gate. The seat writes the re-baseline plan. The plan holds proposal and acceptance tests before any campaign re-run. It also holds a DECISIONS.md entry. Tasked 2026-11-27. Probe rule stands: any re-eval bench must name its tree. The bench gates against the recorded winner fields first. |
| T4-16 | The lift chain at 21.2 and 25.0 m sizes healthily: T_ref 374.5 and 390.7 N, airborne mass 25.80 and 26.32 kg, settled hub z 10.539 and 12.408 m (the L times sin 30 geometry). The founder's sky-anchor hypothesis reads ruled out by measurement. The reject-row flags (drifted true, stationary false) are `rejected_eval` stamp defaults, not measurements — the drift gate never fired. The manual window shows a healthy machine at all three lengths (P 5.31/5.53/5.84 kW, no breaks). The gate that rejects is the P_available Betz floor (`betz_cp_floor_kw < p_floor x 0.8`): 4.0117 kW at 18.8 m (passes by 0.3 per cent), 3.9037 at 21.2 and 3.7604 at 25.0 (reject). The floor evaluates the decoded rotor at the rating wind while the decode sizes the rotor for the local wind at the hub, so the longer shafts trip a gate the machine's actual physics satisfies. The per-rotor Betz gate reads 0.23 to 0.27, not binding. | RULED 2026-11-27 (founder): option A. Recalibrate the floor's charge factors. The closed form must match the measured winner. Then re-base the floor's wind on the operating local wind. Modeling change: proposal and acceptance tests before code, plus a DECISIONS.md entry. Acceptance anchors: the winner bench reproduces at 18.8 m. The re-based floors read 4.0224, 4.1085 and 4.2445 kW. Tasked 2026-11-27. |

## T5: release blockers already flagged in the draft

| ID | Item | Status |
|---|---|---|
| T4-17 | The room wakes 2026-11-27 on the founder's word. The seven keep-alive crons are recreated and the software seat carries the work order. The founder keeps the option open: a better campaign can run if the re-baseline plan needs it. | RUNNING. The software seat. |

| T5-1 | The 57 W offset between the sampled power and the load law stays open for the gate trace probe. The draft discloses it. | RULED A. Left open as the report states. |
| T5-2 | Blade root FoS, bridle drag, lifter modulation and gust cases stay model boundaries. The draft discloses each. The Wacker and Sanchez-Arriaga citations (T3-1) frame them against prior art. | DEFERRED. Model work, next report. |
| T5-3 | The convergence plate (row 16) is unseated. Two text sites point at it for the objective curve. Seat it or reword the pointers. | AWAITING VISUAL PASS. The convergence plate PNG goes to the founder 2026-11-27. |

## Stale: fixed in the current draft or build

| ID | Item | Status |
|---|---|---|
| S-1 | The exec summary wording "301 rejected" now reads the status codes "301 reject, 110 clearance_reject and 11 reject_twist". | STALE |
| S-2 | The empty parentheses where the NR-013 ext2 cites print now carry the cites in the draft and the built PDF. | STALE |
| S-3 | The blank Source columns and stray commas in the tables now carry their register rows in the draft and the built PDF. | STALE |
| S-4 | The "(36.109,)" trailing comma now reads "(36.109, NR-006)". | STALE |
| S-5 | "would rejected" now reads "would reject". | STALE |
| S-6 | "An passed design" now reads "An ok design". | STALE |
| S-7 | The review's "no objective curve prints anywhere" claim. Row 16 carries the curve. The plate is unseated (T5-3). | STALE. See T5-3. |

## Rejected: the review's arithmetic does not hold

| ID | Item | Status |
|---|---|---|
| R-1 | The review claims the Glauert cubic should read -5 a c^2. It solves a = 0.2570 with Cp = 0.5426. The printed cubic is the exact derivative of the printed Cp form. The derivative of 4a(c-a) sqrt(1-2ac+a^2) expands to -3a^3 + 7a^2 c - 3a c^2 - 2a + c. The review miscombined -2ac^2 and -ac^2. At a = 0.3434 the cubic reads -0.00004. Cp reads 0.519229 there. Cp(0.2570) reads 0.4933, not 0.5426. The row NR-086 signed these values on 2026-11-06 with an independent grid and bisection. | REJECTED. Reply shows the derivative chain. Optionally add the definition of gamma. |
| R-2 | The review states the fixed twist zero crossing condition at l = r0 + r1 as a boundary error. The equality limit is real. The draft's ">=" sign is wrong there. This part stands as T1-2. | REJECTED in part. See T1-2. |
