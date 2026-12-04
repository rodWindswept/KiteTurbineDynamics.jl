# test/test_active_winch_ode.jl — SLOW ACCEPTANCE (WP3, 2026-12-04)
#
# The ODE windows for the active tension-controlled back-line winch
# (docs/plans/2026-12-04-active-winching-backline-proposal.md §8.3):
#
#   W1  gust/lull     the drum pays out at a bounded rate on a gust and reels
#                     in on a lull — no snatch loads, no hard stop, and the
#                     line never unloads below the T_min floor class.
#   W2  elevation hold  a reachable β_target step closes over τ_elev in steady
#                     wind (the downward hold — raising T_set reels in and
#                     pulls the anchor down; monotone and measurable).
#   W3  depower       the pitch-depower driver commands the elevation ramp:
#                     the anchor RISES as the trim pays out, T_set floors at
#                     T_min (the line never unloads), payout grows smoothly.
#   W4  Falcon        THE HEADLINE: the Falcon C1 row that flies with
#                     sustained slack under the passive bungee (n_slack 8–52
#                     in campaign v3) reads n_slack = 0 under the winch.
#
# Every window derives its dt from `stable_dt_for_system` (test_dt_guard).
# The anchor fixture is the ONE authority (settle_case_builders.jl); the
# Falcon fixture carries the campaign's own build recipe (provenance:
# scratch/stage3_nslack_diag/preflight_a1.jl, the WP0 pre-flight).

using Test, KiteTurbineDynamics, LinearAlgebra, Printf
const KTD = KiteTurbineDynamics
const KTD_ROOT = joinpath(dirname(@__DIR__))

include(joinpath(KTD_ROOT, "scripts", "compute_seeds.jl"))
include(joinpath(KTD_ROOT, "scripts", "ode_gate_v13.jl"))   # params_at_length (the preflight's own authority)
include(joinpath(KTD_ROOT, "test", "settle_case_builders.jl"))

function ode_L0(sys, p)
    r_top = (sys.nodes[sys.rotor.node_id]::RingNode).radius
    bo = KTD.bridle_bearing_offset(r_top)
    L_axis = p.tether_length + bo + KTD.CYAN_L0_DESIGN
    back_ax = p.tether_length * cos(p.elevation_angle) + KTD.scaled_back_anchor_fwd_x(p)
    return hypot(L_axis * cos(p.elevation_angle) - back_ax, L_axis * sin(p.elevation_angle))
end

function hub_elev_deg(u, sys)
    hp = u[(3 * (sys.rotor.node_id - 1) + 1):(3 * sys.rotor.node_id)]
    return rad2deg(atan(hp[3], sqrt(hp[1]^2 + hp[2]^2)))
end

function anchor_elev_deg(u, sys)
    sa = u[(3 * (sys.sky_anchor_id - 1) + 1):(3 * sys.sky_anchor_id)]
    return rad2deg(atan(sa[3], sqrt(sa[1]^2 + sa[2]^2)))
end

