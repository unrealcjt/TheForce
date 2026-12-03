class_name VfxMeshFactory
extends RefCounted
## 2026 次世代有机 3D 特效网格与纹理静态缓存工厂：
## 彻底消灭圆柱拼接闪电、直立圆锥柱、硬切平滑球壳与二维平纸片刀光！
## 所有有机曲面 ArrayMesh 与 512px 多通道 VFX 纹理全场仅构建/加载一次，零运行时分配。

const VFX_TEX_ROOT := "res://assets/textures/vfx/"

static var _mesh_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}


static func get_vfx_texture(tex_name: String) -> Texture2D:
	if _tex_cache.has(tex_name):
		return _tex_cache[tex_name] as Texture2D

	var res_path := VFX_TEX_ROOT + tex_name + ".png"
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		var loaded := load(res_path)
		if loaded is Texture2D:
			tex = loaded as Texture2D

	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null:
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)

	if tex != null:
		_tex_cache[tex_name] = tex
	return tex


static func prewarm_all() -> int:
	var count := 0
	for tname in ["vfx_fbm_cloud", "vfx_voronoi_energy", "vfx_slash_brush", "vfx_lightning_sheet"]:
		if get_vfx_texture(tname) != null:
			count += 1
	get_curved_slash_mesh()
	get_vortex_plume_mesh()
	get_shock_skirt_mesh()
	get_accretion_funnel_mesh()
	get_subdivided_dome_mesh()
	get_lightning_ribbon_mesh()
	get_rock_debris_mesh()
	get_quasar_jet_mesh()
	get_tectonic_slab_mesh()
	get_orbital_spear_mesh()
	get_suction_stream_mesh()
	for i in range(4):
		get_filigree_ring_mesh(1.55 + float(i) * 0.52, 0.065)
	return count


