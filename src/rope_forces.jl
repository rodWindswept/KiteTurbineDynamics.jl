using LinearAlgebra

# ══════════════════════════════════════════════════════════════════════════════
# Ring-attachment physics (2026-09-22)
# ══════════════════════════════════════════════════════════════════════════════
# THE ONE-PLANE RULING (Rod, 2026-09-22).  A rigid ring has ONE plane, so every
# attachment on a ring must use the same basis.  The previous code forced a
# bridle's ring end onto the fixed SHAFT plane while the ring's TRPT lines used the
# synthetic tilted ring plane, giving the hub two circles out of plane by up to the
# 30 deg clamp.  That exception is PERMANENTLY RETIRED: the basis selection below
# no longer inspects `is_bridle` at all.  Do not reintroduce a per-family basis.
#
# Why it mattered, measured on island 1 (`scratch/probe_axial_gap_compare.jl`):
# joining the planes raised the bridle cone's mean load from 3.87 N to 1382 N and
# its minimum from 0 to 74 N, halved the axial-gap compression, and made island 3
# perfectly steady over 120 s (hub and bearing p2p 0.0000 m, a steady 158.9 N cone
# with zero slack).  It also removed a reader/force-path disagreement:
# `get_max_rope_tension` always used the tilted basis for ring ends.
#
# The remaining fields exist for the ongoing expansion-rotor isolation on island 1.
# They all default to the canonical physics, so a run that sets nothing is the
# shipped model.
#
#   tilt_enabled        = true   use the synthetic tilt for ring attachments
#                                (false routes every ring through the shaft basis)
#   tilt_scope          = :all   the tilt applies to EVERY ring in the column
#                                (:hub applies it to the hub ring only, which is
#                                what `dynamics.jl` originally intended)
#   bridle_axial_torque = true   apply the bridle's axial moment to the ring
#                                (false isolates the off-axis bridle wrap torque)
#   expansion_aero      = true   apply the expansion rotors' F_axial and tau_net
#                                (false is PROBE A: ring mass, J_rotor and geometry
#                                are untouched, so only the aero load is removed)
#   expansion_aero_off  = Int[]  ring indices whose expansion aero is zeroed
#                                (PROBE B: rotor-by-rotor isolation)
@kwdef mutable struct RingAttachmentPhysics
    tilt_enabled::Bool = true
    tilt_scope::Symbol = :all
    bridle_axial_torque::Bool = true
    expansion_aero::Bool = true
    expansion_aero_off::Vector{Int} = Int[]
end
const RING_ATTACHMENT = Ref{RingAttachmentPhysics}(RingAttachmentPhysics())
set_ring_attachment!(b::RingAttachmentPhysics) = (RING_ATTACHMENT[]=b; b)
ring_attachment() = RING_ATTACHMENT[]

"True when the synthetic tilt basis applies to ring `ri` under the current scope."
function tilt_applies(ri::Int, hub_ri::Int)
    RING_ATTACHMENT[].tilt_scope === :all && return true
    return ri == hub_ri
end

"True when the expansion rotor on ring `ri` should apply F_axial and tau_net."
function expansion_aero_on(ri::Int)
    RING_ATTACHMENT[].expansion_aero || return false
    return !(ri in RING_ATTACHMENT[].expansion_aero_off)
end

reset_ring_attachment!() = (RING_ATTACHMENT[]=RingAttachmentPhysics(); RING_ATTACHMENT[])

# ══════════════════════════════════════════════════════════════════════════════
# TRPT-segment classification (2026-08-14): a sub-seg belongs to TRPT segment
# s (rings s ↔ s+1) when BOTH endpoint gids lie in [ring_ids[s], ring_ids[s+1]].
# TRPT lines are ring→rope-node→…→ring chains; "both ends are rings" is never
# true for them. 0 = not a TRPT chain sub-seg (bridle, cyan, lift).
# ══════════════════════════════════════════════════════════════════════════════
function trpt_seg_map(sub_segs, ring_ids)::Vector{Int}
    map = zeros(Int, length(sub_segs))
    n_seg = length(ring_ids) - 1
    for (si, ss) in enumerate(sub_segs)
        ga = ss.end_a.node_id
        gb = ss.end_b.node_id
        for s in 1:n_seg
            lo = ring_ids[s]
            hi = ring_ids[s + 1]
            if lo <= ga <= hi && lo <= gb <= hi
                map[si] = s
                break
            end
        end
    end
    return map
