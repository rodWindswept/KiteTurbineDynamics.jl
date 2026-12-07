# test/test_active_winch_static.jl
#
# WP3 (2026-12-04): the ACTIVE WINCH back line — STATIC unit tests (fast suite).
# Proposal: docs/plans/2026-12-04-active-winching-backline-proposal.md.
#
# This file asserts the force-balance T_set law and the scale laws BEFORE any
# ODE window.  No ODE window, no settle: pure functions + the static design
# split.  It belongs in the fast suite (AGENTS.md).
#
# Requirements under test (proposal §5, §8.1):
#   (1) T_set = (T_lift·sin(θ_lift) − T_cyan·sin(β_cyan) − m_sa·g) / sin(β_back)
#       is ratio-1 against the taut 2x2 split (`lift_chain_design`) at the
#       5 kW anchor — the law reproduces the machine's design tension, never a
#       fixed constant.
#   (2) The same ratio-1 holds across an elevation sweep, and T_set moves with
#       elevation (the thrust-to-lift shift is captured — the current
#       `back_line_T_design ∝ lifter_scale_factor` ignores exactly that).
#   (3) Scale laws: T_min = max(0.2·T_set0, floor); v_max ∝ tether length;
#       c_drum = 0.8·T_set0/v_max; a_max = v_max/τ_accel; and the fast-loop
#       time constant τ_fast = c_drum·L0/EA absorbs the LOAD scale exactly.
#
# ANCHOR PROVENANCE (DECISIONS.md [2026-12-04] WP3; re-anchored [2026-12-06]):
# the proposal's "320.0 N" figure is the 2026-09-20 calibration of the PRE-resize
# S2-fold seed.  The 2026-12-04 A1 seed (r_hub 2.60 m, blade_scale 0.8) read
# 387.994 N back / 305.753 N cyan.  The 2026-12-06 elevation-derate seed
# (8 lines, 3 rotors, r_hub 2.62 m, blade_scale 1.0, bank 11°, lift_req 907.57 N)
# reads 657.432 N back / 514.859 N cyan at the operating (placed) hub.  The law's
# requirement is ratio-1 against the BALANCE — which it meets to machine
# precision — and the anchor reading below is pinned to the current seed with
# that provenance.  BACK_LINE_T_DESIGN_N = 320.0 N stays the passive element's
# calibration (bit-preserved red-green).

using Test, KiteTurbineDynamics, LinearAlgebra
const KTD = KiteTurbineDynamics
const KTD_ROOT = joinpath(dirname(@__DIR__))

include(joinpath(KTD_ROOT, "scripts", "compute_seeds.jl"))
include(joinpath(KTD_ROOT, "test", "settle_case_builders.jl"))

# The ONE definition of the 5 kW anchor machine: the re-sized campaign seed,
# built by the shared harness (the standing caution: a duplicated harness
# drifts — settle_case_builders.jl is the authority).
function anchor_machine()
    return build_case(nothing, nothing)
end

# The design-geometry force balance at elevation β: the taut 2x2 (the same
# authorities the ODE uses) plus the proposal's T_set law.
# Returns (T_set_law, T_back_2x2, T_cyan_2x2).
function design_split(p, sys, lift, hub_pos)
    d = KTD.lift_chain_design(sys, p, lift, hub_pos; omega_eq=0.0)
    _, T_lift, el_deg = KTD.lift_force_steady(lift, p.rho, p.v_wind_ref, p)
    θ_lift = deg2rad(el_deg)
    cyan_dir = normalize(d.bearing_pos .- d.sky_pos)
    back_ax = p.tether_length * cos(p.elevation_angle) + KTD.scaled_back_anchor_fwd_x(p)
    back_dir = normalize([back_ax, 0.0, 0.0] .- d.sky_pos)
    s_cyan = -cyan_dir[3]
    s_back = -back_dir[3]
    T_set = KTD.active_winch_t_set(
        T_lift, θ_lift, d.T_cyan, s_cyan, s_back, KTD.SKY_ANCHOR_MASS_KG
    )
    return T_set, d.T_back, d.T_cyan
