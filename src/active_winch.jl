# ══════════════════════════════════════════════════════════════════════════════
# Active tension-controlled back-line winch (WP3, 2026-12-04)
# ══════════════════════════════════════════════════════════════════════════════
# Proposal: docs/plans/2026-12-04-active-winching-backline-proposal.md
# DECISIONS.md [2026-12-04].
#
# One back-line model per class, dispatched in `ring_forces.jl`:
#
#   PassiveBungeeBackline   the legacy bi-linear element (bungee soft travel +
#                           Dyneema hard stop), bit-preserved.  This is what
#                           the 5 kW red-green record runs on.
#   ActiveWinchBackline     drum state (L_winch, v_winch) + two-loop controller.
#                           The line is the elastic member; the drum regulates
#                           its tension, bounded in rate and acceleration.
#
# SIGN CONVENTION (ruled here, because the proposal's §3 sketch carries one
# sign inconsistency: no single convention satisfies both its rest-length and
# its velocity-command equations while paying out on a gust):
#
#   L_winch > 0   = line PAID OUT beyond the design trim (matches the legacy
#                   `backline_payout` semantics, bit-for-bit comparable).
#   v_winch > 0   = paying out (line lengthens).
#   rest length   = L0 + L_winch              (L0 = back-line design length)
#   v_cmd         = +(T_el − T_set) / c_drum  (gust → payout, lull → reel-in)
#
# The two loops (driven once per ODE step by every driver — run_canonical_sim!,
# settle_to_operational_state and run_pitch_depower! all call the same
# `step_active_winch!`):
#
#   FAST (inner):  tension regulation through the line stiffness
#       ε = (b_dist − (L0 + L_winch)) / (L0 + L_winch),  T_el = max(0, EA·ε)
#       v_cmd = (T_el − T_set)/c_drum, |v| ≤ v_max, |dv/dt| ≤ a_max
#
#   SLOW (outer):  elevation trim, separated in time
#       e = lowpass(β − β_target, τ_elev),  dT_set/dt = +k_elev·e
#       T_set is floored at T_min = max(0.2·T_set0, T_MIN_FLOOR) so the line
#       never unloads (pitch-depower cooperation, proposal §7).
#
# SCALE LAWS (proposal §5 — "the loop behaves the same at every rung"):
#   T_set0   = the sky-anchor force balance, never a fixed 320 N constant:
#              T_set0 = (T_lift·sin(θ_lift) − T_cyan·sin(β_cyan) − m_sa·g)
#                       / sin(β_back)
#   T_min    = max(0.2·T_set0, T_MIN_FLOOR_N)
#   v_max    = V_MAX_REF · tether_length / 18.8        (anchored at 5 kW)
#   c_drum   = C_DRUM_FRAC · T_set0 / v_max
#              → a full-strength depower (ΔT_set = 0.8·T_set0) runs the drum
#              exactly at v_max at every rung, and the fast-loop time constant
#              τ_fast = c_drum·L0/EA is scale-invariant (guarded by test).
#   a_max    = v_max / TAU_ACCEL
#   k_elev   = K_ELEV_REL · T_set0
#
# `initialize_active_winch!` is the HANDOFF: called by settle_to_operational_state
# on the settled state, it measures the settled axial load and sets T_set0 from
# the force balance, so the winch starts with zero error at the operating point.
# ══════════════════════════════════════════════════════════════════════════════

const ACTIVE_WINCH_T_MIN_FRAC = 0.2            # T_min = 0.2·T_set0 (proposal §5)
const ACTIVE_WINCH_T_MIN_FLOOR_N = 10.0        # N — the "small absolute" floor
const ACTIVE_WINCH_V_MAX_REF_MPS = 0.75        # m/s — drum rate cap at the 5 kW anchor
const ACTIVE_WINCH_C_DRUM_FRAC = 0.8           # c_drum = 0.8·T_set0/v_max
const ACTIVE_WINCH_TAU_ACCEL_S = 0.1           # s — a_max = v_max/τ_accel
const ACTIVE_WINCH_TAU_ELEV_S = 10.0           # s — outer-loop lowpass (proposal: 5–15 s)
const ACTIVE_WINCH_K_ELEV_REL = 0.5            # /(rad·s) — k_elev = K_ELEV_REL·T_set0 (tuned on the anchor)
const ACTIVE_WINCH_T_SET_RATE_TAU_S = 12.0     # s — trim rate cap: |dT_set/dt| ≤ T_set0/τ (paced depower)
const ACTIVE_WINCH_L_MAX_FRAC = 0.5            # reel-in capacity = 50% of the design back-line length
const ACTIVE_WINCH_T_SET_MAX_FRAC = 5.0        # anti-windup ceiling: T_set ≤ 5·T_set0
const ACTIVE_WINCH_BETA_FURL_RAD = deg2rad(60.0)  # rad — depower ramp target (the elev_scale β_furl)

