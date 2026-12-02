# Doc staleness audit, baseline 2026-12-02

**Commit:** `eb2dbd5c` (master)
**Scanner:** `scripts/doc_staleness_audit.py` (updated this run)
**Snapshot:** `docs/reports/snapshots/doc-staleness-2026-12-02.json`

## Method

Mechanical lag scan over every markdown file in the repo. The walk now
excludes `.julia_depot` (gitignored dependency clones) and accepts
`.julia_depot/<pkg>/` refs as external package paths, so those refs no
longer count as broken repo refs.

## Class summary

| Class | Files | Lines |
|---|---:|---:|
| durable | 21 | 7,677 |
| ephemeral | 814 | 273,254 |
| claims-bearing | 245 | 35,344 |
| dead | 16 | 5,818 |

## Broken refs

27 live docs, 41 refs. Down from 32 docs / 54 refs on the stale tree.

Fixed in this pass:

- 8 external Tethers.jl refs in `docs/plans/2026-09-11-tethers-jl-assessment.md`
  qualified as `.julia_depot/Tethers.jl/...`
- 1 TetherDragODESolver ref each in the tether-drag plan, the settle-ODE
  handover and `DECISIONS.md`
- `test/test_multi_rotor.jl` → `scripts/test_multi_rotor.jl`
  (`docs/validation/2026-10-02-genome-index-and-preload-budget.md`)
- `test/test_bem.jl` → `test/test_bem_unified.jl`
  (`handovers/handover-2026-09-23-multirotor-bem-sizing.md`)
- `scripts/view_genome.jl` annotated as deleted in `ca601a83` in the two
  docs that referenced it

Largest remaining clusters (read context before editing, since several documents
record deletions on purpose):

| Doc | Refs |
|---|---:|
| `docs/case-notes/01_source_inventory.md` | 7 |
| `docs/plans/pre_gates_scoping.md` | 3 |
| `docs/phase-d-charts-spec.md` | 2 |
| `docs/plans/2026-06-29-dynamic-de-campaign.md` | 2 |
| `docs/plans/2026-06-30-control-first-campaign.md` | 2 |
| `docs/prd/0007-gate3-spec.md` | 2 |
| `handovers/handover-2026-07-06-prd0006.md` | 2 |
| `handovers/handover-2026-07-14-audit.md` | 2 |

## Lag

412 live docs have code newer than the doc. The top of the table is
April–May plan and design material (190–225 days), which is historical by
design. No new durable doc entered the top 12.

## Verification shortlist

| Score | Lag | Refs | Doc |
|---:|---:|---:|---|
| 723.9 | 83.1d | 89 | `docs/reports/2026-09-08-test-suite-inventory.md` |
| 535.3 | 95.2d | 5 | `docs/reports/2026-07-18-doc-staleness-audit.md` |
| 461.9 | 80.7d | 3 | `references/rotor-sizing-problem.md` |
| 399.9 | 140.8d | 11 | `docs/NOTES_LIFT_KITE.md` |

The test-suite inventory remains the first doc to verify. It has never been
claim-checked.

## Changes since 2026-07-18

| Metric | 2026-07-18 | 2026-12-02 |
|---|---:|---:|
| Claims-bearing files | 86 | 245 |
| Durable files | 13 | 21 |
| Ephemeral files | 96 | 814 |
| Dead files | 23 | 16 |

Ephemeral growth is plan, case-note and report material, not durable
reference drift. The dead-file cleanup from July has held.

## Snapshot policy

Run `python3 scripts/doc_staleness_audit.py --snapshot` for an interactive
baseline and commit the dated JSON. The weekly cron run writes the same
dated file and reports the diff against the newest committed snapshot. It
does not commit.

## Known false positives

- `docs/awes-forum-diagrams/SPEC-*`, geometric claim, zero code refs
- `KTD-paper-outline.md`, known stale, not actionable
- `DECISIONS.md` `hunt_kmppt_maxpower.jl`, correctly documents a deletion

## Undocumented defaults

The kwarg audit reports 9 HIGH after this pass (was 12). The three new
entries (`damp`, `ang_damp`, `damping_mode`) now carry inline
definition-site comments.
