extends Object

## Generates smoothed 1990s JDM drift car bodywork (AE86, RX-7, Silvia S13),
## subtly curved fenders, pop-up headlights, glowing amber taillights,
## and deep-dish SSR wheels with static mesh caching.

const WebPerfUtils = preload("res://scripts/web_perf_utils.gd")

static var _body_mesh_cache: Dictionary = {}
static var _wheel_mesh_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}

static func _shared_std_mat(key: String, init_fn: Callable) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	init_fn.call(mat)
	_mat_cache[key] = mat
	return mat

static func resolve_car_style(car_node: Node) -> String:
	if car_node == null:
		return "ae86"
	var explicit = car_node.get("car_style")
	if explicit is String and explicit != "":
		return explicit.to_lower()
	var path: String = car_node.scene_file_path.to_lower()
	if path.contains("rx7"):
		return "rx7"
	if path.contains("silvia") or path.contains("s13") or path.contains("s15"):
		return "s13"
	return "ae86"

static func apply_car_visuals(car_node: Node3D, forced_style: String = "", forced_widebody: int = -1) -> void:
	if car_node == null:
		return
	var style: String = forced_style if forced_style != "" else resolve_car_style(car_node)
	var has_wb: bool = false
	if forced_widebody >= 0:
		has_wb = forced_widebody > 0
	else:
		var mgr := car_node.get_node_or_null("/root/CarUpgradeManager")
		if mgr != null and mgr.has_method("is_widebody_installed"):
			has_wb = bool(mgr.call("is_widebody_installed", style))
	if "has_widebody" in car_node:
		car_node.has_widebody = has_wb
	var car_model := car_node.get_node_or_null("CarModel") as Node3D
	if car_model == null:
		return

	# Remove legacy capsule/sphere prototype geometry while keeping PopUpHeadlightL/R slots clean
	for child in car_model.get_children():
		if child.name == "PopUpHeadlightL" or child.name == "PopUpHeadlightR":
			continue
		car_model.remove_child(child)
		child.queue_free()

	var spec: Dictionary = _get_car_spec(style, has_wb)
	if "wheel_track_half_width" in car_node:
		car_node.wheel_track_half_width = float(spec["wheel_track"])
	var meshes: Dictionary = _get_or_build_body_meshes(style, spec, has_wb)

	# 1. Primary painted bodywork (smoothed JDM silhouette + subtly curved fenders)
	var paint_color: Color = spec["paint_color"]
	var paint_met: float = float(spec["paint_metallic"])
	var paint_mat := _shared_std_mat("paint_%s" % style, func(m: StandardMaterial3D):
		m.albedo_color = paint_color
		m.metallic = paint_met
		m.roughness = 0.24
		m.clearcoat_enabled = true
		m.clearcoat = 0.65
		m.clearcoat_roughness = 0.14
	)

	var body_inst := MeshInstance3D.new()
	body_inst.name = "CarBodyMesh"
	body_inst.mesh = meshes["body"]
	body_inst.material_override = paint_mat
	car_model.add_child(body_inst)

	# 2. Two-tone lower aero skirts / bumpers / wheel-arch trim
	var trim_color: Color = spec["trim_color"]
	var trim_mat := _shared_std_mat("trim_%s" % str(trim_color), func(m: StandardMaterial3D):
		m.albedo_color = trim_color
		m.metallic = 0.12
		m.roughness = 0.62
	)

	var trim_inst := MeshInstance3D.new()
	trim_inst.name = "LowerTrimMesh"
	trim_inst.mesh = meshes["trim"]
	trim_inst.material_override = trim_mat
	car_model.add_child(trim_inst)

	# 2b. Recessed matte dark inner wheel-well liners at all 4 wheel arches
	var liner_mat := _shared_std_mat("wheel_well_liner", func(m: StandardMaterial3D):
		m.albedo_color = Color(0.03, 0.03, 0.035)
		m.metallic = 0.0
		m.roughness = 0.94
	)

	var well_inst := MeshInstance3D.new()
	well_inst.name = "WheelWellMesh"
	well_inst.mesh = meshes["wells"]
	well_inst.material_override = liner_mat
	well_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	car_model.add_child(well_inst)

	# 2c. Tailored sculpted fender flares framing each wheel cutout
	var flare_mat := paint_mat if bool(spec.get("flare_body_color", true)) else trim_mat
	var flare_inst := MeshInstance3D.new()
	flare_inst.name = "FenderFlareMesh"
	flare_inst.mesh = meshes["flares"]
	flare_inst.material_override = flare_mat
	car_model.add_child(flare_inst)

	if has_wb:
		var aero_mat := _shared_std_mat("widebody_aero", func(m: StandardMaterial3D):
			m.albedo_color = Color(0.06, 0.065, 0.08)
			m.metallic = 0.30
			m.roughness = 0.42
		)

		if meshes.has("aero"):
			var aero_inst := MeshInstance3D.new()
			aero_inst.name = "WidebodyAeroMesh"
			aero_inst.mesh = meshes["aero"]
			aero_inst.material_override = aero_mat
			car_model.add_child(aero_inst)

		if meshes.has("rivets"):
			var rivet_mat := _shared_std_mat("widebody_rivets", func(m: StandardMaterial3D):
				m.albedo_color = Color(0.14, 0.14, 0.16)
				m.metallic = 0.85
				m.roughness = 0.28
			)
			var rivet_inst := MeshInstance3D.new()
			rivet_inst.name = "WidebodyRivetsMesh"
			rivet_inst.mesh = meshes["rivets"]
			rivet_inst.material_override = rivet_mat
			rivet_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			WebPerfUtils.apply_visibility_range(rivet_inst, 65.0, 10.0)
			car_model.add_child(rivet_inst)

	# 3. Dark tinted glass greenhouse & side windows (high specular & low roughness)
	var glass_mat := _shared_std_mat("cabin_glass", func(m: StandardMaterial3D):
		m.albedo_color = Color(0.03, 0.04, 0.06, 1.0)
		m.metallic = 0.45
		m.roughness = 0.05
		m.clearcoat_enabled = true
		m.clearcoat = 1.0
		m.clearcoat_roughness = 0.03
	)

	var glass_inst := MeshInstance3D.new()
	glass_inst.name = "CabinGlassMesh"
	glass_inst.mesh = meshes["glass"]
	glass_inst.material_override = glass_mat
	car_model.add_child(glass_inst)

	# 3b. Distinct door seams, B-pillars, side trim strips, and door handles
	var door_trim_mat := _shared_std_mat("door_details_trim", func(m: StandardMaterial3D):
		m.albedo_color = Color(0.07, 0.07, 0.09)
		m.metallic = 0.25
		m.roughness = 0.48
	)

	var door_inst := MeshInstance3D.new()
	door_inst.name = "DoorDetailsMesh"
	door_inst.mesh = meshes["doors"]
	door_inst.material_override = door_trim_mat
	door_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	WebPerfUtils.apply_visibility_range(door_inst, 65.0, 10.0)
	car_model.add_child(door_inst)

	# 4. Rear wing / ducktail spoiler tailored per JDM model
	var wing_mat := paint_mat if bool(spec["wing_body_color"]) else trim_mat
	var wing_inst := MeshInstance3D.new()
	wing_inst.name = "RearSpoilerMesh"
	wing_inst.mesh = meshes["wing"]
	wing_inst.material_override = wing_mat
	car_model.add_child(wing_inst)

	# 5. Front intercooler grille & rear exhaust tip
	var dark_grill := MeshInstance3D.new()
	dark_grill.name = "FrontGrilleMesh"
	var grill_box := BoxMesh.new()
	grill_box.size = Vector3(0.86, 0.17, 0.08)
	var grill_mat := _shared_std_mat("front_grille", func(m: StandardMaterial3D):
		m.albedo_color = Color(0.14, 0.15, 0.17)
		m.metallic = 0.55
		m.roughness = 0.45
	)
	grill_box.material = grill_mat
	dark_grill.mesh = grill_box
	dark_grill.position = Vector3(0.0, 0.34, -float(spec["front_z"]) - 0.02)
	car_model.add_child(dark_grill)

	var exhaust := MeshInstance3D.new()
	exhaust.name = "ExhaustPipe"
	var ex_cyl := CylinderMesh.new()
	ex_cyl.top_radius = 0.055
	ex_cyl.bottom_radius = 0.06
	ex_cyl.height = 0.24
	ex_cyl.radial_segments = 14
	var chrome_mat := _shared_std_mat("chrome_exhaust", func(m: StandardMaterial3D):
		m.albedo_color = Color(0.86, 0.88, 0.91)
		m.metallic = 0.92
		m.roughness = 0.16
	)
	ex_cyl.material = chrome_mat
	exhaust.mesh = ex_cyl
	exhaust.rotation.x = PI * 0.5
	exhaust.position = Vector3(-0.50, 0.28, float(spec["rear_z"]) + 0.04)
	car_model.add_child(exhaust)

	# 6. Pop-up headlights (clean beveled wedge housings + warm halogen glass lenses)
	_apply_popup_headlights(car_model, spec, trim_mat)

	# 7. Glowing warm amber taillights (preserved under name "TaillightRed" for brake pulsing)
	var amber_mat := _shared_std_mat("amber_taillight", func(m: StandardMaterial3D):
		m.albedo_color = Color(1.0, 0.54, 0.08)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.46, 0.04)
		m.emission_energy_multiplier = 3.2
		m.roughness = 0.2
	)

	var tail_bar := MeshInstance3D.new()
	tail_bar.name = "TaillightRed"
	var tail_box := BoxMesh.new()
	tail_box.size = Vector3(float(spec["half_width"]) * 1.62, 0.095, 0.06)
	tail_box.material = amber_mat
	tail_bar.mesh = tail_box
	tail_bar.position = Vector3(0.0, float(spec["tail_y"]), float(spec["rear_z"]) + 0.01)
	car_model.add_child(tail_bar)

	var tail_housing := MeshInstance3D.new()
	tail_housing.name = "TaillightBezel"
	var bezel_box := BoxMesh.new()
	bezel_box.size = Vector3(float(spec["half_width"]) * 1.72, 0.145, 0.04)
	bezel_box.material = trim_mat
	tail_housing.mesh = bezel_box
	tail_housing.position = Vector3(0.0, float(spec["tail_y"]), float(spec["rear_z"]) - 0.005)
	car_model.add_child(tail_housing)

	var brake_light := car_node.get_node_or_null("BrakeLight") as OmniLight3D
	if brake_light != null:
		brake_light.light_color = Color(1.0, 0.48, 0.08)

	if "taillight_mesh" in car_node:
		car_node.taillight_mesh = tail_bar
	if car_node.has_method("_setup_visual_lighting"):
		car_node._setup_visual_lighting()

	# 8. Deep-dish SSR wheels on all 4 corners
	_apply_ssr_wheels(car_node, spec)