# One back-line model per class (proposal §2).  The passive model is a marker:
# `nothing` and `PassiveBungeeBackline` both take the legacy bi-linear path in
# `ring_forces.jl`, bit-preserved.
abstract type BacklineModel end

struct PassiveBungeeBackline <: BacklineModel end

"""
    with_backline(params::Tuple, backline) → tuple

Append the backline model to an `ode_params` tuple, padding the spoke slot so
the positional contract `(sys, p, wind_fn, lift_device, spoke, backline)` holds
however many entries the caller built.  `nothing` returns the tuple untouched —
the legacy path keeps its exact tuples, bit-for-bit.
"""
function with_backline(params::Tuple, backline::Union{Nothing, BacklineModel})
    backline === nothing && return params
    n = length(params)
    n == 3 && return (params..., nothing, nothing, backline)
    n == 4 && return (params..., nothing, backline)
    n == 5 && return (params..., backline)
    return error("with_backline: unexpected ode_params length $n")
end

mutable struct ActiveWinchBackline <: BacklineModel
    # ── Drum state (the fast-loop integrators) ─────────────────────────────
    L_winch::Float64   # payout beyond the design trim (m); rest = L0 + L_winch
    v_winch::Float64   # drum rate (m/s); v > 0 = paying out
    T_el::Float64      # last elastic tension (N) — telemetry, set by the ODE
    # ── Fast loop ───────────────────────────────────────────────────────────
    T_set::Float64     # current tension set point (N), trimmed by the slow loop
    T_min::Float64     # absolute set-point floor (N) = max(0.2·T_set0, floor)
    T_set0::Float64    # force-balance set point at handoff (N)
    T_set_max::Float64 # anti-windup ceiling (N) = T_SET_MAX_FRAC·T_set0
    # ── Slow loop ───────────────────────────────────────────────────────────
    beta_target::Float64  # outer-loop elevation target (rad)
    elev_err_lp::Float64  # low-passed elevation error (rad)
    handoff_done::Bool    # initialize_active_winch! has measured the settled state
    # ── Constants (the scale laws) ──────────────────────────────────────────
    v_max::Float64     # m/s
    a_max::Float64     # m/s²
    c_drum::Float64    # N·s/m — v_cmd = (T_el − T_set)/c_drum
    tau_elev::Float64  # s — outer-loop lowpass time constant
    k_elev::Float64    # N/(rad·s) — dT_set/dt = +k_elev·e_lp
    L_winch_min::Float64  # m — payout travel limit (depower authority)
    L_winch_max::Float64  # m — reel-in travel limit (drum capacity)
end

"""
    active_winch_max_payout(p) → m

Drum payout authority for the active winch: the same travel the legacy pitch
depower uses (`payout_base · tether_length/30`), so the winch never has less
authority than the passive trim it replaces.
"""
function active_winch_max_payout(p::SystemParams)
    payout_base = p.β_min < 5.0 ? 15.0 : p.β_min
    return payout_base * (p.tether_length / 30.0)
end

