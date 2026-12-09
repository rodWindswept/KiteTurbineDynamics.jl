#!/usr/bin/env julia --project=.
#= export_ontology_telemetry.jl — export the Windswept Ontology Core v0.5.0
axiom quantities from the reference machine's ODE gate run, as telemetry.json
for scripts/test_ontology_invariants.py.

Reference machine: the S2-class fold seed (seed_genome(5.0), L = 18.8 m) —
the same machine test/test_gate_v13.jl gates. Reuses gate_design directly for
the settle -> 2x5s relax -> 30s (6 x 5s) window protocol, twist_report,
rope-break detection, and per-line window-minimum tension sampling.

Exported quantities (all derived physics computed here; evaluator only checks):
  P_gen_w             electrical ground power at window end (W).
  A_swept_raw_m2      total raw rotor-plane swept area across main + expansion
                      rotors (m^2); cos(gamma) is applied in the wind-normal
                      Betz axiom.
  gamma_rad           live rotor-axis-to-wind skew angle (rad, R63):
                      acos(dot(shaft_dir, wind_dir)), capturing both live
                      elevation and yaw misalignment.
  cp_disc             P_gen_w / (0.5 * rho * A_swept_raw_m2 * V^3).
  cp_glauert_max      Glauert tilted-disc cubic optimum at gamma_rad (R61).
  torque_margin_min   worst-section geometry-free torque margin tau_peak / tau
                      (R61): sqrt(1 + c^2 - 2c cos(theta_op)) / sin(theta_op).
  twist_op_rad        worst-section operating twist angle (rad).
  delta_peak_rad      that section's restoring-torque peak twist angle (rad).
  tension_matrix      row-major nested (n_sections x n_lines) per-line WINDOW
                      MINIMUM tensions over the 6 x 5 s chunks (each line
                      tension at a chunk end is the max over its 4 subsegments).
=#
using KiteTurbineDynamics, LinearAlgebra, Printf, JSON3
include(joinpath(@__DIR__, "compute_seeds.jl"))
include(joinpath(@__DIR__, "ode_gate_v13.jl"))

const KW = 5.0
const L18 = 18.8

"""Solve the Glauert tilted-disc optimum induction cubic (R61/C7):
    -3a^3 + 7a^2 c - 3a c^2 - 2a + c = 0,  c = cos(gamma)
on a ∈ [0, 0.5] and return Cp_glauert_max(gamma)."""
function glauert_tilted_disc_max(gamma::Float64)
    c = cos(gamma)
    c <= 0.0 && return 0.0
    f(a) = -3.0 * a^3 + 7.0 * a^2 * c - 3.0 * a * c^2 - 2.0 * a + c
    lo, hi = 0.0, 0.5
    for _ in 1:64
        mid = 0.5 * (lo + hi)
        if f(mid) > 0.0
            lo = mid
        else
            hi = mid
        end
    end
    a_opt = 0.5 * (lo + hi)
    return 4.0 * a_opt * (c - a_opt) * sqrt(max(1.0 - 2.0 * a_opt * c + a_opt^2, 0.0))
end

"""Total unbanked, unprojected rotor-plane swept area (main + any expansion rotors)."""
function total_raw_swept_area(sys::KiteTurbineSystem)
    A = KiteTurbineDynamics.main_rotor_swept_area(sys)
    for er in sys.expansion_rotors
        ri = er.ring_idx
        r_ring = (1 <= ri <= sys.n_ring) ? (sys.nodes[sys.ring_ids[ri]]::KiteTurbineDynamics.RingNode).radius : 0.0
        r_out = r_ring + er.blade_tip_radius
        r_in = max(r_ring + er.blade_hub_radius, 0.0)
        A += π * max(r_out^2 - r_in^2, 0.0)
    end
    return A
end

