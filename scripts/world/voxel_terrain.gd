class_name VoxelTerrain
extends StaticBody3D
## Multi-elevation Dwarf-Fortress-inspired 3D voxel terrain with Kenney voxel-pack atlas, baked AO, and Jolt trimesh.

const GRID_MIN: int = -14
const GRID_MAX: int = 13 # 28x28 columns covering [-14..14]
const GRID_SIZE: int = 28
const SLICE_MIN: int = -6 # y = -3.0m
const SLICE_MAX: int = 5  # y = +2.5m (12 slices of 0.5m height)
const SLICE_COUNT: int = 12
const SLICE_HEIGHT: float = 0.5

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

const SHADER_TERRAIN := preload("res://shaders/voxel_terrain.gdshader")
const SHADER_WATER := preload("res://shaders/voxel_water.gdshader")
const TEX_WATER := preload("res://assets/kenney/voxel-pack/water.png")

const AO_CURVE := [0.42, 0.66, 0.84, 1.0]

# Occupancy & surface metadata
var _voxels: PackedByteArray # 0 = air, >0 = tile_top + 1
var _top_y_grid: PackedFloat32Array
var _water_grid: PackedByteArray
var _surface_kind: PackedByteArray # 0=grass,1=hearth,2=trail,3=rock,4=sand,5=water

var _mesh_instance: MeshInstance3D
var _collider: CollisionShape3D
var _astar: AStar2D = AStar2D.new()
var _top_slice_grid: PackedInt32Array
var _top_tile_grid: PackedInt32Array
var terrain_material: ShaderMaterial
var vertex_count: int = 0


func _ready() -> void:
	name = "VoxelTerrain"
	collision_layer = 1
	collision_mask = 0
	_generate_layout()
	_build_nav_graph()
	_build_mesh_and_collider()
	_build_water_surface()


func _col_idx(gx: int, gz: int) -> int:
	return (gx - GRID_MIN) + (gz - GRID_MIN) * GRID_SIZE


func _vox_idx(gx: int, sy: int, gz: int) -> int:
	return (gx - GRID_MIN) + ((gz - GRID_MIN) + (sy - SLICE_MIN) * GRID_SIZE) * GRID_SIZE


func _in_bounds(gx: int, gz: int) -> bool:
	return gx >= GRID_MIN and gx <= GRID_MAX and gz >= GRID_MIN and gz <= GRID_MAX


func _is_solid(gx: int, sy: int, gz: int) -> bool:
	if not _in_bounds(gx, gz):
		return false
	if sy < SLICE_MIN or sy > SLICE_MAX:
		return false
	return _voxels[_vox_idx(gx, sy, gz)] != 0


func _hash2(gx: int, gz: int) -> float:
	var n := sin(float(gx) * 12.9898 + float(gz) * 78.233) * 43758.5453
	return n - floor(n)


