class_name PlanetTerrain
extends StaticBody3D
## Watertight 6-face Cube-Sphere Voxel Planet with Kenney voxel-pack atlas, baked AO, AStar3D, hydrology & dynamic biomes.

const FACE_RES: int = 20
const BASE_RADIUS: float = 24.0
const STEP_H: float = 0.58
const WATER_RADIUS: float = 23.62
const MIN_ELEV: int = -1 # seabed
const MAX_ELEV: int = 2

const MOIST_TEX_W: int = 64
const MOIST_TEX_H: int = 32

enum Biome { OCEAN, LUSH_WETLAND, TEMPERATE_GRASS, DRY_SAVANNA, ARID_DESERT, HIGHLAND_ALPINE }

const BIOME_NAMES: Dictionary = {
	Biome.OCEAN: "Ocean",
	Biome.LUSH_WETLAND: "Lush Wetland",
	Biome.TEMPERATE_GRASS: "Temperate Grass",
	Biome.DRY_SAVANNA: "Dry Savanna",
	Biome.ARID_DESERT: "Arid Desert",
	Biome.HIGHLAND_ALPINE: "Alpine Highland",
}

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

var _cells: Array[Dictionary] = [] # 6 * face_res * face_res cells
var face_res: int = FACE_RES
var base_radius: float = BASE_RADIUS
var water_radius: float = WATER_RADIUS
var world_seed: int = 0
var wetness: float = 0.50
var _seed_offset: Vector3 = Vector3.ZERO
var _astar: AStar3D = AStar3D.new()
var _water_astar: AStar3D = AStar3D.new()
var _mesh_instance: MeshInstance3D
var _collider: CollisionShape3D
var _water_mesh: MeshInstance3D

var _moisture_img: Image
var _moisture_tex: ImageTexture
var _texel_cell_ids: PackedInt32Array = PackedInt32Array()
var _moisture_dirty: bool = false

var planet_material: ShaderMaterial
var water_material: ShaderMaterial
var vertex_count: int = 0


func configure(cfg: RefCounted) -> void:
	if cfg == null:
		return
	if cfg.has_method("get_face_res"):
		face_res = int(cfg.call("get_face_res"))
	if cfg.has_method("get_planet_radius"):
		base_radius = float(cfg.call("get_planet_radius"))
	if cfg.has_method("get_water_radius"):
		water_radius = float(cfg.call("get_water_radius"))
	if "world_seed" in cfg:
		world_seed = int(cfg.world_seed)
	if "wetness" in cfg:
		wetness = clampf(float(cfg.wetness), 0.0, 1.0)
	if world_seed == 0:
		_seed_offset = Vector3.ZERO
	else:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(abs(world_seed)) + 17
		_seed_offset = Vector3(rng.randf_range(-12.0, 12.0), rng.randf_range(-12.0, 12.0), rng.randf_range(-12.0, 12.0))


func _ready() -> void:
	name = "PlanetTerrain"
	collision_layer = 1
	collision_mask = 0
	_generate_planet_cells()
	_cache_cell_neighbors()
	_compute_hydrology_and_biomes()
	_init_moisture_texture()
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
	return (face * face_res + iv) * face_res + iu


func _hash_dir(d: Vector3) -> float:
	var n := sin(d.x * 19.31 + d.y * 41.73 + d.z * 73.19) * 43758.5453
	return n - floor(n)


func _fbm_sphere(d: Vector3) -> float:
	var v1 := sin(d.x * 3.1 + d.z * 2.4) * cos(d.y * 2.8 - d.x * 1.7)
	var v2 := sin(d.y * 5.7 - d.z * 4.3) * cos(d.x * 5.1 + d.y * 3.3)
	return (v1 * 0.65 + v2 * 0.35) * 0.5 + 0.5