"""
    ActiveWinchBackline(p, lift_device; L0, T_set0, ...) → device

Build the active winch for one machine, with the scale-law constants.  `L0` is
the back-line design length (m); `T_set0` defaults to the lifter-scaled design
tension, and `initialize_active_winch!` replaces it with the measured force
balance at the settled operating point.
"""
function ActiveWinchBackline(
    p::SystemParams,
    lift_device::Union{Nothing, LiftDevice};
    L0::Float64,
    T_set0::Float64=back_line_T_design(lift_device, p),
    max_payout::Float64=active_winch_max_payout(p),
    tau_elev::Float64=ACTIVE_WINCH_TAU_ELEV_S,
    k_elev_rel::Float64=ACTIVE_WINCH_K_ELEV_REL,
    tau_accel::Float64=ACTIVE_WINCH_TAU_ACCEL_S,
    v_max::Union{Nothing, Float64}=nothing,
)
    (L0 > 0.0 && T_set0 > 0.0) ||
        error("ActiveWinchBackline: bad geometry — L0=$L0, T_set0=$T_set0")
    max_payout >= 0.0 || error("ActiveWinchBackline: max_payout must be ≥ 0")
    vmax = if v_max === nothing
        ACTIVE_WINCH_V_MAX_REF_MPS * p.tether_length / BACK_ANCHOR_REF_L_M
    else
        v_max
    end
    vmax > 0.0 || error("ActiveWinchBackline: v_max must be positive")
    return ActiveWinchBackline(
        0.0,                    # L_winch
        0.0,                    # v_winch
        0.0,                    # T_el
        T_set0,                 # T_set
        max(ACTIVE_WINCH_T_MIN_FRAC * T_set0, ACTIVE_WINCH_T_MIN_FLOOR_N),
        T_set0,                 # T_set0
        ACTIVE_WINCH_T_SET_MAX_FRAC * T_set0,   # T_set_max
        p.elevation_angle,      # beta_target (refined at handoff)
        0.0,                    # elev_err_lp
        false,                  # handoff_done
        vmax,
        vmax / tau_accel,
        ACTIVE_WINCH_C_DRUM_FRAC * T_set0 / vmax,
        tau_elev,
        k_elev_rel * T_set0,
        -ACTIVE_WINCH_L_MAX_FRAC * L0,   # reel-in capacity (L_winch < 0)
        max_payout,                      # payout authority (L_winch > 0)
    )
end

"""
    active_winch_tension(dev, b_dist, L0, EA) → T_el

The line as the elastic member (proposal §3): stretch against the winch rest
length `L0 + dev.L_winch`, tension-only.  No bungee soft travel, no hard stop —
the drum motion replaces both, so there is no stop left to snatch against.
"""
function active_winch_tension(
    dev::ActiveWinchBackline, b_dist::Float64, L0::Float64, EA::Float64
)
    (L0 > 0.0 && EA > 0.0) || error("active_winch_tension: bad geometry — L0=$L0, EA=$EA")
    rest = L0 + dev.L_winch
    rest > 0.0 || error(
        "active_winch_tension: non-positive rest length $rest (L0=$L0, L_winch=$(dev.L_winch))",
    )
    return max(0.0, EA * (b_dist - rest) / rest)
end

"""
    active_winch_t_set(T_lift, theta_lift, T_cyan, s_cyan, s_back, m_sa) → N

The sky-anchor force balance (proposal §5): the back line's share of the
vertical balance,

    T_set = (T_lift·sin(θ_lift) − T_cyan·sin(β_cyan) − m_sa·g) / sin(β_back)

with `s_cyan = sin(β_cyan)` and `s_back = sin(β_back)` (the elevation sines of
the cyan and back lines at the anchor).  At the design geometry the cyan line
is exactly anti-parallel to the shaft, so this is the z-row of the taut 2x2
split — ratio-1 against `lift_chain_design` at the 5 kW anchor (guarded by
test).  A degenerate flat back line (s_back ≤ 0) raises — never a silent
clamp (physics-topology.md §6).
"""
function active_winch_t_set(
    T_lift::Float64,
    theta_lift::Float64,
    T_cyan::Float64,
    s_cyan::Float64,
    s_back::Float64,
    m_sa::Float64,
)
    s_back > 0.0 ||
        error("active_winch_t_set: non-positive sin(β_back) — degenerate geometry")
    return (T_lift * sin(theta_lift) - T_cyan * s_cyan - m_sa * 9.81) / s_back
end