end

# Rope break strain (2026-08-14, Rod): Dyneema SK99 ultimate strain ≈ 3.5%.
# A sub-segment strained past this BREAKS: zero tension thereafter, and the
# evaluation is disqualified at the break instant (option B — no wreckage
# physics, no post-break simulation).
const ROPE_BREAK_STRAIN = 0.035

"""
    get_subsegment_tension(ss::RopeSubSegment, diff_pos, current_len, dir, va, vb; rel_buf=nothing) -> tension::Float64

Compute the physical spring-damper tension in a single rope sub-segment.
Accepts pre-computed geometry from the caller to avoid duplicate allocations.
When `rel_buf` (3-vector) is provided, uses it as scratch to avoid allocating `rel_vel`.

Break semantics (2026-08-14): pass `idx` (the sub-seg's index in
`sys.sub_segs`) and `broken::BitVector` — a broken sub-seg returns 0.0.
Break DETECTION is done at line level in `compute_rope_forces!` (full
ring-to-ring path strain vs ROPE_BREAK_STRAIN), not per numerical sub-seg —
mid-node placement artifacts must not trip the criterion.
"""
function get_subsegment_tension(
    ss::RopeSubSegment,
    diff_pos,
    current_len,
    dir,
    va,
    vb;
    rel_buf=nothing,
    idx::Int=0,
    broken=nothing,
)
    if broken !== nothing && idx > 0 && broken[idx]
        return 0.0
    end
    if rel_buf !== nothing
        @inbounds for k in 1:3
            rel_buf[k] = vb[k] - va[k]
        end
        vel_proj = rel_buf[1]*dir[1] + rel_buf[2]*dir[2] + rel_buf[3]*dir[3]
    else
        rel_vel = vb .- va
        vel_proj = dot(rel_vel, dir)
    end
    return max(
        0.0, ss.EA * (current_len - ss.length_0) / ss.length_0 + ss.c_damp * vel_proj
    )
end

"""
    get_max_rope_tension(u::AbstractVector, sys::KiteTurbineSystem, p::SystemParams) -> (T_max::Float64, n_slack::Int)

Calculate the maximum tether tension and the number of slack lines across the TRPT shaft tethers.
Pure function of `u` (positions and velocities live in the state vector).
"""
function get_max_rope_tension(u::AbstractVector, sys::KiteTurbineSystem, p::SystemParams)
    N = sys.n_total
    Nr = sys.n_ring

    # Dynamic shaft direction
    hub_gid = sys.rotor.node_id
    hub_pos_r = @view u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    hub_rmag = norm(hub_pos_r)
    shaft_dir = if hub_rmag > 0.1
        hub_pos_r ./ hub_rmag
    else
        [cos(p.elevation_angle), 0.0, sin(p.elevation_angle)]
    end
    perp1_shaft, perp2_shaft = shaft_perp_basis(shaft_dir)

    # Tilted basis
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    pp1_tilt, pp2_tilt = _tilted_ring_basis(u, sys, hub_gid, hub_ri)

    alpha = @view u[(6N + 1):(6N + Nr)]

    function get_pos(se::SubSegmentEnd)
        if se.is_ring
            node = sys.nodes[se.node_id]::RingNode
            ri = node.ring_idx
            R = isempty(sys.expansion_rotors) ? node.radius : sys.effective_radii[ri]
            α = alpha[ri]
            ctr = @view u[(3 * (se.node_id - 1) + 1):(3 * se.node_id)]
            return attachment_point(ctr, R, α, se.line_idx, p.n_lines, pp1_tilt, pp2_tilt)
        else
            return @view u[(3 * (se.node_id - 1) + 1):(3 * se.node_id)]
        end
    end

    T_max = 0.0
    n_slack = 0

    n_tether_segs = 4 * p.n_lines * (sys.n_ring - 1)

    for idx in 1:n_tether_segs
        ss = sys.sub_segs[idx]
        pa = get_pos(ss.end_a)
        pb = get_pos(ss.end_b)
        va = @view u[(3 * N + 3 * (ss.end_a.node_id - 1) + 1):(3 * N + 3 * ss.end_a.node_id)]
        vb = @view u[(3 * N + 3 * (ss.end_b.node_id - 1) + 1):(3 * N + 3 * ss.end_b.node_id)]

        diff_pos = pb .- pa
        current_len = norm(diff_pos)
        current_len < 1e-9 && continue
        dir = diff_pos ./ current_len
        T = get_subsegment_tension(ss, diff_pos, current_len, dir, va, vb)
        T_max = max(T_max, T)
        T < 5.0 && (n_slack += 1)
    end

    return T_max, n_slack
