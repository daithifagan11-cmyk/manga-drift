class_name ForestUtils

const WebPerfUtils = preload("res://scripts/web_perf_utils.gd")

## Procedural mature deciduous oak / sycamore tree, stump, and bark/foliage builders
## with static GPU mesh & material caching for MultiMeshInstance3D performance.

static var _oak_bark_mat: StandardMaterial3D = null
static var _oak_foliage_mat: StandardMaterial3D = null
static var _oak_trunk_mesh: ArrayMesh = null
static var _oak_canopy_mesh: ArrayMesh = null
static var _oak_full_mesh: ArrayMesh = null
static var _bush_foliage_mesh: ArrayMesh = null

static func create_oak_bark_material() -> StandardMaterial3D:
	if _oak_bark_mat != null:
		return _oak_bark_mat
	var bark_mat := StandardMaterial3D.new()
	bark_mat.albedo_color = Color(0.88, 0.84, 0.80)
	bark_mat.roughness = 0.92
	bark_mat.albedo_texture = _create_oak_bark_albedo_texture()
	bark_mat.normal_enabled = not WebPerfUtils.is_web()
	bark_mat.normal_scale = 2.6

	var bark_noise := NoiseTexture2D.new()
	bark_noise.as_normal_map = true
	bark_noise.bump_strength = 9.0
	bark_noise.width = 128
	bark_noise.height = 256
	var fnl := FastNoiseLite.new()
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX
	fnl.frequency = 0.045
	fnl.fractal_octaves = 4
	bark_noise.noise = fnl
	bark_mat.normal_texture = bark_noise
	bark_mat.uv1_scale = Vector3(1.5, 3.0, 1.5)
	_oak_bark_mat = bark_mat
	return bark_mat

static func create_oak_foliage_material() -> StandardMaterial3D:
	if _oak_foliage_mat != null:
		return _oak_foliage_mat
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.vertex_color_use_as_albedo = true
	leaf_mat.albedo_color = Color(1.0, 1.0, 1.0)
	leaf_mat.albedo_texture = _create_leaf_cluster_texture()
	leaf_mat.roughness = 0.84
	if not WebPerfUtils.is_web():
		leaf_mat.diffuse_mode = BaseMaterial3D.DIFFUSE_BURLEY
		leaf_mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		leaf_mat.normal_enabled = true
		leaf_mat.normal_scale = 1.6

		var leaf_bump := NoiseTexture2D.new()
		leaf_bump.as_normal_map = true
		leaf_bump.bump_strength = 6.5
		leaf_bump.width = 128
		leaf_bump.height = 128
		var fnl := FastNoiseLite.new()
		fnl.noise_type = FastNoiseLite.TYPE_CELLULAR
		fnl.frequency = 0.11
		fnl.fractal_octaves = 3
		leaf_bump.noise = fnl
		leaf_mat.normal_texture = leaf_bump

		leaf_mat.subsurf_scatter_enabled = true
		leaf_mat.subsurf_scatter_strength = 0.22
		leaf_mat.subsurf_scatter_transmittance_enabled = true
		leaf_mat.subsurf_scatter_transmittance_color = Color(0.32, 0.56, 0.14)
	_oak_foliage_mat = leaf_mat
	return leaf_mat

# Preserved helper names so any legacy caller automatically gets the upgraded materials
static func create_pine_bark_material() -> StandardMaterial3D:
	return create_oak_bark_material()

static func create_pine_needle_material() -> StandardMaterial3D:
	return create_oak_foliage_material()

