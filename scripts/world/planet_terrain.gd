class_name PlanetTerrain
extends StaticBody3D
## Watertight 6-face Cube-Sphere Voxel Planet with Kenney voxel-pack atlas, baked AO, AStar3D, and Jolt trimesh collider.

const FACE_RES: int = 14
const BASE_RADIUS: float = 15.0
const STEP_H: float = 0.55
const WATER_RADIUS: float = 14.65
const MIN_ELEV: int = -1 # seabed
const MAX_ELEV: int = 2

const SPAWN_CLEARING_DIRS: Array[Vector3] = [
	Vector3(0.0, 1.0, 0.0), # Clearing 0: North Cap
	Vector3(0.86, 0.42, 0.28), # Clearing 1: Eastern Temperate Plateau (normalized on read)
	Vector3(-0.78, 0.36, -0.51), # Clearing 2: Western Highland Meadow (normalized on read)
]

const ATLAS_COLS: int = 4
const ATLAS_ROWS: int = 3
const TILE_PX: int = 128

enum Tile {
	GRASS_TOP = 0,
	DIRT_GRASS = 1,
	DIRT = 2,
	GRAVEL_DIRT = 3,
	GRAVEL_STONE = 4,
	STONE = 5,
	GREYSTONE = 6,
	ROCK_MOSS = 7,
	STONE_GRASS = 8,
	SAND = 9,
	WATER = 10,
}

const TILE_PATHS: Dictionary = {
	Tile.GRASS_TOP: "res://assets/kenney/voxel-pack/grass_top.png",
	Tile.DIRT_GRASS: "res://assets/kenney/voxel-pack/dirt_grass.png",
	Tile.DIRT: "res://assets/kenney/voxel-pack/dirt.png",
	Tile.GRAVEL_DIRT: "res://assets/kenney/voxel-pack/gravel_dirt.png",
	Tile.GRAVEL_STONE: "res://assets/kenney/voxel-pack/gravel_stone.png",
	Tile.STONE: "res://assets/kenney/voxel-pack/stone.png",
	Tile.GREYSTONE: "res://assets/kenney/voxel-pack/greystone.png",
	Tile.ROCK_MOSS: "res://assets/kenney/voxel-pack/rock_moss.png",
	Tile.STONE_GRASS: "res://assets/kenney/voxel-pack/stone_grass.png",
	Tile.SAND: "res://assets/kenney/voxel-pack/sand.png",
	Tile.WATER: "res://assets/kenney/voxel-pack/water.png",
}

const SHADER_PLANET_VOXEL := preload("res://shaders/planet_voxel.gdshader")
const SHADER_PLANET_WATER := preload("res://shaders/planet_water.gdshader")
const TEX_WATER := preload("res://assets/kenney/voxel-pack/water.png")

# 6 faces: 0=+Y (Village North Cap), 1=-Y, 2=+X, 3=-X, 4=+Z, 5=-Z
const FACE_BASES := [
	{"n": Vector3(0, 1, 0), "u": Vector3(1, 0, 0), "v": Vector3(0, 0, 1)},
	{"n": Vector3(0, -1, 0), "u": Vector3(1, 0, 0), "v": Vector3(0, 0, -1)},
	{"n": Vector3(1, 0, 0), "u": Vector3(0, 0, -1), "v": Vector3(0, -1, 0)},
	{"n": Vector3(-1, 0, 0), "u": Vector3(0, 0, 1), "v": Vector3(0, -1, 0)},
	{"n": Vector3(0, 0, 1), "u": Vector3(1, 0, 0), "v": Vector3(0, -1, 0)},
	{"n": Vector3(0, 0, -1), "u": Vector3(-1, 0, 0), "v": Vector3(0, -1, 0)},
]

var _cells: Array[Dictionary] = [] # 6 * 14 * 14 = 1176 cells
var _astar: AStar3D = AStar3D.new()
var _mesh_instance: MeshInstance3D
var _collider: CollisionShape3D
var _water_mesh: MeshInstance3D

var planet_material: ShaderMaterial
var water_material: ShaderMaterial
var vertex_count: int = 0