func _generate_planet_cells() -> void:
	_cells.clear()
	_cells.resize(6 * face_res * face_res)
	var is_baseline := (world_seed == 0 and is_equal_approx(wetness, 0.50))
	var sea_thresh: float = 0.29 if is_baseline else lerpf(0.14, 0.46, wetness)
	var sand_thresh: float = sea_thresh + 0.08

	for f in 6:
		for iv in face_res:
			for iu in face_res:
				var u0 := -1.0 + 2.0 * float(iu) / float(face_res)
				var u1 := -1.0 + 2.0 * float(iu + 1) / float(face_res)
				var v0 := -1.0 + 2.0 * float(iv) / float(face_res)
				var v1 := -1.0 + 2.0 * float(iv + 1) / float(face_res)

				var d_center := _cell_dir(f, (u0 + u1) * 0.5, (v0 + v1) * 0.5)
				var elev := 0
				var tile := Tile.GRASS_TOP
				var is_water := false
				var blocked := false

				# North Cap Clearing & Surrounding Natural Biomes
				if d_center.y > 0.80:
					var vx := d_center.x
					var vz := d_center.z
					var r_pole := Vector2(vx, vz).length()

					# North-East Forest Ridge (+1 / +2 terraced hills)
					if vz < -0.34 and vx > -0.28 and vx < 0.52:
						elev = 2 if (vz < -0.50 and vx > 0.04) else 1
						tile = Tile.GRASS_TOP
					# South-East Berry Orchard (+1 gentle terrace)
					elif vx > 0.24 and vz > 0.20 and r_pole < 0.56:
						elev = 1
						tile = Tile.GRASS_TOP
					# Western Coastal Cove & Beach (-X, +Z shoulder)
					elif vx < -0.38 and vz > 0.14:
						elev = -1
						tile = Tile.SAND
						is_water = true
					elif vx < -0.34 and vz > 0.06:
						elev = 0
						tile = Tile.SAND
					# Western backdrop cliff behind clearing
					elif vx < -0.42 and vz < -0.04:
						elev = 1
						tile = Tile.ROCK_MOSS
					else:
						elev = 0
						tile = Tile.SAND if (wetness < 0.22 and r_pole > 0.28) else Tile.GRASS_TOP
				else:
					# Check secondary habitable clearings for distanced primitive pairs
					var c1_dot := d_center.dot(SPAWN_CLEARING_DIRS[1].normalized())
					var c2_dot := d_center.dot(SPAWN_CLEARING_DIRS[2].normalized())
					var clearing_dot := maxf(c1_dot, c2_dot)
					if clearing_dot > 0.92:
						elev = 0
						tile = Tile.SAND if wetness < 0.16 else Tile.GRASS_TOP
						is_water = false
					elif clearing_dot > 0.87:
						# Ensure each distant clearing also borders a small local cove/pond for early hydration
						var cove_dot := d_center.dot(Vector3(0.95, 0.18, 0.25).normalized()) if c1_dot >= c2_dot else d_center.dot(Vector3(-0.88, 0.14, -0.45).normalized())
						if cove_dot > 0.968:
							elev = -1
							tile = Tile.SAND
							is_water = true
						else:
							var rim_hash := _hash_dir(d_center * 3.0)
							elev = 1 if rim_hash > 0.68 else 0
							tile = Tile.ROCK_MOSS if (elev == 1 and rim_hash > 0.82) else Tile.GRASS_TOP
							is_water = false
					else:
						# Rest of the Planet: Procedural oceans, sandy shores, grassy hills, dry plains & rocky ridges
						var h_val := _fbm_sphere(d_center + _seed_offset)
						if h_val < sea_thresh:
							elev = -1
							tile = Tile.SAND
							is_water = true
						elif h_val < sand_thresh:
							elev = 0
							tile = Tile.SAND
						elif h_val < maxf(sand_thresh + 0.14, 0.66):
							elev = 0
							tile = Tile.GRASS_TOP
						elif h_val < 0.81:
							elev = 1
							tile = Tile.GRASS_TOP if _hash_dir(d_center + _seed_offset) > 0.24 else Tile.ROCK_MOSS
						else:
							elev = 2
							tile = Tile.ROCK_MOSS if _hash_dir(d_center * 2.0 + _seed_offset) > 0.35 else Tile.STONE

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
					"radius": base_radius + float(elev) * STEP_H,
					"tile": tile,
					"is_water": is_water,
					"blocked": blocked,
				}


