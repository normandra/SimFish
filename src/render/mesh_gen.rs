use bytemuck::{Pod, Zeroable};
use glam::{IVec3, Vec3};

use crate::voxel::mesher::VoxelVertex;

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct SphereVertex {
    pub pos: [f32; 3],
    pub normal: [f32; 3],
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct LineVertex {
    pub pos: [f32; 3],
    pub color: [f32; 4],
}

pub fn build_uv_sphere(rings: usize, sectors: usize) -> (Vec<SphereVertex>, Vec<u32>) {
    let mut verts = Vec::with_capacity((rings + 1) * (sectors + 1));
    let mut indices = Vec::with_capacity(rings * sectors * 6);

    for r in 0..=rings {
        let v = r as f32 / rings as f32;
        let phi = v * std::f32::consts::PI;
        let sin_p = phi.sin();
        let cos_p = phi.cos();
        for s in 0..=sectors {
            let u = s as f32 / sectors as f32;
            let theta = u * std::f32::consts::TAU;
            let n = Vec3::new(sin_p * theta.cos(), cos_p, sin_p * theta.sin());
            verts.push(SphereVertex {
                pos: n.to_array(),
                normal: n.to_array(),
            });
        }
    }

    let stride = (sectors + 1) as u32;
    for r in 0..rings as u32 {
        for s in 0..sectors as u32 {
            let i0 = r * stride + s;
            let i1 = i0 + 1;
            let i2 = i0 + stride;
            let i3 = i2 + 1;
            // CCW outward in right-handed space
            indices.extend_from_slice(&[i0, i1, i2, i1, i3, i2]);
        }
    }
    (verts, indices)
}

pub fn build_unit_cube_voxel_mesh() -> (Vec<VoxelVertex>, Vec<u32>) {
    let faces: [(Vec3, Vec3, Vec3, f32); 6] = [
        (Vec3::X, Vec3::NEG_Z, Vec3::Y, 0.94),
        (Vec3::NEG_X, Vec3::Z, Vec3::Y, 0.88),
        (Vec3::Y, Vec3::X, Vec3::NEG_Z, 1.0),
        (Vec3::NEG_Y, Vec3::X, Vec3::Z, 0.82),
        (Vec3::Z, Vec3::X, Vec3::Y, 0.96),
        (Vec3::NEG_Z, Vec3::NEG_X, Vec3::Y, 0.90),
    ];
    let mut verts = Vec::with_capacity(24);
    let mut indices = Vec::with_capacity(36);
    for (n, u, v, sh) in faces {
        let base = verts.len() as u32;
        let fc = n * 0.5;
        let corners = [(-0.5, -0.5, [0.0, 0.0]), (0.5, -0.5, [1.0, 0.0]), (0.5, 0.5, [1.0, 1.0]), (-0.5, 0.5, [0.0, 1.0])];
        for (su, sv, uv) in corners {
            let p = fc + u * su + v * sv;
            verts.push(VoxelVertex {
                pos: p.to_array(),
                normal: n.to_array(),
                color_ao: [sh, sh, sh, 1.0],
                uv_emissive: [uv[0], uv[1], 0.0, 2.0],
            });
        }
        indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }
    (verts, indices)
}

pub fn append_wire_box(
    lines: &mut Vec<LineVertex>,
    center: Vec3,
    rot: glam::Quat,
    half_ext: f32,
    color: [f32; 4],
) {
    let e = half_ext;
    let pts = [
        Vec3::new(-e, -e, -e),
        Vec3::new(e, -e, -e),
        Vec3::new(e, e, -e),
        Vec3::new(-e, e, -e),
        Vec3::new(-e, -e, e),
        Vec3::new(e, -e, e),
        Vec3::new(e, e, e),
        Vec3::new(-e, e, e),
    ];
    let wp: [Vec3; 8] = std::array::from_fn(|i| center + rot * pts[i]);
    let edges = [
        (0, 1), (1, 2), (2, 3), (3, 0),
        (4, 5), (5, 6), (6, 7), (7, 4),
        (0, 4), (1, 5), (2, 6), (3, 7),
    ];
    for (a, b) in edges {
        lines.push(LineVertex { pos: wp[a].to_array(), color });
        lines.push(LineVertex { pos: wp[b].to_array(), color });
    }
}

pub fn append_voxel_cursor(
    lines: &mut Vec<LineVertex>,
    body_rel_pos: Vec3,
    body_rot: glam::Quat,
    voxel_coord: IVec3,
    voxel_size: f32,
    color: [f32; 4],
) {
    let local_c = voxel_coord.as_vec3() * voxel_size;
    let rel_c = body_rel_pos + body_rot * local_c;
    append_wire_box(lines, rel_c, body_rot, voxel_size * 0.515, color);
}
