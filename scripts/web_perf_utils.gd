extends Object

## Returns true when running in a Web browser export or Compatibility renderer.
static func is_web() -> bool:
	return OS.has_feature("web") or RenderingServer.get_current_rendering_method() == "gl_compatibility"

## Strips heavy Forward+-only post-processing passes and clamps bloom for WebGL2 Compatibility.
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
	env.glow_intensity = 0.25
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.15
	env.glow_hdr_scale = 1.0
	env.glow_hdr_luminance_cap = 4.0

	env.fog_enabled = true
	env.fog_light_color = Color(0.10, 0.16, 0.28)
	env.fog_density = 0.0018
	env.fog_sky_affect = 0.25

## Disables costly secondary shadow-casting lights and switches directional shadows to orthogonal on Web.
static func optimize_lights_for_web(root_node: Node) -> void:
	if root_node == null or not is_web():
		return
	for node in root_node.find_children("", "Light3D", true, false):
		if node is DirectionalLight3D:
			var dir := node as DirectionalLight3D
			dir.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			dir.directional_shadow_max_distance = minf(dir.directional_shadow_max_distance, 180.0)
			dir.light_volumetric_fog_energy = 0.0
		elif node is OmniLight3D or node is SpotLight3D:
			var l := node as Light3D
			l.shadow_enabled = false
			l.light_volumetric_fog_energy = 0.0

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