static func create_oak_trunk_and_branches_mesh() -> ArrayMesh:
	if _oak_trunk_mesh != null:
		return _oak_trunk_mesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 1. Sturdy slightly crooked main trunk (y = -0.35 at root base up to y = 3.45)
	var trunk_pts: Array[Vector3] = [
		Vector3(0.0, -0.35, 0.0),
		Vector3(0.04, 0.75, -0.02),
		Vector3(0.11, 1.95, 0.05),
		Vector3(0.05, 3.05, -0.03),
		Vector3(-0.02, 3.85, 0.02),
	]
	var trunk_radii: Array[float] = [0.62, 0.44, 0.36, 0.29, 0.18]
	_append_tapered_limb(st, trunk_pts, trunk_radii, 8, false)

	# 2. Flared root buttresses at base
	var root_angles := [0.25, 1.85, 3.35, 4.95]
	for idx in range(root_angles.size()):
		var ang: float = root_angles[idx]
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var pts: Array[Vector3] = [
			Vector3(0.0, 0.65, 0.0) + dir * 0.14,
			Vector3(0.0, 0.18, 0.0) + dir * 0.55,
			Vector3(0.0, -0.35, 0.0) + dir * (0.98 + 0.12 * (idx % 2)),
		]
		var rads: Array[float] = [0.24, 0.17, 0.08]
		_append_tapered_limb(st, pts, rads, 6, false)

	# 3. Primary & secondary spreading limbs peeking cleanly beneath crown gaps
	var limb_specs := [
		# [start, mid, tip, fork_tip, r0, r1, r2]
		[Vector3(0.06, 2.55, 0.02), Vector3(1.15, 3.45, 0.55), Vector3(2.45, 4.35, 1.15), Vector3(1.75, 4.85, 0.25), 0.22, 0.14, 0.06],
		[Vector3(0.05, 2.75, -0.02), Vector3(-1.25, 3.65, 0.48), Vector3(-2.65, 4.45, 1.05), Vector3(-1.85, 5.05, -0.35), 0.23, 0.14, 0.06],
		[Vector3(0.04, 2.85, -0.02), Vector3(0.45, 3.75, -1.25), Vector3(1.10, 4.65, -2.55), Vector3(-0.35, 5.10, -2.05), 0.21, 0.13, 0.06],
		[Vector3(0.03, 3.05, 0.02), Vector3(-0.55, 3.95, -1.10), Vector3(-1.45, 4.85, -2.25), Vector3(-2.10, 4.55, -0.95), 0.19, 0.12, 0.05],
		[Vector3(0.02, 3.15, 0.02), Vector3(0.15, 4.15, 1.18), Vector3(0.35, 5.05, 2.35), Vector3(1.35, 5.15, 1.55), 0.20, 0.12, 0.05],
		[Vector3(-0.01, 3.55, 0.01), Vector3(0.28, 4.55, -0.22), Vector3(0.55, 5.65, -0.45), Vector3(-0.52, 5.75, 0.35), 0.17, 0.11, 0.05],
	]
	for spec in limb_specs:
		var p0: Vector3 = spec[0]
		var p1: Vector3 = spec[1]
		var p2: Vector3 = spec[2]
		var p_fork: Vector3 = spec[3]
		var r0: float = spec[4]
		var r1: float = spec[5]
		var r2: float = spec[6]
		_append_tapered_limb(st, [p0, p1, p2], [r0, r1, r2], 6, true)
		_append_tapered_limb(st, [p1, p_fork], [r1 * 0.85, r2 * 0.8], 5, true)

	st.generate_normals()
	_oak_trunk_mesh = st.commit()
	_oak_trunk_mesh.surface_set_material(0, create_oak_bark_material())
	return _oak_trunk_mesh

