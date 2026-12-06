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