func _ready() -> void:
	name = "PlanetTerrain"
	collision_layer = 1
	collision_mask = 0
	_generate_planet_cells()
	_build_nav_graph()
	_build_mesh_and_collider()
	_build_ocean_sphere()


static func _spherify(c: Vector3) -> Vector3:
	var x2 := c.x * c.x
	var y2 := c.y * c.y
	var z2 := c.z * c.z
	var sx := c.x * sqrt(maxf(0.0, 1.0 - y2 * 0.5 - z2 * 0.5 + (y2 * z2) / 3.0))
	var sy := c.y * sqrt(maxf(0.0, 1.0 - z2 * 0.5 - x2 * 0.5 + (z2 * x2) / 3.0))
	var sz := c.z * sqrt(maxf(0.0, 1.0 - x2 * 0.5 - y2 * 0.5 + (x2 * y2) / 3.0))
	return Vector3(sx, sy, sz).normalized()


func _cell_dir(face: int, fu: float, fv: float) -> Vector3:
	var fb: Dictionary = FACE_BASES[face]
	var cube_pt: Vector3 = fb["n"] + fb["u"] * fu + fb["v"] * fv
	return _spherify(cube_pt)


func _cell_idx(face: int, iu: int, iv: int) -> int:
	return (face * FACE_RES + iv) * FACE_RES + iu


func _hash_dir(d: Vector3) -> float:
	var n := sin(d.x * 19.31 + d.y * 41.73 + d.z * 73.19) * 43758.5453
	return n - floor(n)


func _fbm_sphere(d: Vector3) -> float:
	var v1 := sin(d.x * 3.1 + d.z * 2.4) * cos(d.y * 2.8 - d.x * 1.7)
	var v2 := sin(d.y * 5.7 - d.z * 4.3) * cos(d.x * 5.1 + d.y * 3.3)
	return (v1 * 0.65 + v2 * 0.35) * 0.5 + 0.5


func _generate_planet_cells() -> void:
	_cells.clear()
	_cells.resize(6 * FACE_RES * FACE_RES)

	for f in 6:
		for iv in FACE_RES:
			for iu in FACE_RES:
				var u0 := -1.0 + 2.0 * float(iu) / float(FACE_RES)
				var u1 := -1.0 + 2.0 * float(iu + 1) / float(FACE_RES)
				var v0 := -1.0 + 2.0 * float(iv) / float(FACE_RES)
				var v1 := -1.0 + 2.0 * float(iv + 1) / float(FACE_RES)

				var d_center := _cell_dir(f, (u0 + u1) * 0.5, (v0 + v1) * 0.5)
				var elev := 0
				var tile := Tile.GRASS_TOP
				var is_water := false
				var blocked := false

				# North Cap Clearing & Surrounding Natural Biomes
				if d_center.y > 0.76:
					var vx := d_center.x
					var vz := d_center.z
					var r_pole := Vector2(vx, vz).length()

					# North-East Forest Ridge (+1 / +2 terraced hills)
					if vz < -0.42 and vx > -0.35 and vx < 0.65:
						elev = 2 if (vz < -0.60 and vx > 0.05) else 1
						tile = Tile.GRASS_TOP
					# South-East Berry Orchard (+1 gentle terrace)
					elif vx > 0.32 and vz > 0.26 and r_pole < 0.68:
						elev = 1
						tile = Tile.GRASS_TOP
					# Western Coastal Cove & Beach (-X, +Z shoulder)
					elif vx < -0.52 and vz > 0.18:
						elev = -1
						tile = Tile.SAND
						is_water = true
					elif vx < -0.48 and vz > 0.08:
						elev = 0
						tile = Tile.SAND
					# Western backdrop cliff behind clearing
					elif vx < -0.56 and vz < -0.05:
						elev = 1
						tile = Tile.ROCK_MOSS
					else:
						elev = 0
						tile = Tile.GRASS_TOP
				else:
					# Check secondary habitable clearings for distanced primitive pairs
					var clearing_dot := maxf(
						d_center.dot(SPAWN_CLEARING_DIRS[1].normalized()),
						d_center.dot(SPAWN_CLEARING_DIRS[2].normalized())
					)
					if clearing_dot > 0.89:
						elev = 0
						tile = Tile.GRASS_TOP
						is_water = false
					elif clearing_dot > 0.84:
						var rim_hash := _hash_dir(d_center * 3.0)
						elev = 1 if rim_hash > 0.68 else 0
						tile = Tile.ROCK_MOSS if (elev == 1 and rim_hash > 0.82) else Tile.GRASS_TOP
						is_water = false
					else:
						# Rest of the Planet: Procedural oceans, sandy shores, grassy hills, & rocky ridges
						var h_val := _fbm_sphere(d_center)
						if h_val < 0.30:
							elev = -1
							tile = Tile.SAND
							is_water = true
						elif h_val < 0.39:
							elev = 0
							tile = Tile.SAND
						elif h_val < 0.66:
							elev = 0
							tile = Tile.GRASS_TOP
						elif h_val < 0.80:
							elev = 1
							tile = Tile.GRASS_TOP if _hash_dir(d_center) > 0.22 else Tile.ROCK_MOSS
						else:
							elev = 2
							tile = Tile.ROCK_MOSS if _hash_dir(d_center * 2.0) > 0.35 else Tile.STONE

				var idx := _cell_idx(f, iu, iv)
				_cells[idx] = {
					"id": idx,
					"face": f,
					"iu": iu,
					"iv": iv,
					"dir": d_center,
					"corners": [
						_cell_dir(f, u0, v0),
						_cell_dir(f, u1, v0),
						_cell_dir(f, u1, v1),
						_cell_dir(f, u0, v1),
					],
					"elev": elev,
					"radius": BASE_RADIUS + float(elev) * STEP_H,
					"tile": tile,
					"is_water": is_water,
					"blocked": blocked,
				}


