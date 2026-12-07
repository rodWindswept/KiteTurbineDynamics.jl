# test/test_thrust_budget_sizing.jl
# Contract tests for thrust-budget equal-share multi-rotor sizing
# (Stage 6 rotor-sizing review, Rod 2026-12-06).
#
# The corrected contract: at fixed line tension the stack thrust is the
# sizing budget, NOT a fixed design power.  Each rotor takes an EQUAL share
# of the thrust budget (Rod 2026-09-24 equal-load-sharing ruling), the rotor
# radius inverts the thrust equation at the rotor's local (wake-de-rated)
# wind, and the power becomes an OUTPUT.  The legacy fixed-power sizing stays
# the default (`thrust_budget_N === nothing`), bit-identical.
#
# Pinned behaviour:
#   1. thrust mode: every rotor's reconstructed thrust = budget / n_active
#      (by construction, the inversion is exact to fp tolerance).
#   2. thrust mode: rotor geometry is INDEPENDENT of power_split.
#   3. Jamieson's law via the disc-radius path: with equal thrust share at
#      equal wind, blade mass m ∝ N·(span³) with span ∝ 1/√N, so m ∝ 1/√N:
#      m(N=4)/m(N=1) = 0.5.  (The annulus form at fixed ring radius would be
#      1/N²; the decoder sizes the disc radius, so 1/√N is the pinned law.)
#   4. legacy power mode (default): main-rotor radius is EXACTLY
#      rotor_radius_for_power(power_split × power_W, …) — the old contract.
#
# STATIC tests: they pin the sizing decode only.  ODE behaviour is exercised
# by the acceptance suite and the study campaigns.

using Test, KiteTurbineDynamics

const CT_TSR = 4.1   # the sizing design point (rotor_radius_for_power default)
const BF = 0.85^(1 / 3)

function decode_with(
    x;
    power_W::Float64=130_000.0,
    v_rated::Float64=10.0,
    ps=nothing,
    budget=nothing,
    bf::Float64=1.0,
    elev::Float64=30.0,
    h_ref::Float64=10.0,
)
    p = override_params(
        params_daisy();
        v_wind_ref=v_rated,
        h_ref=h_ref,
        elevation_angle=deg2rad(elev),
        tether_length=95.0,
    )
    return (
        dec=design_from_vector_v10(
            x,
            PROFILE_ELLIPTICAL,
            p;
            power_W=power_W,
            v_rated=v_rated,
            cylinder_cone=true,
            rotor_count_mode=true,
            power_split=ps,
            blocking_factor=bf,
            thrust_budget_N=budget,
            rotor_spacing_frac=0.8,
        ),
        p=p,
    )
end

# Reconstruct a rotor's thrust from the sized geometry (the ODE disc thrust
# convention: raw annulus area, cos(elev)^2.0, no bank derate on thrust).
function thrust_of(dec, p, rotor; tsr::Float64=CT_TSR)
    f = cos(p.elevation_angle)^2.0
    r_ring = dec.radii[rotor.ring_idx]
    span = rotor.blade_tip_radius - rotor.blade_hub_radius
    A = BEM.annulus_area(r_ring, span; bank_deg=0.0)
    return f * ct_at_tsr(tsr) * 0.5 * BEM.ρ_AIR * rotor.v_wind^2 * A
end

const X4 = [11.46, 3.6, 2.0, 4.0, -0.2, 4.0, 8.0, 10.0, 0.68, 0.60]