static func _apply_popup_headlights(car_model: Node3D, spec: Dictionary, trim_mat: Material) -> void:
	var pod_mat := StandardMaterial3D.new()
	pod_mat.albedo_color = spec["paint_color"]
	pod_mat.metallic = spec["paint_metallic"]
	pod_mat.roughness = 0.28

	var lens_mat := StandardMaterial3D.new()
	lens_mat.albedo_color = Color(1.0, 0.94, 0.78)
	lens_mat.emission_enabled = true
	lens_mat.emission = Color(1.0, 0.90, 0.68)
	lens_mat.emission_energy_multiplier = 2.8

	var hx: float = float(spec["half_width"]) * 0.64
	var hz: float = -float(spec["front_z"]) + (0.28 if str(spec["wing_type"]) == "lip" else 0.34)
	var hy: float = float(spec["hood_y"]) + float(spec.get("headlight_y_offset", 0.04))
	var is_coupe_lamps: bool = bool(spec.get("fixed_coupe_headlights", false))

	for idx in range(2):
		var node_name: String = "PopUpHeadlightL" if idx == 0 else "PopUpHeadlightR"
		var side: float = -1.0 if idx == 0 else 1.0
		var popup := car_model.get_node_or_null(node_name) as Node3D
		if popup == null:
			continue
		popup.position = Vector3(side * hx, hy, hz)

		var pod := popup.get_node_or_null("Pod") as MeshInstance3D
		if pod != null:
			var pod_box := BoxMesh.new()
			pod_box.size = Vector3(0.36, 0.09, 0.22) if is_coupe_lamps else Vector3(0.32, 0.14, 0.26)
			pod_box.material = pod_mat
			pod.mesh = pod_box
			pod.transform = Transform3D(Basis(Vector3.RIGHT, 0.05 if is_coupe_lamps else 0.16), Vector3.ZERO)

		var lens := popup.get_node_or_null("Lens") as MeshInstance3D
		if lens != null:
			var lens_box := BoxMesh.new()
			lens_box.size = Vector3(0.33, 0.075, 0.035) if is_coupe_lamps else Vector3(0.27, 0.105, 0.035)
			lens_box.material = lens_mat
			lens.mesh = lens_box
			lens.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, -0.005, -0.115 if is_coupe_lamps else -0.132))

		if popup.get_node_or_null("Bezel") == null:
			var bezel := MeshInstance3D.new()
			bezel.name = "Bezel"
			var b_box := BoxMesh.new()
			b_box.size = Vector3(0.35, 0.088, 0.03) if is_coupe_lamps else Vector3(0.30, 0.125, 0.03)
			b_box.material = trim_mat
			bezel.mesh = b_box
			bezel.position = Vector3(0.0, -0.005, -0.105 if is_coupe_lamps else -0.12)
			popup.add_child(bezel)

static func _apply_ssr_wheels(car_node: Node3D, spec: Dictionary) -> void:
	var x_front: float = float(spec["wheel_x_front"])
	var x_rear: float = float(spec["wheel_x_rear"])
	var w_y: float = float(spec["wheel_y"])
	var w_rad: float = float(spec["wheel_radius"])
	var w_rest: float = float(spec["wheel_rest"])
	var w_travel: float = float(spec["wheel_travel"])
	var r_scale: float = w_rad / 0.35
	var x_scale: float = 0.96 if bool(spec.get("wb_installed", false)) else 0.88

	var wheel_specs := [
		{"name": "WheelFL", "side": -1.0, "x": x_front},
		{"name": "WheelFR", "side": 1.0, "x": x_front},
		{"name": "WheelRL", "side": -1.0, "x": x_rear},
		{"name": "WheelRR", "side": 1.0, "x": x_rear},
	]
	var center_color: Color = spec["wheel_center_color"]
	for ws in wheel_specs:
		var wheel := car_node.get_node_or_null(ws["name"]) as VehicleWheel3D
		if wheel == null:
			continue
		var side_sign: float = float(ws["side"])
		wheel.position.x = side_sign * float(ws["x"])
		wheel.position.y = w_y
		wheel.wheel_radius = w_rad
		wheel.wheel_rest_length = w_rest
		wheel.suspension_travel = w_travel

		for child in wheel.get_children():
			if child is GPUParticles3D:
				child.position = Vector3(0.0, -w_rad * 0.72, 0.2)
				continue
			wheel.remove_child(child)
			child.queue_free()

		var ssr_meshes := _get_or_build_ssr_wheel_meshes(side_sign, center_color)
		var mesh_scale := Vector3(x_scale, r_scale, r_scale)

		var tire := MeshInstance3D.new()
		tire.name = "TireMesh"
		tire.mesh = ssr_meshes["tire"]
		tire.scale = mesh_scale
		wheel.add_child(tire)

		var lip := MeshInstance3D.new()
		lip.name = "SSRDeepDishLip"
		lip.mesh = ssr_meshes["barrel"]
		lip.scale = mesh_scale
		wheel.add_child(lip)

		var face := MeshInstance3D.new()
		face.name = "SSRCenterFace"
		face.mesh = ssr_meshes["center"]
		face.scale = mesh_scale
		wheel.add_child(face)

