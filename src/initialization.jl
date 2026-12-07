using LinearAlgebra

# ══════════════════════════════════════════════════════════════════════════════
# Lift-chain design constants (2026-09-14)
# ══════════════════════════════════════════════════════════════════════════════
# The lift bearing sits on the shaft axis at the APEX of the bridle cone.  The
# fixed design input is the cone HALF-ANGLE (measured 31° from the shaft axis /
# 59° at the ring plane on the 5 kW / 18.8 m seed — docs/agents/physics-topology.md
# §3.1).  The bearing's axial offset is DERIVED from the top-ring radius:
#
#     bearing_offset(r_top) = r_top / tan(cone_half_angle)
#     bridle 3D length      = r_top / sin(cone_half_angle)
#
# so a different genome (a different top-ring radius) gives a different offset.
# The offset is never a prespecified number anywhere: both `BEARING_OFFSET_DESIGN
# = 3.99` and the earlier `6.0` placeholder stood in for a radius-dependent
# geometry and have been removed (2026-09-14, Rod).
const BRIDLE_CONE_HALF_ANGLE_DEG = 31.0  # degrees from the shaft axis (59° at the ring plane)

"Bearing axial offset above the top ring, derived from that ring's radius."
bridle_bearing_offset(r_top::Float64) = r_top / tand(BRIDLE_CONE_HALF_ANGLE_DEG)

const CYAN_L0_DESIGN = 5.0                # m, lift bearing → sky anchor (a cut rope length)
const BEARING_MASS_KG = 0.3               # kg, bearing + skateboard wheel
const SKY_ANCHOR_MASS_KG = 0.3            # kg, splice/knot (not the lifter)
const BRIDLE_EA_DESIGN = 500_000.0        # N, 2 mm Dyneema bridle
const BRIDLE_C_DAMP_N_S = 500.0           # N·s/m — ~80% of critical for the anchor bearing mass
const CYAN_C_DAMP_N_S = 500.0             # N·s/m — the same critical fraction on the cyan
const BRIDLE_DIAM_DESIGN_M = 0.002        # m — 2 mm Dyneema bridle line
const CYAN_DIAM_DESIGN_M = 0.003          # m — 3 mm Dyneema cyan (carries the lifter load)

# ── Back line — bi-linear, tension-only (Rod, 2026-09-15; landed 2026-09-16) ──
#
# One authority for the back-line constitutive law.  Both the ODE force path
# (`ring_forces.jl`) and the design preload (`design_axial_preload` below) call
# `back_line_tension`, so the trim and the force model cannot drift apart.
#
# The line runs from the sky anchor down to a fixed ground anchor.  It is not
# plain Dyneema: 8 sections of 4 mm bungee are sewn in series with the 3 mm
# Dyneema.  Each bungee rests at 30 cm and reaches 40 cm at full backline
# tension, so the line has 80 cm of SOFT TRAVEL and hardens into the Dyneema at
# the design length.  The Dyneema itself does not stretch.
#
# At the design point the line sits on its hard stop: bungee fully extended,
# Dyneema taut, carrying the design tension.  Any lift reduction contracts the
# bungee into the soft region and unloads the line.  The field sets the trimmed
# length at launch (`backline_payout`), which fixes the sky anchor's maximum
# height and so the rig's maximum elevation (Rod, 2026-09-16).
const BACK_LINE_E_SUM_N = 2.4             # N, Σ E_i of the 8 bungee sections (= 8 · 0.30 m)
const BACK_LINE_SOFT_TRAVEL_M = 0.8       # m, Σ(ℓ_full,i − ℓ_rest,i) — 8 × 10 cm
# Design-point tension at the HARD STOP, and the one calibration number in this
# element.  It is the back-line share of the sky-anchor balance at the operating
# equilibrium, measured on the campaign seed 2026-09-19 (`scratch/probe_taut_split.jl`):
# the taut 2x2 solve gives 319.75 N and the ODE settled state reads 313.51 N.
# Landing it here keeps the design point ON the hard stop, as the spec requires
# ("bungee fully extended, Dyneema taut"), instead of the old placeholder
# `ΣE_i/(1+travel/trimmed) = 2.27 N`, which forced the line ~6 mm past the stop into
# the Dyneema and made `k_soft` 141x too soft.  `BACK_LINE_E_SUM_N` stays the
# physical ΣE_i of the 8 sections; see `back_line_tension` for why the two are
# separate numbers.
const BACK_LINE_T_DESIGN_N = 320.0         # N, back-line tension at the hard stop

# ── Lifter-scale chain scaling helpers (Stage 3, 2026-12-03) ──────────────────
# The back-line design tension, the bridle/cyan stiffness and the back-anchor
# placement all scale with the sized lifter's design tension, anchored ratio-1
# at the 5 kW machine (T_LIFT_REF_5KW_N).  See
# docs/plans/2026-12-03-lifter-scale-line-stiffness.md.
const BACK_ANCHOR_REF_L_M = 18.8            # m — tether length of the 5 kW campaign build
const BACK_ANCHOR_REF_ELEV_RAD = π / 6      # rad — its elevation

"""
    lifter_T_ref(dev, p) → N

The sized lifter's design tension at the design wind speed.
"""
lifter_T_ref(dev, p::SystemParams) = lift_force_steady(dev, p.rho, p.v_wind_ref, p)[2]

"""
    lifter_scale_factor(dev, p) → ratio

The lifter-scale tension ratio, 1.0 at the 5 kW anchor.  `nothing` (no lift
device) reads 1.0 so static paths keep the anchor behaviour.
"""
function lifter_scale_factor(dev, p::SystemParams)
    return dev === nothing ? 1.0 : lifter_T_ref(dev, p) / T_LIFT_REF_5KW_N
end

"""
    back_line_T_design(dev, p) → N

Design-point back-line tension, scaled from the 320 N anchor by the lifter
tension ratio.
"""
function back_line_T_design(dev, p::SystemParams)
    return BACK_LINE_T_DESIGN_N * lifter_scale_factor(dev, p)
end

"""
    bridle_EA(dev, p) → N

Bridle and cyan-splice axial stiffness, scaled from the 500 kN anchor by the
lifter tension ratio.
"""
bridle_EA(dev, p::SystemParams) = BRIDLE_EA_DESIGN * lifter_scale_factor(dev, p)

"""
    scaled_back_anchor_fwd_x(p) → m

Downwind ground-anchor offset that preserves the back-line angle geometry at
any tether length: the offset scales with `tether_length * sin(elevation)`,
anchored at the 5 kW campaign build (18.8 m, 30°, 11.0 m).  This retires the
2026-09-22 no-scaling field ruling for lifter scale (founder ruling
2026-12-03).
"""
function scaled_back_anchor_fwd_x(p::SystemParams)
    return p.back_anchor_fwd_x * (p.tether_length * sin(p.elevation_angle)) /
           (BACK_ANCHOR_REF_L_M * sin(BACK_ANCHOR_REF_ELEV_RAD))
end

"""
    back_line_tension(d, trimmed_length, payout, EA) -> T

Tension (N) in the bi-linear back line, as a function of the ground-anchor to
sky-anchor distance `d` (m), the trimmed design length (m), the winch payout
(m) and the Dyneema stiffness `EA` (N).

Tension-only, and the design point sits on the HARD STOP.  The line is trimmed so
that at the design length the bungee is fully extended and the Dyneema is taut:

  * `d ≤ trimmed_length − travel`: bungee relaxed, no tension.
  * `trimmed_length − travel < d ≤ trimmed_length`: SOFT.  The bungee contracts
    as the line shortens, so tension falls linearly from `T_design` at the
    trimmed length to 0 at the far end of the travel.
  * `d > trimmed_length`: HARD.  The bungee is fully extended, so the Dyneema
    takes the load and the line is far stiffer.

`T_design` is the tension at full bungee extension and `k_soft = T_design / travel`.
It is the element's ONE calibration constant (`BACK_LINE_T_DESIGN_N`), set from the
back line's share of the sky-anchor balance at the measured operating equilibrium.
The default is the 5 kW anchor; the ODE passes the lifter-scaled value
(`back_line_T_design`).
It is deliberately NOT `ΣE_i/(1+travel/trimmed_length)` (which is 2.27 N here): that
expression is the series stiffness of the pack per unit extension of the whole
line, not the tension the line carries, so using it placed the hard stop ~6 mm
short of the operating point — the Dyneema then took 313 N while the bungee sat
at 2 N, and `k_soft` came out 141x too soft.  `ΣE_i` is retained above as the
physical bungee stiffness reference; the calibration is `T_design`.

`payout` is the winch trim.  Paying line OUT LENGTHENS the physical line, so the
**hard stop moves outward by `payout`** — the sky anchor may sit `payout` further
from the ground anchor before the Dyneema engages.  The design placement puts the
anchor at `trimmed_length`, so at the design point

    T(trimmed_length) = k_soft · (travel − payout)        for 0 ≤ payout ≤ travel

i.e. payout is the knob that trades design-point tension for remaining compliance.
`payout = 0` puts the design point ON the stop (320 N, zero travel left);
`payout = travel/2` leaves half the bungee in reserve.  **Before 2026-09-22 this
argument was validated and then IGNORED** — a dead knob whose docstring claimed it
moved the hard stop (`physics-topology.md` §6 silent-default pattern).  Measured on
the PRE-remediation Item 4 build: island 1 settled exactly ON the stop (0.000 m of
travel left) and failed the gate, while island 3 settled 0.322 m into the travel
and passed — a clean discriminator.  After the 2026-09-22 thrust-in-profile fix
island 1's settled handoff reads `T_back` 313.4 N (soft), so re-measure rather than
re-quoting these numbers.
Self-checking: returns 0 below the travel, is continuous at the stop (reaching
`T_design` from both sides), and is monotone in `d`.
"""
function back_line_tension(
    d::Float64,
    trimmed_length::Float64,
    payout::Float64,
    EA::Float64,
    T_design::Float64=BACK_LINE_T_DESIGN_N,
)
    (trimmed_length > 0.0 && EA > 0.0 && payout >= 0.0) || error(
        "back_line_tension: bad geometry - trimmed_length=$trimmed_length, EA=$EA, payout=$payout",
    )
    (BACK_LINE_E_SUM_N > 0.0 && BACK_LINE_SOFT_TRAVEL_M > 0.0) ||
        error("back_line_tension: bungee constants must be positive")
    T_design > 0.0 || error("back_line_tension: T_design must be positive")

    travel = BACK_LINE_SOFT_TRAVEL_M
    k_soft = T_design / travel
    # The winch trim moves the HARD STOP outward.  `payout = 0` reproduces the
    # pre-2026-09-22 law bit-for-bit (stop == trimmed_length).
    stop = trimmed_length + payout
    d <= stop - travel && return 0.0                    # bungee relaxed
    d <= stop && return k_soft * (d - stop + travel)    # SOFT
    return T_design + EA * (d - stop) / trimmed_length  # HARD: Dyneema
end

