# src/structural_safety.jl
# Ring polygon-frame compression and Euler column buckling FoS — post-process only, no ODE coupling.
#
# Failure mode: Euler column buckling of each flat polygon segment (pin-pin ends).
# This governs a pentagon (or any regular polygon) frame, NOT ring hoop Euler buckling.
# Ring hoop Euler (P = 3EI/R²) applies to a continuous circular ring and overestimates
# P_crit for a polygon frame by 5–10× at TRPT geometry.  See TRPT_Ring_Scalability_Report.docx.

# ── Tether line strength (Stage 3 convention, 2026-12-03) ─────────────────────
# HMPE SK78 braided UTS and the FoS-2 design allowable — the convention the
# Stage 3 campaign runs (awes-tension-performance, run_stage3_ktd_campaign.jl;
# Bosman 2013/2014; Joshi 2024).  The safe working load scales with the line
# diameter on the area basis:
#
#   SWL(d) = TETHER_ALLOWABLE_PA * (π/4) * d²
#
# Industry anchor: within 3 % of the Marlow 12-strand SK78 average breaking
# load at 3 mm (9.758 kN table vs 9.896 kN model) and at 7 mm (52.56 kN vs
# 53.88 kN).  The retired fixed constant read 3500 N — an FoS 2.83 on the
# same UTS with no diameter term.
const TETHER_UTS_BRAIDED_PA = 1.4e9   # Pa — HMPE SK78 braided breaking strength per unit area
const TETHER_FOS_ALLOWABLE = 2.0     # — design FoS on the breaking load (Stage 3 convention)
const TETHER_ALLOWABLE_PA = TETHER_UTS_BRAIDED_PA / TETHER_FOS_ALLOWABLE   # Pa — 7.0e8

"""
    tether_breaking_load(d) → N

Breaking load of a tether of diameter `d` (m), from the braided UTS.
"""
tether_breaking_load(d::Float64) = TETHER_UTS_BRAIDED_PA * (π / 4.0) * d^2

"""
    tether_swl(d) → N

Safe working load of a tether of diameter `d` (m): FoS 2 on the braided UTS.
"""
tether_swl(d::Float64) = TETHER_ALLOWABLE_PA * (π / 4.0) * d^2

# ── Lifter-scale chain scaling anchors (Stage 3 convention, 2026-12-03) ───────
# One scale authority: the sized lifter's design tension at the design wind.
# The anchor is the 5 kW acceptance machine (the S2-fold seed,
# `scripts/compute_seeds.jl`): its closed-form airborne mass is 26.553470 kg,
# so lift_for's tension (margin 1.5, const_tension) reads
# 1.5 * 26.553470 * 9.81 / sind(70°) = 415.810767483185 N.  Every
# lifter-scale law is ratio-1 at that machine, so the acceptance trio
# reproduces itself.  (A first anchor of 416.727974 N came from an unrelated
# settle receipt and moved the seed's back-line trim by 0.22 % — rejected
# by the acceptance run.)
const T_LIFT_REF_5KW_N = 415.810767483185    # N — S2-fold seed's sized-lifter T_ref
const LIFT_LINE_EA_DESIGN_N = 200_000.0       # N — lift-line EA at the 5 kW anchor (4 mm Dyneema)

# ── CFRP tube structural constants ────────────────────────────────────────────
# Ring frames are built from CFRP hollow tubes; see TRPT_Ring_Scalability_Report §3.
const E_CFRP = 70e9    # Pa  — conservative isotropic CFRP Young's modulus
const RHO_CFRP = 1600.0  # kg/m³ — CFRP density
const T_OVER_D = 0.05    # t/D wall ratio — aerodynamic and structural optimum
const T_MIN_WALL = 5e-4    # m   — 0.5 mm minimum manufacturable wall thickness
const FOS_DESIGN = 3.0     # column buckling factor of safety at design point

# Scaling law from analysis (exact thin-wall calibration, 10 kW rated, 5-line pentagon,
# T_line ≈ 2333 N):  Do = DO_SCALE × √R.
# Derivation: N_comp is constant across all ring radii when L_seg ∝ R (tapered TRPT),
# so I_req ∝ L_poly² ∝ R² and Do ∝ (I_req)^(1/4) ∝ R^(1/2).
# Calibrated by exact tube_I formula: Do = 19.7 mm at R = 2 m (vs 20.7 mm in the
# scalability report which used the thin-wall I ≈ π·t/D·D⁴/8 approximation).
const DO_SCALE = 0.01396    # m/m^0.5  →  Do = DO_SCALE × √R

function tube_props(R::Float64)
    Do = max(DO_SCALE * sqrt(R), T_MIN_WALL / T_OVER_D)
    t = max(T_OVER_D * Do, T_MIN_WALL)

    # Instantiate CircularTube (paired with DEFAULT_CFRP)
    tube = CircularTube(Do, t / Do)

    # Query properties under unit length and FixedFixedEnds (space frame joints)
    props = strut_properties(tube, 1.0, FixedFixedEnds())

    return (
        Do=Do,
        t=t,
        Di=Do - 2.0 * t,
        A=props.A,
        I_bend=props.I_min,
        J=props.J,
        E=tube.material.E,
        G=tube.material.G,
        σ_yield=tube.material.σ_yield,
    )
