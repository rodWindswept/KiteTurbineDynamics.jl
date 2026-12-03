# src/sim_frame.jl
# Frame-snapshot data layer — computed observables from raw ODE state vectors.
# Consumers (dashboard, CSV export, reports, live monitoring) read SimFrame
# instead of extracting metrics from raw u vectors.
#
# This gives Locality: tension/FoS/sag computation lives here, not duplicated
# across consumers.  And Leverage: adding a new metric (e.g. tether drag power)
# adds it to SimFrame once and every consumer picks it up.

using LinearAlgebra

# ══════════════════════════════════════════════════════════════════════════════
# SimFrame — one snapshot of computed observables at a single timestep.
# ══════════════════════════════════════════════════════════════════════════════

"""
    SimFrame

Snapshot of all dashboard-relevant metrics at one ODE timestep.
Produced by `capture_frame()`; consumed by the dashboard, CSV export,
and report generation.

All fields are concrete (no references to `sys`, `p`, or `u` needed to
interpret them) so a `SimFrame` is self-contained and serialisable.
"""
struct SimFrame
    t::Float64      # simulation time (s)

    # ── Hub (rotor) state ─────────────────────────────────────────────────
    omega_hub::Float64      # hub angular velocity (rad/s)
    omega_gnd::Float64      # PTO (ground ring) angular velocity (rad/s)
    P_kw::Float64      # electrical output power (kW)
    pct_rated::Float64      # % of rated power
    hub_x::Float64      # hub centre position (m)
    hub_y::Float64
    hub_z::Float64
    hub_z_delta::Float64      # altitude change from run-start reference (m)
    V_hub::Float64      # wind speed at hub altitude (m/s)
    tsr::Float64      # tip-speed ratio λ = ω_hub·R / V_hub

    # ── Torsional state ───────────────────────────────────────────────────
    delta_alpha_deg::Float64      # total TRPT twist (degrees), principal-value sum
    delta_omega::Float64      # hub − PTO angular velocity difference (rad/s)
    tau_aero::Float64      # aerodynamic driving torque (N·m)
    tau_gen::Float64      # generator MPPT braking torque (N·m)

    # ── Structural ────────────────────────────────────────────────────────
    T_max::Float64      # max tether tension across all lines (N)
    fos_tether::Float64      # FoS = SWL / T_max  (∞ if T_max=0)
    ring_max_util::Float64      # max ring utilisation (0–1, fraction of P_crit)
    fos_ring::Float64      # ring buckling FoS = 1 / max_util
    n_slack::Int          # number of tether lines with T < 5 N
    max_sag_mm::Float64      # max rope sag below straight chord (mm)
    sag_seg::Int          # segment index of max sag (1-based)

    # ── Per-ring utilisation (for ring-colour rendering) ──────────────────
    ring_utils::Vector{Float64}           # worst-beam util per ring (HUD/peaks/warnings)
    ring_beam_utils::Vector{Vector{Float64}}   # [ring_idx][beam_idx] — for per-beam 3D colour

    # ── Lift device ───────────────────────────────────────────────────────
    T_lift::Float64      # lift line tension at hub (N; 0 if no device)
    lift_elev_deg::Float64      # lift line elevation angle (degrees)
    lift_margin::Float64      # T_lift / lift_required (>1 = sufficient lift)
    lift_type::Symbol       # :none, :single, :stacked, :rotary

    # ── Warning flags ─────────────────────────────────────────────────────
    torsional_overtwist::Bool       # |Δα| > 270°
    buckling_risk::Bool       # ring_max_util > 0.8
    line_slack::Bool       # n_slack > 0
    brake_engaged::Bool       # is the mechanical brake latched?
end

# ══════════════════════════════════════════════════════════════════════════════
# SimPeaks — run-wide maxima / aggregates.
# ══════════════════════════════════════════════════════════════════════════════