"""
    _build_kite_turbine_system_impl(p, ring_radii, seg_lengths; kite_*)

Shared builder core — used by both build_kite_turbine_system (canonical
linear taper) and build_kite_turbine_system_v5 (ring_spacing_v4 geometry).

Receives pre-computed ring_radii and seg_lengths arrays (axial segment
lengths) from the caller.  Handles ALL shared work:
- Axial pre-tension (force balance at hub)
- Node list construction (RingNodes, RopeNodes)
- Sub-segment list (with per-segment 3D chord correction and damping)
- Initial state vector (straight-line rope placement)
- RotorSpec and KiteSpec construction
"""
function _build_kite_turbine_system_impl(
    p::SystemParams,
    ring_radii::Vector{Float64},
    seg_lengths::Vector{Float64};
    kite_area::Float64=10.0,
    kite_mass::Float64=5.0,
    kite_tether_length::Float64=20.0,
    expansion_rotors::Vector{ExpansionRotorParams}=ExpansionRotorParams[],
    rotor_blade_hub_radius::Float64=0.0,  # inner tip r_in of the main rotor's swept
    # annulus (≥ 0); 0.0 = legacy full disk π·R².  Swept area = π(R² − r_in²)
    # (2026-08-20: ring-anchored 70/30 annulus, consistent with expansion rotors).
    main_rotor_wind_factor::Float64=1.0,  # main (hub) rotor inflow multiplier
    # (1.0 = freestream; <1 = downstream wake de-rate, 2026-08-26).
    main_rotor_bank_deg::Float64=0.0,     # main (hub) rotor blade bank out of the ring
    # plane (deg); 0.0 = planar disc.  The disc branch keeps cos(bank)^2.65 of its power
    # (measured 2026-10-01; see docs/agents/physics-topology.md section 4.0.1).
)
    n_seg = length(seg_lengths)
    n_ring = n_seg + 1
    n_rope = p.n_lines * ROPE_NODES_PER_LINE * n_seg
    n_total = n_ring + n_rope + 2       # +1 for bearing, +1 for sky anchor
    stride = 1 + p.n_lines * ROPE_NODES_PER_LINE

    β = p.elevation_angle
    shaft_dir = [cos(β), 0.0, sin(β)]
    perp1, perp2 = shaft_perp_basis(shaft_dir)

    # ── Axial pre-tension (force balance at hub) ──────────────────────────
    EA_total = p.e_modulus * π * (p.tether_diameter / 2)^2 * p.n_lines
    k_axial = EA_total / (p.tether_length / n_seg)

    m_rotor = p.n_blades * p.m_blade
    g_z = -9.81
    v = p.v_wind_ref
    q = 0.5 * p.rho * v^2
    thrust_ax = q * π * p.rotor_radius^2 * 0.8 * cos(β)^2
    F_aero_z = thrust_ax * sin(β) + (m_rotor + kite_mass) * g_z
    F_top_ax = max(F_aero_z / sin(β), 20.0)

    g_axial_inc = p.m_ring * 9.81 / sin(β)
    F_axial = zeros(n_seg)
    F_axial[n_seg] = F_top_ax
    for i in (n_seg - 1):-1:1
        F_axial[i] = F_axial[i + 1] + g_axial_inc
    end

    ring_pos = Vector{Vector{Float64}}(undef, n_ring)
    ring_pos[1] = [0.0, 0.0, 0.0]
    for i in 1:n_seg
        stretch = max(0.0, F_axial[i] / k_axial)
        ring_pos[i + 1] = ring_pos[i] .+ (seg_lengths[i] + stretch) .* shaft_dir
    end

    # ── Build node list ──────────────────────────────────────────────────
    nodes = Vector{AbstractNode}(undef, n_total)
    ring_ids = Vector{Int}(undef, n_ring)

    EA_single = p.e_modulus * π * (p.tether_diameter / 2)^2

    # ground (ring index k=0, ring_idx=1)
    nodes[1] = RingNode(1, 1, 1e30, ring_radii[1], p.i_pto, true)
    ring_ids[1] = 1

    for s in 1:n_seg
        r_a = ring_radii[s]
        r_b = ring_radii[s + 1]
        # 3D chord includes radial taper spread: chord² = L_axial² + Δr²
        chord_3d = sqrt(seg_lengths[s]^2 + (r_b - r_a)^2)
        sub_len_0_s = chord_3d / ROPE_SUBSEGS
        m_rope_sub_s = DYNEEMA_DENSITY * π * (p.tether_diameter/2)^2 * sub_len_0_s

        for j in 1:p.n_lines
            for m in 1:ROPE_NODES_PER_LINE
                gid = (s-1)*stride + 2 + (j-1)*ROPE_NODES_PER_LINE + (m-1)
                nodes[gid] = RopeNode(gid, m_rope_sub_s, j, s, m)
            end
        end
        gid_ring = 1 + s * stride
        inertia_z =
            (s < n_seg) ? p.m_ring * ring_radii[s + 1]^2 : m_rotor * p.rotor_radius^2
        # Expansion-rotor blade mass is a ROTARY INERTIA J_rotor, not a torque.
        # It was previously misapplied as J·θ in ring_forces.jl — a spurious
        # torsional spring anchored at θ=0 that braked multi-rotor machines to
        # reversal (2026-08-25 finding).  Add it to I_z so dω/dt = τ/(I_z+J_rotor)
        # naturally.  Gated by EXPANSION_PHYSICS[].blade_inertia like the old term.
        for er in expansion_rotors
            (er.ring_idx == s + 1 && EXPANSION_PHYSICS[].blade_inertia) || continue
            inertia_z += expansion_rotor_inertia(er, ring_radii[s + 1])
        end
        mass_node = (s < n_seg) ? p.m_ring : m_rotor
        # Expansion-rotor ASSEMBLY mass is TRANSLATIONAL mass and belongs on the
        # node (2026-09-22, Item 4 multi-rotor remediation).  The rotary inertia
        # above was added but the physical mass was NOT, so on the island 1
        # candidate ring 9 carried J = 32.49 kg·m² while still weighing a bare
        # 1.5702 kg — its lateral sensitivity a = F/m was ~2.7× too high
        # (`er.mass` 2.613 kg on ring 9, 2.547 kg on ring 8; measured by
        # `scratch/probe_er_mass_check.jl`, log in
        # `scripts/results/v13_5kw_masslift_len18.8_rotorcount_physlift/logs/`).
        #
        # Deliberately NOT gated by EXPANSION_PHYSICS[].blade_inertia: the mass
        # is real whether or not the inertia term is modelled, and
        # `expansion_airborne_mass` (expansion_analysis.jl:62) already budgets it
        # unconditionally for lifter sizing — the defect was that the ODE node
        # weighed less than the budget the lifter was sized against.  `er.mass` is
        # the ASSEMBLY total, so add it once and never × n_blades
        # (`test_blade_mass_law.jl` guards that).
        for er in expansion_rotors
            (er.ring_idx == s + 1) || continue
            mass_node += er.mass
        end
        nodes[gid_ring] = RingNode(
            gid_ring, s+1, mass_node, ring_radii[s + 1], inertia_z, false
        )
        ring_ids[s + 1] = gid_ring
    end

    # ── Build sub-segment list ────────────────────────────────────────────
    zeta = p.zeta
    sub_segs = Vector{RopeSubSegment}()
    sizehint!(sub_segs, 4 * p.n_lines * n_seg)

    for s in 1:n_seg
        ring_a_gid = ring_ids[s]
        ring_b_gid = ring_ids[s + 1]
        r_a_seg = ring_radii[s]
        r_b_seg = ring_radii[s + 1]
        chord_3d_s = sqrt(seg_lengths[s]^2 + (r_b_seg - r_a_seg)^2)
        sub_len_0_s = chord_3d_s / ROPE_SUBSEGS
        m_rope_sub_s = DYNEEMA_DENSITY * π * (p.tether_diameter/2)^2 * sub_len_0_s
        c_damp_s = 2.0 * zeta * sqrt(EA_single / sub_len_0_s * m_rope_sub_s)

        for j in 1:p.n_lines
            ends = Vector{SubSegmentEnd}(undef, ROPE_SUBSEGS + 1)
            ends[1] = SubSegmentEnd(ring_a_gid, true, j)
            for m in 1:ROPE_NODES_PER_LINE
                gid = (s-1)*stride + 2 + (j-1)*ROPE_NODES_PER_LINE + (m-1)
                ends[m + 1] = SubSegmentEnd(gid, false, j)
            end
            ends[ROPE_SUBSEGS + 1] = SubSegmentEnd(ring_b_gid, true, j)

            for sub in 1:ROPE_SUBSEGS
                push!(
                    sub_segs,
                    RopeSubSegment(
                        ends[sub],
                        ends[sub + 1],
                        sub_len_0_s,
                        EA_single,
                        c_damp_s,
                        p.tether_diameter,
                    ),
                )
            end
        end
    end

    rotor = RotorSpec(
        ring_ids[end],
        p.rotor_radius,
        rotor_blade_hub_radius,
        m_rotor,
        m_rotor * p.rotor_radius^2,
        main_rotor_wind_factor,
        main_rotor_bank_deg,
    )
    kite = KiteSpec(ring_ids[end], kite_area, kite_mass, 1.2, 0.1, kite_tether_length)

    # ── Bearing node + bridle segments + sky anchor + cyan line ──────────
    # The bearing is a free particle placed above the hub ring centre along
    # the shaft axis.  N bridle spring-dampers connect it to the hub ring
    # vertices.  A single "cyan line" runs from the bearing up to the sky
    # anchor — a small particle that takes the lifter-kite force at ~80°
    # and the back line down to the ground anchor.  This three-way splice
    # ("Sky Anchor") replaces the old fixed-direction lift force on the
    # bearing and lets the system rise when the back line is paid out.
    BEARING_MASS = BEARING_MASS_KG       # kg — small bearing + skateboard wheel
    BRIDLE_EA = BRIDLE_EA_DESIGN         # N  — stiff bridle lines (Dyneema 2mm)
    BRIDLE_C_DAMP = BRIDLE_C_DAMP_N_S    # N·s/m — ~80% of critical for bearing mass
    BRIDLE_DIAM = BRIDLE_DIAM_DESIGN_M   # m  — 2mm Dyneema bridle line
    bearing_offset = bridle_bearing_offset(ring_radii[end])   # apex of the bridle cone, derived from the top-ring radius

    SKY_ANCHOR_MASS = SKY_ANCHOR_MASS_KG # kg — small splice/knot, not the lifter itself
    CYAN_L0 = CYAN_L0_DESIGN             # m — bearing↔sky-anchor line (a cut rope length)
    CYAN_EA = BRIDLE_EA_DESIGN           # N  — same Dyneema as bridles
    CYAN_C_DAMP = CYAN_C_DAMP_N_S        # N·s/m — same critical fraction
    CYAN_DIAM = CYAN_DIAM_DESIGN_M       # m  — 3 mm Dyneema (carries lifter load)

    # Bearing slot (n_total-1) and sky anchor slot (n_total)
    bearing_gid = n_total - 1
    sky_anchor_gid = n_total

    nodes[bearing_gid] = BearingNode(bearing_gid, BEARING_MASS)
    nodes[sky_anchor_gid] = SkyAnchorNode(sky_anchor_gid, SKY_ANCHOR_MASS)

    bearing_pos0 = ring_pos[end] .+ bearing_offset .* shaft_dir
    # Sky anchor sits CYAN_L0 further along the shaft so the cyan line is at
    # rest length and pulls the bearing along +shaft_dir at frame 0 — that
    # plus symmetric bridles is what keeps the bearing on-axis.
    sky_anchor_pos0 = bearing_pos0 .+ CYAN_L0 .* shaft_dir

    # Bridles: bearing → hub-ring vertices (unchanged geometry)
    for j in 1:p.n_lines
        pa_attach = attachment_point(
            ring_pos[end], ring_radii[end], 0.0, j, p.n_lines, perp1, perp2
        )
        bridle_L0 = norm(bearing_pos0 .- pa_attach)
        push!(
            sub_segs,
            RopeSubSegment(
                SubSegmentEnd(bearing_gid, false, j),   # bearing end (lower)
                SubSegmentEnd(ring_ids[end], true, j),  # hub-vertex end (upper)
                bridle_L0,
                BRIDLE_EA,
                BRIDLE_C_DAMP,
                BRIDLE_DIAM,
            ),
        )
    end

    # Cyan line: single sub-segment, both ends non-ring (bearing → sky anchor).
    # line_idx is unused for non-ring ends; pick an arbitrary 1.
    push!(
        sub_segs,
        RopeSubSegment(
            SubSegmentEnd(bearing_gid, false, 1),    # bearing end (lower)
            SubSegmentEnd(sky_anchor_gid, false, 1),    # sky anchor end (upper)
            CYAN_L0,
            CYAN_EA,
            CYAN_C_DAMP,
            CYAN_DIAM,
        ),
    )

    # Initial kite position: design equilibrium = sky anchor design pos + lift line in lift_dir.
    # lift_dir is along the lifter elevation angle (p.lifter_elevation, already in radians).
    θ_lift_init = p.lifter_elevation
    lift_dir_init = [cos(θ_lift_init), 0.0, sin(θ_lift_init)]
    # Design lift line length — 25.0 m is the RotaryLifterParams default; we use
    # CYAN_L0 + bearing_offset (=11 m) to map sky_anchor_pos0 to its design coords,
    # then add the full lift line.  We don't have lift_device here, so we use a
    # reasonable default of 25 m and the caller can call update_kite_pos! after settle.
    kite_pos_init = sky_anchor_pos0 .+ 25.0 .* lift_dir_init

    sys = KiteTurbineSystem(
        nodes,
        sub_segs,
        ring_ids,
        rotor,
        kite,
        bearing_gid,
        sky_anchor_gid,
        n_ring,
        n_total,
        [zeros(3) for _ in 1:n_ring],
        Ref(false),                    # brake_engaged
        Ref(p.k_mppt),                # k_mppt_ref — live MPPT gain
        kite_pos_init,
        expansion_rotors,            # expansion rotors from caller
        copy(ring_radii),            # effective radii = nominal radii
        Ref(0.0),                    # ring_Do_top (populated by builder)
        Ref(0.05),                   # ring_toverD (populated by builder)
        Ref(1.0),                    # ring_aspect_ratio (populated by builder)
        Ref(0.5),                    # ring_Do_scale_exp (populated by builder; 0.5 = legacy √R)
        Ref(0.0),                    # ring_r_hub (populated by builder; 0 = fall back to p.trpt_hub_radius)
        Ref(Float64[]),              # ring_Do_per_ring (R7 closed-form sizes; empty = taper-law fallback)
        Ref(0.0),                    # ring_mass_total (populated by build_system_from_v10; T1)
        Ref(0.0),                    # ring_knuckle_mass (populated by build_system_from_v10; T1)
        Ref(MIN_TUBE_WALL_M),        # min_wall_m (mass + FoS wall floor; default 2 mm)
        falses(length(sub_segs)),    # broken_lines — rope break flags per sub-seg (2026-08-14)
        Ref(false),                  # any_broken — dirty latch for run_canonical_sim! early exit
        Ref(false),                  # breaks_enabled — set true only by run_canonical_sim! (real operation)
        Ref(0.0),                    # breaks_arm_s — detection armed at t >= this (2026-09-16 window-only ruling; 0.0 = from the start)
        trpt_seg_map(sub_segs, ring_ids),  # sub_seg_trpt_seg — precomputed TRPT-segment mapping
    )

    # ── Initial state vector (straight-line rope placement) ───────────────
    u0 = zeros(Float64, state_size(sys))
    for k in 1:n_ring
        gid = ring_ids[k]
        u0[(3 * (gid - 1) + 1):(3 * gid)] .= ring_pos[k]
    end

    for s in 1:n_seg
        ring_a_pos = ring_pos[s]
        ring_b_pos = ring_pos[s + 1]
        alpha_a = 0.0
        alpha_b = 0.0
        for j in 1:p.n_lines
            pa = attachment_point(
                ring_a_pos, ring_radii[s], alpha_a, j, p.n_lines, perp1, perp2
            )
            pb = attachment_point(
                ring_b_pos, ring_radii[s + 1], alpha_b, j, p.n_lines, perp1, perp2
            )
            for m in 1:ROPE_NODES_PER_LINE
                frac = m / ROPE_SUBSEGS
                gid = (s-1)*stride + 2 + (j-1)*ROPE_NODES_PER_LINE + (m-1)
                u0[(3 * (gid - 1) + 1):(3 * gid)] .= rope_helix_pos(pa, pb, frac)
            end
        end
    end

    # Bearing + sky anchor initial positions
    u0[(3 * (bearing_gid - 1) + 1):(3 * bearing_gid)] .= bearing_pos0
    u0[(3 * (sky_anchor_gid - 1) + 1):(3 * sky_anchor_gid)] .= sky_anchor_pos0

    return sys, u0
end

"""
    build_kite_turbine_system(p; kite_area, kite_mass, kite_tether_length)
        → (sys::KiteTurbineSystem, u0::Vector{Float64})

Constructs the KiteTurbineSystem and a starting state vector u0 with nodes
placed along the shaft axis (rope nodes linearly interpolated between rings).
u0 is suitable as initial conditions for the pre-solve settling step.

Ring geometry: linear taper from ground to hub, uniform axial spacing.
Uses the shared _build_kite_turbine_system_impl for all construction.
"""
function build_kite_turbine_system(
    p::SystemParams;
    kite_area::Float64=10.0,
    kite_mass::Float64=5.0,
    kite_tether_length::Float64=20.0,
    expansion_rotors::Vector{ExpansionRotorParams}=ExpansionRotorParams[],
    rotor_blade_hub_radius::Float64=0.0,  # main-rotor annulus inner tip (see impl)
    main_rotor_wind_factor::Float64=1.0,  # main (hub) rotor inflow multiplier
    main_rotor_bank_deg::Float64=0.0,     # main (hub) rotor blade bank (deg); 0.0 = planar
)
    n_seg = p.n_rings + 1
    r_top = p.trpt_hub_radius
    # Linear-taper bottom radius.  The rL_ratio-derived formula can go
    # NEGATIVE for large-hub genomes (r_top big, n_seg small) — a ring with
    # negative radius is unphysical and later hits (R/r_hub)^Do_scale_exp
    # with a fractional exponent (DomainError, 2026-08-24).  Clamp to the
    # decoder's r_bottom floor.  NOTE: this builder derives r_bot from
    # trpt_rL_ratio, NOT the genome's r_bottom (x6) — see DECISIONS
    # [2026-08-24] geometry-consistency finding.
    r_bot = max(2.0 * p.tether_length * p.trpt_rL_ratio / n_seg - r_top, 0.1)

    ring_radii = Vector{Float64}(undef, n_seg + 1)
    ring_radii[1] = r_bot
    for k in 1:p.n_rings
        frac = (k - 0.5) / n_seg
        ring_radii[k + 1] = r_bot + frac * (r_top - r_bot)
    end
    ring_radii[n_seg + 1] = r_top

    seg_len_0 = p.tether_length / n_seg
    seg_lengths = fill(seg_len_0, n_seg)

    return _build_kite_turbine_system_impl(
        p,
        ring_radii,
        seg_lengths;
        kite_area=kite_area,
        kite_mass=kite_mass,
        kite_tether_length=kite_tether_length,
        expansion_rotors=expansion_rotors,
        rotor_blade_hub_radius=rotor_blade_hub_radius,
        main_rotor_wind_factor=main_rotor_wind_factor,
        main_rotor_bank_deg=main_rotor_bank_deg,
    )
end

"""
    build_kite_turbine_system_v5(p, target_Lr, r_bottom; ...) → (sys, u0)

Constructs the KiteTurbineSystem using v5 constant-L/r non-uniform ring spacing
from ring_spacing_v4().  Supports arbitrary n_lines (specifically 8 for the
optimized octagon geometry).

Differences from build_kite_turbine_system():
  - Ring positions/radii computed by ring_spacing_v4 (non-uniform axial spacing)
  - n_rings is an output of ring_spacing_v4, not a SystemParams field
  - Segment natural lengths are non-uniform (derived from z_positions)
  - Uses stride = 1 + p.n_lines * ROPE_NODES_PER_LINE (generalises to any n_lines)
"""
function build_kite_turbine_system_v5(
    p::SystemParams,
    target_Lr::Float64,
    r_bottom::Float64;
    density_profile::Float64=0.0,
    taper_start_z::Float64=0.0,  # transmission-cylinder length (0 = full cone)
    harvest_length::Float64=0.0,  # harvest-cylinder length at r_hub (top rotors)
    kite_area::Float64=10.0,
    kite_mass::Float64=5.0,
    kite_tether_length::Float64=20.0,
    expansion_rotors::Vector{ExpansionRotorParams}=ExpansionRotorParams[],
    rotor_blade_hub_radius::Float64=0.0,  # main-rotor annulus inner tip (see impl)
    main_rotor_wind_factor::Float64=1.0,  # main (hub) rotor inflow multiplier
    main_rotor_bank_deg::Float64=0.0,     # main (hub) rotor blade bank (deg); 0.0 = planar
)
    z_positions, ring_radii_computed, n_rings_computed = ring_spacing_v5(
        p.trpt_hub_radius,
        r_bottom,
        p.tether_length,
        target_Lr,
        taper_start_z,
        harvest_length;
        density_profile=density_profile,
    )

    seg_lengths = diff(z_positions)
    for i in eachindex(seg_lengths)
        seg_lengths[i] = max(seg_lengths[i], 1e-6)
    end

    return _build_kite_turbine_system_impl(
        p,
        ring_radii_computed,
        seg_lengths;
        kite_area=kite_area,
        kite_mass=kite_mass,
        kite_tether_length=kite_tether_length,
        expansion_rotors=expansion_rotors,
        rotor_blade_hub_radius=rotor_blade_hub_radius,
        main_rotor_wind_factor=main_rotor_wind_factor,
        main_rotor_bank_deg=main_rotor_bank_deg,
    )
end

"""
    stable_dt_for_system(sys, p; dt_ref=4e-5, L_ref=0.5, margin=1.5) → Float64

Stable semi-implicit-Euler time step for the built system's shortest TRPT
sub-segment.  The canonical dt_ref=4e-5 is calibrated for L_ref=0.5 m sub-segs
(ω_max ≈ 20 000 rad/s, see settle_to_equilibrium); the geometric taper
(`ring_spacing_v4`) can produce much shorter ground-end sub-segs whose higher
natural frequency ω_max ∝ 1/√L₀ exceeds the stability limit at dt_ref and NaNs
the rope positions.  dt is scaled by √(Lmin/L_ref) with a safety `margin`, and
clamped to dt_ref (never above the calibrated ceiling).

Replaces the old `n_lines >= 8 → 1e-5` heuristic, which keyed off line count
instead of the actual shortest segment — a 6-line design with a steep taper can
still destabilise, while an 8-line design with long segments was needlessly
slowed 4×.  (Build-geometry audit 2026-08-24.)
"""
function stable_dt_for_system(
    sys::KiteTurbineSystem,
    p::SystemParams;
    dt_ref::Float64=4e-5,
    L_ref::Float64=0.5,
    margin::Float64=1.5,
)
    Lmin = Inf
    for ss in sys.sub_segs
        Lmin = min(Lmin, ss.length_0)
    end
    if !isfinite(Lmin) || Lmin <= 0.0
        return dt_ref / margin   # degenerate geometry — conservative fallback
    end
    return min(dt_ref, dt_ref * sqrt(Lmin / L_ref) / margin)
end