function main()
    x = seed_genome(KW)
    r = gate_design(x; L=L18, KW=KW)
    d = decode_winner(x; L=L18, KW=KW)
    p, dec = d.p, d.dec

    rho = p.rho
    v = p.v_wind_ref
    P_gen_W = r.P_gen_final * 1000.0
    A_wind_normal = KiteTurbineDynamics.betz_wind_normal_area(r.sys, p)
    A_raw = total_raw_swept_area(r.sys)
    A_bank_proj = A_wind_normal / cos(p.elevation_angle)
    cp_wind_normal = P_gen_W / (0.5 * rho * A_wind_normal * v^3)
    cp_disc = P_gen_W / (0.5 * rho * A_raw * v^3)

    # Live rotor-axis-to-wind skew angle gamma (R63): wind_fn points along +x.
    hub_gid = r.sys.rotor.node_id
    hub_pos = r.u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    gnd_pos = r.u[1:3]
    shaft_vec = hub_pos .- gnd_pos
    shaft_dir = shaft_vec ./ max(norm(shaft_vec), 1e-12)
    gamma_live = acos(clamp(shaft_dir[1], -1.0, 1.0))
    elev_live = atan(shaft_vec[3], hypot(shaft_vec[1], shaft_vec[2]))
    yaw_live = atan(shaft_vec[2], shaft_vec[1])
    cp_gmax = glauert_tilted_disc_max(gamma_live)

    # Per-section line tension: window minimum (slack check), window maximum
    # (strength check), and final-state snapshot (diagnostic), all row-major.
    # Pass r.pc (the built system params with n_lines = dec.design.n_lines),
    # NOT pre-build p (whose n_lines is the Daisy anchor's).
    n_sections = r.rings - 1
    n_lines = r.n_lines
    T_win = r.T_window_min
    T_win_max = r.T_window_max
    T_fin = zeros(n_sections, n_lines)
    for s in 1:n_sections, j in 1:n_lines
        T_fin[s, j] = maximum(
            KiteTurbineDynamics.get_segment_tension(r.u, r.sys, r.pc, s, j; sub_idx=k)
            for k in 1:KiteTurbineDynamics.ROPE_SUBSEGS
        )
    end
    Trows = [collect(T_win[s, :]) for s in 1:n_sections]
    Trows_max = [collect(T_win_max[s, :]) for s in 1:n_sections]
    Trows_final = [collect(T_fin[s, :]) for s in 1:n_sections]
    slack_per_section = [count(T_win[s, :] .< 5.0) for s in 1:n_sections]
    slack_per_section_final = [count(T_fin[s, :] .< 5.0) for s in 1:n_sections]
    T_break_N = KiteTurbineDynamics.tether_breaking_load(r.pc.tether_diameter)
    T_swl_N = KiteTurbineDynamics.tether_swl(r.pc.tether_diameter)

    # R61 torsional quantities: worst-section torque margin, operating twist,
    # and restoring-torque peak (Tulloch Eq 4.34 via trpt_twist_limit).
    tr = twist_report(r.u, r.sys, r.N, r.Nr)
    line_restlen = zeros(r.Nr, n_lines)
    for (si, ss) in enumerate(r.sys.sub_segs)
        seg = r.sys.sub_seg_trpt_seg[si]
        lj = ss.end_a.line_idx
        if 1 <= seg <= (r.Nr - 1) && 1 <= lj <= n_lines
            line_restlen[seg, lj] += ss.length_0
        end
    end
    worst = (da_rad = 0.0, dpk_rad = pi / 2, margin = Inf, seg = 0)
    for row in tr.rows
        s = row.seg
        r_a = (r.sys.nodes[r.sys.ring_ids[s]]::KiteTurbineDynamics.RingNode).radius
        r_b = (r.sys.nodes[r.sys.ring_ids[s + 1]]::KiteTurbineDynamics.RingNode).radius
        l_t = sum(view(line_restlen, s, :)) / max(n_lines, 1)
        lim = KiteTurbineDynamics.trpt_twist_limit(r_a, r_b, l_t)
        dpk = lim.dcrit   # restoring-torque peak in rad (NaN when l_t < r_a + r_b)
        da = deg2rad(row.da_deg)
        if !isnan(dpk) && da > 0.0 && sin(da) > 1e-9
            c = cos(dpk)
            m = sqrt(1.0 + c^2 - 2.0 * c * cos(da)) / sin(da)
            if m < worst.margin
                worst = (da_rad = da, dpk_rad = dpk, margin = m, seg = s)
            end
        end
    end

    telemetry = Dict(
        "machine" => "s2_fold_seed_5kw",
        "gate_ok" => r.ok,
        "P_gen_final_kw" => r.P_gen_final,
        "P_gen_w" => P_gen_W,
        "w_gnd_final" => r.w_gnd_final,
        "power_coefficient" => cp_wind_normal,
        "swept_area_m2" => A_wind_normal,
        "A_swept_raw_m2" => A_raw,
        "A_swept_bank_proj_m2" => A_bank_proj,
        "n_expansion_rotors" => length(r.sys.expansion_rotors),
        "v_wind_mps" => v,
        "rho" => rho,
        "gamma_rad" => gamma_live,
        "elev_live_rad" => elev_live,
        "yaw_live_rad" => yaw_live,
        "elevation_design_rad" => p.elevation_angle,
        "cp_disc" => cp_disc,
        "cp_glauert_max" => cp_gmax,
        "max_twist_ratio" => r.max_twist_ratio,
        "crossed" => r.crossed,
        "line_broken" => r.line_broken,
        "torque_margin_min" => worst.margin,
        "worst_torque_seg" => worst.seg,
        "twist_op_rad" => worst.da_rad,
        "delta_peak_rad" => worst.dpk_rad,
        "tension_matrix" => Trows,
        "tension_matrix_max" => Trows_max,
        "tension_matrix_final" => Trows_final,
        "tether_diameter_m" => r.pc.tether_diameter,
        "tether_breaking_load_N" => T_break_N,
        "tether_swl_N" => T_swl_N,
        "ring_fos_min" => r.ring_fos_min,
        "tip_speed_max_mps" => r.tip_speed_max,
        "n_sections" => n_sections,
        "n_lines" => n_lines,
        "slack_per_section" => slack_per_section,
        "slack_per_section_final" => slack_per_section_final,
    )
    out_path = joinpath(@__DIR__, "..", "tests", "ontology", "telemetry.json")
    open(out_path, "w") do io
        JSON3.write(io, telemetry)
    end
    println(
        "gate_ok=", r.ok,
        "  P_gen=", round(r.P_gen_final; digits=2), " kW",
        "  Cp_disc=", round(cp_disc; digits=4),
        "  Cp_glauert_max=", round(cp_gmax; digits=4),
        "  gamma=", round(rad2deg(gamma_live); digits=2), " deg",
        "  torque_margin_min=", round(worst.margin; digits=3),
        "  FoS_ring_min=", round(r.ring_fos_min; digits=2),
        "  T_peak_max=", round(maximum(T_win_max); digits=1), " N (SWL=", round(T_swl_N; digits=0), ", break=", round(T_break_N; digits=0), ")",
        "  V_tip_max=", round(r.tip_speed_max; digits=2), " m/s",
        "  slack_win=", slack_per_section,
    )
    return nothing
end

main()