end

"""
    get_segment_tension(u::AbstractVector, sys::KiteTurbineSystem, p::SystemParams, s::Int, j::Int; sub_idx::Int=2) -> Float64

Compute the physical tension of segment `s`, line `j` (specifically at subsegment `sub_idx` in 1..4).
Pure function of `u` (positions and velocities live in the state vector).
"""
function get_segment_tension(
    u::AbstractVector,
    sys::KiteTurbineSystem,
    p::SystemParams,
    s::Int,
    j::Int;
    sub_idx::Int=cld(ROPE_SUBSEGS, 2),
)
    N = sys.n_total
    Nr = sys.n_ring

    # Dynamic shaft direction
    hub_gid = sys.rotor.node_id
    hub_pos_r = @view u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    hub_rmag = norm(hub_pos_r)
    shaft_dir = if hub_rmag > 0.1
        hub_pos_r ./ hub_rmag
    else
        [cos(p.elevation_angle), 0.0, sin(p.elevation_angle)]
    end
    perp1_shaft, perp2_shaft = shaft_perp_basis(shaft_dir)

    # Tilted basis
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    pp1_tilt, pp2_tilt = _tilted_ring_basis(u, sys, hub_gid, hub_ri)

    alpha = @view u[(6N + 1):(6N + Nr)]

    function get_pos(se::SubSegmentEnd)
        if se.is_ring
            node = sys.nodes[se.node_id]::RingNode
            ri = node.ring_idx
            R = isempty(sys.expansion_rotors) ? node.radius : sys.effective_radii[ri]
            α = alpha[ri]
            ctr = @view u[(3 * (se.node_id - 1) + 1):(3 * se.node_id)]
            return attachment_point(ctr, R, α, se.line_idx, p.n_lines, pp1_tilt, pp2_tilt)
        else
            return @view u[(3 * (se.node_id - 1) + 1):(3 * se.node_id)]
        end
    end

    idx = (s - 1) * p.n_lines * ROPE_SUBSEGS + (j - 1) * ROPE_SUBSEGS + sub_idx
    idx > length(sys.sub_segs) && return 0.0
    ss = sys.sub_segs[idx]

    pa = get_pos(ss.end_a)
    pb = get_pos(ss.end_b)
    va = @view u[(3 * N + 3 * (ss.end_a.node_id - 1) + 1):(3 * N + 3 * ss.end_a.node_id)]
    vb = @view u[(3 * N + 3 * (ss.end_b.node_id - 1) + 1):(3 * N + 3 * ss.end_b.node_id)]

    diff_pos = pb .- pa
    current_len = norm(diff_pos)
    current_len < 1e-9 && return 0.0
    dir = diff_pos ./ current_len
    return get_subsegment_tension(ss, diff_pos, current_len, dir, va, vb)
end