end

@testset "active winch — T_set force-balance law reproduces the 5 kW anchor" begin
    sys, u0, p, lift, _ = anchor_machine()

    # The operating hub: the settle's own matched placement (trpt_matched_place
    # contracts the column under preload — the split must be evaluated where
    # the machine actually sits, never at the raw rigid placement).
    F_ax_rigid = KTD.design_axial_preload(sys, p, lift, u0; omega_eq=0.0, wind_fn=nothing)
    placement = KTD.trpt_matched_place(sys, p, F_ax_rigid, 0.0, 0.0, nothing)
    hub_placed = placement.ctrs[sys.n_ring]

    T_set, T_back_2x2, T_cyan = design_split(p, sys, lift, hub_placed)

    # The z-row of the taut 2x2 IS the proposal's law at the design geometry
    # (cyan_dir = −shaft_dir exactly), so ratio-1 is machine precision.
    @test T_back_2x2 > 0.0          # the back line is taut at the design point
    @test T_cyan > 0.0
    @test T_set ≈ T_back_2x2 rtol = 1e-9
    # Pinned to the re-sized seed's measured split at the placed hub:
    # 2026-12-04 seed (blade_scale 0.8, lift_req 537.6 N) read 387.994 N;
    # 2026-12-06 seed (r_hub 2.62 m, blade_scale 1.0, lift_req 907.6 N) reads
    # 657.432 N.  The law reproduces the machine's design tension.
    @test isapprox(T_set, 657.432; rtol=0.02)

    # Independent cross-check: the vertical balance closes with the law's
    # T_set used as the back-line tension.
    _, T_lift, el_deg = KTD.lift_force_steady(lift, p.rho, p.v_wind_ref, p)
    θ = deg2rad(el_deg)
    d = KTD.lift_chain_design(sys, p, lift, hub_placed; omega_eq=0.0)
    cyan_dir = normalize(d.bearing_pos .- d.sky_pos)
    back_ax = p.tether_length * cos(p.elevation_angle) + KTD.scaled_back_anchor_fwd_x(p)
    back_dir = normalize([back_ax, 0.0, 0.0] .- d.sky_pos)
    m_sa = KTD.SKY_ANCHOR_MASS_KG
    residual =
        T_lift * sin(θ) - T_cyan * (-cyan_dir[3]) - T_set * (-back_dir[3]) - m_sa * 9.81
    @test abs(residual) < 1e-6
end

@testset "active winch — the law captures the thrust-to-lift shift across elevation" begin
    sys, u0, p, lift, _ = anchor_machine()

    Tsets = Float64[]
    for el_deg in (25.0, 30.0, 35.0, 40.0)
        p_el = override_params(p; elevation_angle=deg2rad(el_deg))
        # The design geometry at each elevation (the rigid hub on the design
        # shaft — a well-defined static sweep, no ODE).
        hub_el = p.tether_length .* [cosd(el_deg), 0.0, sind(el_deg)]
        T_set, T_back_2x2, _ = design_split(p_el, sys, lift, hub_el)
        # Ratio-1 at every elevation: the law tracks the taut split, never a
        # fixed 320 N constant.
        @test T_set ≈ T_back_2x2 rtol = 1e-9
        push!(Tsets, T_set)
    end
    # The set point MOVES with elevation (thrust-to-lift shift): the old
    # `back_line_T_design ∝ lifter_scale_factor` is elevation-blind, this law
    # is not.  A flat line would read max == min.
    @test maximum(Tsets) - minimum(Tsets) > 1.0   # N — a real shift, not noise
    @test length(unique(round.(Tsets, digits=6))) == length(Tsets)
end