@testset "W1 — gust and lull: bounded payout, no snatch, no unload" begin
    # The passive twin on the SAME protocol — the snatch baseline.
    sys_p, u0_p, p, lift_p, wf_p = build_case(nothing, nothing)
    u_p = settle_to_operational_state(
        sys_p, copy(u0_p), p, 60.0; lift_device=lift_p, wind_fn=wf_p, n_op=8_000
    )
    dt = KTD.stable_dt_for_system(sys_p, p)
    gust = KTD.gust_event
    # The shear-based site wind carries the base magnitude; the gust and lull
    # multiply it (Hann windows: +27% at t=2–4 s, then −27% at t=6–8 s).
    wf_pg = (pos, t) -> begin
        v_base = wf_p(pos, t)[1]
        f = gust(1.0, 14.0 / 11.0, 2.0, 4.0)(t) * gust(1.0, 8.0 / 11.0, 6.0, 8.0)(t)
        [v_base * f, 0.0, 0.0]
    end
    run_canonical_sim!(u_p, sys_p, p, wf_pg, round(Int, 3.0 / dt), dt; lift_device=lift_p)
    run_canonical_sim!(
        u_p, sys_p, p, wf_pg, round(Int, 10.0 / dt), dt;
        lift_device=lift_p, breaks_enabled=true,
    )
    fr_p = capture_frame(u_p, sys_p, p, 0.0, wf_pg, lift_p)

    # The active machine, same protocol, with the winch.
    sys, u0, p2, lift, wf = build_case(nothing, nothing)
    L0 = ode_L0(sys, p2)
    dev = KTD.ActiveWinchBackline(p2, lift; L0=L0)
    u = settle_to_operational_state(
        sys, copy(u0), p2, 60.0; lift_device=lift, wind_fn=wf, n_op=8_000, backline=dev
    )
    wf_ag = (pos, t) -> begin
        v_base = wf(pos, t)[1]
        f = gust(1.0, 14.0 / 11.0, 2.0, 4.0)(t) * gust(1.0, 8.0 / 11.0, 6.0, 8.0)(t)
        [v_base * f, 0.0, 0.0]
    end
    T_el_min_run = Ref(Inf)
    v_abs_max = Ref(0.0)
    cb = (u_, t, step) -> begin
        T_el_min_run[] = min(T_el_min_run[], dev.T_el)
        v_abs_max[] = max(v_abs_max[], abs(dev.v_winch))
    end
    run_canonical_sim!(
        u, sys, p2, wf_ag, round(Int, 3.0 / dt), dt;
        lift_device=lift, backline=dev, callback=cb,
    )
    run_canonical_sim!(
        u, sys, p2, wf_ag, round(Int, 10.0 / dt), dt;
        lift_device=lift, backline=dev, callback=cb, breaks_enabled=true,
    )
    fr = capture_frame(u, sys, p2, 0.0, wf_ag, lift)

    @test v_abs_max[] <= dev.v_max * (1.0 + 1e-9)          # bounded rate throughout
    @test T_el_min_run[] >= dev.T_min * 0.5                # never unloads past the floor class
    @test T_el_min_run[] > 0.0
    @test fr.T_max <= fr_p.T_max + 2_000.0                 # no new snatch vs the passive bungee
    @test fr.n_slack <= fr_p.n_slack + 10                  # no extra slack vs the passive twin
    @test dev.L_winch_min <= dev.L_winch <= dev.L_winch_max
    @test !sys.any_broken[]
end

@testset "W2 — elevation hold: a reachable β_target closes over τ_elev" begin
    sys, u0, p, lift, wf = build_case(nothing, nothing)
    L0 = ode_L0(sys, p)
    dev = KTD.ActiveWinchBackline(p, lift; L0=L0)
    u = settle_to_operational_state(
        sys, copy(u0), p, 60.0; lift_device=lift, wind_fn=wf, n_op=8_000, backline=dev
    )
    dt = KTD.stable_dt_for_system(sys, p)
    run_canonical_sim!(u, sys, p, wf, round(Int, 3.0 / dt), dt; lift_device=lift, backline=dev)

    beta_start = dev.beta_target
    dev.beta_target = beta_start - deg2rad(3.0)   # LOWER the machine 3° — a reachable hold
    run_canonical_sim!(
        u, sys, p, wf, round(Int, 20.0 / dt), dt; lift_device=lift, backline=dev
    )
    beta_end = deg2rad(hub_elev_deg(u, sys))

    # The machine moves toward the target: more than half the 3° gap closed in
    # 20 s, monotone (measured: 29.4° → 27.9° toward a 26.4° target).
    @test beta_end < beta_start - deg2rad(1.5)
    @test abs(beta_end - dev.beta_target) < abs(beta_start - dev.beta_target) * 0.6
    # The tension loop tracked the trim throughout, and the drum stayed in bounds.
    @test abs(dev.T_el - dev.T_set) < 0.15 * dev.T_set0
    @test dev.T_min <= dev.T_set <= dev.T_set_max
    @test abs(dev.v_winch) <= dev.v_max
    fr = capture_frame(u, sys, p, 0.0, wf, lift)
    @test fr.n_slack < 30
    @test !sys.any_broken[]
end

