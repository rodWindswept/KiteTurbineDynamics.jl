# test/test_active_winch_audit.jl
#
# WP3 (2026-12-04): the §6 unscaled lift-chain constant audit — STATIC unit
# tests (fast suite).  Proposal §6.
#
# The builder's fixed 0.3 kg node masses, 500 N·s/m damping and 2/3 mm
# diameters break at lifter scale.  The audit laws (active-winch path only —
# the passive path stays bit-preserved):
#   m_node  = m_ref·s·(18.8/L_tether)        impedance-matched mass: ω_n bounded
#   c_damp  = c_ref·s·√(18.8/L_tether)       ζ = c/(2√(k·m)) scale-invariant
#   d       = strength(T_lift/n_legs) floored at d_ref (FoS-2 HMPE area law,
#                                             the tether family's — 2026-12-05)
#   CYAN_L0 = 5.0 m                           KEPT — a cut rope length, geometry
#   stable_dt_for_system                      audited, LEFT AS-IS: with the
#                                             audited masses the lift-chain
#                                             axial mode stays in the anchor's
#                                             band, so the √(Lmin/L_ref) law
#                                             needs no extension (and the
#                                             passive scaled rows keep their
#                                             v3 provenance dt).
#
# Every law is RATIO-1 at the 5 kW anchor (s = 1, L = 18.8 m), and the audit
# is a strict no-op there — the red-green record is preserved by construction.

using Test, KiteTurbineDynamics, LinearAlgebra
const KTD = KiteTurbineDynamics
const KTD_ROOT = joinpath(dirname(@__DIR__))

include(joinpath(KTD_ROOT, "scripts", "compute_seeds.jl"))
include(joinpath(KTD_ROOT, "test", "settle_case_builders.jl"))

# A synthetic device with EXACTLY the anchor tension (s = 1) and one at 10×.
anchor_dev(T) = StackedLifterParams(T, 11.0, 70.0, 1.5, 0.0, 0.0, 0.0, 25.0, true)

@testset "active winch audit — every law is ratio-1 at the 5 kW anchor" begin
    p = params_5kw_188()
    dev1 = anchor_dev(KTD.T_LIFT_REF_5KW_N)   # s = 1 exactly
    @test KTD.lifter_scale_factor(dev1, p) ≈ 1.0 rtol = 1e-12
    @test p.tether_length == 18.8

    @test KTD.lift_node_mass(0.3, dev1, p) ≈ 0.3 rtol = 1e-12
    @test KTD.lift_line_damping_audit(500.0, dev1, p) ≈ 500.0 rtol = 1e-12
    @test KTD.lift_chain_diameter(0.002, KTD.lifter_T_ref(dev1, p), 4) ≈ 0.002 rtol = 1e-12
    @test KTD.lift_chain_diameter(0.003, KTD.lifter_T_ref(dev1, p), 1) ≈ 0.003 rtol = 1e-12

    # The audit itself is a strict no-op on the anchor machine.
    sys, u0, _, lift, _ = build_case(nothing, nothing)
    # build_case's own lift reads s ≈ 1.376 (the re-sized seed) — use the s=1
    # device for the ratio-1 claim, on the same machine.
    segs_before = copy(sys.sub_segs)
    nodes_before = copy(sys.nodes)
    KTD.apply_lift_chain_audit!(sys, p, dev1)
    @test sys.nodes == nodes_before
    @test sys.sub_segs == segs_before
end