@testset "active winch — scale laws behave the same at every rung" begin
    sys, _, p, lift, _ = anchor_machine()

    L0 = 14.2127   # m — the anchor's grounded design back-line length (test_back_line_element.jl)
    dev1 = KTD.ActiveWinchBackline(p, lift; L0=L0)
    @test dev1.T_set0 ≈ KTD.back_line_T_design(lift, p) rtol = 1e-12

    # T_min = 0.2·T_set0, floored at a small absolute.
    @test dev1.T_min ≈ max(0.2 * dev1.T_set0, KTD.ACTIVE_WINCH_T_MIN_FLOOR_N) rtol = 1e-12
    @test dev1.T_min > 0.0
    @test 0.2 * dev1.T_set0 > KTD.ACTIVE_WINCH_T_MIN_FLOOR_N  # the anchor is above the floor

    # v_max anchors at the 5 kW machine and scales with the tether length.
    @test dev1.v_max ≈ KTD.ACTIVE_WINCH_V_MAX_REF_MPS * (18.8 / KTD.BACK_ANCHOR_REF_L_M) rtol =
        1e-12
    @test dev1.v_max == KTD.ACTIVE_WINCH_V_MAX_REF_MPS   # ratio-1 at the anchor
    p2 = override_params(p; tether_length=37.6)          # doubled length
    dev2 = KTD.ActiveWinchBackline(p2, lift; L0=2 * L0, T_set0=dev1.T_set0)
    @test dev2.v_max ≈ 2.0 * dev1.v_max rtol = 1e-12

    # c_drum = 0.8·T_set0/v_max — a full-strength depower (ΔT_set = 0.8·T_set0)
    # runs the drum exactly at v_max at every rung.
    @test dev1.c_drum ≈ KTD.ACTIVE_WINCH_C_DRUM_FRAC * dev1.T_set0 / dev1.v_max rtol = 1e-12
    @test (0.8 * dev1.T_set0) / dev1.c_drum ≈ dev1.v_max rtol = 1e-12

    # a_max = v_max/τ_accel.
    @test dev1.a_max ≈ dev1.v_max / KTD.ACTIVE_WINCH_TAU_ACCEL_S rtol = 1e-12

    # THE scale-invariance property: the fast-loop time constant
    # τ_fast = c_drum·L0/EA absorbs the LOAD scale exactly (c_drum ∝ T_set0 ∝ s,
    # EA ∝ s) — the anchor and a 10x-lifter machine have the identical loop
    # time constant on the same geometry ("the loop behaves the same at every
    # rung").  On different geometry it scales only with L0/tether.
    s1 = KTD.lifter_scale_factor(lift, p)
    EA1 = p.EA_back_line * s1
    tau1 = dev1.c_drum * L0 / EA1
    lift10 = StackedLifterParams(
        10.0 * lift.T_ref, 11.0, 70.0, 1.5, 0.0, 0.0, 0.0, 25.0, true
    )
    dev_same = KTD.ActiveWinchBackline(p, lift10; L0=L0)
    EA_same = p.EA_back_line * KTD.lifter_scale_factor(lift10, p)
    tau_same = dev_same.c_drum * L0 / EA_same
    @test tau_same ≈ tau1 rtol = 1e-12
    p_big = override_params(p; tether_length=95.0)
    dev_big = KTD.ActiveWinchBackline(p_big, lift10; L0=27.0)
    EA_big = p.EA_back_line * KTD.lifter_scale_factor(lift10, p)
    tau_big = dev_big.c_drum * 27.0 / EA_big
    @test tau_big / tau1 ≈ (27.0 / 95.0) / (L0 / 18.8) rtol = 1e-9

    # Drum travel: payout authority (depower, L_winch > 0) and reel-in
    # capacity (drum, L_winch < 0).
    @test dev1.L_winch_max ≈ KTD.active_winch_max_payout(p) rtol = 1e-12
    @test dev1.L_winch_min ≈ -KTD.ACTIVE_WINCH_L_MAX_FRAC * L0 rtol = 1e-12
    @test dev1.L_winch_min < 0.0 < dev1.L_winch_max
end

