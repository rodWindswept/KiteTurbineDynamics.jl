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

@testset "disc model for stacked rotors: power derate and thrust" begin
    p = params_10kw()
    er0 = er_bank0()
    er20 = er_bank20()
    r_nom = 2.0
    v = 11.0
    omega = 8.0

    F0, tau0 = KTD.disc_rotor_forces(er0, p, p.rho, v, omega, r_nom)
    F20, tau20 = KTD.disc_rotor_forces(er20, p, p.rho, v, omega, r_nom)

    # Power carries the 2.65 bank derate (the measured law, §4.0.1).
    @test tau20 / tau0 ≈ cosd(20.0)^2.65 rtol = 1e-9
    # Thrust has NO measured bank derate.
    @test F20 ≈ F0 rtol = 1e-9
    # The thrust is the disc form: 0.5 rho v^2 A ct, on the raw annulus.
    r_out = r_nom + er0.blade_tip_radius
    r_in = max(r_nom + er0.blade_hub_radius, 0.0)
    area = π * max(r_out^2 - r_in^2, 0.0)
    r_rep = r_nom + (er0.blade_hub_radius + er0.blade_tip_radius) / 2
    lam = clamp(omega * r_rep / v, 0.0, 12.0)
    @test F0 ≈ 0.5 * p.rho * v^2 * area * ct_at_tsr(lam) rtol = 1e-9
    # The torque is the disc power over the shaft speed.
    P0 = 0.5 * p.rho * v^3 * area * KTD.BEM.cp_ode(p.n_lines, lam) * cosd(0.0)^2.65
    @test tau0 ≈ P0 / max(omega, 0.5) rtol = 1e-9
end

@testset "source guards: the ODE and the settle read the one authority" begin
    rf = read(joinpath(dirname(@__DIR__), "src", "ring_forces.jl"), String)
    ini = read(joinpath(dirname(@__DIR__), "src", "initialization.jl"), String)

    # The ODE's expansion loop reads the disc model.
    @test occursin("disc_rotor_forces", rf)
    # The ODE expansion loop no longer calls the banked alpha/induction model.
    @test !occursin("expansion_rotor_forces(er,", rf)
    # The settle's expansion power reads the same authority.
    @test occursin("disc_rotor_forces", ini)
    # The settle's linear-cosd expansion term is gone.
    @test !occursin("cp_at_tsr(lambda_er)", ini)
end