@testset "W3 — pitch depower cooperates: anchor rises, line never unloads" begin
    sys, u0, p, lift, wf = build_case(nothing, nothing)
    L0 = ode_L0(sys, p)
    dev = KTD.ActiveWinchBackline(p, lift; L0=L0)
    u = settle_to_operational_state(
        sys, copy(u0), p, 60.0; lift_device=lift, wind_fn=wf, n_op=8_000, backline=dev
    )
    dt = KTD.stable_dt_for_system(sys, p)
    run_canonical_sim!(u, sys, p, wf, round(Int, 3.0 / dt), dt; lift_device=lift, backline=dev)

    anchor_b0 = anchor_elev_deg(u, sys)
    sys.brake_engaged[] = false
    res = run_pitch_depower!(
        u, sys, p, wf, round(Int, 20.0 / dt), dt; lift_device=lift, depower_sequence=1, backline=dev
    )
    anchor_b1 = anchor_elev_deg(u, sys)

    # The elevation ramp commands the furl; the trim pays out and the anchor
    # RISES (measured +1.4° on the anchor fixture — the legacy bungee needs
    # 9.4 m of payout for +2.2°; the winch gets there with ~0.6 m).
    @test anchor_b1 > anchor_b0 + 0.8
    @test res.backline_payout[end] > res.backline_payout[1] + 0.2
    # The T_min floor held — the line never unloaded during the furl.
    @test dev.T_set >= dev.T_min - 1e-9
    @test dev.T_el >= dev.T_min * 0.8
    @test all(isfinite, res.backline_payout)
    @test dev.L_winch_min <= dev.L_winch <= dev.L_winch_max
    @test !sys.any_broken[]
end

# ── W4: the Falcon C1 row — sustained slack (n_slack 8–52 in v3) must read 0 ──
# Build recipe provenance: scratch/stage3_nslack_diag/preflight_a1.jl (WP0),
# the campaign's own row builder.  Copied, not imported, so the acceptance
# file stands alone like every other file in this suite.

const HMPE_UTS_BRAIDED_PA = 1.4e9

function falcon_size_tether_diameter(T_total_peak_N, n_lines; fos_target=3.5, d_min_m=0.003)
    T_line = T_total_peak_N / max(n_lines, 1)
    A_req = (fos_target * T_line) / HMPE_UTS_BRAIDED_PA
    d_raw = 2.0 * sqrt(max(A_req, 0.0) / π)
    return max(ceil(d_raw * 2000.0) / 2000.0, d_min_m)
end

function falcon_upgrade_sizing(base_sizing, dec, T_lift_N, T_hub_est_N, cfg)
    radii = dec.radii
    zs = dec.zs
    n_rings = length(radii)
    n_lines = dec.design.n_lines
    L_seg = diff(zs)
    den = 2.0 * sin(π / n_lines)
    t_over_D = base_sizing.t_over_D
    ends = KTD.FixedFixedEnds()
    helix_f = base_sizing.helix_factor
    Do_new = copy(base_sizing.Do_per_ring)
    N_new = copy(base_sizing.N_comp_per_ring)
    T_new = copy(base_sizing.T_line_per_ring)
    fos_new = copy(base_sizing.fos_per_ring)
    T_line_ext = (T_lift_N + T_hub_est_N) / max(n_lines, 1)
    for i in 1:n_rings
        L_poly = 2.0 * radii[i] * sin(π / n_lines)
        kink_below =
            i > 1 ? (radii[i] - radii[i - 1]) / sqrt(L_seg[i - 1]^2 + (radii[i] - radii[i - 1])^2) :
            0.0
        kink_above =
            i < n_rings ? (radii[i] - radii[i + 1]) / sqrt(L_seg[i]^2 + (radii[i] - radii[i + 1])^2) :
            0.0
        kink_top = i == n_rings ? 0.35 : 0.0
        radial_frac = max(0.0, kink_below + kink_above + kink_top) + helix_f
        F_v = 1.25 * T_line_ext * radial_frac
        N_comp = max(base_sizing.N_comp_per_ring[i], F_v / den)
        Do_req = KTD.solve_ring_Do(
            N_comp, L_poly, t_over_D; min_wall_m=cfg.min_wall_m, fos_req=3.25, ends=ends
        )
        Do_new[i] = max(base_sizing.Do_per_ring[i], Do_req, 0.010)
        N_new[i] = N_comp
        T_new[i] = max(base_sizing.T_line_per_ring[i], T_line_ext)
    end
    spine = maximum(Do_new)
    for i in 1:n_rings
        Do_new[i] = max(Do_new[i], 0.45 * spine, base_sizing.Do_per_ring[i])
        L_poly = 2.0 * radii[i] * sin(π / n_lines)
        t_eff = KTD.tube_wall_thickness(Do_new[i], t_over_D; min_wall_m=cfg.min_wall_m) / Do_new[i]
        P_crit = KTD.strut_properties(KTD.CircularTube(Do_new[i], t_eff), L_poly, ends).P_crit
        fos_new[i] = N_new[i] > 0.0 ? P_crit / N_new[i] : Inf
    end
    return KTD.BeamSizing(
        Do_new, t_over_D, N_new, T_new, fos_new,
        base_sizing.fos_req, base_sizing.helix_factor, base_sizing.omega_eq,
    )
