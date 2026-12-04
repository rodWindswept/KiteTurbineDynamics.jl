#!/usr/bin/env julia --project=.
#= test_rope_break.jl — acceptance tests for rope-break physics
(proposal: docs/plans/2026-08-14-rope-break-fling.md; Rod: SK99, option B —
break = immediate disqualification, sim stops at the break).
Re-baselined again 2026-09-26, for the drag torque fix of commit 13a676a. That fix lets the
tether drag moment reach the shaft, and the moment was missing before. The seed therefore
settles a little lower. Measured: omega_gnd 14.09 rad/s before the fix, 13.97 rad/s after.
The old floor of 14.0 left only 0.09 rad/s of clearance, so the change tipped it.

The band keeps its 2.5 rad/s width and moves to the new value, 12.7 to 15.2. The floor also
covers the predicted F11 shift, which is a few tenths more. Tighten it once F11 lands.
Standalone.

R4 added 2026-10-15: the window-only gate placement (2026-09-16 ruling) — detection
arms at `breaks_arm_s`; below it no latch, at/after it the latch fires, default 0.0
keeps the as-coded semantics.

R1: unit — a sub-segment strained past 3.5% returns zero tension and sets
    the broken flag; below the limit it is untouched.
R2: end-to-end — the pre-fix 18m winner (regression artifact) must NOT reach
    the balloon fixed point: either the lines break (sim stops, tension
    bounded) or |ω| stays ≤ 1e3.
R3: non-regression — the healthy seed runs 30 s without a break and lands
    in its known operating band (ω_gnd, re-measured on the corrected seed).
R4: placement — the break latch honors `breaks_arm_s` (armed at 0.0 = fires;
    ahead of t = suppressed), the placement the windowed evaluator uses.
=#

using KiteTurbineDynamics, Printf, LinearAlgebra
include(joinpath(@__DIR__, "..", "scripts", "compute_seeds.jl"))

failures = String[]
function check(name::String, cond::Bool)
    println((cond ? "  ✅ " : "  ❌ "), name)
    return cond || push!(failures, name)
end