func _find_cell_in_face_window(n: Vector3, f: int, exclude_face: int = -1) -> Dictionary:
	if f == exclude_face:
		return {"id": -1, "dot": -2.0}
	var fb: Dictionary = FACE_BASES[f]
	var denom := maxf(0.22, n.dot(fb["n"]))
	var fu := clampf(n.dot(fb["u"]) / denom, -1.0, 1.0)
	var fv := clampf(n.dot(fb["v"]) / denom, -1.0, 1.0)
	var iu0 := clampi(int(floor((fu + 1.0) * 0.5 * float(face_res))), 0, face_res - 1)
	var iv0 := clampi(int(floor((fv + 1.0) * 0.5 * float(face_res))), 0, face_res - 1)
	var best_id := -1
	var best_dot := -2.0
	for dv in range(-2, 3):
		var iv := iv0 + dv
		if iv < 0 or iv >= face_res:
			continue
		for du in range(-2, 3):
			var iu := iu0 + du
			if iu < 0 or iu >= face_res:
				continue
			var idx := _cell_idx(f, iu, iv)
			var d: float = n.dot(_cells[idx]["dir"])
			if d > best_dot:
				best_dot = d
				best_id = idx
	return {"id": best_id, "dot": best_dot}


func _find_cell_index(dir: Vector3, exclude_face: int = -1) -> int:
	var n := dir.normalized()
	var best_id := 0
	var best_dot := -2.0
	for f in 6:
		if f == exclude_face:
			continue
		var fb: Dictionary = FACE_BASES[f]
		if n.dot(fb["n"]) < 0.35:
			continue
		var hit := _find_cell_in_face_window(n, f, exclude_face)
		if float(hit["dot"]) > best_dot:
			best_dot = float(hit["dot"])
			best_id = int(hit["id"])
	return best_id


func _cache_cell_neighbors() -> void:
	for f in 6:
		for iv in face_res:
			for iu in face_res:
				var cid := _cell_idx(f, iu, iv)
				var corners: Array = _cells[cid]["corners"]
				var orth: Array[int] = []
				var edge_defs := [
					{"a": corners[0], "b": corners[1], "du": 0, "dv": -1},
					{"a": corners[1], "b": corners[2], "du": 1, "dv": 0},
					{"a": corners[2], "b": corners[3], "du": 0, "dv": 1},
					{"a": corners[3], "b": corners[0], "du": -1, "dv": 0},
				]
				for ed in edge_defs:
					var nid := _neighbor_across_edge(f, iu, iv, int(ed["du"]), int(ed["dv"]), ed["a"], ed["b"])
					if nid != -1 and not orth.has(nid):
						orth.append(nid)
				_cells[cid]["orth_neighbors"] = orth