static func create_oak_canopy_mesh() -> ArrayMesh:
	if _oak_canopy_mesh != null:
		return _oak_canopy_mesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 12 overlapping, asymmetric puffy broadleaf clusters leaving small natural gaps underneath
	# [center, radii(x, y, z), shade_bias]
	var clusters := [
		# Upper sunlit crown dome (bright olive-lime peaks)
		[Vector3(0.15, 6.45, -0.10), Vector3(2.25, 1.55, 2.15), 0.88],
		[Vector3(-1.35, 6.05, 0.65), Vector3(1.90, 1.35, 1.85), 0.78],
		[Vector3(1.45, 5.95, -0.85), Vector3(1.85, 1.30, 1.80), 0.80],
		[Vector3(-0.55, 5.85, -1.45), Vector3(1.75, 1.25, 1.70), 0.72],
		[Vector3(0.65, 5.75, 1.35), Vector3(1.80, 1.25, 1.75), 0.75],
		# Mid-outer wide spreading asymmetric boughs (~8m crown span)
		[Vector3(2.55, 4.75, 1.10), Vector3(1.95, 1.30, 1.80), 0.56],
		[Vector3(-2.65, 4.85, 0.95), Vector3(1.90, 1.35, 1.85), 0.58],
		[Vector3(1.15, 4.95, -2.45), Vector3(1.85, 1.25, 1.75), 0.52],
		[Vector3(-1.65, 5.05, -2.05), Vector3(1.80, 1.25, 1.70), 0.54],
		[Vector3(0.25, 5.15, 2.35), Vector3(1.85, 1.25, 1.75), 0.58],
		# Lower shaded skirt clusters (gaps between them show spreading oak limbs!)
		[Vector3(2.15, 4.10, -1.25), Vector3(1.55, 1.05, 1.45), 0.34],
		[Vector3(-2.10, 4.05, -0.85), Vector3(1.60, 1.05, 1.50), 0.32],
	]

	for c_idx in range(clusters.size()):
		var cl: Array = clusters[c_idx]
		_append_leafy_cluster(st, cl[0], cl[1], float(cl[2]), c_idx)

	st.generate_normals()
	_oak_canopy_mesh = st.commit()
	_oak_canopy_mesh.surface_set_material(0, create_oak_foliage_material())
	return _oak_canopy_mesh

static func create_oak_tree_mesh() -> ArrayMesh:
	if _oak_full_mesh != null:
		return _oak_full_mesh
	var trunk_m := create_oak_trunk_and_branches_mesh()
	var canopy_m := create_oak_canopy_mesh()
	var combined := ArrayMesh.new()
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk_m.surface_get_arrays(0))
	combined.surface_set_material(0, create_oak_bark_material())
	combined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, canopy_m.surface_get_arrays(0))
	combined.surface_set_material(1, create_oak_foliage_material())
	_oak_full_mesh = combined
	return combined

static func create_broadleaf_bush_mesh() -> ArrayMesh:
	if _bush_foliage_mesh != null:
		return _bush_foliage_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_leafy_cluster(st, Vector3(0.0, 0.72, 0.0), Vector3(1.45, 0.92, 1.40), 0.45, 21)
	_append_leafy_cluster(st, Vector3(0.65, 0.58, 0.35), Vector3(0.95, 0.72, 0.95), 0.38, 22)
	_append_leafy_cluster(st, Vector3(-0.62, 0.62, -0.30), Vector3(0.92, 0.74, 0.90), 0.42, 23)
	st.generate_normals()
	_bush_foliage_mesh = st.commit()
	_bush_foliage_mesh.surface_set_material(0, create_oak_foliage_material())
	return _bush_foliage_mesh