"""
    settle_to_equilibrium(sys, u0, p; n_steps, dt) → Vector{Float64}

Explicit damped integrator that lets rope nodes sag under gravity without the
stiffness penalty of a general-purpose ODE solver.

Algorithm: semi-implicit Euler + per-step velocity kill at rate `damp`.
Stability condition for the highest natural frequency ω_max:
    (1 + ω_max·dt) · damp < 1
With ω_max ≈ 20 000 rad/s (100 GPa Dyneema, 3 mm, 0.5 m sub-segs),
dt = 4e-5 s → ω_max·dt = 0.8, so we need damp < 1/1.8 ≈ 0.56. Using 0.05.
After 4 000 steps (0.16 s simulated) the gravity-driven sag (~0.1 mm) is
fully resolved; high-frequency oscillations are damped out in ~5 steps.
"""
function settle_to_equilibrium(
    sys::KiteTurbineSystem,
    u0::Vector{Float64},
    p::SystemParams;
    lift_device::Union{Nothing, LiftDevice}=nothing,
    wind_fn::Union{Nothing, Function}=nothing,
    n_steps::Int=4_000,
    dt::Float64=4e-5,
    damp::Float64=0.05,   # per-step velocity kill; stability needs damp < 1/(1+ω_max·dt) ≈ 0.56 (see docstring)
    # Active back-line winch (WP3, 2026-12-04): carried through the settle
    # with its loops LIVE — the drum regulates to the design tension, keeping
    # the back line's compliance so the settle lands on the taut branch.
    backline::Union{Nothing, BacklineModel}=nothing,
)
    # Auto-adjust dt to the SHORTEST sub-segment actually built (2026-08-24,
    # build-geometry audit): the geometric taper (ring_spacing_v4) can produce
    # ground-end sub-segs far shorter than the canonical 0.5 m, whose higher
    # natural frequency ω_max ∝ 1/√L₀ exceeds the semi-implicit Euler stability
    # limit at dt=4e-5 and NaNs the rope positions.  Keying off n_lines ≥ 8 was
    # wrong: a 6-line design with a steep taper still destabilises, and an
    # 8-line design with long segments is needlessly slowed 4×.
    local dt_use = min(dt, stable_dt_for_system(sys, p))
    local n_use = round(Int, n_steps * dt / dt_use)  # preserve simulated time
    u = copy(u0)
    N = sys.n_total
    Nr = sys.n_ring
    du = zeros(Float64, length(u))
    # Bug B (2026-12-04): snap the lift kite to the lift line length before the
    # relaxation loop.  The builder places it 25.0 m from the sky anchor
    # regardless of lift_device.line_length; for L_lift > 25 m the lift line
    # would enter the settle slack (T_lift = 0) and the sky anchor free-falls
    # while update_kite_pos! relaxes over TAU_RELAX_S.  dt = 0.0 snaps, so at
    # the 5 kW anchor (L_lift = 25 m) this is bit-identical to the builder init.
    if lift_device !== nothing
        update_kite_pos!(sys, u, lift_device, p, 0.0)
    end
    # Cut the bridles for the design preload (2026-09-13): the builder cuts them
    # to the bare design gap, which is zero strain, so the cone can never carry
    # the lift however correct the geometry is.
    apply_design_bridle_preload!(sys, u0, p, lift_device)
    wind_zero = wind_fn === nothing ? (pos, t) -> zeros(3) : wind_fn
    ode_params =
        lift_device === nothing ? (sys, p, wind_zero) : (sys, p, wind_zero, lift_device)
    ode_params = with_backline(ode_params, backline)

    for _ in 1:n_use
        fill!(du, 0.0)
        # The active winch steps its loops when dt > 0: during the settle the
        # drum regulates T_el → T_set (the design tension), so the back line
        # keeps the bungee's compliance instead of pinning the anchor on the
        # stiff Dyneema — the settle finds the SAME taut operating point the
        # passive machine flies.  The legacy path passes no dt and is
        # bit-identical.
        if backline isa ActiveWinchBackline
            multibody_ode!(du, u, ode_params, 0.0, dt_use)
        else
            multibody_ode!(du, u, ode_params, 0.0)
        end

        # Semi-implicit Euler: velocities first, then positions
        @views u[(3N + 1):6N] .+= dt_use .* du[(3N + 1):6N]
        @views u[1:3N] .+= dt_use .* u[(3N + 1):6N]
        @views u[(6N + Nr + 1):(6N + 2Nr)] .+= dt_use .* du[(6N + Nr + 1):(6N + 2Nr)]
        @views u[(6N + 1):(6N + Nr)] .+= dt_use .* u[(6N + Nr + 1):(6N + 2Nr)]

        # Kill high-frequency oscillations (dt-scaled)
        _drate = -log(max(damp, 1e-10)) / 4e-5
        _dretain = exp(-_drate * dt_use)
        @views u[(3N + 1):6N] .*= _dretain
        @views u[(6N + Nr + 1):(6N + 2Nr)] .*= _dretain

        # Enforce fixed ground node
        u[1:3] .= 0.0
        u[(3N + 1):(3N + 3)] .= 0.0
        u[6N + 1] = 0.0
        u[6N + Nr + 1] = 0.0
    end
    # Final velocity zero: rope nodes retain an O(dt·F/m/(1-damp)) equilibrium
    # velocity that can cause c_damp·vel_proj torque residuals at the next call.
    # Zero it here so callers can build exact torsional equilibria.
    @views u[(3N + 1):6N] .= 0.0
    return u
end

"""
    set_orbital_velocities!(u, sys, p)

Initialise every rope-node translational velocity to its expected orbital velocity —
the velocity it would have if it perfectly tracked the rotation of its two bounding rings.

For ring k spinning at ω_k with attachment-point angle φ = α_k + (j-1)·2π/n_lines:
  v_att_k = ω_k · R_k · (−sin(φ)·pp1 + cos(φ)·pp2)

The rope node at sub_idx/4 of the way between rings a and b interpolates linearly:
  v_orbital = (1 − frac)·v_att_a + frac·v_att_b

Call this once AFTER the equilibrium init so that the simulation starts with
rope nodes already moving at the correct tangential speed (no impulsive loading
on the first step).
"""
function set_orbital_velocities!(
    u::Vector{Float64}, sys::KiteTurbineSystem, p::SystemParams
)
    N = sys.n_total
    Nr = sys.n_ring
    hub_gid = sys.rotor.node_id
    hub_posv = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]

    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    pp1, pp2 = _tilted_ring_basis(u, sys, hub_gid, hub_ri)

    alpha = @view u[(6N + 1):(6N + Nr)]
    omega = @view u[(6N + Nr + 1):(6N + 2Nr)]

    for node in sys.nodes
        node isa RopeNode || continue
        gid = node.id
        s = node.seg_idx
        j = node.line_idx
        frac = node.sub_idx / ROPE_SUBSEGS

        na = sys.nodes[sys.ring_ids[s]]::RingNode
        nb = sys.nodes[sys.ring_ids[s + 1]]::RingNode
        ri_a = na.ring_idx
        ri_b = nb.ring_idx
        φ_a = alpha[ri_a] + (j - 1) * (2π / p.n_lines)
        φ_b = alpha[ri_b] + (j - 1) * (2π / p.n_lines)
        v_a = omega[ri_a] * na.radius * (-sin(φ_a) .* pp1 .+ cos(φ_a) .* pp2)
        v_b = omega[ri_b] * nb.radius * (-sin(φ_b) .* pp1 .+ cos(φ_b) .* pp2)

        bv = 3N + 3*(gid - 1) + 1
        u[bv:(bv + 2)] .= (1.0 - frac) .* v_a .+ frac .* v_b
    end
end

"""
    orbital_damp_rope_velocities!(u, sys, p, lin_damp, dt)

Apply oscillation-damping to rope nodes while preserving their orbital velocity.

For each rope node the velocity is split into:
  v = v_orbital  +  v_oscillatory

Only the oscillatory component is multiplied by `lin_damp`; the orbital part is
left unchanged.  Ring-node translational velocities are killed uniformly with
`lin_damp` (ring centres should not drift).

This replaces the flat `u[3N+1:6N] .*= lin_damp` in the simulation loop, which
suppressed orbital rotation (requiring O(1e5) m/s² of force to sustain it) and
caused the hub to decelerate and reverse despite positive aero torque.
"""
function orbital_damp_rope_velocities!(
    u::Vector{Float64},
    sys::KiteTurbineSystem,
    p::SystemParams,
    lin_damp::Float64,
    dt::Float64,
)
    N = sys.n_total
    Nr = sys.n_ring
    hub_gid = sys.rotor.node_id
    hub_posw = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]

    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    pp1, pp2 = _tilted_ring_basis(u, sys, hub_gid, hub_ri)

    alpha = @view u[(6N + 1):(6N + Nr)]
    omega = @view u[(6N + Nr + 1):(6N + 2Nr)]

    # ── Ring nodes: NO artificial translational damping ─────────────────────
    # In the real system ring centres are constrained only by rope geometry —
    # nothing in the sky damps transverse motion.  Artificial damping here
    # suppresses genuine wobbles, resonances, and lateral ring oscillations
    # that are the suspected mechanism behind real-world TRPT collapses and
    # over-twist events observed in flight.  All rings (including hub) are
    # free to translate in all directions; the ropes provide the only physical
    # restoring force.  Ground ring position is zeroed explicitly below.

    # ── Rope nodes: damp only oscillatory component ─────────────────────────
    for node in sys.nodes
        node isa RopeNode || continue
        gid = node.id
        s = node.seg_idx
        j = node.line_idx
        frac = node.sub_idx / ROPE_SUBSEGS

        na = sys.nodes[sys.ring_ids[s]]::RingNode
        nb = sys.nodes[sys.ring_ids[s + 1]]::RingNode
        ri_a = na.ring_idx
        ri_b = nb.ring_idx
        # ── NaN/Inf guard: expansion-force destabilisation can drive α, ω → ±Inf.
        #     When this happens the simulation has lost physical meaning — skip
        #     the orbital damping for this rope node rather than crashing on
        #     sin(Inf).  The instability will be visible in the dashboard as
        #     rings flying apart, which is the correct diagnostic signal.
        φ_a = alpha[ri_a] + (j - 1) * (2π / p.n_lines)
        φ_b = alpha[ri_b] + (j - 1) * (2π / p.n_lines)
        if isfinite(φ_a) && isfinite(φ_b) && isfinite(omega[ri_a]) && isfinite(omega[ri_b])
            v_a = omega[ri_a] * na.radius * (-sin(φ_a) .* pp1 .+ cos(φ_a) .* pp2)
            v_b = omega[ri_b] * nb.radius * (-sin(φ_b) .* pp1 .+ cos(φ_b) .* pp2)
            v_orbital = (1.0 - frac) .* v_a .+ frac .* v_b

            bv = 3N + 3*(gid - 1) + 1
            v_osc = @view(u[bv:(bv + 2)]) .- v_orbital
            # dt-scaled retention: lin_damp was calibrated at dt=4e-5.
            # For any dt, retention = exp(-rate * dt) where
            # rate = -log(lin_damp) / 4e-5 gives dt-independent damping.
            _rate = -log(max(lin_damp, 1e-10)) / 4e-5
            _retain = exp(-_rate * dt)
            u[bv:(bv + 2)] .= v_orbital .+ _retain .* v_osc
        end
    end
end

"""
    simulate(sys, u0, p, wind_fn; n_steps, dt, lin_damp, ang_damp, bearing_tr_damp) → Vector{Float64}

Explicit semi-implicit Euler integrator with wind loading.
Same stability guarantee as `settle_to_equilibrium` but drives the full
aero + generator dynamics so angular velocity can evolve naturally.

`ang_damp = 1.0` (default) means no angular velocity kill per step —
the hub is free to spin up or down under the net torque balance.
`lin_damp = 0.05` keeps rope oscillations damped without stopping the physics.

`bearing_tr_damp = 0.99994` damps the bearing's velocity component
transverse to the shaft axis (i.e. the off-axis precession velocity).
The along-shaft component is untouched so the bearing can rise and fall freely.

**Physical justification:** The bearing assembly is a free particle in the
air, held in position only by tether lines (cyan line below, bridles above,
back line via sky anchor).  Several small real-world dissipation mechanisms
damp transverse (off-axis) oscillations that the ODE does not model:
aerodynamic drag on the fitting hardware and attachment knots, viscoelastic
damping in the line material (Dyneema creep and hysteresis), and gyroscopic
stabilisation from the spinning rotor above resisting lateral excitation.
Without any transverse dissipation the simulated bearing is an ideal free
particle that can precess indefinitely under asymmetric bridle loading
# (e.g. during pitch depower when ring deceleration makes bridle tensions unequal).
The default corresponds to an e-folding time of ~0.7 s for transverse
motion — consistent with observed line-system damping and gentle enough to
preserve all physically meaningful dynamics.
"""
function simulate(
    sys::KiteTurbineSystem,
    u0::Vector{Float64},
    p::SystemParams,
    wind_fn::Function;
    lift_device::Union{Nothing, LiftDevice}=nothing,
    n_steps::Int=50_000,
    dt::Float64=4e-5,
    lin_damp::Float64=0.05,
    ang_damp::Float64=1.0,        # transverse bearing damping; ~0.7 s e-folding (see docstring)
    bearing_tr_damp::Float64=0.99994,
    backline::Union{Nothing, BacklineModel}=nothing,
)
    u = copy(u0)
    N = sys.n_total
    Nr = sys.n_ring
    du = zeros(Float64, length(u))
    t = 0.0
    if backline isa ActiveWinchBackline && !backline.handoff_done
        initialize_active_winch!(backline, u, sys, p, lift_device, wind_fn)
    end
    ode_params =
        lift_device === nothing ? (sys, p, wind_fn) : (sys, p, wind_fn, lift_device)
    ode_params = with_backline(ode_params, backline)

    β0 = p.elevation_angle
    sd0 = [cos(β0), 0.0, sin(β0)]   # design shaft direction (fallback)
    bgid = sys.bearing_id
    hub_gid = sys.rotor.node_id
    b_iv = 3N + 3*(bgid-1) + 1       # first velocity index of bearing in u

    for _ in 1:n_steps
        fill!(du, 0.0)
        multibody_ode!(du, u, ode_params, t, dt)
        t += dt

        @views u[(3N + 1):6N] .+= dt .* du[(3N + 1):6N]
        @views u[1:3N] .+= dt .* u[(3N + 1):6N]
        @views u[(6N + Nr + 1):(6N + 2Nr)] .+= dt .* du[(6N + Nr + 1):(6N + 2Nr)]
        @views u[(6N + 1):(6N + Nr)] .+= dt .* u[(6N + Nr + 1):(6N + 2Nr)]

        orbital_damp_rope_velocities!(u, sys, p, lin_damp, dt)
        @views u[(6N + Nr + 1):(6N + 2Nr)] .*= ang_damp

        # Bearing transverse damping: damp only the velocity component perpendicular
        # to the shaft axis.  The axial component (rise/fall during pitch depower) is free.
        hp = @view u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
        hp_m = norm(hp)
        sd = hp_m > 0.1 ? hp ./ hp_m : sd0
        vbx, vby, vbz = u[b_iv], u[b_iv + 1], u[b_iv + 2]
        v_ax_s = vbx*sd[1] + vby*sd[2] + vbz*sd[3]   # scalar dot product
        _bdrate = -log(max(bearing_tr_damp, 1e-10)) / 4e-5
        _bdretain = exp(-_bdrate * dt)
        u[b_iv] = v_ax_s*sd[1] + _bdretain*(vbx - v_ax_s*sd[1])
        u[b_iv + 1] = v_ax_s*sd[2] + _bdretain*(vby - v_ax_s*sd[2])
        u[b_iv + 2] = v_ax_s*sd[3] + _bdretain*(vbz - v_ax_s*sd[3])

        u[1:3] .= 0.0   # ground ring centre stays at origin
        u[(3N + 1):(3N + 3)] .= 0.0   # ground ring translational velocity = 0
        # alpha[1] and omega[1] evolve freely — ground ring IS the generator input shaft
    end
    return u
end

"""
    design_preload_from_sky_anchor(p, lift_device; bearing_offset, cyan_L0) → T_cyan

Solve the 3-force balance at the sky anchor node to find the design cyan-line tension.

Sky anchor equilibrium:  F_lift + T_back·back_dir + T_cyan·cyan_dir + W_sky = 0

Solves the 2×2 (x, z) linear system for [T_back; T_cyan] given:
- F_lift from lift_force_steady at design wind speed
- Sky anchor position: (tether_length + bearing_offset + cyan_L0) along shaft
- Back anchor position: (tether_length·cos β + back_anchor_fwd_x, 0, 0)
- Bearing position: (tether_length + bearing_offset) along shaft

Returns T_cyan (clamped to ≥ 0).
"""
function design_preload_from_sky_anchor(
    p::SystemParams,
    lift_device::LiftDevice;
    bearing_offset::Float64,  # required: derive via bridle_bearing_offset(r_top), no default
    cyan_L0::Float64=CYAN_L0_DESIGN,
    m_sky::Float64=0.3,
)
    β = p.elevation_angle
    shaft_dir = [cos(β), 0.0, sin(β)]

    bearing_pos = (p.tether_length + bearing_offset) .* shaft_dir
    sky_pos = (p.tether_length + bearing_offset + cyan_L0) .* shaft_dir
    back_ax = p.tether_length * cos(β) + scaled_back_anchor_fwd_x(p)
    back_pos = [back_ax, 0.0, 0.0]

    back_dir = normalize(back_pos .- sky_pos)
    cyan_dir = normalize(bearing_pos .- sky_pos)   # ≈ –shaft_dir

    _, T_lift, el_deg = lift_force_steady(lift_device, p.rho, p.v_wind_ref, p)
    el = deg2rad(el_deg)

    # T_back·back_dir + T_cyan·cyan_dir = –F_lift + W_sky_upward
    A = [
        back_dir[1] cyan_dir[1];
        back_dir[3] cyan_dir[3]
    ]
    rhs = [
        -T_lift * cos(el);
        -T_lift * sin(el) + m_sky * 9.81
    ]
    sol = A \ rhs
    return max(sol[2], 0.0)
end

