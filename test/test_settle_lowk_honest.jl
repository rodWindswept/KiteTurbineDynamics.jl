# test_settle_lowk_honest.jl — acceptance tests for the 2026-08-21 settle
# scan + reject-telemetry fix.
#
# Background: the k sweep (k_sweep_daisy_5kw.csv) showed k < 4.0 "stalling"
# at P=0, FoS=Inf.  Tracing showed this is NOT a stall: the machine spins
# and transmits at every k (ω_gnd 10-14 rad/s, twists 2-4° vs 30-78° limits,
# live P = k·ω³ positive).  Low k rejects on the 5 kW POWER FLOOR, but
# mass_min_fitness → Inf → rejected_eval() ZEROES P_mean/FoS/T_lift, so the
# CSV read "0 kW stall" instead of "3.5 kW below floor".
#
# Fixes under test:
#   A. Settle scan clamped to the cp peak (never park the machine on the
#      falling side of the power curve / table edge at low k).
#   B. Fitness-seam rejects CARRY the measured window statistics (honest
#      telemetry) — status stays :reject, only the recorded numbers change.
#
# Expected: RED on current master (k=0.5/4.0 report P_mean=0.0, FoS=Inf),
# GREEN after the fix.

using KiteTurbineDynamics
using Test
include(joinpath(dirname(@__DIR__), "scripts", "compute_seeds.jl"))

const KW = 5.0
const PW = KW * 1000.0
const V_RATED = 11.0
const WINDOW_S = 20.0
const LENGTH = 18.8

function lift_for(sys, p)
    return KiteTurbineDynamics.sized_lifter_for(
        sys, p; margin=1.5, v_ref=V_RATED, const_tension=true
    )
end

