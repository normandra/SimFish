use std::collections::{HashMap, HashSet};

use glam::{IVec3, Vec3};

use crate::sim::world_config::WorldGenConfig;
use crate::voxel::block::BlockId;
use crate::voxel::chunk::{VoxelChunk, CHUNK_SIZE};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlanetArchetype {
    Temperate,
    Desert,
    Volcanic,
    Glacial,
}

#[derive(Clone, Copy, Debug)]
pub struct VoxelHit {
    pub coord: IVec3,
    pub normal: IVec3,
    pub block: BlockId,
    pub distance: f32,
}

pub struct PlanetVoxelVolume {
    pub archetype: PlanetArchetype,
    pub radius_voxels: f32,
    pub core_radius_voxels: f32,
    pub voxel_size: f32,
    pub water_radius_m: Option<f32>,
    pub chunks: HashMap<IVec3, VoxelChunk>,
    pub cave_voxel_count: usize,
    pub peak_radius_m: f32,
}

#[inline]
fn split_coord(coord: IVec3) -> (IVec3, usize, usize, usize) {
    let cs = CHUNK_SIZE as i32;
    let chunk = IVec3::new(
        coord.x.div_euclid(cs),
        coord.y.div_euclid(cs),
        coord.z.div_euclid(cs),
    );
    let lx = coord.x.rem_euclid(cs) as usize;
    let ly = coord.y.rem_euclid(cs) as usize;
    let lz = coord.z.rem_euclid(cs) as usize;
    (chunk, lx, ly, lz)
}

#[inline]
fn hash3(p: Vec3, seed_off: Vec3) -> f32 {
    let s = p + seed_off;
    let dot = s.x * 12.9898 + s.y * 78.233 + s.z * 37.719;
    let v = (dot.sin() * 43758.5453).fract();
    if v < 0.0 { v + 1.0 } else { v }
}

#[inline]
fn fbm_sphere(d: Vec3, seed_off: Vec3) -> f32 {
    let s = d + seed_off;
    let v1 = (s.x * 3.1 + s.z * 2.4).sin() * (s.y * 2.8 - s.x * 1.7).cos();
    let v2 = (s.y * 5.7 - s.z * 4.3).sin() * (s.x * 5.1 + s.y * 3.3).cos();
    let v3 = ((s.x + s.y) * 8.3 - s.z * 6.9).sin();
    ((v1 * 0.56 + v2 * 0.29 + v3 * 0.15) * 0.5 + 0.5).clamp(0.0, 1.0)
}

#[inline]
fn ridged_sphere(d: Vec3, seed_off: Vec3) -> f32 {
    let s = d * 1.25 + seed_off * 0.7;
    let n1 = 1.0 - ((s.x * 2.7 + s.z * 2.1).sin() * (s.y * 2.5 - s.x * 1.6).cos()).abs();
    let n2 = 1.0 - ((s.y * 5.1 - s.z * 4.2).sin() * (s.x * 4.8 + s.y * 3.1).cos()).abs();
    let n3 = 1.0 - ((s.x + s.y) * 7.6 + s.z * 6.1).sin().abs();
    (n1 * 0.55 + n2 * 0.30 + n3 * 0.15).clamp(0.0, 1.0)
}