"""
    settle_parasitic_drag_power(sys, p, ω, u) → Float64

Parasitic drag power (W) at rotation speed ω for the settle's equilibrium
scan.  Scalar midpoint approximation of the same terms the ODE applies:
tether line drag (cylinder-in-crossflow, TRPT curvature factor 0.5) and
ring beam drag (skin friction + axial crossflow).  Expansion profile drag
is NOT included — `expansion_rotor_forces()` already nets it, and adding
it here double-counts (see objective_v6.jl physics note).

Proposal: docs/plans/2026-08-13-settle-drag-alignment.md
"""
function settle_parasitic_drag_power(
    sys::KiteTurbineSystem, p::SystemParams, ω::Float64, u::Vector{Float64}
)
    (ω <= 0.0) && return 0.0
    rho = p.rho
    nu = 1.5e-5  # kinematic viscosity of air (m²/s)

    # ── Physical line count ──────────────────────────────────────────────
    # 2026-08-24 (geometry audit): the old loop looked for sub-segments whose
    # BOTH ends are rings — but TRPT sub-segs are ring→rope→…→ring, so there are
    # none and n_lines was always 1 (6× drag under-count).  Use the params count.
    n_lines = p.n_lines

    # Ring node radii + positions in ground→hub order
    n_rings = length(sys.ring_ids)
    radii = [sys.nodes[sys.ring_ids[i]].radius for i in 1:n_rings]
    pos = [u[(3 * (sys.ring_ids[i] - 1) + 1):(3 * sys.ring_ids[i])] for i in 1:n_rings]

    # ── 1. Tether line drag ───────────────────────────────────────────────
    # The line runs mostly AXIAL (along the shaft), so its tangential velocity
    # ω·r_mid is PERPENDICULAR to the line — the full tangential velocity is the
    # drag-inducing v_perp (matches tether_drag_force's perpendicular-only drag).
    # The old "curvature factor 0.5" halved this ad hoc and disagreed with the
    # ODE; removed for consistency (2026-08-24).
    P_tether = 0.0
    for si in 1:(n_rings - 1)
        L = norm(pos[si + 1] - pos[si])
        r_mid = (radii[si] + radii[si + 1]) / 2
        v_t = ω * r_mid
        P_seg = 0.5 * rho * tether_drag_cd() * p.tether_diameter * L * v_t^3
        P_tether += n_lines * P_seg
    end

    # ── 2. Ring beam drag (skin friction + axial crossflow) ──────────────
    v_axial = p.v_wind_ref * cos(p.elevation_angle)
    P_beam = 0.0
    for ri in 2:(n_rings - 1)  # skip ground ring and hub ring
        R = radii[ri]
        # Single authority (R7, 2026-09-10): solved per-ring section when wired,
        # else the legacy taper law / √R fallback.  Shared with the ODE drag and
        # the FEA so all three see the same tube.
        Do = ring_Do_at(sys, ri, R, p)
        L_beam = 2.0 * R * sin(π / n_lines)
        v_t = ω * R
        # Skin friction (tangential flow along beam)
        wetted_perim = π * Do * 1.2
        surface_area = wetted_perim * L_beam
        Re = v_t * L_beam / nu
        Cf = 0.027 / Re^(1.0 / 7)
        P_skin = 0.5 * rho * v_t^2 * surface_area * Cf * v_t
        # Axial crossflow (wind hits beam broadside)
        P_axial = 0.5 * rho * 0.3 * Do * L_beam * v_axial^3
        P_beam += n_lines * (P_skin + P_axial)
    end

    return P_tether + P_beam
end

"""
    settle_aero_power(sys::KiteTurbineSystem, p::SystemParams, w::Float64, v_mag::Float64) -> Float64

Aerodynamic power (hub + expansion rotors) at shaft speed `w` (rad/s) and
freestream wind `v_mag` (m/s), with the per-rotor wake de-rate applied
(2026-09-02).  The hub rotor sees `v_mag · sys.rotor.wind_factor` and each
expansion rotor sees `v_mag · er.wind_factor`, matching `ring_forces.jl`.  The
cold-start settle scan uses this so a multi-rotor machine starts at its blocked
equilibrium instead of overshooting and then decaying in the ODE (the island-3
settle-gap mechanism).
"""
function settle_aero_power(
    sys::KiteTurbineSystem, p::SystemParams, w::Float64, v_mag::Float64
)::Float64
    # Hub rotor — de-rate by the main rotor's wind factor (0.85^(1/3) when it is
    # downstream of a lower rotor, 1.0 otherwise).
    v_hub = v_mag * sys.rotor.wind_factor
    lambda = w * sys.rotor.radius / v_hub
    P_hub =
        0.5 *
        p.rho *
        v_hub^3 *
        π *
        (sys.rotor.radius^2 - sys.rotor.blade_hub_radius^2) *
        BEM.cp_ode(p.n_lines, lambda) *
        cos(p.elevation_angle)^2.65 *
        # Bank derate, measured 2026-10-01.  This MUST match the ODE disc branch in
        # ring_forces.jl, or the settle scan and the ODE find different equilibria
        # (test_settle_drag_alignment).
        cosd(sys.rotor.bank_angle_deg)^2.65
    # Expansion rotors — each de-rated by its own wind factor (the lowest,
    # upstream rotor keeps 1.0).  The disc authority `disc_rotor_forces`
    # carries both the cos(elev)^2.65 and cos(bank)^2.65 power derates,
    # matching the main rotor and the ODE loop in ring_forces.jl.
    P_exp = 0.0
    for er in sys.expansion_rotors
        v_er = v_mag * er.wind_factor
        r_nom = (sys.nodes[sys.ring_ids[er.ring_idx]]::RingNode).radius
        _, tau_er = disc_rotor_forces(er, p, p.rho, v_er, w, r_nom, p.elevation_angle)
        P_exp += tau_er * w
    end
    return P_hub + P_exp
end

"""
    _back_from_circle_intersection(c1, c2; ra, rb, ea) -> (x, z) or nothing

Upper intersection of a circle of radius `ra` about `c1` with one of radius `rb`
about `c2`, both in the (x, z) plane, or `nothing` when they do not meet.

The two lines bounding the sky anchor are both cut lengths, so the anchor's
design position is where their circles cross:

  * the BACK LINE: centred on the ground anchor, radius = its rest length;
  * the CYAN LINE: centred on the lift bearing, radius = `CYAN_L0_DESIGN`.

The upper intersection is the physical one (the lower sits below ground).  This
is a closed form, chosen over a root-finder (Rod, 2026-09-20): the earlier note
that "the taut balance needs the sky anchor's actual settled position, which is
what the static equilibrium solver exists to produce" is unnecessarily
pessimistic — the intersection reproduces the 2026-09-19 settled position to
6.4 mm (`scratch/probe_circle_intersect.jl`).  `ea` is the relative slack on the
separation test, which is what lets a tangent or missing pair return `nothing`
instead of a NaN from `sqrt` of a negative.
"""
function _back_from_circle_intersection(
    c1::AbstractVector, c2::AbstractVector; ra::Float64, rb::Float64, ea::Float64=1e-9
)::Union{Nothing, NTuple{2, Float64}}
    (ra > 0.0 && rb > 0.0) ||
        error("_back_from_circle_intersection: radii must be positive")
    d = hypot(c2[1] - c1[1], c2[2] - c1[2])
    (d < 1e-12 || d > (1.0 + ea) * (ra + rb) || d < (1.0 - ea) * abs(ra - rb)) &&
        return nothing
    a = (ra^2 - rb^2 + d^2) / (2d)
    h2 = ra^2 - a^2
    h2 < 0.0 && return nothing
    h = sqrt(h2)
    ux = (c2[1] - c1[1]) / d
    uz = (c2[2] - c1[2]) / d
    # Base point on the centre line, then step `h` along the perpendicular.
    ax = c1[1] + a * ux
    az = c1[2] + a * uz
    p1 = (ax - h * uz, az + h * ux)
    p2 = (ax + h * uz, az - h * ux)
    return p1[2] >= p2[2] ? p1 : p2
end

"""
    _design_lift_chain_geometry(sys, p, hub_pos) -> (bearing_pos, sky_pos)

The design placement of the lift bearing and sky anchor for a top ring at
`hub_pos`, both on the shaft axis.

Used by the design preload path, which is given only a hub position and must
recover the load-path geometry from it.  The caller must pass the OPERATING hub
position — the placement `trpt_matched_place` contracts to — not the raw rigid
placement, or the split is evaluated at a geometry the machine never occupies
(measured 2026-09-20: raw gives 172/390 N, the placed hub gives 223/364 N, and
the settled equilibrium is 282/284 N).
"""
function _design_lift_chain_geometry(
    sys::KiteTurbineSystem, p::SystemParams, hub_pos::AbstractVector
)
    β = p.elevation_angle
    sh = [cos(β), 0.0, sin(β)]
    hub_gid = sys.rotor.node_id
    # RESTING radius — the cone does not move because the top rotor is banked
    # (Rod, 2026-09-15).  See the note in `lift_chain_design`.
    bo = bridle_bearing_offset((sys.nodes[hub_gid]::RingNode).radius)
    bearing_pos = hub_pos .+ bo .* sh
    return bearing_pos, bearing_pos .+ CYAN_L0_DESIGN .* sh
end

"""
    back_line_design_length(p, bearing_pos, sh) -> Float64

Design rest length (m) of the back line: the ground anchor to the DESIGN sky
anchor, which sits `bridle_bearing_offset + CYAN_L0_DESIGN` along the shaft from
the top ring.  This is the CUT length of the physical line, so it is built from
the design shaft, not from wherever the bowed rig puts the anchor.
"""
function back_line_design_length(
    p::SystemParams, bearing_pos::AbstractVector, sh::AbstractVector
)
    back_ax = p.tether_length * cos(p.elevation_angle) + scaled_back_anchor_fwd_x(p)
    design_sky = bearing_pos .+ CYAN_L0_DESIGN .* sh
    return hypot(design_sky[1] - back_ax, design_sky[3])
end

"""
    _sky_anchor_design_pos(p, bearing_pos) -> (sky_pos, back_dir)

Design position of the sky anchor and the resulting unit vector to the ground
back anchor.

The design point sits on BOTH lines' cut lengths, so the sky anchor is the upper
intersection of the back-line and cyan-line circles.  Both are treated as rigid
at their rest lengths here: at the design point the line is on its hard stop
(bungee fully extended, Dyneema taut), so the small operating stretch is not a
design geometry input.

The circle data are the same for every caller — this is the ONE authority, so
`lift_chain_design`'s split and the preload cannot drift.  The back-line radius
is its cut length, built from the sky anchor's position on the DESIGN shaft; it
does not move when the rig bows under load (the anchor does).
"""
function _sky_anchor_design_pos(p::SystemParams, bearing_pos::AbstractVector)
    β = p.elevation_angle
    sh = [cos(β), 0.0, sin(β)]
    back_ax = p.tether_length * cos(β) + scaled_back_anchor_fwd_x(p)
    back_L0 = back_line_design_length(p, bearing_pos, sh)

    hit = _back_from_circle_intersection(
        [back_ax, 0.0],
        [bearing_pos[1], bearing_pos[3]];
        ra=back_L0,
        rb=CYAN_L0_DESIGN,
        ea=1e-6,
    )
    # A non-intersection, or an intersection below the ground plane, is degenerate
    # geometry rather than a physical state: fall back to the rigid placement the
    # builder uses rather than inventing a position.
    sky = if hit === nothing || hit[2] <= 0.0
        bearing_pos .+ CYAN_L0_DESIGN .* sh
    else
        [hit[1], 0.0, hit[2]]
    end
    back_dir = normalize([back_ax, 0.0, 0.0] .- sky)
    return sky, back_dir
end

"""
    _sky_anchor_taut_split(cyan_dir, back_dir, lift_dir, T_lift, m_sky) -> (T_back, T_cyan)

The 2x2 sky-anchor balance with the back line TAUT (Rod, 2026-09-15 ruling),
solved in the (x, z) plane:

    T_back·back_dir + T_cyan·cyan_dir = −T_lift·lift_dir + [0, 0, m_sky·g]

`T_cyan` and `T_back` are the two unknowns; the y components vanish (the rig is
symmetric about y = 0).  Returns them in that order so the caller can pick the
dominant, back-line-carrying branch.

A non-positive `T_back` means the back line would have to push, i.e. it is slack
at this geometry: the caller must then fall back to the cyan-only projection.
This function does not clamp — `physics-topology.md` §6 forbids silently turning
an unreachable balance into a plausible-looking one.
"""
function _sky_anchor_taut_split(
    cyan_dir::AbstractVector,
    back_dir::AbstractVector,
    lift_dir::AbstractVector,
    T_lift::Float64,
    m_sky::Float64,
)
    A = [back_dir[1] cyan_dir[1]; back_dir[3] cyan_dir[3]]
    rhs = [-T_lift * lift_dir[1]; -T_lift * lift_dir[3] + m_sky * 9.81]
    sol = A \ rhs
    return sol[1], sol[2]
end

"""
    lift_chain_design(sys, p, lift_device, hub_pos; omega_eq, bearing_pos, sky_pos)
        -> NamedTuple

Closed-form load split of the lift chain at the design point, from the two static
sections (Rod 2026-09-13).

Orientation (verified against `src/ring_forces.jl:209-215`, not assumed):

    ŝ        = unit ground→main-rotor = [cos β, 0, sin β]   ("up-shaft")
    thrust   acts along +ŝ (downwind; the hub is downwind of the ground station)
    bridles  pull the main rotor +ŝ and the lift bearing −ŝ
    gravity  axial component = −W·sin β

    Section A — the lift bearing alone:
        n·T_b·cos θ  =  T_cyan·(cyan_dir·ŝ) − W_bearing·sin β
    Section B — cut the TRPT just below the main rotor:
        T_top  =  T_thrust + n·T_b·cos θ − W_rotor·sin β

THE BACK LINE IS TAUT AT THE DESIGN POINT (Rod, 2026-09-15 ruling).  The sky
anchor's (x, z) balance is therefore solved as a 2x2 for `(T_back, T_cyan)`
rather than projecting the whole lift onto the cyan line.  The earlier SLACK
projection (and the 2026-09-13 decision that encoded it) is superseded: it
over-predicted `T_cyan` by 73 % (388.3 N where the balance gives 245.5 N) and
`T_top` by 188 N.

The anchor position is the geometry the two cut lines actually define: the upper
intersection of the back-line and cyan-line circles (`_sky_anchor_design_pos`).
At the operating equilibrium this reproduces the settled anchor to 6.4 mm, so the
split it yields (245.5 N cyan / 320.2 N back) matches the ODE's measured
252.5 N / 313.5 N within 2.7 %.  `bearing_pos` / `sky_pos` may be passed in when
the caller already holds the operating positions; the caller is then responsible
for their consistency, since the default is the closed-form design placement.

If the 2x2 returns a non-positive `T_back`, the back line cannot be taut at that
geometry and the cyan-only projection is used instead.  Both branches are
computed and the choice is recorded in `back_taut` — never a silent clamp.
"""
function lift_chain_design(
    sys::KiteTurbineSystem,
    p::SystemParams,
    lift_device::Union{Nothing, LiftDevice},
    hub_pos::AbstractVector;
    omega_eq::Float64=0.0,
    bearing_pos::Union{Nothing, AbstractVector}=nothing,
    sky_pos::Union{Nothing, AbstractVector}=nothing,
)
    lift_device === nothing && return nothing
    β = p.elevation_angle
    sh = [cos(β), 0.0, sin(β)]
    perp1, perp2 = shaft_perp_basis(sh)

    hub_gid = sys.rotor.node_id
    # The bridle cone is fixed by the ring's RESTING radius.  It must not move
    # because the top rotor is an expansion rotor with banked blades (Rod,
    # 2026-09-15): any in-operation expansion is small and is not a design
    # geometry input.  `sys.effective_radii` is deliberately NOT read here — it
    # is a copy of the nominal radii today only because the per-step expansion
    # update was removed (ring_forces.jl:335), so reading it would silently
    # change the cone the day a banked main rotor lands.
    R_hub = (sys.nodes[hub_gid]::RingNode).radius

    bearing_offset = bridle_bearing_offset(R_hub)
    # Design (shaft-axis) placement, recovered from the hub position.  It is also
    # the degenerate-geometry fallback when the circles do not meet.
    bearing_rigid, _ = _design_lift_chain_geometry(sys, p, hub_pos)
    bearing_use = bearing_pos === nothing ? bearing_rigid : bearing_pos
    (sky_use, back_dir) = _sky_anchor_design_pos(p, bearing_use)
    sky_use = sky_pos === nothing ? sky_use : sky_pos
    # With an explicitly supplied sky anchor, re-derive the back-line direction
    # from it so the split responds to the position the caller actually holds.
    if sky_pos !== nothing
        back_ax = p.tether_length * cos(β) + scaled_back_anchor_fwd_x(p)
        back_dir = normalize([back_ax, 0.0, 0.0] .- sky_use)
    end
    cyan_dir = normalize(bearing_use .- sky_use)       # sky → bearing (down-shaft)

    _, T_lift, el_deg = lift_force_steady(lift_device, p.rho, p.v_wind_ref, p)
    el = deg2rad(el_deg)
    lift_dir = [cos(el), 0.0, sin(el)]
    sky_weight = [0.0, 0.0, -SKY_ANCHOR_MASS_KG * 9.81]

    # ── Sky anchor: taut 2x2, with the cyan-only projection as the slack branch ─
    T_back_taut, T_cyan_taut = _sky_anchor_taut_split(
        cyan_dir, back_dir, lift_dir, T_lift, SKY_ANCHOR_MASS_KG
    )
    if T_back_taut > 0.0
        T_cyan, T_back = T_cyan_taut, T_back_taut
    else
        # The back line would have to push — it is slack here.  Cyan alone carries
        # lift + sky weight.  This branch is loud in `back_taut` for the caller.
        T_cyan = max(-dot(T_lift .* lift_dir .+ sky_weight, cyan_dir), 0.0)
        T_back = 0.0
    end
    back_taut = T_back > 0.0
    T_cyan_ax = -T_cyan * dot(cyan_dir, sh)            # on the bearing, up-shaft

    # ODE-consistent main-rotor thrust (same formulation as ring_forces.jl:202-215)
    v_hub = p.v_wind_ref * sys.rotor.wind_factor
    # Evaluate the thrust at the CALLER's operating ω.  This read
    # `omega_eq > 0.0 ? omega_eq : 12.983466` — a fallback that is the CAMPAIGN
    # SEED's own equilibrium ω — so every design's preload was computed at a
    # foreign design's speed, and ω = 0 (a legitimate non-rotating state, thrust 0
    # via `ct_at_tsr(0.0) == 0.0`) was unrepresentable.  Measured 2026-09-13:
    # (4 lines, 3 rotors) operates at 13.3995 rad/s and (6 lines, 1 rotor) at
    # 11.3988; they were 2.3 % / 13.2 % off their own reference purely from that
    # substitution.  Do not reintroduce a fallback here.
    ω = omega_eq
    λ = abs(ω) * sys.rotor.radius / max(v_hub, 1e-6)
    T_thrust = 0.5 * p.rho * v_hub^2 * main_rotor_swept_area(sys) * ct_at_tsr(λ) * cos(β)^2

    # NOTE (2026-09-22): `T_thrust` is deliberately the MAIN rotor's disc thrust
    # only, because Section B cuts the TRPT just below the main rotor and the
    # expansion rotors sit BELOW that cut — they are not in the free body.  Each
    # expansion rotor's axial thrust enters the preload profile at the segment
    # immediately below its OWN ring, in `design_axial_preload`.  Do NOT sum them
    # into `T_thrust` here: that raises EVERY segment, including the top ones, and
    # over-tensions the column (measured: it broke 14 pinned assertions in
    # `test/test_trpt_realisability.jl`).
    W_rotor = p.n_blades * p.m_blade * 9.81

    # ── Bridle cone: how much of the cyan tension reaches the top ring ────────
    pa = attachment_point(hub_pos, R_hub, 0.0, 1, p.n_lines, perp1, perp2)
    gap = norm(bearing_use .- pa)
    cosθ = bearing_offset / gap
    T_bridle = max((T_cyan_ax - BEARING_MASS_KG * 9.81 * sin(β)) / (p.n_lines * cosθ), 0.0)

    T_top = T_thrust + p.n_lines * T_bridle * cosθ - W_rotor * sin(β)

    return (;
        T_cyan,
        T_back,
        T_cyan_ax,
        T_bridle,
        T_top,
        gap,
        cosθ,
        back_taut,
        bearing_pos=bearing_use,
        sky_pos=sky_use,
        T_thrust,
        W_rotor,
    )