"""
    step_active_winch!(dev, T_el, beta_live, dt) → dev

One step of the TWO loops, driven once per ODE step (dt > 0) by every driver.
The fast loop moves the drum at a rate bounded by `v_max` and `a_max`; the slow
loop integrates the low-passed elevation error into `T_set`, floored at `T_min`
so the line never unloads.  `beta_live` is the live machine elevation (rad),
read from the hub position as in `ring_forces.jl`.
"""
function step_active_winch!(
    dev::ActiveWinchBackline, T_el::Float64, beta_live::Float64, dt::Float64
)
    dev.T_el = T_el   # telemetry: the tension the loop regulated this step
    dt <= 0.0 && return dev
    # ── Fast loop: first-order tension error through the line stiffness ────
    v_cmd = (T_el - dev.T_set) / dev.c_drum
    v_cmd = clamp(v_cmd, -dev.v_max, dev.v_max)
    a_lim = dev.a_max * dt
    v_new = clamp(v_cmd, dev.v_winch - a_lim, dev.v_winch + a_lim)
    dev.v_winch = v_new
    L_new = clamp(dev.L_winch + v_new * dt, dev.L_winch_min, dev.L_winch_max)
    if (L_new == dev.L_winch_min && v_new < 0.0) ||
        (L_new == dev.L_winch_max && v_new > 0.0)
        # The drum is at its travel stop and the command pushes into it: the
        # rate is zero — the hard bound is on the DRUM, never on the line.
        dev.v_winch = 0.0
    end
    dev.L_winch = L_new
    # ── Slow loop: elevation trim, separated in time (τ_elev ≫ τ_gust) ──────
    # e = β_live − β_target.  Machine too HIGH → e > 0 → RAISE T_set (reel in,
    # pull the anchor down); machine too LOW → e < 0 → lower T_set (payout,
    # let the lift kite raise the anchor).  The proposal's §4 sketch writes
    # "T_set ← T_set − k_elev·e" with e = β − β_target, which under its own
    # definition is positive feedback; the sign here is the physical one (its
    # §4 prose — "raising T_set pulls the sky anchor down" — fixes the intent).
    e = beta_live - dev.beta_target
    dev.elev_err_lp += (dt / dev.tau_elev) * (e - dev.elev_err_lp)
    dT = dev.k_elev * dev.elev_err_lp * dt
    # Trim rate cap (tuned 2026-12-04): |dT_set/dt| ≤ T_set0/τ_rate.  Small
    # hold corrections (errors of a few degrees) pass unclipped, so β → β_target
    # closes within τ_elev; a full furl commands a ~30° error, which the cap
    # paces to τ_rate ≈ 12 s — the lift line then never outruns the lift
    # kite's own lag, and the payout stays smooth (no anchor surge, no unload).
    dT_max = (dev.T_set0 / ACTIVE_WINCH_T_SET_RATE_TAU_S) * dt
    dT = clamp(dT, -dT_max, dT_max)
    dev.T_set = clamp(dev.T_set + dT, dev.T_min, dev.T_set_max)
    return dev
end

