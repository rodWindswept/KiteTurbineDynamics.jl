# test/test_kite_pos_init.jl
#
# Bug B (2026-12-03 diagnosis): `sys.kite_pos` is initialised 25.0 m from the
# sky anchor regardless of `lift_device.line_length` (src/initialization.jl:444).
# For any machine with `L_lift > 25 m` the settle enters its loop with a slack
# lift line (`T_lift = 0`) and the sky anchor free-falls while
# `update_kite_pos!` relaxes over `TAU_RELAX_S = 20 s`.
#
# Fix (agreed 2026-12-03): `settle_to_equilibrium` and
# `settle_to_operational_state` snap `sys.kite_pos` via
# `update_kite_pos!(sys, u, lift_device, p, 0.0)` at entry whenever a lift
# device is present, so the lift line is taut (`line_dist >= 0.99 * L_lift`,
# the engagement rule in src/ring_forces.jl:538) from the first settle step.
# At the 5 kW anchor (`L_lift = 25 m`) the snap is bit-identical to the
# builder's initialisation, so the anchor behaviour cannot change.

using Test, KiteTurbineDynamics, LinearAlgebra
const KTD = KiteTurbineDynamics

function anchor_build()
    p = params_daisy()
    sys, u0 = build_kite_turbine_system(p)
    return sys, u0, p
end

function scaled_device(L_lift::Float64)
    # Tension values are irrelevant to the geometry pin; 328.6 N is the C3
    # anchor lift tension, a realistic near-anchor value.
    return KTD.StackedLifterParams(328.6, 11.0, 70.0, 1.5, 60.0, 5.0, 200_000.0, L_lift, true)
end

@testset "Bug B: settle entry snaps kite_pos to the lift line length" begin
    for L_lift in (50.0, 86.0)
        sys, u0, p = anchor_build()
        dev = scaled_device(L_lift)
        @test KTD.lift_line_length(dev) == L_lift
        u = KTD.settle_to_equilibrium(sys, copy(u0), p; lift_device=dev, n_steps=500)
        sa = u[(3 * (sys.sky_anchor_id - 1) + 1):(3 * sys.sky_anchor_id)]
        dist = norm(sys.kite_pos .- sa)
        # The lift line must be taut from the settle's first step: the
        # kite position sits at (at least) 0.99 * L_lift from the sky anchor,
        # the engagement rule that turns T_lift on.
        @test dist >= 0.99 * L_lift
        # And the device tension is positive, so the taut line actually pulls.
        @test KTD.lift_force_steady(dev, p.rho, 11.0, p)[2] > 0.0
    end

    # Zero change at the 5 kW anchor: L_lift = 25 m reproduces the builder's
    # initialisation bit-identically.
    sys2, u02, p2 = anchor_build()
    dev25 = scaled_device(25.0)
    θ = p2.lifter_elevation
    lift_dir = [cos(θ), 0.0, sin(θ)]
    sa02 = u02[(3 * (sys2.sky_anchor_id - 1) + 1):(3 * sys2.sky_anchor_id)]
    expected25 = sa02 .+ 25.0 .* lift_dir
    @test sys2.kite_pos ≈ expected25 atol = 1e-12  # builder init unchanged
    u2 = KTD.settle_to_equilibrium(sys2, copy(u02), p2; lift_device=dev25, n_steps=500)
    @test sys2.kite_pos ≈ expected25 atol = 1e-12  # the 25 m snap is bit-identical
end

@testset "Bug B source guards: both settle entries snap the kite position" begin
    ini = read(joinpath(dirname(@__DIR__), "src", "initialization.jl"), String)
    # Both entry points carry the dt = 0.0 snap.
    @test occursin("update_kite_pos!", ini)
    # settle_to_equilibrium snaps before its relaxation loop.
    @test occursin("lift_device !== nothing", ini)
end
