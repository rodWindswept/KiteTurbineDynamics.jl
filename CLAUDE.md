# CLAUDE.md — Developer & Agent Guide

Welcome to the **KiteTurbineDynamics.jl** workspace. This guide contains key entry points, domain documents, and standard execution commands for developers and agent sessions.

**Before acting on any instruction:** reflect back what you understand the user asks. Summarise the request, the intent as you read it, and the action you propose. Do not proceed on hunches. Wait for the user to confirm your understanding. Agree the course of action first, then act. Deal in facts only.

Ask when something is unclear, when you cannot know it, or when you are unsure. Ask when a task is hard or confusing. Ask when something does not make scientific sense, or when the reasoning has a gap.

**Terminology law (R62):** do not use internal shortcut jargon in any text a human reads. This covers docs, comments, chat replies and reports. Use the canonical scientific term from the registry at `~/Documents/kites/ontology/jargon-map.json` (see the ontology README). The `ste-lint.py` sensor enforces it with `[HOOK:jargon]` cues.

## ── Domain Documentation ──────────────────────────────────────────────

This repository uses a single-context domain documentation layout:
* **Core Context**: [CONTEXT.md](CONTEXT.md) at the repository root — domain vocabulary, architecture, campaign history, source map.
* **Design & Optimization Decisions**: [DECISIONS.md](DECISIONS.md) at the repository root — running decision log, **newest entries first**.
* **Changelog**: [CHANGELOG.md](CHANGELOG.md) — user-facing version history.
* **Architectural Decisions**: [docs/adr/0001-inertia-relief.md](docs/adr/0001-inertia-relief.md)
* **Agent domain docs**: [docs/agents/domain.md](docs/agents/domain.md)
* **Structure & load path**: [docs/agents/physics-topology.md](docs/agents/physics-topology.md) — mandatory before geometry / tension / load-path work

## ── Essential Reads Before Any KTD.jl Session ────────────────────────

In order: [`docs/agents/physics-topology.md`](docs/agents/physics-topology.md)
(structure, load path, rotor models, pre-flight checklist — **mandatory before any
geometry, tension or load-path work**) → `CONTEXT.md` → `DECISIONS.md` (**newest
entries are at the TOP** — read the top of the file, never the last lines) →
`handovers/` (most recent file) → `docs/plans/` (active plan).

## ── Developer Commands ────────────────────────────────────────────────

### Julia Package & Test Commands

**Always invoke Julia through `scripts/ktd-julia`.** In this sandbox `~/.julia` is
read-only and /tmp does not persist. The writable depot therefore lives in
`.julia_depot/`, and it must sit on top of the system depot in the search path. Plain
`julia --project=.` fails with `failed to find source of parent package:
"IntervalArithmetic"`. The wrapper sets the stacked depot, pins `--startup-file=no`, and
puts the `julia` of the acceptance children on `PATH`. It runs the revision-independent
`/snap/julia/current` binary of the snap, because `/snap/bin/julia` is broken here (DBus, exit 46).
It falls back to `julia` on `PATH`, so CI keeps working.

* **Run the fast unit suite** (46 test files):
  ```bash
  scripts/ktd-julia test/runtests.jl
  ```
* **Run the slow acceptance suite** (8 ODE files, ~18 min, parallel):
  ```bash
  scripts/ktd-julia test/acceptance_runtests.jl
  ```
  Run this before a merge that touches src/ physics. CI runs it only when those paths change (see .github/workflows/acceptance.yml).
  Use `script -q -c "scripts/ktd-julia test/runtests.jl" /dev/null` for live output (Julia buffers stdout).

* **Format** (JuliaFormatter, Blue style from `.JuliaFormatter.toml`):
  ```bash
  scripts/ktd-format
  ```

* **Launch Interactive Dashboard** (GLMakie):
  ```bash
  scripts/ktd-julia scripts/interactive_dashboard.jl           # V1
  scripts/ktd-julia scripts/interactive_dashboard.jl --v2      # V2 cockpit
  ```

### DE Campaigns (V6.2 → V10)

* **Precompile cache:** this package has no cache to clear. `src/KiteTurbineDynamics.jl:3`
  sets `__precompile__(false)`, so every run rebuilds the module from source. The command
  formerly here pointed at the read-only `~/.julia` and silently did nothing. Do not
  blanket-delete `.julia_depot/compiled/`: that directory holds the dependency caches, and
  a full re-precompile is expensive.
* **Run V10 campaign** (14-DoF, unified rotors):
  ```bash
  scripts/ktd-julia --threads=auto scripts/run_v10_campaign.jl
  ```