"""
    SimPeaks

Run-wide peak values and aggregate statistics across a sequence of SimFrames.
Produced by `capture_peaks()`.
"""
struct SimPeaks
    T_peak::Float64   # max tether tension (N)
    omega_peak::Float64   # max hub angular velocity (rad/s)
    P_peak::Float64   # max electrical power (kW)
    V_peak::Float64   # max wind speed at hub (m/s)
    slack_events::Int       # number of frames with any slack line
    n_frames::Int       # total frame count
end

# ══════════════════════════════════════════════════════════════════════════════
# capture_frame — extract one SimFrame from raw ODE state.
# ══════════════════════════════════════════════════════════════════════════════

"""
    capture_frame(u, sys, p, t, wind_fn, lift_device=nothing; hub_z0=nothing, brake_engaged::Bool=sys.brake_engaged[])
        → SimFrame

Extract all dashboard-relevant metrics from one ODE state vector `u`.
Stateless, using unified get_generator_torque and get_max_rope_tension helpers.
"""
function capture_frame(
    u::AbstractVector,
    sys::KiteTurbineSystem,
    p::SystemParams,
    t::Float64,
    wind_fn::Function,
    lift_device::Union{Nothing, LiftDevice}=nothing;
    hub_z0::Union{Nothing, Float64}=nothing,
    brake_engaged::Bool=sys.brake_engaged[],
)
    N = sys.n_total
    Nr = sys.n_ring
    n_seg = Nr - 1

    # ── State extraction ──────────────────────────────────────────────────
    omega_hub = u[6N + Nr + Nr]
    omega_gnd = u[6N + Nr + 1]

    hub_gid = sys.rotor.node_id
    hub_ctr = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    hub_x, hub_y, hub_z = hub_ctr[1], hub_ctr[2], hub_ctr[3]
    z_hub = max(hub_z, 1.0)

    # Hub altitude reference — default to current if none provided
    z0 = hub_z0 === nothing ? hub_z : hub_z0
    hub_z_delta = hub_z - z0

    # Call stateless helper for generator torque:
    tau_gen, _ = get_generator_torque(u, sys, p, t, wind_fn; brake_engaged=brake_engaged)

    P_kw = tau_gen * omega_gnd / 1000.0   # signed (2026-08-20): reversed ring reads negative
    pct_rated = p.p_rated_w > 0 ? P_kw * 1000.0 / p.p_rated_w * 100.0 : 0.0

    # Wind at hub
    v_vec_hub = wind_fn(hub_ctr, t)
    V_hub = max(sqrt(v_vec_hub[1]^2 + v_vec_hub[2]^2), 0.1)

    # TSR
    tsr = V_hub > 0.1 ? abs(omega_hub) * sys.rotor.radius / V_hub : 0.0

    # ── Torsional state ───────────────────────────────────────────────────
    alpha_vec = @view u[(6N + 1):(6N + Nr)]
    Δα_deg = rad2deg(sum(i -> mod(alpha_vec[i + 1] - alpha_vec[i] + π, 2π) - π, 1:(Nr - 1)))

    Δω = omega_hub - omega_gnd

    # Torque balance (matches ring_forces.jl physics; swept ANNULUS 2026-08-20)
    lambda_t = abs(omega_hub) * sys.rotor.radius / max(V_hub, 0.1)
    P_aero =
        0.5 *
        p.rho *
        V_hub^3 *
        π *
        (sys.rotor.radius^2 - sys.rotor.blade_hub_radius^2) *
        BEM.cp_ode(p.n_lines, lambda_t) *
        cos(p.elevation_angle)^2.65 *
        cosd(sys.rotor.bank_angle_deg)^2.65   # bank derate, measured 2026-10-01
    tau_aero = P_aero / max(abs(omega_hub), 0.5)

    # ── Structural ────────────────────────────────────────────────────────
    # Call stateless helper for true tether tension:
    T_max, n_slack = get_max_rope_tension(u, sys, p)
    fos_tether = T_max > 0.0 ? tether_swl(p.tether_diameter) / T_max : Inf

    # Ring buckling safety — ground ring (index 1) excluded: it is ground-supported
    # and can be arbitrarily strong (doesn't count against airborne mass).
    rea_results = ring_element_analysis(u, collect(alpha_vec), sys, p, t, wind_fn)
    ring_beam_utils = [
        if any(isnan, [b.utilisation for b in ref.beams])
            zeros(length(ref.beams))
        else
            [b.utilisation for b in ref.beams]
        end for ref in rea_results
    ]
    ring_utils = [isnan(ref.max_util) ? 0.0 : ref.max_util for ref in rea_results]
    max_util = isempty(ring_utils) ? 0.0 : maximum(ring_utils)
    fos_ring = max_util > 0.0 ? 1.0 / max_util : Inf

    # Tilted basis for rope sag attachment points
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    perp1, perp2 = _tilted_ring_basis(u, sys, hub_gid, hub_ri)

    # Rope sag
    max_sag_mm = 0.0
    sag_seg = 1
    for s in 1:n_seg
        gid_a2 = sys.ring_ids[s]
        gid_b2 = sys.ring_ids[s + 1]
        na2 = sys.nodes[gid_a2]::RingNode
        nb2 = sys.nodes[gid_b2]::RingNode
        ctr_a2 = u[(3 * (gid_a2 - 1) + 1):(3 * gid_a2)]
        ctr_b2 = u[(3 * (gid_b2 - 1) + 1):(3 * gid_b2)]
        pa_sag = attachment_point(
            ctr_a2, na2.radius, u[6N + na2.ring_idx], 1, p.n_lines, perp1, perp2
        )
        pb_sag = attachment_point(
            ctr_b2, nb2.radius, u[6N + nb2.ring_idx], 1, p.n_lines, perp1, perp2
        )
        stride_s = 1 + p.n_lines * ROPE_NODES_PER_LINE
        gid_mid = (s-1)*stride_s + 2 + (cld(ROPE_NODES_PER_LINE, 2) - 1)  # middle rope node, line 1
        pm = u[(3 * (gid_mid - 1) + 1):(3 * gid_mid)]
        AB = pb_sag .- pa_sag
        len2 = dot(AB, AB)
        if len2 > 1e-18
            foot = pa_sag .+ (dot(pm .- pa_sag, AB) / len2) .* AB
            sag = norm(pm .- foot) * 1000.0
            if sag > max_sag_mm
                max_sag_mm = sag
                sag_seg = s
            end
        end
    end

    # ── Lift device ───────────────────────────────────────────────────────
    T_lift_val = 0.0
    elev_lift_val = 0.0
    lift_margin_v = 0.0
    lift_type_sym = :none
    if lift_device !== nothing
        _, T_lift_val, elev_lift_val = lift_force_steady(lift_device, p.rho, V_hub)
        if lift_device isa RotaryLifterParams
            lift_type_sym = :rotary
            # `sys` is in scope here — use the design's real airborne mass rather
            # than the fixed v5 reference budget, so lift_margin means something
            # for designs other than the reference.  See autogyro_lift_required.
            lift_req, _ = autogyro_lift_required(p, sys)
            lift_margin_v = T_lift_val / max(lift_req, 1.0)
        elseif lift_device isa SingleKiteParams
            lift_type_sym = :single
            lift_req, _ = autogyro_lift_required(p, sys)
            lift_margin_v = T_lift_val / max(lift_req, 1.0)
        elseif lift_device isa StackedKitesParams
            lift_type_sym = :stacked
            lift_req, _ = autogyro_lift_required(p, sys)
            lift_margin_v = T_lift_val / max(lift_req, 1.0)
        elseif lift_device isa StackedLifterParams
            lift_type_sym = :stacked
            # StackedLifterParams stores the design-point margin and airborne mass
            # in its own fields; the tension T_lift_val is from lift_force_steady
            # above (scaled by (v/v_ref)²), so the margin at current conditions is
            # T_current / (m_airborne_ref · g / sin(elev)).
            F_req = lift_device.m_airborne_ref * 9.81 / sind(lift_device.elevation_deg)
            lift_margin_v = T_lift_val / max(F_req, 1.0)
        end
    end

    # ── Warnings ──────────────────────────────────────────────────────────
    torsional_overtwist = abs(Δα_deg) > 270.0
    buckling_risk = max_util > 0.8
    line_slack_flag = n_slack > 0

    return SimFrame(
        t,
        omega_hub,
        omega_gnd,
        P_kw,
        pct_rated,
        hub_x,
        hub_y,
        hub_z,
        hub_z_delta,
        V_hub,
        tsr,
        Δα_deg,
        Δω,
        tau_aero,
        tau_gen,
        T_max,
        fos_tether,
        max_util,
        fos_ring,
        n_slack,
        max_sag_mm,
        sag_seg,
        ring_utils,
        ring_beam_utils,
        T_lift_val,
        elev_lift_val,
        lift_margin_v,
        lift_type_sym,
        torsional_overtwist,
        buckling_risk,
        line_slack_flag,
        sys.brake_engaged[],
    )