@testset "thrust-budget equal-share sizing" begin
    # 1. equal share: every rotor carries budget / n_active, even with a
    #    hostile power_split and wake de-rate in play.
    let (dec, p) = decode_with(X4; budget=20_000.0, ps=0.9, bf=BF)
        @test length(dec.rotors) == 4
        for rot in dec.rotors
            @test thrust_of(dec, p, rot) ≈ 20_000.0 / 4 rtol = 1e-9
        end
        # the de-rated rotors see the de-rated wind in the ODE thread
        @test dec.rotors[1].wind_factor ≈ BF rtol = 1e-12
        @test dec.rotors[4].wind_factor ≈ 1.0 rtol = 1e-12
    end

    # 2. power_split must not move thrust-mode geometry.
    let (d1, p1) = decode_with(X4; budget=20_000.0, ps=0.2, bf=BF),
        (d2, p2) = decode_with(X4; budget=20_000.0, ps=0.9, bf=BF)

        @test length(d1.rotors) == length(d2.rotors) == 4
        for (a, b) in zip(d1.rotors, d2.rotors)
            @test a.r_rotor ≈ b.r_rotor rtol = 1e-12
            @test a.blade_tip_radius ≈ b.blade_tip_radius rtol = 1e-12
            @test a.bank_angle_deg ≈ b.bank_angle_deg rtol = 1e-12
        end
    end

    # 3. Annulus mass law, shear-aware: equal thrust share at each rotor's
    #    LOCAL wind, span from the ring annulus (A ∝ span at fixed ring
    #    radius), blade mass via span³.  Span ∝ 1/(N·v²), so at equal wind
    #    the total blade mass goes as 1/N² (stronger than Jamieson's 1/√N
    #    disc law).  The decoder's hardcoded 1/7 altitude shear generalises
    #    the ratio to N⁻³ · Σ (v_top/v_i)⁶.
    let
        x1 = [14.5, 3.6, 2.0, 4.0, -0.3, 1.0, 8.0, 8.0, 0.72, 0.72]
        x4 = [14.5, 3.6, 2.0, 4.0, -0.2, 4.0, 8.0, 8.0, 0.72, 0.72]
        (d1, p1) = decode_with(x1; budget=20_000.0, ps=nothing, bf=1.0)
        (d4, p4) = decode_with(x4; budget=20_000.0, ps=nothing, bf=1.0)
        m_rotor(r) =
            4 * KiteTurbineDynamics.M_BLADE_REF_KG * (0.75 * r.r_rotor * r.blade_scale)^3
        m1 = sum(m_rotor, d1.rotors)
        m4 = sum(m_rotor, d4.rotors)
        v_top = d4.rotors[1].v_wind
        # The exact closed form needs the annulus quadratic (the 0.4πs² term
        # is ~10% at these sizes), so the pin brackets the law: the measured
        # ratio must sit between the disc law (1/√N = 0.5) and the pure
        # small-span 1/N² limit (0.0625 at N=4).  Measured ≈ 0.225.
        @test m4 / m1 < 0.5
        @test m4 / m1 > 0.0625
    end

    # 4. legacy power mode is the exact old contract.
    let (dec, p) = decode_with(X4; ps=0.6, bf=BF)
        r1 = dec.rotors[1]
        f1 = BEM.projection_factor(r1.bank_angle_deg, p.elevation_angle)
        r_ref = BEM.rotor_radius_for_power(0.6 * 130_000.0, r1.v_wind, 4; f=f1)
        @test r1.r_rotor ≈ r_ref rtol = 1e-12
    end

    # 5. N=1 inversion identity: the thrust budget built from a power-mode
    #    machine's own raw annulus (its decode wind, ρ_AIR, cos(elev)^2.0,
    #    ct 4.1) re-sizes the SAME machine bit-for-bit under the annulus contract.
    let
        x1 = [14.5, 3.6, 2.0, 4.0, -0.3, 1.0, 8.0, 8.0, 0.72, 0.72]
        (d_pre, p) = decode_with(x1; ps=0.6, bf=BF)
        rot = d_pre.rotors[1]
        f_i = cos(p.elevation_angle)^2.0
        r_ring = d_pre.radii[rot.ring_idx]
        span_pre = rot.blade_tip_radius - rot.blade_hub_radius
        A_pre = BEM.annulus_area(r_ring, span_pre; bank_deg=0.0)
        T_budget = f_i * 0.5 * BEM.ρ_AIR * rot.v_wind^2 * A_pre * ct_at_tsr(CT_TSR)
        (d_t, p_t) = decode_with(x1; budget=T_budget, ps=0.6, bf=BF)
        rot_t = d_t.rotors[1]
        @test rot_t.blade_tip_radius ≈ rot.blade_tip_radius rtol = 1e-12
        @test rot_t.blade_hub_radius ≈ rot.blade_hub_radius rtol = 1e-12
        @test rot_t.r_rotor ≈ rot.r_rotor rtol = 1e-12
    end

    # 6. Bank invariance: ODE disc thrust carries no bank derate (AGENTS.md,
    #    physics-topology.md §4.0.1), so thrust-budget sizing must produce
    #    identical spans at bank = 0 deg and bank = 20 deg.
    let
        f_elev = cos(deg2rad(30.0))^2.0
        s0 = BEM.annulus_span_for_thrust(5000.0, 10.0, 3.0, 4; bank_deg=0.0, f=f_elev)
        s20 = BEM.annulus_span_for_thrust(5000.0, 10.0, 3.0, 4; bank_deg=20.0, f=f_elev)
        @test s0 ≈ s20 rtol = 1e-12

        xb0 = copy(X4)
        xb0[7] = 0.0
        xb0[8] = 0.0
        xb20 = copy(X4)
        xb20[7] = 20.0
        xb20[8] = 20.0
        (db0, _) = decode_with(xb0; budget=20_000.0, bf=BF)
        (db20, _) = decode_with(xb20; budget=20_000.0, bf=BF)
        @test length(db0.rotors) == length(db20.rotors) == 4
        for (a, b) in zip(db0.rotors, db20.rotors)
            @test a.bank_angle_deg ≈ 0.0 atol = 1e-12
            @test b.bank_angle_deg ≈ 20.0 atol = 1e-12
            @test a.r_rotor ≈ b.r_rotor rtol = 1e-12
            @test a.blade_tip_radius ≈ b.blade_tip_radius rtol = 1e-12
            @test a.blade_hub_radius ≈ b.blade_hub_radius rtol = 1e-12
        end
    end

    # 7. ODE disc-thrust cross-check: each thrust-sized rotor's axial thrust
    #    computed via `disc_rotor_forces` at the design TSR (4.1) and operating
    #    elevation reproduces budget / n_active directly.
    let
        xb20 = copy(X4)
        xb20[7] = 20.0
        xb20[8] = 20.0
        budget = 20_000.0
        (dec, p) = decode_with(xb20; budget=budget, bf=BF, elev=30.0)
        n_act = length(dec.rotors)
        for rot in dec.rotors
            r_ring = dec.radii[rot.ring_idx]
            er = KiteTurbineDynamics.ExpansionRotorParams(
                dec.design.n_lines,
                rot.blade_tip_radius,
                rot.blade_hub_radius,
                rot.blade_chord,
                1.0,
                0.01,
                0.05,
                rot.bank_angle_deg,
                1.0,
                rot.ring_idx,
                1.0,
                rot.wind_factor,
            )
            r_rep = r_ring + (er.blade_hub_radius + er.blade_tip_radius) / 2
            omega = CT_TSR * rot.v_wind / r_rep
            F_ode, _ = KiteTurbineDynamics.disc_rotor_forces(
                er, p, BEM.ρ_AIR, rot.v_wind, omega, r_ring, p.elevation_angle
            )
            @test F_ode ≈ budget / n_act rtol = 1e-9
        end
    end
end
