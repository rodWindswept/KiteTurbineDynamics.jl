#!/usr/bin/env julia --project=.
#= ode_gate_v13.jl — re-instrumented ODE gate (generator-side power + per-segment
twist collapse detector). Replaces the hub-power gate logic in
gate_length_winners.jl / ode_gate_5kw_winner.jl.

Instruments (both read the ODE's own state):
  1. P_gen = τ_gen·ω_gnd, τ_gen from get_generator_torque — the exact function
     the ODE uses (Mode 0 MPPT extracts at the GROUND ring, src/ring_forces.jl:70).
     NOT k·ω_hub³ (which read freewheel power during collapse).
  2. Per-segment twist Δα_i = |α[i+1]−α[i]| vs the geometric crossing limit
     δα*_i = 2·asin(L_seg/√(2(L_seg²+2r²))), r = max(r_i, r_{i+1}) (conservative).
     Any segment past its limit ⇒ torsional collapse ⇒ fail regardless of power.

Window: 30 s in 5 s chunks after settle (ceiling 60, 30k ops). Also kept:
clearance ≥ 1.5 m, P_gen ≥ 5.0 kW (campaign hard floor, 2026-08-21), ω_gnd > 0.5 rad/s.

Usage: julia --project=. scripts/ode_gate_v13.jl [csv_path] [--length L] [--kw P]
=#

using KiteTurbineDynamics, Printf, LinearAlgebra
include(joinpath(@__DIR__, "compute_seeds.jl"))

const DT = 4e-5
const ELEV = π / 6
const GROUND_OFFSET = 1.0
const MIN_CLEARANCE = 1.5
const MIN_P_GEN_KW = 5.0   # campaign power floor (mass_min_fitness hard floor; was 2.5 pre-Daisy era)
const MIN_W_GND = 0.5

"""Canonical mass-aware constant-tension lift (AC-LIFT, 2026-08-20, Rod's ruling).

One lift concept+values across build, settle, ODE, gate, evaluator, runner and
tests.  `lift_for(sys, p)` is passed as the `lift_device` FUNCTION to
`evaluate_windowed` (which calls it as `lift_for(sys, pc)`), and called directly
as `lift_for(sys, pc)` by the gate and its tests."""
lift_for(sys, p) = KiteTurbineDynamics.sized_lifter_for(
    sys, p; margin=1.5, v_ref=11.0, const_tension=true)

function params_at_length(p2, L::Float64, KW::Float64)
    geo = GeometrySpec(p2.elevation_angle, p2.lifter_elevation, p2.rotor_radius,
        L, p2.trpt_hub_radius, p2.trpt_rL_ratio, p2.n_lines, p2.n_rings, p2.n_blades)
    mat = MaterialSpec(p2.tether_diameter, p2.e_modulus, p2.m_ring, p2.m_blade)
    aero = AeroSpec(p2.rho, p2.v_wind_ref, p2.h_ref, p2.cp)
    ctrl = ControlSpec(p2.i_pto, p2.k_mppt, p2.p_rated_w, p2.β_min, p2.β_max, p2.β_rate_max, p2.kp_elev)
    back = BackLineSpec(p2.EA_back_line, p2.c_back_line, p2.back_anchor_fwd_x, p2.backline_payout)
    # Daisy-anchored (2026-08-21): scale from the measured 1.5 kW anchor —
    # matches run_v13_5kw_masslift.jl / smoke_masslift_v13.jl. Was 10.0 (10 kW
    # DRR theory), which gated a DIFFERENT machine than the campaign.
    scaled = mass_scale(SystemParams(geo, mat, aero, ctrl, back), 1.5, KW)
    # LENGTH FIX (2026-08-22): mass_scale also scales the tether length by the
    # rung geom_scale, so params_at_length(18.8) silently built a 34.3 m machine.
    # L is the FINAL machine length — restore it after rung scaling.
    return override_params(scaled; tether_length=L)
end

"""Per-segment twist vs the conservative discrete geometric crossing bound δα*.
Returns (crossed, max_ratio, worst_seg, per-segment rows). α states are
free-integrated (no wrap) per src/dynamics.jl twist layout u[6N+1:6N+Nr].
Distinct from Tulloch Eq (4.34) restoring-torque peak `delta_peak`
(`trpt_twist_limit`) and R61/R63 torque margin (`trpt_torque_margin`)."""
function twist_report(u, sys, N, Nr)
    alpha = u[(6N + 1):(6N + Nr)]
    crossed = false
    max_ratio = 0.0
    worst_seg = 0
    rows = Vector{NamedTuple{(:seg, :da_deg, :dastar_deg, :ratio),Tuple{Int,Float64,Float64,Float64}}}()
    for ri in 1:(Nr - 1)
        r_i = (sys.nodes[sys.ring_ids[ri]]::RingNode).radius
        r_ip1 = (sys.nodes[sys.ring_ids[ri+1]]::RingNode).radius
        r_seg = max(r_i, r_ip1)
        p_i = u[(3 * (sys.ring_ids[ri] - 1) + 1):(3 * sys.ring_ids[ri])]
        p_ip1 = u[(3 * (sys.ring_ids[ri+1] - 1) + 1):(3 * sys.ring_ids[ri+1])]
        L_seg = norm(p_ip1 - p_i)
        dastar = rad2deg(2 * asin(min(L_seg / sqrt(2 * (L_seg^2 + 2 * r_seg^2)), 1.0)))
        da = abs(rad2deg(alpha[ri+1] - alpha[ri]))
        ratio = da / max(dastar, 1e-9)
        if ratio > max_ratio
            max_ratio = ratio
            worst_seg = ri
        end
        crossed |= da > dastar
        push!(rows, (seg=ri, da_deg=da, dastar_deg=dastar, ratio=ratio))
    end
    return (crossed=crossed, max_ratio=max_ratio, worst_seg=worst_seg, rows=rows)
end

"""Single-authority decode of a v13 winner genome → `(dec, p, xv, k_mp, bf)`.

Mirrors the decode at the top of `gate_design` and `eval_v13`
(run_v13_5kw_masslift.jl) EXACTLY: `params_at_length` on the Daisy anchor,
layout-aware gene rounding (10-D R7 or 14-D), and the full campaign decode
knobs — rotor_count_mode + three-section geometry + power_split + cone +
spacing + wake blocking.

Use this instead of hand-rolling `design_from_vector_v10` on a winner CSV.  A
local decode that omits `rotor_count_mode=true` falls back to the legacy
bitmask path and silently rebuilds a DIFFERENT machine: for the single-rotor
winner (x[6]=1.267→1) it materialises a 2-rotor stack with `bank_bottom`
live (2026-10-02 validation, docs/validation/2026-10-02-genome-index-and-preload-budget.md §2b).
"""
function decode_winner(x::Vector{Float64}; L::Float64, KW::Float64=5.0,
        p2=params_daisy())
    p = params_at_length(p2, L, KW)
    # 5 kW operating point: single source of truth (compute_seeds.jl,
    # K_MPPT_5KW_HONEST) — honest-window k sweep 2026-08-22.  k=5.39 was the
    # superseded 20 s-window sweep value (trust-log 2026-08-24 row); do NOT
    # reintroduce a local literal here.
    k_mp = KW == 5.0 ? K_MPPT_5KW_HONEST : p.k_mppt
    bf = KW == 5.0 ? BLOCKING_WIND_FACTOR_5KW : 1.0
    xv = copy(x)
    if length(xv) >= 14
        xv[8] = Float64(round(Int, clamp(xv[8], 3, 16)))     # n_lines
        xv[10] = Float64(round(Int, clamp(xv[10], 1, 3)))    # rotor_count_mode: {1,2,3}
    else
        xv[4] = Float64(round(Int, clamp(xv[4], 3, 16)))     # n_lines (R7 10-D)
        xv[6] = Float64(round(Int, clamp(xv[6], 1, 3)))      # rotor_count_mode: {1,2,3}
    end
    # 2026-08-26: decode with the SAME knobs as run_v13_5kw_masslift.jl so the
    # gate re-evaluates the machine the campaign actually built — rotor_count_mode
    # + three-section geometry + power_split + wake blocking.  The legacy default
    # decode (bitmask, full cone, no blocking) gated a DIFFERENT machine.
    dec = design_from_vector_v10(xv, PROFILE_ELLIPTICAL, p; power_W=KW * 1000.0,
        cylinder_cone=true, rotor_count_mode=true,
        power_split=0.6, cone_slope_deg=22.0,
        rotor_spacing_frac=0.8, blocking_factor=bf)
    return (dec=dec, p=p, xv=xv, k_mp=k_mp, bf=bf)
end

function gate_design(x::Vector{Float64}; L::Float64, KW::Float64=5.0,
        window_s::Float64=30.0, p2=params_daisy())
    d = decode_winner(x; L=L, KW=KW, p2=p2)
    p, k_mp, bf, xv, dec = d.p, d.k_mp, d.bf, d.xv, d.dec

    # Pre-flight clearance — ABSOLUTE tip radius (ring radius + blade_tip), via
    # the single-authority helper (was blade_tip offset alone; 2026-08-26).
    clearance = KiteTurbineDynamics.lowest_rotor_clearance(
        dec; ground_offset=GROUND_OFFSET, elevation_deg=rad2deg(ELEV))

    # R7 (2026-09-10): build the SAME closed-form sized tube the campaign
    # evaluator scores — otherwise the gate validates the legacy taper-law
    # machine, not the one that was sized.
    cfg_gate = KiteTurbineDynamics.ObjectiveConfig(;
        power_W=KW * 1000.0, v_rated=11.0, p_floor_kw=KW,
        fos_target=2.5, fos_hard=2.5, min_wall_m=2e-3, t_over_D=0.055,
        rotor_count_mode=true, power_split=0.6, blocking_factor=bf)
    sizing = KiteTurbineDynamics.size_beams_closed_form(dec, p, cfg_gate)
    sys, u0, pc = KiteTurbineDynamics.build_system_from_v10(dec, 1.0, k_mp;
        tether_diameter=p.tether_diameter, base_params=p, min_wall_m=2e-3,
        beam_sizing=sizing)
    # 2026-09-04: use the STABLE dt for this system's shortest sub-segment, not
    # the fixed DT=4e-5.  The corrected seed's transmission rings make sub-segs
    # short enough (L0 ≈ 0.29 m) that 4e-5 is 2× too coarse and blows the rope
    # tension to ~2.76 MN on the settle→run transition (false rope-break).  The
    # evaluator already uses stable_dt_for_system; align the gate.
    dt = KiteTurbineDynamics.stable_dt_for_system(sys, pc)
    wind_fn(r, t) = [p.v_wind_ref, 0.0, 0.0]
    # Canonical mass-aware constant-tension lift (AC-LIFT, 2026-08-20).
    lift = lift_for(sys, pc)
    N = sys.n_total
    Nr = sys.n_ring
    trace = Vector{NamedTuple{(:t, :w_hub, :w_gnd, :P_gen, :tau_gen, :crossed, :max_ratio),
        Tuple{Float64,Float64,Float64,Float64,Float64,Bool,Float64}}}()
    # 2026-09-13: `trpt_matched_place` now RAISES on a design point past the
    # torsional realisability cliff instead of silently clamping the twist to 90°
    # (physics-topology.md §6).  The evaluator already converts that raise into a
    # rejection (`objective_evaluator.jl:631-638`); the gate must do the same, or
    # the campaign re-gate crashes on an unrealisable winner instead of reporting
    # it rejected.  Same contract: `ok=false`, no trace.
    u = try
        settle_to_operational_state(sys, copy(u0), pc, 60.0; lift_device=lift, wind_fn=wind_fn, n_op=30_000)
    catch e
        @warn "Gate: settle refused an unrealisable design point — verdict REJECTED" exception = e
        return (ok=false, trace=trace, clearance=clearance, P_gen_final=0.0,
            w_gnd_final=0.0, w_hub_final=0.0, crossed=false, max_twist_ratio=0.0,
            line_broken=false, n_lines=dec.design.n_lines, rings=dec.n_rings,
            n_active=dec.n_active, r_hub=dec.design.r_hub, x=xv, sys=sys, pc=pc, u=u0,
            N=N, Nr=Nr, T_window_min=zeros(0, 0), T_window_max=zeros(0, 0),
            ring_fos_min=0.0, tip_speed_max=0.0)
    end
    sys.k_mppt_ref[] = k_mp

    hub_ri = (sys.nodes[sys.rotor.node_id]::RingNode).ring_idx
    gnd_ri = (sys.nodes[sys.ring_ids[1]]::RingNode).ring_idx

    # 2026-09-04 (Rod): align the gate's protocol with the evaluator's cold path.
    # The evaluator runs a 10 s relax phase between settle and the measurement
    # window; without it the settle→full-operation jump blows the rope tension up
    # numerically (~2.76 MN in 0.25 s) and the rope-break detector trips
    # spuriously.  Run 10 s of relax (2 × 5 s) before measuring so the gate
    # scores the same steady state the evaluator scored.
    for _ in 1:2
        run_canonical_sim!(u, sys, pc, wind_fn, round(Int, 5.0 / dt), dt; lift_device=lift, lin_damp=0.05)
    end

    n_sections = dec.n_rings - 1
    n_lines_gate = dec.design.n_lines
    T_window_min = fill(Inf, n_sections, n_lines_gate)
    T_window_max = zeros(n_sections, n_lines_gate)
    ring_fos_min = Inf
    tip_speed_max = 0.0
    nchunks = round(Int, window_s / 5.0)
    for chunk in 1:nchunks
        # breaks_enabled=true ONLY on the measurement window (Rod, 2026-09-16).
        # The 10 s relax above runs with detection OFF so a start-up transient
        # cannot trip it; the window is the steady state actually scored, and the
        # gate MUST be able to reject a machine whose line breaks there.
        #
        # This gate calls `run_canonical_sim!` DIRECTLY, not through
        # `objective_evaluator`.  When that function's `breaks_enabled` default
        # became `false` (commit ea78651) the gate silently lost break detection
        # entirely: a broken-line machine would have read `ok`.  Do not rely on
        # an evaluator default here.
        run_canonical_sim!(
            u, sys, pc, wind_fn, round(Int, 5.0 / dt), dt;
            lift_device=lift, lin_damp=0.05, breaks_enabled=true
        )
        t = chunk * 5.0
        w_hub = u[6N + Nr + hub_ri]
        w_gnd = u[6N + Nr + gnd_ri]
        tau_gen, _ = get_generator_torque(u, sys, p, t, wind_fn; brake_engaged=sys.brake_engaged[])
        P_gen = tau_gen * w_gnd / 1000.0   # signed (2026-08-20): reversed ring reads negative
        tr = twist_report(u, sys, N, Nr)
        for s in 1:n_sections, j in 1:n_lines_gate
            t_line = maximum(
                KiteTurbineDynamics.get_segment_tension(u, sys, pc, s, j; sub_idx=k)
                for k in 1:KiteTurbineDynamics.ROPE_SUBSEGS
            )
            if t_line < T_window_min[s, j]
                T_window_min[s, j] = t_line
            end
            if t_line > T_window_max[s, j]
                T_window_max[s, j] = t_line
            end
        end
        fos_chunk = KiteTurbineDynamics.min_ring_fos(u, sys, pc)
        if fos_chunk < ring_fos_min
            ring_fos_min = fos_chunk
        end
        for ri in 1:Nr
            w_r = abs(u[6N + Nr + ri])
            r_r = (sys.nodes[sys.ring_ids[ri]]::RingNode).radius
            v_r = w_r * r_r
            if v_r > tip_speed_max
                tip_speed_max = v_r
            end
        end
        v_hub_tip = abs(w_hub) * sys.rotor.radius
        if v_hub_tip > tip_speed_max
            tip_speed_max = v_hub_tip
        end
        for er in sys.expansion_rotors
            w_er = abs(u[6N + Nr + er.ring_idx])
            r_er_ring = (sys.nodes[sys.ring_ids[er.ring_idx]]::RingNode).radius
            v_er_tip = w_er * (r_er_ring + er.blade_tip_radius)
            if v_er_tip > tip_speed_max
                tip_speed_max = v_er_tip
            end
        end
        push!(trace, (t=t, w_hub=w_hub, w_gnd=w_gnd, P_gen=P_gen, tau_gen=tau_gen,
            crossed=tr.crossed, max_ratio=tr.max_ratio))
    end

    fin = trace[end]
    # 2026-09-04 (Rod): the gate must also reject a machine whose line broke
    # during the window.  run_canonical_sim! enables rope-break (breaks_enabled),
    # and any_broken is the dirty latch; the old condition ignored it, so a
    # line-break machine could still read "ok".
    ok = (fin.P_gen >= MIN_P_GEN_KW) && (fin.w_gnd > MIN_W_GND) && (!fin.crossed) &&
         (clearance >= MIN_CLEARANCE) && (!sys.any_broken[])
    return (ok=ok, trace=trace, clearance=clearance, P_gen_final=fin.P_gen,
        w_gnd_final=fin.w_gnd, w_hub_final=fin.w_hub, crossed=fin.crossed,
        max_twist_ratio=fin.max_ratio, line_broken=sys.any_broken[],
        n_lines=dec.design.n_lines, rings=dec.n_rings,
        n_active=dec.n_active, r_hub=dec.design.r_hub, x=xv, sys=sys, pc=pc, u=u, N=N, Nr=Nr,
        T_window_min=T_window_min, T_window_max=T_window_max,
        ring_fos_min=ring_fos_min, tip_speed_max=tip_speed_max)
end

# ── CLI ─────────────────────────────────────────────────────────────────
function parse_args()
    csv = length(ARGS) > 0 && !startswith(ARGS[1], "--") ? ARGS[1] :
          joinpath(@__DIR__, "results", "v12_5kw_coldstart", "island_1_best.csv")
    L = 18.8   # Daisy-up 5 kW length (runner default, 2026-08-21)
    KW = 5.0
    for (i, a) in enumerate(ARGS)
        if a == "--length" && i < length(ARGS)
            L = parse(Float64, ARGS[i+1])
        elseif a == "--kw" && i < length(ARGS)
            KW = parse(Float64, ARGS[i+1])
        end
    end
    return csv, L, KW
end

if abspath(PROGRAM_FILE) == @__FILE__
    csv, L, KW = parse_args()
    x = [parse(Float64, s) for s in split(strip(read(csv, String)), ",")]
    r = gate_design(x; L=L, KW=KW)
    println("=== ode_gate_v13: ", basename(csv), "  L=", L, " m  P=", KW, " kW ===")
    println("  n_lines=", r.n_lines, " rings=", r.rings, " n_active=", r.n_active,
            " r_hub=", round(r.r_hub, digits=2), " clearance=", round(r.clearance, digits=2), " m")
    println("    t(s)   ω_hub   ω_gnd   P_gen(kW)   τ_gen    crossed  twist_ratio")
    for row in r.trace
        @printf("  %5.1f  %6.2f  %6.2f  %9.2f  %8.1f  %7s  %10.1f\n",
            row.t, row.w_hub, row.w_gnd, row.P_gen, row.tau_gen,
            row.crossed ? "YES" : "no", row.max_ratio)
    end
    tr = twist_report(r.u, r.sys, r.N, r.Nr)
    if tr.worst_seg == 0
        println("  no segment wind-up (max ratio 0.0)")
    else
        println("  worst segment: ", tr.worst_seg, "  Δα=", round(tr.rows[tr.worst_seg].da_deg, digits=1),
                "° vs δα*=", round(tr.rows[tr.worst_seg].dastar_deg, digits=1), "°")
    end
    # Tip-speed sanity: every ring rim and every rotor tip must stay under
    # the ceiling (100 m/s — design point ~44 m/s at TSR 4, 11 m/s wind).
    # A diverged ring (ω ~ 1e66, NaN-frozen chain) is not "sustained power".
    hub_ok = tip_speed_sanity_ok(r.u, r.sys)
    ok = r.ok && hub_ok
    println(r.line_broken ? "  ❌ LINE BROKEN — a TRPT line exceeded 3.5% strain during the window" : "")
    println(r.ok && !hub_ok ? "  ❌ TIP SPEED VIOLATION > " * string(TIP_SPEED_CEILING_MPS) * " m/s (diverged ring/rotor)" : "")
    println(ok ? "  ✅ GATE PASSES" : "  ❌ GATE FAILS",
            "  (P_gen_final=", round(r.P_gen_final, digits=2),
            " kW, ω_gnd=", round(r.w_gnd_final, digits=2), " rad/s, crossed=", r.crossed,
            ", tip_ok=", hub_ok, ", line_broken=", r.line_broken, ")")
end