@testset "active winch — the handoff accepts a design cyan preload (pre-settle)" begin
    sys, u0, p, lift, _ = anchor_machine()
    wf = (pos, t) -> [p.v_wind_ref, 0.0, 0.0]

    # The LIVE read at the built state: the cyan sits at its cut length, so
    # it reads ~zero and the balance overstates the back-line share — the
    # 2026-12-05 settle reel-in bug.
    dev_live = KTD.ActiveWinchBackline(p, lift; L0=14.2127)
    KTD.initialize_active_winch!(dev_live, u0, sys, p, lift, wf)
    @test dev_live.T_set0 > 0.0
    @test dev_live.handoff_done

    # The DESIGN cyan preload (the taut 2x2 at the placed hub) is much larger.
    F_ax_rigid = KTD.design_axial_preload(sys, p, lift, u0; omega_eq=0.0, wind_fn=nothing)
    placement = KTD.trpt_matched_place(sys, p, F_ax_rigid, 0.0, 0.0, nothing)
    _, _, T_cyan_design = design_split(p, sys, lift, placement.ctrs[sys.n_ring])
    @test T_cyan_design > 10.0

    # The kwarg replaces the live read: the set point must come DOWN (the
    # design preload lowers the back-line share, so the settle drum stops
    # reeling the anchor down).
    dev_design = KTD.ActiveWinchBackline(p, lift; L0=14.2127)
    KTD.initialize_active_winch!(dev_design, u0, sys, p, lift, wf; cyan_T=T_cyan_design)
    @test dev_design.T_set0 < dev_live.T_set0
    @test dev_design.T_set0 > 0.0
    @test dev_design.handoff_done
end

@testset "active winch — elastic member law and loud failure" begin
    sys, _, p, lift, _ = anchor_machine()
    L0 = 14.2127
    EA = 707_000.0
    dev = KTD.ActiveWinchBackline(p, lift; L0=L0)

    # T_el = EA·ε with ε = (b_dist − rest)/rest, rest = L0 + L_winch.
    @test KTD.active_winch_tension(dev, L0, L0, EA) == 0.0        # at rest: zero
    @test KTD.active_winch_tension(dev, L0 - 5.0, L0, EA) == 0.0  # tension-only
    dev.L_winch = 0.0
    eps = 4.5e-4
    d = L0 * (1.0 + eps)
    @test KTD.active_winch_tension(dev, d, L0, EA) ≈ EA * eps rtol = 1e-12
    @test KTD.active_winch_tension(dev, d, L0, EA) ≈ 320.0 rtol = 0.01

    # Payout lowers the tension at a fixed anchor distance; reel-in raises it.
    dev.L_winch = 0.1
    @test KTD.active_winch_tension(dev, d, L0, EA) < EA * eps
    dev.L_winch = -0.05
    @test KTD.active_winch_tension(dev, d, L0, EA) > EA * eps

    # Bad geometry is loud, never a silent zero (physics-topology.md §6).
    dev.L_winch = 0.0
    @test_throws ErrorException KTD.active_winch_tension(dev, d, 0.0, EA)
    @test_throws ErrorException KTD.active_winch_tension(dev, d, L0, 0.0)
    dev.L_winch = -L0 - 1.0
    @test_throws ErrorException KTD.active_winch_tension(dev, d, L0, EA)
    dev.L_winch = 0.0

    # The T_set law itself is loud on a degenerate geometry (flat back line).
    @test_throws ErrorException KTD.active_winch_t_set(
        415.0, deg2rad(70.0), 245.0, 0.5, 0.0, 0.3
    )
    # Zero-elevation sanity: with no lift and no cyan load the set point is the
    # anchor's own weight share (negative → the anchor cannot be held taut at
    # this geometry; the caller floors it — never the law's job to clamp).
    T_set_zero = KTD.active_winch_t_set(0.0, 0.0, 0.0, 0.0, 0.8, 0.3)
    @test T_set_zero < 0.0
end