end

"""
    apply_design_bridle_preload!(sys, u_design, p, lift_device; omega_eq, hub_pos)

Cut the six bridle rest lengths for the design preload.

`_build_kite_turbine_system_impl` sets `bridle_L0` equal to the design 3D gap,
i.e. ZERO strain, so however correct the geometry is the cone carries nothing at
the design point.  A tension-only line that must carry preload has to be cut
**shorter** than its design gap:

    bridle_L0 = gap / (1 + T_bridle / EA)

Derived from the design geometry, never from the current rest length, so it is
idempotent.  `hub_pos` overrides the state's top ring with the OPERATING
(contracted) hub from `trpt_matched_place`; see `_design_lift_chain_geometry`.
"""
function apply_design_bridle_preload!(
    sys::KiteTurbineSystem,
    u_design::AbstractVector,
    p::SystemParams,
    lift_device::Union{Nothing, LiftDevice};
    omega_eq::Float64=0.0,
    hub_pos::Union{Nothing, AbstractVector}=nothing,
)
    lift_device === nothing && return nothing
    hub_gid = sys.rotor.node_id
    # `hub_pos` overrides the state's top ring: the settle passes the OPERATING
    # (contracted) hub from `trpt_matched_place` so the split is evaluated where
    # the machine actually sits.  See `_design_lift_chain_geometry`.
    hub_use =
        hub_pos === nothing ? u_design[(3 * (hub_gid - 1) + 1):(3 * hub_gid)] : hub_pos
    d = lift_chain_design(sys, p, lift_device, hub_use; omega_eq=omega_eq)
    d === nothing && return nothing
    # Lifter-scale stiffness: the bridles and the cyan splice carry the lift
    # load, so their EA scales with the sized lifter's tension (ratio 1 at the
    # 5 kW anchor).  The bridle rest length reads the same scaled EA.
    EA_use = bridle_EA(lift_device, p)
    L0 = d.gap / (1.0 + d.T_bridle / EA_use)
    newsegs = RopeSubSegment[]
    for ss in sys.sub_segs
        na, nb = ss.end_a.node_id, ss.end_b.node_id
        is_bridle =
            (na == sys.bearing_id && nb == hub_gid) ||
            (na == hub_gid && nb == sys.bearing_id)
        is_cyan =
            (na == sys.bearing_id && nb == sys.sky_anchor_id) ||
            (na == sys.sky_anchor_id && nb == sys.bearing_id)
        push!(
            newsegs,
            if is_bridle
                RopeSubSegment(ss.end_a, ss.end_b, L0, EA_use, ss.c_damp, ss.diameter)
            elseif is_cyan
                RopeSubSegment(
                    ss.end_a, ss.end_b, ss.length_0, EA_use, ss.c_damp, ss.diameter
                )
            else
                ss
            end,
        )
    end
    sys.sub_segs[:] = newsegs
    return d
end

"""
    max_segment_cross_ratio(u, sys) -> Float64

Largest per-segment `Δα / δα*` in the state `u`: the actual twist between
adjacent rings as a fraction of the geometric line-crossing limit

    δα* = 2·asin(L_seg / √(2(L_seg² + 2r²))),   r = max(r_a, r_b)

`≥ 1` means the lines have crossed.  This is the discrete-truss bound that
`objective_evaluator.jl`'s `twist_collapse_check` gates the ODE window on, and it
is far tighter than the continuum `sin Δα ≤ 1` limit.  The design floor and the
settle's equilibrium correction both have to respect it, not just the sin law.
"""
function max_segment_cross_ratio(u::AbstractVector, sys::KiteTurbineSystem)
    N, Nr = sys.n_total, sys.n_ring
    worst = 0.0
    for ri in 1:(Nr - 1)
        r_a = (sys.nodes[sys.ring_ids[ri]]::RingNode).radius
        r_b = (sys.nodes[sys.ring_ids[ri + 1]]::RingNode).radius
        r = max(r_a, r_b)
        gid_a, gid_b = sys.ring_ids[ri], sys.ring_ids[ri + 1]
        pa = u[(3 * (gid_a - 1) + 1):(3 * gid_a)]
        pb = u[(3 * (gid_b - 1) + 1):(3 * gid_b)]
        L = norm(pb .- pa)
        L <= 0.0 && continue
        dastar = 2 * asin(min(L / sqrt(2 * (L^2 + 2 * r^2)), 1.0))
        dastar <= 0.0 && continue
        ratio = abs(u[6N + ri + 1] - u[6N + ri]) / dastar
        worst = max(worst, ratio)
    end
    return worst
end

"""
    max_segment_cross_ratio(place, sys) -> Float64

Largest per-segment `Δα / δα*` of a `trpt_matched_place` result: the placing twist
as a fraction of the geometric line-crossing limit

    δα* = 2·asin(L_seg / √(2(L_seg² + 2r²))),   r = max(r_a, r_b)

computed from the PLACED ring centres and radii.  `≥ 1` means the lines have
crossed.  This is the discrete-truss bound `objective_evaluator.jl`'s
`twist_collapse_check` gates the ODE window on; it is much tighter than the
continuum `sin Δα ≤ 1` limit, so the design floor must respect both.
"""
function max_segment_cross_ratio(place, sys::KiteTurbineSystem)
    worst = 0.0
    for ri in 1:(sys.n_ring - 1)
        r_a = (sys.nodes[sys.ring_ids[ri]]::RingNode).radius
        r_b = (sys.nodes[sys.ring_ids[ri + 1]]::RingNode).radius
        r = max(r_a, r_b)
        L = norm(place.ctrs[ri + 1] .- place.ctrs[ri])
        L <= 0.0 && continue
        dastar = 2 * asin(min(L / sqrt(2 * (L^2 + 2 * r^2)), 1.0))
        dastar <= 0.0 && continue
        ratio = abs(place.α[ri + 1] - place.α[ri]) / dastar
        worst = max(worst, ratio)
    end
    return worst
end

"""
    design_axial_preload(sys, p, lift_device, u_design; omega_eq) -> Vector{Float64}

Total axial force (all lines, newtons) carried by each inter-ring segment at the
design operating point: the section-B top tension, plus the cumulative ring
weight added going down the shaft.

This is the **intended** preload.  `trpt_matched_place` prescribes it as the
per-line tension (`F_ax/n_lines`) and derives the twist and axial geometry from
it, so the settle's returned line tension can be checked against it directly —
the consistency guard for the 2026-09-11 wind-up fix.

Replaces the old hand-built `F_top` (2026-09-13), which had three defects:
  * thrust used `0.8` and `v_wind_ref` where the ODE uses `ct_at_tsr(λ)` at the
    hub-height wind → 1868 N against the kernel's 1068 N;
  * the weight term resolved a VERTICAL load axially as `−W/sin β` where the
    axial component of gravity is `−W·sin β` (a factor 1/sin²β = 4 at 30°);
  * it charged the KITE's mass at the rotor, and took `T_cyan` from the
    sky-anchor balance with the back line TAUT.

RESOLVED (2026-09-20): the sky-anchor balance in `lift_chain_design` now solves the
back line as TAUT, per the 2026-09-15 ruling, and the ruling needed no settled
state after all — the design anchor is the closed-form upper intersection of the
back-line and cyan-line circles (`_sky_anchor_design_pos`).  The earlier DEFERRED
note here claimed that "the taut balance needs the sky anchor's actual settled
position, which is what the static equilibrium solver exists to produce"; that is
false: the two cut lengths pin the anchor position directly, and the 2x2 then
gives the split.

WHAT GEOMETRY THE SPLIT IS EVALUATED AT MATTERS (2026-09-20).  The 2x2 is
ill-conditioned — the cyan and back lines are near-parallel at the sky anchor —
so the split is strongly sensitive to the hub position it is built from.  Measured
on the campaign seed with the taut split: the raw rigid placement (|hub| 18.80 m)
gives 172/390 N, the CONTRACTED placement `trpt_matched_place` produces
(|hub| 16.97 m) gives 223/364 N, and the settled equilibrium is 282/284 N against
the 2026-09-19 ODE measurement of 252.5/313.5 N.  `settle_to_operational_state`
therefore places first and passes the placed hub in via `hub_pos`, so the design
point is the operating geometry rather than one the machine never occupies.
Callers that pass nothing get the state's own top ring — correct when that state
already holds the operating placement.
"""
function design_axial_preload(
    sys::KiteTurbineSystem,
    p::SystemParams,
    lift_device::Union{Nothing, LiftDevice},
    u_design::AbstractVector;
    omega_eq::Float64=0.0,
    wind_fn::Union{Nothing, Function}=nothing,
    realisability_margin::Float64=TRPT_REALISABILITY_TENSION_MARGIN,
    hub_pos::Union{Nothing, AbstractVector}=nothing,
)
    lift_device === nothing && return Float64[]
    # `hub_pos` overrides the state's top ring with the OPERATING (contracted)
    # hub; see `_design_lift_chain_geometry`.
    hub_use = if hub_pos === nothing
        u_design[(3 * (sys.rotor.node_id - 1) + 1):(3 * sys.rotor.node_id)]
    else
        hub_pos
    end
    d = lift_chain_design(sys, p, lift_device, hub_use; omega_eq=omega_eq)
    d === nothing && return Float64[]
    n_seg = sys.n_ring - 1
    β = p.elevation_angle
    F_top = max(d.T_top, 20.0)
    g_inc = p.m_ring * 9.81 * sin(β)     # axial component of one ring's weight
    F_ax = zeros(n_seg)

    # ── Every rotor's thrust enters the segment BELOW its own ring (2026-09-22) ─
    # The top segment carries the MAIN rotor only — that is exactly what Section B's
    # `T_top` already is (`d.T_thrust` is main-rotor-only by construction) — and each
    # expansion rotor's axial thrust enters the accumulation one segment further
    # down.  Free body of a ring with thrust `F_r` and axial weight `W_r`, the
    # tension `S_r` in the segment above it and `S_{r-1}` in the one below:
    #
    #     S_{r-1} = S_r + F_r − W_r·sinβ
    #
    # so ring r's thrust belongs in `F_ax[r − 1]`.  The profile previously added
    # ONLY the weight term, so expansion thrust was missing from the preload
    # entirely — the 2026-09-12 fault-ledger entry "Hub axial budget counted only
    # the thrust of the main rotor. Wrong by 6.6x" — and every segment below an
    # expansion rotor was under-tensioned relative to the ODE's own force model
    # (ring_forces.jl:288-305).  For a machine with no expansion rotors the
    # increments are all zero and the profile is bit-for-bit unchanged.
    #
    # Do NOT put this in `lift_chain_design`'s `T_thrust`: that adds the sum to
    # EVERY segment including the top ones, over-tensioning the column (measured:
    # 14 pinned assertions in `test/test_trpt_realisability.jl`).
    #
    # `T_est` for the expansion split is the main-rotor thrust, exactly as the ODE
    # computes it (ring_forces.jl:280-286).  There is no `wind_fn` in scope here,
    # so the gate-canonical freestream `p.v_wind_ref` is used (matching `v_hub` in
    # `lift_chain_design`), with the same per-rotor `er.wind_factor` wake de-rate.
    # The radial half is deliberately excluded: it is a rim load whose net
    # centre-of-mass component is zero (ring_forces.jl:344).
    #
    # HUB GUARD: mirrors ring_forces.jl:261.  `expansion_params_from_rotors`
    # already excludes the top ring (the 2026-08-22 hub exclusion, which
    # `physics-topology.md` §4 records as SUPERSEDED by replace-not-exclude but
    # which the code still enforces); this keeps the two paths honest if that
    # mapping changes.  When replacement semantics land, include the hub here and
    # drop the cp/ct disc term from Section B — never count both.
    thrust_at_ring = zeros(n_seg + 1)
    for er in sys.expansion_rotors
        er.ring_idx == sys.n_ring && continue
        ring_gid = sys.ring_ids[er.ring_idx]
        r_nom = (sys.nodes[ring_gid]::RingNode).radius
        v_er = p.v_wind_ref * er.wind_factor
        _, F_axial_er, _, _, _ = expansion_rotor_forces(
            er, p.rho, v_er, abs(omega_eq), rad2deg(β), r_nom, d.T_thrust, p.n_lines
        )
        thrust_at_ring[er.ring_idx] += F_axial_er
    end

    # Preload profile: Section-B top tension on the top segment, plus the axial
    # ring weight AND every rotor's thrust accumulated going down the shaft.
    rebuild! = function ()
        F_ax[n_seg] = F_top
        for i in (n_seg - 1):-1:1
            F_ax[i] = F_ax[i + 1] + g_inc + thrust_at_ring[i + 1]
        end
        return nothing
    end
    rebuild!()

    # ── Realisability floor (2026-09-13; crossing limit added 2026-09-20) ────
    # TWO criteria, and the tighter one binds.  The continuum membrane limit is
    # the sin law `sin Δα = τ·chord/(n_lines·T_s·r_a·r_b) ≤ 1` (demand), which
    # only bites at Δα = 90°.  A DISCRETE TRPT rope truss crosses much earlier, at
    # the geometric limit
    #     δα* = 2·asin(L_seg / √(2(L_seg² + 2r²)))
    # (the same limit `objective_evaluator.jl`'s `twist_collapse_check` gates the
    # ODE window on).  Measured on the campaign seed 2026-09-20: at the honest taut
    # preload F_top = 1250.7 N the placing twist is Δα = 58.93° against
    # δα* = 54.01° — ratio 1.0911, i.e. ALREADY CROSSED — while `demand` reads only
    # 0.8565 < 0.9524 and the old check therefore declared ample headroom.  Any
    # genome with demand in the 0.81-0.95 band fell into that trap.
    #
    # So enforce BOTH by raising F_top, which raises every segment equally and
    # lowers both metrics (each ∝ 1/T_s).  One multiplicative step lands close;
    # iterate to convergence.
    if realisability_margin > 1.0
        τ_eq = sys.k_mppt_ref[] * omega_eq^2
        target = 1.0 / realisability_margin
        F_top_bare = F_top
        F_ax_bare = copy(F_ax)
        cleared = false
        for _ in 1:12
            place = trpt_matched_place(
                sys, p, F_ax, τ_eq, omega_eq, wind_fn; raise_on_unrealisable=false
            )
            worst = maximum(place.demand)
            cross = max_segment_cross_ratio(place, sys)
            # The update below (`F_top *= worst·margin`) has its fixed point exactly
            # AT the target — `worst → 1/margin` — so a bare `worst <= target` can
            # never latch: the iterate approaches from above and stalls on the last
            # ulp.  Measured 2026-09-13 (scratch/diag_preload_enforcement.jl): the
            # campaign seed sat at 0.9523809523809524 against a target of
            # 0.9523809523809523 and never cleared in 12 iterations.  Accept
            # at-or-below the margin to numerical rounding.
            if worst <= target * (1.0 + 1e-9) && cross <= target * (1.0 + 1e-9)
                cleared = true
                break
            end
            F_top *= max(worst, cross) * realisability_margin
            rebuild!()
            # BOUND (2026-09-13): the floor is a design constraint, not a licence
            # to rescue any genome.  A design only a few percent past the cliff is
            # a real machine with a slightly low preload and is repaired here; one
            # tens of times past it is not a machine at all, and silently raising
            # the preload 30× to place it would be exactly the kind of plausible
            # nonsense this repo keeps getting bitten by.  Refuse instead.
            if F_top > TRPT_REALISABILITY_MAX_PRELOAD_FACTOR * F_top_bare
                break
            end
        end
        if !cleared
            # Cannot meet the floor within the allowed preload increase.  Raise on
            # the UN-RAISED profile — raising F_top is precisely what we are
            # declining to do, so the diagnostic must see the design as designed,
            # not as escalated (and `F_ax` has already been escalated by the loop,
            # which would otherwise look realisable and silently pass).
            trpt_matched_place(sys, p, F_ax_bare, τ_eq, omega_eq, wind_fn)
        end
    end
    return F_ax
end