func _find_cell_index(dir: Vector3) -> int:
	var n := dir.normalized()
	var best_idx := 0
	var best_dot := -2.0
	for i in _cells.size():
		var d: float = n.dot(_cells[i]["dir"])
		if d > best_dot:
			best_dot = d
			best_idx = i
	return best_idx


func _find_neighbors_for_cell(cell_id: int) -> Array[int]:
	var c: Dictionary = _cells[cell_id]
	var d: Vector3 = c["dir"]
	var res: Array[int] = []
	# Neighboring cells on a FACE_RES=14 cube-sphere
	for i in _cells.size():
		if i == cell_id:
			continue
		var dot_val: float = d.dot(_cells[i]["dir"])
		if dot_val > 0.976: # catches orthogonal neighbors across cube seams too
			res.append(i)
	return res


func _build_nav_graph() -> void:
	_astar.clear()
	for c in _cells:
		if c["is_water"] or c["blocked"]:
			continue
		var pos: Vector3 = c["dir"] * float(c["radius"])
		_astar.add_point(c["id"], pos, 1.0)

	# Connect neighbors across all 6 faces whenever height diff <= 1 step
	for i in _cells.size():
		if not _astar.has_point(i):
			continue
		var c_a: Dictionary = _cells[i]
		var d_a: Vector3 = c_a["dir"]
		var elev_a: int = c_a["elev"]
		for j in range(i + 1, _cells.size()):
			if not _astar.has_point(j):
				continue
			var c_b: Dictionary = _cells[j]
			var dot_val: float = d_a.dot(c_b["dir"])
			if dot_val > 0.976:
				var de: int = absi(elev_a - int(c_b["elev"]))
				if de <= 1:
					_astar.connect_points(i, j, true)


func find_path(from_world: Vector3, to_world: Vector3) -> PackedVector3Array:
	var result := PackedVector3Array()
	if _astar.get_point_count() == 0:
		return result
	var start_id := _astar.get_closest_point(from_world)
	var end_id := _astar.get_closest_point(to_world)
	if start_id == -1 or end_id == -1:
		return result
	var pts := _astar.get_point_path(start_id, end_id)
	for p in pts:
		result.append(p)
	return result


func _side_tile_for_top(top_tile: int) -> int:
	if top_tile == Tile.GRASS_TOP:
		return Tile.DIRT_GRASS
	if top_tile == Tile.ROCK_MOSS:
		return Tile.STONE_GRASS
	if top_tile == Tile.GRAVEL_STONE:
		return Tile.STONE
	return Tile.DIRT


