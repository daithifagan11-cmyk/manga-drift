class_name TokyoCenterBuilder
extends Node3D

## Central Tokyo (Shinjuku / Shibuya night-street) procedural city builder.
## Intentionally runs at full visual detail, lighting, emissive window grids,
## neon billboards, narrow drift alleys, street lamps, and synchronized 30s traffic lights.

const AVE_COORDS: Array[float] = [-140.0, 0.0, 140.0]
const OUTER_RING: float = 220.0
const AVE_HALF_W: float = 10.0
const ALLEY_HALF_W: float = 4.5
const BLOCK_HALF_SPAN: float = 60.0
const BLOCK_CENTERS: Array[float] = [-70.0, 70.0]

const SignalCtrlScript = preload("res://scripts/tokyo_traffic_light_controller.gd")

var clipping_zone_scene: PackedScene = preload("res://scenes/clipping_zone.tscn")
var traffic_controller: SignalCtrlScript

var _window_mats: Array[Material] = []
var _billboard_mats: Array[StandardMaterial3D] = []
var _concrete_mat: StandardMaterial3D
var _slate_steel_mat: StandardMaterial3D
var _curb_mat: StandardMaterial3D
var _pole_mat: StandardMaterial3D
var _lamp_emissive_mat: StandardMaterial3D
var _alley_lamp_emissive_mat: StandardMaterial3D
var _ac_mat: StandardMaterial3D
var _ac_fan_mat: StandardMaterial3D
var _vending_mats: Array[StandardMaterial3D] = []
var _white_paint_mat: StandardMaterial3D
var _yellow_paint_mat: StandardMaterial3D
var _beacon_red_mat: StandardMaterial3D
var _shared_lamp_pole_mesh: CylinderMesh
var _shared_lamp_arm_mesh: BoxMesh
var _shared_lamp_bulb_mesh: BoxMesh
var _shared_sig_pole_mesh: CylinderMesh
var _shared_sig_arm_mesh: BoxMesh
var _shared_sig_box_mesh: BoxMesh
var _shared_sig_lens_mesh: SphereMesh
var _lamp_positions_used: Array[Vector2] = []
var _parked_body_mats: Array[StandardMaterial3D] = []
var _parked_glass_mat: StandardMaterial3D
var _parked_truck_box_mat: StandardMaterial3D
var _parked_tire_mat: StandardMaterial3D
var _parked_hub_mat: StandardMaterial3D
var _parked_amber_mat: StandardMaterial3D
var _parked_headlight_off_mat: StandardMaterial3D
var _parked_tail_off_mat: StandardMaterial3D
var _shared_parked_tire_mesh: CylinderMesh
var _shared_parked_hub_mesh: CylinderMesh
var _shared_truck_tire_mesh: CylinderMesh
var _shared_parked_marker_mesh: BoxMesh

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_configure_environment()
	_init_shared_resources()
	_setup_traffic_controller()
	_build_ground_and_road_network()
	_build_crosswalks_and_markings()
	_build_city_blocks_and_alleys()
	_build_outer_skyline_and_barriers()
	_build_intersections_streetlamps_and_signals()
	_build_parked_roadside_vehicles()
	_spawn_clipping_zones()
	_spawn_coin_trail()
	_place_car_at_grid()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		if get_tree() != null:
			get_tree().paused = false
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	elif Input.is_key_pressed(KEY_R) or (Input.is_key_pressed(KEY_ENTER) and not Engine.get_meta("is_split_screen", false) and get_tree().root.find_child("Player2Car", true, false) == null):
		get_tree().reload_current_scene()

func _configure_environment() -> void:
	if not is_inside_tree() or get_tree() == null or get_tree().root == null:
		return
	var world_env := get_tree().root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if world_env and world_env.environment:
		var env := world_env.environment
		env.background_mode = Environment.BG_SKY
		if not env.sky:
			env.sky = Sky.new()
		var sky_mat := ProceduralSkyMaterial.new()
		sky_mat.sky_top_color = Color(0.03, 0.04, 0.11)
		sky_mat.sky_horizon_color = Color(0.11, 0.10, 0.24)
		sky_mat.ground_horizon_color = Color(0.06, 0.07, 0.15)
		sky_mat.ground_bottom_color = Color(0.02, 0.03, 0.07)
		env.sky.sky_material = sky_mat

		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_color = Color(0.16, 0.18, 0.28)
		env.ambient_light_energy = 0.48
		env.ambient_light_sky_contribution = 0.65
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

		env.tonemap_mode = Environment.TONE_MAPPER_ACES
		env.tonemap_exposure = 1.08
		env.tonemap_white = 5.2

		env.glow_enabled = true
		env.glow_normalized = false
		env.glow_intensity = 0.32
		env.glow_bloom = 0.08
		env.glow_hdr_threshold = 1.20
		env.glow_hdr_scale = 1.15
		env.glow_hdr_luminance_cap = 6.0

		env.fog_enabled = true
		env.fog_light_color = Color(0.06, 0.07, 0.14)
		env.fog_density = 0.0010
		env.fog_sky_affect = 0.22

	var dir_light := get_tree().root.find_child("DirectionalLight3D", true, false) as DirectionalLight3D
	if dir_light:
		dir_light.light_color = Color(0.65, 0.74, 0.94)
		dir_light.light_energy = 0.42
		dir_light.shadow_enabled = true
		dir_light.directional_shadow_max_distance = 320.0

func _setup_traffic_controller() -> void:
	traffic_controller = SignalCtrlScript.new()
	traffic_controller.name = "TrafficLightController"
	add_child(traffic_controller)