impl PlanetVoxelVolume {
    pub fn generate(
        archetype: PlanetArchetype,
        base_radius_m: f32,
        base_voxel_size: f32,
        cfg: &WorldGenConfig,
        planet_salt: u64,
    ) -> Self {
        let voxel_size = (base_voxel_size * cfg.detail.voxel_scale()).clamp(0.16, 0.45);
        let h_scale = 0.50 / voxel_size;
        let radius_voxels = base_radius_m / voxel_size;
        let core_r = (radius_voxels * 0.76).max(4.0);

        let mixed = cfg.seed.wrapping_add(planet_salt.wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let sx = ((mixed & 0xFFFF) as f32 / 65535.0) * 18.0 - 9.0;
        let sy = (((mixed >> 16) & 0xFFFF) as f32 / 65535.0) * 18.0 - 9.0;
        let sz = (((mixed >> 32) & 0xFFFF) as f32 / 65535.0) * 18.0 - 9.0;
        let seed_off = Vec3::new(sx, sy, sz);

        let max_relief = match archetype {
            PlanetArchetype::Volcanic => 4.6 * h_scale,
            _ => 6.2 * h_scale,
        };
        let bound = (radius_voxels + max_relief + 4.0).ceil() as i32;

        let sea_thresh = match archetype {
            PlanetArchetype::Temperate => 0.24 + (cfg.wetness - 0.5) * 0.24,
            PlanetArchetype::Glacial => 0.30 + (cfg.wetness - 0.5) * 0.16,
            PlanetArchetype::Desert | PlanetArchetype::Volcanic => 0.0,
        };

        let water_radius_m = match archetype {
            PlanetArchetype::Temperate => Some((radius_voxels - 0.55 * h_scale) * voxel_size),
            PlanetArchetype::Glacial => Some((radius_voxels - 0.65 * h_scale) * voxel_size),
            PlanetArchetype::Desert | PlanetArchetype::Volcanic => None,
        };

        let mut volume = Self {
            archetype,
            radius_voxels,
            core_radius_voxels: core_r,
            voxel_size,
            water_radius_m,
            chunks: HashMap::new(),
            cave_voxel_count: 0,
            peak_radius_m: base_radius_m,
        };

        let outer_r = radius_voxels + max_relief + 1.0;
        let outer_r2 = outer_r * outer_r;
        let inner_skip = (core_r - 1.6).max(0.0);
        let inner_skip2 = inner_skip * inner_skip;
        let inv_h = 1.0 / h_scale;
        let mut max_surf_voxels = radius_voxels;

        let cs_i32 = CHUNK_SIZE as i32;
        let c_min = (-bound).div_euclid(cs_i32);
        let c_max = bound.div_euclid(cs_i32);

        for cz in c_min..=c_max {
            let bz0 = cz * cs_i32;
            let bz1 = bz0 + cs_i32 - 1;
            let near_z = 0.clamp(bz0, bz1) as f32;
            let far_z = bz0.abs().max(bz1.abs()) as f32;

            for cy in c_min..=c_max {
                let by0 = cy * cs_i32;
                let by1 = by0 + cs_i32 - 1;
                let near_y = 0.clamp(by0, by1) as f32;
                let far_y = by0.abs().max(by1.abs()) as f32;

                for cx in c_min..=c_max {
                    let bx0 = cx * cs_i32;
                    let bx1 = bx0 + cs_i32 - 1;
                    let near_x = 0.clamp(bx0, bx1) as f32;
                    if near_x * near_x + near_y * near_y + near_z * near_z > outer_r2 {
                        continue;
                    }
                    let far_x = bx0.abs().max(bx1.abs()) as f32;
                    if far_x * far_x + far_y * far_y + far_z * far_z < inner_skip2 {
                        continue;
                    }

                    let mut chunk = VoxelChunk::new();
                    for lz in 0..CHUNK_SIZE {
                        let z = bz0 + lz as i32;
                        if z < -bound || z > bound {
                            continue;
                        }
                        for ly in 0..CHUNK_SIZE {
                            let y = by0 + ly as i32;
                            if y < -bound || y > bound {
                                continue;
                            }
                            for lx in 0..CHUNK_SIZE {
                                let x = bx0 + lx as i32;
                                if x < -bound || x > bound {
                                    continue;
                                }
                                let v = Vec3::new(x as f32, y as f32, z as f32);
                                let r2 = v.length_squared();
                                if r2 > outer_r2 || r2 < inner_skip2 {
                                    continue;
                                }
                                let r = r2.sqrt();
                                let dir = if r > 0.001 { v / r } else { Vec3::Y };

                                let cont = fbm_sphere(dir, seed_off);
                                let ridge = ridged_sphere(dir, seed_off);
                                let ridge_sharp = ridge.powf(1.85);

                                let (surf_r, sea_floor) = match archetype {
                                    PlanetArchetype::Temperate => {
                                        if cont < sea_thresh {
                                            (
                                                radius_voxels
                                                    + (-2.6 + (cont / sea_thresh.max(0.05)) * 1.4)
                                                        * h_scale,
                                                true,
                                            )
                                        } else {
                                            let land_t = ((cont - sea_thresh)
                                                / (1.0 - sea_thresh).max(0.15))
                                            .clamp(0.0, 1.0);
                                            let mtn = land_t * 2.4
                                                + ridge_sharp * 4.4
                                                + (ridge_sharp * land_t) * 1.8;
                                            let pole_ridge = if dir.y > 0.35 && dir.z < -0.15 {
                                                (1.0 - (dir.x - 0.18).abs()).max(0.0) * 2.2
                                            } else {
                                                0.0
                                            };
                                            (
                                                radius_voxels
                                                    + ((mtn + pole_ridge - 0.5) * h_scale)
                                                        .clamp(0.0, max_relief),
                                                false,
                                            )
                                        }
                                    }
                                    PlanetArchetype::Desert => {
                                        let mesa_raw = cont * 0.65 + ridge_sharp * 0.55;
                                        let terraced = (mesa_raw * 6.0).floor() / 6.0;
                                        let h = ((terraced * 5.2 - 1.4) * h_scale)
                                            .clamp(-1.8 * h_scale, max_relief);
                                        (radius_voxels + h, false)
                                    }
                                    PlanetArchetype::Volcanic => {
                                        let cp = dir * 3.4 + seed_off * 0.4;
                                        let crater = (Vec3::new(cp.x.sin(), cp.y.sin(), cp.z.sin())
                                            .length()
                                            * 0.5)
                                            .clamp(0.0, 1.0);
                                        let cald = if crater < 0.35 {
                                            -2.2 * h_scale
                                        } else {
                                            ridge_sharp * 4.4 * h_scale
                                        };
                                        (radius_voxels + cald, false)
                                    }
                                    PlanetArchetype::Glacial => {
                                        if cont < sea_thresh {
                                            (radius_voxels - 2.2 * h_scale, true)
                                        } else {
                                            let spire = ridge_sharp.powf(1.4) * 6.0 * h_scale;
                                            (radius_voxels + spire - 0.3 * h_scale, false)
                                        }
                                    }
                                };

                                if surf_r > max_surf_voxels {
                                    max_surf_voxels = surf_r;
                                }
                                if r > surf_r {
                                    continue;
                                }

                                if r <= core_r {
                                    chunk.set(lx, ly, lz, BlockId::Bedrock);
                                    continue;
                                }

                                let depth = surf_r - r;

                                // Subterranean caves scaled gracefully with physical meters
                                let roof_guard = if surf_r > radius_voxels + 2.2 * h_scale {
                                    1.35 * h_scale
                                } else {
                                    2.35 * h_scale
                                };
                                if depth >= roof_guard && r >= core_r + 1.4 {
                                    let vs = v * inv_h;
                                    let c_a = (vs.x * 0.24 + vs.z * 0.19 + seed_off.x).sin()
                                        + (vs.y * 0.23 - vs.x * 0.17 + seed_off.y).cos();
                                    let c_b = (vs.y * 0.27 - vs.z * 0.21 + seed_off.z).sin()
                                        + (vs.z * 0.22 + vs.x * 0.18).cos();
                                    let tube = (c_a * c_a + c_b * c_b).sqrt();
                                    if tube < 0.62 {
                                        volume.cave_voxel_count += 1;
                                        continue;
                                    }
                                }

                                // Material strata by archetype and physical depth
                                let ore_h = hash3(v * (0.55 * inv_h), seed_off);
                                let block = match archetype {
                                    PlanetArchetype::Temperate => {
                                        if sea_floor {
                                            if depth < 1.2 * h_scale {
                                                BlockId::Sand
                                            } else {
                                                BlockId::Stone
                                            }
                                        } else if surf_r >= radius_voxels + 4.0 * h_scale
                                            && depth < 1.4 * h_scale
                                        {
                                            BlockId::Snow
                                        } else if surf_r >= radius_voxels + 2.6 * h_scale
                                            && depth < 1.3 * h_scale
                                        {
                                            BlockId::Stone
                                        } else if depth < 1.05 * h_scale {
                                            if surf_r <= radius_voxels + 0.35 * h_scale {
                                                BlockId::Sand
                                            } else {
                                                BlockId::Grass
                                            }
                                        } else if depth < 2.2 * h_scale {
                                            BlockId::Dirt
                                        } else if r < core_r + 3.2 * h_scale && ore_h > 0.90 {
                                            BlockId::Crystal
                                        } else if ore_h > 0.87 {
                                            BlockId::OreIron
                                        } else if ore_h > 0.77 {
                                            BlockId::OreCopper
                                        } else if depth > 4.0 * h_scale {
                                            BlockId::CaveStone
                                        } else {
                                            BlockId::Stone
                                        }
                                    }
                                    PlanetArchetype::Desert => {
                                        if depth < 1.4 * h_scale {
                                            if cont < 0.35 {
                                                BlockId::Sand
                                            } else {
                                                BlockId::RedSandstone
                                            }
                                        } else if depth < 3.4 * h_scale {
                                            BlockId::RedSandstone
                                        } else if ore_h > 0.88 {
                                            BlockId::OreCopper
                                        } else {
                                            BlockId::Stone
                                        }
                                    }
                                    PlanetArchetype::Volcanic => {
                                        if depth < 1.1 * h_scale
                                            && surf_r < radius_voxels - 0.8 * h_scale
                                        {
                                            BlockId::Magma
                                        } else if r < core_r + 3.0 * h_scale && ore_h > 0.82 {
                                            BlockId::Magma
                                        } else if ore_h > 0.88 {
                                            BlockId::OreIron
                                        } else {
                                            BlockId::Basalt
                                        }
                                    }
                                    PlanetArchetype::Glacial => {
                                        if sea_floor {
                                            BlockId::Ice
                                        } else if depth < 1.3 * h_scale {
                                            if surf_r > radius_voxels + 2.8 * h_scale {
                                                BlockId::Ice
                                            } else {
                                                BlockId::Snow
                                            }
                                        } else if depth < 3.0 * h_scale {
                                            BlockId::Ice
                                        } else if ore_h > 0.89 {
                                            BlockId::Crystal
                                        } else {
                                            BlockId::CaveStone
                                        }
                                    }
                                };

                                chunk.set(lx, ly, lz, block);
                            }
                        }
                    }
                    if chunk.solid_count > 0 {
                        volume.chunks.insert(IVec3::new(cx, cy, cz), chunk);
                    }
                }
            }
        }

        volume.peak_radius_m = max_surf_voxels * voxel_size;
        volume
    }

    #[inline]
    pub fn get_block(&self, coord: IVec3) -> BlockId {
        if (coord.as_vec3().length_squared()) <= self.core_radius_voxels * self.core_radius_voxels {
            return BlockId::Bedrock;
        }
        let (chunk_c, lx, ly, lz) = split_coord(coord);
        self.chunks
            .get(&chunk_c)
            .map_or(BlockId::Air, |c| c.get(lx, ly, lz))
    }

    pub fn set_block_raw(&mut self, coord: IVec3, block: BlockId) -> BlockId {
        let (chunk_c, lx, ly, lz) = split_coord(coord);
        if block == BlockId::Air && !self.chunks.contains_key(&chunk_c) {
            return BlockId::Air;
        }
        let chunk = self.chunks.entry(chunk_c).or_insert_with(VoxelChunk::new);
        chunk.set(lx, ly, lz, block)
    }

    /// Marks the target chunk AND any boundary-adjacent chunks dirty for instant neighbor AO/face updates.
    pub fn set_block(&mut self, coord: IVec3, block: BlockId) -> (BlockId, Vec<IVec3>) {
        let prev = self.set_block_raw(coord, block);
        if prev == block {
            return (prev, Vec::new());
        }
        let mut dirty_set: HashSet<IVec3> = HashSet::new();
        let (cc, lx, ly, lz) = split_coord(coord);
        dirty_set.insert(cc);
        let cs = CHUNK_SIZE - 1;
        for (dc, cond) in [
            (IVec3::new(-1, 0, 0), lx == 0),
            (IVec3::new(1, 0, 0), lx == cs),
            (IVec3::new(0, -1, 0), ly == 0),
            (IVec3::new(0, 1, 0), ly == cs),
            (IVec3::new(0, 0, -1), lz == 0),
            (IVec3::new(0, 0, 1), lz == cs),
        ] {
            if cond {
                let nc = cc + dc;
                if let Some(ch) = self.chunks.get_mut(&nc) {
                    ch.dirty = true;
                    dirty_set.insert(nc);
                }
            }
        }
        (prev, dirty_set.into_iter().collect())
    }

    pub fn dig_voxel(&mut self, coord: IVec3) -> Result<(BlockId, Vec<IVec3>), &'static str> {
        let cur = self.get_block(coord);
        if cur == BlockId::Air {
            return Err("air");
        }
        if !cur.is_breakable() {
            return Err("bedrock");
        }
        let (prev, dirty) = self.set_block(coord, BlockId::Air);
        Ok((prev, dirty))
    }