static func _get_car_spec(style: String, has_widebody: bool = false) -> Dictionary:
	var spec: Dictionary
	match style:
		"rx7":
			# Mazda RX-7 FD: Lowest, widest, curvy long-hood fastback with pronounced blister fenders
			spec = {
				"paint_color": Color(0.08, 0.21, 0.50), # Sapphire / Montego Blue
				"paint_metallic": 0.42,
				"trim_color": Color(0.09, 0.10, 0.12),
				"wheel_center_color": Color(0.78, 0.68, 0.40), # Champagne SSR gold
				"half_width": 0.94,
				"wheel_track": 0.85,
				"wheel_x_front": 0.83,
				"wheel_x_rear": 0.85,
				"wheel_y": 0.335,
				"wheel_radius": 0.315,
				"wheel_rest": 0.18,
				"wheel_travel": 0.22,
				"front_z": 2.20,
				"rear_z": 2.06,
				"hood_y": 0.55,
				"belt_y": 0.69,
				"roof_y": 1.13,
				"tail_y": 0.61,
				"fender_flare": 0.105,
				"front_taper": 0.22,
				"rear_taper": 0.14,
				"waist_pinch": 0.045,
				"nose_drop": 0.18,
				"tumblehome": 0.56,
				"ws_bot_z": -0.44,
				"ws_top_z": 0.08,
				"rg_top_z": 0.44,
				"rg_bot_z": 1.64,
				"b_z": 0.34,
				"headlight_y_offset": 0.025,
				"fixed_coupe_headlights": false,
				"wing_type": "hoop",
				"wing_body_color": true,
				"flare_depth": 0.072,
				"flare_width": 0.085,
				"flare_body_color": true,
				"flare_bevel": 0.35,
			}
		"s13":
			# Nissan Silvia S13: Elongated, low-slung notchback coupe (long hood, short rear glass, long flat trunk deck)
			spec = {
				"paint_color": Color(0.80, 0.11, 0.14), # Crimson Cherry Red
				"paint_metallic": 0.28,
				"trim_color": Color(0.13, 0.14, 0.17), # S13 two-tone gunmetal lower
				"wheel_center_color": Color(0.75, 0.56, 0.22), # Bronze-gold SSR
				"half_width": 0.86,
				"wheel_track": 0.78,
				"wheel_x_front": 0.77,
				"wheel_x_rear": 0.78,
				"wheel_y": 0.340,
				"wheel_radius": 0.320,
				"wheel_rest": 0.18,
				"wheel_travel": 0.22,
				"front_z": 2.18,
				"rear_z": 2.14,
				"hood_y": 0.58,
				"belt_y": 0.71,
				"roof_y": 1.17,
				"tail_y": 0.64,
				"fender_flare": 0.068,
				"front_taper": 0.13,
				"rear_taper": 0.08,
				"waist_pinch": 0.012,
				"nose_drop": 0.15,
				"tumblehome": 0.66,
				"ws_bot_z": -0.52,
				"ws_top_z": -0.02,
				"rg_top_z": 0.42,
				"rg_bot_z": 0.96, # Classic S13 notchback short rear glass -> long rear trunk deck
				"b_z": 0.28,
				"headlight_y_offset": -0.02,
				"fixed_coupe_headlights": true,
				"wing_type": "lip",
				"wing_body_color": true,
				"flare_depth": 0.055,
				"flare_width": 0.065,
				"flare_body_color": true,
				"flare_bevel": 0.75,
			}
		_:
			# Toyota AE86: Compact upright 3-door hatchback/liftback, taller cabin, sloped hatch glass & ducktail
			spec = {
				"paint_color": Color(0.93, 0.94, 0.95), # Classic AE86 Panda White
				"paint_metallic": 0.12,
				"trim_color": Color(0.08, 0.08, 0.10), # Panda black bumpers & skirts
				"wheel_center_color": Color(0.72, 0.54, 0.22), # Vintage SSR gold
				"half_width": 0.82,
				"wheel_track": 0.76,
				"wheel_x_front": 0.75,
				"wheel_x_rear": 0.76,
				"wheel_y": 0.355,
				"wheel_radius": 0.335,
				"wheel_rest": 0.20,
				"wheel_travel": 0.24,
				"front_z": 1.94,
				"rear_z": 1.90,
				"hood_y": 0.64,
				"belt_y": 0.76,
				"roof_y": 1.29,
				"tail_y": 0.68,
				"fender_flare": 0.055,
				"front_taper": 0.08,
				"rear_taper": 0.06,
				"waist_pinch": 0.0,
				"nose_drop": 0.13,
				"tumblehome": 0.75,
				"ws_bot_z": -0.68,
				"ws_top_z": -0.22,
				"rg_top_z": 0.56,
				"rg_bot_z": 1.66, # Classic AE86 sloped rear liftback hatch glass
				"b_z": 0.30,
				"headlight_y_offset": 0.055,
				"fixed_coupe_headlights": false,
				"wing_type": "ducktail",
				"wing_body_color": false,
				"flare_depth": 0.048,
				"flare_width": 0.055,
				"flare_body_color": false,
				"flare_bevel": 0.95,
			}

	spec["wb_installed"] = has_widebody
	if has_widebody:
		spec["flare_depth"] = float(spec["flare_depth"]) + 0.058
		spec["flare_width"] = float(spec["flare_width"]) + 0.024
		spec["wheel_track"] = float(spec["wheel_track"]) + 0.045
		spec["wheel_x_front"] = float(spec["wheel_x_front"]) + 0.045
		spec["wheel_x_rear"] = float(spec["wheel_x_rear"]) + 0.045
	return spec

