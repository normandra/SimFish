class_name PlanetTerrain
extends StaticBody3D
## Watertight 6-face Cube-Sphere Voxel Planet with Kenney voxel-pack atlas, baked AO, AStar3D, hydrology & dynamic biomes.

const FACE_RES: int = 20
const BASE_RADIUS: float = 24.0
const STEP_H: float = 0.62
const WATER_RADIUS: float = 23.62
const MIN_ELEV: int = -3 # deep planetary bedrock floor
const MAX_ELEV: int = 6 # towering alpine peaks
const LAYER_COUNT: int = MAX_ELEV - MIN_ELEV + 1
const CHUNK_DIV: int = 2 # 2x2 chunks per face -> 24 fast-rebuild chunks

const MOIST_TEX_W: int = 64
const MOIST_TEX_H: int = 32

enum Biome { OCEAN, LUSH_WETLAND, TEMPERATE_GRASS, DRY_SAVANNA, ARID_DESERT, HIGHLAND_ALPINE, SNOW_PEAK }

const BIOME_NAMES: Dictionary = {
	Biome.OCEAN: "Ocean",
	Biome.LUSH_WETLAND: "Lush Wetland",
	Biome.TEMPERATE_GRASS: "Temperate Grass",
	Biome.DRY_SAVANNA: "Dry Savanna",
	Biome.ARID_DESERT: "Arid Desert",
	Biome.HIGHLAND_ALPINE: "Alpine Highland",
	Biome.SNOW_PEAK: "Snowy Peak",
}

const SPAWN_CLEARING_DIRS: Array[Vector3] = [
	Vector3(0.0, 1.0, 0.0), # Clearing 0: North Cap
	Vector3(0.86, 0.42, 0.28), # Clearing 1: Eastern Temperate Plateau (normalized on read)
	Vector3(-0.78, 0.36, -0.51), # Clearing 2: Western Highland Meadow (normalized on read)
]

const ATLAS_COLS: int = 4
const ATLAS_ROWS: int = 4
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
	SNOW = 11,
	CAVE_STONE = 12,
	ORE_COPPER = 13,
	ORE_IRON = 14,
	BEDROCK = 15,
}

enum Block {
	AIR = 0,
	DIRT = 1,
	GRASS = 2,
	SAND = 3,
	STONE = 4,
	MOSS_STONE = 5,
	SNOW = 6,
	CAVE_STONE = 7,
	ORE_COPPER = 8,
	ORE_IRON = 9,
	BEDROCK = 10,
}

const BLOCK_NAMES: Dictionary = {
	Block.AIR: "Air",
	Block.DIRT: "Dirt",
	Block.GRASS: "Grass Turf",
	Block.SAND: "Sand",
	Block.STONE: "Stone",
	Block.MOSS_STONE: "Mossy Rock",
	Block.SNOW: "Alpine Snow",
	Block.CAVE_STONE: "Deep Cave Stone",
	Block.ORE_COPPER: "Copper Vein",
	Block.ORE_IRON: "Iron Vein",
	Block.BEDROCK: "Bedrock",
}