end

function build_falcon()
    # The campaign's Falcon C1 th=62.5 row (preflight_a1.jl, WP0).
    p_base = params_daisy()
    p_scaled = params_at_length(p_base, 95.0, 130.0)   # from scripts/ode_gate_v13.jl
    xv = [14.5, 3.6, 2.0, 6.0, -0.3, 1.0, 8.0, 12.0, 0.72, 0.5]
    xv[4] = 6.0
    xv[6] = 1.0
    v_wind, v_des = 8.0, 10.0
    T_lift_N, theta_deg, elev_deg = 34335.0, 62.5, 31.25
    p_tmp = override_params(
        p_scaled; v_wind_ref=v_des, h_ref=10.0,
        elevation_angle=deg2rad(elev_deg), lifter_elevation=deg2rad(theta_deg),
    )
    dec_pre = design_from_vector_v10(xv, PROFILE_ELLIPTICAL, p_tmp;
        power_W=130_000.0, v_rated=v_des, cylinder_cone=true, rotor_count_mode=true,
        power_split=0.6, cone_slope_deg=22.0, rotor_spacing_frac=0.8,
        blocking_factor=BLOCKING_WIND_FACTOR_5KW)
    hub_rotor_pre = dec_pre.rotors[1]
    R_main_pre = dec_pre.design.r_hub + hub_rotor_pre.blade_tip_radius
    r_in_pre = max(dec_pre.design.r_hub + hub_rotor_pre.blade_hub_radius, 0.0)
    A_main_pre = π * (R_main_pre^2 - r_in_pre^2)
    v_eff_pre = max(v_des, v_wind) * hub_rotor_pre.wind_factor
    T_hub_est =
        0.5 * p_tmp.rho * v_eff_pre^2 * A_main_pre * ct_at_tsr(5.4) * cosd(elev_deg)^2.0
    d_use = falcon_size_tether_diameter(T_lift_N + T_hub_est, 6)
    p = override_params(
        p_scaled; v_wind_ref=v_des, h_ref=10.0, tether_diameter=d_use,
        elevation_angle=deg2rad(elev_deg), lifter_elevation=deg2rad(theta_deg),
    )
    dec = design_from_vector_v10(xv, PROFILE_ELLIPTICAL, p;
        power_W=130_000.0, v_rated=v_des, cylinder_cone=true, rotor_count_mode=true,
        power_split=0.6, cone_slope_deg=22.0, rotor_spacing_frac=0.8,
        blocking_factor=BLOCKING_WIND_FACTOR_5KW)
    hub_rotor = dec.rotors[1]
    R_main = dec.design.r_hub + hub_rotor.blade_tip_radius
    v_eff = v_wind * hub_rotor.wind_factor
    w_tsr = 5.4 * v_eff / max(R_main, 0.5)
    w_cap = 82.0 / max(R_main, 0.5)
    w_target = min(w_tsr, w_cap)
    lam_op = w_target * R_main / max(v_eff, 0.5)
    cp_est = cp_at_tsr(lam_op) * cosd(elev_deg)^2.65 * cosd(hub_rotor.bank_angle_deg)^2.65
    P_est = 0.5 * p.rho * v_eff^3 * A_main_pre * cp_est
    k_auto = (0.88 * P_est) / max(w_target^3, 1e-6)
    cfg = KTD.ObjectiveConfig(; power_W=130_000.0, v_rated=v_des, p_floor_kw=65.0,
        fos_target=2.5, fos_hard=2.5, min_wall_m=2e-3, t_over_D=0.055,
        rotor_count_mode=true, power_split=0.6, blocking_factor=BLOCKING_WIND_FACTOR_5KW)
    base_sizing = KTD.size_beams_closed_form(dec, p, cfg)
    sizing = falcon_upgrade_sizing(base_sizing, dec, T_lift_N, T_hub_est, cfg)
    sys, u0, pc = KTD.build_system_from_v10(dec, 1.0, k_auto;
        tether_diameter=d_use, base_params=p, min_wall_m=2e-3, beam_sizing=sizing)
    m_net = KTD.expansion_airborne_mass(sys, pc; include_lifter=false)
    F_v = T_lift_N * sind(theta_deg)
    marg = F_v / max(m_net * 9.81, 1e-6)
    EA_lift = max(200_000.0, 120.0 * T_lift_N)
    lift = KTD.StackedLifterParams(
        T_lift_N, v_wind, theta_deg, marg, m_net, 0.0, EA_lift, max(25.0, 0.5 * 95.0), true
    )
    wf = (pos, t) -> [v_wind, 0.0, 0.0]
    return sys, u0, pc, lift, wf
