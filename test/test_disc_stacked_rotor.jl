# test/test_disc_stacked_rotor.jl
#
# Fix 5 (Stage 3 lifter-scale refactor, 2026-12-03): the stacked
# (expansion) rotors fly the cp/ct disc model with the cos(bank)^2.65 power
# derate, never the banked expansion alpha/induction model (AGENTS.md law,
# physics-topology.md §4.0.1).  Thrust has no measured bank derate.
#
# The settle scan and the ODE must read the SAME authority
# (`disc_rotor_forces`), or a multi-rotor machine settles at one equilibrium
# and flies another.

using Test, KiteTurbineDynamics
const KTD = KiteTurbineDynamics

function er_bank0()
    return KTD.ExpansionRotorParams(
        3,          # n_blades
        1.5,        # blade_tip_radius (offset from ring radius)
        0.3,        # blade_hub_radius (offset)
        0.05,       # blade_chord
        1.0,        # CL_blade
        0.01,       # CD0_blade
        0.05,       # k_induced
        0.0,        # bank_angle_deg
        0.5,        # mass
        2,          # ring_idx
        1.0,        # shaft_coupling
        1.0,        # wind_factor
    )
end

function er_bank20()
    return KTD.ExpansionRotorParams(
        3, 1.5, 0.3, 0.05, 1.0, 0.01, 0.05, 20.0, 0.5, 2, 1.0, 1.0
    )
end

@testset "disc model for stacked rotors: elevation and bank derates" begin
    p = params_10kw()
    er0 = er_bank0()
    er20 = er_bank20()
    r_nom = 2.0
    v = 11.0
    omega = 8.0
    elev0 = 0.0
    elev30 = deg2rad(30.0)

    # Default 7th argument uses p.elevation_angle.
    F_def, tau_def = KTD.disc_rotor_forces(er0, p, p.rho, v, omega, r_nom)
    F_exp, tau_exp = KTD.disc_rotor_forces(
        er0, p, p.rho, v, omega, r_nom, p.elevation_angle
    )
    @test F_def ≈ F_exp rtol = 1e-12
    @test tau_def ≈ tau_exp rtol = 1e-12

    # Elevation-cosine laws at 0 deg vs 30 deg (bank = 0 and bank = 20 deg):
    # thrust carries cos(elev)^2.0; power carries cos(elev)^2.65.
    F0_e0, tau0_e0 = KTD.disc_rotor_forces(er0, p, p.rho, v, omega, r_nom, elev0)
    F0_e30, tau0_e30 = KTD.disc_rotor_forces(er0, p, p.rho, v, omega, r_nom, elev30)
    @test F0_e30 / F0_e0 ≈ cos(elev30)^2.0 rtol = 1e-9
    @test tau0_e30 / tau0_e0 ≈ cos(elev30)^2.65 rtol = 1e-9

    F20_e0, tau20_e0 = KTD.disc_rotor_forces(er20, p, p.rho, v, omega, r_nom, elev0)
    F20_e30, tau20_e30 = KTD.disc_rotor_forces(er20, p, p.rho, v, omega, r_nom, elev30)
    @test F20_e30 / F20_e0 ≈ cos(elev30)^2.0 rtol = 1e-9
    @test tau20_e30 / tau20_e0 ≈ cos(elev30)^2.65 rtol = 1e-9

    # Bank-angle laws at both 0 deg and 30 deg elevation:
    # power carries cosd(bank)^2.65; thrust carries NO bank derate.
    @test tau20_e0 / tau0_e0 ≈ cosd(20.0)^2.65 rtol = 1e-9
    @test tau20_e30 / tau0_e30 ≈ cosd(20.0)^2.65 rtol = 1e-9
    @test F20_e0 ≈ F0_e0 rtol = 1e-9
    @test F20_e30 ≈ F0_e30 rtol = 1e-9

    # Explicit closed-form check on the raw annulus and un-banked mean radius.
    r_out = r_nom + er0.blade_tip_radius
    r_in = max(r_nom + er0.blade_hub_radius, 0.0)
    area = π * max(r_out^2 - r_in^2, 0.0)
    r_rep = r_nom + (er0.blade_hub_radius + er0.blade_tip_radius) / 2
    lam = clamp(omega * r_rep / v, 0.0, 12.0)
    @test F0_e30 ≈ 0.5 * p.rho * v^2 * area * ct_at_tsr(lam) * cos(elev30)^2.0 rtol = 1e-9
    P20_e30 =
        0.5 *
        p.rho *
        v^3 *
        area *
        KTD.BEM.cp_ode(p.n_lines, lam) *
        cos(elev30)^2.65 *
        cosd(20.0)^2.65
    @test tau20_e30 ≈ P20_e30 / max(omega, 0.5) rtol = 1e-9

    # Vertical / past-zenith clamp: c_elev = max(cos(elev), 0.0) zeroes both terms.
    F_vert, tau_vert = KTD.disc_rotor_forces(er20, p, p.rho, v, omega, r_nom, deg2rad(95.0))
    @test F_vert == 0.0
    @test tau_vert == 0.0
end

@testset "source guards: the ODE and the settle read the one authority" begin
    rf = read(joinpath(dirname(@__DIR__), "src", "ring_forces.jl"), String)
    ini = read(joinpath(dirname(@__DIR__), "src", "initialization.jl"), String)

    # The ODE's expansion loop reads the disc model with live elev_angle.
    @test occursin(r"disc_rotor_forces\([^)]*elev_angle[^)]*\)", rf)
    # The ODE expansion loop no longer calls the banked alpha/induction model.
    @test !occursin("expansion_rotor_forces(er,", rf)
    # The settle's expansion power reads the same authority with p.elevation_angle.
    @test occursin(r"disc_rotor_forces\([^)]*p\.elevation_angle[^)]*\)", ini)
    # The settle's linear-cosd expansion term is gone.
    @test !occursin("cp_at_tsr(lambda_er)", ini)
end
