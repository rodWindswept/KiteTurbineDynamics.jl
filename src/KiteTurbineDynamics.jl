module KiteTurbineDynamics

__precompile__(false)

using LinearAlgebra, Printf, Statistics, JSON3

include("parameters.jl")
include("aerodynamics.jl")
include("expansion_rotor.jl")
include("structural_constants.jl")
include("expansion_stack.jl")
include("wind_profile.jl")
include("types.jl")
include("active_winch.jl")   # defines BacklineModel — needed by the backline kwargs of
# initialization.jl and ring_forces.jl (included later)
include("spacer_ring_design.jl")
using .SpacerRingDesignModule
include("geometry.jl")
include("initialization.jl")
include("expansion_analysis.jl")
include("shaft_moment.jl")
include("rope_forces.jl")
include("ring_forces.jl")
include("catenary.jl")
include("dynamics.jl")
include("structural_safety.jl")
include("ring_element_analysis.jl")
include("lift_kite.jl")
include("sim_frame.jl")
include("simulation.jl")
include("sim_runner.jl")    # DashboardState + build_rerun! (v2 refactor)
include("dashboard_panels.jl")  # Panel functions (v2 refactor)
include("soft_ramp_controller.jl")
include("visualization.jl")
include("dashboard_v2.jl")       # Single-window v2 cockpit (build_dashboard_v2)
include("trpt_optimization.jl")
include("builders_util.jl")      # V10 builder functions (formerly scripts/builders_util.jl)
include("trpt_axial_profiles.jl")
include("ring_spacing.jl")
include("trpt_twist_limit.jl")   # over-twist authority, Tulloch (4.34) — WP1 2026-09-25
include("bem.jl")
include("objective_v5.jl")
include("objective_v6.jl")
include("objective_v10.jl")
include("objective_evaluator.jl")   # shared windowed evaluator + result contract
include("objective_evaluator_ramp.jl")  # ramp-controller evaluator
include("objective_v11.jl")
include("objective_v12.jl")
include("objective_feasibility.jl")
include("headless_verify.jl")
include("economics.jl")

export SystemParams, GeometrySpec, MaterialSpec, AeroSpec, ControlSpec, BackLineSpec
export params_10kw,
    params_50kw, params_v5_10kw, params_v5_50kw, params_v5_safe_10kw, params_v6_50kw
export params_daisy
export mass_scale
export cp_at_tsr, ct_at_tsr, tether_drag_force, TETHER_DRAG_CD, TUBE_DRAG_CD
export set_tether_drag!, tether_drag_cd, tether_drag_model
export TETHER_DRAG_CD_PHYSICAL, TETHER_DRAG_CD_DAISY_LUMPED
export trpt_twist_limit,
    trpt_torque_capacity_axial,
    trpt_axial_force,
    trpt_torque_margin,
    trpt_torque_margin_scalar
export ExpansionRotorParams,
    expansion_rotor_forces, disc_rotor_forces, effective_radius, expansion_rotor_inertia
export EXP_CL_DESIGN, EXP_CD0_DESIGN, EXP_K_INDUCED
export solve_expansion_induction, expansion_cl, expansion_annulus_area
export set_expansion_physics!,
    expansion_physics, LEGACY_PHYSICS_PRE_2026_07_18, ExpansionPhysics
export GeneratorLoadMode, set_generator_load!
export EXP_CL_SLOPE, EXP_CL_MAX, EXP_PHI_DESIGN, EXP_THETA_I, EXP_TSR_DESIGN
export ExpansionStackConfig, build_expansion_stack
export expansion_airborne_mass, expansion_phi, expansion_radius_summary, expansion_telemetry
export wind_at_altitude, hub_altitude, steady_wind, wind_ramp, gust_event, turbulent_wind
export WindSiteSpec, SITE_DAISY, SITE_ANCHOR, site_wind, site_shear, at_site
export AbstractNode,
    RingNode, RopeNode, BearingNode, SkyAnchorNode, HubVertexNode, KiteTurbineSystem