func _init_shared_resources() -> void:
	_concrete_mat = StandardMaterial3D.new()
	_concrete_mat.albedo_color = Color(0.10, 0.11, 0.13)
	_concrete_mat.roughness = 0.88
	_concrete_mat.emission_enabled = false

	_slate_steel_mat = StandardMaterial3D.new()
	_slate_steel_mat.albedo_color = Color(0.16, 0.18, 0.22)
	_slate_steel_mat.metallic = 0.45
	_slate_steel_mat.roughness = 0.52
	_slate_steel_mat.emission_enabled = false

	_curb_mat = StandardMaterial3D.new()
	_curb_mat.albedo_color = Color(0.20, 0.22, 0.26)
	_curb_mat.roughness = 0.85
	_curb_mat.emission_enabled = false

	_pole_mat = StandardMaterial3D.new()
	_pole_mat.albedo_color = Color(0.08, 0.09, 0.11)
	_pole_mat.metallic = 0.65
	_pole_mat.roughness = 0.40

	_lamp_emissive_mat = StandardMaterial3D.new()
	_lamp_emissive_mat.albedo_color = Color(1.0, 0.86, 0.56)
	_lamp_emissive_mat.emission_enabled = true
	_lamp_emissive_mat.emission = Color(1.0, 0.78, 0.42)
	_lamp_emissive_mat.emission_energy_multiplier = 2.6

	_alley_lamp_emissive_mat = StandardMaterial3D.new()
	_alley_lamp_emissive_mat.albedo_color = Color(1.0, 0.58, 0.28)
	_alley_lamp_emissive_mat.emission_enabled = true
	_alley_lamp_emissive_mat.emission = Color(1.0, 0.46, 0.18)
	_alley_lamp_emissive_mat.emission_energy_multiplier = 2.4

	_ac_mat = StandardMaterial3D.new()
	_ac_mat.albedo_color = Color(0.42, 0.44, 0.48)
	_ac_mat.metallic = 0.25
	_ac_mat.roughness = 0.62

	_ac_fan_mat = StandardMaterial3D.new()
	_ac_fan_mat.albedo_color = Color(0.08, 0.09, 0.11)
	_ac_fan_mat.roughness = 0.7

	_white_paint_mat = StandardMaterial3D.new()
	_white_paint_mat.albedo_color = Color(0.84, 0.86, 0.89)
	_white_paint_mat.roughness = 0.68
	_white_paint_mat.emission_enabled = false

	_yellow_paint_mat = StandardMaterial3D.new()
	_yellow_paint_mat.albedo_color = Color(0.92, 0.72, 0.14)
	_yellow_paint_mat.roughness = 0.62
	_yellow_paint_mat.emission_enabled = false

	_beacon_red_mat = StandardMaterial3D.new()
	_beacon_red_mat.albedo_color = Color(1.0, 0.15, 0.15)
	_beacon_red_mat.emission_enabled = true
	_beacon_red_mat.emission = Color(1.0, 0.12, 0.12)
	_beacon_red_mat.emission_energy_multiplier = 2.6

	# Non-glowing architectural building materials (charcoal concrete, slate steel, dark glass)
	# with procedural window grids where only ~26%-38% of windows emit warm/cool light
	var win_shader := load("res://shaders/tokyo_windows.gdshader") as Shader
	var facade_presets := [
		{"wall": Color(0.08, 0.09, 0.11), "metal": 0.15, "rough": 0.84, "lit": 0.30, "energy": 1.50, "seed": 11.0},
		{"wall": Color(0.14, 0.15, 0.18), "metal": 0.42, "rough": 0.56, "lit": 0.34, "energy": 1.65, "seed": 23.0},
		{"wall": Color(0.05, 0.06, 0.09), "metal": 0.55, "rough": 0.30, "lit": 0.28, "energy": 1.45, "seed": 37.0},
		{"wall": Color(0.11, 0.10, 0.12), "metal": 0.20, "rough": 0.78, "lit": 0.36, "energy": 1.60, "seed": 53.0},
		{"wall": Color(0.12, 0.14, 0.17), "metal": 0.38, "rough": 0.60, "lit": 0.26, "energy": 1.38, "seed": 71.0},
		{"wall": Color(0.06, 0.08, 0.11), "metal": 0.60, "rough": 0.26, "lit": 0.38, "energy": 1.75, "seed": 89.0},
	]
	for fp in facade_presets:
		var sm := ShaderMaterial.new()
		sm.shader = win_shader
		sm.set_shader_parameter("wall_color", fp["wall"])
		sm.set_shader_parameter("dark_glass_color", Color(0.03, 0.04, 0.06))
		sm.set_shader_parameter("lit_warm_color", Color(1.0, 0.84, 0.50))
		sm.set_shader_parameter("lit_cool_color", Color(0.42, 0.82, 1.0))
		sm.set_shader_parameter("wall_metallic", float(fp["metal"]))
		sm.set_shader_parameter("wall_roughness", float(fp["rough"]))
		sm.set_shader_parameter("lit_ratio", float(fp["lit"]))
		sm.set_shader_parameter("emission_strength", float(fp["energy"]))
		sm.set_shader_parameter("building_seed", float(fp["seed"]))
		_window_mats.append(sm)

	# Glowing Japanese Neon & LED Billboard materials (dark frames + crisp glowing signage)
	var billboard_specs := [
		{"bg": Color(0.015, 0.010, 0.025), "fg": Color(1.0, 0.18, 0.65), "accent": Color(0.18, 0.92, 1.0), "tag": "SHINJUKU"},
		{"bg": Color(0.010, 0.018, 0.030), "fg": Color(0.15, 0.88, 1.0), "accent": Color(1.0, 0.82, 0.15), "tag": "SHIBUYA"},
		{"bg": Color(0.028, 0.010, 0.014), "fg": Color(1.0, 0.24, 0.14), "accent": Color(1.0, 0.88, 0.55), "tag": "DRIFT"},
		{"bg": Color(0.012, 0.024, 0.016), "fg": Color(0.20, 0.96, 0.52), "accent": Color(1.0, 0.35, 0.82), "tag": "24H"},
		{"bg": Color(0.025, 0.016, 0.008), "fg": Color(1.0, 0.70, 0.12), "accent": Color(0.22, 0.84, 1.0), "tag": "TOKYO"},
	]
	for b in billboard_specs:
		var b_tex := _create_neon_billboard_texture(b["bg"], b["fg"], b["accent"], str(b["tag"]))
		var b_mat := StandardMaterial3D.new()
		b_mat.albedo_texture = b_tex
		b_mat.albedo_color = Color.WHITE
		b_mat.roughness = 0.35
		b_mat.emission_enabled = true
		b_mat.emission_texture = b_tex
		b_mat.emission = Color.WHITE
		b_mat.emission_energy_multiplier = 1.65
		b_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_billboard_mats.append(b_mat)

	# Alley vending machines (dark metal body with subtle illuminated front hue)
	for vc in [
		{"bg": Color(0.05, 0.22, 0.55), "panel": Color(0.32, 0.68, 0.95)},
		{"bg": Color(0.56, 0.10, 0.14), "panel": Color(0.95, 0.55, 0.42)},
		{"bg": Color(0.28, 0.30, 0.34), "panel": Color(0.35, 0.82, 0.62)},
	]:
		var vm := StandardMaterial3D.new()
		vm.albedo_color = vc["bg"]
		vm.roughness = 0.36
		vm.metallic = 0.3
		vm.emission_enabled = true
		vm.emission = vc["panel"]
		vm.emission_energy_multiplier = 0.75
		_vending_mats.append(vm)

	# Shared lamp & signal hardware meshes
	_shared_lamp_pole_mesh = CylinderMesh.new()
	_shared_lamp_pole_mesh.top_radius = 0.10
	_shared_lamp_pole_mesh.bottom_radius = 0.15
	_shared_lamp_pole_mesh.height = 7.4
	_shared_lamp_pole_mesh.radial_segments = 8
	_shared_lamp_pole_mesh.material = _pole_mat

	_shared_lamp_arm_mesh = BoxMesh.new()
	_shared_lamp_arm_mesh.size = Vector3(2.2, 0.12, 0.14)
	_shared_lamp_arm_mesh.material = _pole_mat

	_shared_lamp_bulb_mesh = BoxMesh.new()
	_shared_lamp_bulb_mesh.size = Vector3(0.85, 0.14, 0.36)
	_shared_lamp_bulb_mesh.material = _lamp_emissive_mat

	_shared_sig_pole_mesh = CylinderMesh.new()
	_shared_sig_pole_mesh.top_radius = 0.14
	_shared_sig_pole_mesh.bottom_radius = 0.18
	_shared_sig_pole_mesh.height = 6.2
	_shared_sig_pole_mesh.radial_segments = 8
	_shared_sig_pole_mesh.material = _pole_mat

	_shared_sig_arm_mesh = BoxMesh.new()
	_shared_sig_arm_mesh.size = Vector3(0.16, 0.16, 6.2)
	_shared_sig_arm_mesh.material = _pole_mat

	_shared_sig_box_mesh = BoxMesh.new()
	_shared_sig_box_mesh.size = Vector3(1.55, 0.56, 0.36)
	_shared_sig_box_mesh.material = _pole_mat

	_shared_sig_lens_mesh = SphereMesh.new()
	_shared_sig_lens_mesh.radius = 0.16
	_shared_sig_lens_mesh.height = 0.32
	_shared_sig_lens_mesh.radial_segments = 10
	_shared_sig_lens_mesh.rings = 6

	# Parked vehicle materials (varied body paints, dark glass, dim amber parking markers)
	for bc in [
		Color(0.84, 0.85, 0.87), # White
		Color(0.60, 0.63, 0.68), # Silver
		Color(0.18, 0.20, 0.23), # Dark Gray
		Color(0.10, 0.17, 0.34), # Navy
		Color(0.68, 0.12, 0.14), # Crimson Red
	]:
		var bm := StandardMaterial3D.new()
		bm.albedo_color = bc
		bm.metallic = 0.35
		bm.roughness = 0.32
		bm.emission_enabled = false
		_parked_body_mats.append(bm)

	_parked_glass_mat = StandardMaterial3D.new()
	_parked_glass_mat.albedo_color = Color(0.03, 0.04, 0.06)
	_parked_glass_mat.metallic = 0.50
	_parked_glass_mat.roughness = 0.08
	_parked_glass_mat.emission_enabled = false

	_parked_truck_box_mat = StandardMaterial3D.new()
	_parked_truck_box_mat.albedo_color = Color(0.82, 0.84, 0.86)
	_parked_truck_box_mat.roughness = 0.62
	_parked_truck_box_mat.emission_enabled = false

	_parked_tire_mat = StandardMaterial3D.new()
	_parked_tire_mat.albedo_color = Color(0.05, 0.05, 0.06)
	_parked_tire_mat.roughness = 0.90
	_parked_tire_mat.emission_enabled = false

	_parked_hub_mat = StandardMaterial3D.new()
	_parked_hub_mat.albedo_color = Color(0.72, 0.74, 0.78)
	_parked_hub_mat.metallic = 0.80
	_parked_hub_mat.roughness = 0.25
	_parked_hub_mat.emission_enabled = false

	_parked_amber_mat = StandardMaterial3D.new()
	_parked_amber_mat.albedo_color = Color(0.95, 0.52, 0.08)
	_parked_amber_mat.roughness = 0.25
	_parked_amber_mat.emission_enabled = true
	_parked_amber_mat.emission = Color(0.95, 0.48, 0.06)
	_parked_amber_mat.emission_energy_multiplier = 0.65

	_parked_headlight_off_mat = StandardMaterial3D.new()
	_parked_headlight_off_mat.albedo_color = Color(0.62, 0.65, 0.70)
	_parked_headlight_off_mat.roughness = 0.20
	_parked_headlight_off_mat.emission_enabled = false

	_parked_tail_off_mat = StandardMaterial3D.new()
	_parked_tail_off_mat.albedo_color = Color(0.32, 0.05, 0.05)
	_parked_tail_off_mat.roughness = 0.28
	_parked_tail_off_mat.emission_enabled = false

	_shared_parked_tire_mesh = CylinderMesh.new()
	_shared_parked_tire_mesh.top_radius = 0.30
	_shared_parked_tire_mesh.bottom_radius = 0.30
	_shared_parked_tire_mesh.height = 0.22
	_shared_parked_tire_mesh.radial_segments = 12
	_shared_parked_tire_mesh.material = _parked_tire_mat

	_shared_parked_hub_mesh = CylinderMesh.new()
	_shared_parked_hub_mesh.top_radius = 0.18
	_shared_parked_hub_mesh.bottom_radius = 0.18
	_shared_parked_hub_mesh.height = 0.23
	_shared_parked_hub_mesh.radial_segments = 10
	_shared_parked_hub_mesh.material = _parked_hub_mat

	_shared_truck_tire_mesh = CylinderMesh.new()
	_shared_truck_tire_mesh.top_radius = 0.36
	_shared_truck_tire_mesh.bottom_radius = 0.36
	_shared_truck_tire_mesh.height = 0.26
	_shared_truck_tire_mesh.radial_segments = 12
	_shared_truck_tire_mesh.material = _parked_tire_mat

	_shared_parked_marker_mesh = BoxMesh.new()
	_shared_parked_marker_mesh.size = Vector3(0.24, 0.10, 0.08)
	_shared_parked_marker_mesh.material = _parked_amber_mat

