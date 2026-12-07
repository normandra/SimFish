use bytemuck::{Pod, Zeroable};
use glam::{IVec3, Vec3};

use crate::voxel::block::BlockId;
use crate::voxel::chunk::{CHUNK_SIZE, MACRO_CHUNK_SPAN, MACRO_STRIDE};
use crate::voxel::volume::PlanetVoxelVolume;

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct VoxelVertex {
    pub pos: [f32; 3],
    pub normal: [f32; 3],
    pub color_ao: [f32; 4],
    pub uv_emissive: [f32; 4],
}

struct FaceSpec {
    normal: IVec3,
    u_axis: IVec3,
    v_axis: IVec3,
    shade: f32,
}

// Each face satisfies (u_axis x v_axis) == normal for guaranteed CCW outward triangles.
const FACES: [FaceSpec; 6] = [
    FaceSpec {
        normal: IVec3::new(1, 0, 0),
        u_axis: IVec3::new(0, 0, -1),
        v_axis: IVec3::new(0, 1, 0),
        shade: 0.94,
    },
    FaceSpec {
        normal: IVec3::new(-1, 0, 0),
        u_axis: IVec3::new(0, 0, 1),
        v_axis: IVec3::new(0, 1, 0),
        shade: 0.88,
    },
    FaceSpec {
        normal: IVec3::new(0, 1, 0),
        u_axis: IVec3::new(1, 0, 0),
        v_axis: IVec3::new(0, 0, -1),
        shade: 1.0,
    },
    FaceSpec {
        normal: IVec3::new(0, -1, 0),
        u_axis: IVec3::new(1, 0, 0),
        v_axis: IVec3::new(0, 0, 1),
        shade: 0.80,
    },
    FaceSpec {
        normal: IVec3::new(0, 0, 1),
        u_axis: IVec3::new(1, 0, 0),
        v_axis: IVec3::new(0, 1, 0),
        shade: 0.96,
    },
    FaceSpec {
        normal: IVec3::new(0, 0, -1),
        u_axis: IVec3::new(-1, 0, 0),
        v_axis: IVec3::new(0, 1, 0),
        shade: 0.90,
    },
];

#[inline]
fn ao_value(side1: bool, side2: bool, corner: bool) -> f32 {
    let level = if side1 && side2 {
        0
    } else {
        3 - (side1 as u8 + side2 as u8 + corner as u8)
    };
    match level {
        0 => 0.44,
        1 => 0.63,
        2 => 0.82,
        _ => 1.0,
    }
}

#[inline]
fn voxel_hash(p: IVec3) -> f32 {
    let n = (p.x.wrapping_mul(374761393))
        .wrapping_add(p.y.wrapping_mul(668265263))
        .wrapping_add(p.z.wrapping_mul(2147483647));
    let m = (n ^ (n >> 13)).wrapping_mul(1274126177);
    let u = (m ^ (m >> 16)) as u32;
    (u & 0xFF) as f32 / 255.0
}

