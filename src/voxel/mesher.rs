use bytemuck::{Pod, Zeroable};
use glam::IVec3;

use crate::voxel::block::BlockId;
use crate::voxel::chunk::CHUNK_SIZE;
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
                    if volume.get_block(nbr).is_solid() {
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
                        let s1 = volume.get_block(nbr + face.u_axis * su).is_solid();
                        let s2 = volume.get_block(nbr + face.v_axis * sv).is_solid();
                        let c_solid = volume
                            .get_block(nbr + face.u_axis * su + face.v_axis * sv)
                            .is_solid();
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

/// Builds a downsampled Macro-Voxel Planet LOD mesh (`stride x stride x stride` fine voxels per macro cell)
/// so zoomed-out views always preserve iconic blocky continents, mountains, snow peaks, and craters
/// instead of fading into a smooth sphere.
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

    let cell_vol = (s * s * s) as usize;
    let min_solid_bulk = (cell_vol / 4).max(1);
    let max_solid_r = peak_v as f32 + (s as f32) * 1.5;

    for mz in -m_bound..=m_bound {
        for my in -m_bound..=m_bound {
            for mx in -m_bound..=m_bound {
                let c_v = glam::Vec3::new(
                    (mx as f32 + 0.5) * (s as f32),
                    (my as f32 + 0.5) * (s as f32),
                    (mz as f32 + 0.5) * (s as f32),
                );
                let cr = c_v.length();
                if cr + (s as f32) * 0.87 <= volume.core_radius_voxels {
                    grid[g_idx(mx, my, mz)] = BlockId::Bedrock;
                    continue;
                }
                if cr > max_solid_r {
                    continue;
                }

                let bx = mx * s;
                let by = my * s;
                let bz = mz * s;
                let mut count = 0usize;
                let mut best_blk = BlockId::Air;
                let mut best_prio = 0u8;

                for dz in 0..s {
                    for dy in 0..s {
                        for dx in 0..s {
                            let blk = volume.get_block(IVec3::new(bx + dx, by + dy, bz + dz));
                            if blk.is_solid() {
                                count += 1;
                                let p = lod_block_priority(blk);
                                if p > best_prio {
                                    best_prio = p;
                                    best_blk = blk;
                                }
                            }
                        }
                    }
                }

                let thresh = if cr > volume.radius_voxels + 1.5 { 1 } else { min_solid_bulk };
                if count >= thresh {
                    grid[g_idx(mx, my, mz)] = best_blk;
                }
            }
        }
    }

    let get_lod = |mx: i32, my: i32, mz: i32| -> BlockId {
        if mx < -m_bound
            || mx > m_bound
            || my < -m_bound
            || my > m_bound
            || mz < -m_bound
            || mz > m_bound
        {
            BlockId::Air
        } else {
            grid[g_idx(mx, my, mz)]
        }
    };

    let mut vertices = Vec::with_capacity(8192);
    let mut indices = Vec::with_capacity(12288);
    let vs_lod = volume.voxel_size * (s as f32);
    let align_off = glam::Vec3::splat(0.5 * volume.voxel_size);

    for mz in -m_bound..=m_bound {
        for my in -m_bound..=m_bound {
            for mx in -m_bound..=m_bound {
                let block = grid[g_idx(mx, my, mz)];
                if !block.is_solid() {
                    continue;
                }
                let g = IVec3::new(mx, my, mz);
                let center = (g.as_vec3() + glam::Vec3::splat(0.5)) * vs_lod - align_off;
                let tint = 0.93 + voxel_hash(g) * 0.12;
                let base_col = block.base_color();
                let emissive = block.emissive();
                let block_id_f = block as u8 as f32;

                for face in &FACES {
                    let nbr = g + face.normal;
                    if get_lod(nbr.x, nbr.y, nbr.z).is_solid() {
                        continue;
                    }

                    let mut rgb = [
                        base_col[0] * tint * face.shade,
                        base_col[1] * tint * face.shade,
                        base_col[2] * tint * face.shade,
                    ];
                    if block == BlockId::Grass
                        && face.normal.as_vec3().dot(center.normalize_or_zero()) < 0.25
                    {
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
                        let ao = ao_value(
                            get_lod(s1c.x, s1c.y, s1c.z).is_solid(),
                            get_lod(s2c.x, s2c.y, s2c.z).is_solid(),
                            get_lod(cc.x, cc.y, cc.z).is_solid(),
                        );
                        aos[ci] = ao;

                        let pos =
                            face_center + (u_f * (su as f32 * 0.5) + v_f * (sv as f32 * 0.5)) * vs_lod;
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