static func _get_or_build_body_meshes(style: String, spec: Dictionary, has_widebody: bool = false) -> Dictionary:
	var cache_key: String = "%s_%s" % [style, "wb" if has_widebody else "stock"]
	if _body_mesh_cache.has(cache_key):
		return _body_mesh_cache[cache_key]

	var body_st := SurfaceTool.new()
	body_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trim_st := SurfaceTool.new()
	trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glass_st := SurfaceTool.new()
	glass_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hw_base: float = float(spec["half_width"])
	var fz: float = float(spec["front_z"])
	var rz: float = float(spec["rear_z"])
	var hood_y: float = float(spec["hood_y"])
	var belt_y: float = float(spec["belt_y"])
	var roof_y: float = float(spec["roof_y"])
	var flare: float = float(spec["fender_flare"])
	var front_taper_amt: float = float(spec["front_taper"])
	var rear_taper_amt: float = float(spec["rear_taper"])
	var waist_pinch_amt: float = float(spec["waist_pinch"])
	var nose_drop_amt: float = float(spec["nose_drop"])
	var tumble: float = float(spec["tumblehome"])
	var ws_bot: float = float(spec["ws_bot_z"])
	var ws_top: float = float(spec["ws_top_z"])
	var rg_top: float = float(spec["rg_top_z"])
	var rg_bot: float = float(spec["rg_bot_z"])

	# Longitudinal stations (front -Z to rear +Z), including dense arch stations around +/-1.25
	var raw_stations: Array[float] = [
		-fz,
		-fz + 0.14,
		-fz + 0.42,
		-1.70, -1.66, -1.56, -1.42, -1.25, -1.08, -0.94, -0.84, -0.80,
		ws_bot,
		ws_top,
		0.15,
		rg_top,
		lerpf(rg_top, rg_bot, 0.5),
		rg_bot,
		0.80, 0.84, 0.94, 1.08, 1.25, 1.42, 1.56, 1.66, 1.70,
		rz - 0.36,
		rz - 0.12,
		rz
	]
	raw_stations.sort()
	var z_stations: Array[float] = []
	for zs in raw_stations:
		if z_stations.is_empty() or absf(zs - z_stations[z_stations.size() - 1]) > 0.015:
			z_stations.append(zs)

	var body_rings: Array = []
	var trim_rings: Array = []
	var well_center_y: float = float(spec["wheel_y"])
	var well_radius_z: float = 0.43
	var well_radius_y: float = float(spec["wheel_radius"]) + 0.075
	var well_inner_x: float = maxf(0.42, hw_base - 0.36)

	for z in z_stations:
		# Per-model front nose & rear overhang taper + Coke-bottle waist tuck between axles
		var end_taper: float = 1.0
		if z < -1.35:
			var t_f: float = clampf((-1.35 - z) / maxf(0.1, fz - 1.35), 0.0, 1.0)
			end_taper = 1.0 - front_taper_amt * (t_f * t_f)
		elif z > 1.35:
			var t_r: float = clampf((z - 1.35) / maxf(0.1, rz - 1.35), 0.0, 1.0)
			end_taper = 1.0 - rear_taper_amt * (t_r * t_r)
		elif absf(z) < 0.85 and waist_pinch_amt > 0.0:
			end_taper -= waist_pinch_amt * (1.0 - pow(z / 0.85, 2.0))

		# Subtly curved blister flare + sculpted arch crown clearance around front (-1.25) & rear (+1.25) axles
		var arch_swell: float = 0.0
		var arch_profile: float = 0.0
		var arch_h: float = 0.22
		var inside_arch: bool = false
		for axle_z in [-1.25, 1.25]:
			var dist_a: float = absf(z - axle_z)
			if dist_a < 0.48:
				var factor: float = 0.5 + 0.5 * cos(PI * dist_a / 0.48)
				arch_swell = maxf(arch_swell, flare * factor)
				arch_profile = maxf(arch_profile, factor)
			if dist_a < well_radius_z - 0.015:
				inside_arch = true
				var t_a: float = clampf(dist_a / well_radius_z, 0.0, 1.0)
				arch_h = maxf(arch_h, well_center_y + sqrt(maxf(0.0, 1.0 - t_a * t_a)) * well_radius_y)

		var w_belt: float = hw_base * end_taper + arch_swell * 0.78
		var w_flare: float = hw_base * end_taper + arch_swell + 0.030
		var w_sill: float = (hw_base - 0.04) * end_taper + arch_swell * 0.52

		# Upper deck & roofline curve height at station z
		var y_deck: float = belt_y
		var w_upper: float = w_belt * 0.90
		var y_shoulder: float = belt_y

		if z < ws_bot:
			var t_hood: float = clampf((z - (-fz)) / maxf(0.1, ws_bot - (-fz)), 0.0, 1.0)
			y_deck = lerpf(hood_y - nose_drop_amt, belt_y + 0.02, smoothstep(0.0, 1.0, t_hood))
			# Keep sculpted front fender crowns smoothly above the wheel well arch ceiling
			var min_arch_top: float = well_center_y + well_radius_y + 0.035
			y_deck = maxf(y_deck, lerpf(y_deck, min_arch_top, arch_profile))
			y_shoulder = maxf(y_deck - 0.035, lerpf(y_deck - 0.035, min_arch_top - 0.015, arch_profile))
			w_upper = maxf(w_belt * lerpf(0.76 - front_taper_amt * 0.22, 0.90, t_hood), w_flare * (0.93 if arch_profile > 0.2 else 0.0))
		elif z <= ws_top:
			var t_ws: float = (z - ws_bot) / maxf(0.05, ws_top - ws_bot)
			y_deck = lerpf(belt_y + 0.02, roof_y, smoothstep(0.0, 1.0, t_ws))
			y_shoulder = belt_y + 0.02
			w_upper = w_belt * lerpf(0.88, tumble, t_ws)
		elif z <= rg_top:
			y_deck = roof_y + 0.025
			y_shoulder = belt_y + 0.02
			w_upper = w_belt * tumble
		elif z <= rg_bot:
			var t_rg: float = (z - rg_top) / maxf(0.05, rg_bot - rg_top)
			var tail_deck_y: float = belt_y + 0.03
			y_deck = lerpf(roof_y + 0.01, tail_deck_y, smoothstep(0.0, 1.0, t_rg))
			y_shoulder = belt_y + 0.02
			w_upper = w_belt * lerpf(tumble, 0.86, t_rg)
		else:
			var t_trunk: float = clampf((z - rg_bot) / maxf(0.1, rz - rg_bot), 0.0, 1.0)
			y_deck = lerpf(belt_y + 0.03, belt_y - 0.02, t_trunk)
			y_shoulder = y_deck - 0.03
			w_upper = w_belt * lerpf(0.88, 0.80, t_trunk)

		# Recess lower trim & lower body edge inward to well_inner_x inside wheel arches so tires never clip painted sides
		var x_trim_low: float = well_inner_x * 0.90 if inside_arch else w_sill * 0.72
		var x_trim_mid: float = well_inner_x if inside_arch else w_sill
		var x_trim_top: float = well_inner_x * 1.02 if inside_arch else w_flare * 0.99
		var trim_bot_y: float = 0.22
		var trim_top_y: float = 0.47 if inside_arch else minf(0.49, y_shoulder - 0.03)

		var x_body_low: float = well_inner_x if inside_arch else w_sill * 0.96
		var y_body_low: float = 0.46 if inside_arch else (trim_top_y - 0.01)
		var y_body_mid: float = maxf(y_body_low + 0.03, arch_h) if inside_arch else maxf(y_body_low + 0.04, 0.56)
		var y_body_sh: float = maxf(y_body_mid + 0.02, y_shoulder)

		var body_ring: Array[Vector3] = [
			Vector3(-x_body_low, y_body_low, z),
			Vector3(-w_flare, y_body_mid, z),
			Vector3(-w_belt, y_body_sh, z),
			Vector3(-w_upper, y_deck - 0.02, z),
			Vector3(0.0, y_deck + (0.018 if z >= ws_top and z <= rg_top else 0.008), z),
			Vector3(w_upper, y_deck - 0.02, z),
			Vector3(w_belt, y_body_sh, z),
			Vector3(w_flare, y_body_mid, z),
			Vector3(x_body_low, y_body_low, z),
		]
		body_rings.append(body_ring)

		var trim_ring: Array[Vector3] = [
			Vector3(-x_trim_low, trim_bot_y, z),
			Vector3(-x_trim_mid, trim_bot_y + 0.025, z),
			Vector3(-x_trim_top, trim_top_y, z),
			Vector3(x_trim_top, trim_top_y, z),
			Vector3(x_trim_mid, trim_bot_y + 0.025, z),
			Vector3(x_trim_low, trim_bot_y, z),
		]
		trim_rings.append(trim_ring)

	_loft_closed_rings(body_st, body_rings)
	_loft_closed_rings(trim_st, trim_rings)

	# Recessed matte inner wheel-well liners + tailored sculpted fender flares
	var well_st := SurfaceTool.new()
	well_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_wheel_wells(well_st, spec, well_center_y, well_radius_z, well_radius_y, well_inner_x)

	var flare_st := SurfaceTool.new()
	flare_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_fender_flares(flare_st, spec, well_center_y, well_radius_z, well_radius_y)

	# Build inset dark glass greenhouse overlay following exact smoothstep cabin curvature
	_build_greenhouse_glass(glass_st, spec)

	# Build visible door seams, B-pillars, beltline rub strips, and door handles
	var door_st := SurfaceTool.new()
	door_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_door_details(door_st, spec)

	# Build spoiler mesh per style
	var wing_st := SurfaceTool.new()
	wing_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_build_spoiler_mesh(wing_st, spec)

	body_st.generate_normals()
	trim_st.generate_normals()
	well_st.generate_normals()
	flare_st.generate_normals()
	glass_st.generate_normals()
	door_st.generate_normals()
	wing_st.generate_normals()

	var result := {
		"body": body_st.commit(),
		"trim": trim_st.commit(),
		"wells": well_st.commit(),
		"flares": flare_st.commit(),
		"glass": glass_st.commit(),
		"doors": door_st.commit(),
		"wing": wing_st.commit(),
	}
	if has_widebody:
		var aero_st := SurfaceTool.new()
		aero_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_build_widebody_aero(aero_st, spec)
		aero_st.generate_normals()
		result["aero"] = aero_st.commit()

		var rivets_st := SurfaceTool.new()
		rivets_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_build_widebody_rivets(rivets_st, spec, well_center_y, well_radius_z, well_radius_y)
		rivets_st.generate_normals()
		result["rivets"] = rivets_st.commit()

	_body_mesh_cache[cache_key] = result
	return result

