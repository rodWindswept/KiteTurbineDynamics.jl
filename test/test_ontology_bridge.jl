#!/usr/bin/env julia --project=.
#= test_ontology_bridge.jl — the ontology-CI bridge, tested end to end on
SYNTHETIC telemetry (no ODE). Standalone, like test_gate_v13.jl: not wired
into runtests.jl because it shells out to the Python evaluator.

The bridge: scripts/test_ontology_invariants.py evaluates the vendored
ontology-core.jsonld (v0.5.0, R61-R65) axiom expressions against
tests/ontology/telemetry.json via tests/ontology/binding.yaml. This test
proves every PASS, WARN, SKIP, FAIL-FATAL, and provenance-drift path without
running the ODE:

  B1  healthy synthetic telemetry passes all 5 axioms (exit 0, 0 SKIP),
  B2  Glauert tilted-disc violation (cp_disc > cp_glauert_max) fails fatal (exit 1),
  B3  wind-normal Betz warning (P above wind-normal Betz, cp_disc valid) warns (exit 0),
  B4  torsional torque-margin warning (collapse_margin <= 1.5) warns (exit 0),
  B5  torsional peak violation (twist_op_rad >= delta_peak_rad) fails fatal (exit 1),
  B6  n = 3 single slack line fails fatal under expression_n3 min(T_section) > 0 (exit 1),
  B7  unbound symbol (delta_peak: null) reports [SKIP] visibly, never [PASS],
  B8  stale expected_sources_sha256 in binding.yaml fails closed (exit 1).

Skips with a printed note when no python3+numpy is available.
=#
using Test, JSON3

const REPO = dirname(@__DIR__)
const EVAL_PY = joinpath(REPO, "scripts", "test_ontology_invariants.py")
const BIND_PATH = joinpath(REPO, "tests", "ontology", "binding.yaml")

function find_python()
    for candidate in ("python3", "/home/rod/Documents/kites/agents-k1/.venv/bin/python")
        if success(`$candidate -c "import numpy"`)
            return candidate
        end
    end
    return nothing
end

function run_eval(py::String, telemetry_path::String, binding_path::String)
    out = IOBuffer()
    proc = run(pipeline(ignorestatus(`$py $EVAL_PY $telemetry_path $binding_path`); stdout=out, stderr=out))
    return (ok = success(proc), output = String(take!(out)))
end

function synthetic_telemetry(;
    P_gen_w::Float64 = 6110.0,
    cp_disc::Float64 = 0.1615,
    cp_glauert_max::Float64 = 0.5192,
    gamma_rad::Float64 = deg2rad(30.0),
    torque_margin_min::Float64 = 2.40,
    twist_op_rad::Float64 = deg2rad(25.0),
    delta_peak_rad::Float64 = deg2rad(70.0),
    T::Matrix{Float64} = [100.0 110.0 95.0; 80.0 85.0 78.0],
    T_max::Union{Nothing, Matrix{Float64}} = nothing,
    tether_breaking_load_N::Float64 = 10000.0,
    tether_swl_N::Float64 = 5000.0,
    ring_fos_min::Float64 = 3.0,
    tip_speed_max_mps::Float64 = 45.0,
)
    n_sections, n_lines = size(T)
    Trows = [collect(T[s, :]) for s in 1:n_sections]  # row-major nested, like the exporter
    Tm = T_max === nothing ? T : T_max
    Trows_max = [collect(Tm[s, :]) for s in 1:size(Tm, 1)]
    slack = [count(T[s, :] .< 5.0) for s in 1:n_sections]
    return Dict(
        "machine" => "synthetic",
        "gate_ok" => true,
        "P_gen_final_kw" => P_gen_w / 1000.0,
        "P_gen_w" => P_gen_w,
        "w_gnd_final" => 1.0,
        "power_coefficient" => cp_disc / cos(gamma_rad),
        "swept_area_m2" => 50.0 * cos(gamma_rad),
        "A_swept_raw_m2" => 50.0,
        "v_wind_mps" => 11.0,
        "rho" => 1.225,
        "gamma_rad" => gamma_rad,
        "cp_disc" => cp_disc,
        "cp_glauert_max" => cp_glauert_max,
        "max_twist_ratio" => 0.29,
        "crossed" => false,
        "line_broken" => false,
        "torque_margin_min" => torque_margin_min,
        "twist_op_rad" => twist_op_rad,
        "delta_peak_rad" => delta_peak_rad,
        "tension_matrix" => Trows,
        "tension_matrix_max" => Trows_max,
        "tether_breaking_load_N" => tether_breaking_load_N,
        "tether_swl_N" => tether_swl_N,
        "ring_fos_min" => ring_fos_min,
        "tip_speed_max_mps" => tip_speed_max_mps,
        "n_sections" => n_sections,
        "n_lines" => n_lines,
        "slack_per_section" => slack,
    )