func _compute_hydrology_and_biomes() -> void:
	var n_cells := _cells.size()
	var water_dist: PackedInt32Array = PackedInt32Array()
	water_dist.resize(n_cells)
	water_dist.fill(99)

	var queue: PackedInt32Array = PackedInt32Array()
	for i in n_cells:
		if bool(_cells[i]["is_water"]):
			water_dist[i] = 0
			queue.append(i)

	var head := 0
	while head < queue.size():
		var cid := queue[head]
		head += 1
		var next_d := water_dist[cid] + 1
		if next_d > 10:
			continue
		var orth: Array = _cells[cid].get("orth_neighbors", [])
		for nid_v in orth:
			var nid := int(nid_v)
			if next_d < water_dist[nid]:
				water_dist[nid] = next_d
				queue.append(nid)

	for i in n_cells:
		var c: Dictionary = _cells[i]
		var d: Vector3 = c["dir"]
		var elev: int = c["elev"]
		var tile: int = c["tile"]
		var is_water: bool = bool(c["is_water"])
		var wd := mini(10, water_dist[i])
		var water_access := 1.0 if is_water else clampf(1.0 - float(wd) / 7.5, 0.05, 0.96)
		var temp := clampf(1.0 - absf(d.y) * 0.56 - float(maxi(0, elev)) * 0.14, 0.14, 1.0)
		var dry_noise := _fbm_sphere(d * 1.45 + Vector3(0.4, -0.3, 0.2) + _seed_offset)
		var moist_bias := (wetness - 0.50) * 0.52

		var moisture := 0.55
		if is_water:
			moisture = 1.0
		else:
			moisture = clampf(water_access * 0.72 + (1.0 - temp) * 0.20 + dry_noise * 0.18 - temp * (1.0 - water_access) * 0.36 + moist_bias, 0.04, 0.98)
			# Protect the 3 starting primitive clearings so initial dawn pairs start in habitable green zones
			var pole_dot := d.y
			var c1_dot := d.dot(SPAWN_CLEARING_DIRS[1].normalized())
			var c2_dot := d.dot(SPAWN_CLEARING_DIRS[2].normalized())
			if pole_dot > 0.80 or c1_dot > 0.88 or c2_dot > 0.88:
				var min_m := 0.42 if wetness < 0.22 else 0.64
				moisture = maxf(moisture, min_m)
				water_access = maxf(water_access, min_m - 0.02)

		c["water_dist"] = wd
		c["water_access"] = water_access
		c["temperature"] = temp
		c["moisture"] = moisture
		c["wetness"] = 0.0
		_refresh_cell_derived(c)
		# Visual sandy/rock coherence for arid inland desert & high peaks
		if not is_water and int(c["biome"]) == Biome.ARID_DESERT and tile == Tile.GRASS_TOP:
			c["tile"] = Tile.SAND


func _classify_biome(c: Dictionary) -> int:
	if bool(c["is_water"]):
		return Biome.OCEAN
	var elev: int = c["elev"]
	var moist: float = float(c.get("moisture", 0.5))
	var water_acc: float = float(c.get("water_access", 0.5))
	var temp: float = float(c.get("temperature", 0.5))
	if elev >= 2 or (elev >= 1 and temp < 0.38):
		return Biome.HIGHLAND_ALPINE
	if moist < 0.22:
		return Biome.ARID_DESERT
	if moist < 0.42:
		return Biome.DRY_SAVANNA
	if water_acc >= 0.72 and moist >= 0.68:
		return Biome.LUSH_WETLAND
	return Biome.TEMPERATE_GRASS


func _refresh_cell_derived(c: Dictionary) -> void:
	var biome := _classify_biome(c)
	c["biome"] = biome
	if bool(c["is_water"]):
		c["fertility"] = 0.0
		return
	var moist: float = float(c.get("moisture", 0.5))
	var water_acc: float = float(c.get("water_access", 0.5))
	var tile: int = c["tile"]
	var base_f := 0.42
	if tile == Tile.GRASS_TOP:
		base_f = 0.86 if int(c["elev"]) == 0 else 0.72
	elif tile == Tile.SAND:
		base_f = 0.24
	elif tile == Tile.ROCK_MOSS:
		base_f = 0.38
	elif tile == Tile.STONE or tile == Tile.GRAVEL_STONE or tile == Tile.GRAVEL_DIRT:
		base_f = 0.16
	c["fertility"] = clampf(base_f * (0.45 + moist * 0.40 + water_acc * 0.22), 0.08, 1.0)