const BLOCK_TO_TILE: Dictionary = {
	Block.DIRT: Tile.DIRT,
	Block.GRASS: Tile.GRASS_TOP,
	Block.SAND: Tile.SAND,
	Block.STONE: Tile.STONE,
	Block.MOSS_STONE: Tile.ROCK_MOSS,
	Block.SNOW: Tile.SNOW,
	Block.CAVE_STONE: Tile.CAVE_STONE,
	Block.ORE_COPPER: Tile.ORE_COPPER,
	Block.ORE_IRON: Tile.ORE_IRON,
	Block.BEDROCK: Tile.BEDROCK,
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
var _voxels: PackedByteArray = PackedByteArray() # cid * LAYER_COUNT + layer -> Block
var face_res: int = FACE_RES
var base_radius: float = BASE_RADIUS
var water_radius: float = WATER_RADIUS
var world_seed: int = 0
var wetness: float = 0.50
var _seed_offset: Vector3 = Vector3.ZERO
var _astar: AStar3D = AStar3D.new()
var _water_astar: AStar3D = AStar3D.new()
var _chunk_meshes: Array[MeshInstance3D] = []
var _chunk_colliders: Array[CollisionShape3D] = []
var _chunk_vert_counts: PackedInt32Array = PackedInt32Array()
var _water_mesh: MeshInstance3D

var _moisture_img: Image
var _moisture_tex: ImageTexture
var _texel_cell_ids: PackedInt32Array = PackedInt32Array()
var _moisture_dirty: bool = false

var planet_material: ShaderMaterial
var water_material: ShaderMaterial
var vertex_count: int = 0
var cave_voxel_count: int = 0
var cave_mouth_count: int = 0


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
	_populate_voxels()
	_carve_procedural_caves()
	_sync_all_cell_surfaces_from_voxels()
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


func _ridged_fbm_sphere(d: Vector3) -> float:
	var n1: float = 1.0 - absf(sin(d.x * 2.8 + d.z * 2.1) * cos(d.y * 2.5 - d.x * 1.6))
	var n2: float = 1.0 - absf(sin(d.y * 5.2 - d.z * 4.4) * cos(d.x * 4.9 + d.y * 3.1))
	var n3: float = 1.0 - absf(sin((d.x + d.y) * 7.8 + d.z * 6.3))
	return clampf(n1 * 0.56 + n2 * 0.30 + n3 * 0.14, 0.0, 1.0)


func _generate_planet_cells() -> void:
	_cells.clear()
	_cells.resize(6 * face_res * face_res)
	var is_baseline := (world_seed == 0 and is_equal_approx(wetness, 0.50))
	var sea_thresh: float = 0.27 if is_baseline else lerpf(0.14, 0.44, wetness)
	var sand_thresh: float = sea_thresh + 0.075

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

				# North Cap Clearing & Surrounding Natural Mountains / Coastal Cove
				if d_center.y > 0.80:
					var vx := d_center.x
					var vz := d_center.z
					var r_pole := Vector2(vx, vz).length()

					# North-East Mountain Spine (+2 foothills up to +4/+5 alpine ridge)
					if vz < -0.34 and vx > -0.28 and vx < 0.56:
						if vz < -0.52 and vx > 0.02 and vx < 0.38:
							elev = 5
							tile = Tile.SNOW
						elif vz < -0.46 and vx > -0.06 and vx < 0.46:
							elev = 4
							tile = Tile.STONE
						elif vz < -0.41:
							elev = 3
							tile = Tile.ROCK_MOSS
						else:
							elev = 2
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
					# Western Rocky Cliff & Scenic Cave Overlook (-X, -Z)
					elif vx < -0.40 and vz < -0.02:
						if vx < -0.50 and vz < -0.14:
							elev = 4
							tile = Tile.STONE
						elif vx < -0.45:
							elev = 3
							tile = Tile.ROCK_MOSS
						else:
							elev = 2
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
						var cove_dot := d_center.dot(Vector3(0.95, 0.18, 0.25).normalized()) if c1_dot >= c2_dot else d_center.dot(Vector3(-0.88, 0.14, -0.45).normalized())
						if cove_dot > 0.968:
							elev = -1
							tile = Tile.SAND
							is_water = true
						else:
							var rim_hash := _hash_dir(d_center * 3.0)
							elev = 2 if rim_hash > 0.72 else 1 if rim_hash > 0.36 else 0
							tile = Tile.ROCK_MOSS if (elev >= 2 and rim_hash > 0.78) else Tile.GRASS_TOP
							is_water = false
					else:
						# Procedural Oceans, Plains, Hills, Ridged Mountain Ranges & Snowy Peaks
						var h_val := _fbm_sphere(d_center + _seed_offset)
						if h_val < sea_thresh:
							elev = -2 if h_val < sea_thresh * 0.58 else -1
							tile = Tile.SAND
							is_water = true
						elif h_val < sand_thresh:
							elev = 0
							tile = Tile.SAND
						else:
							var land_t := clampf((h_val - sea_thresh) / maxf(0.15, 1.0 - sea_thresh), 0.0, 1.0)
							var ridge := _ridged_fbm_sphere(d_center * 1.15 + _seed_offset * 0.7)
							var ridge_sharp := pow(ridge, 1.75)
							var mtn := land_t * 0.52 + ridge_sharp * 0.58 + (ridge_sharp * land_t) * 0.26
							if mtn < 0.54:
								elev = 0
								tile = Tile.GRASS_TOP
							elif mtn < 0.67:
								elev = 1
								tile = Tile.GRASS_TOP if _hash_dir(d_center + _seed_offset) > 0.22 else Tile.ROCK_MOSS
							elif mtn < 0.80:
								elev = 2
								tile = Tile.ROCK_MOSS if _hash_dir(d_center * 1.7 + _seed_offset) > 0.38 else Tile.GRASS_TOP
							elif mtn < 0.92:
								elev = 3
								tile = Tile.ROCK_MOSS if _hash_dir(d_center * 2.1 + _seed_offset) > 0.45 else Tile.STONE
							elif mtn < 1.04:
								elev = 4
								tile = Tile.STONE if _hash_dir(d_center * 2.5 + _seed_offset) > 0.35 else Tile.GREYSTONE
							elif mtn < 1.15:
								elev = 5
								tile = Tile.SNOW
							else:
								elev = 6
								tile = Tile.SNOW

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
				var edge_nbrs: Array[int] = []
				var edge_defs := [
					{"a": corners[0], "b": corners[1], "du": 0, "dv": -1},
					{"a": corners[1], "b": corners[2], "du": 1, "dv": 0},
					{"a": corners[2], "b": corners[3], "du": 0, "dv": 1},
					{"a": corners[3], "b": corners[0], "du": -1, "dv": 0},
				]
				for ed in edge_defs:
					var nid := _neighbor_across_edge(f, iu, iv, int(ed["du"]), int(ed["dv"]), ed["a"], ed["b"])
					edge_nbrs.append(nid)
					if nid != -1 and not orth.has(nid):
						orth.append(nid)
				_cells[cid]["orth_neighbors"] = orth
				_cells[cid]["edge_neighbors"] = edge_nbrs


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
		# Visual sandy/snow coherence for arid inland desert & snowy alpine peaks
		if not is_water and int(c["biome"]) == Biome.SNOW_PEAK:
			c["tile"] = Tile.SNOW
		elif not is_water and int(c["biome"]) == Biome.ARID_DESERT and tile == Tile.GRASS_TOP:
			c["tile"] = Tile.SAND


func _classify_biome(c: Dictionary) -> int:
	if bool(c["is_water"]):
		return Biome.OCEAN
	var elev: int = c["elev"]
	var moist: float = float(c.get("moisture", 0.5))
	var water_acc: float = float(c.get("water_access", 0.5))
	var temp: float = float(c.get("temperature", 0.5))
	if elev >= 5 or (elev >= 4 and temp < 0.28):
		return Biome.SNOW_PEAK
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
	if biome == Biome.SNOW_PEAK or tile == Tile.SNOW or tile == Tile.BEDROCK:
		c["fertility"] = 0.08
		return
	if tile == Tile.GRASS_TOP:
		base_f = 0.86 if int(c["elev"]) <= 0 else 0.70
	elif tile == Tile.SAND:
		base_f = 0.24
	elif tile == Tile.ROCK_MOSS:
		base_f = 0.38
	elif tile == Tile.STONE or tile == Tile.GRAVEL_STONE or tile == Tile.GRAVEL_DIRT or tile == Tile.CAVE_STONE:
		base_f = 0.16
	c["fertility"] = clampf(base_f * (0.45 + moist * 0.40 + water_acc * 0.22), 0.08, 1.0)


func _elev_to_layer(elev: int) -> int:
	return clampi(elev - MIN_ELEV, 0, LAYER_COUNT - 1)


func _layer_to_elev(layer: int) -> int:
	return layer + MIN_ELEV


func _voxel_idx(cid: int, layer: int) -> int:
	return cid * LAYER_COUNT + layer


func get_voxel(cid: int, layer: int) -> int:
	if cid < 0 or cid >= _cells.size() or layer < 0 or layer >= LAYER_COUNT:
		return Block.AIR
	var idx: int = cid * LAYER_COUNT + layer
	if idx < 0 or idx >= _voxels.size():
		return Block.AIR
	return int(_voxels[idx])


func set_voxel(cid: int, layer: int, block_id: int) -> void:
	if cid < 0 or cid >= _cells.size() or layer < 0 or layer >= LAYER_COUNT:
		return
	var idx: int = cid * LAYER_COUNT + layer
	if idx >= 0 and idx < _voxels.size():
		_voxels[idx] = block_id


func get_highest_solid_layer(cid: int) -> int:
	for l in range(LAYER_COUNT - 1, -1, -1):
		if get_voxel(cid, l) != Block.AIR:
			return l
	return 0


func _chunk_id_for_cell(cid: int) -> int:
	var c: Dictionary = _cells[cid]
	var f: int = int(c["face"])
	var iu: int = int(c["iu"])
	var iv: int = int(c["iv"])
	var cu: int = mini(CHUNK_DIV - 1, (iu * CHUNK_DIV) / face_res)
	var cv: int = mini(CHUNK_DIV - 1, (iv * CHUNK_DIV) / face_res)
	return (f * CHUNK_DIV + cv) * CHUNK_DIV + cu


func _populate_voxels() -> void:
	var n_cells: int = _cells.size()
	_voxels.resize(n_cells * LAYER_COUNT)
	_voxels.fill(Block.AIR)
	for cid in n_cells:
		var c: Dictionary = _cells[cid]
		var top_e: int = clampi(int(c["elev"]), MIN_ELEV, MAX_ELEV)
		var top_l: int = _elev_to_layer(top_e)
		var top_tile: int = int(c["tile"])
		var is_water: bool = bool(c["is_water"])
		var d: Vector3 = c["dir"]

		set_voxel(cid, 0, Block.BEDROCK)
		for l in range(1, top_l + 1):
			var blk: int = Block.STONE
			if l == top_l:
				if is_water:
					blk = Block.SAND
				elif top_tile == Tile.SNOW:
					blk = Block.SNOW
				elif top_tile == Tile.SAND:
					blk = Block.SAND
				elif top_tile == Tile.ROCK_MOSS:
					blk = Block.MOSS_STONE
				elif top_tile == Tile.STONE or top_tile == Tile.GREYSTONE or top_tile == Tile.GRAVEL_STONE:
					blk = Block.STONE
				else:
					blk = Block.GRASS
			elif l == top_l - 1 and not is_water and top_e <= 3 and top_tile != Tile.STONE and top_tile != Tile.ROCK_MOSS:
				blk = Block.SAND if top_tile == Tile.SAND else Block.DIRT
			else:
				var h_ore: float = _hash_dir(d * (19.0 + float(l) * 7.3) + _seed_offset + Vector3(float(l) * 0.37, -float(l) * 0.21, 0.13))
				if l <= 4 and h_ore > 0.90:
					blk = Block.ORE_IRON
				elif l >= 2 and l <= 7 and h_ore > 0.79 and h_ore <= 0.89:
					blk = Block.ORE_COPPER
				elif l <= 3:
					blk = Block.CAVE_STONE
				else:
					blk = Block.STONE
			set_voxel(cid, l, blk)


func _carve_procedural_caves() -> void:
	var n_cells: int = _cells.size()
	var protected_surface: PackedByteArray = PackedByteArray()
	protected_surface.resize(n_cells)
	protected_surface.fill(0)
	var c1_dir: Vector3 = SPAWN_CLEARING_DIRS[1].normalized()
	var c2_dir: Vector3 = SPAWN_CLEARING_DIRS[2].normalized()

	for cid in n_cells:
		var c: Dictionary = _cells[cid]
		var d: Vector3 = c["dir"]
		if bool(c["is_water"]):
			protected_surface[cid] = 1
			continue
		if d.y > 0.90 or d.dot(c1_dir) > 0.93 or d.dot(c2_dir) > 0.93:
			protected_surface[cid] = 1

	# 1. Subterranean cavern ribbons & pockets beneath >=2-layer thick roofs
	for cid in n_cells:
		if bool(_cells[cid]["is_water"]):
			continue
		var top_l: int = get_highest_solid_layer(cid)
		if top_l < 6:
			continue
		var d: Vector3 = _cells[cid]["dir"]
		var top_e: int = _layer_to_elev(top_l)
		var worm_thresh: float = 0.42 if top_e >= 3 else 0.30
		for l in range(2, top_l - 1):
			var phase: float = float(l) * 0.62
			var t1: float = absf(sin(d.x * 5.2 + d.z * 3.8 + phase + _seed_offset.x * 0.4) + cos(d.y * 4.7 - d.x * 3.1 + _seed_offset.y * 0.3))
			var t2: float = sin(d.x * 3.3 - d.y * 4.1 + d.z * 3.7 + phase * 0.5)
			if t1 < worm_thresh and t2 > -0.15:
				set_voxel(cid, l, Block.AIR)

	# 2. Break open visible mountainside cave mouths wherever steep cliffs meet lower valleys
	for cid in n_cells:
		if protected_surface[cid] == 1:
			continue
		var top_l: int = get_highest_solid_layer(cid)
		var top_e: int = _layer_to_elev(top_l)
		if top_e < 3 or top_l < 6:
			continue
		var d: Vector3 = _cells[cid]["dir"]
		var orth: Array = _cells[cid].get("orth_neighbors", [])
		var lower_nbr: int = -1
		var lower_l: int = top_l
		for nid_v in orth:
			var nid: int = int(nid_v)
			if bool(_cells[nid]["is_water"]):
				continue
			var nl: int = get_highest_solid_layer(nid)
			if nl <= top_l - 3 and nl < lower_l:
				lower_l = nl
				lower_nbr = nid
		if lower_nbr != -1 and _hash_dir(d * 5.3 + _seed_offset) > 0.54:
			var mouth_l1: int = clampi(lower_l + 1, 2, top_l - 2)
			var mouth_l2: int = clampi(lower_l + 2, 2, top_l - 2)
			set_voxel(cid, mouth_l1, Block.AIR)
			if mouth_l2 > mouth_l1:
				set_voxel(cid, mouth_l2, Block.AIR)
			# Deepen 1 step into adjacent highland behind cliff for a genuine cavern recess
			for nid2_v in orth:
				var nid2: int = int(nid2_v)
				if nid2 != lower_nbr and get_highest_solid_layer(nid2) >= top_l:
					set_voxel(nid2, mouth_l1, Block.AIR)
					break

	# 3. Guarantee at least one scenic cave mouth in the Western/North-East cliffs overlooking Clearing 0
	var scenic_cli: int = _find_cell_index(Vector3(-0.49, 0.85, -0.18).normalized())
	if scenic_cli != -1 and not bool(_cells[scenic_cli]["is_water"]):
		var stop_l: int = get_highest_solid_layer(scenic_cli)
		if stop_l >= 6:
			set_voxel(scenic_cli, _elev_to_layer(1), Block.AIR)
			if stop_l >= 7:
				set_voxel(scenic_cli, _elev_to_layer(2), Block.AIR)
			set_voxel(scenic_cli, stop_l, Block.MOSS_STONE)
			for n_v in _cells[scenic_cli].get("orth_neighbors", []):
				var nid: int = int(n_v)
				if get_highest_solid_layer(nid) >= 6:
					set_voxel(nid, _elev_to_layer(1), Block.AIR)
					break

	# 3b. Support pass: eliminate paper-thin detached 1-block horizontal shelves
	for cid in n_cells:
		var orth: Array = _cells[cid].get("orth_neighbors", [])
		for l in range(2, LAYER_COUNT - 1):
			if get_voxel(cid, l) != Block.AIR and get_voxel(cid, l - 1) == Block.AIR and get_voxel(cid, l + 1) == Block.AIR:
				var solid_support: int = 0
				for nid_v in orth:
					var nid: int = int(nid_v)
					if get_voxel(nid, l) != Block.AIR and get_voxel(nid, l - 1) != Block.AIR:
						solid_support += 1
				if solid_support < 2:
					set_voxel(cid, l - 1, Block.CAVE_STONE)

	# 4. Dress cave interiors & tally cave statistics
	cave_voxel_count = 0
	cave_mouth_count = 0
	for cid in n_cells:
		var top_l: int = get_highest_solid_layer(cid)
		var orth: Array = _cells[cid].get("orth_neighbors", [])
		var has_mouth_here: bool = false
		for l in range(1, top_l):
			if get_voxel(cid, l) != Block.AIR:
				continue
			cave_voxel_count += 1
			# Darken floor voxel underneath to CAVE_STONE unless ore/bedrock
			var floor_b: int = get_voxel(cid, l - 1)
			if floor_b == Block.STONE or floor_b == Block.DIRT:
				set_voxel(cid, l - 1, Block.CAVE_STONE)
			if not has_mouth_here:
				for nid_v in orth:
					var nid: int = int(nid_v)
					if get_highest_solid_layer(nid) < l and get_voxel(nid, l) == Block.AIR:
						has_mouth_here = true
						break
		if has_mouth_here:
			cave_mouth_count += 1


func _sync_cell_surface_from_voxels(cid: int) -> void:
	var c: Dictionary = _cells[cid]
	var top_l: int = get_highest_solid_layer(cid)
	var top_e: int = _layer_to_elev(top_l)
	var top_blk: int = get_voxel(cid, top_l)
	c["elev"] = top_e
	c["radius"] = base_radius + float(top_e) * STEP_H
	if top_blk != Block.AIR:
		c["tile"] = int(BLOCK_TO_TILE.get(top_blk, Tile.STONE))
	_refresh_cell_derived(c)


func _sync_all_cell_surfaces_from_voxels() -> void:
	for cid in _cells.size():
		_sync_cell_surface_from_voxels(cid)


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

	# Connect 4 orthogonal edge neighbors whenever |de| <= 2 (mountain passes) & valid diagonals whenever |de| <= 1
	for i in _cells.size():
		if not _astar.has_point(i):
			continue
		var c_a: Dictionary = _cells[i]
		var elev_a: int = c_a["elev"]
		var orth: Array = c_a.get("orth_neighbors", [])
		for nid_v in orth:
			var j := int(nid_v)
			if j > i and _astar.has_point(j):
				if absi(elev_a - int(_cells[j]["elev"])) <= 2:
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
	if top_tile == Tile.SNOW:
		return Tile.SNOW
	if top_tile == Tile.CAVE_STONE or top_tile == Tile.ORE_COPPER or top_tile == Tile.ORE_IRON or top_tile == Tile.BEDROCK:
		return top_tile
	if top_tile == Tile.SAND:
		return Tile.SAND
	return Tile.DIRT


func _blit_synthesized_tile(atlas: Image, tile_id: int, img: Image) -> void:
	if img.get_width() != TILE_PX or img.get_height() != TILE_PX:
		img.resize(TILE_PX, TILE_PX, Image.INTERPOLATE_NEAREST)
	var col: int = tile_id % ATLAS_COLS
	var row: int = tile_id / ATLAS_COLS
	atlas.blit_rect(img, Rect2i(0, 0, TILE_PX, TILE_PX), Vector2i(col * TILE_PX, row * TILE_PX))


func _build_atlas_texture() -> ImageTexture:
	var atlas := Image.create(ATLAS_COLS * TILE_PX, ATLAS_ROWS * TILE_PX, false, Image.FORMAT_RGBA8)
	var stone_base: Image = null
	var stone_tex: Texture2D = load(TILE_PATHS[Tile.STONE])
	if stone_tex != null:
		stone_base = stone_tex.get_image()
		if stone_base != null and stone_base.get_format() != Image.FORMAT_RGBA8:
			stone_base.convert(Image.FORMAT_RGBA8)
		if stone_base != null and (stone_base.get_width() != TILE_PX or stone_base.get_height() != TILE_PX):
			stone_base.resize(TILE_PX, TILE_PX, Image.INTERPOLATE_NEAREST)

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
		_blit_synthesized_tile(atlas, int(tile_id), final_tile)

	# Synthesize 16x16 blocky macro-pixel tiles for Snow, Cave Stone, Copper/Iron Ore, Bedrock
	var snow_16: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for py in 16:
		for px in 16:
			var n: float = fmod(absf(sin(float(px) * 12.98 + float(py) * 78.23) * 43758.54), 1.0)
			var c_s: Color = Color(0.84, 0.90, 0.96, 1.0) if n > 0.34 else Color(0.73, 0.82, 0.92, 1.0)
			if py >= 12 and ((px + py) % 3 == 0):
				c_s = Color(0.66, 0.77, 0.90, 1.0)
			snow_16.set_pixel(px, py, c_s)
	_blit_synthesized_tile(atlas, Tile.SNOW, snow_16)

	var cave_img: Image = stone_base.duplicate() if stone_base != null else Image.create(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	var copper_img: Image = cave_img.duplicate()
	var iron_img: Image = cave_img.duplicate()
	for y in TILE_PX:
		for x in TILE_PX:
			var bx: int = x / 8
			var by: int = y / 8
			var sc: Color = cave_img.get_pixel(x, y) if stone_base != null else Color(0.42, 0.42, 0.45, 1.0)
			cave_img.set_pixel(x, y, Color(sc.r * 0.50, sc.g * 0.52, sc.b * 0.58, 1.0))
			var base_dark: Color = Color(sc.r * 0.80, sc.g * 0.80, sc.b * 0.82, 1.0)
			var h: float = fmod(absf(sin(float(bx) * 23.1 + float(by) * 51.7) * 9321.7), 1.0)
			var cop_col: Color = base_dark
			if (bx == 3 and (by == 3 or by == 4)) or (bx == 4 and by == 3) or (bx == 10 and (by == 9 or by == 10)) or (bx == 11 and by == 10) or (bx == 6 and by == 12) or (bx == 12 and by == 4):
				cop_col = Color(0.94, 0.52, 0.22, 1.0) if h > 0.45 else Color(0.30, 0.72, 0.62, 1.0)
			copper_img.set_pixel(x, y, cop_col)
			var irn_col: Color = base_dark
			if (bx == 2 and by == 5) or (bx == 3 and (by == 5 or by == 6)) or (bx == 8 and (by == 3 or by == 4)) or (bx == 9 and by == 4) or (bx == 11 and (by == 11 or by == 12)) or (bx == 5 and by == 10):
				irn_col = Color(0.86, 0.76, 0.66, 1.0) if h > 0.4 else Color(0.56, 0.44, 0.38, 1.0)
			iron_img.set_pixel(x, y, irn_col)
	_blit_synthesized_tile(atlas, Tile.CAVE_STONE, cave_img)
	_blit_synthesized_tile(atlas, Tile.ORE_COPPER, copper_img)
	_blit_synthesized_tile(atlas, Tile.ORE_IRON, iron_img)

	var bed_16: Image = Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for py in 16:
		for px in 16:
			var n_b: float = fmod(absf(sin(float(px) * 41.2 + float(py) * 19.7) * 19283.3), 1.0)
			var lum: float = 0.14 if n_b < 0.45 else (0.24 if n_b < 0.80 else 0.34)
			bed_16.set_pixel(px, py, Color(lum, lum * 0.98, lum * 1.12, 1.0))
	_blit_synthesized_tile(atlas, Tile.BEDROCK, bed_16)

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
	planet_material = ShaderMaterial.new()
	planet_material.shader = SHADER_PLANET_VOXEL
	planet_material.set_shader_parameter("atlas_tex", _build_atlas_texture())
	if _moisture_tex != null:
		planet_material.set_shader_parameter("moisture_map", _moisture_tex)
		planet_material.set_shader_parameter("use_moisture_map", true)

	var total_chunks: int = 6 * CHUNK_DIV * CHUNK_DIV
	_chunk_meshes.clear()
	_chunk_colliders.clear()
	_chunk_vert_counts.resize(total_chunks)
	_chunk_vert_counts.fill(0)

	for chunk_id in total_chunks:
		var mi := MeshInstance3D.new()
		mi.name = "PlanetMesh_%d" % chunk_id
		mi.material_override = planet_material
		add_child(mi)
		_chunk_meshes.append(mi)

		var col := CollisionShape3D.new()
		col.name = "PlanetCollider_%d" % chunk_id
		add_child(col)
		_chunk_colliders.append(col)

		_rebuild_chunk(chunk_id)

	_recompute_total_vertex_count()


func _recompute_total_vertex_count() -> void:
	var total: int = 0
	for v in _chunk_vert_counts:
		total += int(v)
	vertex_count = total


func _rebuild_chunk(chunk_id: int) -> void:
	if chunk_id < 0 or chunk_id >= _chunk_meshes.size():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var face: int = chunk_id / (CHUNK_DIV * CHUNK_DIV)
	var rem: int = chunk_id % (CHUNK_DIV * CHUNK_DIV)
	var cu: int = rem % CHUNK_DIV
	var cv: int = rem / CHUNK_DIV

	for iv in face_res:
		var cell_cv: int = mini(CHUNK_DIV - 1, (iv * CHUNK_DIV) / face_res)
		if cell_cv != cv:
			continue
		for iu in face_res:
			var cell_cu: int = mini(CHUNK_DIV - 1, (iu * CHUNK_DIV) / face_res)
			if cell_cu != cu:
				continue
			var cid := _cell_idx(face, iu, iv)
			_emit_column_voxels(st, cid)

	var mesh := st.commit()
	var verts_in_chunk: int = 0
	if mesh.get_surface_count() > 0:
		var arrays := mesh.surface_get_arrays(0)
		if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			verts_in_chunk = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	_chunk_vert_counts[chunk_id] = verts_in_chunk
	_chunk_meshes[chunk_id].mesh = mesh
	_chunk_colliders[chunk_id].shape = mesh.create_trimesh_shape() if verts_in_chunk > 0 else null


func _emit_column_voxels(st: SurfaceTool, cid: int) -> void:
	var c: Dictionary = _cells[cid]
	var corners: Array = c["corners"]
	var d0: Vector3 = corners[0]
	var d1: Vector3 = corners[1]
	var d2: Vector3 = corners[2]
	var d3: Vector3 = corners[3]
	var c_dir: Vector3 = c["dir"]
	var top_l: int = get_highest_solid_layer(cid)
	var edge_nbrs: Array = c.get("edge_neighbors", [])
	var edge_pts := [[d0, d1], [d1, d2], [d2, d3], [d3, d0]]

	var jitter := 0.94 + _hash_dir(c_dir * 13.0) * 0.10

	for l in LAYER_COUNT:
		var b: int = get_voxel(cid, l)
		if b == Block.AIR:
			continue
		var elev: int = _layer_to_elev(l)
		var r_top: float = base_radius + float(elev) * STEP_H
		var r_bot: float = base_radius + float(elev - 1) * STEP_H
		var tile: int = int(BLOCK_TO_TILE.get(b, Tile.STONE))

		var tint := Color(jitter, jitter, jitter, 1.0)
		if tile == Tile.GRASS_TOP:
			tint *= Color(0.76, 0.80, 0.68, 1.0)
		elif tile == Tile.GRAVEL_STONE:
			tint *= Color(0.84, 0.82, 0.80, 1.0)
		elif tile == Tile.SAND:
			tint *= Color(0.82, 0.76, 0.62, 1.0)
		var is_cave_floor: bool = l < top_l
		if is_cave_floor:
			tint *= Color(0.58, 0.60, 0.66, 1.0)

		# 1. Top exposed face
		if l == LAYER_COUNT - 1 or get_voxel(cid, l + 1) == Block.AIR:
			var ao0 := _corner_voxel_ao(cid, d0, l)
			var ao1 := _corner_voxel_ao(cid, d1, l)
			var ao2 := _corner_voxel_ao(cid, d2, l)
			var ao3 := _corner_voxel_ao(cid, d3, l)
			_emit_oriented_quad(
				st, d0 * r_top, d1 * r_top, d2 * r_top, d3 * r_top, c_dir, _tile_uv_rect(tile),
				Color(tint.r, tint.g, tint.b, ao0),
				Color(tint.r, tint.g, tint.b, ao1),
				Color(tint.r, tint.g, tint.b, ao2),
				Color(tint.r, tint.g, tint.b, ao3)
			)

		# 2. Bottom cave ceiling face (only if open air directly below)
		if l > 0 and get_voxel(cid, l - 1) == Block.AIR:
			var ceil_tile: int = tile if (b == Block.ORE_COPPER or b == Block.ORE_IRON or b == Block.BEDROCK) else Tile.CAVE_STONE
			var ceil_col := Color(0.52 * jitter, 0.54 * jitter, 0.60 * jitter, 0.55)
			_emit_oriented_quad(
				st, d0 * r_bot, d1 * r_bot, d2 * r_bot, d3 * r_bot, -c_dir, _tile_uv_rect(ceil_tile),
				ceil_col, ceil_col, ceil_col, ceil_col
			)

		# 3. 4 side walls wherever horizontal neighbor has AIR at layer l
		var side_tile: int = tile
		if l == LAYER_COUNT - 1 or get_voxel(cid, l + 1) == Block.AIR:
			side_tile = _side_tile_for_top(tile)
		for e_idx in mini(4, edge_nbrs.size()):
			var nid: int = int(edge_nbrs[e_idx])
			if nid != -1 and get_voxel(nid, l) != Block.AIR:
				continue
			var ep: Array = edge_pts[e_idx]
			var ea: Vector3 = ep[0]
			var eb: Vector3 = ep[1]
			var edge_mid: Vector3 = (ea + eb).normalized()
			var out_nrm: Vector3 = (edge_mid - c_dir).normalized()
			if out_nrm.length_squared() < 0.001:
				out_nrm = (edge_mid * r_top - c_dir * r_top).normalized()
			var wall_shade: float = 0.64 if (nid != -1 and get_highest_solid_layer(nid) > l) else 0.96
			_emit_oriented_quad(
				st, ea * r_top, eb * r_top, eb * r_bot, ea * r_bot, out_nrm, _tile_uv_rect(side_tile),
				Color(wall_shade, wall_shade, wall_shade, 0.94),
				Color(wall_shade, wall_shade, wall_shade, 0.94),
				Color(wall_shade * 0.90, wall_shade * 0.90, wall_shade * 0.92, 0.64),
				Color(wall_shade * 0.90, wall_shade * 0.90, wall_shade * 0.92, 0.64)
			)


func _corner_voxel_ao(cid: int, corner_dir: Vector3, layer: int) -> float:
	if layer + 1 >= LAYER_COUNT:
		return 1.0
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
		if cur != cid and get_voxel(cur, layer + 1) != Block.AIR and corner_dir.dot(c["dir"]) > 0.990:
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


func _build_ocean_sphere() -> void:
	_water_mesh = MeshInstance3D.new()
	_water_mesh.name = "PlanetOcean"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for c in _cells:
		if not bool(c["is_water"]):
			continue
		var corners: Array = c["corners"]
		var d0: Vector3 = corners[0]
		var d1: Vector3 = corners[1]
		var d2: Vector3 = corners[2]
		var d3: Vector3 = corners[3]
		var dc: Vector3 = c["dir"]
		var m01: Vector3 = (d0 + d1).normalized()
		var m12: Vector3 = (d1 + d2).normalized()
		var m23: Vector3 = (d2 + d3).normalized()
		var m30: Vector3 = (d3 + d0).normalized()

		# Subdivide 2x2 per water cell so vertex shader waves curve smoothly over the sphere without filling land caves
		var sub_quads := [
			[d0, m01, dc, m30],
			[m01, d1, m12, dc],
			[dc, m12, d2, m23],
			[m30, dc, m23, d3],
		]
		for sq in sub_quads:
			var qa: Vector3 = sq[0]
			var qb: Vector3 = sq[1]
			var qc: Vector3 = sq[2]
			var qd: Vector3 = sq[3]
			var qn: Vector3 = ((qa + qb + qc + qd) * 0.25).normalized()
			var uva := Vector2(atan2(qa.z, qa.x) / TAU + 0.5, asin(clampf(qa.y, -1.0, 1.0)) / PI + 0.5)
			var uvb := Vector2(atan2(qb.z, qb.x) / TAU + 0.5, asin(clampf(qb.y, -1.0, 1.0)) / PI + 0.5)
			var uvc := Vector2(atan2(qc.z, qc.x) / TAU + 0.5, asin(clampf(qc.y, -1.0, 1.0)) / PI + 0.5)
			var uvd := Vector2(atan2(qd.z, qd.x) / TAU + 0.5, asin(clampf(qd.y, -1.0, 1.0)) / PI + 0.5)

			var p0: Vector3 = qa * water_radius
			var p1: Vector3 = qb * water_radius
			var p2: Vector3 = qc * water_radius
			var p3: Vector3 = qd * water_radius
			var cross_n := (p1 - p0).cross(p2 - p0)
			var use_default := cross_n.dot(qn) < 0.0
			var pts := [p0, p1, p2, p3]
			var uvs := [uva, uvb, uvc, uvd]
			var indices := [0, 1, 2, 0, 2, 3] if use_default else [0, 3, 2, 0, 2, 1]
			for idx in indices:
				st.set_normal(qn)
				st.set_uv(uvs[idx])
				st.set_color(Color.WHITE)
				st.add_vertex(pts[idx])

	_water_mesh.mesh = st.commit()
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


# --- Minecraft-Style Volumetric Voxel Picking & Digging API ---

func get_voxel_world_center(cid: int, layer: int) -> Vector3:
	if cid < 0 or cid >= _cells.size():
		return Vector3.ZERO
	var elev: int = _layer_to_elev(layer)
	var r_mid: float = base_radius + (float(elev) - 0.5) * STEP_H
	return (_cells[cid]["dir"] as Vector3) * r_mid


func get_voxel_bounds(cid: int, layer: int) -> Dictionary:
	if cid < 0 or cid >= _cells.size() or layer < 0 or layer >= LAYER_COUNT:
		return {}
	var c: Dictionary = _cells[cid]
	var elev: int = _layer_to_elev(layer)
	var b: int = get_voxel(cid, layer)
	return {
		"cid": cid,
		"layer": layer,
		"elev": elev,
		"block": b,
		"block_name": str(BLOCK_NAMES.get(b, "Block")),
		"dir": c["dir"],
		"corners": c["corners"],
		"r_inner": base_radius + float(elev - 1) * STEP_H,
		"r_outer": base_radius + float(elev) * STEP_H,
		"world_pos": get_voxel_world_center(cid, layer),
		"breakable": b != Block.AIR and b != Block.BEDROCK,
	}


func pick_voxel_from_hit(hit_pos: Vector3, hit_normal: Vector3) -> Dictionary:
	var nrm: Vector3 = hit_normal.normalized()
	if nrm.length_squared() < 0.01:
		nrm = hit_pos.normalized()
	var probes: Array[Vector3] = [
		hit_pos - nrm * (STEP_H * 0.22),
		hit_pos - nrm * (STEP_H * 0.45),
		hit_pos - nrm * 0.08,
	]
	for p in probes:
		if p.length_squared() < 0.01:
			continue
		var cid: int = _find_cell_index(p.normalized())
		if cid < 0 or cid >= _cells.size():
			continue
		var e_float: float = (p.length() - base_radius) / STEP_H
		var layer: int = _elev_to_layer(clampi(int(ceil(e_float)), MIN_ELEV, MAX_ELEV))
		for dl in [0, -1, 1]:
			var l_try: int = layer + int(dl)
			if l_try >= 0 and l_try < LAYER_COUNT:
				var b: int = get_voxel(cid, l_try)
				if b != Block.AIR:
					var info: Dictionary = get_voxel_bounds(cid, l_try)
					info["ok"] = true
					return info
	return {"ok": false}


func _refresh_astar_cell(cid: int) -> void:
	if cid < 0 or cid >= _cells.size():
		return
	var c: Dictionary = _cells[cid]
	if bool(c["is_water"]) or bool(c["blocked"]):
		if _astar.has_point(cid):
			_astar.remove_point(cid)
		return
	var pos: Vector3 = (c["dir"] as Vector3) * float(c["radius"])
	if _astar.has_point(cid):
		_astar.set_point_position(cid, pos)
		var conns: PackedInt64Array = _astar.get_point_connections(cid)
		for other in conns:
			_astar.disconnect_points(cid, int(other))
	else:
		_astar.add_point(cid, pos, 1.0)
	var elev_a: int = int(c["elev"])
	for nid_v in c.get("orth_neighbors", []):
		var j: int = int(nid_v)
		if _astar.has_point(j) and absi(elev_a - int(_cells[j]["elev"])) <= 2:
			_astar.connect_points(cid, j, true)
	var f: int = int(c["face"])
	var iu: int = int(c["iu"])
	var iv: int = int(c["iv"])
	for diag in [[1, 1], [-1, 1], [1, -1], [-1, -1]]:
		var nu: int = iu + int(diag[0])
		var nv: int = iv + int(diag[1])
		if nu >= 0 and nu < face_res and nv >= 0 and nv < face_res:
			var j2: int = _cell_idx(f, nu, nv)
			if _astar.has_point(j2) and absi(elev_a - int(_cells[j2]["elev"])) <= 1:
				_astar.connect_points(cid, j2, true)


func dig_voxel(cid: int, layer: int) -> Dictionary:
	if cid < 0 or cid >= _cells.size() or layer < 0 or layer >= LAYER_COUNT:
		return {"ok": false, "reason": "out_of_bounds"}
	var prev_blk: int = get_voxel(cid, layer)
	if prev_blk == Block.AIR:
		return {"ok": false, "reason": "air"}
	if prev_blk == Block.BEDROCK or layer == 0:
		return {"ok": false, "reason": "bedrock", "block": Block.BEDROCK, "block_name": "Bedrock"}

	var hit_world: Vector3 = get_voxel_world_center(cid, layer)
	var had_roof_above: bool = get_highest_solid_layer(cid) > layer
	set_voxel(cid, layer, Block.AIR)
	if had_roof_above:
		cave_voxel_count += 1
	elif layer > 1 and get_voxel(cid, layer - 1) == Block.AIR:
		cave_voxel_count = maxi(0, cave_voxel_count - 1)

	# Determine resource yield
	var yield_kind: String = "stone"
	if prev_blk == Block.ORE_COPPER:
		yield_kind = "copper"
	elif prev_blk == Block.ORE_IRON:
		yield_kind = "iron"
	elif prev_blk == Block.DIRT or prev_blk == Block.GRASS or prev_blk == Block.SAND:
		yield_kind = "dirt"
	elif prev_blk == Block.SNOW:
		yield_kind = "snow"

	_sync_cell_surface_from_voxels(cid)
	_refresh_astar_cell(cid)
	_moisture_dirty = true

	var dirty_chunks: Dictionary = {}
	dirty_chunks[_chunk_id_for_cell(cid)] = true
	for nid_v in _cells[cid].get("orth_neighbors", []):
		dirty_chunks[_chunk_id_for_cell(int(nid_v))] = true
	for ch_v in dirty_chunks.keys():
		_rebuild_chunk(int(ch_v))
	_recompute_total_vertex_count()

	var c: Dictionary = _cells[cid]
	return {
		"ok": true,
		"cid": cid,
		"layer": layer,
		"block": prev_blk,
		"block_name": str(BLOCK_NAMES.get(prev_blk, "Rock")),
		"yield_kind": yield_kind,
		"world_pos": hit_world,
		"dir": c["dir"],
		"top_radius": float(c["radius"]),
		"new_elev": int(c["elev"]),
	}


func find_nearest_diggable_ore_or_stone(from_pos: Vector3, max_dist: float = 22.0) -> Dictionary:
	var best_score: float = 1e9
	var best: Dictionary = {}
	var c1_dir: Vector3 = SPAWN_CLEARING_DIRS[1].normalized()
	var c2_dir: Vector3 = SPAWN_CLEARING_DIRS[2].normalized()

	for cid in _cells.size():
		var c: Dictionary = _cells[cid]
		if bool(c["is_water"]):
			continue
		var d: Vector3 = c["dir"]
		# Protect central starter village pads from autonomous strip mining
		if d.y > 0.90 or d.dot(c1_dir) > 0.94 or d.dot(c2_dir) > 0.94:
			continue
		var top_l: int = get_highest_solid_layer(cid)
		var elev: int = _layer_to_elev(top_l)
		if elev < 1:
			continue
		var surf_pos: Vector3 = d * float(c["radius"])
		var dist: float = from_pos.distance_to(surf_pos)
		if dist > max_dist:
			continue

		# Prefer exposed ore blocks on cliff/cave faces first, else exposed highland stone/moss rock
		var target_l: int = -1
		var target_b: int = Block.AIR
		for l in range(top_l, maxi(1, top_l - 3), -1):
			var b: int = get_voxel(cid, l)
			if b == Block.ORE_COPPER or b == Block.ORE_IRON:
				target_l = l
				target_b = b
				break
		if target_l == -1:
			var top_b: int = get_voxel(cid, top_l)
			if top_b == Block.STONE or top_b == Block.MOSS_STONE or top_b == Block.CAVE_STONE or elev >= 2:
				target_l = top_l
				target_b = top_b
		if target_l == -1:
			continue

		var ore_bonus: float = -7.0 if (target_b == Block.ORE_COPPER or target_b == Block.ORE_IRON) else 0.0
		var score: float = dist + ore_bonus
		if score < best_score:
			best_score = score
			best = {
				"ok": true,
				"cid": cid,
				"layer": target_l,
				"block": target_b,
				"block_name": str(BLOCK_NAMES.get(target_b, "Rock")),
				"world_pos": get_voxel_world_center(cid, target_l),
				"stand_pos": surf_pos,
			}
	return best