pub fn mesh_chunk(
    volume: &PlanetVoxelVolume,
    chunk_coord: IVec3,
) -> (Vec<VoxelVertex>, Vec<u32>) {
    let mut vertices = Vec::with_capacity(2048);
    let mut indices = Vec::with_capacity(3072);

    let Some(chunk) = volume.chunks.get(&chunk_coord) else {
        return (vertices, indices);
    };
    if chunk.solid_count == 0 {
        return (vertices, indices);
    }

    let base_g = chunk_coord * CHUNK_SIZE as i32;
    let vs = volume.voxel_size;
    let sample_block = |g: IVec3| -> BlockId {
        let dx = g.x - base_g.x;
        let dy = g.y - base_g.y;
        let dz = g.z - base_g.z;
        if (0..CHUNK_SIZE as i32).contains(&dx)
            && (0..CHUNK_SIZE as i32).contains(&dy)
            && (0..CHUNK_SIZE as i32).contains(&dz)
        {
            chunk.get(dx as usize, dy as usize, dz as usize)
        } else {
            volume.get_block(g)
        }
    };

    for lz in 0..CHUNK_SIZE {
        for ly in 0..CHUNK_SIZE {
            for lx in 0..CHUNK_SIZE {
                let block = chunk.get(lx, ly, lz);
                if !block.is_solid() {
                    continue;
                }
                let g = base_g + IVec3::new(lx as i32, ly as i32, lz as i32);
                let center = g.as_vec3() * vs;
                let tint = 0.93 + voxel_hash(g) * 0.12;
                let base_col = block.base_color();
                let emissive = block.emissive();
                let block_id_f = block as u8 as f32;

                for face in &FACES {
                    let nbr = g + face.normal;
                    if sample_block(nbr).is_solid() {
                        continue;
                    }

                    // Grass block sides look earthy-green-trimmed instead of pure neon green
                    let mut rgb = [
                        base_col[0] * tint * face.shade,
                        base_col[1] * tint * face.shade,
                        base_col[2] * tint * face.shade,
                    ];
                    if block == BlockId::Grass && face.normal.as_vec3().dot(center.normalize_or_zero()) < 0.25 {
                        rgb = [
                            0.46 * tint * face.shade,
                            0.36 * tint * face.shade,
                            0.22 * tint * face.shade,
                        ];
                    }

                    let n_f = face.normal.as_vec3();
                    let u_f = face.u_axis.as_vec3();
                    let v_f = face.v_axis.as_vec3();
                    let face_center = center + n_f * (0.5 * vs);

                    let corner_signs: [(i32, i32, [f32; 2]); 4] = [
                        (-1, -1, [0.0, 0.0]),
                        (1, -1, [1.0, 0.0]),
                        (1, 1, [1.0, 1.0]),
                        (-1, 1, [0.0, 1.0]),
                    ];

                    let base_vert = vertices.len() as u32;
                    let mut aos = [1.0_f32; 4];

                    for (ci, &(su, sv, uv)) in corner_signs.iter().enumerate() {
                        let s1 = sample_block(nbr + face.u_axis * su).is_solid();
                        let s2 = sample_block(nbr + face.v_axis * sv).is_solid();
                        let c_solid =
                            sample_block(nbr + face.u_axis * su + face.v_axis * sv).is_solid();
                        let ao = ao_value(s1, s2, c_solid);
                        aos[ci] = ao;

                        let pos = face_center + (u_f * (su as f32 * 0.5) + v_f * (sv as f32 * 0.5)) * vs;
                        vertices.push(VoxelVertex {
                            pos: pos.to_array(),
                            normal: n_f.to_array(),
                            color_ao: [rgb[0], rgb[1], rgb[2], ao],
                            uv_emissive: [uv[0], uv[1], emissive, block_id_f],
                        });
                    }

                    if aos[0] + aos[2] > aos[1] + aos[3] {
                        indices.extend_from_slice(&[
                            base_vert,
                            base_vert + 1,
                            base_vert + 2,
                            base_vert,
                            base_vert + 2,
                            base_vert + 3,
                        ]);
                    } else {
                        indices.extend_from_slice(&[
                            base_vert + 1,
                            base_vert + 2,
                            base_vert + 3,
                            base_vert + 1,
                            base_vert + 3,
                            base_vert,
                        ]);
                    }
                }
            }
        }
    }

    (vertices, indices)
}

#[inline]
fn lod_block_priority(b: BlockId) -> u8 {
    match b {
        BlockId::Air => 0,
        BlockId::Bedrock => 1,
        BlockId::CaveStone => 2,
        BlockId::Basalt => 3,
        BlockId::Stone => 4,
        BlockId::Dirt => 5,
        BlockId::OreCopper => 6,
        BlockId::OreIron => 7,
        BlockId::Crystal => 8,
        BlockId::Ice => 9,
        BlockId::Magma => 10,
        BlockId::RedSandstone => 11,
        BlockId::Sand => 12,
        BlockId::Grass => 13,
        BlockId::Leaves => 14,
        BlockId::Wood => 15,
        BlockId::Snow => 16,
    }
}