func _generate_layout() -> void:
	_voxels = PackedByteArray()
	_voxels.resize(GRID_SIZE * GRID_SIZE * SLICE_COUNT)
	_voxels.fill(0)

	_top_y_grid = PackedFloat32Array()
	_top_y_grid.resize(GRID_SIZE * GRID_SIZE)

	_water_grid = PackedByteArray()
	_water_grid.resize(GRID_SIZE * GRID_SIZE)
	_water_grid.fill(0)

	_surface_kind = PackedByteArray()
	_surface_kind.resize(GRID_SIZE * GRID_SIZE)
	_surface_kind.fill(0)

	_top_slice_grid = PackedInt32Array()
	_top_slice_grid.resize(GRID_SIZE * GRID_SIZE)

	_top_tile_grid = PackedInt32Array()
	_top_tile_grid.resize(GRID_SIZE * GRID_SIZE)

	for gz in range(GRID_MIN, GRID_MAX + 1):
		for gx in range(GRID_MIN, GRID_MAX + 1):
			var cidx := _col_idx(gx, gz)
			var top_slice := 0 # default y = 0.0 (slice -1 top is 0.0; solid up to slice < 0)
			var kind := 0 # grass

			# 1. Sunken spring pond in SW corner (x in -10..-7, z in 6..9)
			if gx >= -10 and gx <= -7 and gz >= 6 and gz <= 9:
				top_slice = -2 # top at -1.0m
				kind = 5
				_water_grid[cidx] = 1
			# Pond sand/stone rim
			elif gx >= -11 and gx <= -6 and gz >= 5 and gz <= 10:
				top_slice = 0
				kind = 4 if ((gx + gz) % 2 == 0) else 3
			# 2. Western Shelter Bluff behind sleeping camp
			elif gx <= -10:
				top_slice = 3 if (gz >= -9 and gz <= 5) else 2
				kind = 3 if (gx <= -12 or _hash2(gx, gz) > 0.55) else 0
			elif gx == -9 and gz >= -6 and gz <= 4:
				top_slice = 2
				kind = 3
			elif gx == -8 and (gz == -6 or gz == 4):
				top_slice = 1 # half-step accent
				kind = 3
			# 3. Terraced North-East Forest Ridge + step slabs
			elif gz <= -10 or (gx >= 11 and gz <= 2):
				top_slice = 3 if ((gx >= 11 and gz <= -10) or (gx <= -10 and gz <= -10)) else 2
				kind = 3 if (gx >= 12 or gz <= -12) else 0
			elif (gz >= -9 and gz <= -6 and gx >= -4 and gx <= 10) or (gx >= 8 and gx <= 10 and gz >= -5 and gz <= 2):
				top_slice = 2 # y = +1.0m terrace
				kind = 0
			elif (gz == -5 and gx >= -4 and gx <= 7) or (gx == 7 and gz >= -4 and gz <= 1):
				top_slice = 1 # y = +0.5m step slab walkway
				kind = 2 if (gx >= 1 and gx <= 3 and gz == -5) else 0
			# 4. South-East Berry Knoll (+0.5m gentle rise with step edge)
			elif gx >= 5 and gx <= 10 and gz >= 4 and gz <= 9:
				top_slice = 1
				kind = 0
			# 5. Outer rim rocky accents
			elif (gx == 13 or gz == 13) and _hash2(gx, gz) > 0.68:
				top_slice = 1
				kind = 3

			# Central Village Square Cobblestone around (0, 0) hearth
			if gx >= -2 and gx <= 2 and gz >= -2 and gz <= 2:
				top_slice = 0
				kind = 1
			# Gravel village lanes connecting Cottages (-5), Market (4,-2), Forge (4,2), and Stairs (z=-5)
			elif top_slice == 0 and kind == 0:
				var dist_fire := Vector2(float(gx) + 0.5, float(gz) + 0.5).length()
				if dist_fire < 3.5:
					kind = 2
				elif (gz >= -3 and gz <= -1 and gx >= -5 and gx <= 5) or (gz >= 1 and gz <= 3 and gx >= -5 and gx <= 5):
					kind = 2
				elif gx >= -1 and gx <= 1 and gz >= -4 and gz <= -2:
					kind = 2

			_top_y_grid[cidx] = float(top_slice) * SLICE_HEIGHT
			_surface_kind[cidx] = kind
			_top_slice_grid[cidx] = top_slice

			# Fill solid vertical slices from SLICE_MIN up to (top_slice - 1)
			# Note: top_slice = 0 means slices -6..-1 are solid (top face at y=0.0)
			var max_solid_sy := top_slice - 1
			var top_tile := Tile.GRASS_TOP
			for sy in range(SLICE_MIN, max_solid_sy + 1):
				var tile := _pick_voxel_tile(sy, max_solid_sy, kind)
				_voxels[_vox_idx(gx, sy, gz)] = tile + 1
				if sy == max_solid_sy:
					top_tile = tile
			_top_tile_grid[cidx] = top_tile