func _build_atlas_texture() -> ImageTexture:
	var atlas := Image.create(ATLAS_COLS * TILE_PX, ATLAS_ROWS * TILE_PX, false, Image.FORMAT_RGBA8)
	var stone_base: Image = null
	var stone_tex: Texture2D = load(TILE_PATHS[Tile.STONE])
	if stone_tex != null:
		stone_base = stone_tex.get_image()
		if stone_base != null and stone_base.get_format() != Image.FORMAT_RGBA8:
			stone_base.convert(Image.FORMAT_RGBA8)

	for tile_id in TILE_PATHS.keys():
		var path: String = TILE_PATHS[tile_id]
		var tex: Texture2D = load(path)
		if tex == null:
			continue
		var src := tex.get_image()
		if src == null:
			continue
		if src.get_format() != Image.FORMAT_RGBA8:
			src.convert(Image.FORMAT_RGBA8)
		if src.get_width() != TILE_PX or src.get_height() != TILE_PX:
			src.resize(TILE_PX, TILE_PX, Image.INTERPOLATE_NEAREST)
		var final_tile := src
		if int(tile_id) == Tile.ROCK_MOSS and stone_base != null:
			final_tile = stone_base.duplicate()
			final_tile.blend_rect(src, Rect2i(0, 0, TILE_PX, TILE_PX), Vector2i.ZERO)
		var col: int = int(tile_id) % ATLAS_COLS
		var row: int = int(tile_id) / ATLAS_COLS
		atlas.blit_rect(final_tile, Rect2i(0, 0, TILE_PX, TILE_PX), Vector2i(col * TILE_PX, row * TILE_PX))
	atlas.generate_mipmaps()
	return ImageTexture.create_from_image(atlas)


func _tile_uv_rect(tile_id: int) -> Rect2:
	var col := tile_id % ATLAS_COLS
	var row := tile_id / ATLAS_COLS
	var aw := float(ATLAS_COLS * TILE_PX)
	var ah := float(ATLAS_ROWS * TILE_PX)
	var pad_u := 1.5 / aw
	var pad_v := 1.5 / ah
	var u0 := float(col * TILE_PX) / aw + pad_u
	var u1 := float((col + 1) * TILE_PX) / aw - pad_u
	var v0 := float(row * TILE_PX) / ah + pad_v
	var v1 := float((row + 1) * TILE_PX) / ah - pad_v
	return Rect2(u0, v0, u1 - u0, v1 - v0)