func _create_neon_billboard_texture(bg: Color, fg: Color, accent: Color, tag: String) -> ImageTexture:
	var w := 128
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(bg)

	# Glowing outer neon frame
	for x in range(w):
		for y in range(h):
			if x < 3 or x >= w - 3 or y < 3 or y >= h - 3:
				img.set_pixel(x, y, accent)
			elif (x >= 5 and x <= 7) or (x >= w - 8 and x <= w - 6):
				if y > 6 and y < h - 6:
					img.set_pixel(x, y, fg)

	# Stylized Japanese-style kanji/katakana geometric glyph blocks + neon LED equalizer bars
	var glyphs := 4 if tag.length() > 4 else 3
	var start_x := 18
	var glyph_w := 20
	var seed_hash := tag.hash()
	for g in range(glyphs):
		var gx: int = start_x + g * (glyph_w + 5)
		var mask: int = absi(seed_hash + g * 131)
		# Horizontal neon strokes
		for sy in [14, 26, 38, 46]:
			if ((mask >> (sy % 7)) & 1) == 1 or sy == 14 or sy == 46:
				for px in range(gx + 2, gx + glyph_w - 2):
					for dy in range(3):
						img.set_pixel(px, sy + dy, fg)
		# Vertical neon strokes
		for sx in [gx + 3, gx + glyph_w / 2, gx + glyph_w - 5]:
			if ((mask >> (sx % 5)) & 1) == 1 or sx == gx + glyph_w / 2:
				for py in range(14, 49):
					for dx in range(3):
						img.set_pixel(sx + dx, py, fg if py % 14 > 2 else accent)

	# Bottom scrolling LED tick strip
	for bx in range(14, w - 14, 6):
		for px in range(bx, bx + 4):
			for py in range(54, 58):
				img.set_pixel(px, py, accent)

	return ImageTexture.create_from_image(img)

func _build_ground_and_road_network() -> void:
	# 1. Single seamless flat collider across the entire city grid (zero floor seam bumps)
	var floor_body := StaticBody3D.new()
	floor_body.name = "CityAsphaltCollider"
	add_child(floor_body)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(520.0, 4.0, 520.0)
	col.shape = box
	col.position = Vector3(0.0, -2.0, 0.0)
	floor_body.add_child(col)

	# 2. Tiled wet-tarmac visual grid (8x8 chunks) so per-mesh OmniLight3D limits never clip street lamps
	var tarmac_mat := ShaderMaterial.new()
	tarmac_mat.shader = load("res://shaders/wet_tarmac.gdshader")
	tarmac_mat.set_shader_parameter("albedo_color", Color(0.06, 0.07, 0.09, 1.0))
	tarmac_mat.set_shader_parameter("roughness", 0.42)
	tarmac_mat.set_shader_parameter("metallic", 0.14)
	tarmac_mat.set_shader_parameter("normal_scale", 2.2)
	tarmac_mat.set_shader_parameter("uv_scale", Vector2(10.0, 10.0))

	var ground_group := Node3D.new()
	ground_group.name = "CityAsphaltTiles"
	add_child(ground_group)

	var tile_plane := PlaneMesh.new()
	tile_plane.size = Vector2(65.0, 65.0)
	tile_plane.material = tarmac_mat

	for gx in range(8):
		for gz in range(8):
			var tile := MeshInstance3D.new()
			tile.mesh = tile_plane
			tile.position = Vector3(-227.5 + float(gx) * 65.0, 0.0, -227.5 + float(gz) * 65.0)
			ground_group.add_child(tile)