func _pick_voxel_tile(sy: int, max_sy: int, kind: int) -> int:
	if sy <= -5:
		return Tile.GREYSTONE
	if sy <= -3:
		return Tile.STONE
	if sy < max_sy - 1:
		return Tile.STONE if kind == 3 else Tile.DIRT

	match kind:
		1:
			return Tile.GRAVEL_STONE
		2:
			return Tile.GRAVEL_DIRT
		3:
			return Tile.ROCK_MOSS if sy == max_sy else Tile.STONE
		4:
			return Tile.SAND
		5:
			return Tile.GRAVEL_STONE if sy == max_sy else Tile.SAND
		_:
			return Tile.GRASS_TOP


func _side_tile_for_top(top_tile: int, is_top_slice: bool) -> int:
	if top_tile == Tile.GRASS_TOP:
		return Tile.DIRT_GRASS if is_top_slice else Tile.DIRT
	if top_tile == Tile.ROCK_MOSS:
		return Tile.STONE_GRASS if is_top_slice else Tile.STONE
	return top_tile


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
		# Composite semi-transparent overlay tiles (like rock_moss) onto solid stone so no black alpha holes appear
		var final_tile := src
		if int(tile_id) == Tile.ROCK_MOSS and stone_base != null:
			final_tile = stone_base.duplicate()
			final_tile.blend_rect(src, Rect2i(0, 0, TILE_PX, TILE_PX), Vector2i.ZERO)
		var col: int = int(tile_id) % ATLAS_COLS
		var row: int = int(tile_id) / ATLAS_COLS
		atlas.blit_rect(final_tile, Rect2i(0, 0, TILE_PX, TILE_PX), Vector2i(col * TILE_PX, row * TILE_PX))
	atlas.generate_mipmaps()
	return ImageTexture.create_from_image(atlas)


func _tile_uv_rect(tile_id: int, v_top_half: int) -> Rect2:
	# v_top_half: -1 = full tile, 0 = upper half (y..0.5), 1 = lower half (0.5..1.0)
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
	if v_top_half == 0:
		v1 = lerpf(v0, v1, 0.5)
	elif v_top_half == 1:
		v0 = lerpf(v0, v1, 0.5)
	return Rect2(u0, v0, u1 - u0, v1 - v0)


