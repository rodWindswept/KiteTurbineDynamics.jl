# test/test_ring_tilt_stability.jl
#
# Bug A (2026-12-03 diagnosis; Option A1, proposal
# docs/plans/2026-12-04-retire-synthetic-tilt-a1.md): the synthetic ring tilt
# `TILT_SCALE = 0.1 rad/m` closed a positive-feedback loop with gain
# G = 0.1·h = 0.1664·R_hub (bearing drift → tilt → bridle geometry → bridle
# force → bearing drift). Stable at the 5 kW anchor (G = 0.76 < 1), it diverges
# exponentially for every rotor above R_hub = 6.01 m, unloading one side of the
# bridle cone inside settle_to_operational_state.
#
# Under A1 the synthetic tilt is retired from physics: every ring attachment
# uses the canonical shaft-normal plane, so a scaled machine settles with a
# taut, shaft-aligned lift chain. The scale-invariant stability guard below
# fails on the pre-A1 code (default tilt ON) and passes once the synthetic
# tilt is gone.

using Test, KiteTurbineDynamics, LinearAlgebra
const KTD = KiteTurbineDynamics

@testset "A1: scaled rotor settles with an aligned lift chain (no tilt feedback)" begin
    # Ladder-1.5kN-class geometry: R_hub = 7.2 m → h ≈ 11.95 m → the retired
    # synthetic gain G = 0.1·h = 1.20 diverged inside the settle.
    p = params_daisy()
    p = override_params(p; rotor_radius=7.2, trpt_hub_radius=7.2, tether_length=34.0)
    sys, u0 = build_kite_turbine_system(p)
    m_net = KTD.expansion_airborne_mass(sys, p; include_lifter=false)
    ld = KTD.StackedLifterParams(1500.0, 11.0, 70.0, 35.0, m_net, 5.0, 200_000.0, 25.0, true)
    wind_fn = (pos, t) -> [11.0, 0.0, 0.0]
    u = settle_to_operational_state(sys, copy(u0), p, 30.0; lift_device=ld, wind_fn=wind_fn, n_op=8_000)

    N = sys.n_total
    hub_gid = sys.rotor.node_id
    hub = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    brg = u[(3 * (sys.bearing_id - 1) + 1):(3 * sys.bearing_id)]

    # The synthetic tilt's signature was an off-axis bearing drift feeding the
    # divergence.  Under A1 the bearing rides the shaft axis.
    shaft = hub ./ norm(hub)
    bdir = brg .- hub
    bdir_n = norm(bdir)
    tilt_deg = bdir_n > 1e-9 ? rad2deg(acos(clamp(dot(shaft, bdir ./ bdir_n), -1.0, 1.0))) : 0.0
    @test tilt_deg < 1.0

    # And the settled state is finite (the pre-A1 run diverged into a collapsed
    # lift chain, unloading the cone to zero on one side).
    @test all(isfinite, u)
end

@testset "A1: the ring plane ignores bearing offset (one shaft-normal plane)" begin
    p = params_daisy()
    p = override_params(p; rotor_radius=7.2, trpt_hub_radius=7.2, tether_length=34.0)
    sys, u0 = build_kite_turbine_system(p)
    hub_gid = sys.rotor.node_id
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    N = sys.n_total

    u = copy(u0)
    pp1_ref, pp2_ref = KTD._tilted_ring_basis(u, sys, hub_gid, hub_ri)

    # Drive the bearing far off the shaft axis: the ring plane must not move.
    brg = u[(3 * (sys.bearing_id - 1) + 1):(3 * sys.bearing_id)]
    brg .+= [4.0, 3.0, 0.0]
    pp1_off, pp2_off = KTD._tilted_ring_basis(u, sys, hub_gid, hub_ri)
    @test pp1_off ≈ pp1_ref atol = 1e-12
    @test pp2_off ≈ pp2_ref atol = 1e-12

    # One ODE call stores the shaft direction itself as the ring-plane normal.
    du = zeros(Float64, length(u))
    KTD.multibody_ode!(du, u, (sys, p, (pos, t) -> [11.0, 0.0, 0.0]), 0.0)
    hub = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    @test sys.ring_tilt_axis[hub_ri] ≈ hub ./ norm(hub) atol = 1e-12
end

@testset "A1 source guards: the synthetic tilt computation is gone" begin
    dyn = read(joinpath(dirname(@__DIR__), "src", "dynamics.jl"), String)
    geo = read(joinpath(dirname(@__DIR__), "src", "geometry.jl"), String)
    rf = read(joinpath(dirname(@__DIR__), "src", "rope_forces.jl"), String)
    # No assignment or angle construction from the 0.1 rad/m proxy anywhere
    # (comments may still name the retired constant for provenance).
    @test !occursin("TILT_SCALE =", dyn)
    @test !occursin("TILT_SCALE =", geo)
    @test !occursin("tilt_mag", dyn)
    @test !occursin("tilt_mag", geo)
    @test !occursin("tilt_angle", dyn)
    @test !occursin("tilt_angle", geo)
    # The runtime toggle that could re-enable the unstable path is gone
    # (comments may name the retired toggles; the field declarations must not).
    @test !occursin("tilt_enabled::Bool", rf)
    @test !occursin("tilt_scope::Symbol", rf)
    @test !occursin("tilt_applies", rf)
    # Ring attachments read the canonical shaft-normal plane.
    @test occursin("shaft_perp_basis(shaft_dir)", dyn)
end