func _build_crosswalks_and_markings() -> void:
	var mark_root := Node3D.new()
	mark_root.name = "RoadMarkingsAndCrosswalks"
	add_child(mark_root)

	var st_white := SurfaceTool.new()
	st_white.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_yellow := SurfaceTool.new()
	st_yellow.begin(Mesh.PRIMITIVE_TRIANGLES)

	var y_mark: float = 0.016

	# 1. Zebra Crosswalks & Stop Bars at all 9 Major 4-Way Crossroads
	for ix in AVE_COORDS:
		for iz in AVE_COORDS:
			# N/S approaches (crosswalk spans across X, located at Z = iz ± 12.2)
			for side_z in [-1.0, 1.0]:
				var cz: float = iz + side_z * 12.2
				for bar_i in range(-3, 4):
					var bx: float = ix + float(bar_i) * 2.5
					_add_flat_quad(st_white, bx, cz, 1.25, 3.2, y_mark)
				# Stop bar behind crosswalk
				_add_flat_quad(st_white, ix, iz + side_z * 15.2, 18.2, 0.48, y_mark)

			# E/W approaches (crosswalk spans across Z, located at X = ix ± 12.2)
			for side_x in [-1.0, 1.0]:
				var cx: float = ix + side_x * 12.2
				for bar_i in range(-3, 4):
					var bz: float = iz + float(bar_i) * 2.5
					_add_flat_quad(st_white, cx, bz, 3.2, 1.25, y_mark)
				_add_flat_quad(st_white, ix + side_x * 15.2, iz, 0.48, 18.2, y_mark)

	# 2. Double Yellow Centerlines & White Dashed Lane Lines along all Avenue Spans
	var seg_centers: Array[float] = [-180.0, -70.0, 70.0, 180.0]
	var seg_half_lens: Array[float] = [24.0, 53.0, 53.0, 24.0]
	for s_idx in range(seg_centers.size()):
		var sc: float = seg_centers[s_idx]
		var sh: float = seg_half_lens[s_idx]
		# N-S avenue spans
		for ax in AVE_COORDS + [-OUTER_RING, OUTER_RING]:
			_add_flat_quad(st_yellow, ax - 0.16, sc, 0.14, sh * 2.0, y_mark)
			_add_flat_quad(st_yellow, ax + 0.16, sc, 0.14, sh * 2.0, y_mark)
			var z_cur: float = sc - sh + 3.0
			while z_cur < sc + sh - 2.0:
				_add_flat_quad(st_white, ax - 4.8, z_cur, 0.16, 3.2, y_mark)
				_add_flat_quad(st_white, ax + 4.8, z_cur, 0.16, 3.2, y_mark)
				z_cur += 8.0
		# E-W avenue spans
		for az in AVE_COORDS + [-OUTER_RING, OUTER_RING]:
			_add_flat_quad(st_yellow, sc, az - 0.16, sh * 2.0, 0.14, y_mark)
			_add_flat_quad(st_yellow, sc, az + 0.16, sh * 2.0, 0.14, y_mark)
			var x_cur: float = sc - sh + 3.0
			while x_cur < sc + sh - 2.0:
				_add_flat_quad(st_white, x_cur, az - 4.8, 3.2, 0.16, y_mark)
				_add_flat_quad(st_white, x_cur, az + 4.8, 3.2, 0.16, y_mark)
				x_cur += 8.0

	st_white.generate_normals()
	var white_inst := MeshInstance3D.new()
	white_inst.name = "CrosswalksAndLaneLines"
	white_inst.mesh = st_white.commit()
	white_inst.material_override = _white_paint_mat
	white_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark_root.add_child(white_inst)

	st_yellow.generate_normals()
	var yellow_inst := MeshInstance3D.new()
	yellow_inst.name = "YellowCenterLines"
	yellow_inst.mesh = st_yellow.commit()
	yellow_inst.material_override = _yellow_paint_mat
	yellow_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark_root.add_child(yellow_inst)

func _add_flat_quad(st: SurfaceTool, cx: float, cz: float, size_x: float, size_z: float, y: float) -> void:
	var hx := size_x * 0.5
	var hz := size_z * 0.5
	var v0 := Vector3(cx - hx, y, cz - hz)
	var v1 := Vector3(cx + hx, y, cz - hz)
	var v2 := Vector3(cx + hx, y, cz + hz)
	var v3 := Vector3(cx - hx, y, cz + hz)
	st.add_vertex(v0)
	st.add_vertex(v1)
	st.add_vertex(v2)
	st.add_vertex(v0)
	st.add_vertex(v2)
	st.add_vertex(v3)

func _build_city_blocks_and_alleys() -> void:
	var city_root := Node3D.new()
	city_root.name = "ShinjukuCityBlocks"
	add_child(city_root)

	var rng := RandomNumberGenerator.new()
	rng.seed = 9090

	# 1. Four Central Superblocks around (0,0), each split by crisscrossing N-S and E-W Drift Alleys
	for bx in BLOCK_CENTERS:
		for bz in BLOCK_CENTERS:
			_build_superblock_with_alleys(city_root, bx, bz, rng)

	# 2. Outer Ring Commercial Blocks (between ±150 and ±210)
	var outer_ranges_n := [
		Rect2(-130.0, -210.0, 120.0, 60.0),
		Rect2(10.0, -210.0, 120.0, 60.0),
		Rect2(-130.0, 150.0, 120.0, 60.0),
		Rect2(10.0, 150.0, 120.0, 60.0),
		Rect2(-210.0, -130.0, 60.0, 120.0),
		Rect2(-210.0, 10.0, 60.0, 120.0),
		Rect2(150.0, -130.0, 60.0, 120.0),
		Rect2(150.0, 10.0, 60.0, 120.0),
		Rect2(-210.0, -210.0, 60.0, 60.0),
		Rect2(150.0, -210.0, 60.0, 60.0),
		Rect2(-210.0, 150.0, 60.0, 60.0),
		Rect2(150.0, 150.0, 60.0, 60.0),
	]
	for r in outer_ranges_n:
		_build_subblock_pad_and_towers(city_root, r.get_center().x, r.get_center().y, r.size.x, r.size.y, rng, false)

func _build_superblock_with_alleys(parent: Node3D, bx: float, bz: float, rng: RandomNumberGenerator) -> void:
	# Each 120x120 superblock gets 4 sub-quadrants separated by 9.0m wide N-S (X=bx) and E-W (Z=bz) alleys
	var sub_w: float = BLOCK_HALF_SPAN - ALLEY_HALF_W # 55.5 m
	var signs: Array[float] = [-1.0, 1.0]
	for sx: float in signs:
		for sz: float in signs:
			var cx: float = bx + sx * (ALLEY_HALF_W + sub_w * 0.5)
			var cz: float = bz + sz * (ALLEY_HALF_W + sub_w * 0.5)
			_build_subblock_pad_and_towers(parent, cx, cz, sub_w, sub_w, rng, true)

	# Narrow Drift Alley Details: Overhead neon arch signs, AC units, glowing vending machines, alley warm lamps
	_populate_alleyway_corridor(parent, bx, bz, true, rng)  # N-S alley along X = bx
	_populate_alleyway_corridor(parent, bx, bz, false, rng) # E-W alley along Z = bz