#[inline]
pub fn sample_macro_block(volume: &PlanetVoxelVolume, mcell: IVec3, stride: i32) -> BlockId {
    let s = stride.max(2);
    let sf = s as f32;
    let c_v = (mcell.as_vec3() + Vec3::splat(0.5)) * sf;
    let cr = c_v.length();

    if cr + sf * 0.87 <= volume.core_radius_voxels {
        return BlockId::Bedrock;
    }
    let peak_v = (volume.peak_radius_m / volume.voxel_size)
        .max(volume.radius_voxels + volume.max_relief);
    let has_edits = !volume.edits.is_empty();
    if !has_edits && cr > peak_v + sf * 1.5 {
        return BlockId::Air;
    }

    let dir = if cr > 1e-4 { c_v / cr } else { Vec3::Y };
    let (surf_r, ..) = volume.surface_radius_voxels_at_dir(dir);
    if !has_edits && cr - sf * 1.15 > surf_r {
        return BlockId::Air;
    }

    // Fast 8-octant + center sampling inside `[mcell*s .. (mcell+1)*s)` (9 lookups vs s^3)
    let bx = mcell.x * s;
    let by = mcell.y * s;
    let bz = mcell.z * s;
    let o0 = (s / 4).max(0);
    let o1 = ((s * 3) / 4).min(s - 1);
    let om = (s / 2).min(s - 1);
    let pts = [
        IVec3::new(bx + om, by + om, bz + om),
        IVec3::new(bx + o0, by + o0, bz + o0),
        IVec3::new(bx + o1, by + o0, bz + o0),
        IVec3::new(bx + o0, by + o1, bz + o0),
        IVec3::new(bx + o1, by + o1, bz + o0),
        IVec3::new(bx + o0, by + o0, bz + o1),
        IVec3::new(bx + o1, by + o0, bz + o1),
        IVec3::new(bx + o0, by + o1, bz + o1),
        IVec3::new(bx + o1, by + o1, bz + o1),
    ];

    let mut solid_count = 0usize;
    let mut best_blk = BlockId::Air;
    let mut best_prio = 0u8;

    for p in pts {
        let blk = if has_edits {
            volume
                .edits
                .get(&p)
                .copied()
                .unwrap_or_else(|| volume.sample_procedural_block(p))
        } else {
            volume.sample_procedural_block(p)
        };
        if blk.is_solid() {
            solid_count += 1;
            let pr = lod_block_priority(blk);
            if pr > best_prio {
                best_prio = pr;
                best_blk = blk;
            }
        }
    }

    let thresh = if cr > volume.radius_voxels + 1.5 { 1 } else { 2 };
    if solid_count >= thresh {
        best_blk
    } else {
        BlockId::Air
    }
}

pub fn macro_chunk_intersects_shell(volume: &PlanetVoxelVolume, mcoord: IVec3) -> bool {
    let fine_span = MACRO_CHUNK_SPAN * (CHUNK_SIZE as i32); // 64
    let bx0 = mcoord.x * fine_span;
    let by0 = mcoord.y * fine_span;
    let bz0 = mcoord.z * fine_span;
    let bx1 = bx0 + fine_span - 1;
    let by1 = by0 + fine_span - 1;
    let bz1 = bz0 + fine_span - 1;

    let outer_r = (volume.peak_radius_m / volume.voxel_size)
        .max(volume.radius_voxels + volume.max_relief)
        + (MACRO_STRIDE as f32) * 2.0;
    let near_x = 0.clamp(bx0, bx1) as f32;
    let near_y = 0.clamp(by0, by1) as f32;
    let near_z = 0.clamp(bz0, bz1) as f32;
    if near_x * near_x + near_y * near_y + near_z * near_z > outer_r * outer_r {
        return false;
    }

    let inner_skip = (volume.core_radius_voxels - (MACRO_STRIDE as f32) * 2.0).max(0.0);
    let far_x = bx0.abs().max(bx1.abs()) as f32;
    let far_y = by0.abs().max(by1.abs()) as f32;
    let far_z = bz0.abs().max(bz1.abs()) as f32;
    if far_x * far_x + far_y * far_y + far_z * far_z < inner_skip * inner_skip {
        return false;
    }
    true
}