"""
    TRPT_REALISABILITY_TENSION_MARGIN

Tension the design preload must hold **above** the per-segment torsional
realisability floor.  A segment carrying τ at tension `T_s` needs

    sin Δα = τ · chord / (n_lines · T_s · r_a · r_b) ≤ 1,

so the floor is `T_s ≥ τ·chord/(n_lines·r_a·r_b)`; this margin tightens that to
`sin Δα ≤ 1 / TRPT_REALISABILITY_TENSION_MARGIN`.

WHY IT EXISTS (2026-09-13).  Measured on this tree, the seed family sits within
~3 % of the cliff and several designs were PAST it — the `test_physics_path_ode`
and `test_evaluator_v13` seed at sin Δα = **1.0325**, the
`test_jtheta_no_reversal` 2-rotor seed at **1.0332**, the
`test_settle_lowk_honest` honest-k seed at **1.0366** — against the campaign
seed's 0.983 (only 1.7 % clear).  The old `asin(clamp(·, -1, 1))` placed those as
multi-turn wind-ups, so the shortfall never surfaced anywhere.  A consistent ~3 %
shortfall across independent seeds is a systematic preload underestimate, not
several independent bad designs.

`1.05` clears every measured shortfall with headroom and lifts the campaign
seed's binding segment from sin Δα = 0.983 to ≤ 0.952.  It is a **design
constraint, not a fit** — and raising it raises the transmission tension, hence
ring compression and the FoS demand, so it feeds the sizing chain
(`SIZING_FOS_MARGIN`) and needs the load → sizing → acceptance re-baseline of
handover 2026-09-13 §11 step 6.  Tune it here, in one place, and re-run
`test/test_trpt_realisability.jl`.
"""
const TRPT_REALISABILITY_TENSION_MARGIN = 1.05

"""
    TRPT_REALISABILITY_MAX_PRELOAD_FACTOR

Largest factor by which `design_axial_preload` may raise the top tension to
clear the realisability floor before it gives up and refuses the design.

The floor is a **design constraint, not a licence to rescue any genome**.  A
design a few percent past the cliff is a real machine with a slightly low
preload — measured 2026-09-13, the worst real shortfall was 3.7 % and needs a
~9 % tension increase, comfortably inside 1.5.  A design tens of times past it is
not a machine: `test_rope_break`'s historical pre-fix winner sits at
sin Δα = **35.6** and would "clear" the floor only at a ~37× preload, which is
nonsense that would then flow silently into the pipeline.  Past this factor the
solver RAISES instead (physics-topology.md §6).
"""
const TRPT_REALISABILITY_MAX_PRELOAD_FACTOR = 1.5

"""
    trpt_matched_place(sys, p, F_ax, τ_eq, ω_eq, wind_fn; raise_on_unrealisable=true)
        -> (; α, ctrs, demand, τ_carry, τ_max, chord, T_s, r_a, r_b)

Solve the TRPT twist and the *axial* transmission geometry **together**, segment
by segment, so each segment carries the intended preload tension `F_ax/n_lines`
at its final twist (2026-09-11 settle↔ODE coherence fix).

The previous initialiser set the ring axial gap for the **untwisted** line and
only then twisted it.  Because the attachment chord is

    chord(Δα, L_ax)² = L_ax² + r_a² + r_b² − 2·r_a·r_b·cos(Δα)

the twist term `2·r_a·r_b·(1 − cos Δα)` alone stretches the line.  At the
Δα = 6.6° the old bisection converged to, that twist strain (1.6e-3) was six
times the intended preload strain (2.7e-4), so the segment looked ~7× too stiff
in torsion and the returned state was ~7× under-twisted.  The ODE then spent
~100 s shortening the transmission to relieve it — the wind-up.

Here the tension is **prescribed** (`T_s = F_ax[s]/n_lines`) and the geometry is
derived from it, so the inconsistency cannot arise:

    chord_s = chord0_s · (1 + T_s / EA_single)
    n_lines · T_s · r_a · r_b · sin(Δα) / chord_s = τ_target
    L_ax    = √(chord_s² − r_a² − r_b² + 2·r_a·r_b·cos Δα)

Closed form: `O(Nr)` arithmetic, no ODE calls, no per-eval cost.  The
transmission tube comes out shorter than the untwisted design length — the
physical effect of torsional deformation, as the set of lines wraps around the
axis (Rod, 2026-09-11).

Returns `(; α, ctrs, demand, τ_carry, τ_max, chord, T_s, r_a, r_b)`: per-ring
rotation angles (`α[1] = 0`, ground reference), ring centres along the elevation
axis, and one **realisability diagnostic** per segment —

    τ_carry  the torque that segment must transmit,
    τ_max    the most it CAN transmit at its prescribed tension (sin Δα = 1),
    demand   τ_carry / τ_max = the sin Δα the segment is asked for.

`demand > 1` is past the torsional cliff: no twist transmits that torque at that
tension.  The old code wrote `asin(clamp(sinΔα, -1, 1))`, which silently saturated
Δα at 90° and placed a physically meaningless multi-turn wind-up while every guard
still passed (the tension stays self-consistent at whatever Δα was chosen).
Measured 2026-09-13: 4 segments × 90° at `n_lines=4`/3 rotors, 12 × 90° at
`n_lines=6`/1 rotor.  `physics-topology.md` §6 is explicit — when a physical
precondition cannot be met, RAISE, do not clamp.  A `demand > 1` therefore raises.

`raise_on_unrealisable=false` restores the old clamp so the guard can MEASURE the
over-cliff demand instead of only observing the throw.  It is a diagnostic mode;
do not use it on a production path.
"""
function trpt_matched_place(
    sys::KiteTurbineSystem,
    p::SystemParams,
    F_ax::Vector{Float64},
    τ_eq::Float64,
    ω_eq::Float64,
    wind_fn::Union{Nothing, Function};
    raise_on_unrealisable::Bool=true,
)
    Nr = sys.n_ring
    n_seg = Nr - 1
    EA_single = p.e_modulus * π * (p.tether_diameter / 2)^2
    sd_r = [cos(p.elevation_angle), 0.0, sin(p.elevation_angle)]

    α = zeros(Nr)
    ctrs = [zeros(3) for _ in 1:Nr]
    demand = zeros(n_seg)
    τ_carry_v = zeros(n_seg)
    τ_max = zeros(n_seg)
    chord_v = zeros(n_seg)
    T_v = zeros(n_seg)
    r_a_v = zeros(n_seg)
    r_b_v = zeros(n_seg)
    τ_carry = τ_eq

    for s in 1:n_seg
        gid_a = sys.ring_ids[s]
        gid_b = sys.ring_ids[s + 1]
        # Line-attachment radius.  Must match `get_segment_tension`, which uses
        # `sys.effective_radii` once expansion rotors are present (2026-09-11:
        # using the bare ring radius here left a 55 % tension error on the
        # 3-rotor case, because the attachments sit at the effective radius).
        r_a = if isempty(sys.expansion_rotors)
            (sys.nodes[gid_a]::RingNode).radius
        else
            sys.effective_radii[s]
        end
        r_b = if isempty(sys.expansion_rotors)
            (sys.nodes[gid_b]::RingNode).radius
        else
            sys.effective_radii[s + 1]
        end
        chord0 =
            ROPE_SUBSEGS * sys.sub_segs[(s - 1) * p.n_lines * ROPE_SUBSEGS + 1].length_0
        T_s = F_ax[s] / p.n_lines

        r_a_v[s], r_b_v[s], T_v[s] = r_a, r_b, T_s
        τ_carry_v[s] = τ_carry

        Δα = 0.0
        L_ax = chord0
        if τ_carry > 0.0 && T_s > 0.0 && r_a * r_b > 0.0
            # Prescribe the tension → the chord, then solve the torque balance.
            #
            # KNOWN LIMITATION, RESOLVED under Option A1 (2026-12-04): this
            # uses the law of cosines for a ring plane perpendicular to the
            # shaft axis.  The ODE once carried synthetic tilted attachment
            # planes (`_tilted_ring_basis` from the bearing offset); that proxy
            # is retired (DECISIONS.md [2026-12-04]) and the ODE planes are the
            # same shaft-normal planes, so this closed form now matches the
            # ODE geometry.
            #
            # Retracted 2026-09-13: the "~35 % high" figure once quoted here came
            # from the old second case in test_settle_preload_consistency.jl, which
            # was BOTH over-cliff and evaluated against a reference computed at a
            # foreign ω.  Against the settle's own ω that error is 0.0 — do not quote
            # the old number.
            chord = chord0 * (1 + T_s / EA_single)
            chord_v[s] = chord
            τ_max[s] = p.n_lines * T_s * r_a * r_b / chord
            demand[s] = τ_carry / τ_max[s]
            if demand[s] > 1.0
                raise_on_unrealisable && error(
                    "TRPT segment $s of $n_seg is past the torsional realisability " *
                    "cliff: transmitting τ = $(round(τ_carry; digits=2)) N·m at " *
                    "T = $(round(T_s; digits=2)) N/line needs sin(Δα) = " *
                    "$(round(demand[s]; digits=4)) > 1; the ceiling at that tension " *
                    "is $(round(τ_max[s]; digits=2)) N·m.  The design point is " *
                    "unrealisable — widen the transmission (more lines, larger " *
                    "attachment radius, lower k_mppt) or lower the operating torque.  " *
                    "See test/test_trpt_realisability.jl.",
                )
            end
            # `min` is the DIAGNOSTIC clamp, reachable only when
            # `raise_on_unrealisable=false`; the production path has already raised.
            Δα = asin(min(demand[s], 1.0))
            L2 = chord^2 - (r_a^2 + r_b^2 - 2 * r_a * r_b * cos(Δα))
            L_ax = sqrt(max(L2, 1e-9))
        end

        α[s + 1] = α[s] + Δα
        ctrs[s + 1] = ctrs[s] .+ L_ax .* sd_r

        # Expansion rotor aero-torque injection at ring b (2026-08-24 geometry
        # audit rule 3): the chain carries τ_gen below an expansion rotor but
        # τ_gen − τ_exp above it.  Same treatment as the legacy bisection —
        # a non-positive target leaves the segment slack (τ_b = 0).
        τ_exp_b = 0.0
        for er in sys.expansion_rotors
            er.ring_idx == (sys.nodes[gid_b]::RingNode).ring_idx || continue
            vw = wind_fn === nothing ? [p.v_wind_ref, 0.0, 0.0] : wind_fn(ctrs[s + 1], 0.0)
            τ_exp_b = expansion_rotor_forces(
                er,
                p.rho,
                norm(vw),
                ω_eq,
                rad2deg(p.elevation_angle),
                (sys.nodes[gid_b]::RingNode).radius,
                100.0,
                p.n_lines,
            )[3]
            break
        end
        τ_carry = τ_carry > 0.0 ? τ_carry - τ_exp_b : -τ_exp_b
    end

    return (;
        α,
        ctrs,
        demand,
        τ_carry=τ_carry_v,
        τ_max,
        chord=chord_v,
        T_s=T_v,
        r_a=r_a_v,
        r_b=r_b_v,
    )
end

# ══════════════════════════════════════════════════════════════════════════════
# Operational-equilibrium polish — Barnes kinetic-damping dynamic relaxation
# ══════════════════════════════════════════════════════════════════════════════
# `settle_to_equilibrium` and the operational settle PLACE and RELAX the machine;
# neither SOLVES for equilibrium.  Measured 2026-09-19 on the campaign seed, the
# settled state leaves `RingNode` 11 carrying 238 N unbalanced (29.0 g on the
# drag-free structural path) and a first-frame acceleration of 17 468 m/s^2, and
# neither falls with more settle steps (`scratch/diag_acc0_velocity.jl`).
#
# This final pass relaxes the 3N node POSITIONS onto the OPERATING equilibrium
# with the Barnes kinetic-damping scheme.  `alpha` and `omega` are HELD fixed;
# only positions move.
#
# THE FORCE PATH IS THE FULL HANDOFF PATH, NOT THE DRAG-FREE ONE (Rod,
# 2026-09-19).  Each iteration re-derives the rigid-body orbital velocity field
# for the current positions (`set_orbital_velocities!`) and evaluates
# `multibody_ode!` on it, so the relaxation balances gravity, rotor thrust and
# torque, elastic tension AND the steady-state spinning-cable drag the ODE will
# integrate.  `multibody_ode!` is NOT reused as an integrator.
#
# WHY NOT THE DRAG-FREE PATH (the 2026-09-16/19 assumption, now falsified).
# Relaxing with the translational velocities zeroed finds the equilibrium of a
# machine that is NOT the one the ODE integrates: adding the orbital field back at
# handoff injects the drag as an unbalanced shock.  Measured on the same settled
# state, 20 000 iterations, both variants fully converged
# (`scratch/probe_dr_variants.jl`):
#
#   variant                       drag-free acc0   HANDOFF acc0      V2 hub axial
#   ---------------------------   --------------   ---------------   ------------
#   no polish                        284.5 (29.0 g)  17 468 (1781 g)      +14.5 N
#   drag-free DR (the old plan)       71.4 ( 7.3 g)  18 610 (worse)      +162.3 N
#   drag-included DR (THIS)        17 681 (1802 g)     293 (29.9 g)       -2.65 N
#
# The drag-free variant looked better on the drag-free metric only because that
# metric removes the very forces the state must balance.  The claim recorded on
# 2026-09-16 — "NO equilibrium solver can remove that [drag]: it is a correct
# operating-point force" — is false: the drag was removable because it was
# UNBALANCED, not because it was an already-balanced operating-point force.  The
# drag-included pass removes 98.3 % of the first-frame acceleration and balances
# the hub axially to under 3 N.
#
# The residual is a ~0.6 N unbalanced force on the lightest 2.25 g rope node.
# Read as an acceleration that is 26-35 g, which is the mass artefact the
# 2026-09-16 entry itself diagnosed — see `test_settle_validity.jl` V6, which
# gates on the STRUCTURAL nodes and on the force residual, not on the raw
# per-node acceleration.
#
#   * The fictitious mass is scaled PER NODE, `m_f = max(k·dt², m)`, with `k` the
#     local axial stiffness (Σ EA/L).  Real masses span 2.25e-3 kg (rope node) to
#     ~4 kg; a uniform fictitious mass would make the stiff rope DoF the
#     stability limit while the heavy rings crawl.  The `max` is self-stabilising
#     in both directions: a stiff node integrates at its own limit, a heavy node
#     at its real mass.
#   * Kinetic damping: track `KE = ½ Σ m_f v²` and zero ALL velocities whenever
#     KE passes a local maximum.  That is the Barnes scheme.  The drag and the
#     rope material damper are dissipative, so they aid it rather than fight it.
#   * FIXED nodes (the ground ring) carry mass 1e30 kg, so their fictitious mass
#     is 1e30 and their velocity update is ~0 — they behave as the constraints
#     they are.  `set_orbital_velocities!` leaves ring velocities untouched; the
#     ground ring's translational velocity is held at zero explicitly.
#
# The caller must re-establish the orbital velocity field afterwards, which is why
# the polish runs immediately BEFORE `set_orbital_velocities!`.
#
# CAP EVIDENCE (2026-09-19, campaign seed, n_op = 300 000, measured 0.14 ms/iteration;
# `scratch/probe_dr_A_convergence.jl`):
#
#     iter     FULL-handoff acc0      V2 hub axial
#       10 000   257.6 m/s^2 (26.3 g)     +1.42 N
#       20 000   293.0 m/s^2 (29.9 g)     -2.65 N   <- old default (dt = 2e-4)
#       40 000   321.1 m/s^2 (32.7 g)
#       80 000   338.5 m/s^2 (34.5 g)
#
# RETUNED 2026-09-20.  `dt` is now 5.0e-5 and the iteration count is raised to keep
# the same 4 s of simulated relaxation.  The bi-linear back line is the reason: at
# the new `BACK_LINE_T_DESIGN_N = 320 N` the operating equilibrium sits on the hard
# stop, where the element's slope jumps from `k_soft = 400 N/m` to
# `k_hard ≈ 50 800 N/m`.  Measured on the campaign seed, the old dt = 2e-4 kicks the
# fictitious dynamics across that non-smooth boundary and DIVERGES with more
# iterations (acc_struct 746 -> 5064 m/s^2 and max_force 625 -> 4236 N as iterations
# rise from 20 000 to 200 000); dt = 5e-5 converges cleanly to 6.7 m/s^2 / 80 N,
# inside V6's gates (< 10 g, < 200 N).  Callers needing a different cost/tolerance
# trade still pass `polish_dt` / `polish_iters`.
const OPERATIONAL_POLISH_DT = 5.0e-5
const OPERATIONAL_POLISH_MAX_ITERS = 80_000

"""
    _polish_node_forces!(F, u_work, du_work, ode_params, p, sys, N, dt)

Net force on every node on the FULL handoff force path: the rigid-body orbital
velocity field is re-derived for the current positions
(`set_orbital_velocities!`) and the ground ring's translational velocity is held
at zero, then `multibody_ode!` is evaluated.  `omega` is retained, so rotor
thrust and torque stay in the load case, and the spinning-cable drag and rope
material damper are included — this is the force field the ODE integrates.

`dt` is passed through to `multibody_ode!` so the active back-line winch (WP3)
keeps regulating during the polish — the drum supplies the back line's
compliance and the DR lands the taut operating branch, not the stiff-law slack
one.  The legacy path consumes `dt` nowhere (the winch is the only dt user), so
it stays bit-identical.

`u_work` and `du_work` are scratch buffers owned by the caller; `u_work`'s
translational-velocity block is mutated in place.  Fills the length-`3N` vector
`F`.
"""
function _polish_node_forces!(
    F,
    u_work,
    du_work,
    ode_params,
    p::SystemParams,
    sys::KiteTurbineSystem,
    N::Int,
    dt::Float64,
)
    set_orbital_velocities!(u_work, sys, p)
    @views u_work[(3N + 1):(3N + 3)] .= 0.0          # ground ring is fixed
    fill!(du_work, 0.0)
    multibody_ode!(du_work, u_work, ode_params, 0.0, dt)
    for g in 1:N
        m = sys.nodes[g].mass
        @views F[(3 * (g - 1) + 1):(3 * g)] .=
            m .* du_work[(3N + 3 * (g - 1) + 1):(3N + 3 * g)]
    end
    return F
end

