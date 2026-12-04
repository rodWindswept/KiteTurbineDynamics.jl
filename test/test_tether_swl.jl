# test/test_tether_swl.jl
#
# Fix 1 (Stage 3 lifter-scale refactor, 2026-12-03): the tether safe working
# load scales with the tether diameter.  The fixed TETHER_SWL constant of
# 3500 N is retired.
#
# Convention (Stage 3, awes-tension-performance run_stage3_ktd_campaign.jl):
#   SWL(d) = TETHER_ALLOWABLE_PA * (pi/4) * d^2
#   TETHER_ALLOWABLE_PA = 7.0e8 Pa = 1.4e9 Pa braided HMPE SK78 UTS / FoS 2
#   (Bosman 2013/2014; Joshi 2024).  The breaking load is 2 x the SWL.
#
# Industry cross-check (Marlow 12-strand Dyneema SK78, 2026 rope guide):
#   average MBL table: 3 mm 995 kg, 4 mm 2060 kg, 5 mm 2360 kg, 6 mm 3490 kg,
#   7 mm 5360 kg.  The 1.4 GPa area model reads 9896.0 N at 3 mm (+1.4 % vs
#   the 9757.6 N Marlow average at g = 9.80665) and 53878.3 N at 7 mm
#   (+2.5 % vs the 52563.6 N table value).  The pins below hold the model
#   inside 3 % of that table at the two reference diameters.

@testset "tether SWL scales with diameter (Stage 3 convention)" begin
    # 3 mm anchor: FoS 2 on the 1.4 GPa braided UTS
    @test isapprox(tether_swl(0.003), 4948.0084, atol=1e-3)
    # 7 mm: the gate-2 spoke diameter
    @test isapprox(tether_swl(0.007), 26939.1570, atol=1e-3)
    # Quadratic in diameter: doubling the diameter quadruples the SWL
    @test isapprox(tether_swl(0.006), 4.0 * tether_swl(0.003), rtol=1e-12)
    # The breaking load is the FoS-2 SWL times the safety factor
    @test isapprox(tether_breaking_load(0.003), 2.0 * tether_swl(0.003), rtol=1e-12)

    # Industry anchor: within 3 % of the Marlow SK78 average breaking load
    # at 3 mm (995 kg x g) and at 7 mm (5360 kg x g), g = 9.80665 m/s^2.
    @test isapprox(tether_breaking_load(0.003), 9757.61675, rtol=0.03)
    @test isapprox(tether_breaking_load(0.007), 52563.644, rtol=0.03)

    # Positive and monotone in diameter
    @test tether_swl(0.001) > 0.0
    @test tether_swl(0.010) > tether_swl(0.005)

    # Source guard: the ODE frame and the evaluator gate read the diameter
    # through the function; the fixed constant is gone from both sites.
    sf = read("src/sim_frame.jl", String)
    ov = read("src/objective_v10.jl", String)
    @test occursin("tether_swl", sf)
    @test occursin("tether_swl", ov)
    @test !occursin("TETHER_SWL", sf)
    @test !occursin("TETHER_SWL", ov)
end
