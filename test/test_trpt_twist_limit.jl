# test/test_trpt_twist_limit.jl — the over-twist authority, from Tulloch (2021)
#
# The repo derived its over-twist angle from a fixed-gap kinematic and called the result
# "Tulloch's δα*". It is not his. His limit is (4.34), and for a tether shorter than the
# sum of the ring radii no limit exists at all: the lines cannot reach the axis, so they
# cannot cross (§5.3.1, §3.1.3).
#
# These tests pin the authority to the thesis and to closed forms verified before writing.
# They do not touch a call site. WP1, 2026-09-25.
using Test
using KiteTurbineDynamics

@testset "trpt_twist_limit — Tulloch (4.34)" begin
    # Tulloch's operating curve: the axial force is held, so the rings contract with the
    # twist.  τ(δ) = r_a·r_b·sin(δ) / L(δ),  L(δ)² = l_t² − r_a² − r_b² + 2·r_a·r_b·cos(δ)
    tincl(r_a, r_b, l_t, d) =
        r_a * r_b * sin(d) / sqrt(max(l_t^2 - r_a^2 - r_b^2 + 2 * r_a * r_b * cos(d), 0.0))

    # ── A. a limit exists when the tether can reach the axis ──────────────────
    # disc ≥ 0, equivalently l_t ≥ r_a + r_b.
    for (r_a, r_b, l_t, want_deg) in (
        (0.575, 0.575, 1.60, 100.36),   # live campaign seed, segments 9 and 10
        (1.175, 1.175, 3.271, 100.36),  # same ratio, larger ring
        (0.400, 0.400, 4.00, 90.58),    # large ϕ → the 90° asymptote
        (0.400, 0.400, 1.00, 104.48),   # Tulloch Fig 5.25 (R = 0.4 m, l_t = 1 m)
    )
        lim = trpt_twist_limit(r_a, r_b, l_t)
        @test lim.has_limit
        @test rad2deg(lim.dcrit) ≈ want_deg atol = 0.05
        @test 0.0 < lim.dcrit < π
    end

    # ── B. δcrit is the MAXIMUM of the operating curve ────────────────────────
    # This is the assertion the old fixed-gap formula fails: its angle is 20° low here.
    for (r_a, r_b, l_t) in
        ((0.575, 0.575, 1.60), (0.400, 0.400, 1.00), (0.400, 0.400, 4.00))
        lim = trpt_twist_limit(r_a, r_b, l_t)
        @test tincl(r_a, r_b, l_t, lim.dcrit) >
            tincl(r_a, r_b, l_t, lim.dcrit - deg2rad(3.0))
        @test tincl(r_a, r_b, l_t, lim.dcrit) >
            tincl(r_a, r_b, l_t, lim.dcrit + deg2rad(3.0))
    end

    # ── C. l_t = r_a + r_b is the boundary, and there the limit is 180° ───────
    lim2 = trpt_twist_limit(0.575, 0.575, 1.15)
    @test lim2.has_limit
    @test rad2deg(lim2.dcrit) ≈ 180.0 atol = 0.05
    # just inside the boundary there is no limit at all
    @test !trpt_twist_limit(0.575, 0.575, 1.1499).has_limit

    # ── D. a tether shorter than the sum of the radii has NO limit ────────────
    # Ten of the twelve segments on the live campaign seed sit here.
    for (r_a, r_b, l_t, want_touch_deg) in (
        (0.575, 0.575, 0.886, 100.79),   # seed segments 1–8
        (2.400, 2.400, 3.600, 97.18),    # seed segments 11–12
    )
        lim = trpt_twist_limit(r_a, r_b, l_t)
        @test !lim.has_limit
        @test lim.disc < 0
        @test isnan(lim.dcrit)
        @test isinf(trpt_torque_capacity_axial(lim, 1000.0))
        # the geometry's own end stop is the rings meeting, not a crossing
        @test rad2deg(lim.d_touch) ≈ want_touch_deg atol = 0.05
        # equal radii identity: acos(1 − l_t²/2r²) == 2·asin(l_t/2r)
        @test lim.d_touch ≈ 2 * asin(l_t / (2 * r_a))
    end

    # ── E. capacity is the PEAK. Check it against a numerical maximum ─────────
    # A test that restates the formula proves nothing. This one sweeps the curve that
    # δcrit belongs to and takes its maximum, so the closed form has to earn its place.
    function numeric_peak(r_a, r_b, l_t)
        best = 0.0
        for i in 1:359_999
            d = deg2rad(i * 0.0005)
            L2 = l_t^2 - r_a^2 - r_b^2 + 2 * r_a * r_b * cos(d)
            L2 <= 1e-12 && continue
            v = r_a * r_b * sin(d) / sqrt(L2)
            v > best && (best = v)
        end
        return best
    end

    # Strictly above the ϕ = 2 boundary, and one unequal-radius case.
    for (r_a, r_b, l_t) in (
        (0.575, 0.575, 1.60),
        (0.400, 0.400, 1.00),
        (0.575, 0.575, 1.21),      # ϕ = 2.10, the laboratory rig's ratio
        (0.800, 0.400, 1.30),      # unequal radii
        (0.400, 0.400, 4.00),      # the 90° asymptote
    )
        lim = trpt_twist_limit(r_a, r_b, l_t)
        @test trpt_torque_capacity_axial(lim, 1.0) ≈ numeric_peak(r_a, r_b, l_t) rtol = 3e-3
    end

    # ── E2. the ϕ = 2 corner, where the old tension basis collapsed ───────────
    # At exactly l_t = r_a + r_b the sin/L form is 0/0. The factored form is finite, and
    # its value is the limit: F_axial·√(r_a·r_b).
    limb = trpt_twist_limit(0.575, 0.575, 1.15)
    @test trpt_torque_capacity_axial(limb, 1.0) ≈ sqrt(0.575 * 0.575) rtol = 1e-12
    @test trpt_torque_capacity_axial(limb, 1000.0) ≈ 1000.0 * 0.575 rtol = 1e-12
    # a ϕ = 2.01 bay: the removed tension-basis cap cut this to 0.66 of the torque at 60°
    # twist. A cap at the peak can never sit below the curve that the peak belongs to.
    let r = 0.575, lt = 2.01 * 0.575
        lim = trpt_twist_limit(r, r, lt)
        @test rad2deg(lim.dcrit) ≈ 144.96 atol = 0.05
        for ddeg in (20.0, 40.0, 60.0, 90.0, 120.0)
            d = deg2rad(ddeg)
            Lax = sqrt(lt^2 - 2 * r^2 * (1 - cos(d)))
            @test trpt_torque_capacity_axial(lim, 1.0) >= r^2 * sin(d) / Lax
        end
        # and the tension basis, evaluated at the limit itself, agrees with the peak
        T_at_limit = lim.l_t / lim.l_ax_dcrit          # per unit axial force
        @test T_at_limit * r * r * lim.sin_dcrit / lim.l_t ≈
            trpt_torque_capacity_axial(lim, 1.0) rtol = 1e-12
    end

    # ── E3. the axial force from a state, and the thesis figures ──────────────
    lim = trpt_twist_limit(0.575, 0.575, 1.60)
    @test trpt_torque_capacity_axial(lim, 1000.0) ≈
        1000.0 * lim.r_a * lim.r_b * lim.sin_dcrit / lim.l_ax_dcrit rtol = 1e-12
    @test trpt_torque_capacity_axial(lim, 1000.0) ≈ 243.79 atol = 0.05
    @test lim.l_ax_dcrit ≈ 1.3340 atol = 1e-3      # the rings contract from 1.60 m
    @test trpt_axial_force(1000.0, 1.60, 1.3340) ≈ 833.75 atol = 1.0
    # Tulloch Fig 5.25: 0.2 N·m per newton of axial force, so 100 N·m at his 500 N
    limfig = trpt_twist_limit(0.400, 0.400, 1.000)
    @test trpt_torque_capacity_axial(limfig, 1.0) ≈ 0.2000 atol = 1e-4
    @test trpt_torque_capacity_axial(limfig, 500.0) ≈ 100.0 atol = 0.05
    # monotone: more tether length for one ring radius is a lower limit angle
    let prev = π
        for l_t in (1.15, 1.30, 1.60, 2.40, 3.20, 8.00)
            d = trpt_twist_limit(0.575, 0.575, l_t).dcrit
            @test d < prev
            prev = d
        end
    end

    # ── F. bad geometry fails loudly, it does not return a number ─────────────
    @test_throws ArgumentError trpt_twist_limit(0.0, 0.575, 1.60)
    @test_throws ArgumentError trpt_twist_limit(0.575, -0.1, 1.60)
    @test_throws ArgumentError trpt_twist_limit(0.575, 0.575, 0.0)
    # a tether shorter than the radius difference cannot span its own attachment points
    @test_throws ArgumentError trpt_twist_limit(2.000, 0.575, 0.500)

    # ── G. R61/R63 trpt_torque_margin & min_twist_margin_deg separation ───────
    # Peak identity: M(delta_peak, delta_peak) == 1.0 identically for any peak.
    for dp_deg in (95.0, 110.0, 145.0, 175.0)
        dp = deg2rad(dp_deg)
        @test trpt_torque_margin_scalar(dp, dp) ≈ 1.0 rtol = 1e-12
    end
    # 90 deg asymptote (c = 0): M(theta) = 1 / sin(theta) -> 2.0 at 30 deg.
    @test trpt_torque_margin_scalar(deg2rad(30.0), π / 2) ≈ 2.0 rtol = 1e-12
    # 180 deg boundary (c = -1): M(theta) = 1 / sin(theta/2).
    @test trpt_torque_margin_scalar(deg2rad(60.0), π) ≈ 2.0 rtol = 1e-12
    # Exact match against tau_peak / tau(theta) for Tulloch Fig 5.25 (r=0.4, l_t=1.0).
    let lim = trpt_twist_limit(0.400, 0.400, 1.000)
        tau_peak = trpt_torque_capacity_axial(lim, 500.0)
        for th_deg in (15.0, 30.0, 60.0, 80.0)
            th = deg2rad(th_deg)
            l_ax = sqrt(1.0^2 - 2 * 0.4^2 * (1 - cos(th)))
            tau_op = 500.0 * 0.4 * 0.4 * sin(th) / l_ax
            @test trpt_torque_margin_scalar(th, lim.dcrit) ≈ tau_peak / tau_op rtol = 1e-12
        end
    end
    # Case B (NaN delta_peak) or zero twist returns Inf.
    @test trpt_torque_margin_scalar(0.0, deg2rad(110.0)) == Inf
    @test trpt_torque_margin_scalar(deg2rad(20.0), NaN) == Inf

    # System-level trpt_torque_margin & min_twist_margin_deg / alias parity.
    let p = params_v5_10kw()
        sys, u0 = build_kite_turbine_system(p)
        u_tw = copy(u0)
        N = sys.n_total
        # Wind segment 1 by 20 deg
        u_tw[6N + 2] = u_tw[6N + 1] + deg2rad(20.0)
        tm = trpt_torque_margin(u_tw, sys)
        @test tm.worst_seg >= 1
        @test isfinite(tm.margin_min) && tm.margin_min > 1.0
        @test tm.twist_op_rad ≈ deg2rad(20.0) atol = 1e-9

        ctrl = RampController(P_target = p.p_rated_w, twist_margin_deg = 6.0)
        @test ctrl.twist_margin_deg == 6.0
        ctrl_legacy = RampController(P_target = p.p_rated_w, collapse_margin_deg = 7.5)
        @test ctrl_legacy.twist_margin_deg == 7.5
        init_geometry!(ctrl, sys, p)
        @test min_twist_margin_deg(u_tw, sys, ctrl) == min_collapse_margin(u_tw, sys, ctrl)
        @test isfinite(min_twist_margin_deg(u_tw, sys, ctrl))
    end
end
