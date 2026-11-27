# test_objective_seam.jl — the seam hygiene trio (2026-11-27, hermes seat,
# founder ruling on the external review): (a) the over-twist charge caps
# below the reject stamp, (b) the evaluator default start mode is :cold,
# (c) the seam adapter keeps its tier order after the rename.

@testset "objective seam hygiene" begin
    K = KiteTurbineDynamics

    # (a) TWIST_CHARGE_FLOOR = 1e-3 caps the charge at 1e6 kg-equivalent.
    # The runner stamps 1e9 on rejects, so a passing design in the old
    # inversion band (1 - 1e-4.5 < r < 1) now scores below every reject.
    @test K.TWIST_CHARGE_FLOOR == 1e-3
    @test K.twist_charge(0.5) ≈ K.W_TWIST_KG * 1.0
    @test K.twist_charge(0.0) == 0.0
    @test K.twist_charge(0.9) ≈ K.W_TWIST_KG * 81.0
    cap = K.W_TWIST_KG / K.TWIST_CHARGE_FLOOR^2   # 1e6 kg-equivalent
    # The floor binds inside the old inversion band, and the charge never
    # reaches the 1e9 reject stamp.
    for r in (1 - 1e-4, 1 - 1e-6, 1 - 1e-9)
        c = K.twist_charge(min(r, 1.0))
        @test c <= cap
        @test c < 1e9
    end
    @test isapprox(K.twist_charge(1 - 1e-9), cap; atol=1e-2)

    # (b) the default start mode is the trusted cold path.
    @test K.DEFAULT_START_MODE === :cold

    # (c) the renamed seam adapter keeps the tier order.
    stall  = K.objective_feasibility(1.0, Inf)   # below the floor: 10 + 24/25
    feas   = K.objective_feasibility(30.0, 1.0)  # FoS below design: 0.5
    viable = K.objective_feasibility(30.0, 2.0)  # feasible tier: -30/50
    @test stall > feas > viable
    @test K.objective_feasibility(30.0, NaN) == 12.0
end