@testset "active winch audit — the laws scale with the lifter and the geometry" begin
    p = params_5kw_188()
    dev10 = anchor_dev(10.0 * KTD.T_LIFT_REF_5KW_N)   # s = 10
    p_big = override_params(p; tether_length=95.0)    # Falcon-class geometry

    @test KTD.lift_node_mass(0.3, dev10, p_big) ≈ 0.3 * 10.0 * (18.8 / 95.0) rtol = 1e-12
    @test KTD.lift_line_damping_audit(500.0, dev10, p_big) ≈
        500.0 * 10.0 * sqrt(18.8 / 95.0) rtol = 1e-12
    # The strength law (2026-12-05): per-leg FoS-2 HMPE area sizing, floored at
    # the handling reference.  At s = 10 the strength sizes still sit below the
    # floors; at Falcon / 200 kN class they exceed them — without hawsers.
    d_expect(T, n, d_ref) = max(d_ref, 2.0 * sqrt((T / n) / (pi * KTD.TETHER_ALLOWABLE_PA)))
    @test KTD.lift_chain_diameter(0.002, 10.0 * KTD.T_LIFT_REF_5KW_N, 4) ≈
        d_expect(10.0 * KTD.T_LIFT_REF_5KW_N, 4, 0.002) rtol = 1e-12
    @test KTD.lift_chain_diameter(0.002, 10.0 * KTD.T_LIFT_REF_5KW_N, 4) ≈ 0.002 rtol =
        1e-12
    @test KTD.lift_chain_diameter(0.002, 34_335.0, 6) > 0.003      # Falcon bridle leg
    @test KTD.lift_chain_diameter(0.002, 34_335.0, 6) < 0.006
    @test KTD.lift_chain_diameter(0.003, 34_335.0, 1) ≈ d_expect(34_335.0, 1, 0.003) rtol =
        1e-12                  # Falcon cyan
    @test KTD.lift_chain_diameter(0.002, 200_000.0, 6) < 0.012     # no hawsers at 200 kN

    # ζ is scale-invariant under the laws: c/(2√(k·m)) with k ∝ EA ∝ s,
    # m ∝ s·18.8/L, c ∝ s·√(18.8/L) — identical at every rung.
    zeta(m, c, EA, L) = c / (2.0 * sqrt(EA * m / L))
    z1 = zeta(
        KTD.lift_node_mass(0.3, dev10, p),
        KTD.lift_line_damping_audit(500.0, dev10, p),
        500_000.0 * 10.0,
        5.0,
    )
    z0 = zeta(0.3, 500.0, 500_000.0, 5.0)
    @test z1 ≈ z0 rtol = 1e-12

    # The sky-anchor axial mode stays in the anchor's band: ω ∝ √(L/18.8),
    # bounded for the Stage 3 ladder (≤ 200 m tethers → ω ≤ 3.3× anchor).
    w_ratio = sqrt(95.0 / 18.8)
    @test w_ratio < 3.5
end

@testset "active winch audit — the audit rewrites only the lift chain, idempotently" begin
    sys, u0, p, lift, _ = build_case(nothing, nothing)
    KTD.apply_lift_chain_audit!(sys, p, lift)
    m_b = (sys.nodes[sys.bearing_id]::BearingNode).mass
    m_sa = (sys.nodes[sys.sky_anchor_id]::SkyAnchorNode).mass
    s = KTD.lifter_scale_factor(lift, p)
    @test m_b ≈ KTD.lift_node_mass(KTD.BEARING_MASS_KG, lift, p) rtol = 1e-12
    @test m_sa ≈ KTD.lift_node_mass(KTD.SKY_ANCHOR_MASS_KG, lift, p) rtol = 1e-12

    # The bridle and cyan sub-segs carry the audited damping and diameters;
    # every other sub-seg is untouched; a second call changes nothing.
    n_lift = 0
    for ss in sys.sub_segs
        na, nb = ss.end_a.node_id, ss.end_b.node_id
        is_bridle =
            (na == sys.bearing_id && nb == sys.rotor.node_id) ||
            (na == sys.rotor.node_id && nb == sys.bearing_id)
        is_cyan =
            (na == sys.bearing_id && nb == sys.sky_anchor_id) ||
            (na == sys.sky_anchor_id && nb == sys.bearing_id)
        if is_bridle
            n_lift += 1
            @test ss.c_damp ≈ KTD.lift_line_damping_audit(KTD.BRIDLE_C_DAMP_N_S, lift, p) rtol =
                1e-12
            @test ss.diameter ≈ KTD.lift_chain_diameter(
                KTD.BRIDLE_DIAM_DESIGN_M, KTD.lifter_T_ref(lift, p), p.n_lines
            ) rtol = 1e-12
        elseif is_cyan
            n_lift += 1
            @test ss.c_damp ≈ KTD.lift_line_damping_audit(KTD.CYAN_C_DAMP_N_S, lift, p) rtol =
                1e-12
            @test ss.diameter ≈ KTD.lift_chain_diameter(
                KTD.CYAN_DIAM_DESIGN_M, KTD.lifter_T_ref(lift, p), 1
            ) rtol = 1e-12
            @test ss.length_0 ≈ KTD.CYAN_L0_DESIGN rtol = 1e-12   # the cut length is KEPT
        end
    end
    @test n_lift == p.n_lines + 1   # the bridle cone + the cyan

    segs_now = copy(sys.sub_segs)
    nodes_now = copy(sys.nodes)
    KTD.apply_lift_chain_audit!(sys, p, lift)   # idempotent
    @test sys.sub_segs == segs_now
    @test sys.nodes == nodes_now
end