func _build_mesh_and_collider() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for sy in range(SLICE_MIN, SLICE_MAX + 1):
		var y0 := float(sy) * SLICE_HEIGHT
		var y1 := y0 + SLICE_HEIGHT
		for gz in range(GRID_MIN, GRID_MAX + 1):
			for gx in range(GRID_MIN, GRID_MAX + 1):
				var raw_val := _voxels[_vox_idx(gx, sy, gz)]
				if raw_val == 0:
					continue
				var tile := int(raw_val) - 1
				var x0 := float(gx)
				var x1 := x0 + 1.0
				var z0 := float(gz)
				var z1 := z0 + 1.0

				var is_top_slice := not _is_solid(gx, sy + 1, gz)
				var side_half := 0 if ((sy & 1) == 0 or is_top_slice) else 1
				# Keep top grassy trim ONLY on exposed top slice
				var side_tile := _side_tile_for_top(tile, is_top_slice)
				if tile == Tile.GRASS_TOP and not is_top_slice:
					side_tile = Tile.DIRT

				# Subtle deterministic per-column warmth/tint variation; alpha carries pure Voxel AO
				var jitter := 0.94 + _hash2(gx * 3 + sy, gz * 5) * 0.10
				var base_tint := Color(jitter, jitter, jitter, 1.0)
				if tile == Tile.GRASS_TOP:
					base_tint *= Color(0.76, 0.80, 0.68, 1.0)
				elif tile == Tile.GRAVEL_STONE:
					base_tint *= Color(0.84, 0.82, 0.80, 1.0)
				if sy <= -5:
					base_tint *= Color(0.72, 0.74, 0.80, 1.0)

				# +Y Top Face
				if is_top_slice:
					var ao00 := _vertex_ao_top(gx, sy + 1, gz, -1, -1)
					var ao10 := _vertex_ao_top(gx, sy + 1, gz, 1, -1)
					var ao11 := _vertex_ao_top(gx, sy + 1, gz, 1, 1)
					var ao01 := _vertex_ao_top(gx, sy + 1, gz, -1, 1)
					_emit_quad(
						st,
						Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1),
						Vector3.UP, _tile_uv_rect(tile, -1),
						Color(base_tint.r, base_tint.g, base_tint.b, ao00),
						Color(base_tint.r, base_tint.g, base_tint.b, ao10),
						Color(base_tint.r, base_tint.g, base_tint.b, ao11),
						Color(base_tint.r, base_tint.g, base_tint.b, ao01),
						ao00 + ao11 < ao10 + ao01
					)

				# -Y Bottom Face (only on bottom-most strata)
				if sy == SLICE_MIN:
					_emit_quad(
						st,
						Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0),
						Vector3.DOWN, _tile_uv_rect(Tile.GREYSTONE, -1),
						Color(base_tint.r, base_tint.g, base_tint.b, 0.65),
						Color(base_tint.r, base_tint.g, base_tint.b, 0.65),
						Color(base_tint.r, base_tint.g, base_tint.b, 0.65),
						Color(base_tint.r, base_tint.g, base_tint.b, 0.65),
						false
					)

				# +X East Face
				if not _is_solid(gx + 1, sy, gz):
					var ao_b0 := _vertex_ao_side_x(gx + 1, sy, gz, -1, -1)
					var ao_b1 := _vertex_ao_side_x(gx + 1, sy, gz, -1, 1)
					var ao_t1 := _vertex_ao_side_x(gx + 1, sy, gz, 1, 1)
					var ao_t0 := _vertex_ao_side_x(gx + 1, sy, gz, 1, -1)
					_emit_quad(
						st,
						Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1),
						Vector3.RIGHT, _tile_uv_rect(side_tile, side_half),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t1),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t0),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b0),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b1),
						ao_t1 + ao_b0 < ao_t0 + ao_b1
					)

				# -X West Face
				if not _is_solid(gx - 1, sy, gz):
					var ao_b0 := _vertex_ao_side_x(gx - 1, sy, gz, -1, -1)
					var ao_b1 := _vertex_ao_side_x(gx - 1, sy, gz, -1, 1)
					var ao_t1 := _vertex_ao_side_x(gx - 1, sy, gz, 1, 1)
					var ao_t0 := _vertex_ao_side_x(gx - 1, sy, gz, 1, -1)
					_emit_quad(
						st,
						Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3(x0, y0, z0),
						Vector3.LEFT, _tile_uv_rect(side_tile, side_half),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t0),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t1),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b1),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b0),
						ao_t0 + ao_b1 < ao_t1 + ao_b0
					)

				# +Z South Face
				if not _is_solid(gx, sy, gz + 1):
					var ao_b0 := _vertex_ao_side_z(gx, sy, gz + 1, -1, -1)
					var ao_b1 := _vertex_ao_side_z(gx, sy, gz + 1, 1, -1)
					var ao_t1 := _vertex_ao_side_z(gx, sy, gz + 1, 1, 1)
					var ao_t0 := _vertex_ao_side_z(gx, sy, gz + 1, -1, 1)
					_emit_quad(
						st,
						Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3(x0, y0, z1),
						Vector3.BACK, _tile_uv_rect(side_tile, side_half),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t0),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t1),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b1),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b0),
						ao_t0 + ao_b1 < ao_t1 + ao_b0
					)

				# -Z North Face
				if not _is_solid(gx, sy, gz - 1):
					var ao_b0 := _vertex_ao_side_z(gx, sy, gz - 1, -1, -1)
					var ao_b1 := _vertex_ao_side_z(gx, sy, gz - 1, 1, -1)
					var ao_t1 := _vertex_ao_side_z(gx, sy, gz - 1, 1, 1)
					var ao_t0 := _vertex_ao_side_z(gx, sy, gz - 1, -1, 1)
					_emit_quad(
						st,
						Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(x1, y0, z0),
						Vector3.FORWARD, _tile_uv_rect(side_tile, side_half),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t1),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_t0),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b0),
						Color(base_tint.r, base_tint.g, base_tint.b, ao_b1),
						ao_t1 + ao_b0 < ao_t0 + ao_b1
					)

	var mesh := st.commit()
	var arrays := mesh.surface_get_arrays(0)
	if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
		vertex_count = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "VoxelMesh"
	_mesh_instance.mesh = mesh

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_TERRAIN
	mat.set_shader_parameter("atlas_tex", _build_atlas_texture())
	terrain_material = mat
	_mesh_instance.material_override = mat
	add_child(_mesh_instance)

	_collider = CollisionShape3D.new()
	_collider.name = "VoxelCollider"
	_collider.shape = mesh.create_trimesh_shape()
	add_child(_collider)