end

@testset "ontology CI bridge (v0.8.0 / R61-R68)" begin
    py = find_python()
    if py === nothing
        @info "SKIP: no python3 with numpy available; the ontology-bridge test cannot run"
        @test_skip true
        return
    end

    mktempdir() do dir
        write_tel(name, tel) = begin
            p = joinpath(dir, name)
            write(p, JSON3.write(tel))
            p
        end

        # B1: healthy synthetic telemetry passes all 11 axioms with zero skips
        healthy = write_tel("healthy.json", synthetic_telemetry())
        r1 = run_eval(py, healthy, BIND_PATH)
        @test r1.ok
        @test !occursin("[SKIP]", r1.output)
        @test count("[PASS]", r1.output) == 11

        # B2: Glauert tilted-disc Betz fatal violation
        glauert_bad = write_tel("glauert.json", synthetic_telemetry(cp_disc = 0.70))
        r2 = run_eval(py, glauert_bad, BIND_PATH)
        @test !r2.ok
        @test occursin("[FAIL-FATAL] betz_ceiling_tilted_disc", r2.output)

        # B3: wind-normal Betz warning (prints FAIL-WARN, exits 0)
        wn_warn = write_tel("wn_warn.json", synthetic_telemetry(P_gen_w = 25000.0, cp_disc = 0.45))
        r3 = run_eval(py, wn_warn, BIND_PATH)
        @test r3.ok
        @test occursin("[FAIL-WARN] betz_ceiling_wind_normal", r3.output)

        # B4: torsional torque-margin warning (prints FAIL-WARN, exits 0)
        margin_warn = write_tel("margin_warn.json", synthetic_telemetry(torque_margin_min = 1.25))
        r4 = run_eval(py, margin_warn, BIND_PATH)
        @test r4.ok
        @test occursin("[FAIL-WARN] torsional_stability_warning", r4.output)

        # B5: torsional peak fatal violation (delta_operating >= delta_peak)
        twist_bad = write_tel("twist_bad.json", synthetic_telemetry(twist_op_rad = deg2rad(72.0)))
        r5 = run_eval(py, twist_bad, BIND_PATH)
        @test !r5.ok
        @test occursin("[FAIL-FATAL] torsional_collapse_fatal", r5.output)

        # B6: n = 3 single slack line fails fatal under expression_n3 min(T_section) > 0
        slack_one = write_tel("slack_one.json", synthetic_telemetry(T = [100.0 110.0 95.0; 80.0 85.0 0.0]))
        r6 = run_eval(py, slack_one, BIND_PATH)
        @test !r6.ok
        @test occursin("[FAIL-FATAL] positive_tension_constraint", r6.output)

        # B7: unbound symbol reports [SKIP] visibly, never falsely passes
        bind_skip = joinpath(dir, "binding_skip.yaml")
        bind_txt = read(BIND_PATH, String)
        write(bind_skip, replace(bind_txt, "delta_peak: \"telemetry.delta_peak_rad\"" => "delta_peak: null"))
        r7 = run_eval(py, healthy, bind_skip)
        @test r7.ok
        @test occursin("[SKIP] torsional_collapse_fatal", r7.output)

        # B8: stale ws:sources_sha256 in binding.yaml fails closed (exit 1)
        bind_stale = joinpath(dir, "binding_stale.yaml")
        write(bind_stale, replace(bind_txt, r"expected_sources_sha256: \"[0-9a-f]+\"" => "expected_sources_sha256: \"0000deadbeef\""))
        r8 = run_eval(py, healthy, bind_stale)
        @test !r8.ok
        @test occursin("[FAIL-PROVENANCE]", r8.output)

        # B9: n = 8 general max_gap(phi[T_section > 0]) <= pi passes with 2 slack lines (max gap 3pi/4 <= pi)
        T8_ok = [100.0 100.0 0.0 0.0 100.0 100.0 100.0 100.0;
                 100.0 100.0 100.0 100.0 100.0 100.0 100.0 100.0]
        n8_ok = write_tel("n8_ok.json", synthetic_telemetry(T = T8_ok))
        r9 = run_eval(py, n8_ok, BIND_PATH)
        @test r9.ok
        @test occursin("[PASS] positive_tension_constraint: max_gap(phi[T_section > 0]) <= pi", r9.output)

        # B10: n = 8 with 4 consecutive slack lines fails fatal (max gap 5pi/4 > pi)
        T8_bad = [100.0 100.0 0.0 0.0 0.0 0.0 100.0 100.0;
                  100.0 100.0 100.0 100.0 100.0 100.0 100.0 100.0]
        n8_bad = write_tel("n8_bad.json", synthetic_telemetry(T = T8_bad))
        r10 = run_eval(py, n8_bad, BIND_PATH)
        @test !r10.ok
        @test occursin("[FAIL-FATAL] positive_tension_constraint", r10.output)

        # B11: ring buckling margin warning (1.0 < FoS_ring < 1.5 -> FAIL-WARN, exits 0)
        fos_warn = write_tel("fos_warn.json", synthetic_telemetry(ring_fos_min = 1.3))
        r11 = run_eval(py, fos_warn, BIND_PATH)
        @test r11.ok
        @test occursin("[FAIL-WARN] ring_buckling_margin_warning", r11.output)

        # B12: ring buckling fatal (FoS_ring <= 1.0 -> FAIL-FATAL, exits 1)
        fos_bad = write_tel("fos_bad.json", synthetic_telemetry(ring_fos_min = 0.9))
        r12 = run_eval(py, fos_bad, BIND_PATH)
        @test !r12.ok
        @test occursin("[FAIL-FATAL] ring_buckling_fatal", r12.output)

        # B13: tether SWL warning (T_swl < max(T_peak) < T_break -> FAIL-WARN, exits 0)
        swl_warn = write_tel("swl_warn.json", synthetic_telemetry(T_max = [6000.0 100.0 100.0; 100.0 100.0 100.0]))
        r13 = run_eval(py, swl_warn, BIND_PATH)
        @test r13.ok
        @test occursin("[FAIL-WARN] tether_swl_warning", r13.output)

        # B14: tether breakage fatal (max(T_peak) >= T_break -> FAIL-FATAL, exits 1)
        brk_bad = write_tel("brk_bad.json", synthetic_telemetry(T_max = [10500.0 100.0 100.0; 100.0 100.0 100.0]))
        r14 = run_eval(py, brk_bad, BIND_PATH)
        @test !r14.ok
        @test occursin("[FAIL-FATAL] tether_breakage_fatal", r14.output)

        # B15: tip-speed design warning (100 < V_tip <= 120 -> FAIL-WARN, exits 0)
        vtip_warn = write_tel("vtip_warn.json", synthetic_telemetry(tip_speed_max_mps = 105.0))
        r15 = run_eval(py, vtip_warn, BIND_PATH)
        @test r15.ok
        @test occursin("[FAIL-WARN] tip_speed_design_warning", r15.output)

        # B16: tip-speed ceiling fatal (V_tip > 120 -> FAIL-FATAL, exits 1)
        vtip_bad = write_tel("vtip_bad.json", synthetic_telemetry(tip_speed_max_mps = 125.0))
        r16 = run_eval(py, vtip_bad, BIND_PATH)
        @test !r16.ok
        @test occursin("[FAIL-FATAL] tip_speed_ceiling_fatal", r16.output)

        # B17: multi-scope (trpt,backline) activates backline_equilibrium_tension_fatal
        bind_bl = joinpath(dir, "binding_backline.yaml")
        bl_txt = replace(bind_txt, "scope: \"trpt\"" => "scope: \"trpt,backline\"")
        bl_txt = replace(
            bl_txt,
            "V_tip: \"telemetry.tip_speed_max_mps\"" =>
                "V_tip: \"telemetry.tip_speed_max_mps\"\n  T_back: \"telemetry.backline_tension_N\"\n  T_back_min: \"telemetry.backline_tension_min_N\"",
        )
        write(bind_bl, bl_txt)
        tel_bl_ok = synthetic_telemetry()
        tel_bl_ok["backline_tension_N"] = 315.0
        tel_bl_ok["backline_tension_min_N"] = 64.0
        r17_ok = run_eval(py, write_tel("bl_ok.json", tel_bl_ok), bind_bl)
        @test r17_ok.ok
        @test count("[PASS]", r17_ok.output) == 12

        tel_bl_bad = copy(tel_bl_ok)
        tel_bl_bad["backline_tension_N"] = 0.0
        r17_bad = run_eval(py, write_tel("bl_bad.json", tel_bl_bad), bind_bl)
        @test !r17_bad.ok
        @test occursin("[FAIL-FATAL] backline_equilibrium_tension_fatal", r17_bad.output)
    end
end