"""
    compute_rope_forces!(forces, torques, u, alpha, sys, p, wind_fn, t,
                          perp1_tilt, perp2_tilt)

Accumulates sub-segment spring/damper/drag forces into `forces[i]` for all nodes,
and shaft-axis torques into `torques[k]` for RingNodes (indexed by ring_idx).

Uses TWO ring-plane bases:
- **shaft_dir** basis for bridle sub-segments (bearing→hub connections).
  Bridles are kept in the shaft frame to prevent tilt→bridle→tilt feedback.
- **tilted** basis for TRPT sub-segments (ring→ring connections).
  The tilted basis lets the tether geometry respond to ring-plane tilt,
  enabling power spill during pitch depower.

`alpha` is a length-n_ring vector of current twist angles (ring_idx order).
"""
function compute_rope_forces!(
    forces::Vector{<:AbstractVector},
    torques::AbstractVector,
    u::AbstractVector,
    alpha::AbstractVector,
    sys::KiteTurbineSystem,
    p::SystemParams,
    wind_fn::Function,
    t::Float64,
    perp1_tilt::Union{AbstractVector, Nothing}=nothing,
    perp2_tilt::Union{AbstractVector, Nothing}=nothing,
)
    N = sys.n_total
    Nr = sys.n_ring
    # Dynamic shaft direction
    hub_gid = sys.rotor.node_id
    hub_pos_r = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    hub_rmag = norm(hub_pos_r)
    shaft_dir = if hub_rmag > 0.1
        hub_pos_r ./ hub_rmag
    else
        [cos(p.elevation_angle), 0.0, sin(p.elevation_angle)]
    end
    perp1_shaft, perp2_shaft = shaft_perp_basis(shaft_dir)

    # Default tilted basis = shaft basis if not provided
    local pp1_tilt = perp1_tilt === nothing ? perp1_shaft : perp1_tilt
    local pp2_tilt = perp2_tilt === nothing ? perp2_shaft : perp2_tilt

    # Ring index of the hub, for the `tilt_scope = :hub` experiment (Probe C).
    hub_ri_c = (sys.nodes[hub_gid]::RingNode).ring_idx

    # ── Pre-allocated scratch buffers (reused across sub_segs, zero per-step allocs) ──
    pa = zeros(3)
    pb = zeros(3)
    diff = zeros(3)
    dir_v = zeros(3)
    F_vec = zeros(3)
    mid = zeros(3)
    v_mid = zeros(3)
    drag = zeros(3)
    hdrag = zeros(3)
    r_a = zeros(3)
    r_b = zeros(3)
    vrel_buf = zeros(3)
    vperp_buf = zeros(3)
    # F11 (2026-09-26, landed 2026-11-10): the end velocities with the ring rim
    # motion added.  The repo holds every ring CENTRE velocity at zero, so the
    # state views carry no rim motion.  A sub-segment that ends on a ring sits
    # at the rim, and the rim moves at omega x r.  The drag acts on that flow,
    # so the orbital term is added to the effective end velocities the drag
    # reads.  The tension damper keeps the raw views (strain-rate physics).
    va_eff = zeros(3)
    vb_eff = zeros(3)
    r_end = zeros(3)
    # C1 (2026-08-14): per-segment shaft-torque (both ends) + tension
    # accumulators for the post-loop saturation clamp, and line-path strain
    # accumulators for rope break (segment index = 1..Nr-1).
    seg_tau_a = zeros(Nr)
    seg_tau_b = zeros(Nr)
    seg_tension = zeros(Nr)
    # Rope break is a LINE criterion, not a bay criterion (2026-09-16, Rod).
    # `trpt_seg_map` keys on node-id range only, so every line in a bay used to
    # accumulate into ONE slot and the tested strain was the bay AVERAGE: an
    # overloaded line diluted by its n_lines-1 neighbours. Preallocated.
    line_pathlen = zeros(Nr, p.n_lines)
    line_restlen = zeros(Nr, p.n_lines)
    # Bridles and the cyan line are not TRPT chains (`trpt_seg_map` returns 0),
    # so the old `for s in 1:(Nr-1)` loop never monitored them and a severed lift
    # chain could not disqualify an evaluation. Per-bridle, NOT summed: summing
    # the cone would repeat the same averaging defect removed from the TRPT lines.
    bridle_pathlen = zeros(p.n_lines)
    bridle_restlen = zeros(p.n_lines)
    cyan_pathlen = 0.0
    cyan_restlen = 0.0

    for (si, ss) in enumerate(sys.sub_segs)
        is_bridle = ss.end_a.node_id == sys.bearing_id

        # ── positions (in-place) ──
        if ss.end_a.is_ring
            node_a_r = sys.nodes[ss.end_a.node_id]::RingNode
            ri_a_p = node_a_r.ring_idx
            R_a = if isempty(sys.expansion_rotors)
                node_a_r.radius
            else
                sys.effective_radii[ri_a_p]
            end
            ctr_a = @view u[(3 * (ss.end_a.node_id - 1) + 1):(3 * ss.end_a.node_id)]
            pp1_a, pp2_a = if tilt_applies(ri_a_p, hub_ri_c)
                (pp1_tilt, pp2_tilt)
            else
                (perp1_shaft, perp2_shaft)
            end
            attachment_point!(
                pa, ctr_a, R_a, alpha[ri_a_p], ss.end_a.line_idx, p.n_lines, pp1_a, pp2_a
            )
        else
            pa_v = @view u[(3 * (ss.end_a.node_id - 1) + 1):(3 * ss.end_a.node_id)]
            pa[1]=pa_v[1]
            pa[2]=pa_v[2]
            pa[3]=pa_v[3]
        end
        if ss.end_b.is_ring
            node_b_r = sys.nodes[ss.end_b.node_id]::RingNode
            ri_b_p = node_b_r.ring_idx
            R_b = if isempty(sys.expansion_rotors)
                node_b_r.radius
            else
                sys.effective_radii[ri_b_p]
            end
            ctr_b = @view u[(3 * (ss.end_b.node_id - 1) + 1):(3 * ss.end_b.node_id)]
            pp1_b, pp2_b = if tilt_applies(ri_b_p, hub_ri_c)
                (pp1_tilt, pp2_tilt)
            else
                (perp1_shaft, perp2_shaft)
            end
            attachment_point!(
                pb, ctr_b, R_b, alpha[ri_b_p], ss.end_b.line_idx, p.n_lines, pp1_b, pp2_b
            )
        else
            pb_v = @view u[(3 * (ss.end_b.node_id - 1) + 1):(3 * ss.end_b.node_id)]
            pb[1]=pb_v[1]
            pb[2]=pb_v[2]
            pb[3]=pb_v[3]
        end

        # ── velocities (views — no allocation) ──
        va = @view u[(3N + 3 * (ss.end_a.node_id - 1) + 1):(3N + 3 * ss.end_a.node_id)]
        vb = @view u[(3N + 3 * (ss.end_b.node_id - 1) + 1):(3N + 3 * ss.end_b.node_id)]

        # F11: add the ring rim motion to the drag's end velocities.  The state
        # carries the ring CENTRE velocity and the repo holds it at zero, so a
        # ring-end sub-segment would otherwise see no flow from the spin at all.
        # The attachment point moves at omega x r, with r the offset from the
        # ring centre.  Formed before the drag block so the drag velocity and
        # the moment arm below use the same vector.
        @inbounds for k in 1:3
            va_eff[k] = va[k]
            vb_eff[k] = vb[k]
        end
        if ss.end_a.is_ring
            omega_a = u[6N + Nr + ri_a_p]
            if omega_a != 0.0
                ctr_av = @view u[(3 * (ss.end_a.node_id - 1) + 1):(3 * ss.end_a.node_id)]
                @inbounds for k in 1:3
                    r_end[k] = pa[k] - ctr_av[k]
                end
                @inbounds begin
                    cx = shaft_dir[2] * r_end[3] - shaft_dir[3] * r_end[2]
                    cy = shaft_dir[3] * r_end[1] - shaft_dir[1] * r_end[3]
                    cz = shaft_dir[1] * r_end[2] - shaft_dir[2] * r_end[1]
                    va_eff[1] += omega_a * cx
                    va_eff[2] += omega_a * cy
                    va_eff[3] += omega_a * cz
                end
            end
        end
        if ss.end_b.is_ring
            omega_b = u[6N + Nr + ri_b_p]
            if omega_b != 0.0
                ctr_bv = @view u[(3 * (ss.end_b.node_id - 1) + 1):(3 * ss.end_b.node_id)]
                @inbounds for k in 1:3
                    r_end[k] = pb[k] - ctr_bv[k]
                end
                @inbounds begin
                    cx = shaft_dir[2] * r_end[3] - shaft_dir[3] * r_end[2]
                    cy = shaft_dir[3] * r_end[1] - shaft_dir[1] * r_end[3]
                    cz = shaft_dir[1] * r_end[2] - shaft_dir[2] * r_end[1]
                    vb_eff[1] += omega_b * cx
                    vb_eff[2] += omega_b * cy
                    vb_eff[3] += omega_b * cz
                end
            end
        end

        # ── geometry (in-place) ──
        @inbounds for k in 1:3
            diff[k] = pb[k] - pa[k]
        end
        current_len = sqrt(diff[1]^2 + diff[2]^2 + diff[3]^2)
        current_len < 1e-9 && continue
        inv_len = 1.0 / current_len
        @inbounds for k in 1:3
            dir_v[k] = diff[k] * inv_len
        end

        # Break detection only during real operation (breaks_enabled latch set
        # by run_canonical_sim!); the settle's exploratory transients must not
        # break healthy machines.
        brk_flags = sys.breaks_enabled[] ? sys.broken_lines : nothing
        tension = get_subsegment_tension(
            ss, diff, current_len, dir_v, va, vb; rel_buf=vrel_buf, idx=si, broken=brk_flags
        )
        @inbounds for k in 1:3
            F_vec[k] = tension * dir_v[k]
        end

        # ── aerodynamic drag (in-place) ──
        @inbounds for k in 1:3
            mid[k] = (pa[k] + pb[k]) * 0.5
            v_mid[k] = (va_eff[k] + vb_eff[k]) * 0.5
        end
        v_wind = wind_fn(mid, t)
        tether_drag_force!(
            drag,
            p.rho,
            tether_drag_cd(),
            ss.diameter,
            ss.length_0,
            v_wind,
            v_mid,
            dir_v,
            vrel_buf,
            vperp_buf,
        )
        @inbounds for k in 1:3
            hdrag[k] = 0.5 * drag[k]
        end

        # ── accumulate forces to nodes (manual loops — no broadcast allocs) ──
        nid_a = ss.end_a.node_id
        nid_b = ss.end_b.node_id
        @inbounds for k in 1:3
            forces[nid_a][k] += hdrag[k]
            forces[nid_b][k] += hdrag[k]
        end

        # ── spring force + torque ──
        seg = sys.sub_seg_trpt_seg[si]
        if ss.end_a.is_ring
            ri_a = ri_a_p
            ctr_a_view = @view u[(3 * (nid_a - 1) + 1):(3 * nid_a)]
            @inbounds for k in 1:3
                r_a[k] = pa[k] - ctr_a_view[k]
                forces[nid_a][k] += F_vec[k]
            end
            # ── drag moment (2026-09-26) ──────────────────────────────────────
            # The half of the tether drag lumped at this ring attachment acts at
            # the ring radius, not at the ring centre. The ring centre lies on the
            # shaft axis, so a force applied there does no work on the rotation and
            # the ring spin never felt the drag. Add the moment here. It is
            # aerodynamic loss, NOT transmitted torque, so it must stay out of
            # seg_tau_a — the C1 clamp feeds on that accumulator.
            torques[ri_a] += shaft_moment(r_a, hdrag, shaft_dir)
            tau_a =
                (r_a[1]*F_vec[2] - r_a[2]*F_vec[1])*shaft_dir[3] +
                (r_a[2]*F_vec[3] - r_a[3]*F_vec[2])*shaft_dir[1] +
                (r_a[3]*F_vec[1] - r_a[1]*F_vec[3])*shaft_dir[2]
            if seg > 0
                seg_tau_a[seg] += tau_a          # TRPT end — defer for C1 clamp
                seg_tension[seg] += tension
            elseif RING_ATTACHMENT[].bridle_axial_torque
                torques[ri_a] += tau_a           # non-TRPT ring (bridle) — direct
            end
        else
            @inbounds for k in 1:3
                forces[nid_a][k] += F_vec[k]
            end
        end

        if ss.end_b.is_ring
            ri_b = ri_b_p
            ctr_b_view = @view u[(3 * (nid_b - 1) + 1):(3 * nid_b)]
            @inbounds for k in 1:3
                r_b[k] = pb[k] - ctr_b_view[k]
                forces[nid_b][k] -= F_vec[k]
            end
            # Drag moment at the lower ring attachment. See the upper end above.
            torques[ri_b] += shaft_moment(r_b, hdrag, shaft_dir)
            tau_b =
                (r_b[1]*(-F_vec[2]) - r_b[2]*(-F_vec[1]))*shaft_dir[3] +
                (r_b[2]*(-F_vec[3]) - r_b[3]*(-F_vec[2]))*shaft_dir[1] +
                (r_b[3]*(-F_vec[1]) - r_b[1]*(-F_vec[3]))*shaft_dir[2]
            if seg > 0
                seg_tau_b[seg] += tau_b
            elseif RING_ATTACHMENT[].bridle_axial_torque
                torques[ri_b] += tau_b
            end
        else
            @inbounds for k in 1:3
                forces[nid_b][k] -= F_vec[k]
            end
        end

        if seg > 0
            lj = ss.end_a.line_idx
            if 1 <= seg <= (Nr - 1) && 1 <= lj <= p.n_lines
                line_pathlen[seg, lj] += current_len
                line_restlen[seg, lj] += ss.length_0
            end
        elseif is_bridle
            lj = ss.end_a.line_idx
            if 1 <= lj <= p.n_lines
                bridle_pathlen[lj] += current_len
                bridle_restlen[lj] += ss.length_0
            end
        elseif (nid_a == sys.bearing_id && nid_b == sys.sky_anchor_id) ||
            (nid_a == sys.sky_anchor_id && nid_b == sys.bearing_id)
            cyan_pathlen += current_len
            cyan_restlen += ss.length_0
        end
    end

    # ── C1: per-segment torque saturation (2026-08-14, Rod; criterion 2026-09-25)
    # A segment transmits at most the torque at the peak of Tulloch's operating
    # curve, τ_max = T_lines·r_a·r_b·sin(δcrit)/l_t, with δcrit from (4.34) and
    # l_t the segment's tether length.  Clamped with sign preserved — no reversal
    # past δcrit, so a wound segment can never pump a ring (the freewheel ratchet
    # dies).  The old form derived the angle from a fixed-gap kinematic and called
    # it Tulloch's δα*; it understated the angle by 20-45°.  See
    # docs/plans/2026-09-25-trpt-tulloch-criterion-correction.md.
    for s in 1:(Nr - 1)
        # Rope break at LINE level (2026-08-14, Rod — SK99 3.5%): the full
        # ring-to-ring path strain must not exceed ROPE_BREAK_STRAIN. Path
        # level (not per numerical sub-seg) so mid-node placement artifacts
        # cannot trip it. Detection only during real operation, and armed
        # only at t >= sys.breaks_arm_s (2026-09-16 ruling: detection on the
        # measurement window only; the windowed evaluator arms at the relax
        # boundary). Runs BEFORE the torque-clamp continue so zero-torque
        # segments still break.
        if sys.breaks_enabled[] && t >= sys.breaks_arm_s[]
            for lj in 1:p.n_lines
                rl = line_restlen[s, lj]
                rl > 1e-9 || continue
                (line_pathlen[s, lj] - rl) / rl > ROPE_BREAK_STRAIN || continue
                # Only the overloaded LINE snaps (Rod, 2026-09-16). Physical
                # Dyneema tethers are independent members, and the `any_broken`
                # early exit already disqualifies the whole evaluation at the
                # break instant, so deleting the neighbours is neither physical
                # nor necessary. Match on (bay, line) only: TRPT sub-segments span
                # ring -> rope nodes, so "both ends are rings" is NEVER true
                # (rope_forces.jl:6) and that filter would make this dead code.
                for si2 in 1:length(sys.sub_segs)
                    sys.sub_segs[si2].end_a.line_idx == lj || continue
                    sys.sub_seg_trpt_seg[si2] == s || continue
                    sys.broken_lines[si2] = true
                end
                sys.any_broken[] = true
            end
        end

        ts_a = seg_tau_a[s]
        ts_b = seg_tau_b[s]
        (ts_a == 0.0 && ts_b == 0.0) && continue
        gid_a = sys.ring_ids[s]
        gid_b = sys.ring_ids[s + 1]
        r_ring_a = (sys.nodes[gid_a]::RingNode).radius
        r_ring_b = (sys.nodes[gid_b]::RingNode).radius
        # l_t is the segment's tether length.  The rest length is the design geometry
        # and the elastic stretch is under 1%, so the extra state read is not worth it.
        # All lines in a segment are equal length by design, so the mean is exact.
        l_t = sum(view(line_restlen, s, :)) / max(p.n_lines, 1)
        T_lines = max(seg_tension[s], 0.0)
        lim = trpt_twist_limit(r_ring_a, r_ring_b, l_t)
        pos_a = @view u[(3 * (gid_a - 1) + 1):(3 * gid_a)]
        pos_b = @view u[(3 * (gid_b - 1) + 1):(3 * gid_b)]
        L_s = norm(pos_b - pos_a)
        tau_sat = if lim.has_limit
            # The peak of Tulloch's operating curve at THIS axial force.  δcrit already
            # carries the ring contraction, so the cap cannot bite below δcrit.  A cap in
            # the line-tension basis instead multiplied by the tension at the CURRENT
            # twist, which cut a ϕ = 2.01 bay to 0.66 of its capacity and to zero at
            # exactly ϕ = 2.  The tension basis is gone for that reason.
            trpt_torque_capacity_axial(lim, trpt_axial_force(T_lines, l_t, L_s))
        else
            # HELD (2026-09-25).  A tether shorter than the sum of its ring radii has no
            # Tulloch over-twist limit, so this ceiling has no thesis basis.  Rod has not
            # yet ruled on whether a segment with no crossing limit should keep a
            # conservative cap, and the answer needs ODE evidence at 70-100° twist.  Until
            # then the old fixed-gap cap stays for this class alone, which is conservative
            # because it sits below the true capacity.  Ten of the twelve segments on the
            # live campaign seed are in this class, so this branch is the live one.
            r_s = 0.5 * (r_ring_a + r_ring_b)
            dastar = 2 * asin(min(L_s / sqrt(2 * (L_s^2 + 2 * r_s^2)), 1.0))
            chord = sqrt(L_s^2 + 2 * r_s^2 * (1 - cos(dastar)))
            T_lines * r_s^2 * sin(dastar) / max(chord, 1e-9)
        end
        # Action-reaction: the segment transmits ONE torque; ring s sees +τ,
        # ring s+1 sees −τ (Newton's third law on the shaft). The symmetric
        # average of the two end accumulations is the transmitted value
        # (they are equal-and-opposite up to numerical asymmetry).
        tau_tr = clamp(0.5 * (ts_a - ts_b), -tau_sat, tau_sat)
        torques[s] += tau_tr
        torques[s + 1] -= tau_tr
    end

    # Bridle cone and cyan line: the same 3.5% geometric limit. Ultimate breaking
    # strain is an intensive material property of Dyneema SK99, independent of
    # line length, diameter or EA, so a 2 mm bridle and a 3 mm cyan fail at the
    # same strain as a transmission line. Healthy margins are large (cyan ~350 N
    # on ~500 kN EA is ~0.07% strain), so this trips only on a real lift-chain
    # overload or detachment. Each is a single sub-segment per line, so the
    # accumulated path length IS that line's length. Same arm rule as the TRPT
    # block above (2026-09-16 window-only placement).
    if sys.breaks_enabled[] && t >= sys.breaks_arm_s[]
        for lj in 1:p.n_lines
            rl = bridle_restlen[lj]
            rl > 1e-9 || continue
            (bridle_pathlen[lj] - rl) / rl > ROPE_BREAK_STRAIN && (sys.any_broken[] = true)
        end
        if cyan_restlen > 1e-9 &&
            (cyan_pathlen - cyan_restlen) / cyan_restlen > ROPE_BREAK_STRAIN
            sys.any_broken[] = true
        end
    end
end