static func _append_tapered_limb(
	st: SurfaceTool,
	pts: Array[Vector3],
	radii: Array[float],
	segs: int,
	cap_end: bool
) -> void:
	if pts.size() < 2 or pts.size() != radii.size():
		return
	var rings: Array = []
	for i in range(pts.size()):
		var t_dir: Vector3
		if i == 0:
			t_dir = (pts[1] - pts[0]).normalized()
		elif i == pts.size() - 1:
			t_dir = (pts[i] - pts[i - 1]).normalized()
		else:
			t_dir = (pts[i + 1] - pts[i - 1]).normalized()
		if t_dir.length_squared() < 1e-6:
			t_dir = Vector3.UP
		var ref: Vector3 = Vector3.RIGHT if absf(t_dir.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
		var u: Vector3 = ref.cross(t_dir).normalized()
		# Pick V = t_dir.cross(u) so U x V == +t_dir and ring quads point strictly outward
		var v: Vector3 = t_dir.cross(u).normalized()
		var r: float = radii[i]
		var ring: Array[Vector3] = []
		var ring_uvs: Array[Vector2] = []
		for j in range(segs):
			var ang: float = (float(j) / float(segs)) * TAU
			var gnarl: float = 1.0 + 0.08 * sin(ang * 3.0 + float(i) * 1.3)
			var offset: Vector3 = (u * cos(ang) + v * sin(ang)) * (r * gnarl)
			ring.append(pts[i] + offset)
			ring_uvs.append(Vector2(float(j) / float(segs), float(i) * 0.45))
		rings.append({"pos": ring, "uv": ring_uvs})

	for i in range(rings.size() - 1):
		var r0: Array = rings[i]["pos"]
		var uv0: Array = rings[i]["uv"]
		var r1: Array = rings[i + 1]["pos"]
		var uv1: Array = rings[i + 1]["uv"]
		for j in range(segs):
			var jn: int = (j + 1) % segs
			var a: Vector3 = r0[j]
			var b: Vector3 = r1[j]
			var c: Vector3 = r1[jn]
			var d: Vector3 = r0[jn]
			var ua: Vector2 = uv0[j]
			var ub: Vector2 = uv1[j]
			var uc: Vector2 = uv1[jn]
			var ud: Vector2 = uv0[jn]
			_add_outward_tri(st, pts[i], a, b, c, ua, ub, uc)
			_add_outward_tri(st, pts[i], a, c, d, ua, uc, ud)

	if cap_end:
		var last_ring: Array = rings[rings.size() - 1]["pos"]
		var last_uv: Array = rings[rings.size() - 1]["uv"]
		var tip: Vector3 = pts[pts.size() - 1]
		var end_dir: Vector3 = (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
		var tip_out: Vector3 = tip + end_dir * (radii[radii.size() - 1] * 0.7)
		for j in range(segs):
			var jn: int = (j + 1) % segs
			_add_outward_tri(st, tip, last_ring[j], tip_out, last_ring[jn], last_uv[j], Vector2(0.5, 1.0), last_uv[jn])

static func _append_leafy_cluster(
	st: SurfaceTool,
	center: Vector3,
	radii: Vector3,
	shade_bias: float,
	seed_idx: int
) -> void:
	# Subdivided octahedron (1 subdivision => 32 ruffled organic leaf-lobe triangles per cluster)
	var base_verts: Array[Vector3] = [
		Vector3(0, 1, 0), Vector3(0, -1, 0),
		Vector3(1, 0, 0), Vector3(-1, 0, 0),
		Vector3(0, 0, 1), Vector3(0, 0, -1),
	]
	var tris: Array = [
		[0, 2, 4], [0, 4, 3], [0, 3, 5], [0, 5, 2],
		[1, 4, 2], [1, 3, 4], [1, 5, 3], [1, 2, 5],
	]

	# 1 subdivision pass (32 triangles per cluster = lush, rounded, leafy silhouettes at low vertex cost)
	var sub_tris: Array = []
	for t in tris:
		var a: Vector3 = base_verts[t[0]].normalized()
		var b: Vector3 = base_verts[t[1]].normalized()
		var c: Vector3 = base_verts[t[2]].normalized()
		var ab: Vector3 = (a + b).normalized()
		var bc: Vector3 = (b + c).normalized()
		var ca: Vector3 = (c + a).normalized()
		sub_tris.append([a, ab, ca])
		sub_tris.append([b, bc, ab])
		sub_tris.append([c, ca, bc])
		sub_tris.append([ab, bc, ca])

	var deep_shade := Color(0.14, 0.30, 0.11)
	var mid_green := Color(0.29, 0.53, 0.17)
	var sunlit_lime := Color(0.58, 0.78, 0.24)
	var sun_dir := Vector3(0.25, 0.92, 0.28).normalized()

	for tri in sub_tris:
		var pts_w: Array[Vector3] = []
		var cols: Array[Color] = []
		var uvs: Array[Vector2] = []
		for k in range(3):
			var n_dir: Vector3 = tri[k]
			var s_f: float = float(seed_idx) * 1.73
			var ruffle: float = (
				0.14 * sin(n_dir.x * 5.2 + s_f)
				+ 0.12 * cos(n_dir.y * 4.7 - s_f * 0.6)
				+ 0.13 * sin(n_dir.z * 5.8 + s_f * 1.2)
			)
			var disp_r: Vector3 = radii * (1.0 + ruffle)
			var local_p := Vector3(n_dir.x * disp_r.x, n_dir.y * disp_r.y, n_dir.z * disp_r.z)
			pts_w.append(center + local_p)
			uvs.append(Vector2(0.5 + n_dir.x * 0.5 + float(seed_idx) * 0.17, 0.5 + n_dir.z * 0.5 + n_dir.y * 0.25))

			# Sun-to-shade gradient: underside/interior darker forest green -> top sunlit olive-lime
			var sun_align: float = clampf(n_dir.dot(sun_dir) * 0.5 + 0.5, 0.0, 1.0)
			var sun_t: float = clampf(lerpf(shade_bias, sun_align, 0.55), 0.0, 1.0)
			var vc: Color = deep_shade.lerp(mid_green, clampf(sun_t * 1.6, 0.0, 1.0))
			if sun_t > 0.55:
				vc = vc.lerp(sunlit_lime, (sun_t - 0.55) / 0.45)
			cols.append(vc)

		_add_outward_colored_tri(st, center, pts_w[0], pts_w[1], pts_w[2], uvs[0], uvs[1], uvs[2], cols[0], cols[1], cols[2])

static func _add_outward_tri(
	st: SurfaceTool,
	ref_center: Vector3,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2
) -> void:
	var out_dir: Vector3 = ((a + b + c) / 3.0) - ref_center
	# Godot front face normal is (c - a).cross(b - a)
	if (c - a).cross(b - a).dot(out_dir) >= 0.0:
		st.set_uv(ua); st.add_vertex(a)
		st.set_uv(ub); st.add_vertex(b)
		st.set_uv(uc); st.add_vertex(c)
	else:
		st.set_uv(ua); st.add_vertex(a)
		st.set_uv(uc); st.add_vertex(c)
		st.set_uv(ub); st.add_vertex(b)

static func _add_outward_colored_tri(
	st: SurfaceTool,
	ref_center: Vector3,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2,
	ca: Color,
	cb: Color,
	cc: Color
) -> void:
	var out_dir: Vector3 = ((a + b + c) / 3.0) - ref_center
	if (c - a).cross(b - a).dot(out_dir) >= 0.0:
		st.set_color(ca); st.set_uv(ua); st.add_vertex(a)
		st.set_color(cb); st.set_uv(ub); st.add_vertex(b)
		st.set_color(cc); st.set_uv(uc); st.add_vertex(c)
	else:
		st.set_color(ca); st.set_uv(ua); st.add_vertex(a)
		st.set_color(cc); st.set_uv(uc); st.add_vertex(c)
		st.set_color(cb); st.set_uv(ub); st.add_vertex(b)

static func _create_oak_bark_albedo_texture() -> ImageTexture:
	var w: int = 128
	var h: int = 128
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var fnl := FastNoiseLite.new()
	fnl.seed = 311
	fnl.noise_type = FastNoiseLite.TYPE_SIMPLEX
	fnl.frequency = 0.09
	fnl.fractal_octaves = 4
	for y in range(h):
		for x in range(w):
			# Stretched vertically for natural fissured oak bark ridges
			var n: float = fnl.get_noise_2d(float(x) * 2.4, float(y) * 0.45) * 0.5 + 0.5
			var ridge: float = smoothstep(0.25, 0.78, n)
			var c := Color(
				lerpf(0.16, 0.40, ridge),
				lerpf(0.13, 0.34, ridge),
				lerpf(0.10, 0.28, ridge),
				1.0
			)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _create_leaf_cluster_texture() -> ImageTexture:
	var sz: int = 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.68, 0.72, 0.64, 1.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 8421

	# Paint ~240 dappled broadleaf silhouettes to give natural leafy detail over vertex shading
	for _k in range(240):
		var cx: float = rng.randf_range(0.0, float(sz))
		var cy: float = rng.randf_range(0.0, float(sz))
		var rx: float = rng.randf_range(4.0, 9.0)
		var ry: float = rx * rng.randf_range(0.55, 0.80)
		var ang: float = rng.randf_range(0.0, TAU)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var shade: float = rng.randf_range(0.56, 1.0)
		var leaf_col := Color(shade * 0.92, shade * 1.0, shade * 0.80, 1.0)
		var bound: int = int(ceil(rx + 1.0))
		for dy in range(-bound, bound + 1):
			for dx in range(-bound, bound + 1):
				var lx: float = (float(dx) * ca + float(dy) * sa) / rx
				var ly: float = (-float(dx) * sa + float(dy) * ca) / ry
				if lx * lx + ly * ly <= 1.0:
					var px: int = posmod(int(round(cx)) + dx, sz)
					var py: int = posmod(int(round(cy)) + dy, sz)
					img.set_pixel(px, py, leaf_col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func create_stump_rings_material() -> StandardMaterial3D:
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.36, 0.26, 0.18)
	ring_mat.roughness = 0.88

	var grad_tex := GradientTexture2D.new()
	grad_tex.width = 128
	grad_tex.height = 128
	grad_tex.fill = GradientTexture2D.FILL_RADIAL
	grad_tex.fill_from = Vector2(0.5, 0.5)
	grad_tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.18, 0.38, 0.62, 0.82, 1.0])
	grad.colors = PackedColorArray([
		Color(0.25, 0.16, 0.10),
		Color(0.42, 0.30, 0.20),
		Color(0.28, 0.18, 0.12),
		Color(0.44, 0.32, 0.22),
		Color(0.26, 0.17, 0.11),
		Color(0.38, 0.28, 0.18)
	])
	grad_tex.gradient = grad
	ring_mat.albedo_texture = grad_tex
	return ring_mat

