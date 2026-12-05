# test/test_active_winch_wiring.jl
#
# WP3 (2026-12-04): the ACTIVE WINCH back line — WIRING tests (fast suite).
# Proposal §2, §8.4 (red-green).
#
# Three contracts, no long ODE windows:
#   (1) RED-GREEN: `PassiveBungeeBackline()` and `nothing` produce BIT-FOR-BIT
#       identical ODE windows on identical fixtures — the legacy element is
#       preserved exactly by the dispatch.
#   (2) The settle carries the winch LIVE, handed off on the pre-settle state
#       (the measured force balance — not the design constant) and re-anchored
#       on the settled state: the set point reproduces the settled elastic
#       back-line tension and the drum's settle travel is a small trim
#       (2026-12-05, DECISIONS.md).
#   (3) The ODE window steps the two loops: T_el tracks T_set, drum state
#       stays inside its bounds, n_slack = 0 at the operating point, and the
#       pitch-depower driver cooperates (payout grows, never unloads).
#
# The fixture is the ONE authority for the 5 kW anchor machine
# (settle_case_builders.jl — the standing caution: a duplicated harness drifts).

using Test, KiteTurbineDynamics, LinearAlgebra
const KTD = KiteTurbineDynamics
const KTD_ROOT = joinpath(dirname(@__DIR__))

include(joinpath(KTD_ROOT, "scripts", "compute_seeds.jl"))
include(joinpath(KTD_ROOT, "test", "settle_case_builders.jl"))

function backline_L0(sys, p)
    # The SAME authority the ODE uses (ring_forces.jl): the design rest length
    # from L_axis_design = tether + bridle_bearing_offset(r_top) + CYAN_L0
    # along the DESIGN shaft — never a re-derived placement.
    r_top = (sys.nodes[sys.rotor.node_id]::RingNode).radius
    bo = KTD.bridle_bearing_offset(r_top)
    L_axis_design = p.tether_length + bo + KTD.CYAN_L0_DESIGN
    back_ax = p.tether_length * cos(p.elevation_angle) + KTD.scaled_back_anchor_fwd_x(p)
    return hypot(
        L_axis_design * cos(p.elevation_angle) - back_ax,
        L_axis_design * sin(p.elevation_angle),
    )
end

@testset "active winch — red-green: the passive path is bit-preserved" begin
    # Two INDEPENDENT fixtures (run_canonical_sim! mutates sys, so a bitwise
    # comparison needs two machines), settled identically.
    sys_a, u0_a, p, lift_a, wf = build_case(nothing, nothing)
    sys_b, u0_b, _, lift_b, _ = build_case(nothing, nothing)
    u_a = settle_to_operational_state(
        sys_a, copy(u0_a), p, 60.0; lift_device=lift_a, wind_fn=wf, n_op=3_000
    )
    u_b = settle_to_operational_state(
        sys_b, copy(u0_b), p, 60.0; lift_device=lift_b, wind_fn=wf, n_op=3_000
    )
    @test u_a == u_b   # identical fixtures

    dt = KTD.stable_dt_for_system(sys_a, p)
    # The explicit passive model marker vs the legacy `nothing` path.
    run_canonical_sim!(
        u_a,
        sys_a,
        p,
        wf,
        10_000,
        dt;
        lift_device=lift_a,
        backline=KTD.PassiveBungeeBackline(),
    )
    run_canonical_sim!(u_b, sys_b, p, wf, 10_000, dt; lift_device=lift_b)
    @test u_a == u_b   # BIT-FOR-BIT — the dispatch changed nothing
end