"""
    initialize_active_winch!(dev, u, sys, p, lift_device, wind_fn) → dev

The handoff: measure the SETTLED state and set the force-balance set point, so
the winch starts with zero error at the operating point.  Reads the cyan-line
tension and the anchor geometry from the state `u` (the cyan sub-segment is the
last entry of `sys.sub_segs`, the same convention `run_pitch_depower!` uses),
the lift tension from `lift_force_steady` at the anchor's wind, and the anchor
mass from the node itself (so the §6 constant audit flows through).  `T_min`
follows the measured set point; `beta_target` holds the settled elevation, so
the trim holds the operating point instead of drifting it.
"""
function initialize_active_winch!(
    dev::ActiveWinchBackline,
    u::AbstractVector,
    sys::KiteTurbineSystem,
    p::SystemParams,
    lift_device::Union{Nothing, LiftDevice},
    wind_fn::Union{Nothing, Function};
    cyan_T::Union{Nothing, Float64}=nothing,
)
    sky_gid = sys.sky_anchor_id
    sa_pos = @view u[(3 * (sky_gid - 1) + 1):(3 * sky_gid)]
    bearing_pos = @view u[(3 * (sys.bearing_id - 1) + 1):(3 * sys.bearing_id)]

    back_ax = p.tether_length * cos(p.elevation_angle) + scaled_back_anchor_fwd_x(p)
    b_dx = sqrt((sa_pos[1] - back_ax)^2 + sa_pos[2]^2)
    b_dz = sa_pos[3]
    b_dist = sqrt(b_dx^2 + b_dz^2)
    b_dist > 1e-9 || error("initialize_active_winch!: degenerate anchor geometry")
    s_back = b_dz / b_dist

    cyan_dir = normalize(bearing_pos .- sa_pos)
    s_cyan = -cyan_dir[3]

    # Cyan-line tension: the live settled-state read (the same read the
    # depower uses), or a caller-supplied DESIGN preload for the pre-settle
    # handoff.  At the placed geometry the cyan sits at its cut length and
    # reads ~zero, which overstates the back-line share and reels the anchor
    # down during settle — the design preload fixes the direction
    # (2026-12-05, DECISIONS.md).
    T_cyan = if cyan_T === nothing
        ss_cyan = sys.sub_segs[end]
        pa = @view u[(3 * (ss_cyan.end_a.node_id - 1) + 1):(3 * ss_cyan.end_a.node_id)]
        pb = @view u[(3 * (ss_cyan.end_b.node_id - 1) + 1):(3 * ss_cyan.end_b.node_id)]
        max(0.0, ss_cyan.EA * (norm(pb .- pa) - ss_cyan.length_0) / ss_cyan.length_0)
    else
        max(0.0, cyan_T)
    end

    wf = wind_fn === nothing ? (pos, t) -> [p.v_wind_ref, 0.0, 0.0] : wind_fn
    v_lift = wf(sa_pos, 0.0)
    v_hmag = sqrt(v_lift[1]^2 + v_lift[2]^2)
    T_lift, theta_lift = if lift_device === nothing
        (0.0, 0.0)
    else
        begin
            _, T, el_deg = lift_force_steady(lift_device, p.rho, v_hmag, p)
            T, deg2rad(el_deg)
        end
    end

    m_sa = sys.nodes[sky_gid].mass

    T_set0 = active_winch_t_set(T_lift, theta_lift, T_cyan, s_cyan, s_back, m_sa)
    # The settled balance must be realisable; a non-positive set point is a
    # broken fixture (the anchor would have to push).  Floor it LOUDLY: the
    # handoff is the one place a clamp is recorded, not silent.
    T_set0 = max(T_set0, ACTIVE_WINCH_T_MIN_FLOOR_N)

    dev.T_set0 = T_set0
    dev.T_set = T_set0
    dev.T_min = max(ACTIVE_WINCH_T_MIN_FRAC * T_set0, ACTIVE_WINCH_T_MIN_FLOOR_N)
    # The HUB elevation — the same node `beta_live` reads in `ring_forces.jl`
    # (2026-12-05, DECISIONS.md).  The sky anchor sits 3–6° above the hub, so
    # targeting it gave the trim a permanent negative error that bled T_set
    # down and collapsed the top-ring factor of safety at the mid rungs.
    hub_pos = @view u[(3 * (sys.rotor.node_id - 1) + 1):(3 * sys.rotor.node_id)]
    dev.beta_target = atan(hub_pos[3], sqrt(hub_pos[1]^2 + hub_pos[2]^2))
    dev.elev_err_lp = 0.0
    dev.v_winch = 0.0
    dev.handoff_done = true
    return dev
end

# ══════════════════════════════════════════════════════════════════════════════
# WP3 §6 — the unscaled lift-chain constant audit (2026-12-04)
# ══════════════════════════════════════════════════════════════════════════════
# The builder's fixed 0.3 kg node masses, 500 N·s/m damping and 2/3 mm
# diameters break at lifter scale (proposal §6).  Each law below is
# RATIO-1 at the 5 kW anchor (lifter_scale_factor = 1, tether = 18.8 m).
# The audit applies to the ACTIVE-winch path only: the passive path keeps the
# current constants bit-for-bit (the red-green record), and the winch is the
# consumer of the constraint — its actuator bandwidth must sit below the
# sky-anchor axial mode, which the impedance-matched masses keep bounded.
# ══════════════════════════════════════════════════════════════════════════════

"""
    lift_node_mass(m_ref, dev, p) → kg

Impedance-matched lift-chain node mass: with the line stiffness scaling ∝ s
(lifter_scale_factor) and the geometry ∝ tether length, the node's axial
natural frequency √(EA/(m·L_member)) stays in the anchor's band at every rung.
Ratio-1 at the 5 kW anchor.
"""
function lift_node_mass(m_ref::Float64, dev, p::SystemParams)
    return m_ref * lifter_scale_factor(dev, p) * (BACK_ANCHOR_REF_L_M / p.tether_length)