pub fn list_shell_macro_chunks(volume: &PlanetVoxelVolume) -> Vec<IVec3> {
    let fine_span = MACRO_CHUNK_SPAN * (CHUNK_SIZE as i32);
    let peak_v = (volume.peak_radius_m / volume.voxel_size).ceil() as i32 + MACRO_STRIDE * 2;
    let m_min = (-peak_v).div_euclid(fine_span);
    let m_max = peak_v.div_euclid(fine_span);
    let mut out = Vec::new();
    for mz in m_min..=m_max {
        for my in m_min..=m_max {
            for mx in m_min..=m_max {
                let mc = IVec3::new(mx, my, mz);
                if macro_chunk_intersects_shell(volume, mc) {
                    out.push(mc);
                }
            }
        }
    }
    out
}

#[inline]
fn emit_macro_cell_faces(
    vertices: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    gm: IVec3,
    block: BlockId,
    vs_lod: f32,
    align_off: Vec3,
    neighbor_solid: impl Fn(IVec3) -> bool,
) {
    let center = (gm.as_vec3() + Vec3::splat(0.5)) * vs_lod - align_off;
    let tint = 0.93 + voxel_hash(gm) * 0.12;
    let base_col = block.base_color();
    let emissive = block.emissive();
    let block_id_f = block as u8 as f32;

    for face in &FACES {
        let nbr = gm + face.normal;
        if neighbor_solid(nbr) {
            continue;
        }

        let mut rgb = [
            base_col[0] * tint * face.shade,
            base_col[1] * tint * face.shade,
            base_col[2] * tint * face.shade,
        ];
        if block == BlockId::Grass && face.normal.as_vec3().dot(center.normalize_or_zero()) < 0.25 {
            rgb = [
                0.46 * tint * face.shade,
                0.36 * tint * face.shade,
                0.22 * tint * face.shade,
            ];
        }

        let n_f = face.normal.as_vec3();
        let u_f = face.u_axis.as_vec3();
        let v_f = face.v_axis.as_vec3();
        let face_center = center + n_f * (0.5 * vs_lod);
        let corner_signs: [(i32, i32, [f32; 2]); 4] = [
            (-1, -1, [0.0, 0.0]),
            (1, -1, [1.0, 0.0]),
            (1, 1, [1.0, 1.0]),
            (-1, 1, [0.0, 1.0]),
        ];

        let base_vert = vertices.len() as u32;
        let mut aos = [1.0_f32; 4];
        for (ci, &(su, sv, uv)) in corner_signs.iter().enumerate() {
            let s1c = nbr + face.u_axis * su;
            let s2c = nbr + face.v_axis * sv;
            let cc = s1c + face.v_axis * sv;
            let ao = ao_value(neighbor_solid(s1c), neighbor_solid(s2c), neighbor_solid(cc));
            aos[ci] = ao;

            let pos = face_center + (u_f * (su as f32 * 0.5) + v_f * (sv as f32 * 0.5)) * vs_lod;
            vertices.push(VoxelVertex {
                pos: pos.to_array(),
                normal: n_f.to_array(),
                color_ao: [rgb[0], rgb[1], rgb[2], ao],
                uv_emissive: [uv[0], uv[1], emissive, block_id_f],
            });
        }

        if aos[0] + aos[2] > aos[1] + aos[3] {
            indices.extend_from_slice(&[
                base_vert,
                base_vert + 1,
                base_vert + 2,
                base_vert,
                base_vert + 2,
                base_vert + 3,
            ]);
        } else {
            indices.extend_from_slice(&[
                base_vert + 1,
                base_vert + 2,
                base_vert + 3,
                base_vert + 1,
                base_vert + 3,
                base_vert,
            ]);
        }
    }
}