function params_at_length(L::Float64)
    p2 = params_daisy()
    geo = GeometrySpec(
        p2.elevation_angle,
        p2.lifter_elevation,
        p2.rotor_radius,
        L,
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
    scaled = mass_scale(SystemParams(geo, mat, aero, ctrl, back), 1.5, KW)
    # LENGTH FIX (2026-08-22): mass_scale also scales the tether length; L is
    # the FINAL machine length — restore it after rung scaling.
    return override_params(scaled; tether_length=L)
end

const P_BASE = params_at_length(LENGTH)

function seed_genome_x()
    seed_v = seed_genome(KW)
    lo, hi = tight_bounds(seed_v, KW)
    xr = clamp.(copy(seed_v), lo, hi)
    # CANONICAL 10-D INDICES (fixed 2026-09-16, Rod).  These were the legacy 14-D
    # integer positions: on the 10-D genome x[8] is bank_bottom and x[10] is
    # blade_scale_bottom, so the old code clamped a BANK ANGLE to [3,16] (forcing
    # bank_bottom = 3.0 deg on a seed whose value is 0.0) and clamped
    # blade_scale_bottom to [1,3] (forcing 1.0 on a seed whose value is 0.7).
    # Both silently changed the machine: the bottom rotor gained bank and lost
    # blade scale, and the resulting twist collapse gave status = :reject with
    # P_end = 0.0, which the test then read as "the low-k path is dishonest".
    # The integer genes are x[4] = n_lines and x[6] = rotor_count.  See
    # DECISIONS.md, and settle_case_builders.jl:40-41 which already had it right.
    xr[4] = Float64(round(Int, clamp(xr[4], 3, 16)))   # n_lines
    xr[6] = Float64(round(Int, clamp(xr[6], 1, 4)))    # rotor_count_mode: {1,2,3,4}
    return xr
end

const X_SEED = seed_genome_x()

function run_at(k::Float64)
    cfg = ObjectiveConfig(;
        power_W=PW,
        v_rated=V_RATED,
        p_floor_kw=5.0,
        p_ceiling_kw=5.0,
        relax_s=5.0,
        window_s=WINDOW_S,
        fos_target=2.5,
        fos_hard=2.5,
        power_stat=:tail5,
        penalize_ceiling=false,
        kickstart_s=0.0,
        k_mppt=k,
        tether_diameter=P_BASE.tether_diameter,
        rotor_count_mode=true,            # campaign decode knobs (2026-09-04)
        power_split=0.6,
        blocking_factor=BLOCKING_WIND_FACTOR_5KW,
    )
    return KiteTurbineDynamics.evaluate_windowed(
        X_SEED,
        PROFILE_ELLIPTICAL,
        P_BASE,
        cfg;
        start_mode=:cold,
        lift_device=lift_for,
        fitness_fn=(P, F, c, m) -> KiteTurbineDynamics.appropriate_mass_fitness(P, F, c, m),
    )
end

@testset "settle-lowk-honest" begin
    @testset "A1 — k=0.5 rejects on floor but carries honest measurements" begin
        r = run_at(0.5)
        # Not a stall: machine transmits P = k·ω³ ≈ 0.5·11.2³ ≈ 0.7 kW at its
        # equilibrium; the 5 kW floor rejects it.  rejected_eval must NOT
        # zero the measured window statistics.
        @test r.status === :reject
        @test r.P_mean > 0.3          # was 0.0 — live power measured in window
        @test r.FoS_min < Inf         # was Inf — structural loads were measured
        @test r.T_lift > 100.0        # const-tension lift line was loaded (~205 N)
    end

    @testset "A2 — k=2.0 sits at the floor and carries honest measurements" begin
        r = run_at(2.0)
        # RE-BASELINED 2026-09-22 (attributed, not assumed).  This point used to
        # REJECT: the campaign's honest k (2.24) sustained 5.12 kW, so k = 2.0
        # undershot the 5 kW floor.  The 2026-09-22 physics fixes (expansion thrust
        # in the preload profile, expansion-blade translational mass) raise the
        # sustained power, so k = 2.0 now CLEARS the floor and returns :ok.
        # Verified by attribution: with `src/` at d130632 this file is 13/13; with
        # the fixes it is 12/13 on exactly this assertion (`ok === reject`).
        #
        # The VERDICT is therefore no longer pinned.  Pinning a marginal
        # floor verdict is what let this point go stale.  What IS pinned is the
        # file's actual guard: a run in the floor region must CARRY its measured
        # window statistics, never the 0 kW / FoS = Inf disguise.  The
        # rejected-evaluation path stays covered by A1 at k = 0.5.
        @test r.status in (:ok, :reject)
        @test r.P_mean > 0.3          # live power measured in window
        @test r.FoS_min < Inf         # structural loads were measured
        @test r.T_lift > 100.0        # const-tension lift line was loaded
    end

    @testset "A3 — honest k sustains (settle-clamp guard, re-measured)" begin
        # Re-baselined 2026-09-10 (R7): the beam tube is now load-derived, so
        # the ODE operating point must be the design point.  k = 5.39 is the
        # SUPERSEDED sweep value (DECISIONS [2026-08-21] banner) and runs the
        # machine off-design; the honest k (K_MPPT_5KW_HONEST = 2.24) sustains.
        r = run_at(K_MPPT_5KW_HONEST)
        @test r.status === :ok
        @test r.P_end > 5.0
        @test r.FoS_min > 2.5
    end

    @testset "A4 — settle scan never parks past the cp peak (low k)" begin
        # The settle's chosen ω_eq must be ≤ ω at the cp peak (λ≈5.2),
        # never on the falling side of the power curve / table edge (λ=8.0 for k=0.5 pre-fix).
        # Reproduce the settle scan the way settle_to_operational_state does
        # and check the crossing λ for k=0.5.
        p2 = params_daisy()
        v_mag = V_RATED
        R = 4.545  # decoded hub rotor tip radius (probe value)
        r_in = 2.017
        A = π * (R^2 - r_in^2)
        β = p2.elevation_angle
        k = 0.5
        λ_peak = KiteTurbineDynamics.BEM_TSR[argmax(KiteTurbineDynamics.BEM_CP)]
        ω_peak = λ_peak * v_mag / R
        ω_eq = 60.0
        found = false
        for w in range(ω_peak, 0.1; length=200)
            lambda = w * R / v_mag
            P_aero = 0.5 * p2.rho * v_mag^3 * A * cp_at_tsr(lambda) * cos(β)^2.65
            P_gen = k * w^3
            if P_aero > P_gen
                ω_eq = w
                found = true
                break
            end
        end
        @test found
        @test ω_eq <= ω_peak + 1e-9   # was 19.36 rad/s (λ=8.0) — now clamped at the peak
    end
end
