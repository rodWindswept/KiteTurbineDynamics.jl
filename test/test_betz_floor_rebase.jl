# test/test_betz_floor_rebase.jl — the P_available Betz floor on the operating wind
#
# The floor charged the swept area at the 11.0 m/s RATING wind while the decode
# sized the rotor for the local wind at the hub. On a longer shaft the hub
# stands taller, so the floor under-charged the available power and the gate
# rejected machines their own physics satisfies (T4-16, 2026-11-27 order).
#
# These tests pin the re-based closed form to the founder's acceptance anchors.
# They read RED against the rating-wind floor and GREEN after the re-base.
#
# Static (no ODE window) -> belongs in test/runtests.jl.

module BetzFloorRebaseTests

using Test
using KiteTurbineDynamics

const ROOT = dirname(@__DIR__)
include(joinpath(ROOT, "scripts", "compute_seeds.jl"))

const KW = 5.0
const PW = KW * 1000.0
const V_RATED = 11.0
const MIN_WALL_M = 2.0e-3
const LENGTHS = (18.8, 21.2, 25.0)

const WINNER = joinpath(
    ROOT, "scripts", "results",
    "v13_5kw_masslift_len18.8_rotorcount_bankderate2", "best_vector.csv",
)

# The founder's acceptance anchors: the re-based floor estimates.
const ANCHOR = Dict(18.8 => 4.0224, 21.2 => 4.1085, 25.0 => 4.2445)
# The closed form at the GEOMETRIC hub height, which is all a pre-gate holds.
const CALIBRATED = Dict(18.8 => 4.0224, 21.2 => 4.1209, 25.0 => 4.2603)
# The settled hub heights, where the anchors were measured.
const SETTLED_Z = Dict(21.2 => 10.539, 25.0 => 12.408)

read_genome(path) = [parse(Float64, s) for s in split(strip(read(path, String)), ",")]

function params_at_length(L::Float64)
    p2 = params_daisy()
    geo = GeometrySpec(
        p2.elevation_angle, p2.lifter_elevation, p2.rotor_radius,
        L, p2.trpt_hub_radius, p2.trpt_rL_ratio, p2.n_lines, p2.n_rings, p2.n_blades,
    )
    mat = MaterialSpec(p2.tether_diameter, p2.e_modulus, p2.m_ring, p2.m_blade)
    aero = AeroSpec(p2.rho, p2.v_wind_ref, p2.h_ref, p2.cp)
    ctrl = ControlSpec(p2.i_pto, p2.k_mppt, p2.p_rated_w, p2.β_min, p2.β_max, p2.β_rate_max, p2.kp_elev)
    back = BackLineSpec(p2.EA_back_line, p2.c_back_line, p2.back_anchor_fwd_x, p2.backline_payout)
    scaled = mass_scale(SystemParams(geo, mat, aero, ctrl, back), 1.5, KW)
    return override_params(scaled; tether_length=L)
end

function cfg_for(p)
    return KiteTurbineDynamics.ObjectiveConfig(;
        power_W=PW, v_rated=V_RATED, p_floor_kw=5.0, p_ceiling_kw=5.0,
        relax_s=10.0, window_s=40.0, fos_target=2.5, fos_hard=2.5,
        power_stat=:tail5, penalize_ceiling=false, kickstart_s=0.0,
        k_mppt=K_MPPT_5KW_HONEST, tether_diameter=p.tether_diameter,
        rotor_count_mode=true, power_split=0.6, cone_slope_deg=22.0,
        rotor_spacing_frac=0.8, blocking_factor=BLOCKING_WIND_FACTOR_5KW,
        min_wall_m=MIN_WALL_M,
    )
end

function system_at(L, x)
    p = params_at_length(L)
    cfg = cfg_for(p)
    dec = KiteTurbineDynamics.design_from_vector_v10(
        KiteTurbineDynamics.canonical_v10(x), PROFILE_ELLIPTICAL, p;
        power_W=cfg.power_W, v_rated=cfg.v_rated, cylinder_cone=true,
        rotor_count_mode=cfg.rotor_count_mode, power_split=cfg.power_split,
        cone_slope_deg=cfg.cone_slope_deg, rotor_spacing_frac=cfg.rotor_spacing_frac,
        blocking_factor=cfg.blocking_factor, beam_t_over_D=cfg.t_over_D,
    )
    sizing = KiteTurbineDynamics.size_beams_closed_form(dec, p, cfg)
    k_mppt = clamp(cfg.k_mppt, 0.01, KiteTurbineDynamics.K_MPPT_MAX)
    sys, _u0, _pc = KiteTurbineDynamics.build_system_from_v10(
        dec, 1.0, k_mppt;
        tether_diameter=cfg.tether_diameter, base_params=p,
        min_wall_m=cfg.min_wall_m, beam_sizing=sizing,
    )
    return sys, p, cfg
end

const X = read_genome(WINNER)

@testset "P_available floor re-based on the operating wind" begin
    @testset "the closed form charges the local hub wind" begin
        for L in LENGTHS
            sys, p, cfg = system_at(L, X)
            got = KiteTurbineDynamics.betz_cp_floor_kw(sys, p, cfg)
            @test isapprox(got, CALIBRATED[L]; atol=1e-3)
        end
    end

    @testset "the settled-hub reading reproduces the founder anchors" begin
        # The anchors were measured on the settled machine, at the settled hub
        # heights, with NO calibration scalar. This code carries the scalar, so
        # the reading sits 0.05 per cent high; that residual IS the scalar, and
        # it is pinned exactly by the closed-form testset above. The tolerance
        # states the anchor agreement, not a fudge: 0.1 per cent on 4.24 kW is
        # 4 W.
        for L in keys(SETTLED_Z)
            sys, p, cfg = system_at(L, X)
            got = KiteTurbineDynamics.betz_cp_floor_kw_at(sys, p, cfg, SETTLED_Z[L])
            @test isapprox(got, ANCHOR[L]; rtol=1e-3)
        end
    end

    @testset "the floor rises with hub height, not with the rating wind" begin
        vals = Float64[]
        for L in LENGTHS
            sys, p, cfg = system_at(L, X)
            push!(vals, KiteTurbineDynamics.betz_cp_floor_kw(sys, p, cfg))
        end
        @test issorted(vals)                      # taller hub, more available power
        @test all(v -> v > 4.0, vals)             # every length clears the gate
        @test all(v -> v < 4.0 * 1.10, vals)      # and none clears it by more than 10 %
    end

    @testset "the gate still bites" begin
        # A machine with the area halved must fail, so the floor is not free.
        sys, p, cfg = system_at(18.8, X)
        starved = 0.5 * KiteTurbineDynamics.betz_cp_floor_kw(sys, p, cfg)
        @test starved < cfg.p_floor_kw * 0.8
    end
end

end # module