export ROPE_SUBSEGS, ROPE_NODES_PER_LINE   # rope discretisation (2026-09-10)
export shaft_perp_basis, attachment_point, rope_helix_pos
export build_kite_turbine_system, build_kite_turbine_system_v5, state_size
export compute_rope_forces!, compute_ring_forces!, apply_brake_constraint!
export multibody_ode!
# Active tension-controlled back-line winch (WP3, 2026-12-04)
export BacklineModel, PassiveBungeeBackline, ActiveWinchBackline
export active_winch_tension, active_winch_t_set, active_winch_max_payout
export step_active_winch!, initialize_active_winch!, with_backline
export lift_node_mass, lift_line_damping_audit, lift_chain_diameter, apply_lift_chain_audit!
export ACTIVE_WINCH_T_MIN_FRAC,
    ACTIVE_WINCH_T_MIN_FLOOR_N,
    ACTIVE_WINCH_V_MAX_REF_MPS,
    ACTIVE_WINCH_C_DRUM_FRAC,
    ACTIVE_WINCH_TAU_ACCEL_S,
    ACTIVE_WINCH_TAU_ELEV_S,
    ACTIVE_WINCH_K_ELEV_REL,
    ACTIVE_WINCH_T_SET_RATE_TAU_S,
    ACTIVE_WINCH_L_MAX_FRAC,
    ACTIVE_WINCH_T_SET_MAX_FRAC,
    ACTIVE_WINCH_BETA_FURL_RAD
export BRIDLE_C_DAMP_N_S, CYAN_C_DAMP_N_S, BRIDLE_DIAM_DESIGN_M, CYAN_DIAM_DESIGN_M
export settle_to_equilibrium, simulate
export run_canonical_sim!,
    DepowerResult, run_pitch_depower!, override_params, update_kite_pos!
export set_orbital_velocities!, orbital_damp_rope_velocities!
export ring_safety_frame,
    ring_element_analysis,
    analyse_ring,
    tether_swl,
    tether_breaking_load,
    TETHER_UTS_BRAIDED_PA,
    TETHER_ALLOWABLE_PA,
    T_LIFT_REF_5KW_N,
    LIFT_LINE_EA_DESIGN_N,
    lifter_T_ref,
    lifter_scale_factor,
    back_line_T_design,
    bridle_EA,
    scaled_back_anchor_fwd_x,
    FOS_DESIGN,
    DO_SCALE,
    E_CFRP,
    G_CFRP,
    σ_CFRP_COMPR,
    tube_props,
    RingElementFrame,
    BeamResult,
    ground_station_forces
export SimFrame,
    DashboardState,
    ExtendedSimFrame,
    SimPeaks,
    capture_frame,
    capture_extended,
    build_rerun!,
    capture_peaks,
    get_generator_torque,
    generator_torque_cap,
    get_subsegment_tension,
    get_max_rope_tension,
    get_segment_tension
export build_dashboard, build_dashboard_v2
# Dashboard v2 panels (extracted, layout-agnostic) + shared helpers
export DashboardPalette, fos_str
export ring_health!,
    tension_chain!, torque_chain!, rotor_gauges!, twist_view!, config_panel!

# Soft-ramp k_mppt controller
export RampState, IDLE, RAMPING, HOLDING
export RampController, update_ramp!, reset!, state_label
export init_geometry!, min_twist_margin_deg, min_collapse_margin

# Catenary model
export catenary_forces, solve_catenary_a, dyneema_weight_Npm

# TRPT sizing optimization (Item B2)
export BeamProfile, PROFILE_CIRCULAR, PROFILE_ELLIPTICAL, PROFILE_AIRFOIL
export BeamSpec, TRPTDesign, EvalResult
export beam_section_properties, ring_radii, segment_axial_lengths, beam_spec_at_ring
export evaluate_design, baseline_design, search_bounds, design_from_vector, objective
export peak_hub_thrust
export OPT_E_CFRP, OPT_RHO_CFRP, OPT_KNUCKLE_MASS_KG, OPT_V_PEAK, OPT_FOS_REQUIRED
export OPT_DESIGN_LOAD_FACTOR
export M_BLADE_REF_KG   # unified blade-mass law reference (2026-08-22)
# Closed-form beam sizing (R7, 2026-09-10): the load-derived replacement for the
# four free beam genes.
export size_beams_closed_form,
    BeamSizing,
    solve_ring_Do,
    HELIX_LOAD_FACTOR,
    MIN_RING_DO_M,
    SIZING_FOS_MARGIN,
    tube_wall_thickness,
    ring_beam_mass,
    knuckle_mass_at_ring