func _build_mesh_and_collider() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Precompute vertex AO per cell corner (checks if nearby cells are higher than current cell)
	for f in 6:
		for iv in FACE_RES:
			for iu in FACE_RES:
				var cid := _cell_idx(f, iu, iv)
				var c: Dictionary = _cells[cid]
				var r_top: float = c["radius"]
				var elev: int = c["elev"]
				var tile: int = c["tile"]
				var corners: Array = c["corners"]

				var jitter := 0.94 + _hash_dir(c["dir"] * 13.0) * 0.10
				var tint := Color(jitter, jitter, jitter, 1.0)
				if tile == Tile.GRASS_TOP:
					tint *= Color(0.76, 0.80, 0.68, 1.0)
				elif tile == Tile.GRAVEL_STONE:
					tint *= Color(0.84, 0.82, 0.80, 1.0)
				elif tile == Tile.SAND:
					tint *= Color(0.82, 0.76, 0.62, 1.0)

				var d0: Vector3 = corners[0]
				var d1: Vector3 = corners[1]
				var d2: Vector3 = corners[2]
				var d3: Vector3 = corners[3]

				var p0 := d0 * r_top
				var p1 := d1 * r_top
				var p2 := d2 * r_top
				var p3 := d3 * r_top

				# Approximate corner AO based on nearby higher cells
				var ao0 := _corner_ao(d0, elev)
				var ao1 := _corner_ao(d1, elev)
				var ao2 := _corner_ao(d2, elev)
				var ao3 := _corner_ao(d3, elev)

				_emit_oriented_quad(
					st, p0, p1, p2, p3, c["dir"], _tile_uv_rect(tile),
					Color(tint.r, tint.g, tint.b, ao0),
					Color(tint.r, tint.g, tint.b, ao1),
					Color(tint.r, tint.g, tint.b, ao2),
					Color(tint.r, tint.g, tint.b, ao3)
				)

				# Emit cliff side faces on the 4 edges if adjacent cell is lower
				var edge_defs := [
					{"a": d0, "b": d1, "du": 0, "dv": -1},
					{"a": d1, "b": d2, "du": 1, "dv": 0},
					{"a": d2, "b": d3, "du": 0, "dv": 1},
					{"a": d3, "b": d0, "du": -1, "dv": 0},
				]
				for ed in edge_defs:
					var neighbor_id := _neighbor_across_edge(f, iu, iv, ed["du"], ed["dv"], ed["a"], ed["b"])
					if neighbor_id == -1:
						continue
					var n_elev: int = _cells[neighbor_id]["elev"]
					if elev <= n_elev:
						continue
					var r_bot: float = _cells[neighbor_id]["radius"]
					var side_tile := _side_tile_for_top(tile)
					var edge_mid: Vector3 = (ed["a"] + ed["b"]).normalized()
					var c_dir: Vector3 = c["dir"]
					var out_nrm: Vector3 = (edge_mid - c_dir).normalized()
					if out_nrm.length_squared() < 0.001:
						out_nrm = (edge_mid * r_top - c_dir * r_top).normalized()

					var diff := elev - n_elev
					for step_i in diff:
						var s_top := r_top - float(step_i) * STEP_H
						var s_bot := s_top - STEP_H
						var st_tile := side_tile if step_i == 0 else Tile.STONE
						var sp0: Vector3 = ed["a"] * s_top
						var sp1: Vector3 = ed["b"] * s_top
						var sp2: Vector3 = ed["b"] * s_bot
						var sp3: Vector3 = ed["a"] * s_bot
						_emit_oriented_quad(
							st, sp0, sp1, sp2, sp3, out_nrm, _tile_uv_rect(st_tile),
							Color(0.95, 0.95, 0.95, 0.95),
							Color(0.95, 0.95, 0.95, 0.95),
							Color(0.88, 0.88, 0.88, 0.62),
							Color(0.88, 0.88, 0.88, 0.62)
						)

	var mesh := st.commit()
	var arrays := mesh.surface_get_arrays(0)
	if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
		vertex_count = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "PlanetMesh"
	_mesh_instance.mesh = mesh

	planet_material = ShaderMaterial.new()
	planet_material.shader = SHADER_PLANET_VOXEL
	planet_material.set_shader_parameter("atlas_tex", _build_atlas_texture())
	_mesh_instance.material_override = planet_material
	add_child(_mesh_instance)

	_collider = CollisionShape3D.new()
	_collider.name = "PlanetCollider"
	_collider.shape = mesh.create_trimesh_shape()
	add_child(_collider)


func _neighbor_across_edge(f: int, iu: int, iv: int, du: int, dv: int, ea: Vector3, eb: Vector3) -> int:
	var nu := iu + du
	var nv := iv + dv
	if nu >= 0 and nu < FACE_RES and nv >= 0 and nv < FACE_RES:
		return _cell_idx(f, nu, nv)

	# Across cube seam: pick the non-same-face cell closest to edge midpoint outside cell f
	var edge_mid := ((ea + eb) * 0.5).normalized()
	var c_dir: Vector3 = _cells[_cell_idx(f, iu, iv)]["dir"]
	var outward := (edge_mid - c_dir).normalized()
	var probe := (edge_mid + outward * 0.08).normalized()
	var best_id := -1
	var best_dot := -2.0
	for i in _cells.size():
		if _cells[i]["face"] == f:
			continue
		var d: float = probe.dot(_cells[i]["dir"])
		if d > best_dot:
			best_dot = d
			best_id = i
	return best_id