end

# ══════════════════════════════════════════════════════════════════════════════
# capture_peaks — run-wide aggregates across a sequence of SimFrames.
# ══════════════════════════════════════════════════════════════════════════════

"""
    capture_peaks(frames::Vector{SimFrame}) → SimPeaks

Compute run-wide peak values from a sequence of SimFrames.
"""
function capture_peaks(frames::Vector{SimFrame})
    T_peak = 0.0
    omega_peak = 0.0
    P_peak = 0.0
    V_peak = 0.0
    slack_events = 0

    for sf in frames
        T_peak = max(T_peak, sf.T_max)
        omega_peak = max(omega_peak, abs(sf.omega_hub))
        P_peak = max(P_peak, sf.P_kw)
        V_peak = max(V_peak, sf.V_hub)
        sf.line_slack && (slack_events += 1)
    end

    return SimPeaks(T_peak, omega_peak, P_peak, V_peak, slack_events, length(frames))
end

# ══════════════════════════════════════════════════════════════════════════════
# ExtendedSimFrame — per-ring and per-rotor detail for dashboard panels
# ══════════════════════════════════════════════════════════════════════════════

"""
    ExtendedSimFrame

Wraps a standard SimFrame with additional per-element detail for
dashboard panels that need per-ring and per-rotor visualization.
The base SimFrame contains aggregated maxima; this adds the arrays.
"""
struct ExtendedSimFrame
    base::SimFrame

    # ── Per-ring structural (n_rings elements) ─────────────────────
    ring_fos::Vector{Float64}
    ring_Ncomp::Vector{Float64}
    ring_Pcrit::Vector{Float64}
    ring_util_axial::Vector{Float64}   # max(N/N_crit) on worst beam, per ring
    ring_util_bending::Vector{Float64}  # max(√(M²)/M_el) on worst beam, per ring

    # ── Per-segment twist (n_rings-1 elements) ─────────────────────
    segment_twist_deg::Vector{Float64}

    # ── Per-segment tension (n_rings-1 elements) ───────────────────
    segment_tension::Vector{Float64}

    # ── Per-segment transmitted torque (n_rings-1 elements) ────────
    # Rope constitutive torque carried through each segment (N·m).
    segment_torque::Vector{Float64}

    # ── Per-rotor power (n_rotors elements, hub first) ─────────────
    rotor_labels::Vector{String}
    rotor_aero_power::Vector{Float64}
    rotor_ground_power::Vector{Float64}
    rotor_omega::Vector{Float64}