"""
    _polish_fictitious_mass(sys, N, dt) -> Vector{Float64}

Per-node fictitious mass for the dynamic-relaxation step,
`m_f = max(k·dt², m)`, where `k` is the local axial stiffness (Σ EA/L over the
node's sub-segments).  See the block comment above for why the scaling is per
node and why the `max` is self-stabilising.
"""
function _polish_fictitious_mass(sys::KiteTurbineSystem, N::Int, dt::Float64)
    k = zeros(N)
    for ss in sys.sub_segs
        L = ss.length_0
        L > 0.0 || continue
        kk = ss.EA / L
        k[ss.end_a.node_id] += kk
        k[ss.end_b.node_id] += kk
    end
    mf = Vector{Float64}(undef, N)
    for g in 1:N
        mf[g] = max(k[g] * dt^2, sys.nodes[g].mass)
    end
    return mf
end

"""
    _polish_operational_equilibrium!(u, sys, p, ode_params; dt, max_iters)
        -> (; iters, ndamp)

Barnes kinetic-damping dynamic relaxation of the node POSITIONS in `u` (mutates
`u[1:3N]`), holding `alpha` and `omega` fixed and balancing the FULL handoff force
field.  See the block comment above for the scheme, the cap evidence and the
caller's obligation to re-establish the orbital velocity field afterwards.

`ode_params` is the tuple passed to `multibody_ode!` — `(sys, p, wind_fn)` or
`(sys, p, wind_fn, lift_device)`.  Returns `(; iters, ndamp)` for diagnostics.
"""
function _polish_operational_equilibrium!(
    u::Vector{Float64},
    sys::KiteTurbineSystem,
    p::SystemParams,
    ode_params;
    dt::Float64=OPERATIONAL_POLISH_DT,
    max_iters::Int=OPERATIONAL_POLISH_MAX_ITERS,
)
    N = sys.n_total
    u_work = copy(u)
    du_work = zeros(length(u))
    F = zeros(3N)
    mf = repeat(_polish_fictitious_mass(sys, N, dt); inner=3)
    v = zeros(3N)
    ke_prev = 0.0
    ndamp = 0
    for _ in 1:max_iters
        _polish_node_forces!(F, u_work, du_work, ode_params, p, sys, N, dt)
        @views v .+= (F ./ mf) .* dt
        @views u_work[1:(3N)] .+= v .* dt
        ke = 0.5 * sum(mf .* v .^ 2)
        if ke < ke_prev
            v .= 0.0                                # kinetic damping (Barnes)
            ndamp += 1
        end
        ke_prev = ke
    end
    @views u[1:(3N)] .= u_work[1:(3N)]
    return (; iters=max_iters, ndamp=ndamp)
end
"""
    _trpt_equilibrium_demand(sys, p, u, τ_eq, ω_eq, wind_fn) -> Float64

Worst per-segment realisability demand `τ_carry / τ_max` evaluated at the segment
tensions of the CURRENT state, not at the design preload.

`design_axial_preload` enforces `demand ≤ 1/margin` against the preload it
PRESCRIBES, but `settle_to_operational_state` now returns the true operating
equilibrium, whose tension differs — measured 2026-09-19 across genomes, **0.90x
to 1.32x** of the preload, and genome-dependent.  A preload-side check therefore
does not bound the operating point.  This uses `trpt_matched_place`'s diagnostic
with the MEASURED tensions, so the target is the same object the design-side
iterate uses.
"""
function _trpt_equilibrium_demand(
    sys::KiteTurbineSystem,
    p::SystemParams,
    u::Vector{Float64},
    τ_eq::Float64,
    ω_eq::Float64,
    wind_fn::Union{Nothing, Function},
)
    n_seg = sys.n_ring - 1
    T_meas = zeros(n_seg)
    for s in 1:n_seg
        T_meas[s] =
            sum(get_segment_tension(u, sys, p, s, j) for j in 1:p.n_lines) / p.n_lines
    end
    T_meas .= max.(T_meas, 1e-9)
    place = trpt_matched_place(
        sys, p, T_meas .* p.n_lines, τ_eq, ω_eq, wind_fn; raise_on_unrealisable=false
    )
    return maximum(place.demand)
end

"""
    _place_trpt_design!(u, sys, p, placement; lift_device=nothing)

Write a `trpt_matched_place` result into the state: ring centres and twist, the
lift-chain bearing / sky-anchor geometry, and the rope nodes interpolated along
the new attachment chords.  Shared by the initial design placement and by the
equilibrium realisability correction, which re-places after scaling the preload.
"""
function _place_trpt_design!(
    u::Vector{Float64},
    sys::KiteTurbineSystem,
    p::SystemParams,
    placement;
    lift_device::Union{Nothing, LiftDevice}=nothing,
)
    N, Nr = sys.n_total, sys.n_ring
    hub_gid = sys.rotor.node_id
    stride = 1 + p.n_lines * ROPE_NODES_PER_LINE
    for k in 1:Nr
        gid = sys.ring_ids[k]
        @views u[(3 * (gid - 1) + 1):(3 * gid)] .= placement.ctrs[k]
        u[6N + k] = placement.α[k]
    end
    if lift_device !== nothing
        β = p.elevation_angle
        sh = [cos(β), 0.0, sin(β)]
        # RESTING radius — see the note in `lift_chain_design`.  The cone does not
        # move because the top rotor is banked (Rod, 2026-09-15).
        bearing_offset = bridle_bearing_offset((sys.nodes[hub_gid]::RingNode).radius)
        for (gid, off) in (
            (sys.bearing_id, bearing_offset),
            (sys.sky_anchor_id, bearing_offset + CYAN_L0_DESIGN),
        )
            @views u[(3 * (gid - 1) + 1):(3 * gid)] .= placement.ctrs[Nr] .+ off .* sh
            @views u[(3N + 3 * (gid - 1) + 1):(3N + 3 * gid)] .= 0.0
        end
    end
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    pp1, pp2 = _tilted_ring_basis(u, sys, hub_gid, hub_ri)
    for s in 1:(Nr - 1)
        gid_a, gid_b = sys.ring_ids[s], sys.ring_ids[s + 1]
        na = sys.nodes[gid_a]::RingNode
        nb = sys.nodes[gid_b]::RingNode
        ctr_a, ctr_b = placement.ctrs[s], placement.ctrs[s + 1]
        α_a, α_b = placement.α[s], placement.α[s + 1]
        for j in 1:p.n_lines
            pa = attachment_point(ctr_a, na.radius, α_a, j, p.n_lines, pp1, pp2)
            pb = attachment_point(ctr_b, nb.radius, α_b, j, p.n_lines, pp1, pp2)
            for m in 1:ROPE_NODES_PER_LINE
                frac = m / ROPE_SUBSEGS
                gid = (s - 1) * stride + 2 + (j - 1) * ROPE_NODES_PER_LINE + (m - 1)
                @views u[(3 * (gid - 1) + 1):(3 * gid)] .= pa .+ frac .* (pb .- pa)
            end
        end
    end
    return u
