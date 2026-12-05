class_name VoxelGiVolume
extends RefCounted
## WebGL2-safe 3D Voxel Global Illumination solver packing sky visibility, color bounce, and fire/lantern radiance into 2D slice strips.

const GX_MIN: int = -14
const GX_MAX: int = 13
const GZ_MIN: int = -14
const GZ_MAX: int = 13
const SY_MIN: int = -6 # y = -3.0m
const SY_MAX: int = 7  # y = +3.5m (slice top +4.0m)

const SX: int = 28
const SY: int = 14
const SZ: int = 28

var bounce_sky_tex: ImageTexture
var local_light_tex: ImageTexture


func bake(
	terrain: VoxelTerrain,
	campfire_pos: Vector3,
	lantern_positions: Array[Vector3],
	tree_positions: Array[Vector3]
) -> void:
	var total := SX * SY * SZ
	var solid := PackedByteArray()
	solid.resize(total)

	var sky_vis := PackedFloat32Array()
	var sky_next := PackedFloat32Array()
	sky_vis.resize(total)
	sky_next.resize(total)

	var br := PackedFloat32Array()
	var bg := PackedFloat32Array()
	var bb := PackedFloat32Array()
	var br_next := PackedFloat32Array()
	var bg_next := PackedFloat32Array()
	var bb_next := PackedFloat32Array()
	for arr in [br, bg, bb, br_next, bg_next, bb_next]:
		arr.resize(total)

	var fire_rad := PackedFloat32Array()
	var fire_next := PackedFloat32Array()
	var lant_rad := PackedFloat32Array()
	var lant_next := PackedFloat32Array()
	fire_rad.resize(total)
	fire_next.resize(total)
	lant_rad.resize(total)
	lant_next.resize(total)

	# 1. Populate solid occupancy
	for sy in range(SY_MIN, SY_MAX + 1):
		for gz in range(GZ_MIN, GZ_MAX + 1):
			for gx in range(GX_MIN, GX_MAX + 1):
				var idx := _idx(gx, sy, gz)
				solid[idx] = 1 if terrain.is_solid_slice(gx, sy, gz) else 0

	# 2. Seed sky visibility (from top downward) & sunlit ground bounce color
	for gz in range(GZ_MIN, GZ_MAX + 1):
		for gx in range(GX_MIN, GX_MAX + 1):
			var top_sy := terrain.get_column_top_slice(gx, gz)
			var tile := terrain.get_column_top_tile(gx, gz)
			var is_water := terrain.is_water_column(gx, gz)
			var bounce_col := _bounce_color_for_tile(tile, is_water)

			# Soft canopy shadow attenuation under trees
			var canopy_atten := 1.0
			var col_center := Vector2(float(gx) + 0.5, float(gz) + 0.5)
			for tp in tree_positions:
				var d := col_center.distance_to(Vector2(tp.x, tp.z))
				if d < 1.85:
					canopy_atten = minf(canopy_atten, lerpf(0.46, 0.92, d / 1.85))

			for sy in range(SY_MIN, SY_MAX + 1):
				var idx := _idx(gx, sy, gz)
				if solid[idx] != 0:
					continue
				if sy >= top_sy:
					sky_vis[idx] = canopy_atten
				# Seed warm sunlit ground color bounce in the 2 slices directly above sunlit ground
				if sy == top_sy or sy == top_sy + 1:
					var falloff := 1.0 if sy == top_sy else 0.52
					br[idx] = bounce_col.r * falloff * canopy_atten
					bg[idx] = bounce_col.g * falloff * canopy_atten
					bb[idx] = bounce_col.b * falloff * canopy_atten

	# 3. Propagate multi-bounce sky visibility (6 passes) & ground color bleed (5 passes)
	for _pass_i in 6:
		_diffuse_step(solid, sky_vis, sky_next, 0.88, true)
		var tmp := sky_vis
		sky_vis = sky_next
		sky_next = tmp

	for _pass_j in 5:
		_diffuse_step(solid, br, br_next, 0.72, false)
		_diffuse_step(solid, bg, bg_next, 0.72, false)
		_diffuse_step(solid, bb, bb_next, 0.72, false)
		var tr := br; br = br_next; br_next = tr
		var tg := bg; bg = bg_next; bg_next = tg
		var tb := bb; bb = bb_next; bb_next = tb

	# 4. Seed & propagate campfire + lantern bounce radiance through air voxels
	_seed_point_source(solid, fire_rad, campfire_pos + Vector3(0.0, 0.65, 0.0), 1.0)
	for _pass_f in 12:
		_diffuse_step(solid, fire_rad, fire_next, 0.84, false)
		var tf := fire_rad; fire_rad = fire_next; fire_next = tf

	for lp in lantern_positions:
		_seed_point_source(solid, lant_rad, lp + Vector3(0.0, 1.35, 0.0), 1.0)
	for _pass_l in 7:
		_diffuse_step(solid, lant_rad, lant_next, 0.78, false)
		var tl := lant_rad; lant_rad = lant_next; lant_next = tl

	# 5. Pack into two 392x28 (14 horizontal slices of 28x28) RGBA8 ImageTextures
	var img_bounce := Image.create(SX * SY, SZ, false, Image.FORMAT_RGBA8)
	var img_local := Image.create(SX * SY, SZ, false, Image.FORMAT_RGBA8)

	for sy in range(SY_MIN, SY_MAX + 1):
		var s_slice := sy - SY_MIN
		var x_off := s_slice * SX
		for gz in range(GZ_MIN, GZ_MAX + 1):
			var pz := gz - GZ_MIN
			for gx in range(GX_MIN, GX_MAX + 1):
				var px := gx - GX_MIN
				var idx := _idx(gx, sy, gz)
				var s_val := clampf(sky_vis[idx], 0.0, 1.0)
				var r_val := clampf(br[idx], 0.0, 1.0)
				var g_val := clampf(bg[idx], 0.0, 1.0)
				var b_val := clampf(bb[idx], 0.0, 1.0)
				if solid[idx] != 0:
					# Sample best adjacent air neighbor so solid surface shaders read smooth GI
					var adj := _sample_best_air(solid, sky_vis, br, bg, bb, fire_rad, lant_rad, gx, sy, gz)
					s_val = adj[0]
					r_val = adj[1]
					g_val = adj[2]
					b_val = adj[3]
					img_local.set_pixel(x_off + px, pz, Color(adj[4], adj[5], 0.0, 1.0))
				else:
					img_local.set_pixel(x_off + px, pz, Color(clampf(fire_rad[idx], 0.0, 1.0), clampf(lant_rad[idx], 0.0, 1.0), 0.0, 1.0))
				img_bounce.set_pixel(x_off + px, pz, Color(r_val, g_val, b_val, s_val))

	bounce_sky_tex = ImageTexture.create_from_image(img_bounce)
	local_light_tex = ImageTexture.create_from_image(img_local)