func _build_subblock_pad_and_towers(
	parent: Node3D,
	cx: float,
	cz: float,
	w: float,
	d: float,
	rng: RandomNumberGenerator,
	add_alley_props: bool
) -> void:
	# 1. Raised Curbed Sidewalk Pad
	var pad := StaticBody3D.new()
	pad.position = Vector3(cx, 0.0, cz)
	parent.add_child(pad)

	var pad_mesh_inst := MeshInstance3D.new()
	var pad_box := BoxMesh.new()
	pad_box.size = Vector3(w, 0.18, d)
	pad_box.material = _curb_mat
	pad_mesh_inst.mesh = pad_box
	pad_mesh_inst.position = Vector3(0.0, 0.09, 0.0)
	pad.add_child(pad_mesh_inst)

	var pad_col := CollisionShape3D.new()
	var pad_shape := BoxShape3D.new()
	pad_shape.size = Vector3(w, 0.18, d)
	pad_col.shape = pad_shape
	pad_col.position = Vector3(0.0, 0.09, 0.0)
	pad.add_child(pad_col)

	# 2. Skyscraper / Commercial Tower inset cleanly onto the sidewalk pad
	var b_w := w - rng.randf_range(5.5, 8.5)
	var b_d := d - rng.randf_range(5.5, 8.5)
	var b_h := rng.randf_range(44.0, 114.0) if (absf(cx) < 135.0 and absf(cz) < 135.0) else rng.randf_range(38.0, 96.0)
	var win_mat := _window_mats[rng.randi_range(0, _window_mats.size() - 1)]

	var tower_body := StaticBody3D.new()
	tower_body.position = Vector3(cx, 0.18, cz)
	parent.add_child(tower_body)

	var tower_mesh := MeshInstance3D.new()
	var t_box := BoxMesh.new()
	t_box.size = Vector3(b_w, b_h, b_d)
	t_box.material = win_mat
	tower_mesh.mesh = t_box
	tower_mesh.position = Vector3(0.0, b_h * 0.5, 0.0)
	tower_body.add_child(tower_mesh)

	var t_col := CollisionShape3D.new()
	var t_shape := BoxShape3D.new()
	t_shape.size = Vector3(b_w, b_h, b_d)
	t_col.shape = t_shape
	t_col.position = Vector3(0.0, b_h * 0.5, 0.0)
	tower_body.add_child(t_col)

	# 3. Stepped Upper Podium / Rooftop Mechanical Penthouse & Spire
	var pent_w := b_w * rng.randf_range(0.55, 0.72)
	var pent_d := b_d * rng.randf_range(0.55, 0.72)
	var pent_h := rng.randf_range(8.0, 22.0)
	var pent_inst := MeshInstance3D.new()
	var p_box := BoxMesh.new()
	p_box.size = Vector3(pent_w, pent_h, pent_d)
	p_box.material = _concrete_mat
	pent_inst.mesh = p_box
	pent_inst.position = Vector3(0.0, b_h + pent_h * 0.5, 0.0)
	tower_body.add_child(pent_inst)

	if b_h > 65.0:
		var spire := MeshInstance3D.new()
		var s_cyl := CylinderMesh.new()
		s_cyl.top_radius = 0.12
		s_cyl.bottom_radius = 0.45
		s_cyl.height = 14.0
		s_cyl.material = _pole_mat
		spire.mesh = s_cyl
		spire.position = Vector3(0.0, b_h + pent_h + 7.0, 0.0)
		tower_body.add_child(spire)

		var beacon := MeshInstance3D.new()
		var b_sph := SphereMesh.new()
		b_sph.radius = 0.55
		b_sph.height = 1.1
		b_sph.material = _beacon_red_mat
		beacon.mesh = b_sph
		beacon.position = Vector3(0.0, b_h + pent_h + 14.2, 0.0)
		tower_body.add_child(beacon)

	# 4. Glowing Vertical & Horizontal Japanese Neon Billboards on skyscraper facades
	var billboard_mat := _billboard_mats[rng.randi_range(0, _billboard_mats.size() - 1)]
	for side_dir in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		if rng.randf() < 0.72:
			var is_vert := rng.randf() < 0.55
			var sign_w := rng.randf_range(3.6, 5.2) if is_vert else rng.randf_range(12.0, minf(24.0, b_w * 0.65))
			var sign_h := rng.randf_range(14.0, 24.0) if is_vert else rng.randf_range(4.2, 7.2)
			var sign_y := rng.randf_range(10.0, maxf(14.0, b_h * 0.65))
			var sign_mesh := MeshInstance3D.new()
			var sb := BoxMesh.new()
			if absf(side_dir.z) > 0.5:
				sb.size = Vector3(sign_w, sign_h, 0.35)
				sign_mesh.position = Vector3(rng.randf_range(-b_w * 0.22, b_w * 0.22), sign_y, side_dir.z * (b_d * 0.5 + 0.24))
			else:
				sb.size = Vector3(0.35, sign_h, sign_w)
				sign_mesh.position = Vector3(side_dir.x * (b_w * 0.5 + 0.24), sign_y, rng.randf_range(-b_d * 0.22, b_d * 0.22))
			sb.material = billboard_mat
			sign_mesh.mesh = sb
			tower_body.add_child(sign_mesh)

	# 5. Dark slate ground storefront fascia band & parapet coping (non-glowing architectural trim)
	var fascia := MeshInstance3D.new()
	var f_box := BoxMesh.new()
	f_box.size = Vector3(b_w + 0.45, 1.4, b_d + 0.45)
	f_box.material = _slate_steel_mat
	fascia.mesh = f_box
	fascia.position = Vector3(0.0, 4.2, 0.0)
	tower_body.add_child(fascia)

	if add_alley_props:
		var edge_strip := MeshInstance3D.new()
		var es := BoxMesh.new()
		es.size = Vector3(b_w + 0.35, 0.8, b_d + 0.35)
		es.material = _slate_steel_mat
		edge_strip.mesh = es
		edge_strip.position = Vector3(0.0, b_h - 0.4, 0.0)
		tower_body.add_child(edge_strip)

func _populate_alleyway_corridor(parent: Node3D, bx: float, bz: float, is_ns: bool, rng: RandomNumberGenerator) -> void:
	var alley_root := Node3D.new()
	parent.add_child(alley_root)

	# Place props along both sides of the alley at ±(ALLEY_HALF_W + 0.55) so the full 9m road remains unobstructed
	var wall_offset := ALLEY_HALF_W + 0.55
	for step_d in [-42.0, -21.0, 21.0, 42.0]:
		for side in [-1.0, 1.0]:
			var pos: Vector3
			if is_ns:
				pos = Vector3(bx + side * wall_offset, 0.18, bz + step_d)
			else:
				pos = Vector3(bx + step_d, 0.18, bz + side * wall_offset)

			# Glowing Vending Machine
			if rng.randf() < 0.72:
				var vm := MeshInstance3D.new()
				var vb := BoxMesh.new()
				vb.size = Vector3(0.85, 2.05, 1.25) if is_ns else Vector3(1.25, 2.05, 0.85)
				vb.material = _vending_mats[rng.randi_range(0, _vending_mats.size() - 1)]
				vm.mesh = vb
				vm.position = pos + Vector3(0.0, 1.025, 0.0)
				alley_root.add_child(vm)

			# Exterior AC Condenser Units stacked along building facade
			var ac_offset := Vector3(0.0, 2.4, 2.4) if is_ns else Vector3(2.4, 2.4, 0.0)
			var ac := MeshInstance3D.new()
			var ac_box := BoxMesh.new()
			ac_box.size = Vector3(0.62, 0.88, 1.15) if is_ns else Vector3(1.15, 0.88, 0.62)
			ac_box.material = _ac_mat
			ac.mesh = ac_box
			ac.position = pos + ac_offset
			alley_root.add_child(ac)

			var fan := MeshInstance3D.new()
			var fan_cyl := CylinderMesh.new()
			fan_cyl.top_radius = 0.28
			fan_cyl.bottom_radius = 0.28
			fan_cyl.height = 0.08
			fan_cyl.material = _ac_fan_mat
			fan.mesh = fan_cyl
			if is_ns:
				fan.rotation.z = PI * 0.5
				fan.position = pos + ac_offset + Vector3(-side * 0.31, 0.0, 0.0)
			else:
				fan.rotation.x = PI * 0.5
				fan.position = pos + ac_offset + Vector3(0.0, 0.0, -side * 0.31)
			alley_root.add_child(fan)

	# Overhead Glowing Neon Alley Arch Signs + Warm Alley Street Lamps (clear height >= 5.2m)
	for span_d in [-48.0, 0.0, 48.0]:
		var center_pos := Vector3(bx, 0.0, bz + span_d) if is_ns else Vector3(bx + span_d, 0.0, bz)
		var arch := MeshInstance3D.new()
		var ab := BoxMesh.new()
		ab.size = Vector3(9.4, 1.35, 0.45) if is_ns else Vector3(0.45, 1.35, 9.4)
		ab.material = _billboard_mats[rng.randi_range(0, _billboard_mats.size() - 1)]
		arch.mesh = ab
		arch.position = center_pos + Vector3(0.0, 5.5, 0.0)
		alley_root.add_child(arch)

		var lantern := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(0.55, 0.32, 0.55)
		lb.material = _alley_lamp_emissive_mat
		lantern.mesh = lb
		lantern.position = center_pos + Vector3(0.0, 4.75, 0.0)
		alley_root.add_child(lantern)

		var omni := OmniLight3D.new()
		omni.position = center_pos + Vector3(0.0, 4.4, 0.0)
		omni.light_color = Color(1.0, 0.68, 0.36)
		omni.light_energy = 2.6
		omni.omni_range = 17.5
		omni.omni_attenuation = 1.15
		omni.shadow_enabled = false
		alley_root.add_child(omni)