end
"""
    settle_to_operational_state(sys::KiteTurbineSystem, u0::Vector{Float64}, p::SystemParams, ω_rated::Float64)

Initializes the system at the rated operating point to avoid torsional transients.
With a lift device the ring geometry is solved by `trpt_matched_place` (twist
and axial gap together, so the intended preload tension holds at the final
twist); the legacy torque-chain bisection remains for the no-lift path.
This logic was shadowed directly from the interactive dashboard.

The final pass is an operational-equilibrium polish
(`_polish_operational_equilibrium!`, Barnes kinetic damping) which relaxes the
node positions onto force balance under the FULL handoff force field — gravity,
rotor thrust/torque, elastic tension and the steady-state spinning-cable drag —
before the orbital velocity field is set.  Pass `operational_polish=false` to
reproduce the pre-2026-09-19 behaviour exactly.
"""
function settle_to_operational_state(
    sys::KiteTurbineSystem,
    u0::Vector{Float64},
    p::SystemParams,
    ω_rated_max::Float64;
    lift_device::Union{Nothing, LiftDevice}=nothing,
    wind_fn::Union{Nothing, Function}=nothing,
    # Operational-settle horizon in ODE steps (2026-08-07, CI-cost guard).
    # 150_000 = 6 s simulated, the conservative bound "from any starting
    # state" used by the dashboard.  Tests that only need a consistent start
    # state (not full orbital equilibrium) pass a smaller n_op — the bearing
    # and rope positions converge far earlier for the canonical 10 kW system.
    # Default unchanged so every script/scratch caller behaves identically.
    n_op::Int=150_000,
    # Parasitic drag in the equilibrium scan (2026-08-13, proposal
    # docs/plans/2026-08-13-settle-drag-alignment.md).  Pass `nothing` or
    # `(_...) -> 0.0` to reproduce the pre-change drag-free scan exactly.
    drag_fn::Union{Nothing, Function}=settle_parasitic_drag_power,
    # Operational-equilibrium polish (2026-09-19).  Relaxes the node positions
    # onto force balance under the FULL handoff force field as the LAST pass,
    # before the orbital velocity field is set.  On by default and on BOTH the
    # lift and the legacy paths: it is a physical equilibrium solve, not a
    # lift-chain aid.  Set `operational_polish=false` for the pre-2026-09-19
    # behaviour bit-for-bit; see the cap evidence and the drag-free-vs-full
    # comparison in the block comment above `_polish_operational_equilibrium!`.
    operational_polish::Bool=true,
    polish_iters::Int=OPERATIONAL_POLISH_MAX_ITERS,
    polish_dt::Float64=OPERATIONAL_POLISH_DT,
    # Bounded equilibrium realisability corrections (Rod, 2026-09-19).  After
    # the polish, the worst-segment demand is measured AT THE SOLVED
    # EQUILIBRIUM; if it is past `1/TRPT_REALISABILITY_TENSION_MARGIN` the top
    # preload is scaled by `demand·margin` and the state re-placed and
    # re-polished (DR only — NOT the operational settle).  Demand scales as
    # 1/T, so one step lands on target.  Genomes already inside the margin
    # (e.g. the campaign seed) pay nothing.  0 disables the correction.
    polish_realisability_max_corrections::Int=2,
    # Active back-line winch (WP3, 2026-12-04): carried through the settle
    # with its two loops LIVE (the drum regulates to the design tension, so
    # the back line keeps the bungee's compliance and the settle lands on the
    # taut operating branch); handed off on the settled state before return.
    backline::Union{Nothing, BacklineModel}=nothing,
)
    # Reset mechanical brake engagement
    sys.brake_engaged[] = false

    # Bug B (2026-12-04): snap the lift kite to the lift line length at entry,
    # before settle_to_equilibrium runs.  Covers direct callers of the
    # operational settle; the equilibrium settle carries the same snap.
    if lift_device !== nothing
        update_kite_pos!(sys, u0, lift_device, p, 0.0)
    end

    # WP3 §6 constant audit (2026-12-04) — the ACTIVE-winch path only: node
    # masses, bridle/cyan damping and diameters scale with the sized lifter so
    # the winch's actuator-bandwidth constraint (below the sky-anchor axial
    # mode) holds at every rung.  The passive path keeps the current constants
    # bit-for-bit (the red-green record, the v3 campaign provenance).
    if backline isa ActiveWinchBackline && lift_device !== nothing
        apply_lift_chain_audit!(sys, p, lift_device)
    end

    u_start = settle_to_equilibrium(
        sys, u0, p; lift_device=lift_device, wind_fn=wind_fn, backline=backline
    )

    N = sys.n_total
    Nr = sys.n_ring

    # Find the true aerodynamic equilibrium ω to prevent over-wound startup
    # and immediate deceleration transients when v_wind < v_rated.
    # Use the design hub position (from u0, before equilibrium settle moved it)
    # rather than the equilibrium hub — expansion rotors can shift the equilibrium
    # hub to a different altitude where wind shear gives misleadingly low wind.
    v_wind_hub = if wind_fn === nothing
        [p.v_wind_ref, 0.0, 0.0]
    else
        wind_fn(u0[(3 * (sys.rotor.node_id - 1) + 1):(3 * sys.rotor.node_id)], 0.0)
    end
    v_mag = norm(v_wind_hub)
    ω_eq = ω_rated_max
    if v_mag > 0.1
        # Scan downwards from rated speed to find the stable operating point
        # where aerodynamic torque equals generator torque. We look for the
        # highest ω where P_aero > P_gen to avoid the trivial P=0 stall state.
        # Includes expansion rotor power if present (V10 Tight et al.).
        # 2026-08-21: clamp the scan top to the cp peak.  The unclamped scan
        # starts at ω_rated_max and takes the FIRST ω where the simplified
        # P_aero > P_gen; at LOW k that crossing sits at the cp TABLE EDGE
        # (λ=8.0, cp=0.138 — half the peak) where the settle model's ~10%
        # margin is erased by ODE losses the settle doesn't model (rope drag,
        # bearing/orbital damping).  The ODE then opens the window in a long
        # decay transient and low-k machines read as zero-power.  Parking the
        # settle at the cp peak (max torque surplus) gives the ODE a robust
        # start; the ODE finds its own equilibrium from there.  For high k
        # the crossing is already below the peak → bit-identical behaviour.
        λ_peak = BEM_TSR[argmax(BEM_CP)]
        ω_scan_top = min(ω_rated_max, λ_peak * v_mag / sys.rotor.radius)
        for w in range(ω_scan_top, 0.1; length=200)
            # Aero power with the per-rotor wake de-rate applied (2026-09-02) —
            # the same factors the ODE uses, so a multi-rotor machine settles at
            # its blocked equilibrium instead of overshooting and then decaying.
            P_aero = settle_aero_power(sys, p, w, v_mag)
            P_par = drag_fn === nothing ? 0.0 : drag_fn(sys, p, w, u_start)
            P_gen = sys.k_mppt_ref[] * w^3  # use mutable ref so blade-scale overrides propagate to settle
            if P_aero - P_par > P_gen
                ω_eq = w
                break
            end
        end
    else
        ω_eq = 0.0
    end
    τ_eq = sys.k_mppt_ref[] * ω_eq^2  # use mutable ref for consistency with settle scan

    # ── Restore design ring positions with aero-derived axial preload ────────
    # settle_to_equilibrium runs at ω ≈ 0 with no aerodynamic loading, so the
    # rings settle to nearly their natural (zero-strain) spacing.  At that
    # spacing the tether chord ≈ L_seg_s → zero tension → grey lines at frame 0
    # and no torsional rigidity at start-up (the "preload deletion" bug).
    # When lift_device is provided, we add T_cyan (cyan line tension from the
    # sky anchor 3-force balance) to the design F_top_ax.  This accounts for
    # the additional axial load the kite line imposes on the bearing, which
    # propagates through the bridles to preload the top of the TRPT shaft.
    # Bearing and sky-anchor positions from the settle are intentionally kept;
    # the operational settle below will re-equilibrate them at ω_rated.
    β_r = p.elevation_angle
    sd_r = [cos(β_r), 0.0, sin(β_r)]
    # `F_ax` is hoisted out of this `let` because the equilibrium realisability
    # closure at the end of the function re-scales its top tension and re-places
    # (Rod, 2026-09-19).
    F_ax = let
        if lift_device !== nothing
            hub_gid = sys.rotor.node_id
            # ── Matched-place twist + axial geometry (2026-09-11) ───────────
            # Solve the twist and the axial gap TOGETHER so each segment carries
            # the intended preload tension at its final twist.  The old restore
            # set the axial gap for the untwisted line and then twisted it, which
            # inflated the tension ~7× and left the state ~7× under-twisted — the
            # wind-up.  See `trpt_matched_place` and
            # docs/plans/2026-09-11-settle-ode-coherence.md.
            #
            # ORDER MATTERS (Rod, 2026-09-20).  The sky-anchor 2x2 is
            # ill-conditioned (the cyan and back lines are near-parallel there),
            # so the split must be evaluated at the hub the machine actually
            # occupies.  Measured on the campaign seed: the raw rigid placement
            # (|hub| 18.80 m) gives 172/390 N, the CONTRACTED placement above
            # (|hub| 16.97 m) gives 223/364 N, and the settled equilibrium is
            # 282/284 N.  So place FIRST, then cut the bridles and size the
            # transmission from `d_design` at the placed hub.
            F_ax_rigid = design_axial_preload(
                sys, p, lift_device, u0; omega_eq=ω_eq, wind_fn=wind_fn
            )
            placement = trpt_matched_place(sys, p, F_ax_rigid, τ_eq, ω_eq, wind_fn)
            hub_placed = placement.ctrs[Nr]
            d_design = apply_design_bridle_preload!(
                sys, u0, p, lift_device; omega_eq=ω_eq, hub_pos=hub_placed
            )
            F_ax_design = design_axial_preload(
                sys,
                p,
                lift_device,
                u0;
                omega_eq=ω_eq,
                wind_fn=wind_fn,
                hub_pos=hub_placed,
            )
            # Re-place at that top tension.  `trpt_matched_place` prescribes the
            # tension and derives the geometry, so a second pass costs O(Nr) and
            # hands the polish a state already at its operating equilibrium.
            placement = trpt_matched_place(sys, p, F_ax_design, τ_eq, ω_eq, wind_fn)
            # Write the matched placement into the state, then place the LIFT CHAIN
            # at the same geometry (2026-09-13): the bearing and sky anchor must
            # sit at the design point, not wherever the short equilibrium
            # relaxation left them, or the preloaded bridles can never reach their
            # design tension.
            for k in 1:Nr
                gid = sys.ring_ids[k]
                @views u_start[(3 * (gid - 1) + 1):(3 * gid)] .= placement.ctrs[k]
                u_start[6N + k] = placement.α[k]
            end
            bearing_design, sky_design = _design_lift_chain_geometry(
                sys, p, placement.ctrs[Nr]
            )
            for (gid, pos) in
                ((sys.bearing_id, bearing_design), (sys.sky_anchor_id, sky_design))
                @views u_start[(3 * (gid - 1) + 1):(3 * gid)] .= pos
                @views u_start[(3N + 3 * (gid - 1) + 1):(3N + 3 * gid)] .= 0.0
            end
            F_ax_design
        else
            for k in 1:Nr
                gid = sys.ring_ids[k]
                idx = (3 * (gid - 1) + 1):(3 * gid)
                u_start[idx] .= u0[idx]
            end
            Float64[]
        end
    end

    # Capture restored ring positions — pinned throughout the operational settle
    # to prevent dt²·(F/m) position drift from erasing the axial preload.
    preload_ring_pos = [
        u_start[(3 * (sys.ring_ids[k] - 1) + 1):(3 * sys.ring_ids[k])] for k in 1:Nr
    ]

    # Shaft direction for the legacy torque projections: with a lift device the
    # matched solve placed the rings along sd_r, so normalising the hub position
    # recovers that direction exactly.  (sd_r above is the fallback near origin.)
    hub_p_settled = u_start[(3 * (sys.rotor.node_id - 1) + 1):(3 * sys.rotor.node_id)]
    stride = 1 + p.n_lines * ROPE_NODES_PER_LINE

    # 1. Uniform ω — zero inter-ring velocity difference at t=0
    for ri in 1:Nr
        u_start[6N + Nr + ri] = ω_eq
    end

    # ── Operational settle — find bearing equilibrium at ω_rated ────────────
    # We must do this BEFORE bisection because the operational settle moves
    # the bearing, which changes the tilted ring plane. If we bisect before
    # the bearing moves, the initialized rope node positions will not match
    # the tilted basis used by the ODE during the actual simulation, causing
    # a visual disconnect and huge artificial tension spikes at t=0.
    #
    # Uses orbital_damp_rope_velocities! (same as the simulation loop) rather
    # than a flat velocity kill.  The flat kill zeroed orbital rope velocities,
    # producing a "rings spinning, ropes static" equilibrium that is inconsistent
    # with the simulation's orbital-preserving damper — the mismatch caused
    # visible power swings in the first ~2 s of every scenario rerun.
    # With orbital damping, the settle trains positions AND velocities to be
    # mutually consistent, so the first simulation frame is already smooth.
    # ── Active-winch settle handoff (2026-12-05, DECISIONS.md) ─────────────
    # Hand off BEFORE the settle loop: the drum regulates to the measured
    # force balance instead of the design constant, so the settle reel-in is
    # a small trim, not a ~2 m pull-down.  The drum stays live throughout
    # (a locked drum pinned the anchor onto a slack branch — 2026-12-04);
    # the end-of-settle handoff still re-anchors on the settled state.
    # The pre-settle state sits at the PLACED geometry, where the cyan line
    # reads ~zero; hand off with the DESIGN cyan preload so the balance is
    # the true one (2026-12-05 refinement).
    if backline isa ActiveWinchBackline && !backline.handoff_done
        T_cyan_design = if lift_device === nothing
            0.0
        else
            hub_ri_ps = (sys.nodes[sys.rotor.node_id]::RingNode).ring_idx
            r_top_ps = if isempty(sys.expansion_rotors)
                (sys.nodes[sys.rotor.node_id]::RingNode).radius
            else
                sys.effective_radii[hub_ri_ps]
            end
            design_preload_from_sky_anchor(
                p, lift_device; bearing_offset=bridle_bearing_offset(r_top_ps)
            )
        end
        initialize_active_winch!(
            backline, u_start, sys, p, lift_device, wind_fn; cyan_T=T_cyan_design
        )
    end

    let
        du2 = zeros(Float64, length(u_start))
        wind_use = wind_fn === nothing ? (pos, t) -> zeros(3) : wind_fn
        ode_params =
            lift_device === nothing ? (sys, p, wind_use) : (sys, p, wind_use, lift_device)
        ode_params = with_backline(ode_params, backline)
        dt_op = stable_dt_for_system(sys, p)
        n_op_use = n_op  # 6 s simulated — long enough for bearing+rope to
        # reach orbital equilibrium from any starting state

        for _ in 1:n_op_use
            fill!(du2, 0.0)
            # The winch regulates during the operational settle too (see
            # settle_to_equilibrium): the drum supplies the compliance, so the
            # machine settles on the taut branch, not the stiff-law slack one.
            if backline isa ActiveWinchBackline
                multibody_ode!(du2, u_start, ode_params, 0.0, dt_op)
            else
                multibody_ode!(du2, u_start, ode_params, 0.0)
            end
            @views u_start[(3N + 1):6N] .+= dt_op .* du2[(3N + 1):6N]
            @views u_start[1:3N] .+= dt_op .* u_start[(3N + 1):6N]
            @views u_start[(6N + Nr + 1):(6N + 2Nr)] .= ω_eq   # pin ω throughout

            # Damp rope nodes with the orbital-preserving damper (same as
            # the simulation loop) — trains rope positions/velocities to be
            # consistent with orbital motion so the first sim frame is smooth.
            orbital_damp_rope_velocities!(u_start, sys, p, 0.05, dt_op)

            # Ring centres should not drift during the settle — zero their
            # RopeNodes; ring translational DOFs are free otherwise.)
            for k in 1:Nr
                gid = sys.ring_ids[k]
                bv = 3N + 3*(gid-1) + 1
                u_start[bv:(bv + 2)] .= 0.0
            end
            # Pin ring positions to design preload — prevents dt²·(F/m) drift
            # from accumulating over 150 000 steps and erasing axial preload.
            for k in 1:Nr
                gid = sys.ring_ids[k]
                idx = (3 * (gid - 1) + 1):(3 * gid)
                u_start[idx] .= preload_ring_pos[k]
            end
            # Bearing and sky-anchor translational velocities: let them settle
            # naturally (they need to find equilibrium, not be pinned).
            u_start[1:3] .= 0.0   # ground ring position (fixed)
            u_start[(3N + 1):(3N + 3)] .= 0.0   # ground ring velocity (fixed)
            # Let the lift kite position lag-catch-up to the bearing's new position
            if lift_device !== nothing
                update_kite_pos!(sys, u_start, lift_device, p, dt_op)
            end
        end
        # All translational velocities to zero at the end — the subsequent
        # set_orbital_velocities! call is now redundant (rope nodes are
        # already at their orbital values) but kept as a consistency check.
        @views u_start[(3N + 1):6N] .= 0.0
    end

    # Now that the bearing has found its equilibrium, the tilt axis is stable.
    # Extract the tilted basis for the hub to use for all TRPT bisections.
    hub_gid = sys.rotor.node_id
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    pp1, pp2 = _tilted_ring_basis(u_start, sys, hub_gid, hub_ri)

    if lift_device === nothing
        # ── Legacy path: pinned-frame torque-chain bisection ────────────────
        # With no lift device there is no aero-derived axial preload, so the
        # matched-place solve in `trpt_matched_place` does not apply and the
        # original bisection is retained unchanged (control-map / calibration
        # scripts and several tests call the settle without a lift device).
        EA_rope = p.e_modulus * π * (p.tether_diameter / 2)^2
        sd = if norm(hub_p_settled) > 0.1
            hub_p_settled ./ norm(hub_p_settled)
        else
            sd_r
        end

        u_start[6N + 1] = 0.0   # ground ring: α = 0 (reference)
        α_cum = 0.0
        τ_target_a = τ_eq    # torque needed on the LOWER ring of the first segment

        for s in 1:(Nr - 1)
            gid_a = sys.ring_ids[s]
            gid_b = sys.ring_ids[s + 1]
            na = sys.nodes[gid_a]::RingNode
            nb = sys.nodes[gid_b]::RingNode

            ctr_a = u_start[(3 * (gid_a - 1) + 1):(3 * gid_a)]
            ctr_b = u_start[(3 * (gid_b - 1) + 1):(3 * gid_b)]

            # Natural segment length derived from sub_segs (supports non-uniform spacing)
            L_seg_s =
                ROPE_SUBSEGS * sys.sub_segs[(s - 1) * p.n_lines * ROPE_SUBSEGS + 1].length_0

            τ_fn_a =
                (Δα) -> begin
                    τ = 0.0
                    for j in 1:p.n_lines
                        pa_j = attachment_point(ctr_a, na.radius, α_cum, j, p.n_lines, pp1, pp2)
                        pb_j = attachment_point(
                            ctr_b, nb.radius, α_cum + Δα, j, p.n_lines, pp1, pp2
                        )
                        chord_j = norm(pb_j .- pa_j)
                        chord_j < 1e-9 && continue
                        T_j = EA_rope * max(0.0, (chord_j - L_seg_s) / L_seg_s)
                        dir_j = (pb_j .- pa_j) ./ chord_j
                        r_vec_a = pa_j .- ctr_a
                        τ += T_j * dot(cross(r_vec_a, dir_j), sd)
                    end
                    τ
                end

            # Rope is TENSION-ONLY: a non-positive target (an expansion rotor driving
            # harder than the generator absorbs, so the segment above it must brake)
            # is unreachable — the line goes slack and transmits ~0 torque.  The old
            # strictly-positive floor [0.001, π/4] railed here and delivered a spurious
            # +45 N·m instead (2026-08-25 finding).  Slack it explicitly.
            if τ_target_a <= 0.0
                Δα_eq = 0.0
                τ_b = 0.0
            else
                lo, hi = 0.001, π / 4
                for _ in 1:60
                    mid = (lo + hi) / 2
                    τ_fn_a(mid) < τ_target_a ? (lo = mid) : (hi = mid)
                end
                Δα_eq = (lo + hi) / 2

                τ_b = 0.0
                for j in 1:p.n_lines
                    pa_j = attachment_point(ctr_a, na.radius, α_cum, j, p.n_lines, pp1, pp2)
                    pb_j = attachment_point(
                        ctr_b, nb.radius, α_cum + Δα_eq, j, p.n_lines, pp1, pp2
                    )
                    chord_j = norm(pb_j .- pa_j)
                    chord_j < 1e-9 && continue
                    T_j = EA_rope * max(0.0, (chord_j - L_seg_s) / L_seg_s)
                    dir_j = (pb_j .- pa_j) ./ chord_j
                    r_vec_b = pb_j .- ctr_b
                    τ_b += T_j * dot(cross(r_vec_b, -dir_j), sd)
                end
            end

            # Expansion rotor aero-torque injection at ring b (2026-08-24, geometry
            # audit rule 3): the chain carries τ_gen below an expansion rotor but
            # τ_gen − τ_exp ABOVE it.  Winding the segment above for the full τ_gen
            # over-winds it — the ring then sees chain-torque > its own aero and
            # unwinds, collapsing the transmission (the 2-rotor stall).  Subtract the
            # rotor's driving torque from the target carried to the next segment.
            τ_exp_b = 0.0
            for er in sys.expansion_rotors
                er.ring_idx == nb.ring_idx || continue
                er_gid = sys.ring_ids[er.ring_idx]
                er_pos = u_start[(3 * (er_gid - 1) + 1):(3 * er_gid)]
                vw = wind_fn === nothing ? [p.v_wind_ref, 0.0, 0.0] : wind_fn(er_pos, 0.0)
                vw_mag = norm(vw)
                er_rnom = (sys.nodes[er_gid]::RingNode).radius
                τ_exp_b = expansion_rotor_forces(
                    er,
                    p.rho,
                    vw_mag,
                    ω_eq,
                    rad2deg(p.elevation_angle),
                    er_rnom,
                    100.0,
                    p.n_lines,
                )[3]
                break
            end
            τ_target_a = -τ_b - τ_exp_b   # next lower ring cancels ring_b's load AND the rotor's aero

            α_cum += Δα_eq
            u_start[6N + nb.ring_idx] = α_cum
        end
    end

    # 3. Rope nodes consistent with the equilibrium twist for each segment.
    # Runs on both paths: the ring twist is already final (matched solve for the
    # lift path, bisection for the legacy path).
    for s in 1:(Nr - 1)
        gid_a = sys.ring_ids[s]
        gid_b = sys.ring_ids[s + 1]
        na = sys.nodes[gid_a]::RingNode
        nb = sys.nodes[gid_b]::RingNode
        ctr_a = u_start[(3 * (gid_a - 1) + 1):(3 * gid_a)]
        ctr_b = u_start[(3 * (gid_b - 1) + 1):(3 * gid_b)]
        α_a = u_start[6N + na.ring_idx]
        α_b = u_start[6N + nb.ring_idx]
        for j in 1:p.n_lines
            pa = attachment_point(ctr_a, na.radius, α_a, j, p.n_lines, pp1, pp2)
            pb = attachment_point(ctr_b, nb.radius, α_b, j, p.n_lines, pp1, pp2)
            for m in 1:ROPE_NODES_PER_LINE
                frac = m / ROPE_SUBSEGS
                gid = (s - 1) * stride + 2 + (j - 1) * ROPE_NODES_PER_LINE + (m - 1)
                u_start[(3 * (gid - 1) + 1):(3 * gid)] .= pa .+ frac .* (pb .- pa)
            end
        end
    end

    # ── Final pass: operational-equilibrium polish (Barnes kinetic damping) ───
    # `settle_to_equilibrium` + the operational settle PLACE and RELAX the
    # machine; neither solves for equilibrium, so the handoff still carried a
    # 17 468 m/s^2 first-frame acceleration and a 238 N RingNode-11 imbalance.
    # Relax the positions onto the true OPERATING equilibrium here — under the
    # full force field the ODE integrates, including the spinning-cable drag —
    # holding omega and alpha, then re-establish the velocity field below.
    if operational_polish
        wind_polish = wind_fn === nothing ? (pos, t) -> zeros(3) : wind_fn
        ode_params_polish = if lift_device === nothing
            (sys, p, wind_polish)
        else
            (sys, p, wind_polish, lift_device)
        end
        ode_params_polish = with_backline(ode_params_polish, backline)
        _polish_operational_equilibrium!(
            u_start, sys, p, ode_params_polish; dt=polish_dt, max_iters=polish_iters
        )
        # The polish moved the sky anchor, but `sys.kite_pos` was last set by the
        # operational-settle loop.  Re-project the kite so the lift line is
        # exactly `line_length` at the handoff (`update_kite_pos!` holds it 100 %
        # taut by construction).  Without this the first ODE step can see a lift
        # line that reads slack because the anchor moved toward the kite.  `dt=0`
        # advances no lag time — the static solve elapses no time, so only the
        # length projection is wanted, not a rotation of the line.
        lift_device === nothing || update_kite_pos!(sys, u_start, lift_device, p, 0.0)

        # ── Realisability closure AT THE SOLVED EQUILIBRIUM (Rod, 2026-09-19) ─
        # `design_axial_preload` enforces demand ≤ 1/margin against the preload it
        # PRESCRIBES, but the polish returns the true equilibrium, whose segment
        # tension differs (measured 2026-09-19: 0.90x–1.32x of the preload, by
        # genome).  A preload-side check therefore does NOT bound the operating
        # point: the campaign winner sat at demand ≈ 1.06 at equilibrium and
        # wound through its crossing limit in the ODE window (test_evaluator_v13
        # B6).  Demand ∝ 1/T, so one measured correction lands on target; it
        # re-places and re-runs ONLY the DR (~3 s), and is skipped entirely for
        # genomes already inside the margin.
        if lift_device !== nothing && !isempty(F_ax)
            target = 1.0 / TRPT_REALISABILITY_TENSION_MARGIN
            for _ in 1:polish_realisability_max_corrections
                demand_eq = _trpt_equilibrium_demand(sys, p, u_start, τ_eq, ω_eq, wind_fn)
                # The discrete geometric crossing limit is the OTHER, tighter
                # criterion (2026-09-20): a settled machine can read a demand
                # inside the margin while its lines have already crossed, so both
                # must gate the correction.  `cross_eq` is computed from the
                # settled state's own α block and ring geometry.
                cross_eq = max_segment_cross_ratio(u_start, sys)
                # A non-finite demand, or one whose correction would exceed the
                # design-side preload bound, means the equilibrium has a slack or
                # degenerate segment.  That is NOT the bounded margin shortfall
                # this closure repairs, and scaling for it diverges the state.
                # Refuse and leave the polished state alone.
                isfinite(demand_eq) || break
                isfinite(cross_eq) || break
                worst_eq = max(demand_eq, cross_eq)
                worst_eq <= target * (1.0 + 1e-6) && break
                scale = worst_eq * TRPT_REALISABILITY_TENSION_MARGIN
                scale <= TRPT_REALISABILITY_MAX_PRELOAD_FACTOR || break
                F_ax = F_ax .+ (F_ax[end] * (scale - 1.0))
                # `trpt_matched_place` enforces the same two-sided floor, so a
                # raise that cannot clear crossing within the cap raises HERE
                # rather than placing a crossed machine (physics-topology.md §6).
                placement = trpt_matched_place(sys, p, F_ax, τ_eq, ω_eq, wind_fn)
                _place_trpt_design!(u_start, sys, p, placement; lift_device=lift_device)
                _polish_operational_equilibrium!(
                    u_start, sys, p, ode_params_polish; dt=polish_dt, max_iters=polish_iters
                )
                update_kite_pos!(sys, u_start, lift_device, p, 0.0)
            end
        end
    end

    set_orbital_velocities!(u_start, sys, p)
    @views u_start[(3N + 3 * (sys.ring_ids[1] - 1) + 1):(3N + 3 * sys.ring_ids[1])] .= 0.0

    # ── Active-winch handoff (WP3, 2026-12-04) ──────────────────────────────
    # Measure the SETTLED state and set the force-balance set point, so the
    # winch starts with zero error at the operating point.  The settle ran
    # with the drum regulating to the design tension, so the machine settled
    # on the taut branch; the handoff re-anchors the set point to the settled
    # balance (ratio-1) and the trim then holds the settled elevation.
    if backline isa ActiveWinchBackline
        initialize_active_winch!(backline, u_start, sys, p, lift_device, wind_fn)
    end

    sys.brake_engaged[] = false
    return u_start
end
export settle_to_operational_state
export design_preload_from_sky_anchor
export design_axial_preload
export trpt_matched_place