func _idx(gx: int, sy: int, gz: int) -> int:
	return (gx - GX_MIN) + ((gz - GZ_MIN) + (sy - SY_MIN) * SZ) * SX


func _in_grid(gx: int, sy: int, gz: int) -> bool:
	return gx >= GX_MIN and gx <= GX_MAX and gz >= GZ_MIN and gz <= GZ_MAX and sy >= SY_MIN and sy <= SY_MAX


func _seed_point_source(solid: PackedByteArray, field: PackedFloat32Array, pos: Vector3, strength: float) -> void:
	var gx := clampi(floori(pos.x), GX_MIN, GX_MAX)
	var gz := clampi(floori(pos.z), GZ_MIN, GZ_MAX)
	var sy := clampi(roundi(pos.y * 2.0), SY_MIN, SY_MAX)
	for dy in range(-1, 2):
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var nx := gx + dx
				var ny := sy + dy
				var nz := gz + dz
				if _in_grid(nx, ny, nz):
					var idx := _idx(nx, ny, nz)
					if solid[idx] == 0:
						var falloff := 1.0 / (1.0 + float(dx * dx + dy * dy + dz * dz) * 0.45)
						field[idx] = maxf(field[idx], strength * falloff)


func _diffuse_step(solid: PackedByteArray, src: PackedFloat32Array, dst: PackedFloat32Array, decay: float, sky_border_open: bool) -> void:
	for sy in range(SY_MIN, SY_MAX + 1):
		for gz in range(GZ_MIN, GZ_MAX + 1):
			for gx in range(GX_MIN, GX_MAX + 1):
				var idx := _idx(gx, sy, gz)
				if solid[idx] != 0:
					dst[idx] = 0.0
					continue
				var best := src[idx]
				var sum := 0.0
				var count := 0.0
				for n in [
					Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
					Vector3i(0, 1, 0), Vector3i(0, -1, 0),
					Vector3i(0, 0, 1), Vector3i(0, 0, -1),
				]:
					var nx: int = gx + n.x
					var ny: int = sy + n.y
					var nz: int = gz + n.z
					if not _in_grid(nx, ny, nz):
						if sky_border_open and ny >= 0:
							sum += 1.0
							count += 1.0
						continue
					var nidx := _idx(nx, ny, nz)
					if solid[nidx] == 0:
						sum += src[nidx]
						count += 1.0
				var avg := (sum / count) * decay if count > 0.0 else 0.0
				dst[idx] = maxf(best, avg)


