use bytemuck::{Pod, Zeroable};
use glam::{DVec3, Mat3, Vec3};

use crate::planet::quadtree::PlanetVertex;
use crate::sim::debris_sph::DebrisParticle;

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
            indices.extend_from_slice(&[i0, i1, i2, i1, i3, i2]);
        }
    }
    (verts, indices)
}

/// Draws a surface-aligned wireframe targeting ring at an aimed bomb/impactor site.
pub fn append_impact_reticle(
    lines: &mut Vec<LineVertex>,
    center_rel: Vec3,
    normal: Vec3,
    radius_m: f32,
    color: [f32; 4],
) {
    let n = normal.normalize_or_zero();
    let ref_v = if n.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
    let t1 = n.cross(ref_v).normalize();
    let t2 = n.cross(t1).normalize();
    let lift = center_rel + n * 0.45;
    let segs = 28usize;

    for i in 0..segs {
        let a0 = (i as f32 / segs as f32) * std::f32::consts::TAU;
        let a1 = ((i + 1) as f32 / segs as f32) * std::f32::consts::TAU;
        let p0 = lift + (t1 * a0.cos() + t2 * a0.sin()) * radius_m;
        let p1 = lift + (t1 * a1.cos() + t2 * a1.sin()) * radius_m;
        lines.push(LineVertex {
            pos: p0.to_array(),
            color,
        });
        lines.push(LineVertex {
            pos: p1.to_array(),
            color,
        });
    }

    // Inner crosshairs
    let cr = radius_m * 0.35;
    for dir in [t1, t2] {
        lines.push(LineVertex {
            pos: (lift - dir * cr).to_array(),
            color,
        });
        lines.push(LineVertex {
            pos: (lift + dir * cr).to_array(),
            color,
        });
    }
}

/// Batches all active SPH/ejecta debris & asteroid impactors into camera-relative
/// irregular 12-vertex icosahedral rocky/molten boulders shaded by `PLANET_WGSL`.
pub fn build_debris_batch_mesh(
    debris: &[DebrisParticle],
    camera_pos: DVec3,
) -> (Vec<PlanetVertex>, Vec<u32>) {
    let mut verts = Vec::with_capacity(debris.len() * 60);
    let mut indices = Vec::with_capacity(debris.len() * 60);

    let t = (1.0 + 5.0_f32.sqrt()) * 0.5;
    let raw_ico: [Vec3; 12] = [
        Vec3::new(-1.0, t, 0.0).normalize(),
        Vec3::new(1.0, t, 0.0).normalize(),
        Vec3::new(-1.0, -t, 0.0).normalize(),
        Vec3::new(1.0, -t, 0.0).normalize(),
        Vec3::new(0.0, -1.0, t).normalize(),
        Vec3::new(0.0, 1.0, t).normalize(),
        Vec3::new(0.0, -1.0, -t).normalize(),
        Vec3::new(0.0, 1.0, -t).normalize(),
        Vec3::new(t, 0.0, -1.0).normalize(),
        Vec3::new(t, 0.0, 1.0).normalize(),
        Vec3::new(-t, 0.0, -1.0).normalize(),
        Vec3::new(-t, 0.0, 1.0).normalize(),
    ];
    let ico_tris: [(usize, usize, usize); 20] = [
        (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
        (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
        (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
        (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
    ];

    for (idx, p) in debris.iter().enumerate() {
        let rel = (p.pos - camera_pos).as_vec3();
        if rel.length_squared() > 9500.0 * 9500.0 {
            continue;
        }
        let rot = Mat3::from_quat(p.rot.as_quat());
        let sx = p.radius * (0.84 + ((idx * 37) % 5) as f32 * 0.09);
        let sy = p.radius * (0.76 + ((idx * 53) % 5) as f32 * 0.09);
        let sz = p.radius * (0.82 + ((idx * 71) % 5) as f32 * 0.09);
        let scale_v = Vec3::new(sx, sy, sz);

        let perturbed: [Vec3; 12] = std::array::from_fn(|vi| {
            let jitter = 0.78 + (((idx * 19 + vi * 43) % 11) as f32) * 0.042;
            rel + rot * (raw_ico[vi] * scale_v * jitter)
        });

        let temp_norm = ((p.temp_k - 580.0) / 2200.0).clamp(0.0, 1.4);
        let col = if p.is_impactor {
            [0.50, 0.46, 0.42]
        } else {
            p.base_color
        };

        for (a, b, c) in ico_tris {
            let pa = perturbed[a];
            let pb = perturbed[b];
            let pc = perturbed[c];
            let mut n = (pb - pa).cross(pc - pa).normalize_or_zero();
            if n.dot(pa - rel) < 0.0 {
                n = -n;
            }
            let base = verts.len() as u32;
            for pos in [pa, pb, pc] {
                verts.push(PlanetVertex {
                    pos: pos.to_array(),
                    normal: n.to_array(),
                    albedo_ao: [col[0], col[1], col[2], 0.92],
                    thermal_meta: [temp_norm, 0.42, 0.0, 0.0],
                });
            }
            indices.extend_from_slice(&[base, base + 1, base + 2]);
        }
    }

    (verts, indices)
}
