# test/test_lifter_scale_stiffness.jl
#
# Fix 3 (Stage 3 lifter-scale refactor, 2026-12-03): the lift-chain line
# stiffness and the back-anchor placement scale with the design lift tension,
# anchored ratio-1 at the 5 kW machine.
#
# Laws (founder ruling 2026-12-03; docs/plans/2026-12-03-lifter-scale-line-stiffness.md):
#   (1) back-line design tension  T_design = BACK_LINE_T_DESIGN_N * s(dev, p)
#   (2) bridle EA                 EA_bridle = BRIDLE_EA_DESIGN * s(dev, p)
#   (3) lift-line EA              line_EA = LIFT_LINE_EA_DESIGN_N * T_ref / T_LIFT_REF_5KW_N
#   (4) back-anchor offset        fwd_x scales with L * sin(elevation), anchored
#       at the 5 kW campaign build (18.8 m, 30 deg, 11.0 m), so the back-line
#       angle geometry is preserved at any tether length.
#
# T_LIFT_REF_5KW_N = 416.72797415817007 N is the 5 kW machine's sized-lifter
# tension at the operating point (settle receipt; lift_requirement 391.596 N
# at sin(70 deg)).

using Test, KiteTurbineDynamics
const KTD = KiteTurbineDynamics

# The 5 kW machine at 18.8 m (mirrors test_beam_sizing_closed_form.jl).
function p5kw()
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
    return override_params(
        mass_scale(SystemParams(geo, mat, aero, ctrl, back), 1.5, 5.0); tether_length=18.8
    )
end

@testset "lifter-scale anchor: the 5 kW machine reproduces itself" begin
    # The anchor constant is the S2-fold seed's sized-lifter tension, pinned
    # as written.
    @test KTD.T_LIFT_REF_5KW_N ≈ 415.810767483185 atol = 1e-9

    p = p5kw()
    @test p.tether_length == 18.8
    @test p.back_anchor_fwd_x == 11.0
    # Law 4 at the anchor build returns the field placement exactly.
    @test KTD.scaled_back_anchor_fwd_x(p) ≈ 11.0 atol = 1e-9

    sys, _ = build_kite_turbine_system(p)
    dev = sized_lifter_for(sys, p; margin=1.5, v_ref=11.0, const_tension=true)
    # Laws 1-3 are ratio laws: the engine value equals the fixed constant
    # times the device's tension ratio.
    @test KTD.back_line_T_design(dev, p) ≈
        320.0 * (KTD.lifter_T_ref(dev, p) / KTD.T_LIFT_REF_5KW_N) rtol = 1e-12
    @test KTD.bridle_EA(dev, p) ≈
        500_000.0 * (KTD.lifter_T_ref(dev, p) / KTD.T_LIFT_REF_5KW_N) rtol = 1e-12
    # Law 3: the sized device's default lift-line EA follows its own T_ref.
    @test dev.line_EA ≈ 200_000.0 * (dev.T_ref / KTD.T_LIFT_REF_5KW_N) rtol = 1e-12
end

@testset "lifter scale: every law scales with the lift tension" begin
    p = p5kw()
    sys, _ = build_kite_turbine_system(p)
    dev1 = sized_lifter_for(sys, p; margin=1.5, v_ref=11.0, const_tension=true)
    # A lifter-scale device at 10x the 5 kW tension.
    dev10 = StackedLifterParams(
        dev1.T_ref * 10.0, 11.0, 70.0, 1.5, 0.0, 0.0, 0.0, 25.0, true
    )

    @test KTD.back_line_T_design(dev10, p) ≈ 10.0 * KTD.back_line_T_design(dev1, p) rtol =
        1e-12
    @test KTD.bridle_EA(dev10, p) ≈ 10.0 * KTD.bridle_EA(dev1, p) rtol = 1e-12

    # The bi-linear element honours the passed T_design: 10x design tension,
    # 10x reading at the trimmed length.
    T5 = KTD.back_line_tension(14.2127, 14.2127, 0.0, 707_000.0, 320.0)
    T6 = KTD.back_line_tension(14.2127, 14.2127, 0.0, 707_000.0, 3200.0)
    @test T6 ≈ 10.0 * T5 rtol = 1e-12
    @test T5 ≈ 320.0 rtol = 1e-12
end

@testset "back-anchor placement preserves the back-line angle" begin
    p = p5kw()
    f11 = KTD.scaled_back_anchor_fwd_x(p)
    p2 = override_params(p; tether_length=37.6)         # doubled length
    f22 = KTD.scaled_back_anchor_fwd_x(p2)
    p3 = override_params(p; tether_length=376.0)        # lifter scale
    f220 = KTD.scaled_back_anchor_fwd_x(p3)

    @test f11 ≈ 11.0 atol = 1e-9
    @test f22 ≈ 22.0 atol = 1e-9
    @test f220 ≈ 220.0 atol = 1e-6
    # The offset tracks the tether length: the downwind span ratio is constant,
    # so the back-line angle is preserved.
    @test f220 / 376.0 ≈ f11 / 18.8 rtol = 1e-12

    # The angle-preserving law also reads the elevation.
    p4 = override_params(p; elevation_angle=deg2rad(45.0))
    f45 = KTD.scaled_back_anchor_fwd_x(p4)
    @test f45 ≈ 11.0 * sind(45.0) / sind(30.0) atol = 1e-9
end

@testset "source guards: the lift-chain sites read the helpers" begin
    rf = read(joinpath(dirname(@__DIR__), "src", "ring_forces.jl"), String)
    ini = read(joinpath(dirname(@__DIR__), "src", "initialization.jl"), String)

    # The ODE back-line block scales the design tension and the anchor.
    @test occursin("back_line_T_design", rf)
    @test occursin("scaled_back_anchor_fwd_x", rf)
    # The fixed 320 N design tension is not read directly by the ODE call.
    @test !occursin(
        "back_line_tension(b_dist, back_L0_design, p.backline_payout, p.EA_back_line)", rf
    )
    # The bridle build scales its stiffness.
    @test occursin("bridle_EA(", ini)
end