# TRPT v2: enriched axial-profile family + 12-DoF search space (Phase A of cartography)
export AxialProfile,
    AXIAL_LINEAR, AXIAL_ELLIPTIC, AXIAL_PARABOLIC, AXIAL_TRUMPET, AXIAL_STRAIGHT_TAPER
export AXIAL_PROFILE_COUNT, axial_profile_name, axial_profile_from_index
export TRPTDesignV2, r_of_z, ring_z_positions
export search_bounds_v2, design_from_vector_v2, objective_v2, baseline_design_v2
export TRPT_V2_DIM

# TRPT v4: constant L/r ring spacing (replaces n_rings+taper_ratio with target_Lr+r_bottom)
export ring_spacing_v4, ring_spacing_v5
export TRPTDesignV4
export OPT_MAX_GROUND_RADIUS, TRPT_V4_DIM
export search_bounds_v4, design_from_vector_v4, objective_v4, baseline_design_v4

# TRPT v5: BEM-coupled rotor radius (n_lines drives rotor sizing via BEM.rotor_radius_for_power)
export BEM
export TRPTDesignV5
export search_bounds_v5, design_from_vector_v5, objective_v5, evaluate_design_v5
export TRPT_V6_DIM, search_bounds_v6, design_from_vector_v6, objective_v6
export estimate_effective_radii
export parasitic_drag_power
export TRPT_V10_DIM, search_bounds_v10, design_from_vector_v10, objective_v10
export TRPT_V11_DIM, search_bounds_v11, objective_v11
export objective_v11_warmstart, warmstart_with_k_bracket, v11_fitness
export evaluate_ramp, RAMP_CHUNK_S, RAMP_MAX_CHUNKS, RAMP_WINDOW_S
export objective_v12,
    objective_v12_warmstart,
    warmstart_with_k_bracket_v12,
    objective_v12_ramp,
    v12_fitness,
    mass_min_fitness
# Shared windowed evaluator (2026-08-09 consolidation)
export ObjectiveConfig,
    ObjectiveResult,
    evaluate_windowed,
    structural_pass_v10,
    with_k_bracket,
    twist_collapse_check,
    tip_speed_sanity_ok,
    TIP_SPEED_CEILING_MPS,
    rotor_betz_ok,
    rotor_axis_tilt_angle,
    betz_wind_normal_area,
    ROPE_BREAK_STRAIN
# Rotor → system-ring mapping (single authority)
export expansion_params_from_rotors
export objective_feasibility
export VALID_ROTOR_MASKS, N_VALID_MASKS, decode_rotor_mask
export RotorSpecV10, VerificationResult, headless_verify, headless_verify_structural
export solve_equilibrium_omega, solve_equilibrium_self_consistent

# V10 system builders (src/builders_util.jl)
export build_v10_tight, build_v10_tight_no_lowest

# Lift device types and analysis
export LiftDevice, SingleKiteParams, StackedKitesParams, RotaryLifterParams
export StackedLifterParams, sized_lifter_for
export single_kite_default, single_kite_sized, stacked_kites_default, rotary_lifter_default
export lift_force_steady, stack_tension_profile, topmost_kite_static_load
export tension_sensitivity, tension_cv, tension_cv_reduction
export required_kite_area, hub_lift_required, lift_margin, lift_area_vs_power
export autogyro_lift_required, autogyro_radius_for_lift

# Economics
export Economics,
    CostModel,
    default_cost_model_2026,
    compute_capital_cost,
    compute_lcoe,
    compute_carbon,
    competitor_comparison,
    compute_cost_breakdown,
    compute_mass_breakdown,
    compute_annual_energy,
    compute_annual_revenue

# Spacer Ring Structural Design Module
export CFRPProfile, CircularProfile, EllipticalProfile, AirfoilProfile
export CFRPMaterial, DEFAULT_CFRP
export CFRPTube, CircularTube, EllipticalTube, AirfoilTube
export AbstractEndCondition, FixedFixedEnds, PinPinEnds, effective_length_factor
export StrutProperties, strut_properties, utilisation, SpacerRingDesign

end