func _build_outer_skyline_and_barriers() -> void:
	var outer := Node3D.new()
	outer.name = "OuterSkylineAndExpresswayWall"
	add_child(outer)

	var rng := RandomNumberGenerator.new()
	rng.seed = 7777

	# Outer Expressway perimeter barrier walls around ±231m (keeping ±220m ring avenue completely clear)
	var wall_offset: float = OUTER_RING + AVE_HALF_W + 1.0 # 231.0 m
	var wall_len: float = wall_offset * 2.0 + 4.0
	var walls := [
		{"pos": Vector3(0.0, 1.2, -wall_offset), "size": Vector3(wall_len, 2.4, 2.0)},
		{"pos": Vector3(0.0, 1.2, wall_offset), "size": Vector3(wall_len, 2.4, 2.0)},
		{"pos": Vector3(-wall_offset, 1.2, 0.0), "size": Vector3(2.0, 2.4, wall_len)},
		{"pos": Vector3(wall_offset, 1.2, 0.0), "size": Vector3(2.0, 2.4, wall_len)},
	]
	for w in walls:
		var sb := StaticBody3D.new()
		sb.position = w["pos"]
		outer.add_child(sb)
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = w["size"]
		box.material = _curb_mat
		m.mesh = box
		sb.add_child(m)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = w["size"]
		cs.shape = bs
		sb.add_child(cs)

		# Glowing red/white expressway safety strip along the top of perimeter wall
		var strip := MeshInstance3D.new()
		var st_box := BoxMesh.new()
		st_box.size = Vector3(w["size"].x, 0.25, w["size"].z) * Vector3(1.0, 1.0, 1.0)
		st_box.material = _beacon_red_mat
		strip.mesh = st_box
		strip.position = Vector3(0.0, 1.0, 0.0)
		sb.add_child(strip)

	# Distant Tokyo Skyline Megatowers outside the expressway wall (±260m)
	for i in range(-5, 6):
		var offset_coord := float(i) * 44.0
		for ring_side in [-1.0, 1.0]:
			_add_horizon_skyscraper(outer, Vector3(offset_coord, 0.0, ring_side * 256.0), rng)
			_add_horizon_skyscraper(outer, Vector3(ring_side * 256.0, 0.0, offset_coord), rng)