end

"""
    capture_extended(u, sys, p, t, wind_fn, lift_device=nothing; kwargs...)

Returns an ExtendedSimFrame with per-ring and per-rotor detail.
Calls the existing `capture_frame()` internally for the base SimFrame,
then augments with per-element arrays from `ring_element_analysis()`
and `expansion_rotor_forces()`.
"""
function capture_extended(
    u::AbstractVector,
    sys::KiteTurbineSystem,
    p::SystemParams,
    t::Float64,
    wind_fn::Function,
    lift_device::Union{Nothing, LiftDevice}=nothing;
    hub_z0::Union{Nothing, Float64}=nothing,
    brake_engaged::Bool=sys.brake_engaged[],
)
    base = capture_frame(
        u, sys, p, t, wind_fn, lift_device; hub_z0=hub_z0, brake_engaged=brake_engaged
    )

    N = sys.n_total
    Nr = sys.n_ring
    n_seg = Nr - 1
    alpha_vec = @view u[(6N + 1):(6N + Nr)]
    omega_gnd = abs(u[6N + Nr + 1])
    hub_gid = sys.rotor.node_id
    hub_ctr = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx

    # ── Per-ring structural ────────────────────────────────────────
    rea = ring_element_analysis(u, collect(alpha_vec), sys, p, t, wind_fn)
    ring_fos = Float64[]
    ring_Ncomp = Float64[]
    ring_Pcrit = Float64[]
    ring_util_axial = Float64[]  # N/N_crit from worst-utilisation beam, per ring
    ring_util_bending = Float64[] # √(M_ip²+M_oop²)/M_el from same beam, per ring
    for ref in rea
        wN = maximum(b.N for b in ref.beams; init=0.0)
        wNc = maximum(b.N_crit for b in ref.beams; init=1.0)
        # Pull axial and bending shares from the beam that produced max_util,
        # not independent maxima.  This guarantees wA + wB = max_util so the
        # identity util_a + util_b = 1/FoS_min holds at every sample (A1 fix).
        if !isempty(ref.beams)
            worst = ref.beams[1]
            for b in ref.beams
                if b.utilisation >= worst.utilisation
                    worst = b
                end
            end
            wA = max(worst.N, 0.0) / max(worst.N_crit, 1e-9)
            wB = sqrt(worst.M_ip^2 + worst.M_oop^2) / max(worst.M_el, 1e-9)
        else
            wA = 0.0
            wB = 0.0
        end
        push!(
            ring_fos, (isnan(ref.max_util) || ref.max_util <= 0) ? Inf : 1.0 / ref.max_util
        )
        push!(ring_Ncomp, wN)
        push!(ring_Pcrit, wNc)
        push!(ring_util_axial, wA)
        push!(ring_util_bending, wB)
    end

    # ── Per-segment twist ──────────────────────────────────────────
    segment_twist = [rad2deg(mod(alpha_vec[i + 1]-alpha_vec[i]+π, 2π)-π) for i in 1:n_seg]

    # ── Per-segment tension ────────────────────────────────────────
    perp1, perp2 = _tilted_ring_basis(u, sys, hub_gid, hub_ri)
    segment_tension = Float64[]
    for s in 1:n_seg
        seg_sum = sum(get_segment_tension(u, sys, p, s, j) for j in 1:p.n_lines)
        push!(segment_tension, seg_sum / p.n_lines)
    end

    # ── Per-segment transmitted torque ─────────────────────────────
    # Real transmitted torque through each rope segment, from the TRPT torsional
    # constitutive law documented in ring_forces.jl (§torsional stiffness /
    # Tulloch curve):
    #     τ_s = n_lines · T_s · r_a · r_b · sin(Δα_s) / chord_s,
    #     chord_s = √(L_ax² + r_a² + r_b² − 2·r_a·r_b·cos Δα_s)
    # evaluated on the ACTUAL per-segment line tension and inter-ring twist from
    # THIS frame. Telemetry-only: does not feed back into the solver.
    #
    # FIXED 2026-09-13.  The previous version used a UNIFORM
    # `L_seg = tether_length/n_seg` (2.35 m), the MEAN radius squared and an
    # equal-radius chord.  The seed's ring spacing is strongly non-uniform (real
    # axial gaps 0.93 m to 4.79 m) and r_a != r_b (it is a cone), so it reported
    # 180…660 N·m across segments that all carry a uniform 377.6 N·m — a factor
    # 2.6 error, and it under-reported the twist margin by the same class of
    # mistake.  See scratch/reconcile_realisability.jl.
    sd_tq = hub_ctr ./ max(norm(hub_ctr), 1e-9)
    segment_torque = Float64[]
    for s in 1:n_seg
        ga, gb = sys.ring_ids[s], sys.ring_ids[s + 1]
        na_r = sys.nodes[ga]::RingNode
        nb_r = sys.nodes[gb]::RingNode
        r_a = isempty(sys.expansion_rotors) ? na_r.radius : sys.effective_radii[s]
        r_b = isempty(sys.expansion_rotors) ? nb_r.radius : sys.effective_radii[s + 1]
        ca = u[(3 * (ga - 1) + 1):(3 * ga)]
        cb = u[(3 * (gb - 1) + 1):(3 * gb)]
        L_ax = dot(cb .- ca, sd_tq)
        dα = deg2rad(segment_twist[s])
        chord = sqrt(max(L_ax^2 + r_a^2 + r_b^2 - 2 * r_a * r_b * cos(dα), 1e-12))
        τ_s = p.n_lines * segment_tension[s] * r_a * r_b * sin(abs(dα)) / chord
        push!(segment_torque, τ_s)
    end

    # ── Per-rotor power ────────────────────────────────────────────
    v_vec = wind_fn(hub_ctr, t)
    V_hub = max(sqrt(v_vec[1]^2 + v_vec[2]^2), 0.1)
    elev_deg = rad2deg(p.elevation_angle)

    rl, ra, rg, ro = String[], Float64[], Float64[], Float64[]
    lambda = clamp(abs(base.omega_hub) * sys.rotor.radius / V_hub, 0.0, 12.0)
    cp = BEM.cp_ode(p.n_lines, lambda)
    Pa =
        0.5 *
        p.rho *
        V_hub^3 *
        π *
        (sys.rotor.radius^2 - sys.rotor.blade_hub_radius^2) *
        cp *
        cos(p.elevation_angle)^2.65 *
        cosd(sys.rotor.bank_angle_deg)^2.65
    # Hub "ground" power = the hub rotor's OWN contribution referred to the ground
    # shaft (tau_aero · omega_gnd), NOT base.P_kw. base.P_kw is the TOTAL generator
    # electrical output (it also reacts the expansion-rotor torques); using it here
    # made the hub dial show >100% "efficiency". With this per-rotor definition the
    # hub + expansion dials approximately SUM to base.P_kw (the GEN ELEC kW KPI).
    push!(rl, "Hub")
    push!(ra, Pa/1000)
    push!(rg, max(0.0, abs(base.tau_aero * base.omega_gnd) / 1000))
    push!(ro, abs(base.omega_hub))

    if !isempty(sys.expansion_rotors)
        for er in sys.expansion_rotors
            ri = er.ring_idx
            ri < 1 || ri > Nr && continue
            rgid = sys.ring_ids[ri]
            rpos = u[(3 * (rgid - 1) + 1):(3 * rgid)]
            rω = abs(u[6N + Nr + ri])
            rnom = (sys.nodes[rgid]::RingNode).radius
            vw = wind_fn(rpos, t)
            vm = max(sqrt(vw[1]^2+vw[2]^2), 0.1)
            T_est = if ri > 1
                sum(get_segment_tension(u, sys, p, ri-1, j) for j in 1:p.n_lines)/p.n_lines
            else
                100.0
            end
            T_est = max(T_est, 100.0)
            try
                _, _, tn, _, _ = expansion_rotor_forces(
                    er, p.rho, vm, rω, elev_deg, rnom, T_est, p.n_lines
                )
                push!(ra, tn*rω/1000)
                push!(rg, max(0.0, tn*omega_gnd/1000))
            catch e
                @warn "capture_extended: expansion_rotor_forces failed for R$(ri)" exception=(
                    e, catch_backtrace()
                )
                push!(ra, NaN)
                push!(rg, NaN)
            end
            push!(rl, "R$(ri)")
            push!(ro, rω)
        end
    end

    return ExtendedSimFrame(
        base,
        ring_fos,
        ring_Ncomp,
        ring_Pcrit,
        ring_util_axial,
        ring_util_bending,
        segment_twist,
        segment_tension,
        segment_torque,
        rl,
        ra,
        rg,
        ro,
    )
end