end

"""
    tube_I(Do, t) → I (m⁴)

Second moment of area for a hollow circular tube (exact formula).
"""
function tube_I(Do::Float64, t::Float64)::Float64
    Di = Do - 2.0 * t
    return π / 64.0 * (Do^4 - Di^4)
end

"""
    ring_safety_frame(u, alpha, sys, p) → Vector{NamedTuple}

Compute per-ring polygon-segment compression and Euler column buckling FoS for one ODE frame.

Failure mode: Euler column (pin-pin) buckling of each straight polygon segment.
  P_crit = π² · E_CFRP · I_tube / L_poly²
where L_poly = 2R·sin(π/n) is the flat chord length of one polygon side.

Ring tube design: CFRP hollow tube sized by Do = DO_PER_R × R, t = T_OVER_D × Do.
FoS is computed against that design tube.  At rated loads FoS ≈ FOS_DESIGN = 3.0;
under higher than rated loads FoS falls, under lighter loads it rises — giving a
meaningful real-time margin indicator on the dashboard.

Skips the fixed ground node (ring_idx = 1) and the hub (ring_idx = Nr).
"""
function ring_safety_frame(
    u::AbstractVector, alpha::AbstractVector, sys::KiteTurbineSystem, p::SystemParams
)
    N = sys.n_total
    Nr = sys.n_ring
    β = p.elevation_angle
    shaft_dir = [cos(β), 0.0, sin(β)]
    perp1, perp2 = shaft_perp_basis(shaft_dir)

    results = Vector{NamedTuple}()

    for (k, ring_gid) in enumerate(sys.ring_ids[2:(end - 1)])  # skip ground and hub
        node = sys.nodes[ring_gid]::RingNode
        R = node.radius
        ri = node.ring_idx
        α_ring = alpha[ri]
        ctr = u[(3 * (ring_gid - 1) + 1):(3 * ring_gid)]

        # ── Accumulate total inward radial force on this ring from all attached sub-segments ──
        F_inward = 0.0
        for ss in sys.sub_segs
            on_end_b = ss.end_b.is_ring && ss.end_b.node_id == ring_gid
            on_end_a = ss.end_a.is_ring && ss.end_a.node_id == ring_gid
            (on_end_b || on_end_a) || continue

            if on_end_b
                pa = if ss.end_a.is_ring
                    begin
                        node_a = sys.nodes[ss.end_a.node_id]::RingNode
                        ctr_a = u[(3 * (ss.end_a.node_id - 1) + 1):(3 * ss.end_a.node_id)]
                        attachment_point(
                            ctr_a,
                            node_a.radius,
                            alpha[node_a.ring_idx],
                            ss.end_a.line_idx,
                            p.n_lines,
                            perp1,
                            perp2,
                        )
                    end
                else
                    u[(3 * (ss.end_a.node_id - 1) + 1):(3 * ss.end_a.node_id)]
                end
                pb = attachment_point(
                    ctr, R, α_ring, ss.end_b.line_idx, p.n_lines, perp1, perp2
                )
                len = norm(pb .- pa)
                len < 1e-9 && continue
                T = max(0.0, ss.EA * (len - ss.length_0) / ss.length_0)
                r_vec = pb .- ctr
                dir = (pb .- pa) ./ len   # rope direction toward ring
                # Signed radial force (Wacker §4.2.4, 2026-08-25): keep the sign.
                # dot(dir, r̂) > 0 → the tether pulls this ring INWARD (compression);
                # dot(dir, r̂) < 0 → OUTWARD (net hoop expansion/tension).  The old
                # abs(dot(−dir, r̂)) discarded this sign and treated expansion as
                # compression.  (dir points from the OTHER ring toward THIS ring.)
                F_inward += T * dot(dir, r_vec ./ max(norm(r_vec), 1e-9))
            else
                pb = if ss.end_b.is_ring
                    begin
                        node_b = sys.nodes[ss.end_b.node_id]::RingNode
                        ctr_b = u[(3 * (ss.end_b.node_id - 1) + 1):(3 * ss.end_b.node_id)]
                        attachment_point(
                            ctr_b,
                            node_b.radius,
                            alpha[node_b.ring_idx],
                            ss.end_b.line_idx,
                            p.n_lines,
                            perp1,
                            perp2,
                        )
                    end
                else
                    u[(3 * (ss.end_b.node_id - 1) + 1):(3 * ss.end_b.node_id)]
                end
                pa = attachment_point(
                    ctr, R, α_ring, ss.end_a.line_idx, p.n_lines, perp1, perp2
                )
                len = norm(pb .- pa)
                len < 1e-9 && continue
                T = max(0.0, ss.EA * (len - ss.length_0) / ss.length_0)
                r_vec = pa .- ctr
                dir = (pa .- pb) ./ len   # rope direction toward ring
                # Signed radial force (Wacker §4.2.4, 2026-08-25): keep the sign.
                # dot(dir, r̂) > 0 → the tether pulls this ring INWARD (compression);
                # dot(dir, r̂) < 0 → OUTWARD (net hoop expansion/tension).  The old
                # abs(dot(−dir, r̂)) discarded this sign and treated expansion as
                # compression.  (dir points from the OTHER ring toward THIS ring.)
                F_inward += T * dot(dir, r_vec ./ max(norm(r_vec), 1e-9))
            end
        end

        # ── Polygon column compression ─────────────────────────────────────────────────────────
        # For a regular n-gon with equal inward nodal forces F_v = F_inward/n:
        #   compression per segment  N_comp = F_v / (2·tan(π/n))
        #
        # !! SERIOUS LIMITATION — symmetric loading assumed !!
        # This formula is only physically valid when all n lines are uniformly taut and
        # the TRPT is transmitting torque (i.e. the lines are helically twisted).
        # Ring beam compression arises from the INWARD RADIAL component of line tension,
        # which is proportional to sin(Δα) — the per-segment twist angle.  When torque
        # drops (furl, deceleration) the twist angle shrinks toward zero and even taut
        # lines contribute near-zero inward force; the beams are NOT significantly
        # compressed.  Slack lines contribute zero by construction (T = max(0,…)) but
        # taut lines on only one side of the ring are treated here as if spread evenly
        # to all n vertices, which is wrong in two ways:
        #   1. Peak member compression (between two adjacent loaded vertices) can be up to
        #      n times higher than F_v = F_inward/n suggests — so asymmetric loading is
        #      UNDER-reported on the worst-case beam segment.
        #   2. Unloaded sides of the ring are shown as compressed when they are not.
        # Consequence: the red ring colour during furl transients and slack-line events
        # is physically misleading.  A correct treatment requires per-vertex force
        # accounting and a 2-D polygon frame solve.  Until that is implemented, treat
        # ring colour and utilisation numbers as valid ONLY during steady-state operation
        # with all lines uniformly taut.
        n_float = float(p.n_lines)
        F_v = F_inward / n_float
        N_comp = F_v / (2.0 * tan(π / n_float))

        # Polygon segment length: flat chord between adjacent vertices (pin-pin column length)
        L_poly = 2.0 * R * sin(π / n_float)

        # ── CFRP design tube for this ring ─────────────────────────────────────────────────────
        # Tube outer diameter scales as Do = DO_SCALE × √R  (derived: N_comp constant, I_req ∝ R²).
        Do_design = max(DO_SCALE * sqrt(R), T_MIN_WALL / T_OVER_D)
        t_design = max(T_OVER_D * Do_design, T_MIN_WALL)
        I_design = tube_I(Do_design, t_design)
        P_crit = π^2 * E_CFRP * I_design / L_poly^2

        util = max(N_comp, 0.0) / max(P_crit, 1e-9)   # only compression utilises; hoop expansion = tension = safe
        fos = P_crit / max(N_comp, 1e-9)

        push!(
            results,
            (
                ring_id=k,
                radius=R,
                N_comp=N_comp,
                P_crit=P_crit,
                tube_Do_mm=Do_design * 1e3,
                utilisation=util,
                fos=fos,
                exceeded=(util > 1.0),
            ),
        )
    end
    return results