func _init_moisture_texture() -> void:
	_texel_cell_ids.resize(MOIST_TEX_W * MOIST_TEX_H)
	for y in MOIST_TEX_H:
		var v := (float(y) + 0.5) / float(MOIST_TEX_H)
		var theta := (v - 0.5) * PI
		var cos_t := cos(theta)
		var sin_t := sin(theta)
		for x in MOIST_TEX_W:
			var u := (float(x) + 0.5) / float(MOIST_TEX_W)
			var phi := (u - 0.5) * TAU
			var dir := Vector3(cos_t * cos(phi), sin_t, cos_t * sin(phi)).normalized()
			_texel_cell_ids[y * MOIST_TEX_W + x] = _find_cell_index(dir)

	_moisture_img = Image.create(MOIST_TEX_W, MOIST_TEX_H, false, Image.FORMAT_RGBA8)
	_moisture_dirty = true
	flush_moisture_texture()
	_moisture_tex = ImageTexture.create_from_image(_moisture_img)


func flush_moisture_texture() -> void:
	if not _moisture_dirty or _moisture_img == null or _texel_cell_ids.is_empty():
		return
	_moisture_dirty = false
	for y in MOIST_TEX_H:
		for x in MOIST_TEX_W:
			var cid := _texel_cell_ids[y * MOIST_TEX_W + x]
			var c: Dictionary = _cells[cid]
			var m := clampf(float(c.get("moisture", 0.5)), 0.0, 1.0)
			var w := clampf(float(c.get("wetness", 0.0)), 0.0, 1.0)
			var t := clampf(float(c.get("temperature", 0.5)), 0.0, 1.0)
			_moisture_img.set_pixel(x, y, Color(m, w, t, 1.0))
	if _moisture_tex != null:
		_moisture_tex.update(_moisture_img)


func _build_nav_graph() -> void:
	_astar.clear()
	for c in _cells:
		if c["is_water"] or c["blocked"]:
			continue
		var pos: Vector3 = c["dir"] * float(c["radius"])
		_astar.add_point(c["id"], pos, 1.0)

	# Connect 4 orthogonal edge neighbors & valid in-face diagonals in O(N) whenever |de| <= 1
	for i in _cells.size():
		if not _astar.has_point(i):
			continue
		var c_a: Dictionary = _cells[i]
		var elev_a: int = c_a["elev"]
		var orth: Array = c_a.get("orth_neighbors", [])
		for nid_v in orth:
			var j := int(nid_v)
			if j > i and _astar.has_point(j):
				if absi(elev_a - int(_cells[j]["elev"])) <= 1:
					_astar.connect_points(i, j, true)
		var f: int = c_a["face"]
		var iu: int = c_a["iu"]
		var iv: int = c_a["iv"]
		for diag in [[1, 1], [-1, 1]]:
			var nu: int = iu + int(diag[0])
			var nv: int = iv + int(diag[1])
			if nu >= 0 and nu < face_res and nv >= 0 and nv < face_res:
				var j2 := _cell_idx(f, nu, nv)
				if j2 > i and _astar.has_point(j2) and absi(elev_a - int(_cells[j2]["elev"])) <= 1:
					_astar.connect_points(i, j2, true)

	_water_astar.clear()
	for c in _cells:
		var wd := int(c.get("water_dist", 9))
		if bool(c["is_water"]) or wd <= 1:
			var r_surf := water_radius if bool(c["is_water"]) else float(c["radius"])
			_water_astar.add_point(c["id"], (c["dir"] as Vector3) * r_surf, 1.0)
	for i in _cells.size():
		if not _water_astar.has_point(i):
			continue
		for nid_v in _cells[i].get("orth_neighbors", []):
			var j := int(nid_v)
			if j > i and _water_astar.has_point(j):
				_water_astar.connect_points(i, j, true)


