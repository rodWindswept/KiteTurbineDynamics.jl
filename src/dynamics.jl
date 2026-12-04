using LinearAlgebra

function multibody_ode!(du, u, params, t, dt::Float64=0.0)
    sys, p, wind_fn = params[1], params[2], params[3]
    lift_device = length(params) >= 4 ? params[4] : nothing
    spoke = length(params) >= 5 ? params[5] : nothing
    backline = length(params) >= 6 ? params[6] : nothing
    N = sys.n_total
    Nr = sys.n_ring
    g = [0.0, 0.0, -9.81]

    # ── Extract twist states ───────────────────────────────────────────────
    alpha = u[(6N + 1):(6N + Nr)]
    omega = u[(6N + Nr + 1):(6N + 2Nr)]

    # ── Initialise accumulators ────────────────────────────────────────────
    forces = [zeros(eltype(u), 3) for _ in 1:N]
    torques = zeros(eltype(u), Nr)

    # ── Shaft direction ────────────────────────────────────────────────────
    hub_gid = sys.rotor.node_id
    hub_pos = u[(3 * (hub_gid - 1) + 1):(3 * hub_gid)]
    hub_rmag = norm(hub_pos)
    shaft_dir = if hub_rmag > 0.1
        hub_pos ./ hub_rmag
    else
        [cos(p.elevation_angle), 0.0, sin(p.elevation_angle)]
    end

    # ── Canonical ring plane (Option A1, 2026-12-04) ────────────────────────
    # The synthetic bearing-offset tilt (0.1 rad/m gain) is retired from
    # physics.  Its closed loop (bearing drift → tilt → bridle geometry →
    # bridle force → bearing drift) had gain G = 0.1·h = 0.1664·R_hub: stable
    # at the 5 kW anchor (0.76 < 1) and exponentially unstable above
    # R_hub = 6.01 m, collapsing the lift chain inside the settle.  Every ring
    # attachment and every rotational-velocity direction now uses the
    # canonical shaft-normal plane (DECISIONS.md [2026-12-04]).
    perp1_tilt, perp2_tilt = shaft_perp_basis(shaft_dir)

    # Report the ring-plane normal — the shaft direction itself under A1 —
    # for the dashboard readers.
    hub_ri = (sys.nodes[hub_gid]::RingNode).ring_idx
    sys.ring_tilt_axis[hub_ri] = shaft_dir

    # ── Gravity on all nodes ───────────────────────────────────────────────
    for i in 1:N
        node = sys.nodes[i]
        m = if node isa RingNode
            node.mass
        elseif node isa RopeNode
            node.mass
        elseif node isa BearingNode
            node.mass
        elseif node isa SkyAnchorNode
            node.mass
        else
            error("unknown node type")
        end
        forces[i] .+= m .* g
    end

    # ── Aerodynamic drag on all intermediate ring tubes ─────────────────────
    # We apply this to the intermediate rings (2 to Nr-1), as they are
    # structural tubes exposed to wind. The hub has its own rotor thrust
    # formulation and the ground ring is fixed.
    for s in 2:(Nr - 1)
        ring_gid = sys.ring_ids[s]
        node = sys.nodes[ring_gid]::RingNode
        R = node.radius
        ri = node.ring_idx
        α_ring = alpha[ri]
        # Option A1 (2026-12-04): the synthetic tilt is retired — every ring,
        # hub and intermediates alike, uses the canonical shaft frame.
        rb1, rb2 = (perp1_tilt, perp2_tilt)
        # Design-aware tube outer diameter: the single authority
        # `ring_Do_at` — the R7 solved per-ring section when wired (via
        # build_system_from_v10), else the legacy `Do_top·(r/r_hub)^exp` taper
        # law, else 0.01396·√R.  Shared with the settle drag and the FEA so all
        # three validate the same tube (2026-09-10).
        Do_tube = ring_Do_at(sys, s, R, p)
        n_lines = p.n_lines
        L_beam = 2.0 * R * sin(π / n_lines)

        ctr_pos = u[(3 * (ring_gid - 1) + 1):(3 * ring_gid)]
        ctr_vel = u[(3 * N + 3 * (ring_gid - 1) + 1):(3 * N + 3 * ring_gid)]

        # Accumulate drag across all n_lines beam segments of the ring
        for j in 1:n_lines
            jnext = mod1(j + 1, n_lines)

            pa = attachment_point(ctr_pos, R, α_ring, j, n_lines, rb1, rb2)
            pb = attachment_point(ctr_pos, R, α_ring, jnext, n_lines, rb1, rb2)

            φ_a = α_ring + (j - 1) * (2π / n_lines)
            φ_b = α_ring + (jnext - 1) * (2π / n_lines)
            v_rot_a = omega[ri] * R * (-sin(φ_a) .* rb1 .+ cos(φ_a) .* rb2)
            v_rot_b = omega[ri] * R * (-sin(φ_b) .* rb1 .+ cos(φ_b) .* rb2)

            va = ctr_vel .+ v_rot_a
            vb = ctr_vel .+ v_rot_b

            mid_pos = (pa .+ pb) ./ 2.0
            v_wind_m = wind_fn(mid_pos, t)
            v_beam = (va .+ vb) ./ 2.0

            v_rel = v_wind_m .- v_beam
            dir_beam = (pb .- pa) ./ L_beam
            v_perp = v_rel .- dot(v_rel, dir_beam) .* dir_beam
            v_perp_m = norm(v_perp)

            if v_perp_m > 0.01
                drag_beam =
                    0.5 * p.rho * TUBE_DRAG_CD * Do_tube * L_beam * v_perp_m .* v_perp
                forces[ring_gid] .+= drag_beam
            end
        end
    end

    # ── Rope sub-segment forces ────────────────────────────────────────────
    # Pass tilted basis for TRPT sub-segments; bridles use shaft_dir internally
    compute_rope_forces!(
        forces, torques, u, alpha, sys, p, wind_fn, t, perp1_tilt, perp2_tilt
    )

    # ── Rotor/kite aero + generator torque ────────────────────────────────
    compute_ring_forces!(
        forces,
        torques,
        u,
        omega,
        sys,
        p,
        wind_fn,
        t,
        lift_device,
        spoke;
        backline=backline,
        dt=dt,
    )

    # ── Assemble du ────────────────────────────────────────────────────────
    for i in 1:N
        node = sys.nodes[i]
        bp = 3*(i-1)+1
        bv = 3N+3*(i-1)+1

        if node isa RingNode && node.is_fixed
            du[bp:(bp + 2)] .= 0.0
            du[bv:(bv + 2)] .= 0.0
        else
            du[bp:(bp + 2)] .= u[bv:(bv + 2)]        # d(pos)/dt = vel
            m = if node isa RingNode
                node.mass
            elseif node isa RopeNode
                node.mass
            elseif node isa BearingNode
                node.mass
            elseif node isa SkyAnchorNode
                node.mass
            else
                error("unknown node type")
            end
            du[bv:(bv + 2)] .= forces[i] ./ m    # d(vel)/dt = F/m
        end
    end

    # ── Twist states — only for RingNodes ─────────────────────────────────
    for node in sys.nodes
        node isa RingNode || continue
        ri = node.ring_idx
        I_z = node.inertia_z
        du[6N + ri] = omega[ri]
        du[6N + Nr + ri] = torques[ri] / I_z
    end

    return nothing
end