func _sample_best_air(
	solid: PackedByteArray,
	sky_vis: PackedFloat32Array,
	br: PackedFloat32Array, bg: PackedFloat32Array, bb: PackedFloat32Array,
	fire_rad: PackedFloat32Array, lant_rad: PackedFloat32Array,
	gx: int, sy: int, gz: int
) -> Array[float]:
	var s_sum := 0.0
	var r_sum := 0.0
	var g_sum := 0.0
	var b_sum := 0.0
	var f_sum := 0.0
	var l_sum := 0.0
	var cnt := 0.0
	for n in [
		Vector3i(0, 1, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, -1, 0),
	]:
		var nx: int = gx + n.x
		var ny: int = sy + n.y
		var nz: int = gz + n.z
		if not _in_grid(nx, ny, nz):
			if ny >= 0:
				s_sum += 0.9
				cnt += 1.0
			continue
		var nidx := _idx(nx, ny, nz)
		if solid[nidx] == 0:
			s_sum += sky_vis[nidx]
			r_sum += br[nidx]
			g_sum += bg[nidx]
			b_sum += bb[nidx]
			f_sum += fire_rad[nidx]
			l_sum += lant_rad[nidx]
			cnt += 1.0
	if cnt <= 0.0:
		return [0.25, 0.0, 0.0, 0.0, 0.0, 0.0]
	return [
		clampf(s_sum / cnt, 0.0, 1.0),
		clampf(r_sum / cnt, 0.0, 1.0),
		clampf(g_sum / cnt, 0.0, 1.0),
		clampf(b_sum / cnt, 0.0, 1.0),
		clampf(f_sum / cnt, 0.0, 1.0),
		clampf(l_sum / cnt, 0.0, 1.0),
	]


func _bounce_color_for_tile(tile: int, is_water: bool) -> Color:
	if is_water:
		return Color(0.24, 0.62, 0.82)
	match tile:
		VoxelTerrain.Tile.GRASS_TOP:
			return Color(0.36, 0.64, 0.28)
		VoxelTerrain.Tile.GRAVEL_DIRT, VoxelTerrain.Tile.DIRT:
			return Color(0.62, 0.45, 0.28)
		VoxelTerrain.Tile.SAND:
			return Color(0.76, 0.68, 0.48)
		VoxelTerrain.Tile.GRAVEL_STONE, VoxelTerrain.Tile.STONE, VoxelTerrain.Tile.ROCK_MOSS:
			return Color(0.46, 0.48, 0.50)
		_:
			return Color(0.38, 0.55, 0.30)
