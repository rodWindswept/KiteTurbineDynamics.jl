# test/test_active_winch_loop.jl
#
# WP3 (2026-12-04): the ACTIVE WINCH two-loop controller — UNIT tests (fast suite).
# Proposal §3 (fast loop) and §4 (slow loop), §8.2.
#
# No ODE: the loop functions are driven directly with synthetic tensions and
# elevations.  Requirements:
#   (1) a tension step produces BOUNDED-RATE payout — |v| ≤ v_max,
#       |dv/dt| ≤ a_max, and the line lengthens smoothly (no hard stop);
#   (2) a lull produces REEL-IN with T_el ≥ T_min > 0 maintained throughout;
#   (3) the drum travel clamps are hard bounds, never exceeded silently;
#   (4) the slow loop integrates the low-passed elevation error into T_set,
#       floored at T_min (the line never unloads).

using Test, KiteTurbineDynamics, LinearAlgebra
const KTD = KiteTurbineDynamics

function anchor_dev(; k_elev_rel=KTD.ACTIVE_WINCH_K_ELEV_REL)
    p2 = params_daisy()
    geo = GeometrySpec(
        p2.elevation_angle,
        p2.lifter_elevation,
        p2.rotor_radius,
        18.8,
        p2.trpt_hub_radius,
        p2.trpt_rL_ratio,
        p2.n_lines,
        p2.n_rings,
        p2.n_blades,
    )
    mat = MaterialSpec(p2.tether_diameter, p2.e_modulus, p2.m_ring, p2.m_blade)
    aero = AeroSpec(p2.rho, p2.v_wind_ref, p2.h_ref, p2.cp)
    ctrl = ControlSpec(
        p2.i_pto, p2.k_mppt, p2.p_rated_w, p2.β_min, p2.β_max, p2.β_rate_max, p2.kp_elev
    )
    back = BackLineSpec(
        p2.EA_back_line, p2.c_back_line, p2.back_anchor_fwd_x, p2.backline_payout
    )
    p = override_params(
        mass_scale(SystemParams(geo, mat, aero, ctrl, back), 1.5, 5.0);
        tether_length=18.8,
        EA_back_line=707_000.0,
    )
    return KTD.ActiveWinchBackline(p, nothing; L0=14.2127, k_elev_rel=k_elev_rel)
end

@testset "active winch — tension step pays out at a bounded rate" begin
    dev = anchor_dev()
    dev.handoff_done = true
    dev.beta_target = deg2rad(30.0)
    dt = 4e-5   # the canonical ODE step

    # At the operating point the loop is at rest.
    @test dev.v_winch == 0.0
    KTD.step_active_winch!(dev, dev.T_set, deg2rad(30.0), dt)
    @test dev.v_winch == 0.0
    @test dev.L_winch == 0.0

    # A tension step ABOVE the set point commands payout (v > 0 lengthens the
    # line).  The first step is acceleration-limited, never a jump to v_cmd.
    T_step = dev.T_set + 100.0
    v_cmd_expect = 100.0 / dev.c_drum
    KTD.step_active_winch!(dev, T_step, deg2rad(30.0), dt)
    @test dev.v_winch > 0.0
    @test dev.v_winch <= dev.a_max * dt * (1.0 + 1e-12)   # a_max bound on the first step
    @test dev.L_winch > 0.0                               # line lengthened (payout)

    # The rate approaches v_cmd = ΔT/c_drum and NEVER exceeds v_max, however
    # large the tension error.
    v_trace = Float64[]
    for _ in 1:20_000   # 0.8 s — long enough to reach v_cmd at a_max
        KTD.step_active_winch!(dev, 1e6, deg2rad(30.0), dt)   # a violent pull
        push!(v_trace, dev.v_winch)
    end
    @test maximum(abs, v_trace) <= dev.v_max * (1.0 + 1e-12)
    @test dev.v_winch ≈ dev.v_max atol = 1e-9              # saturated at the cap
    @test all(isfinite, v_trace)
    @test all(diff(v_trace) .<= dev.a_max * dt * (1.0 + 1e-9))  # a_max holds every step

    # The payout is smooth — no hard stop exists in the active law: the line
    # keeps lengthening at the bounded rate for as long as the error persists.
    L0 = dev.L_winch
    KTD.step_active_winch!(dev, 1e6, deg2rad(30.0), dt)
    @test dev.L_winch > L0
    @test KTD.active_winch_tension(dev, 14.2127 + dev.L_winch, 14.2127, 707_000.0) == 0.0

    # ...but the drum travel is a hard bound (payout authority).
    for _ in 1:2_000_000
        KTD.step_active_winch!(dev, 1e6, deg2rad(30.0), dt)
    end
    @test dev.L_winch ≈ dev.L_winch_max atol = 1e-9
    @test dev.v_winch <= 0.0 + 1e-12   # pinned at the stop