func _corner_ao(corner_dir: Vector3, elev: int) -> float:
	var higher_cnt := 0
	for c in _cells:
		if int(c["elev"]) > elev and corner_dir.dot(c["dir"]) > 0.988:
			higher_cnt += 1
			if higher_cnt >= 3:
				break
	if higher_cnt >= 3:
		return 0.45
	if higher_cnt == 2:
		return 0.65
	if higher_cnt == 1:
		return 0.82
	return 1.0


func _emit_oriented_quad(
	st: SurfaceTool,
	p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
	out_normal: Vector3, uv_rect: Rect2,
	c0: Color, c1: Color, c2: Color, c3: Color
) -> void:
	var uv0 := uv_rect.position
	var uv1 := Vector2(uv_rect.end.x, uv_rect.position.y)
	var uv2 := uv_rect.end
	var uv3 := Vector2(uv_rect.position.x, uv_rect.end.y)

	# In Godot CW front-face convention, (p1-p0).cross(p2-p0) points opposite out_normal
	var cross_n := (p1 - p0).cross(p2 - p0)
	var use_default := cross_n.dot(out_normal) < 0.0
	var pts := [p0, p1, p2, p3]
	var uvs := [uv0, uv1, uv2, uv3]
	var cols := [c0, c1, c2, c3]
	var indices := [0, 1, 2, 0, 2, 3] if use_default else [0, 3, 2, 0, 2, 1]

	for idx in indices:
		st.set_normal(out_normal)
		st.set_uv(uvs[idx])
		st.set_color(cols[idx])
		st.add_vertex(pts[idx])


func _build_ocean_sphere() -> void:
	_water_mesh = MeshInstance3D.new()
	_water_mesh.name = "PlanetOcean"
	var sphere := SphereMesh.new()
	sphere.radius = WATER_RADIUS
	sphere.height = WATER_RADIUS * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	_water_mesh.mesh = sphere
	_water_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	water_material = ShaderMaterial.new()
	water_material.shader = SHADER_PLANET_WATER
	water_material.render_priority = -2
	water_material.set_shader_parameter("water_tex", TEX_WATER)
	_water_mesh.material_override = water_material
	add_child(_water_mesh)


# --- Public Spherical Surface API ---

func get_surface_radius(dir: Vector3) -> float:
	var idx := _find_cell_index(dir)
	return float(_cells[idx]["radius"])


func get_surface_point(dir: Vector3) -> Vector3:
	var n := dir.normalized()
	return n * get_surface_radius(n)


func is_water_at_dir(dir: Vector3) -> bool:
	var idx := _find_cell_index(dir)
	return bool(_cells[idx]["is_water"])


func get_cells() -> Array[Dictionary]:
	return _cells


func get_cell_info(dir: Vector3) -> Dictionary:
	var idx := _find_cell_index(dir)
	var c: Dictionary = _cells[idx]
	var tile: int = c["tile"]
	var fertility := 0.35
	var moisture := 0.45
	if bool(c["is_water"]):
		fertility = 0.0
		moisture = 1.0
	elif tile == Tile.GRASS_TOP:
		fertility = 0.86 if int(c["elev"]) == 0 else 0.74
		moisture = 0.78 if int(c["elev"]) == 0 else 0.62
	elif tile == Tile.SAND:
		fertility = 0.28
		moisture = 0.85
	elif tile == Tile.ROCK_MOSS:
		fertility = 0.40
		moisture = 0.50
	elif tile == Tile.STONE or tile == Tile.GRAVEL_STONE or tile == Tile.GRAVEL_DIRT:
		fertility = 0.18
		moisture = 0.30
	var out := c.duplicate()
	out["fertility"] = fertility
	out["moisture"] = moisture
	return out


func get_cells_matching(filter_fn: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in _cells:
		if filter_fn.call(c):
			out.append(c)
	return out


func get_surface_basis(dir: Vector3, yaw_rad: float = 0.0) -> Basis:
	var up := dir.normalized()
	var ref_fwd := Vector3.FORWARD if absf(up.y) > 0.92 else Vector3.UP
	var right := ref_fwd.cross(up).normalized()
	var back := right.cross(up).normalized()
	var b := Basis(right, up, back).orthonormalized()
	if absf(yaw_rad) > 0.0001:
		b = b.rotated(up, yaw_rad)
	return b