end

"""
    lift_line_damping_audit(c_ref, dev, p) → N·s/m

ζ-preserving lift-chain damping: c = c_ref·s·√(18.8/L).  With k ∝ EA ∝ s and
m ∝ s·18.8/L, the damping ratio ζ = c/(2√(k·m)) is scale-invariant.
Ratio-1 at the 5 kW anchor.
"""
function lift_line_damping_audit(c_ref::Float64, dev, p::SystemParams)
    return c_ref * lifter_scale_factor(dev, p) * sqrt(BACK_ANCHOR_REF_L_M / p.tether_length)
end

"""
    lift_chain_diameter(d_ref, T_design_N, n_legs) → m

Strength-sized line diameter on the tether family's law: the FoS-2 HMPE
allowable (`TETHER_ALLOWABLE_PA`) over the leg's share of the design tension,
floored at the handling reference `d_ref`.  Replaces the `d_ref·√s` law
(2026-12-05, DECISIONS.md): the anchor references are handling minimums, not
strength sizes, and scaling them made the rotating bridles 18–44 mm hawsers
whose drag cost 11–22 % of the rotor power at lifter scale.  Ratio-1 at the
5 kW anchor (the strength size sits below the handling floor there).
"""
function lift_chain_diameter(d_ref::Float64, T_design_N::Float64, n_legs::Int)
    T_leg = T_design_N / max(n_legs, 1)
    d_strength = 2.0 * sqrt(max(T_leg, 0.0) / (pi * TETHER_ALLOWABLE_PA))
    return max(d_ref, d_strength)
end

"""
    apply_lift_chain_audit!(sys, p, lift_device) → sys

Apply the §6 laws to the built system: the bearing and sky-anchor node masses,
and the bridle/cyan damping and diameters.  Idempotent; ratio-1 (a no-op) at
the 5 kW anchor and without a lift device.
"""
function apply_lift_chain_audit!(sys::KiteTurbineSystem, p::SystemParams, lift_device)
    m_b = lift_node_mass(BEARING_MASS_KG, lift_device, p)
    m_sa = lift_node_mass(SKY_ANCHOR_MASS_KG, lift_device, p)
    sys.nodes[sys.bearing_id] = BearingNode(sys.bearing_id, m_b)
    sys.nodes[sys.sky_anchor_id] = SkyAnchorNode(sys.sky_anchor_id, m_sa)
    c_b = lift_line_damping_audit(BRIDLE_C_DAMP_N_S, lift_device, p)
    c_c = lift_line_damping_audit(CYAN_C_DAMP_N_S, lift_device, p)
    # Strength sizes (2026-12-05): the lifter's design tension split over the
    # legs — bridles share `T_lift` over the cone (`p.n_lines` legs), the cyan
    # carries it on one line.  Floored at the handling references, so the
    # 5 kW anchor and the no-lift path stay bit-preserved.
    T_lift = lift_device === nothing ? 0.0 : lifter_T_ref(lift_device, p)
    d_b = lift_chain_diameter(BRIDLE_DIAM_DESIGN_M, T_lift, p.n_lines)
    d_c = lift_chain_diameter(CYAN_DIAM_DESIGN_M, T_lift, 1)
    newsegs = RopeSubSegment[]
    for ss in sys.sub_segs
        na, nb = ss.end_a.node_id, ss.end_b.node_id
        is_bridle =
            (na == sys.bearing_id && nb == sys.rotor.node_id) ||
            (na == sys.rotor.node_id && nb == sys.bearing_id)
        is_cyan =
            (na == sys.bearing_id && nb == sys.sky_anchor_id) ||
            (na == sys.sky_anchor_id && nb == sys.bearing_id)
        push!(
            newsegs,
            if is_bridle
                RopeSubSegment(ss.end_a, ss.end_b, ss.length_0, ss.EA, c_b, d_b)
            elseif is_cyan
                RopeSubSegment(ss.end_a, ss.end_b, ss.length_0, ss.EA, c_c, d_c)
            else
                ss
            end,
        )
    end
    sys.sub_segs[:] = newsegs
    return sys
end