end

@testset "active winch — a lull produces reel-in and holds T_el ≥ T_min" begin
    dev = anchor_dev()
    dev.handoff_done = true
    dev.beta_target = deg2rad(30.0)
    dt = 4e-5
    EA = 707_000.0
    L0 = 14.2127

    # The lull: the anchor drifts back toward the ground anchor, so b_dist
    # shrinks.  A lull ramps in (the wind decays over a second, not a step) and
    # the drum's acceleration bound lets it track a ramped retreat: the unit
    # contract is bounded-rate tracking holds T_el ≥ T_min throughout a lull
    # the drum can follow (|v_retreat| ≤ v_max).  A step lull beyond the drum's
    # authority slacks the line — the physical limit of any bounded winch, and
    # what the acceptance gust/lull window measures for the DESIGN-class lull.
    b_dist = L0 * (1.0 + dev.T_set / EA)   # the operating geometry, carrying T_set
    bdot_max = -0.5 * dev.v_max            # steady lull rate, within the drum's authority
    ramp_steps = round(Int, 0.2 / dt)      # the lull ramps in over 0.2 s
    T_min_trace = Float64[]
    for k in 1:50_000                      # 2 s of lull
        frac = min(k / ramp_steps, 1.0)
        b_dist = max(b_dist + bdot_max * frac * dt, 0.0)
        T_el = KTD.active_winch_tension(dev, b_dist, L0, EA)
        KTD.step_active_winch!(dev, T_el, deg2rad(30.0), dt)
        push!(T_min_trace, T_el)
    end
    # Reel-in: the drum shortens the line to restore tension.
    @test dev.L_winch < 0.0
    # The elastic tension never unloads below the T_min floor of the set point
    # (the loop holds T_el at T_set ≥ T_min throughout the tractable lull).
    @test minimum(T_min_trace) >= dev.T_min - 50.0   # tracking lag margin
    @test minimum(T_min_trace) > 0.0
    @test dev.T_el >= dev.T_min - 1e-9

    # The reel-in travel is also a hard bound (drum capacity).
    for _ in 1:2_000_000
        KTD.step_active_winch!(dev, 0.0, deg2rad(30.0), dt)
    end
    @test dev.L_winch ≈ dev.L_winch_min atol = 1e-9
end

@testset "active winch — the slow loop trims T_set, bounded at both ends" begin
    # A faster trim gain keeps the unit window short; every assertion is
    # proportional, so the gain cancels out of the contract.
    dev = anchor_dev(; k_elev_rel=0.5)
    dev.handoff_done = true
    dev.beta_target = deg2rad(30.0)
    dt = 4e-5
    T_set0 = dev.T_set

    # Steady state: zero elevation error → T_set holds.
    KTD.step_active_winch!(dev, T_set0, deg2rad(30.0), dt)
    @test dev.T_set ≈ T_set0 rtol = 1e-12

    # The machine flies HIGH (β_live > β_target): the trim RAISES T_set to reel
    # in and pull the anchor down to the target (negative feedback — raising
    # T_set pulls the sky anchor down, proposal §4 prose).  The error is
    # low-passed over τ_elev and integrated: smooth and slow, never a step.
    e = deg2rad(5.0)
    T_before = copy(dev.T_set)
    KTD.step_active_winch!(dev, T_set0, deg2rad(30.0) + e, dt)
    ΔT_one = dev.T_set - T_before
    @test ΔT_one > 0.0
    @test ΔT_one <= dev.k_elev * e * dt * (1.0 + 1e-9)   # the integrator, not a jump
    # The first step sees only the ramped share of the error (the low-pass):
    # ΔT = k_elev·e_lp·dt with e_lp = (dt/τ_elev)·e — the trim is smooth.  The
    # add to T_set rounds at ulp(T_set) ≈ 1e-13, so the subtraction carries
    # that as an absolute floor, not a relative one.
    @test ΔT_one ≈ dev.k_elev * dev.elev_err_lp * dt atol = 1e-12
    @test dev.elev_err_lp ≈ (e * dt) / dev.tau_elev rtol = 1e-9

    # A persistent high error winds T_set up to the anti-windup ceiling —
    # never unbounded (an unreachable target must not reel the line to
    # destruction).  k_elev = 0.5·T_set0 → the crossing takes ~90 s.
    for _ in 1:5_000_000   # 200 s — far past τ_elev and the ceiling crossing
        KTD.step_active_winch!(dev, T_set0, deg2rad(30.0) + e, dt)
    end
    @test dev.elev_err_lp ≈ e rtol = 1e-6
    @test dev.T_set ≈ dev.T_set_max rtol = 1e-9

    # A reversal (machine flies LOW) drives T_set back down, and the T_min
    # floor stops the payout — the line never unloads.  The low-pass takes
    # ~τ_elev to swing the error sign; the full crossing ~110 s at this gain.
    for _ in 1:5_000_000   # 200 s — the whole crossing down to the floor
        KTD.step_active_winch!(dev, T_set0, deg2rad(30.0) - e, dt)
    end
    @test dev.elev_err_lp < -e * 0.999
    @test dev.T_set ≈ dev.T_min rtol = 1e-9

    # dt ≤ 0 is a pure read: no state changes (T_el telemetry excepted).
    snap = (dev.L_winch, dev.v_winch, dev.T_set, dev.elev_err_lp)
    KTD.step_active_winch!(dev, 1e9, deg2rad(90.0), 0.0)
    @test (dev.L_winch, dev.v_winch, dev.T_set, dev.elev_err_lp) == snap