static func create_tree_stump_mesh(bark_mat: Material = null, ring_mat: Material = null) -> ArrayMesh:
	if bark_mat == null:
		bark_mat = create_oak_bark_material()
	if ring_mat == null:
		ring_mat = create_stump_rings_material()

	var st_bark := SurfaceTool.new()
	var cyl_bark := CylinderMesh.new()
	cyl_bark.top_radius = 0.42
	cyl_bark.bottom_radius = 0.58
	cyl_bark.height = 0.85
	cyl_bark.cap_top = false
	cyl_bark.cap_bottom = false
	cyl_bark.radial_segments = 12
	st_bark.append_from(cyl_bark, 0, Transform3D.IDENTITY)

	var angles = [0.35, 2.25, 4.35]
	for a in angles:
		var stub := CylinderMesh.new()
		stub.top_radius = 0.08
		stub.bottom_radius = 0.18
		stub.height = 0.55
		stub.radial_segments = 6
		var b := Basis(Vector3.UP, a) * Basis(Vector3.FORWARD, deg_to_rad(45.0))
		var offset := Vector3(cos(a) * 0.48, -0.22, sin(a) * 0.48)
		st_bark.append_from(stub, 0, Transform3D(b, offset))

	var mid_stub := CylinderMesh.new()
	mid_stub.top_radius = 0.06
	mid_stub.bottom_radius = 0.12
	mid_stub.height = 0.42
	mid_stub.radial_segments = 6
	var b_mid := Basis(Vector3.UP, 1.4) * Basis(Vector3.RIGHT, deg_to_rad(55.0))
	st_bark.append_from(mid_stub, 0, Transform3D(b_mid, Vector3(0.12, 0.15, -0.42)))

	var bark_mesh := st_bark.commit()

	var st_cap := SurfaceTool.new()
	var cap_disc := CylinderMesh.new()
	cap_disc.top_radius = 0.42
	cap_disc.bottom_radius = 0.42
	cap_disc.height = 0.02
	cap_disc.radial_segments = 12
	st_cap.append_from(cap_disc, 0, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.425, 0.0)))

	var final_mesh := st_cap.commit(bark_mesh)
	final_mesh.surface_set_material(0, bark_mat)
	final_mesh.surface_set_material(1, ring_mat)
	return final_mesh