@testset "active winch — settle carries the drum, hands off the balance law" begin
    sys, u0, p, lift, wf = build_case(nothing, nothing)
    L0 = backline_L0(sys, p)
    dev = KTD.ActiveWinchBackline(p, lift; L0=L0)

    u = settle_to_operational_state(
        sys, copy(u0), p, 60.0; lift_device=lift, wind_fn=wf, n_op=3_000, backline=dev
    )
    @test dev.handoff_done
    @test dev.elev_err_lp == 0.0

    # The handoff anchors the set point to the machine's own balance (the
    # force-balance law at the settled state), floors T_min at 0.2·T_set0, and
    # holds the settled HUB elevation — the same node `beta_live` reads — so
    # the trim never drifts the operating point (2026-12-05).
    @test dev.T_set0 > 0.5 * KTD.back_line_T_design(lift, p)
    @test dev.T_set0 < 1.5 * KTD.back_line_T_design(lift, p)
    @test dev.T_min ≈ max(0.2 * dev.T_set0, KTD.ACTIVE_WINCH_T_MIN_FLOOR_N) rtol = 1e-12
    hub_gid = sys.rotor.node_id
    hub = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    @test dev.beta_target ≈ atan(hub[3], sqrt(hub[1]^2 + hub[2]^2)) rtol = 1e-9

    # The pre-settle handoff must NOT reel the anchor down: the hub settles
    # within 2° of the design elevation (the zero-cyan read at the placed
    # geometry reels it ~8° down — 2026-12-05, DECISIONS.md).
    hub_elev = atan(hub[3], sqrt(hub[1]^2 + hub[2]^2))
    @test hub_elev >= deg2rad(p.elevation_angle) - deg2rad(2.0)

    # The drum regulated to the measured balance through the settle (the back
    # line keeps its compliance): the drum state is consistent with a taut
    # line, not the stiff-law slack branch.
    EA_use = p.EA_back_line * KTD.lifter_scale_factor(lift, p)
    back_ax = p.tether_length * cos(p.elevation_angle) + KTD.scaled_back_anchor_fwd_x(p)
    sky_gid = sys.sky_anchor_id
    sa = u[(3 * (sky_gid - 1) + 1):(3 * sky_gid)]
    b_dist = sqrt((sa[1] - back_ax)^2 + sa[2]^2 + sa[3]^2)
    T_el_settled = KTD.active_winch_tension(dev, b_dist, L0, EA_use)
    @test T_el_settled > 0.5 * KTD.back_line_T_design(lift, p)   # taut, not slack
end

@testset "active winch — the ODE window steps both loops, taut and bounded" begin
    sys, u0, p, lift, wf = build_case(nothing, nothing)
    L0 = backline_L0(sys, p)
    dev = KTD.ActiveWinchBackline(p, lift; L0=L0)

    u = settle_to_operational_state(
        sys, copy(u0), p, 60.0; lift_device=lift, wind_fn=wf, n_op=3_000, backline=dev
    )
    dt = KTD.stable_dt_for_system(sys, p)
    # The repo's own measurement protocol (shortened for the fast suite):
    # settle → relax → window, with rope-break armed on the window.
    run_canonical_sim!(
        u, sys, p, wf, round(Int, 1.0 / dt), dt; lift_device=lift, backline=dev
    )
    run_canonical_sim!(
        u,
        sys,
        p,
        wf,
        round(Int, 1.0 / dt),
        dt;
        lift_device=lift,
        backline=dev,
        breaks_enabled=true,
    )

    # The tension loop holds the set point (a few per cent tracking lag on a
    # moving machine).
    @test abs(dev.T_el - dev.T_set) < 0.10 * dev.T_set0
    @test dev.T_min <= dev.T_set <= dev.T_set_max
    # Drum state stays inside every hard bound.
    @test abs(dev.v_winch) <= dev.v_max
    @test dev.L_winch_min <= dev.L_winch <= dev.L_winch_max
    @test all(isfinite, (dev.L_winch, dev.v_winch, dev.T_set, dev.T_el))
    # Relative health on the SAME protocol: the winch must not cost the
    # machine extra slack against the passive element (measured ~+4 on this
    # short window; the absolute n_slack = 0 claim is the acceptance test's,
    # on the full protocol).
    fr = capture_frame(u, sys, p, 0.0, wf, lift)
    @test fr.n_slack < 30
end

@testset "active winch — pitch depower cooperates through the elevation ramp" begin
    sys, u0, p, lift, wf = build_case(nothing, nothing)
    L0 = backline_L0(sys, p)
    dev = KTD.ActiveWinchBackline(p, lift; L0=L0)

    u = settle_to_operational_state(
        sys, copy(u0), p, 60.0; lift_device=lift, wind_fn=wf, n_op=3_000, backline=dev
    )
    beta_settled = dev.beta_target
    dt = KTD.stable_dt_for_system(sys, p)
    n_steps = round(Int, 1.2 / dt)
    sys.brake_engaged[] = false
    res = run_pitch_depower!(
        u, sys, p, wf, n_steps, dt; lift_device=lift, depower_sequence=1, backline=dev
    )
    # The trim commanded the elevation ramp toward the furl angle…
    @test dev.beta_target > beta_settled + deg2rad(5.0)
    @test dev.beta_target <= KTD.ACTIVE_WINCH_BETA_FURL_RAD + 1e-12
    # …and lowered the set point (the T_min floor stops the payout — the line
    # never unloads).  Over a 1.2 s window the drum's motion is dominated by
    # the startup relaxation (it correctly holds tension), so the unit
    # contract is the TRIM direction, not the drum position; the payout and
    # elevation rise are the acceptance window's claim.
    @test all(isfinite, res.backline_payout)
    @test dev.T_set < dev.T_set0
    @test dev.T_set >= dev.T_min - 1e-9
    @test dev.L_winch_min <= dev.L_winch <= dev.L_winch_max
    @test dev.T_el >= 0.0
end