/// Meshes one 8x8x8 macro-cell macro-chunk (`mcoord`, covering 64^3 fine voxels) with 1-cell border
/// padding so neighboring macro-chunks stitch seamlessly with zero interior seams.
pub fn mesh_macro_chunk(volume: &PlanetVoxelVolume, mcoord: IVec3) -> (Vec<VoxelVertex>, Vec<u32>) {
    let m_cells = (MACRO_CHUNK_SPAN * (CHUNK_SIZE as i32)) / MACRO_STRIDE; // 8
    let pad = m_cells + 2; // 10
    let mut grid = vec![BlockId::Air; (pad * pad * pad) as usize];
    let idx = |lx: i32, ly: i32, lz: i32| -> usize {
        ((lx + 1) + (ly + 1) * pad + (lz + 1) * pad * pad) as usize
    };
    let gm_base = mcoord * m_cells;

    for lz in -1..=m_cells {
        for ly in -1..=m_cells {
            for lx in -1..=m_cells {
                let gm = gm_base + IVec3::new(lx, ly, lz);
                grid[idx(lx, ly, lz)] = sample_macro_block(volume, gm, MACRO_STRIDE);
            }
        }
    }

    let mut vertices = Vec::with_capacity(1024);
    let mut indices = Vec::with_capacity(1536);
    let vs_lod = volume.voxel_size * (MACRO_STRIDE as f32);
    let align_off = Vec3::splat(0.5 * volume.voxel_size);

    for lz in 0..m_cells {
        for ly in 0..m_cells {
            for lx in 0..m_cells {
                let block = grid[idx(lx, ly, lz)];
                if !block.is_solid() {
                    continue;
                }
                let gm = gm_base + IVec3::new(lx, ly, lz);
                emit_macro_cell_faces(
                    &mut vertices,
                    &mut indices,
                    gm,
                    block,
                    vs_lod,
                    align_off,
                    |n_gm| {
                        let d = n_gm - gm_base;
                        if d.x < -1 || d.x > m_cells || d.y < -1 || d.y > m_cells || d.z < -1 || d.z > m_cells {
                            false
                        } else {
                            grid[idx(d.x, d.y, d.z)].is_solid()
                        }
                    },
                );
            }
        }
    }

    (vertices, indices)
}

/// Whole-planet macro-voxel mesh helper (used by tests & offline bounds checks).
pub fn mesh_planet_lod(volume: &PlanetVoxelVolume, stride: i32) -> (Vec<VoxelVertex>, Vec<u32>) {
    let s = stride.max(2);
    let peak_v = (volume.peak_radius_m / volume.voxel_size).ceil() as i32;
    let m_bound = (peak_v / s) + 2;
    let dim = (2 * m_bound + 1) as usize;
    let mut grid = vec![BlockId::Air; dim * dim * dim];

    let g_idx = |mx: i32, my: i32, mz: i32| -> usize {
        let x = (mx + m_bound) as usize;
        let y = (my + m_bound) as usize;
        let z = (mz + m_bound) as usize;
        x + y * dim + z * dim * dim
    };

    for mz in -m_bound..=m_bound {
        for my in -m_bound..=m_bound {
            for mx in -m_bound..=m_bound {
                grid[g_idx(mx, my, mz)] = sample_macro_block(volume, IVec3::new(mx, my, mz), s);
            }
        }
    }

    let get_lod = |gm: IVec3| -> bool {
        if gm.x < -m_bound
            || gm.x > m_bound
            || gm.y < -m_bound
            || gm.y > m_bound
            || gm.z < -m_bound
            || gm.z > m_bound
        {
            false
        } else {
            grid[g_idx(gm.x, gm.y, gm.z)].is_solid()
        }
    };

    let mut vertices = Vec::with_capacity(8192);
    let mut indices = Vec::with_capacity(12288);
    let vs_lod = volume.voxel_size * (s as f32);
    let align_off = Vec3::splat(0.5 * volume.voxel_size);

    for mz in -m_bound..=m_bound {
        for my in -m_bound..=m_bound {
            for mx in -m_bound..=m_bound {
                let block = grid[g_idx(mx, my, mz)];
                if !block.is_solid() {
                    continue;
                }
                emit_macro_cell_faces(
                    &mut vertices,
                    &mut indices,
                    IVec3::new(mx, my, mz),
                    block,
                    vs_lod,
                    align_off,
                    get_lod,
                );
            }
        }
    }

    (vertices, indices)
}