static func _loft_closed_rings(st: SurfaceTool, rings: Array) -> void:
	if rings.size() < 2:
		return
	var ring_count: int = rings.size()
	var pt_count: int = rings[0].size()

	for i in range(ring_count - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for j in range(pt_count):
			var j_next: int = (j + 1) % pt_count
			# Ring perimeter runs left-bottom -> top -> right-bottom; z advances front (-Z) -> rear (+Z)
			_add_quad(st, r1[j], r0[j], r0[j_next], r1[j_next])

	# Front cap (-Z) and Rear cap (+Z) via fan from ring centroid
	_cap_ring(st, rings[0], false)
	_cap_ring(st, rings[ring_count - 1], true)

static func _cap_ring(st: SurfaceTool, ring: Array, face_rear: bool) -> void:
	var center := Vector3.ZERO
	for p in ring:
		center += p
	center /= float(ring.size())
	var n: int = ring.size()
	for j in range(n):
		var a: Vector3 = ring[j]
		var b: Vector3 = ring[(j + 1) % n]
		if face_rear:
			st.add_vertex(center)
			st.add_vertex(a)
			st.add_vertex(b)
		else:
			st.add_vertex(center)
			st.add_vertex(b)
			st.add_vertex(a)

static func _add_oriented_tri(st: SurfaceTool, ref_outward_from: Vector3, a: Vector3, b: Vector3, c: Vector3) -> void:
	var out_dir: Vector3 = ((a + b + c) / 3.0) - ref_outward_from
	if (c - a).cross(b - a).dot(out_dir) >= 0.0:
		st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
	else:
		st.add_vertex(a); st.add_vertex(c); st.add_vertex(b)

static func _add_oriented_quad(st: SurfaceTool, ref_outward_from: Vector3, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_add_oriented_tri(st, ref_outward_from, a, b, c)
	_add_oriented_tri(st, ref_outward_from, a, c, d)

static func _build_wheel_wells(
	st: SurfaceTool,
	spec: Dictionary,
	well_center_y: float,
	well_radius_z: float,
	well_radius_y: float,
	well_inner_x: float
) -> void:
	var hw_base: float = float(spec["half_width"])
	var flare: float = float(spec["fender_flare"])
	var segs: int = 12

	for axle_z in [-1.25, 1.25]:
		var wx: float = float(spec["wheel_x_front"] if axle_z < 0.0 else spec["wheel_x_rear"])
		for side in [-1.0, 1.0]:
			var hub := Vector3(side * wx, well_center_y, axle_z)
			# Reference point behind the well (deep inside chassis) so normals point TOWARD the tire/viewer
			var backing_ref := Vector3(side * (well_inner_x - 0.35), well_center_y, axle_z)
			var arch_pts_out: Array[Vector3] = []
			var arch_pts_in: Array[Vector3] = []

			# Start low vertical apron (-Z end), curve smoothly over arch, end low apron (+Z end)
			for i in range(segs + 1):
				var theta: float = (float(i) / float(segs)) * PI
				var z_p: float = axle_z + cos(theta) * well_radius_z
				var y_p: float = well_center_y + sin(theta) * well_radius_y
				var swell: float = flare * (0.5 + 0.5 * cos(PI * clampf(absf(z_p - axle_z) / 0.48, 0.0, 1.0)))
				var x_out: float = hw_base + swell + 0.025
				arch_pts_out.append(Vector3(side * x_out, y_p, z_p))
				arch_pts_in.append(Vector3(side * well_inner_x, y_p, z_p))

			# Lower front/rear apron extensions down to y = 0.21
			var p_rear_low_out := Vector3(arch_pts_out[0].x, 0.21, axle_z + well_radius_z)
			var p_rear_low_in := Vector3(side * well_inner_x, 0.21, axle_z + well_radius_z)
			var p_front_low_out := Vector3(arch_pts_out[segs].x, 0.21, axle_z - well_radius_z)
			var p_front_low_in := Vector3(side * well_inner_x, 0.21, axle_z - well_radius_z)
			var ring_out: Array[Vector3] = [p_rear_low_out]
			var ring_in: Array[Vector3] = [p_rear_low_in]
			for k in range(arch_pts_out.size()):
				ring_out.append(arch_pts_out[k])
				ring_in.append(arch_pts_in[k])
			ring_out.append(p_front_low_out)
			ring_in.append(p_front_low_in)

			# Inner backing wall facing out toward tire (+side * X)
			var back_center := Vector3(side * well_inner_x, well_center_y, axle_z)
			for k in range(ring_in.size() - 1):
				_add_oriented_tri(st, backing_ref, back_center, ring_in[k], ring_in[k + 1])

			# Curved dark inner liner arch ceiling & side walls facing inward toward tire hub
			for k in range(ring_out.size() - 1):
				var mid_p: Vector3 = (ring_out[k] + ring_out[k + 1] + ring_in[k] + ring_in[k + 1]) * 0.25
				var face_ref: Vector3 = mid_p + (mid_p - hub).normalized() * 0.5
				_add_oriented_quad(st, face_ref, ring_out[k], ring_in[k], ring_in[k + 1], ring_out[k + 1])

static func _build_fender_flares(
	st: SurfaceTool,
	spec: Dictionary,
	well_center_y: float,
	well_radius_z: float,
	well_radius_y: float
) -> void:
	var hw_base: float = float(spec["half_width"])
	var flare: float = float(spec["fender_flare"])
	var flare_depth: float = float(spec.get("flare_depth", 0.055))
	var flare_width: float = float(spec.get("flare_width", 0.065))
	var bevel: float = float(spec.get("flare_bevel", 0.6))
	var segs: int = 12

	for axle_z in [-1.25, 1.25]:
		for side in [-1.0, 1.0]:
			var inner_ref := Vector3(side * (hw_base - 0.28), well_center_y, axle_z)
			var row_in: Array[Vector3] = []
			var row_crest: Array[Vector3] = []
			var row_blend: Array[Vector3] = []

			for i in range(segs + 1):
				var theta: float = (float(i) / float(segs)) * PI
				var taper_end: float = sin(theta) # smoothly fades flare depth at bottom skirt ends
				var local_depth: float = flare_depth * (0.45 + 0.55 * taper_end)

				var cos_t: float = cos(theta)
				var sin_t: float = sin(theta)
				var z_in: float = axle_z + cos_t * (well_radius_z - 0.005)
				var y_in: float = maxf(0.22, well_center_y + sin_t * (well_radius_y - 0.005))

				var z_cr: float = axle_z + cos_t * (well_radius_z + flare_width * 0.55)
				var y_cr: float = maxf(0.22, well_center_y + sin_t * (well_radius_y + flare_width * 0.55))

				var z_bl: float = axle_z + cos_t * (well_radius_z + flare_width)
				var y_bl: float = maxf(0.22, well_center_y + sin_t * (well_radius_y + flare_width))

				var swell: float = flare * (0.5 + 0.5 * cos(PI * clampf(absf(z_cr - axle_z) / 0.48, 0.0, 1.0)))
				var x_body: float = hw_base + swell + 0.025

				row_in.append(Vector3(side * (x_body - 0.012), y_in, z_in))
				row_crest.append(Vector3(side * (x_body + local_depth), y_cr, z_cr))
				row_blend.append(Vector3(side * (x_body + local_depth * (0.28 * (1.0 - bevel * 0.4))), y_bl, z_bl))

			for k in range(segs):
				_add_oriented_quad(st, inner_ref, row_in[k], row_crest[k], row_crest[k + 1], row_in[k + 1])
				_add_oriented_quad(st, inner_ref, row_crest[k], row_blend[k], row_blend[k + 1], row_crest[k + 1])

static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)

static func _build_greenhouse_glass(st: SurfaceTool, spec: Dictionary) -> void:
	var hw: float = float(spec["half_width"])
	var belt_y: float = float(spec["belt_y"])
	var roof_y: float = float(spec["roof_y"])
	var tumble: float = float(spec["tumblehome"])
	var ws_bot: float = float(spec["ws_bot_z"])
	var ws_top: float = float(spec["ws_top_z"])
	var rg_top: float = float(spec["rg_top_z"])
	var rg_bot: float = float(spec["rg_bot_z"])
	var y_proud: float = 0.022

	# Front windshield following smoothstep curve across 4 strips so white body never clips through
	var ws_ts: Array[float] = [0.06, 0.35, 0.65, 0.94]
	for k in range(ws_ts.size() - 1):
		var t0 := ws_ts[k]
		var t1 := ws_ts[k + 1]
		var z0 := lerpf(ws_bot, ws_top, t0)
		var z1 := lerpf(ws_bot, ws_top, t1)
		var y0 := lerpf(belt_y + 0.02, roof_y, smoothstep(0.0, 1.0, t0)) + y_proud
		var y1 := lerpf(belt_y + 0.02, roof_y, smoothstep(0.0, 1.0, t1)) + y_proud
		var w0 := hw * lerpf(0.88, tumble, t0) * 0.86
		var w1 := hw * lerpf(0.88, tumble, t1) * 0.86
		_add_quad(st, Vector3(w0, y0, z0), Vector3(w1, y1, z1), Vector3(-w1, y1, z1), Vector3(-w0, y0, z0))

	# Rear glass (fastback hatch or S13 notchback) following exact smoothstep rear curve
	var rg_ts: Array[float] = [0.06, 0.35, 0.65, 0.94]
	for k in range(rg_ts.size() - 1):
		var t0 := rg_ts[k]
		var t1 := rg_ts[k + 1]
		var z0 := lerpf(rg_top, rg_bot, t0)
		var z1 := lerpf(rg_top, rg_bot, t1)
		var y0 := lerpf(roof_y + 0.01, belt_y + 0.03, smoothstep(0.0, 1.0, t0)) + y_proud
		var y1 := lerpf(roof_y + 0.01, belt_y + 0.03, smoothstep(0.0, 1.0, t1)) + y_proud
		var w0 := hw * lerpf(tumble, 0.86, t0) * 0.84
		var w1 := hw * lerpf(tumble, 0.86, t1) * 0.84
		_add_quad(st, Vector3(-w1, y1, z1), Vector3(-w0, y0, z0), Vector3(w0, y0, z0), Vector3(w1, y1, z1))

	# Left & right side greenhouse windows (door glass + rear quarter glass separated by B-pillar gap)
	var b_z: float = float(spec.get("b_z", 0.28))
	var waist_pinch: float = float(spec.get("waist_pinch", 0.0))
	var x_low: float = (hw - waist_pinch * 0.45) * 0.92 + 0.024
	var x_high: float = (hw - waist_pinch * 0.35) * tumble * 0.98 + 0.024
	var y_win_bot: float = belt_y + 0.045
	var y_win_top: float = roof_y - 0.045
	var rq_bot_end: float = minf(rg_bot - 0.08, maxf(b_z + 0.20, rg_top + 0.24))
	var rq_top_end: float = maxf(b_z + 0.08, rg_top - 0.03)
	var side_segments := [
		[ws_bot + 0.16, b_z - 0.035, ws_top + 0.04, b_z - 0.035],   # Main door window
		[b_z + 0.035, rq_bot_end, b_z + 0.035, rq_top_end],         # Rear quarter window tailored to hatch/coupe
	]
	for seg in side_segments:
		var zb0: float = seg[0]
		var zb1: float = seg[1]
		var zt0: float = seg[2]
		var zt1: float = seg[3]
		if zb1 <= zb0 or zt1 <= zt0:
			continue
		# Left (-X)
		_add_quad(
			st,
			Vector3(-x_low, y_win_bot, zb1),
			Vector3(-x_low, y_win_bot, zb0),
			Vector3(-x_high, y_win_top, zt0),
			Vector3(-x_high, y_win_top, zt1)
		)
		# Right (+X)
		_add_quad(
			st,
			Vector3(x_low, y_win_bot, zb0),
			Vector3(x_low, y_win_bot, zb1),
			Vector3(x_high, y_win_top, zt1),
			Vector3(x_high, y_win_top, zt0)
		)

static func _build_door_details(st: SurfaceTool, spec: Dictionary) -> void:
	var hw: float = float(spec["half_width"])
	var belt_y: float = float(spec["belt_y"])
	var roof_y: float = float(spec["roof_y"])
	var tumble: float = float(spec["tumblehome"])
	var ws_bot: float = float(spec["ws_bot_z"])
	var b_z: float = float(spec.get("b_z", 0.28))
	var waist_pinch: float = float(spec.get("waist_pinch", 0.0))

	var eff_hw: float = hw - waist_pinch * 0.5
	var x_flank: float = eff_hw + 0.016
	var x_belt: float = eff_hw + 0.008
	var x_handle: float = eff_hw + 0.022
	var door_front_z: float = ws_bot - 0.02
	var door_rear_z: float = b_z + 0.12

	for side in [-1.0, 1.0]:
		# 1. Vertical front & rear door panel seams
		_add_box_to_st(st, Vector3(side * x_flank, 0.60, door_front_z), Vector3(0.014, 0.22, 0.018))
		_add_box_to_st(st, Vector3(side * x_flank, 0.60, door_rear_z), Vector3(0.014, 0.22, 0.018))
		# 2. Horizontal side molding / character strip contrasting against door skin
		_add_box_to_st(st, Vector3(side * x_flank, 0.56, (door_front_z + door_rear_z) * 0.5), Vector3(0.018, 0.030, door_rear_z - door_front_z))
		# 3. Crisp dark window sill beltline trim
		var belt_mid_z: float = (door_front_z + door_rear_z + 0.25) * 0.5
		_add_box_to_st(st, Vector3(side * (x_belt * 0.94), belt_y + 0.025, belt_mid_z), Vector3(0.022, 0.025, (door_rear_z - door_front_z) + 0.28))
		# 4. Recessed door handle near rear door seam
		_add_box_to_st(st, Vector3(side * x_handle, belt_y - 0.06, door_rear_z - 0.14), Vector3(0.026, 0.034, 0.16))

		# 5. B-pillar vertical divider between front door window and rear quarter window
		var x_p_bot: float = side * (eff_hw * 0.92 + 0.025)
		var x_p_top: float = side * (eff_hw * tumble * 0.98 + 0.025)
		var y_p_bot: float = belt_y + 0.035
		var y_p_top: float = roof_y - 0.025
		var half_w_p: float = 0.032
		if side < 0.0:
			_add_quad(st, Vector3(x_p_bot, y_p_bot, b_z + half_w_p), Vector3(x_p_bot, y_p_bot, b_z - half_w_p), Vector3(x_p_top, y_p_top, b_z - half_w_p), Vector3(x_p_top, y_p_top, b_z + half_w_p))
		else:
			_add_quad(st, Vector3(x_p_bot, y_p_bot, b_z - half_w_p), Vector3(x_p_bot, y_p_bot, b_z + half_w_p), Vector3(x_p_top, y_p_top, b_z + half_w_p), Vector3(x_p_top, y_p_top, b_z - half_w_p))

static func _build_widebody_aero(st: SurfaceTool, spec: Dictionary) -> void:
	var hw: float = float(spec["half_width"])
	var fz: float = float(spec["front_z"])
	var rz: float = float(spec["rear_z"])
	var flare_depth: float = float(spec.get("flare_depth", 0.11))

	# 1. Aggressive deep front chin splitter / lip + twin splitter support struts
	var splitter_w: float = (hw + flare_depth * 0.48) * 1.98
	_add_box_to_st(st, Vector3(0.0, 0.185, -fz - 0.055), Vector3(splitter_w, 0.036, 0.24))
	_add_box_to_st(st, Vector3(-hw * 0.72, 0.225, -fz - 0.03), Vector3(0.045, 0.085, 0.16))
	_add_box_to_st(st, Vector3(hw * 0.72, 0.225, -fz - 0.03), Vector3(0.045, 0.085, 0.16))

	# 2. Wide sculpted side skirts between front (-1.25) and rear (+1.25) wheel cutouts
	var skirt_len: float = 1.54
	var skirt_x: float = hw + flare_depth * 0.56
	for side in [-1.0, 1.0]:
		_add_box_to_st(st, Vector3(side * skirt_x, 0.20, 0.0), Vector3(0.11, 0.065, skirt_len))
		# Vertical side-skirt rear winglets right ahead of rear arch
		_add_box_to_st(st, Vector3(side * (skirt_x + 0.04), 0.245, 0.72), Vector3(0.025, 0.12, 0.12))

	# 3. Rear under-bumper diffuser tray & 4 vertical aero strakes
	_add_box_to_st(st, Vector3(0.0, 0.19, rz + 0.02), Vector3(hw * 1.64, 0.035, 0.20))
	for fx in [-0.52, -0.18, 0.18, 0.52]:
		_add_box_to_st(st, Vector3(fx, 0.225, rz + 0.045), Vector3(0.028, 0.095, 0.16))

static func _build_widebody_rivets(
	st: SurfaceTool,
	spec: Dictionary,
	well_center_y: float,
	well_radius_z: float,
	well_radius_y: float
) -> void:
	var hw_base: float = float(spec["half_width"])
	var flare: float = float(spec["fender_flare"])
	var flare_depth: float = float(spec.get("flare_depth", 0.11))
	var flare_width: float = float(spec.get("flare_width", 0.085))
	var r_rad_z: float = well_radius_z + flare_width * 0.65
	var r_rad_y: float = well_radius_y + flare_width * 0.65
	for axle_z in [-1.25, 1.25]:
		for side in [-1.0, 1.0]:
			for k in range(1, 7):
				var theta: float = (float(k) / 7.0) * PI
				var taper_end: float = sin(theta)
				var z_p: float = axle_z + cos(theta) * r_rad_z
				var y_p: float = well_center_y + sin(theta) * r_rad_y
				var swell: float = flare * (0.5 + 0.5 * cos(PI * clampf(absf(z_p - axle_z) / 0.48, 0.0, 1.0)))
				var x_crest: float = hw_base + swell + 0.025 + flare_depth * (0.45 + 0.55 * taper_end)
				_add_box_to_st(st, Vector3(side * (x_crest - 0.004), y_p, z_p), Vector3(0.022, 0.020, 0.020))

static func _build_spoiler_mesh(st: SurfaceTool, spec: Dictionary) -> void:
	var rz: float = float(spec["rear_z"])
	var belt_y: float = float(spec["belt_y"])
	var wing_type: String = str(spec["wing_type"])
	var hw: float = float(spec["half_width"]) * 0.80
	var is_wb: bool = bool(spec.get("wb_installed", false))

	if is_wb:
		if wing_type == "ducktail":
			# Aggressive tall widebody AE86 GT ducktail + upper drift blade
			_add_box_to_st(st, Vector3(0.0, belt_y + 0.095, rz - 0.08), Vector3(hw * 2.18, 0.14, 0.18))
			_add_box_to_st(st, Vector3(-hw * 1.08, belt_y + 0.10, rz - 0.08), Vector3(0.04, 0.18, 0.22))
			_add_box_to_st(st, Vector3(hw * 1.08, belt_y + 0.10, rz - 0.08), Vector3(0.04, 0.18, 0.22))
		else:
			# Big chassis-mount Time-Attack GT drift wing with endplates for RX-7 / S13 widebody
			var gt_hw: float = hw * 1.15
			_add_box_to_st(st, Vector3(0.0, belt_y + 0.25, rz - 0.12), Vector3(gt_hw * 2.0, 0.042, 0.26))
			_add_box_to_st(st, Vector3(-gt_hw * 0.42, belt_y + 0.12, rz - 0.13), Vector3(0.045, 0.25, 0.16))
			_add_box_to_st(st, Vector3(gt_hw * 0.42, belt_y + 0.12, rz - 0.13), Vector3(0.045, 0.25, 0.16))
			_add_box_to_st(st, Vector3(-gt_hw, belt_y + 0.24, rz - 0.12), Vector3(0.032, 0.15, 0.30))
			_add_box_to_st(st, Vector3(gt_hw, belt_y + 0.24, rz - 0.12), Vector3(0.032, 0.15, 0.30))
		return

	if wing_type == "hoop":
		# Classic RX-7 curved FD street hoop wing with swept side pylons
		_add_box_to_st(st, Vector3(0.0, belt_y + 0.165, rz - 0.16), Vector3(hw * 1.94, 0.042, 0.22))
		_add_box_to_st(st, Vector3(-hw + 0.06, belt_y + 0.075, rz - 0.16), Vector3(0.065, 0.17, 0.24))
		_add_box_to_st(st, Vector3(hw - 0.06, belt_y + 0.075, rz - 0.16), Vector3(0.065, 0.17, 0.24))
	elif wing_type == "lip":
		# Sleek S13 coupe rear decklid wing with center twin supports
		_add_box_to_st(st, Vector3(0.0, belt_y + 0.09, rz - 0.14), Vector3(hw * 1.90, 0.040, 0.17))
		_add_box_to_st(st, Vector3(-hw * 0.45, belt_y + 0.035, rz - 0.14), Vector3(0.06, 0.09, 0.14))
		_add_box_to_st(st, Vector3(hw * 0.45, belt_y + 0.035, rz - 0.14), Vector3(0.06, 0.09, 0.14))
	else:
		# Classic AE86 rear hatchback ducktail lip
		_add_box_to_st(st, Vector3(0.0, belt_y + 0.055, rz - 0.12), Vector3(hw * 1.88, 0.085, 0.14))

static func _add_box_to_st(st: SurfaceTool, center: Vector3, sz: Vector3) -> void:
	var hx := sz.x * 0.5
	var hy := sz.y * 0.5
	var hz := sz.z * 0.5
	var corners := [
		center + Vector3(-hx, -hy, -hz),
		center + Vector3(hx, -hy, -hz),
		center + Vector3(hx, -hy, hz),
		center + Vector3(-hx, -hy, hz),
		center + Vector3(-hx, hy, -hz),
		center + Vector3(hx, hy, -hz),
		center + Vector3(hx, hy, hz),
		center + Vector3(-hx, hy, hz),
	]
	_add_quad(st, corners[4], corners[5], corners[6], corners[7]) # Top
	_add_quad(st, corners[3], corners[2], corners[1], corners[0]) # Bottom
	_add_quad(st, corners[7], corners[6], corners[2], corners[3]) # Rear +Z
	_add_quad(st, corners[5], corners[4], corners[0], corners[1]) # Front -Z
	_add_quad(st, corners[4], corners[7], corners[3], corners[0]) # Left -X
	_add_quad(st, corners[6], corners[5], corners[1], corners[2]) # Right +X

static func _get_or_build_ssr_wheel_meshes(side_sign: float, center_color: Color) -> Dictionary:
	var key: String = "%.0f_%s" % [side_sign, center_color.to_html(false)]
	if _wheel_mesh_cache.has(key):
		return _wheel_mesh_cache[key]

	var segs: int = 24
	# 1. Stretched JDM tire lathe profile (x along wheel width, y = radius)
	var tire_prof: Array[Vector2] = [
		Vector2(-0.115, 0.235),
		Vector2(-0.125, 0.305),
		Vector2(-0.105, 0.350),
		Vector2(0.105, 0.350),
		Vector2(0.125, 0.305),
		Vector2(0.115, 0.235),
	]
	var tire_mat := StandardMaterial3D.new()
	tire_mat.albedo_color = Color(0.08, 0.08, 0.09)
	tire_mat.roughness = 0.88
	var tire_mesh := _build_lathe_wheel(tire_prof, segs, tire_mat)

	# 2. Deep-dish stepped polished SSR outer barrel (deep dish facing side_sign!)
	var barrel_prof: Array[Vector2] = [
		Vector2(side_sign * 0.118, 0.235),
		Vector2(side_sign * 0.118, 0.254),
		Vector2(side_sign * 0.082, 0.254),
		Vector2(side_sign * 0.072, 0.236),
		Vector2(side_sign * 0.020, 0.228),
		Vector2(side_sign * 0.015, 0.195),
		Vector2(-side_sign * 0.095, 0.195),
		Vector2(-side_sign * 0.095, 0.235),
	]
	if side_sign > 0.0:
		barrel_prof.reverse()
	var lip_mat := StandardMaterial3D.new()
	lip_mat.albedo_color = Color(0.92, 0.94, 0.96)
	lip_mat.metallic = 0.92
	lip_mat.roughness = 0.12
	var barrel_mesh := _build_lathe_wheel(barrel_prof, segs, lip_mat)

	# 3. Recessed SSR 5-twin-spoke gold/bronze center disc + hub cap
	var center_st := SurfaceTool.new()
	center_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var disc_x: float = side_sign * 0.022
	for i in range(5):
		var a_base: float = float(i) * (TAU / 5.0)
		for sub in [-0.14, 0.14]:
			var angle: float = a_base + sub
			var dir := Vector3(0.0, cos(angle), sin(angle))
			var tan := Vector3(0.0, -sin(angle), cos(angle))
			var p_in: Vector3 = Vector3(disc_x, 0.0, 0.0) + dir * 0.055
			var p_out: Vector3 = Vector3(disc_x, 0.0, 0.0) + dir * 0.215
			_add_oriented_spoke(center_st, p_in, p_out, tan * 0.016, side_sign * 0.024)

	# Center hub ring
	var hub_prof: Array[Vector2] = [
		Vector2(disc_x - side_sign * 0.01, 0.0),
		Vector2(disc_x + side_sign * 0.024, 0.0),
		Vector2(disc_x + side_sign * 0.022, 0.068),
		Vector2(disc_x - side_sign * 0.01, 0.068),
	]
	if side_sign > 0.0:
		hub_prof.reverse()
	_append_lathe_to_st(center_st, hub_prof, 12)
	center_st.generate_normals()
	var center_mat := StandardMaterial3D.new()
	center_mat.albedo_color = center_color
	center_mat.metallic = 0.78
	center_mat.roughness = 0.26
	var center_mesh := center_st.commit()
	center_mesh.surface_set_material(0, center_mat)

	var result := {"tire": tire_mesh, "barrel": barrel_mesh, "center": center_mesh}
	_wheel_mesh_cache[key] = result
	return result

static func _add_oriented_spoke(st: SurfaceTool, p_in: Vector3, p_out: Vector3, half_t: Vector3, depth_x: float) -> void:
	var dx := Vector3(depth_x, 0.0, 0.0)
	var c0 := p_in - half_t
	var c1 := p_out - half_t
	var c2 := p_out + half_t
	var c3 := p_in + half_t
	var f0 := c0 + dx
	var f1 := c1 + dx
	var f2 := c2 + dx
	var f3 := c3 + dx
	if depth_x > 0.0:
		_add_quad(st, f0, f1, f2, f3)
		_add_quad(st, c3, c2, c1, c0)
		_add_quad(st, f3, f2, c2, c3)
		_add_quad(st, f1, f0, c0, c1)
	else:
		_add_quad(st, f3, f2, f1, f0)
		_add_quad(st, c0, c1, c2, c3)
		_add_quad(st, c3, c2, f2, f3)
		_add_quad(st, c1, c0, f0, f1)

static func _build_lathe_wheel(profile: Array[Vector2], segs: int, mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_lathe_to_st(st, profile, segs)
	st.generate_normals()
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	return mesh

static func _append_lathe_to_st(st: SurfaceTool, profile: Array[Vector2], segs: int) -> void:
	var p_count: int = profile.size()
	for s in range(segs):
		var a0: float = float(s) * TAU / float(segs)
		var a1: float = float(s + 1) * TAU / float(segs)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		for i in range(p_count):
			var j: int = (i + 1) % p_count
			var pa: Vector2 = profile[i]
			var pb: Vector2 = profile[j]
			var v00 := Vector3(pa.x, pa.y * c0, pa.y * s0)
			var v01 := Vector3(pb.x, pb.y * c0, pb.y * s0)
			var v11 := Vector3(pb.x, pb.y * c1, pb.y * s1)
			var v10 := Vector3(pa.x, pa.y * c1, pa.y * s1)
			_add_quad(st, v00, v01, v11, v10)