static func get_curved_slash_mesh() -> ArrayMesh:
	## 3D 立体弯曲扭转刀光带（168° 弧长，带立体微翘弧面与尾端自然收尖，非二维纸片）。
	if _mesh_cache.has("curved_slash"):
		return _mesh_cache["curved_slash"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var arc_segs := 40
	var rad_rings := 4
	var start_ang := -PI * 0.65
	var sweep := PI * 1.28
	var r_inner_base := 0.36
	var r_outer_base := 1.68

	var grid: Array = []
	for i in range(arc_segs + 1):
		var u := float(i) / float(arc_segs)
		var ang := start_ang + u * sweep
		# Natural crescent width taper (narrow at tail u=0, fullest around u=0.68, razor point at u=1.0)
		var width_env := sin(pow(u, 0.72) * PI)
		var r_in := lerpf(r_outer_base * 0.92, r_inner_base, width_env)
		var r_out := r_outer_base * (0.86 + 0.16 * sin(u * PI * 0.85))
		var row: Array = []
		for j in range(rad_rings + 1):
			var v := float(j) / float(rad_rings)
			var r := lerpf(r_in, r_out, v)
			# Subtle 3D cupped camber & dynamic pitch twist along blade wake
			var camber_y := sin(v * PI) * 0.16 * width_env + (u - 0.5) * 0.18 * (v - 0.35)
			var pos := Vector3(cos(ang) * r, camber_y, sin(ang) * r)
			row.append({"pos": pos, "uv": Vector2(u, v)})
		grid.append(row)

	for i in range(arc_segs):
		for j in range(rad_rings):
			var a: Dictionary = grid[i][j]
			var b: Dictionary = grid[i + 1][j]
			var c: Dictionary = grid[i + 1][j + 1]
			var d: Dictionary = grid[i][j + 1]
			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(b["uv"] as Vector2)
			st.add_vertex(b["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)

			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)
			st.set_uv(d["uv"] as Vector2)
			st.add_vertex(d["pos"] as Vector3)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_mesh_cache["curved_slash"] = mesh
	return mesh


static func get_vortex_plume_mesh() -> ArrayMesh:
	## 底部外展贴地、中段扭转收束、顶部自然散开的高细分湍流羽柱（支持 3D 顶点噪声翻涌）。
	if _mesh_cache.has("vortex_plume"):
		return _mesh_cache["vortex_plume"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs := 28
	var stacks := 18
	var grid: Array = []
	for s in range(stacks + 1):
		var v := float(s) / float(stacks)
		# Flared bell skirt at base (v=0), waist around v=0.32, organic plume expansion upward
		var rad := 1.48 * pow(1.0 - v, 2.4) + 0.52 + 0.34 * pow(v, 1.35)
		var y := v
		var twist := v * 1.15
		var row: Array = []
		for i in range(segs + 1):
			var u := float(i) / float(segs)
			var ang := u * TAU + twist
			var pos := Vector3(cos(ang) * rad, y, sin(ang) * rad)
			row.append({"pos": pos, "uv": Vector2(u, v)})
		grid.append(row)

	for s in range(stacks):
		for i in range(segs):
			var a: Dictionary = grid[s][i]
			var b: Dictionary = grid[s][i + 1]
			var c: Dictionary = grid[s + 1][i + 1]
			var d: Dictionary = grid[s + 1][i]
			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(b["uv"] as Vector2)
			st.add_vertex(b["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)

			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)
			st.set_uv(d["uv"] as Vector2)
			st.add_vertex(d["pos"] as Vector3)

	st.generate_normals()
	var mesh := st.commit()
	_mesh_cache["vortex_plume"] = mesh
	return mesh


static func get_shock_skirt_mesh() -> ArrayMesh:
	## 贴地高速扩散的 3D 立体冲击波气浪裙（低伏隆起曲面，非平面纸片）。
	if _mesh_cache.has("shock_skirt"):
		return _mesh_cache["shock_skirt"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs := 36
	var rings := 8
	var grid: Array = []
	for r_idx in range(rings + 1):
		var v := float(r_idx) / float(rings)
		var rad := lerpf(0.35, 1.0, v)
		# Crest peaks near front v=0.72 and hugs ground at outer edge v=1.0
		var y := sin(pow(v, 0.85) * PI) * 0.34
		var row: Array = []
		for i in range(segs + 1):
			var u := float(i) / float(segs)
			var ang := u * TAU
			row.append({"pos": Vector3(cos(ang) * rad, y, sin(ang) * rad), "uv": Vector2(u, v)})
		grid.append(row)

	for r_idx in range(rings):
		for i in range(segs):
			var a: Dictionary = grid[r_idx][i]
			var b: Dictionary = grid[r_idx][i + 1]
			var c: Dictionary = grid[r_idx + 1][i + 1]
			var d: Dictionary = grid[r_idx + 1][i]
			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(b["uv"] as Vector2)
			st.add_vertex(b["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)

			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)
			st.set_uv(d["uv"] as Vector2)
			st.add_vertex(d["pos"] as Vector3)

	st.generate_normals()
	var mesh := st.commit()
	_mesh_cache["shock_skirt"] = mesh
	return mesh


static func get_accretion_funnel_mesh() -> ArrayMesh:
	## 引力黑洞三维吸积涡流漏斗（带立体引力弯曲，取代平纸片硬穿黑洞）。
	if _mesh_cache.has("accretion_funnel"):
		return _mesh_cache["accretion_funnel"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs := 40
	var rings := 12
	var grid: Array = []
	for r_idx in range(rings + 1):
		var v := float(r_idx) / float(rings)
		var rad := lerpf(0.68, 2.35, pow(v, 1.12))
		# Gravitational well curve dipping down near event horizon and sweeping gently outward
		var y := -0.42 * pow(1.0 - v, 2.2) + 0.14 * sin(v * PI)
		var row: Array = []
		for i in range(segs + 1):
			var u := float(i) / float(segs)
			var ang := u * TAU
			var warp_y := y + sin(ang * 2.0 + v * 4.0) * 0.06 * v
			row.append({"pos": Vector3(cos(ang) * rad, warp_y, sin(ang) * rad), "uv": Vector2(u, v)})
		grid.append(row)

	for r_idx in range(rings):
		for i in range(segs):
			var a: Dictionary = grid[r_idx][i]
			var b: Dictionary = grid[r_idx][i + 1]
			var c: Dictionary = grid[r_idx + 1][i + 1]
			var d: Dictionary = grid[r_idx + 1][i]
			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(b["uv"] as Vector2)
			st.add_vertex(b["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)

			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)
			st.set_uv(d["uv"] as Vector2)
			st.add_vertex(d["pos"] as Vector3)

	st.generate_normals()
	var mesh := st.commit()
	_mesh_cache["accretion_funnel"] = mesh
	return mesh


static func get_subdivided_dome_mesh() -> SphereMesh:
	## 高细分平滑球壳（32x20，保证引力透镜折射与顶点翻涌火球无棱角）。
	if _mesh_cache.has("subdivided_dome"):
		return _mesh_cache["subdivided_dome"] as SphereMesh
	var sm := SphereMesh.new()
	sm.radius = 0.6
	sm.height = 1.2
	sm.radial_segments = 32
	sm.rings = 20
	_mesh_cache["subdivided_dome"] = sm
	return sm


static func get_lightning_ribbon_mesh() -> ArrayMesh:
	## 三面星形正交交叉的连续高压闪电丝带（高 14.5m、宽 2.6m，配合 vfx_lightning_sheet.png 呈现真分叉闪电，零圆柱拼接）。
	if _mesh_cache.has("lightning_ribbon"):
		return _mesh_cache["lightning_ribbon"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var height := 14.5
	var half_w := 1.45
	var v_segs := 20

	# 3 intersecting vertical planes at 0°, 60°, 120° so bolt looks volumetric from EVERY camera angle
	for plane_i in range(3):
		var ang := float(plane_i) * (PI / 3.0)
		var dir_x := Vector3(cos(ang), 0.0, sin(ang))
		var normal := Vector3(-sin(ang), 0.0, cos(ang))
		for s in range(v_segs):
			var v0 := float(s) / float(v_segs)
			var v1 := float(s + 1) / float(v_segs)
			# Slight organic sway in ribbon spine
			var sway0 := sin(v0 * PI * 3.0 + float(plane_i) * 1.1) * 0.22 * sin(v0 * PI)
			var sway1 := sin(v1 * PI * 3.0 + float(plane_i) * 1.1) * 0.22 * sin(v1 * PI)
			var y0 := height * (1.0 - v0)
			var y1 := height * (1.0 - v1)
			var c0 := Vector3(sway0 * normal.x, y0, sway0 * normal.z)
			var c1 := Vector3(sway1 * normal.x, y1, sway1 * normal.z)
			var w0 := half_w * (0.85 + 0.30 * v0)
			var w1 := half_w * (0.85 + 0.30 * v1)

			var p00 := c0 - dir_x * w0
			var p10 := c0 + dir_x * w0
			var p01 := c1 - dir_x * w1
			var p11 := c1 + dir_x * w1

			st.set_normal(normal)
			st.set_uv(Vector2(0.0, v0))
			st.add_vertex(p00)
			st.set_normal(normal)
			st.set_uv(Vector2(1.0, v0))
			st.add_vertex(p10)
			st.set_normal(normal)
			st.set_uv(Vector2(1.0, v1))
			st.add_vertex(p11)

			st.set_normal(normal)
			st.set_uv(Vector2(0.0, v0))
			st.add_vertex(p00)
			st.set_normal(normal)
			st.set_uv(Vector2(1.0, v1))
			st.add_vertex(p11)
			st.set_normal(normal)
			st.set_uv(Vector2(0.0, v1))
			st.add_vertex(p01)

	var mesh := st.commit()
	_mesh_cache["lightning_ribbon"] = mesh
	return mesh


static func get_rock_debris_mesh() -> ArrayMesh:
	## 尖锐棱角暗黑玄武岩碎石网格（配真实 PBR 暗岩材质用于引力场轨道浮石，绝非发光紫八面体）。
	if _mesh_cache.has("rock_debris"):
		return _mesh_cache["rock_debris"] as ArrayMesh

	var base := SphereMesh.new()
	base.radius = 0.22
	base.height = 0.44
	base.radial_segments = 7
	base.rings = 4
	var arrays := base.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for idx in range(0, indices.size(), 3):
		var v0 := _deform_rock_vert(verts[indices[idx]])
		var v1 := _deform_rock_vert(verts[indices[idx + 1]])
		var v2 := _deform_rock_vert(verts[indices[idx + 2]])
		var n := (v1 - v0).cross(v2 - v0).normalized()
		st.set_normal(n)
		st.set_uv(Vector2(v0.x * 2.5, v0.z * 2.5))
		st.add_vertex(v0)
		st.set_normal(n)
		st.set_uv(Vector2(v1.x * 2.5, v1.z * 2.5))
		st.add_vertex(v1)
		st.set_normal(n)
		st.set_uv(Vector2(v2.x * 2.5, v2.z * 2.5))
		st.add_vertex(v2)

	var mesh := st.commit()
	_mesh_cache["rock_debris"] = mesh
	return mesh


static func _deform_rock_vert(v: Vector3) -> Vector3:
	var h := sin(v.x * 19.0 + v.y * 13.0) * 0.26 + cos(v.z * 17.0 - v.y * 11.0) * 0.22
	return Vector3(v.x * (1.15 + h), v.y * (0.88 - h * 0.6), v.z * (1.05 + h * 0.8))


static func get_filigree_ring_mesh(major_r: float, minor_r: float = 0.065) -> ArrayMesh:
	## 八角倒角截面金属星盘环（用于大统一奇点，配暗金/冷银 PBR 金属材质而非发光甜甜圈）。
	var key := "filigree_ring_%d" % int(round(major_r * 100.0))
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var maj_segs := 48
	var min_segs := 8
	var rings: Array = []
	for i in range(maj_segs + 1):
		var u := float(i) / float(maj_segs)
		var theta := u * TAU
		var ct := cos(theta)
		var st_a := sin(theta)
		# Periodic ornate lug thickening every 45° (8 astrolabe cardinal nodes)
		var lug := 1.0 + 0.42 * pow(maxf(0.0, cos(theta * 4.0)), 6.0)
		var ring: Array = []
		for j in range(min_segs + 1):
			var v := float(j) / float(min_segs)
			var phi := v * TAU + PI * 0.125
			var cp := cos(phi)
			var sp := sin(phi)
			var rr := major_r + minor_r * lug * cp * 1.45
			var yy := minor_r * lug * sp * 0.62
			ring.append({"pos": Vector3(rr * ct, yy, rr * st_a), "uv": Vector2(u * 6.0, v)})
		rings.append(ring)

	for i in range(maj_segs):
		for j in range(min_segs):
			var a: Dictionary = rings[i][j]
			var b: Dictionary = rings[i + 1][j]
			var c: Dictionary = rings[i + 1][j + 1]
			var d: Dictionary = rings[i][j + 1]
			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(b["uv"] as Vector2)
			st.add_vertex(b["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)

			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)
			st.set_uv(d["uv"] as Vector2)
			st.add_vertex(d["pos"] as Vector3)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func get_quasar_jet_mesh() -> ArrayMesh:
	## 26m 冲天双极类星体相对论喷流束（腰部收束于黑洞核心，向天穹与大地猛烈扩张，支持顶点翻涌）。
	if _mesh_cache.has("quasar_jet"):
		return _mesh_cache["quasar_jet"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs := 28
	var stacks := 22
	var grid: Array = []
	for s in range(stacks + 1):
		var v := float(s) / float(stacks)
		var y := lerpf(-2.4, 24.0, v)
		# Tight relativistic waist at black hole center (v ~ 0.12), flaring dramatically skyward
		var dist_from_waist := absf(v - 0.10)
		var rad := 0.28 + pow(dist_from_waist, 1.32) * 2.45
		var twist := v * 2.4
		var row: Array = []
		for i in range(segs + 1):
			var u := float(i) / float(segs)
			var ang := u * TAU + twist
			row.append({"pos": Vector3(cos(ang) * rad, y, sin(ang) * rad), "uv": Vector2(u, v)})
		grid.append(row)

	for s in range(stacks):
		for i in range(segs):
			var a: Dictionary = grid[s][i]
			var b: Dictionary = grid[s][i + 1]
			var c: Dictionary = grid[s + 1][i + 1]
			var d: Dictionary = grid[s + 1][i]
			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(b["uv"] as Vector2)
			st.add_vertex(b["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)

			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)
			st.set_uv(d["uv"] as Vector2)
			st.add_vertex(d["pos"] as Vector3)

	st.generate_normals()
	var mesh := st.commit()
	_mesh_cache["quasar_jet"] = mesh
	return mesh


static func get_tectonic_slab_mesh() -> ArrayMesh:
	## 巨型裂地玄武岩板块（~1.8m 尖锐棱柱巨岩，引力爆发时从地面破土掀飞悬浮！）。
	if _mesh_cache.has("tectonic_slab"):
		return _mesh_cache["tectonic_slab"] as ArrayMesh

	var base := SphereMesh.new()
	base.radius = 0.65
	base.height = 1.95
	base.radial_segments = 6
	base.rings = 4
	var arrays := base.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for idx in range(0, indices.size(), 3):
		var v0 := _deform_slab_vert(verts[indices[idx]])
		var v1 := _deform_slab_vert(verts[indices[idx + 1]])
		var v2 := _deform_slab_vert(verts[indices[idx + 2]])
		var n := (v1 - v0).cross(v2 - v0).normalized()
		st.set_normal(n)
		st.set_uv(Vector2(v0.x * 1.2, v0.y * 0.8))
		st.add_vertex(v0)
		st.set_normal(n)
		st.set_uv(Vector2(v1.x * 1.2, v1.y * 0.8))
		st.add_vertex(v1)
		st.set_normal(n)
		st.set_uv(Vector2(v2.x * 1.2, v2.y * 0.8))
		st.add_vertex(v2)

	var mesh := st.commit()
	_mesh_cache["tectonic_slab"] = mesh
	return mesh


static func _deform_slab_vert(v: Vector3) -> Vector3:
	var h := sin(v.x * 7.5 + v.y * 5.2) * 0.24 + cos(v.z * 8.1 - v.y * 4.7) * 0.20
	var taper := 1.0 - maxf(0.0, v.y) * 0.35
	return Vector3(v.x * taper * (1.15 + h), v.y * (1.05 + h * 0.25), v.z * 0.58 * taper * (1.10 - h * 0.5))


static func get_orbital_spear_mesh() -> ArrayMesh:
	## 6.5m 巨型锻造核契封锁长枪（尖锐四棱枪刃 + 翼状护手 + 长枪杆，强核大招从天依次砸落插地！）。
	if _mesh_cache.has("orbital_spear"):
		return _mesh_cache["orbital_spear"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Profile along Y (tip at y=0, shaft rising to y=6.5)
	var specs := [
		[0.0, 0.01],
		[1.15, 0.34],
		[1.55, 0.14],
		[1.75, 0.44], # ornate binding crossguard wings
		[1.95, 0.13],
		[5.90, 0.11],
		[6.50, 0.02],
	]
	var segs := 6
	var rings: Array = []
	for sp in specs:
		var y: float = float(sp[0])
		var r: float = float(sp[1])
		var ring: Array = []
		for i in range(segs + 1):
			var u := float(i) / float(segs)
			var a := u * TAU
			ring.append({"pos": Vector3(cos(a) * r, y, sin(a) * r), "uv": Vector2(u * 2.0, y / 6.5)})
		rings.append(ring)

	for r_i in range(rings.size() - 1):
		for i in range(segs):
			var a: Dictionary = rings[r_i][i]
			var b: Dictionary = rings[r_i][i + 1]
			var c: Dictionary = rings[r_i + 1][i + 1]
			var d: Dictionary = rings[r_i + 1][i]
			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(b["uv"] as Vector2)
			st.add_vertex(b["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)

			st.set_uv(a["uv"] as Vector2)
			st.add_vertex(a["pos"] as Vector3)
			st.set_uv(c["uv"] as Vector2)
			st.add_vertex(c["pos"] as Vector3)
			st.set_uv(d["uv"] as Vector2)
			st.add_vertex(d["pos"] as Vector3)

	st.generate_normals()
	var mesh := st.commit()
	_mesh_cache["orbital_spear"] = mesh
	return mesh


static func get_suction_stream_mesh() -> ArrayMesh:
	## 6 条三维螺旋向心抽吸空气流带（第一幕聚势与引力黑洞持续吸入气流，肉眼可见空间撕裂向心抽吸！）。
	if _mesh_cache.has("suction_stream"):
		return _mesh_cache["suction_stream"] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var strands := 6
	var steps := 24
	for k in range(strands):
		var base_ang := float(k) * (TAU / float(strands))
		var tilt := (float(k % 3) - 1.0) * 0.48
		var prev_a := Vector3.ZERO
		var prev_b := Vector3.ZERO
		for s in range(steps + 1):
			var v := float(s) / float(steps) # 0 = outer radius, 1 = singularity center
			var rad := lerpf(5.8, 0.35, pow(v, 0.85))
			var ang := base_ang + v * PI * 2.2
			var y := sin(v * PI) * 1.45 * (1.0 if k % 2 == 0 else -0.65) + cos(ang) * tilt * rad * 0.25
			var center := Vector3(cos(ang) * rad, y, sin(ang) * rad)
			var w := sin(v * PI) * 0.28 + 0.03
			var up_off := Vector3(0.0, w, 0.0)
			var cur_a := center - up_off
			var cur_b := center + up_off
			if s > 0:
				var v0 := float(s - 1) / float(steps)
				st.set_uv(Vector2(0.0, v0))
				st.add_vertex(prev_a)
				st.set_uv(Vector2(1.0, v0))
				st.add_vertex(prev_b)
				st.set_uv(Vector2(1.0, v))
				st.add_vertex(cur_b)

				st.set_uv(Vector2(0.0, v0))
				st.add_vertex(prev_a)
				st.set_uv(Vector2(1.0, v))
				st.add_vertex(cur_b)
				st.set_uv(Vector2(0.0, v))
				st.add_vertex(cur_a)
			prev_a = cur_a
			prev_b = cur_b

	st.generate_normals()
	var mesh := st.commit()
	_mesh_cache["suction_stream"] = mesh
	return mesh