end

@testset "active winch — the trim rate cap paces a full furl" begin
    # A huge trim gain must not slam T_set to the floor during a furl: once
    # the low-passed error has built up, |dT_set/dt| is capped at T_set0/τ_rate.
    dev = anchor_dev(; k_elev_rel=2.0)
    dev.handoff_done = true
    dt = 4e-5
    T_set0 = dev.T_set
    dT_cap_per_step = (T_set0 / KTD.ACTIVE_WINCH_T_SET_RATE_TAU_S) * dt
    beta_live = deg2rad(30.0)   # the machine holds 30°, the furl demands 60°
    dev.beta_target = deg2rad(60.0)

    # First step: the low-pass itself ramps the error in (smooth, no slam).
    e = beta_live - dev.beta_target   # the furl-class error (negative)
    T_before = dev.T_set
    KTD.step_active_winch!(dev, T_set0, beta_live, dt)
    ΔT = dev.T_set - T_before
    @test ΔT < 0.0                          # machine low → T_set falls (payout)
    @test abs(ΔT) ≈ abs(dev.k_elev * dev.elev_err_lp * dt) atol = 1e-12   # the ramp, not the gain

    # Steady state: the cap binds exactly — the per-step move is T_set0/τ_rate·dt
    # (the raw gain would move 2.0·T_set0·e·dt, orders more).
    for _ in 1:round(Int, 2.0 / dt)   # 2 s — the low-pass is fully built up
        KTD.step_active_winch!(dev, T_set0, beta_live, dt)
    end
    @test dev.elev_err_lp < e * 0.15   # 2 s of τ_elev = 10 s → ~18% built
    T_mid = dev.T_set
    KTD.step_active_winch!(dev, T_set0, beta_live, dt)
    @test abs(dev.T_set - T_mid) ≈ dT_cap_per_step rtol = 1e-6

    # The whole furl crossing is paced to τ_rate: T_set0 → T_min takes
    # ~0.8·T_set0 / (T_set0/τ_rate) = 0.8·τ_rate, whatever the gain.
    for _ in 1:round(Int, 2.0 * KTD.ACTIVE_WINCH_T_SET_RATE_TAU_S / dt)
        KTD.step_active_winch!(dev, T_set0, beta_live, dt)
    end
    @test dev.T_set ≈ dev.T_min rtol = 1e-9
    # A small hold correction passes unclipped: the cap is a furl pacer, not a
    # trim killer.
    dev2 = anchor_dev(; k_elev_rel=2.0)
    dev2.handoff_done = true
    dev2.beta_target = deg2rad(30.0)
    T_b2 = dev2.T_set
    KTD.step_active_winch!(dev2, T_b2, deg2rad(31.0), dt)
    ΔT_small = dev2.T_set - T_b2
    @test ΔT_small > 0.0
    @test ΔT_small ≈ dev2.k_elev * dev2.elev_err_lp * dt atol = 1e-12   # unclipped
end
