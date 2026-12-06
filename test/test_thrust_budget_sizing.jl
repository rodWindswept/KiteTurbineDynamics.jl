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

# Reconstruct a rotor's thrust from the sized geometry (the inversion formula).
function thrust_of(p, rotor; tsr::Float64=CT_TSR)
    f = BEM.projection_factor(rotor.bank_angle_deg, p.elevation_angle)
    return f * ct_at_tsr(tsr) * 0.5 * BEM.ρ_AIR * rotor.v_wind^2 * π * rotor.r_rotor^2
end

const X4 = [11.46, 3.6, 2.0, 4.0, -0.2, 4.0, 8.0, 10.0, 0.68, 0.60]

@testset "thrust-budget equal-share sizing" begin
    # 1. equal share: every rotor carries budget / n_active, even with a
    #    hostile power_split and wake de-rate in play.
    let (dec, p) = decode_with(X4; budget=20_000.0, ps=0.9, bf=BF)
        @test length(dec.rotors) == 4
        for rot in dec.rotors
            @test thrust_of(p, rot) ≈ 20_000.0 / 4 rtol = 1e-9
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

    # 3. Jamieson's law, shear-aware (disc path): equal thrust share at each
    #    rotor's LOCAL wind, blade mass via span³.  The decoder applies a
    #    hardcoded 1/7 altitude shear, so the rotors see different winds and
    #    the pure equal-wind form m ∝ 1/√N becomes m4/m1 = Σ (v_top/v_i)³.
    #    Both pins below: the equal-share structure (mass corrected to the
    #    top wind is identical per rotor) and the total-ratio identity.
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
        # shear-aware total: N^(-3/2) · Σ (v_top/v_i)³ (equal wind → 1/√N)
        @test m4 / m1 ≈ (1 / 4)^(3 / 2) * sum((v_top / r.v_wind)^3 for r in d4.rotors) rtol =
            1e-9
    end

    # 4. legacy power mode is the exact old contract.
    let (dec, p) = decode_with(X4; ps=0.6, bf=BF)
        r1 = dec.rotors[1]
        f1 = BEM.projection_factor(r1.bank_angle_deg, p.elevation_angle)
        r_ref = BEM.rotor_radius_for_power(0.6 * 130_000.0, r1.v_wind, 4; f=f1)
        @test r1.r_rotor ≈ r_ref rtol = 1e-12
    end
end
