@testset "dashboard build smoke test (headless)" begin
    # Verify the full pipeline runs without bounds errors.
    # This catches ring_ids[s+1] and similar issues before the user
    # launches the GLMakie dashboard.
    p = params_10kw()
    sys, u0 = build_kite_turbine_system(p)
    ld = rotary_lifter_default()

    println("  smoke: settling...")
    u_start = settle_to_operational_state(sys, u0, p, 9.5; lift_device=ld, n_op=30_000)

    N = sys.n_total
    Nr = sys.n_ring

    wind_fn = (pos, t) -> begin
        z = max(pos[3], 1.0)
        [p.v_wind_ref * (z / p.h_ref)^(1.0/7.0), 0.0, 0.0]
    end

    # dt DERIVED from the built system (2026-09-16, Rod), never a literal; the
    # sample interval and step count follow so the window and frame count hold.
    n_frames = 2
    dt = KiteTurbineDynamics.stable_dt_for_system(sys, p)
    SAVE_EVERY = max(1, round(Int, 0.04 / dt) ÷ n_frames)
    n_steps = SAVE_EVERY * n_frames
    frames = Vector{Vector{Float64}}(undef, n_frames)
    times = Vector{Float64}(undef, n_frames)

    println("  smoke: simulating $(n_steps*dt)s...")
    u = copy(u_start)
    let fi = 1
        run_canonical_sim!(
            u,
            sys,
            p,
            wind_fn,
            n_steps,
            dt;
            lift_device=ld,
            lin_damp=0.05,
            callback=(u_current, t_current, step) -> begin
                if step % SAVE_EVERY == 0 && fi <= n_frames
                    frames[fi] = copy(u_current)
                    times[fi] = t_current
                    fi += 1
                end
            end,
        )
    end

    println("  smoke: capturing SimFrames...")
    sim_frames = [
        capture_frame(frames[i], sys, p, times[i], wind_fn, ld) for i in 1:length(frames)
    ]
    peaks = capture_peaks(sim_frames)

    @test peaks.n_frames == n_frames
    @test all(isfinite(sf.T_max) for sf in sim_frames)
    @test all(isfinite(sf.P_kw) for sf in sim_frames)

    println("  smoke: dashboard data layer OK ($(n_frames) frames)")
end

@testset "tension label — one formatter for the frame and the receipt" begin
    # The 3D scene prints the peak tension in pixels. The same formatter feeds
    # any receipt that quotes it, so the two cannot drift apart.  The SWL half
    # comes from the diameter-scaled Stage 3 convention, never a literal.
    p = params_10kw()
    swl_ref = KiteTurbineDynamics.tether_swl(p.tether_diameter)
    @test KiteTurbineDynamics._tension_label_text(3099.9, swl_ref) ==
        "T_peak 3099.9 N\nSWL $(round(Int, swl_ref)) N"
    # the SWL half is generated from the function, never typed as a literal
    @test occursin(
        string(round(Int, swl_ref)), KiteTurbineDynamics._tension_label_text(1.0, swl_ref)
    )
    # one decimal place always, so a receipt can compare the string directly
    @test KiteTurbineDynamics._tension_label_text(3500.04, swl_ref) ==
        "T_peak 3500.0 N\nSWL $(round(Int, swl_ref)) N"
    # build_dashboard carries the default-on kwarg the render script relies on
    @test :tension_label in Base.kwarg_decl(first(methods(build_dashboard)))
end