    pub fn place_voxel(&mut self, coord: IVec3, block: BlockId) -> Result<Vec<IVec3>, &'static str> {
        if !block.is_solid() || block == BlockId::Bedrock {
            return Err("invalid");
        }
        if self.get_block(coord).is_solid() {
            return Err("occupied");
        }
        let (_, dirty) = self.set_block(coord, block);
        Ok(dirty)
    }

    /// Surface height in local meters along unit radial direction `local_dir`.
    pub fn surface_radius_at_dir(&self, local_dir: Vec3) -> f32 {
        let d = local_dir.normalize_or_zero();
        let r_start = ((self.peak_radius_m / self.voxel_size).ceil() as i32 + 2).max(12);
        for ri in (1..=r_start).rev() {
            let c = (d * (ri as f32)).round().as_ivec3();
            if self.get_block(c).is_solid() {
                return (ri as f32 + 0.5) * self.voxel_size;
            }
        }
        self.radius_voxels * 0.5 * self.voxel_size
    }

    /// Terrain ground height in local meters along `local_dir` (ignoring tree trunks/leaves).
    pub fn ground_radius_at_dir(&self, local_dir: Vec3) -> f32 {
        let d = local_dir.normalize_or_zero();
        if d.length_squared() < 1e-4 {
            return self.radius_voxels * self.voxel_size;
        }
        let r_start = ((self.peak_radius_m / self.voxel_size).ceil() as i32 + 2).max(12);
        for ri in (1..=r_start).rev() {
            let c = (d * (ri as f32)).round().as_ivec3();
            let b = self.get_block(c);
            if b.is_solid() && b != BlockId::Wood && b != BlockId::Leaves {
                return (ri as f32 + 0.5) * self.voxel_size;
            }
        }
        self.radius_voxels * 0.5 * self.voxel_size
    }

    pub fn is_submerged_at_dir(&self, local_dir: Vec3) -> bool {
        if let Some(wr) = self.water_radius_m {
            self.ground_radius_at_dir(local_dir) < wr + self.voxel_size * 0.15
        } else {
            false
        }
    }

    /// Finds the nearest solid surface coordinate above or below ocean that is dry walkable land.
    pub fn find_dry_land_dir(&self, preferred: Vec3) -> Vec3 {
        let base = preferred.normalize_or_zero();
        let seed_dir = if base.length_squared() > 0.1 { base } else { Vec3::new(0.4, 0.7, 0.5).normalize() };
        if !self.is_submerged_at_dir(seed_dir) {
            return seed_dir;
        }
        let up_ref = if seed_dir.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        let t1 = seed_dir.cross(up_ref).normalize();
        let t2 = seed_dir.cross(t1).normalize();
        for ring in 1..=16 {
            let ang_step = ring as f32 * 0.18;
            for k in 0..12 {
                let th = (k as f32 / 12.0) * std::f32::consts::TAU;
                let cand = (seed_dir + (t1 * th.cos() + t2 * th.sin()) * ang_step).normalize();
                if !self.is_submerged_at_dir(cand) {
                    return cand;
                }
            }
        }
        seed_dir
    }

    /// Searches a tangent patch around `local_pos` for the closest matching solid voxel.
    pub fn find_nearest_surface_block(
        &self,
        local_pos: Vec3,
        targets: &[BlockId],
        max_steps: i32,
    ) -> Option<(IVec3, BlockId, Vec3)> {
        let dir = local_pos.normalize_or_zero();
        if dir.length_squared() < 1e-4 {
            return None;
        }
        let ref_v = if dir.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        let t1 = dir.cross(ref_v).normalize();
        let t2 = dir.cross(t1).normalize();
        let r_ground = self.ground_radius_at_dir(dir);
        let mut best: Option<(f32, IVec3, BlockId, Vec3)> = None;

        for dt1 in -max_steps..=max_steps {
            for dt2 in -max_steps..=max_steps {
                let sample_p = dir * r_ground
                    + t1 * (dt1 as f32 * self.voxel_size)
                    + t2 * (dt2 as f32 * self.voxel_size);
                let s_dir = sample_p.normalize_or_zero();
                let top_r = self.surface_radius_at_dir(s_dir);
                for dr in -2..=3 {
                    let probe = s_dir * (top_r + dr as f32 * self.voxel_size);
                    let c = (probe / self.voxel_size).round().as_ivec3();
                    let blk = self.get_block(c);
                    if targets.contains(&blk) {
                        let wpos = c.as_vec3() * self.voxel_size;
                        let dist2 = wpos.distance_squared(local_pos);
                        if best.as_ref().map_or(true, |(bd, ..)| dist2 < *bd) {
                            best = Some((dist2, c, blk, wpos));
                        }
                    }
                }
            }
        }
        best.map(|(_, c, b, p)| (c, b, p))
    }

    /// Exact Amanatides & Woo 3D DDA traversal in local planet coordinates.
    pub fn raycast_voxel(
        &self,
        local_origin_m: Vec3,
        local_dir_m: Vec3,
        max_dist_m: f32,
    ) -> Option<VoxelHit> {
        let dir = local_dir_m.normalize_or_zero();
        if dir.length_squared() < 0.001 {
            return None;
        }

        // Start slightly after analytical sphere entry if origin is far out in space
        let bound_r = self.peak_radius_m + self.voxel_size * 4.0;
        let mut t_start = 0.0_f32;
        if local_origin_m.length_squared() > bound_r * bound_r {
            let b = local_origin_m.dot(dir);
            let c = local_origin_m.length_squared() - bound_r * bound_r;
            let disc = b * b - c;
            if disc < 0.0 {
                return None;
            }
            let entry = -b - disc.sqrt();
            if entry > max_dist_m {
                return None;
            }
            t_start = entry.max(0.0);
        }

        let inv_vs = 1.0 / self.voxel_size;
        let ray_start_v = (local_origin_m + dir * t_start) * inv_vs + Vec3::splat(0.5);
        let mut voxel = IVec3::new(
            ray_start_v.x.floor() as i32,
            ray_start_v.y.floor() as i32,
            ray_start_v.z.floor() as i32,
        );

        let step = IVec3::new(
            if dir.x >= 0.0 { 1 } else { -1 },
            if dir.y >= 0.0 { 1 } else { -1 },
            if dir.z >= 0.0 { 1 } else { -1 },
        );

        let t_delta = Vec3::new(
            if dir.x.abs() > 1e-6 { self.voxel_size / dir.x.abs() } else { 1e9 },
            if dir.y.abs() > 1e-6 { self.voxel_size / dir.y.abs() } else { 1e9 },
            if dir.z.abs() > 1e-6 { self.voxel_size / dir.z.abs() } else { 1e9 },
        );

        let next_bound = Vec3::new(
            (voxel.x + if step.x > 0 { 1 } else { 0 }) as f32,
            (voxel.y + if step.y > 0 { 1 } else { 0 }) as f32,
            (voxel.z + if step.z > 0 { 1 } else { 0 }) as f32,
        );
        let mut t_max = Vec3::new(
            if dir.x.abs() > 1e-6 { (next_bound.x - ray_start_v.x) / dir.x * self.voxel_size } else { 1e9 },
            if dir.y.abs() > 1e-6 { (next_bound.y - ray_start_v.y) / dir.y * self.voxel_size } else { 1e9 },
            if dir.z.abs() > 1e-6 { (next_bound.z - ray_start_v.z) / dir.z * self.voxel_size } else { 1e9 },
        );

        let mut last_normal = -IVec3::new(step.x, 0, 0);
        let mut t_cur = 0.0_f32;
        let max_local = max_dist_m - t_start;

        for _ in 0..760 {
            let b = self.get_block(voxel);
            if b.is_solid() {
                return Some(VoxelHit {
                    coord: voxel,
                    normal: last_normal,
                    block: b,
                    distance: t_start + t_cur,
                });
            }
            if t_cur > max_local {
                break;
            }
            // Exit early once leaving back side of planet
            if (voxel.as_vec3() * self.voxel_size).dot(dir) > 0.0
                && voxel.as_vec3().length() * self.voxel_size > bound_r + 1.0
            {
                break;
            }

            if t_max.x < t_max.y {
                if t_max.x < t_max.z {
                    t_cur = t_max.x;
                    t_max.x += t_delta.x;
                    voxel.x += step.x;
                    last_normal = IVec3::new(-step.x, 0, 0);
                } else {
                    t_cur = t_max.z;
                    t_max.z += t_delta.z;
                    voxel.z += step.z;
                    last_normal = IVec3::new(0, 0, -step.z);
                }
            } else if t_max.y < t_max.z {
                t_cur = t_max.y;
                t_max.y += t_delta.y;
                voxel.y += step.y;
                last_normal = IVec3::new(0, -step.y, 0);
            } else {
                t_cur = t_max.z;
                t_max.z += t_delta.z;
                voxel.z += step.z;
                last_normal = IVec3::new(0, 0, -step.z);
            }
        }
        None
    }
}