end

function ground_station_forces(
    u::AbstractVector,
    alpha::AbstractVector,
    sys::KiteTurbineSystem,
    p::SystemParams,
    t::Float64=0.0,
    wind_fn::Union{Nothing, Function}=nothing,
)
    hub_gid = sys.rotor.node_id
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    perp1, perp2 = _tilted_ring_basis(u, sys, hub_gid, hub_ri)

    ring_gid = sys.ring_ids[1]
    node = sys.nodes[ring_gid]::RingNode
    R = node.radius
    α_ring = alpha[1]
    n = p.n_lines

    F_global = extract_vertex_forces(u, sys, ring_gid, alpha, p, perp1, perp2, t, wind_fn)
    F_net = sum(F_global; dims=2)[:]
    F_net_mag = norm(F_net)
    F_vertex_mags = [norm(F_global[:, j]) for j in 1:n]
    F_vertex_max = maximum(F_vertex_mags)
    M_net = zeros(3)
    for j in 1:n
        pa = attachment_point([0.0, 0.0, 0.0], R, α_ring, j, n, perp1, perp2)
        M_net .+= cross(pa, F_global[:, j])
    end
    return (
        F_net=F_net,
        F_net_mag=F_net_mag,
        F_vertex_max=F_vertex_max,
        F_vertices=F_global,
        M_net=M_net,
    )
end