func _build_water_surface() -> void:
	var water_mesh := MeshInstance3D.new()
	water_mesh.name = "PondWaterSurface"
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.0, 4.0)
	plane.subdivide_width = 4
	plane.subdivide_depth = 4
	water_mesh.mesh = plane
	water_mesh.position = Vector3(-8.0, -0.22, 8.0)

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_WATER
	mat.set_shader_parameter("water_tex", TEX_WATER)
	water_mesh.material_override = mat
	add_child(water_mesh)


func _ao_factor(s1: bool, s2: bool, corner: bool) -> float:
	if s1 and s2:
		return AO_CURVE[0]
	var occ := int(s1) + int(s2) + int(corner)
	return AO_CURVE[3 - occ]


func _vertex_ao_top(gx: int, sy_above: int, gz: int, dx: int, dz: int) -> float:
	return _ao_factor(
		_is_solid(gx + dx, sy_above, gz),
		_is_solid(gx, sy_above, gz + dz),
		_is_solid(gx + dx, sy_above, gz + dz)
	)


func _vertex_ao_side_x(nx: int, sy: int, gz: int, dy: int, dz: int) -> float:
	return _ao_factor(
		_is_solid(nx, sy + dy, gz),
		_is_solid(nx, sy, gz + dz),
		_is_solid(nx, sy + dy, gz + dz)
	)


func _vertex_ao_side_z(gx: int, sy: int, nz: int, dx: int, dy: int) -> float:
	return _ao_factor(
		_is_solid(gx + dx, sy, nz),
		_is_solid(gx, sy + dy, nz),
		_is_solid(gx + dx, sy + dy, nz)
	)


func _emit_quad(
	st: SurfaceTool,
	p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
	normal: Vector3, uv_rect: Rect2,
	c0: Color, c1: Color, c2: Color, c3: Color,
	flip_diag: bool
) -> void:
	var uv0 := uv_rect.position
	var uv1 := Vector2(uv_rect.end.x, uv_rect.position.y)
	var uv2 := uv_rect.end
	var uv3 := Vector2(uv_rect.position.x, uv_rect.end.y)

	var pts := [p0, p1, p2, p3]
	var uvs := [uv0, uv1, uv2, uv3]
	var cols := [c0, c1, c2, c3]
	var indices := [1, 2, 3, 1, 3, 0] if flip_diag else [0, 1, 2, 0, 2, 3]

	for idx in indices:
		st.set_normal(normal)
		st.set_uv(uvs[idx])
		st.set_color(cols[idx])
		st.add_vertex(pts[idx])


# --- Public Terrain Query API ---

func get_surface_y(world_x: float, world_z: float) -> float:
	var gx := clampi(floori(world_x), GRID_MIN, GRID_MAX)
	var gz := clampi(floori(world_z), GRID_MIN, GRID_MAX)
	return _top_y_grid[_col_idx(gx, gz)]