func _add_horizon_skyscraper(parent: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var w := rng.randf_range(28.0, 38.0)
	var d := rng.randf_range(28.0, 38.0)
	var h := rng.randf_range(55.0, 138.0)
	var m := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(w, h, d)
	box.material = _window_mats[rng.randi_range(0, _window_mats.size() - 1)]
	m.mesh = box
	m.position = pos + Vector3(0.0, h * 0.5, 0.0)
	parent.add_child(m)

func _build_intersections_streetlamps_and_signals() -> void:
	var infra := Node3D.new()
	infra.name = "StreetLightsAndTrafficSignals"
	add_child(infra)

	# 1. Overhead Synchronized Traffic Lights on ALL 9 4-Way Crossroads
	for ix in AVE_COORDS:
		for iz in AVE_COORDS:
			_spawn_crossroad_traffic_signals(infra, ix, iz)

	# 2. Street Lights along EVERY single Avenue, Intersection & Outer Ring Street
	var ave_spans: Array[float] = [-200.0, -172.0, -104.0, -70.0, -36.0, 36.0, 70.0, 104.0, 172.0, 200.0]
	var street_lines: Array[float] = []
	street_lines.append_array(AVE_COORDS)
	street_lines.append(-OUTER_RING)
	street_lines.append(OUTER_RING)
	for ax: float in street_lines:
		for sz: float in ave_spans:
			var side_x: float = -1.0 if int(absf(sz)) % 2 == 0 else 1.0
			var curb_x: float = ax + side_x * (AVE_HALF_W + 0.9)
			_spawn_street_lamp(infra, Vector3(curb_x, 0.0, sz), -side_x, true)

	for az: float in street_lines:
		for sx: float in ave_spans:
			var side_z: float = -1.0 if int(absf(sx)) % 2 == 0 else 1.0
			var curb_z: float = az + side_z * (AVE_HALF_W + 0.9)
			_spawn_street_lamp(infra, Vector3(sx, 0.0, curb_z), -side_z, false)

func _spawn_crossroad_traffic_signals(parent: Node3D, ix: float, iz: float) -> void:
	var corner_d := AVE_HALF_W + 1.4
	# Place 4 signal assemblies around each intersection: 2 facing N/S traffic, 2 facing E/W traffic
	var configs := [
		{"pole_pos": Vector3(ix + corner_d, 0.0, iz + corner_d), "arm_dir": Vector3(-1, 0, 0), "is_ns": true, "face_rot": 0.0},
		{"pole_pos": Vector3(ix - corner_d, 0.0, iz - corner_d), "arm_dir": Vector3(1, 0, 0), "is_ns": true, "face_rot": PI},
		{"pole_pos": Vector3(ix + corner_d, 0.0, iz - corner_d), "arm_dir": Vector3(0, 0, 1), "is_ns": false, "face_rot": -PI * 0.5},
		{"pole_pos": Vector3(ix - corner_d, 0.0, iz + corner_d), "arm_dir": Vector3(0, 0, -1), "is_ns": false, "face_rot": PI * 0.5},
	]
	var sig_idx := 0
	for cfg in configs:
		sig_idx += 1
		var sig_node := Node3D.new()
		sig_node.name = "TrafficSignal_%d_%d_%d" % [int(ix), int(iz), sig_idx]
		sig_node.position = cfg["pole_pos"]
		sig_node.rotation.y = float(cfg["face_rot"])
		parent.add_child(sig_node)

		var pole := MeshInstance3D.new()
		pole.mesh = _shared_sig_pole_mesh
		pole.position = Vector3(0.0, 3.1, 0.0)
		sig_node.add_child(pole)

		var arm := MeshInstance3D.new()
		arm.mesh = _shared_sig_arm_mesh
		arm.rotation.y = PI * 0.5
		arm.position = Vector3(-3.0, 5.85, 0.0)
		sig_node.add_child(arm)

		var housing := MeshInstance3D.new()
		housing.mesh = _shared_sig_box_mesh
		housing.position = Vector3(-5.2, 5.65, 0.0)
		sig_node.add_child(housing)

		var is_ns: bool = bool(cfg["is_ns"])
		var lens_defs := [
			{"state": SignalCtrlScript.SignalState.RED, "x": -5.65},
			{"state": SignalCtrlScript.SignalState.YELLOW, "x": -5.20},
			{"state": SignalCtrlScript.SignalState.GREEN, "x": -4.75},
		]
		for ld in lens_defs:
			for face_z in [-0.18, 0.18]:
				var lens := MeshInstance3D.new()
				lens.mesh = _shared_sig_lens_mesh
				lens.material_override = traffic_controller.get_material_for(is_ns, int(ld["state"]))
				lens.position = Vector3(float(ld["x"]), 5.65, face_z)
				sig_node.add_child(lens)

func _spawn_street_lamp(parent: Node3D, base_pos: Vector3, overhang_dir: float, overhang_x: bool) -> void:
	# Prevent overlapping poles right at intersection corners
	var p2 := Vector2(base_pos.x, base_pos.z)
	for existing in _lamp_positions_used:
		if p2.distance_to(existing) < 11.0:
			return
	_lamp_positions_used.append(p2)

	var lamp := Node3D.new()
	lamp.position = base_pos
	if not overhang_x:
		lamp.rotation.y = PI * 0.5
	parent.add_child(lamp)

	var pole := MeshInstance3D.new()
	pole.mesh = _shared_lamp_pole_mesh
	pole.position = Vector3(0.0, 3.7, 0.0)
	lamp.add_child(pole)

	var arm := MeshInstance3D.new()
	arm.mesh = _shared_lamp_arm_mesh
	arm.position = Vector3(overhang_dir * 1.05, 7.25, 0.0)
	lamp.add_child(arm)

	var bulb := MeshInstance3D.new()
	bulb.mesh = _shared_lamp_bulb_mesh
	bulb.position = Vector3(overhang_dir * 1.95, 7.15, 0.0)
	lamp.add_child(bulb)

	var omni := OmniLight3D.new()
	omni.position = Vector3(overhang_dir * 1.95, 6.65, 0.0)
	omni.light_color = Color(1.0, 0.80, 0.48)
	omni.light_energy = 3.1
	omni.omni_range = 24.0
	omni.omni_attenuation = 1.15
	omni.shadow_enabled = false
	lamp.add_child(omni)

func _build_parked_roadside_vehicles() -> void:
	var parked_root := Node3D.new()
	parked_root.name = "ParkedRoadsideVehicles"
	add_child(parked_root)

	# Small parallel-parked groups (1-3 vehicles) strictly in mid-block curb lanes (±8.65m..±8.75m),
	# well clear of all intersections/crosswalks (±15.5m) and alley entrances (±70 ± 4.5m).
	var curb_car_x: float = AVE_HALF_W - 1.25   # 8.75m
	var curb_truck_x: float = AVE_HALF_W - 1.35 # 8.65m
	var spots: Array[Dictionary] = [
		# Central N-S Avenue (X = 0)
		{"pos": Vector3(curb_car_x, 0.0, -48.0), "yaw": 0.0, "kind": "sedan", "col": 1, "amber": true},
		{"pos": Vector3(curb_truck_x, 0.0, -37.5), "yaw": 0.0, "kind": "truck", "col": 0, "amber": true},
		{"pos": Vector3(-curb_car_x, 0.0, 88.0), "yaw": PI, "kind": "sedan", "col": 3, "amber": false},
		{"pos": Vector3(-curb_car_x, 0.0, 96.5), "yaw": PI, "kind": "kei", "col": 0, "amber": true},
		{"pos": Vector3(curb_car_x, 0.0, -96.0), "yaw": 0.0, "kind": "kei", "col": 4, "amber": false},
		{"pos": Vector3(curb_car_x, 0.0, -104.0), "yaw": 0.0, "kind": "sedan", "col": 2, "amber": false},
		# Central E-W Avenue (Z = 0)
		{"pos": Vector3(36.0, 0.0, -curb_truck_x), "yaw": -PI * 0.5, "kind": "truck", "col": 0, "amber": true},
		{"pos": Vector3(45.5, 0.0, -curb_car_x), "yaw": -PI * 0.5, "kind": "sedan", "col": 3, "amber": false},
		{"pos": Vector3(-37.0, 0.0, curb_car_x), "yaw": PI * 0.5, "kind": "sedan", "col": 1, "amber": false},
		{"pos": Vector3(-45.5, 0.0, curb_car_x), "yaw": PI * 0.5, "kind": "sedan", "col": 4, "amber": true},
		{"pos": Vector3(-53.5, 0.0, curb_car_x), "yaw": PI * 0.5, "kind": "kei", "col": 0, "amber": false},
		{"pos": Vector3(-94.0, 0.0, -curb_truck_x), "yaw": -PI * 0.5, "kind": "truck", "col": 1, "amber": true},
		{"pos": Vector3(-103.5, 0.0, -curb_car_x), "yaw": -PI * 0.5, "kind": "sedan", "col": 2, "amber": false},
		# East & West Main Avenues (X = ±140)
		{"pos": Vector3(140.0 + curb_car_x, 0.0, -34.0), "yaw": 0.0, "kind": "sedan", "col": 2, "amber": false},
		{"pos": Vector3(140.0 + curb_car_x, 0.0, -42.5), "yaw": 0.0, "kind": "kei", "col": 1, "amber": true},
		{"pos": Vector3(140.0 + curb_truck_x, 0.0, 94.0), "yaw": 0.0, "kind": "truck", "col": 0, "amber": true},
		{"pos": Vector3(-140.0 - curb_car_x, 0.0, 34.0), "yaw": PI, "kind": "sedan", "col": 4, "amber": false},
		{"pos": Vector3(-140.0 - curb_car_x, 0.0, 42.5), "yaw": PI, "kind": "kei", "col": 3, "amber": false},
		{"pos": Vector3(-140.0 - curb_truck_x, 0.0, -92.0), "yaw": PI, "kind": "truck", "col": 0, "amber": true},
		# North & South Main Avenues (Z = ±140)
		{"pos": Vector3(38.0, 0.0, -140.0 - curb_car_x), "yaw": -PI * 0.5, "kind": "sedan", "col": 0, "amber": false},
		{"pos": Vector3(46.0, 0.0, -140.0 - curb_car_x), "yaw": -PI * 0.5, "kind": "kei", "col": 2, "amber": true},
		{"pos": Vector3(-96.0, 0.0, -140.0 - curb_truck_x), "yaw": -PI * 0.5, "kind": "truck", "col": 0, "amber": true},
		{"pos": Vector3(-38.0, 0.0, 140.0 + curb_car_x), "yaw": PI * 0.5, "kind": "sedan", "col": 1, "amber": false},
		{"pos": Vector3(-46.5, 0.0, 140.0 + curb_car_x), "yaw": PI * 0.5, "kind": "sedan", "col": 3, "amber": true},
		{"pos": Vector3(95.0, 0.0, 140.0 + curb_truck_x), "yaw": PI * 0.5, "kind": "truck", "col": 1, "amber": true},
		{"pos": Vector3(104.5, 0.0, 140.0 + curb_car_x), "yaw": PI * 0.5, "kind": "sedan", "col": 2, "amber": false},
	]

	var car_idx := 0
	var truck_idx := 0
	for sp in spots:
		var kind: String = str(sp["kind"])
		var pos: Vector3 = sp["pos"]
		var yaw: float = float(sp["yaw"])
		var col_idx: int = int(sp["col"]) % _parked_body_mats.size()
		var has_amber: bool = bool(sp["amber"])
		if kind == "truck":
			truck_idx += 1
			_spawn_parked_box_truck(parked_root, truck_idx, pos, yaw, _parked_body_mats[col_idx], has_amber)
		else:
			car_idx += 1
			_spawn_parked_car(parked_root, car_idx, pos, yaw, _parked_body_mats[col_idx], kind == "kei", has_amber)

func _spawn_parked_car(
	parent: Node3D,
	idx: int,
	pos: Vector3,
	yaw: float,
	body_mat: StandardMaterial3D,
	is_kei: bool,
	has_amber: bool
) -> void:
	var body := StaticBody3D.new()
	body.name = "ParkedCar_%d" % idx
	body.position = pos
	body.rotation.y = yaw
	parent.add_child(body)

	var w: float = 1.56 if is_kei else 1.80
	var len_z: float = 3.32 if is_kei else 4.02
	var body_h: float = 0.66 if is_kei else 0.58
	var cab_h: float = 0.54 if is_kei else 0.46
	var cab_len: float = 2.15 if is_kei else 2.02

	# 1. Lower painted chassis + bumpers
	var chassis := MeshInstance3D.new()
	var c_box := BoxMesh.new()
	c_box.size = Vector3(w, body_h, len_z)
	c_box.material = body_mat
	chassis.mesh = c_box
	chassis.position = Vector3(0.0, 0.24 + body_h * 0.5, 0.0)
	body.add_child(chassis)

	# 2. Dark-tinted glass greenhouse + painted roof cap
	var cab := MeshInstance3D.new()
	var cab_box := BoxMesh.new()
	cab_box.size = Vector3(w * 0.86, cab_h, cab_len)
	cab_box.material = _parked_glass_mat
	cab.mesh = cab_box
	cab.position = Vector3(0.0, 0.24 + body_h + cab_h * 0.5 - 0.02, 0.12 if not is_kei else 0.05)
	body.add_child(cab)

	var roof := MeshInstance3D.new()
	var roof_box := BoxMesh.new()
	roof_box.size = Vector3(w * 0.82, 0.08, cab_len * 0.86)
	roof_box.material = body_mat
	roof.mesh = roof_box
	roof.position = Vector3(0.0, 0.24 + body_h + cab_h + 0.01, 0.12 if not is_kei else 0.05)
	body.add_child(roof)

	# 3. 4 Tires + Alloy Hubs
	var ax_z: float = len_z * 0.31
	var ax_x: float = w * 0.46
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var w_pos := Vector3(sx * ax_x, 0.30, sz * ax_z)
			var tire := MeshInstance3D.new()
			tire.mesh = _shared_parked_tire_mesh
			tire.rotation.z = PI * 0.5
			tire.position = w_pos
			body.add_child(tire)

			var hub := MeshInstance3D.new()
			hub.mesh = _shared_parked_hub_mesh
			hub.rotation.z = PI * 0.5
			hub.position = w_pos
			body.add_child(hub)

	# 4. Turned-off headlights/taillights & subtle dim amber parking/hazard markers
	var head_m := BoxMesh.new()
	head_m.size = Vector3(0.32, 0.14, 0.08)
	head_m.material = _parked_headlight_off_mat
	var tail_m := BoxMesh.new()
	tail_m.size = Vector3(0.36, 0.14, 0.08)
	tail_m.material = _parked_tail_off_mat
	for sx: float in [-1.0, 1.0]:
		var hl := MeshInstance3D.new()
		hl.mesh = head_m
		hl.position = Vector3(sx * (w * 0.34), 0.56, -len_z * 0.5 - 0.01)
		body.add_child(hl)

		var tl := MeshInstance3D.new()
		tl.mesh = tail_m
		tl.position = Vector3(sx * (w * 0.34), 0.60, len_z * 0.5 + 0.01)
		body.add_child(tl)

		if has_amber:
			var mk_f := MeshInstance3D.new()
			mk_f.mesh = _shared_parked_marker_mesh
			mk_f.position = Vector3(sx * (w * 0.41), 0.46, -len_z * 0.5 - 0.015)
			body.add_child(mk_f)

			var mk_r := MeshInstance3D.new()
			mk_r.mesh = _shared_parked_marker_mesh
			mk_r.position = Vector3(sx * (w * 0.41), 0.48, len_z * 0.5 + 0.015)
			body.add_child(mk_r)

	# 5. Solid StaticBody3D collider
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	var total_h: float = body_h + cab_h + 0.28
	shape.size = Vector3(w + 0.06, total_h, len_z + 0.06)
	col.shape = shape
	col.position = Vector3(0.0, total_h * 0.5, 0.0)
	body.add_child(col)

func _spawn_parked_box_truck(
	parent: Node3D,
	idx: int,
	pos: Vector3,
	yaw: float,
	cab_mat: StandardMaterial3D,
	has_amber: bool
) -> void:
	var body := StaticBody3D.new()
	body.name = "ParkedBoxTruck_%d" % idx
	body.position = pos
	body.rotation.y = yaw
	parent.add_child(body)

	# 1. Steel frame rail chassis
	var frame := MeshInstance3D.new()
	var f_box := BoxMesh.new()
	f_box.size = Vector3(1.88, 0.32, 5.15)
	f_box.material = _pole_mat
	frame.mesh = f_box
	frame.position = Vector3(0.0, 0.52, 0.0)
	body.add_child(frame)

	# 2. Isuzu Elf style cab-over-engine front cab + dark wrap windshield
	var cab := MeshInstance3D.new()
	var cab_box := BoxMesh.new()
	cab_box.size = Vector3(1.94, 1.48, 1.44)
	cab_box.material = cab_mat
	cab.mesh = cab_box
	cab.position = Vector3(0.0, 1.38, -1.82)
	body.add_child(cab)

	var windshield := MeshInstance3D.new()
	var ws_box := BoxMesh.new()
	ws_box.size = Vector3(1.82, 0.62, 1.24)
	ws_box.material = _parked_glass_mat
	windshield.mesh = ws_box
	windshield.position = Vector3(0.0, 1.66, -1.88)
	body.add_child(windshield)

	var grille := MeshInstance3D.new()
	var gr_box := BoxMesh.new()
	gr_box.size = Vector3(1.45, 0.34, 0.08)
	gr_box.material = _pole_mat
	grille.mesh = gr_box
	grille.position = Vector3(0.0, 1.00, -2.56)
	body.add_child(grille)

	# 3. White Rear Cargo Box + dark slate lower rub-rails + rear frame
	var cargo := MeshInstance3D.new()
	var cargo_box := BoxMesh.new()
	cargo_box.size = Vector3(2.06, 1.88, 3.55)
	cargo_box.material = _parked_truck_box_mat
	cargo.mesh = cargo_box
	cargo.position = Vector3(0.0, 1.68, 0.78)
	body.add_child(cargo)

	var trim_band := MeshInstance3D.new()
	var tb_box := BoxMesh.new()
	tb_box.size = Vector3(2.10, 0.22, 3.58)
	tb_box.material = _slate_steel_mat
	trim_band.mesh = tb_box
	trim_band.position = Vector3(0.0, 0.86, 0.78)
	body.add_child(trim_band)

	# 4. 4 Commercial Wheels
	for sx: float in [-1.0, 1.0]:
		for az: float in [-1.72, 1.55]:
			var w_pos := Vector3(sx * 0.90, 0.36, az)
			var tire := MeshInstance3D.new()
			tire.mesh = _shared_truck_tire_mesh
			tire.rotation.z = PI * 0.5
			tire.position = w_pos
			body.add_child(tire)

			var hub := MeshInstance3D.new()
			hub.mesh = _shared_parked_hub_mesh
			hub.rotation.z = PI * 0.5
			hub.position = w_pos
			body.add_child(hub)

	# 5. Turned-off lamps & subtle dim amber clearance markers
	for sx: float in [-1.0, 1.0]:
		if has_amber:
			var roof_mk := MeshInstance3D.new()
			roof_mk.mesh = _shared_parked_marker_mesh
			roof_mk.position = Vector3(sx * 0.82, 2.54, -1.04)
			body.add_child(roof_mk)

			var rear_mk := MeshInstance3D.new()
			rear_mk.mesh = _shared_parked_marker_mesh
			rear_mk.position = Vector3(sx * 0.84, 0.86, 2.58)
			body.add_child(rear_mk)

	# 6. Solid StaticBody3D collider
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.08, 2.62, 5.26)
	col.shape = shape
	col.position = Vector3(0.0, 1.31, 0.0)
	body.add_child(col)