func find_water_path(from_world: Vector3, to_world: Vector3) -> PackedVector3Array:
	var result := PackedVector3Array()
	if _water_astar.get_point_count() == 0:
		return result
	var start_id := _water_astar.get_closest_point(from_world)
	var end_id := _water_astar.get_closest_point(to_world)
	if start_id == -1 or end_id == -1:
		return result
	for p in _water_astar.get_point_path(start_id, end_id):
		result.append(p)
	return result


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
		for iv in face_res:
			for iu in face_res:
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
				var ao0 := _corner_ao(cid, d0, elev)
				var ao1 := _corner_ao(cid, d1, elev)
				var ao2 := _corner_ao(cid, d2, elev)
				var ao3 := _corner_ao(cid, d3, elev)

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
	if _moisture_tex != null:
		planet_material.set_shader_parameter("moisture_map", _moisture_tex)
		planet_material.set_shader_parameter("use_moisture_map", true)
	_mesh_instance.material_override = planet_material
	add_child(_mesh_instance)

	_collider = CollisionShape3D.new()
	_collider.name = "PlanetCollider"
	_collider.shape = mesh.create_trimesh_shape()
	add_child(_collider)


func _neighbor_across_edge(f: int, iu: int, iv: int, du: int, dv: int, ea: Vector3, eb: Vector3) -> int:
	var nu := iu + du
	var nv := iv + dv
	if nu >= 0 and nu < face_res and nv >= 0 and nv < face_res:
		return _cell_idx(f, nu, nv)

	# Across cube seam: pick the non-same-face cell closest to edge midpoint outside cell f
	var edge_mid := ((ea + eb) * 0.5).normalized()
	var c_dir: Vector3 = _cells[_cell_idx(f, iu, iv)]["dir"]
	var outward := (edge_mid - c_dir).normalized()
	var probe := (edge_mid + outward * 0.06).normalized()
	return _find_cell_index(probe, f)


func _corner_ao(cid: int, corner_dir: Vector3, elev: int) -> float:
	var higher_cnt := 0
	var checked: Dictionary = {}
	var queue: Array[int] = [cid]
	for nid_v in _cells[cid].get("orth_neighbors", []):
		queue.append(int(nid_v))
	var idx_q := 0
	while idx_q < queue.size() and higher_cnt < 3:
		var cur := queue[idx_q]
		idx_q += 1
		if checked.has(cur):
			continue
		checked[cur] = true
		var c: Dictionary = _cells[cur]
		if int(c["elev"]) > elev and corner_dir.dot(c["dir"]) > 0.990:
			higher_cnt += 1
		if idx_q <= 5:
			for n2_v in c.get("orth_neighbors", []):
				if not checked.has(int(n2_v)):
					queue.append(int(n2_v))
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
	sphere.radius = water_radius
	sphere.height = water_radius * 2.0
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


func get_cell_index(dir: Vector3) -> int:
	return _find_cell_index(dir)


func get_biome_at_dir(dir: Vector3) -> int:
	var idx := _find_cell_index(dir)
	return int(_cells[idx].get("biome", Biome.TEMPERATE_GRASS))


func get_biome_name(biome_id: int) -> String:
	return str(BIOME_NAMES.get(biome_id, "Temperate Grass"))


func modify_cell_moisture(cell_idx: int, moisture_delta: float, wetness_delta: float = 0.0) -> void:
	if cell_idx < 0 or cell_idx >= _cells.size():
		return
	var c: Dictionary = _cells[cell_idx]
	if bool(c["is_water"]):
		return
	var prev_m: float = float(c.get("moisture", 0.5))
	var prev_w: float = float(c.get("wetness", 0.0))
	var floor_m := clampf(float(c.get("water_access", 0.05)) * 0.48, 0.05, 0.88)
	var new_m := clampf(prev_m + moisture_delta, floor_m, 1.0)
	var new_w := clampf(prev_w + wetness_delta, 0.0, 1.0)
	if absf(new_m - prev_m) > 0.002 or absf(new_w - prev_w) > 0.002:
		c["moisture"] = new_m
		c["wetness"] = new_w
		_refresh_cell_derived(c)
		_moisture_dirty = true


func get_cell_info(dir: Vector3) -> Dictionary:
	var idx := _find_cell_index(dir)
	var c: Dictionary = _cells[idx]
	var out := c.duplicate()
	out["biome_name"] = get_biome_name(int(c.get("biome", Biome.TEMPERATE_GRASS)))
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