func is_water_at(world_x: float, world_z: float) -> bool:
	var gx := floori(world_x)
	var gz := floori(world_z)
	if not _in_bounds(gx, gz):
		return false
	return _water_grid[_col_idx(gx, gz)] != 0


func is_solid_slice(gx: int, sy: int, gz: int) -> bool:
	return _is_solid(gx, sy, gz)


func get_column_top_slice(gx: int, gz: int) -> int:
	if not _in_bounds(gx, gz):
		return 0
	return _top_slice_grid[_col_idx(gx, gz)]


func get_column_top_tile(gx: int, gz: int) -> int:
	if not _in_bounds(gx, gz):
		return Tile.GRASS_TOP
	return _top_tile_grid[_col_idx(gx, gz)]


func is_water_column(gx: int, gz: int) -> bool:
	if not _in_bounds(gx, gz):
		return false
	return _water_grid[_col_idx(gx, gz)] != 0


func _is_nav_walkable(gx: int, gz: int) -> bool:
	if gx < -12 or gx > 12 or gz < -12 or gz > 12:
		return false
	if _water_grid[_col_idx(gx, gz)] != 0:
		return false
	# Impassable central campfire, Market Stall, Smithy Forge, and 2 Cottage footprints
	if gx == 0 and gz == 0:
		return false
	if (gx == 4 or gx == 5) and (gz == -3 or gz == -2):
		return false
	if (gx == 4 or gx == 5) and (gz == 2 or gz == 3):
		return false
	if gx >= -7 and gx <= -5 and ((gz >= -4 and gz <= -1) or (gz >= 1 and gz <= 4)):
		return false
	return true


func _build_nav_graph() -> void:
	_astar.clear()
	for gz in range(-12, 13):
		for gx in range(-12, 13):
			if not _is_nav_walkable(gx, gz):
				continue
			var id := _col_idx(gx, gz)
			_astar.add_point(id, Vector2(float(gx) + 0.5, float(gz) + 0.5), 1.0)

	for gz in range(-12, 13):
		for gx in range(-12, 13):
			var id := _col_idx(gx, gz)
			if not _astar.has_point(id):
				continue
			var h_a := _top_y_grid[id]
			for dir in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nx: int = gx + dir.x
				var nz: int = gz + dir.y
				if not _is_nav_walkable(nx, nz):
					continue
				var nid := _col_idx(nx, nz)
				var h_b := _top_y_grid[nid]
				var dh := absf(h_b - h_a)
				if dh <= 1.05:
					_astar.connect_points(id, nid, true)

			# Diagonal links only when both orthogonal corners are walkable & gentle
			for diag in [Vector2i(1, 1), Vector2i(-1, 1)]:
				var nx: int = gx + diag.x
				var nz: int = gz + diag.y
				if not _is_nav_walkable(nx, nz):
					continue
				if not _is_nav_walkable(nx, gz) or not _is_nav_walkable(gx, nz):
					continue
				var nid := _col_idx(nx, nz)
				var h_b := _top_y_grid[nid]
				var h_o1 := _top_y_grid[_col_idx(nx, gz)]
				var h_o2 := _top_y_grid[_col_idx(gx, nz)]
				if absf(h_b - h_a) <= 0.55 and absf(h_o1 - h_a) <= 0.55 and absf(h_o2 - h_a) <= 0.55:
					_astar.connect_points(id, nid, true)


func find_path(from_world: Vector3, to_world: Vector3) -> PackedVector3Array:
	var result := PackedVector3Array()
	if _astar.get_point_count() == 0:
		return result
	var start_id := _astar.get_closest_point(Vector2(from_world.x, from_world.z))
	var end_id := _astar.get_closest_point(Vector2(to_world.x, to_world.z))
	if start_id == -1 or end_id == -1:
		return result
	var pts := _astar.get_point_path(start_id, end_id)
	for p in pts:
		var y := get_surface_y(p.x, p.y)
		result.append(Vector3(p.x, y, p.y))
	return result