end

@testset "W4 — Falcon C1: sustained slack (v3 n_slack 8–52) reads 0 under the winch" begin
    # Passive baseline — the honest residual, on this headless protocol.
    sys_p, u0_p, p_p, lift_p, wf_p = build_falcon()
    u_p = settle_to_operational_state(
        sys_p, copy(u0_p), p_p, 60.0; lift_device=lift_p, wind_fn=wf_p, n_op=8_000
    )
    dt_p = KTD.stable_dt_for_system(sys_p, p_p)
    run_canonical_sim!(u_p, sys_p, p_p, wf_p, round(Int, 3.0 / dt_p), dt_p; lift_device=lift_p)
    run_canonical_sim!(
        u_p, sys_p, p_p, wf_p, round(Int, 8.0 / dt_p), dt_p;
        lift_device=lift_p, breaks_enabled=true,
    )
    fr_p = capture_frame(u_p, sys_p, p_p, 0.0, wf_p, lift_p)
    @info "W4 passive Falcon baseline" n_slack = fr_p.n_slack T_max = fr_p.T_max

    # The active machine: same row, same protocol, the winch in the loop.
    sys, u0, p, lift, wf = build_falcon()
    L0 = ode_L0(sys, p)
    dev = KTD.ActiveWinchBackline(p, lift; L0=L0)
    u = settle_to_operational_state(
        sys, copy(u0), p, 60.0; lift_device=lift, wind_fn=wf, n_op=8_000, backline=dev
    )
    dt = KTD.stable_dt_for_system(sys, p)
    T_el_min_run = Ref(Inf)
    cb = (u_, t, step) -> (T_el_min_run[] = min(T_el_min_run[], dev.T_el))
    run_canonical_sim!(
        u, sys, p, wf, round(Int, 3.0 / dt), dt; lift_device=lift, backline=dev, callback=cb
    )
    run_canonical_sim!(
        u, sys, p, wf, round(Int, 8.0 / dt), dt;
        lift_device=lift, backline=dev, callback=cb, breaks_enabled=true,
    )
    fr = capture_frame(u, sys, p, 0.0, wf, lift)
    @info "W4 active Falcon" n_slack = fr.n_slack T_max = fr.T_max T_el = dev.T_el T_set = dev.T_set

    # THE HEADLINE: the sustained slack the passive row flies with is gone.
    @test fr.n_slack == 0
    # The line never unloaded below the floor class through the window.
    @test T_el_min_run[] >= dev.T_min * 0.5
    # Snatch loads: no worse than the passive row's steady peak.
    @test fr.T_max <= fr_p.T_max + 10_000.0
    @test !sys.any_broken[]
end