func _spawn_clipping_zones() -> void:
	if clipping_zone_scene == null:
		return
	var spots := [
		{"pos": Vector3(0.0, 0.1, 0.0), "rot": 0.0},
		{"pos": Vector3(0.0, 0.1, -140.0), "rot": PI * 0.5},
		{"pos": Vector3(140.0, 0.1, -140.0), "rot": PI * 0.25},
		{"pos": Vector3(140.0, 0.1, 0.0), "rot": 0.0},
		{"pos": Vector3(-140.0, 0.1, 0.0), "rot": PI * 0.5},
		{"pos": Vector3(70.0, 0.1, -70.0), "rot": PI * 0.25},
		{"pos": Vector3(-70.0, 0.1, 70.0), "rot": -PI * 0.25},
	]
	for sp in spots:
		var cz := clipping_zone_scene.instantiate() as Node3D
		cz.position = sp["pos"]
		cz.rotation.y = float(sp["rot"])
		add_child(cz)

func _spawn_coin_trail() -> void:
	var coin_mgr := get_node_or_null("/root/CoinManager")
	if coin_mgr == null:
		return
	var curve := Curve3D.new()
	var pts := [
		Vector3(0.0, 0.8, 35.0),
		Vector3(0.0, 0.8, 0.0),
		Vector3(0.0, 0.8, -140.0),
		Vector3(140.0, 0.8, -140.0),
		Vector3(140.0, 0.8, 0.0),
		Vector3(70.0, 0.8, 0.0),
		Vector3(70.0, 0.8, 140.0),
		Vector3(-70.0, 0.8, 140.0),
		Vector3(-70.0, 0.8, -70.0),
		Vector3(-140.0, 0.8, -70.0),
		Vector3(-140.0, 0.8, 0.0),
		Vector3(0.0, 0.8, 0.0),
	]
	for p in pts:
		curve.add_point(p)
	coin_mgr.spawn_coins_along_curve(self, curve, 34.0, 12.0, 0.0, 5.0)

func _place_car_at_grid() -> void:
	var chosen_car_path: String = ""
	if Engine.has_meta("selected_car_path"):
		chosen_car_path = str(Engine.get_meta("selected_car_path"))
	elif "selected_car_path" in MainMenu:
		chosen_car_path = MainMenu.selected_car_path

	var car: Node3D = null
	if is_inside_tree() and get_tree() != null and get_tree().root != null:
		car = get_tree().root.find_child("DriftCar", true, false) as Node3D
	if chosen_car_path != "" and ResourceLoader.exists(chosen_car_path) and car != null:
		if car.scene_file_path != chosen_car_path:
			var parent = car.get_parent()
			var car_scene: PackedScene = load(chosen_car_path)
			if car_scene != null:
				var new_car = car_scene.instantiate() as Node3D
				new_car.name = "DriftCar"
				parent.remove_child(car)
				car.queue_free()
				parent.add_child(new_car)
				car = new_car

	if car != null:
		var tf := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.85, 52.0))
		car.global_transform = tf
		if "spawn_transform" in car:
			car.spawn_transform = tf