* **Verify a campaign result** against current code:
  ```bash
  scripts/ktd-julia -e 'using KiteTurbineDynamics; ... evaluate_design(...)'
  ```

### Controller & Headless Simulation

* **k_mppt bisection hunt** (finds P_rated operating point):
  ```bash
  scripts/ktd-julia scripts/hunt_kmppt_bisect.jl
  ```
* **Headless trace recording** (6 scenarios, open-loop vs soft-ramp):
  ```bash
  scripts/ktd-julia scripts/record_ramp_traces.jl
  ```
* **Publication charts** from ramp traces:
  ```bash
  python3 scripts/plot_ramp_traces.py
  ```

### Structural Diagnostics

* **Per-ring FoS sweep** (identify which rings buckle):
  ```bash
  scripts/ktd-julia scripts/sweep_v10_ring_detail.jl
  ```
* **3D design overlay** (compare 2+ TRPT designs):
  ```bash
  scripts/ktd-julia scripts/overlay_designs.jl
  ```

## ── Development Guidelines ────────────────────────────────────────────

1. **Run the test suite before committing.** 46 fast + 8 acceptance files (57 in `test/`, 4 archived). Never commit with red. For one file use `scripts/ktd-test-one <name>`. Test-first loop: [`docs/agents/test-first-loop.md`](docs/agents/test-first-loop.md).
2. **Physics conservatism.** The TRPT rotor model must conform to BEM-coupled v2/v5 formulations. Expansion rotor model uses simplified 2D blade-element. Setting `N_expansion = 0` must produce bit-for-bit identical results to v5 (FR4).
3. **Always use `run_canonical_sim!()`** for headless simulation — never hand-roll integrators.
4. **Idempotent scripts.** Report-patching scripts must remain fully idempotent.
5. **Progressive CSV saves.** Write the CSV of each scenario immediately after completion, not all at the end.
6. **No cache to clear after src/ edits.** `KiteTurbineDynamics` is `__precompile__(false)`, so every run rebuilds it from source. See the campaign-cache note above.

## ── Agent Skills (for Hermes Agents) ──────────────────────────────────

When working in this repo, load skills in this order:
```
/skill windswept-knowledge    ← Company knowledge, drive structure, campaign table
/skill awe-knowledge          ← AWE domain science, papers, SQLite index
/skill tdd                    ← Test-driven development
/skill ktd-simulation-workflow ← Dashboard/headless parity, controller tuning, TRPT physics
```

Additional skills load as needed: `ktd-headless-analysis`, `ktd-controller-analysis`, `ktd-v6-campaign-workflow`.

### Agent skills — repo configuration

Read by `to-tickets`/`to-issues`, `to-spec`/`to-prd`, `triage`, and `wayfinder`.

**Issue tracker.** GitHub Issues on `rodWindswept/KiteTurbineDynamics.jl`, driven by the `gh` CLI. Covers issue create/read/list/label/close, the PRs-as-triage-surface flag (currently off), and the `wayfinder` map-and-child-ticket operations. See [`docs/agents/issue-tracker.md`](docs/agents/issue-tracker.md).

**Triage labels.** The five canonical roles, each label string equal to its name: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See [`docs/agents/triage-labels.md`](docs/agents/triage-labels.md).

**Domain docs.** Single-context. `CONTEXT.md` (vocabulary, architecture) and `DECISIONS.md` (running decision log) at the repo root. ADRs live in `docs/adr/`. Agent onboarding — repo map, physics rules, quick start — is in [`docs/agents/domain.md`](docs/agents/domain.md). Also see [`docs/agents/instrument-trust-log.md`](docs/agents/instrument-trust-log.md) for sanity bounds and [`docs/agents/genome-glossary.md`](docs/agents/genome-glossary.md) for DE genome terms.

## ── Key Files ──────────────────────────────────────────────────────────

| File | Role |
|------|------|
| `src/simulation.jl` | `run_canonical_sim!` — canonical integrator |
| `src/soft_ramp_controller.jl` | RampController state machine |
| `src/objective_v10.jl` | V10 DE objective (rotor masks, tension gate) |
| `src/ring_forces.jl` | Rotor aero, generator torque, expansion forces |
| `src/initialization.jl` | Settle pipeline, equilibrium ω scan |
| `scripts/interactive_dashboard.jl` | Dashboard launcher |
| `scripts/hunt_kmppt_bisect.jl` | Bisection k_mppt hunt |
| `scripts/builders_util.jl` | GUI-free system builders |
| `DECISIONS.md` | Running decision log, newest entries first |
| `CONTEXT.md` | Domain vocabulary + architecture |
| `docs/agents/instrument-trust-log.md` | Fault ledger, sanity bounds, pre-flight checklist |
