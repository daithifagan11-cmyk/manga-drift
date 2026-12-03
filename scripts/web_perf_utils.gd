extends Object

## Returns true when running in a Web export, Compatibility renderer, or low-end target.
static func is_web() -> bool:
	return OS.has_feature("web") or RenderingServer.get_current_rendering_method() == "gl_compatibility"

## Strips heavy Forward+-only post-processing passes and clamps bloom for WebGL2 / Chromebook Compatibility.
static func optimize_environment_for_web(env: Environment) -> void:
	if env == null or not is_web():
		return
	env.ssao_enabled = false
	env.ssr_enabled = false
	env.volumetric_fog_enabled = false
	env.sdfgi_enabled = false
	env.ssil_enabled = false
	env.adjustment_enabled = false

	env.tonemap_exposure = minf(env.tonemap_exposure, 1.15)
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = 0.22
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.2
	env.glow_hdr_scale = 1.0
	env.glow_hdr_luminance_cap = 3.5

	env.fog_enabled = true
	env.fog_light_color = Color(0.10, 0.16, 0.28)
	env.fog_density = 0.0018
	env.fog_sky_affect = 0.25

## Disables costly secondary shadow-casting lights and keeps directional shadows compact.
static func optimize_lights_for_web(root_node: Node) -> void:
	if root_node == null or not is_web():
		return
	for node in root_node.find_children("", "Light3D", true, false):
		if node is DirectionalLight3D:
			var dir := node as DirectionalLight3D
			dir.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			dir.directional_shadow_max_distance = minf(dir.directional_shadow_max_distance, 120.0)
			dir.light_volumetric_fog_energy = 0.0
		elif node is OmniLight3D or node is SpotLight3D:
			var l := node as Light3D
			l.shadow_enabled = false
			l.light_volumetric_fog_energy = 0.0

## Applies lightweight resolution scaling & shadow caps on split-screen SubViewports.
static func configure_split_screen_viewport(vp: SubViewport) -> void:
	if vp == null:
		return
	vp.scaling_3d_scale = 0.75
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.msaa_2d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.positional_shadow_atlas_size = 512
	vp.positional_shadow_atlas_quad_0 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1
	vp.positional_shadow_atlas_quad_1 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_1
	vp.positional_shadow_atlas_quad_2 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_DISABLED
	vp.positional_shadow_atlas_quad_3 = Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_DISABLED

## Applies visibility distance culling on dense or detailed GeometryInstance3D nodes.
static func apply_visibility_range(node: GeometryInstance3D, end_dist: float, end_margin: float = 15.0) -> void:
	if node == null:
		return
	node.visibility_range_begin = 0.0
	node.visibility_range_end = end_dist
	node.visibility_range_end_margin = end_margin
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

## Applies both environment and lighting Web optimizations from a scene root or tree root.
static func optimize_scene_for_web(root_node: Node) -> void:
	if root_node == null or not is_web():
		return
	var world_env := root_node.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if world_env != null:
		optimize_environment_for_web(world_env.environment)
	optimize_lights_for_web(root_node)

## Disables shadow casting on dense decorative geometry subtrees (trees, crowd, bushes) on Web.
static func disable_shadows_on_subtree(root_node: Node) -> void:
	if root_node == null or not is_web():
		return
	if root_node is GeometryInstance3D:
		(root_node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in root_node.find_children("", "GeometryInstance3D", true, false):
		(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