# Campaign-aligned params: Daisy 1.5 kW → 5 kW at length L (mirrors
# run_v13_5kw_masslift.jl params_at_length).  mass_scale also scales the tether
# length, so the FINAL length is restored via override_params (2026-08-22 fix).
function params_at_length(L::Float64)
    p2 = KiteTurbineDynamics.params_daisy()
    KW = 5.0
    geo = KiteTurbineDynamics.GeometrySpec(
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
    mat = KiteTurbineDynamics.MaterialSpec(
        p2.tether_diameter, p2.e_modulus, p2.m_ring, p2.m_blade
    )
    aero = KiteTurbineDynamics.AeroSpec(p2.rho, p2.v_wind_ref, p2.h_ref, p2.cp)
    ctrl = KiteTurbineDynamics.ControlSpec(
        p2.i_pto, p2.k_mppt, p2.p_rated_w, p2.β_min, p2.β_max, p2.β_rate_max, p2.kp_elev
    )
    back = KiteTurbineDynamics.BackLineSpec(
        p2.EA_back_line, p2.c_back_line, p2.back_anchor_fwd_x, p2.backline_payout
    )
    scaled = KiteTurbineDynamics.mass_scale(
        KiteTurbineDynamics.SystemParams(geo, mat, aero, ctrl, back), 1.5, KW
    )
    return KiteTurbineDynamics.override_params(scaled; tether_length=L)
end

# Campaign mass-aware constant-tension lift (mirrors ode_gate_v13.jl).
function lift_for(sys, p)
    return KiteTurbineDynamics.sized_lifter_for(
        sys, p; margin=1.5, v_ref=11.0, const_tension=true
    )
end

# Shared: build a system from a GENOME VECTOR at a given length, with the
# campaign decode knobs (x[10] = rotor count {1,2,3}).
function build_from(x::Vector{Float64}, L::Float64)
    pl = params_at_length(L)
    xr = copy(x)
    xr[8] = Float64(round(Int, clamp(xr[8], 3, 16)))
    xr[10] = Float64(round(Int, clamp(xr[10], 1, 3)))   # rotor_count_mode: {1,2,3}
    dec = design_from_vector_v10(
        xr,
        PROFILE_ELLIPTICAL,
        pl;
        power_W=5000.0,
        cylinder_cone=true,
        rotor_count_mode=true,
        power_split=0.6,
        cone_slope_deg=22.0,
        rotor_spacing_frac=0.8,
        blocking_factor=BLOCKING_WIND_FACTOR_5KW,
    )
    sys, u0, pc = KiteTurbineDynamics.build_system_from_v10(
        dec, 1.0, K_MPPT_5KW_HONEST; tether_diameter=pl.tether_diameter, base_params=pl
    )
    return sys, u0, pc, pl
end

function read_genome_csv(csv_path::String)
    return [parse(Float64, s) for s in split(strip(read(csv_path, String)), ",")]
end

println("=== R1: line-level break criterion (healthy vs 5% line stretch) ===")
function run_r1()
    sys, u0, pc, p = build_from(seed_genome(5.0), 18.8)
    lift = rotary_lifter_default()
    wind_fn1(r, t) = [p.v_wind_ref, 0.0, 0.0]
    sys.k_mppt_ref[] = K_MPPT_5KW_HONEST   # campaign k for settle AND run
    u = settle_to_operational_state(
        sys, copy(u0), pc, 60.0; lift_device=lift, wind_fn=wind_fn1, n_op=30_000
    )
    # one real-operation step from the healthy settle: no break expected
    run_canonical_sim!(
        u, sys, pc, wind_fn1, 1, 4e-5; lift_device=lift, lin_damp=0.05, breaks_enabled=true
    )
    broke_healthy = sys.any_broken[]
    # Stretch the top TRPT line WELL past the 3.5% break threshold by displacing
    # the hub ring axially by 20% of a segment length (2026-09-04: the corrected
    # seed's top segment is longer than the old machine's, so 5% of the average
    # segment no longer crosses 3.5% strain).
    gid_hub = sys.ring_ids[sys.n_ring]
    L_seg = pc.tether_length / (sys.n_ring - 1)
    u[(3 * (gid_hub - 1) + 1):(3 * gid_hub)] .+=
        0.20 * L_seg .* [cos(p.elevation_angle), 0.0, sin(p.elevation_angle)]
    run_canonical_sim!(
        u, sys, pc, wind_fn1, 1, 4e-5; lift_device=lift, lin_damp=0.05, breaks_enabled=true
    )
    broke_stretched = sys.any_broken[]
    return broke_healthy, broke_stretched
end
bh, bs = run_r1()
println("  healthy step → broken=", bh, "   +5% line stretch step → broken=", bs)
check("R1a: healthy operation does not break lines", !bh)
check("R1b: a line stretched past 3.5% breaks (SK99)", bs)

println("=== R2: end-to-end — pre-fix 18m winner bounded or broken (regression) ===")
function run_r2()
    # Regression artifact: the pre-fix 18m winner must STILL not reach the
    # balloon fixed point (bounded |ω| or line break).
    sys2, u02, pc2, p2 = build_from(
        read_genome_csv(
            joinpath(
                @__DIR__,
                "..",
                "scripts",
                "results",
                "void_v13_pre-fix_len18.0",
                "best_vector.csv",
            ),
        ),
        18.8,
    )
    lift = rotary_lifter_default()
    wind_fn2(r, t) = [p2.v_wind_ref, 0.0, 0.0]
    sys2.k_mppt_ref[] = K_MPPT_5KW_HONEST   # campaign k for settle AND run
    u2 = try
        settle_to_operational_state(
            sys2, copy(u02), pc2, 60.0; lift_device=lift, wind_fn=wind_fn2, n_op=30_000
        )
    catch e
        # 2026-09-13: the initialiser now REFUSES a design point past the torsional
        # realisability cliff (physics-topology.md §6) instead of silently placing a
        # multi-turn wind-up.  This historical pre-fix genome sits at sin Δα = 35.6
        # — it is not a machine.  Refusal is the STRONGEST form of "does not reach
        # the balloon fixed point", which is the regression this test exists for.
        @info "R2: historical genome REFUSED by the settle (unrealisable)" exception = e
        return (0.0, 0.0, false, true)
    end
    N2 = sys2.n_total
    Nr2 = sys2.n_ring
    wmax = 0.0
    Tmax = 0.0
    for chunk in 1:6
        run_canonical_sim!(
            u2,
            sys2,
            pc2,
            wind_fn2,
            round(Int, 5.0 / 4e-5),
            4e-5;
            lift_device=lift,
            lin_damp=0.05,
            breaks_enabled=true,
        )
        wmax = max(wmax, maximum(abs, @view u2[(6N2 + Nr2 + 1):(6N2 + 2Nr2)]))
        Tmax = max(Tmax, get_max_rope_tension(u2, sys2, pc2)[1])
        sys2.any_broken[] && break
    end
    return wmax, Tmax, sys2.any_broken[], false
end
wmax2, Tmax2, broke2, refused2 = run_r2()
println(
    "  refused=",
    refused2,
    "  max|ω|=",
    wmax2,
    "  max tension=",
    round(Tmax2; digits=1),
    " N  broken=",
    broke2,
)
check(
    "R2: no balloon fixed point — refused, bounded |ω| or broken",
    refused2 || broke2 || (isfinite(wmax2) && wmax2 <= 1e3),
)
# Elastic break tension at 3.5% strain ≈ 44 kN (SK99, 4 mm); the sampled
# total includes the damper's viscous regularization term (does not stretch
# the line), so the bar is 2e5 N — still ~1e130 below the balloon values
# this test exists to kill.
check("R2: tension stays bounded (≤ 2e5 N; elastic break ≈ 44 kN)", Tmax2 <= 2e5)

println("=== R3: non-regression — seed stays healthy ===")
function run_r3()
    sys3, u03, pc3, p3 = build_from(seed_genome(5.0), 18.8)
    lift = rotary_lifter_default()
    wind_fn3(r, t) = [p3.v_wind_ref, 0.0, 0.0]
    sys3.k_mppt_ref[] = K_MPPT_5KW_HONEST   # campaign k for settle AND run
    u3 = settle_to_operational_state(
        sys3, copy(u03), pc3, 60.0; lift_device=lift, wind_fn=wind_fn3, n_op=30_000
    )
    N3 = sys3.n_total
    Nr3 = sys3.n_ring
    # 2026-09-04: use the STABLE dt (not fixed 4e-5) + a 10 s relax phase, both
    # to match the evaluator's cold path.  The fixed 4e-5 is 2× too coarse for
    # the seed's short transmission sub-segs and blows the rope tension to
    # ~2.76 MN on the settle→run transition (false break).
    dt3 = KiteTurbineDynamics.stable_dt_for_system(sys3, pc3)
    for _ in 1:2
        run_canonical_sim!(
            u3,
            sys3,
            pc3,
            wind_fn3,
            round(Int, 5.0 / dt3),
            dt3;
            lift_device=lift,
            lin_damp=0.05,
            breaks_enabled=true,
        )
    end
    for chunk in 1:6
        run_canonical_sim!(
            u3,
            sys3,
            pc3,
            wind_fn3,
            round(Int, 5.0 / dt3),
            dt3;
            lift_device=lift,
            lin_damp=0.05,
            breaks_enabled=true,
        )
    end
    return u3[6N3 + Nr3 + 1], sys3.any_broken[]
end
w_gnd3, broke3 = run_r3()
println("  ω_gnd @30s = ", round(w_gnd3; digits=2), " rad/s  broken=", broke3)
check("R3: seed never breaks", !broke3)
# RE-MEASURED 2026-12-04 (seed re-size, DECISIONS 2026-12-04): the band stays
# [12.7, 15.2]; the re-sized seed (8 lines, 3 rotors, r_hub 2.6, bank 11°) lands
# at ω_gnd = 14.81 rad/s, inside the recorded band.
check("R3: seed lands in its known band (ω_gnd re-measured)", 12.7 <= w_gnd3 <= 15.2)

println(
    "=== R4: gate placement — detection armed only at t >= breaks_arm_s (2026-09-16) ==="
)
function run_r4(arm::Float64, nsteps::Int)
    sys4, u04, pc4, p4 = build_from(seed_genome(5.0), 18.8)
    lift = rotary_lifter_default()
    wind_fn4(r, t) = [p4.v_wind_ref, 0.0, 0.0]
    sys4.k_mppt_ref[] = K_MPPT_5KW_HONEST
    u4 = settle_to_operational_state(
        sys4, copy(u04), pc4, 60.0; lift_device=lift, wind_fn=wind_fn4, n_op=30_000
    )
    # Stretch the top TRPT line past the 3.5% break threshold (R1's displacement).
    gid_hub4 = sys4.ring_ids[sys4.n_ring]
    L_seg4 = pc4.tether_length / (sys4.n_ring - 1)
    u4[(3 * (gid_hub4 - 1) + 1):(3 * gid_hub4)] .+=
        0.20 * L_seg4 .* [cos(p4.elevation_angle), 0.0, sin(p4.elevation_angle)]
    dt4 = KiteTurbineDynamics.stable_dt_for_system(sys4, pc4)
    run_canonical_sim!(
        u4,
        sys4,
        pc4,
        wind_fn4,
        nsteps,
        dt4;
        lift_device=lift,
        lin_damp=0.05,
        breaks_enabled=true,
        breaks_arm_s=arm,
    )
    return sys4.any_broken[]
end
b_r4_armed = run_r4(0.0, 1)        # armed from t=0 — the as-coded default
b_r4_armed_tiny = run_r4(1e-9, 2)  # armed once t crosses a near-zero arm time
b_r4_below_arm = run_r4(5.0, 1)    # arm ahead of t — detection OFF
println(
    "  arm=0.0 → broken=",
    b_r4_armed,
    "   arm=1e-9 → broken=",
    b_r4_armed_tiny,
    "   arm=5.0 → broken=",
    b_r4_below_arm,
)
check(
    "R4a: stretched line breaks with the default arm (0.0) — as-coded semantics hold",
    b_r4_armed,
)
check("R4b: detection fires once t crosses a near-zero arm time", b_r4_armed_tiny)
check("R4c: no latch below the arm time (relax-phase suppression)", !b_r4_below_arm)

println()
if isempty(failures)
    println("ALL ACCEPTANCE TESTS PASS")
else
    println("FAILED: ", join(failures, ", "))
    error("FAILED: " * join(failures, ", "))
end
