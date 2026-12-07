use bytemuck::{Pod, Zeroable};
use glam::{IVec3, Mat3, Quat, Vec3};

use crate::render::voxel_art::{
    append_voxel_colonist, append_voxel_flora, append_voxel_structure, append_voxel_vehicle,
    append_voxel_wildlife,
};
use crate::sim::flora::{FloraHealth, FloraKind, FloraStage};
use crate::sim::solar_system::{PickedEntity, SolarSystem};
use crate::sim::weather::StormKind;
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

#[inline]
pub fn append_oriented_box(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    center: Vec3,
    basis: Mat3,
    half_extents: Vec3,
    color: [f32; 3],
    emissive: f32,
) {
    let faces: [(Vec3, Vec3, Vec3, f32); 6] = [
        (Vec3::X, Vec3::NEG_Z, Vec3::Y, 0.94),
        (Vec3::NEG_X, Vec3::Z, Vec3::Y, 0.88),
        (Vec3::Y, Vec3::X, Vec3::NEG_Z, 1.0),
        (Vec3::NEG_Y, Vec3::X, Vec3::Z, 0.82),
        (Vec3::Z, Vec3::X, Vec3::Y, 0.96),
        (Vec3::NEG_Z, Vec3::NEG_X, Vec3::Y, 0.90),
    ];
    for (n_l, u_l, v_l, sh) in faces {
        let base = verts.len() as u32;
        let wn = (basis * n_l).normalize_or_zero();
        let corners = [
            (-1.0_f32, -1.0_f32, [0.0, 0.0]),
            (1.0, -1.0, [1.0, 0.0]),
            (1.0, 1.0, [1.0, 1.0]),
            (-1.0, 1.0, [0.0, 1.0]),
        ];
        let c = [color[0] * sh, color[1] * sh, color[2] * sh, 1.0];
        for (su, sv, uv) in corners {
            let local_p = (n_l + u_l * su + v_l * sv) * half_extents;
            let p = center + basis * local_p;
            verts.push(VoxelVertex {
                pos: p.to_array(),
                normal: wn.to_array(),
                color_ao: c,
                uv_emissive: [uv[0], uv[1], emissive, -1.0],
            });
        }
        indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }
}

/// Builds a spherical-tangent local basis (right, up, forward) aligned to planet surface normal.
#[inline]
pub fn sphere_tangent_basis(up: Vec3, facing_hint: Vec3) -> Mat3 {
    let u = up.normalize_or_zero();
    let f_proj = (facing_hint - u * facing_hint.dot(u)).normalize_or_zero();
    let fwd = if f_proj.length_squared() > 1e-4 {
        f_proj
    } else {
        let ref_v = if u.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        u.cross(ref_v).normalize()
    };
    let right = fwd.cross(u).normalize();
    Mat3::from_cols(right, u, fwd)
}

/// Batches all distance-culled/LOD colonists, flora, structures, wildlife, vehicles, storms & fish
/// on a given planet (`body_id`) into a single planet-local VoxelVertex mesh.
pub fn build_body_entities_mesh(
    system: &SolarSystem,
    body_id: usize,
    selected: Option<&PickedEntity>,
    cam_local_pos: Vec3,
) -> (Vec<VoxelVertex>, Vec<u32>) {
    let mut verts = Vec::with_capacity(4096);
    let mut indices = Vec::with_capacity(6144);
    let t = (system.sim_time as f32).rem_euclid(std::f32::consts::TAU);

    // 1. Structures on this planet (render within 180m or when selected)
    for s in &system.structures {
        if s.body_id != body_id {
            continue;
        }
        let is_sel = matches!(selected, Some(PickedEntity::Structure(id)) if *id == s.id);
        if !is_sel && s.local_pos.distance_squared(cam_local_pos) > 180.0 * 180.0 {
            continue;
        }
        let rot_y = ((s.id as f32) * 1.37).rem_euclid(std::f32::consts::TAU);
        let basis = sphere_tangent_basis(s.normal, Vec3::X)
            * Mat3::from_quat(Quat::from_rotation_y(rot_y));
        append_voxel_structure(&mut verts, &mut indices, s, basis, t, is_sel);
    }

    // 2. Colonists on this planet (render within 165m or when selected)
    for c in &system.colonists {
        if !c.alive || c.body_id != body_id {
            continue;
        }
        let is_sel = matches!(selected, Some(PickedEntity::Colonist(id)) if *id == c.id);
        if !is_sel && c.local_pos.distance_squared(cam_local_pos) > 165.0 * 165.0 {
            continue;
        }
        let basis = sphere_tangent_basis(c.local_up(), c.facing);
        append_voxel_colonist(&mut verts, &mut indices, c, basis, is_sel);
    }

    // 3. Living Flora entities (Full procedural micro-voxels <= 85m, crisp 3-box tree LOD 85m..260m)
    for fl in &system.flora {
        if fl.body_id != body_id {
            continue;
        }
        let d2 = fl.local_pos.distance_squared(cam_local_pos);
        if d2 > 260.0 * 260.0 {
            continue;
        }
        let sway_ang = fl.sway_phase.sin() * 0.036;
        let rot_y = ((fl.id as f32) * 1.618).rem_euclid(std::f32::consts::TAU);
        let basis = sphere_tangent_basis(fl.normal, Vec3::X)
            * Mat3::from_quat(Quat::from_rotation_y(rot_y) * Quat::from_rotation_z(sway_ang));
        if d2 <= 85.0 * 85.0 {
            append_voxel_flora(&mut verts, &mut indices, fl, basis);
        } else if fl.stage != FloraStage::Seed && fl.stage != FloraStage::Stump {
            let s = match fl.stage {
                FloraStage::Sapling => 0.55,
                FloraStage::Ancient => 1.24,
                _ => 1.0,
            };
            let leaf_col = match fl.health {
                FloraHealth::Thriving => match fl.kind {
                    FloraKind::PineTree => [0.16, 0.48, 0.26],
                    FloraKind::OakTree => [0.26, 0.64, 0.26],
                    FloraKind::BerryBush => [0.24, 0.58, 0.30],
                },
                FloraHealth::Parched => [0.74, 0.62, 0.24],
                FloraHealth::Withered => [0.56, 0.38, 0.20],
                FloraHealth::DeadSnag => [0.40, 0.36, 0.32],
            };
            if fl.kind == FloraKind::BerryBush {
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    fl.local_pos + basis.y_axis * (0.28 * s),
                    basis,
                    Vec3::splat(0.28 * s),
                    leaf_col,
                    0.0,
                );
            } else {
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    fl.local_pos + basis.y_axis * (0.75 * s),
                    basis,
                    Vec3::new(0.14 * s, 0.75 * s, 0.14 * s),
                    [0.44, 0.28, 0.16],
                    0.0,
                );
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    fl.local_pos + basis.y_axis * (1.85 * s),
                    basis,
                    Vec3::new(0.66 * s, 0.62 * s, 0.66 * s),
                    leaf_col,
                    0.0,
                );
            }
        }
    }

    // 4. Drifting storm cloud clusters floating well above alpine peaks
    let body_r = system
        .bodies
        .get(body_id)
        .map_or(90.0, |b| b.base_radius_m);
    let body_alt = body_r + (body_r * 0.18).max(5.5);
    let c_scale = (body_r / 25.0).clamp(1.0, 3.6);
    for st in &system.weather.storms {
        if st.body_id != body_id {
            continue;
        }
        let basis = sphere_tangent_basis(st.dir, st.drift_axis);
        let cloud_col = match st.kind {
            StormKind::Rain => [0.76, 0.84, 0.94],
            StormKind::Blizzard => [0.92, 0.96, 1.0],
            StormKind::DustStorm => [0.88, 0.64, 0.40],
            StormKind::AshSquall => [0.46, 0.40, 0.42],
        };
        for &(ox, oz, w, h, l) in &[
            (0.0_f32, 0.0_f32, 1.6_f32, 0.30_f32, 1.30_f32),
            (1.25, 0.55, 1.05, 0.24, 0.95),
            (-1.15, -0.45, 1.15, 0.26, 1.00),
            (0.25, -0.30, 0.95, 0.22, 0.85),
        ] {
            let p = (st.dir + basis.x_axis * (ox * 0.05) + basis.z_axis * (oz * 0.05)).normalize()
                * (body_alt + h * c_scale);
            append_oriented_box(
                &mut verts,
                &mut indices,
                p,
                basis,
                Vec3::new(w, h, l) * c_scale,
                cloud_col,
                0.08,
            );
        }
    }

    // 5. Wildlife fauna (render within 120m of camera)
    for w in &system.wildlife {
        if !w.alive || w.body_id != body_id {
            continue;
        }
        if w.local_pos.distance_squared(cam_local_pos) > 120.0 * 120.0 {
            continue;
        }
        let up = w.local_pos.normalize_or_zero();
        let basis = sphere_tangent_basis(up, w.facing);
        append_voxel_wildlife(&mut verts, &mut indices, w, basis);
    }

    // 6. Coastal FishSchools swimming cleanly beneath water surface
    let water_r = system
        .bodies
        .get(body_id)
        .and_then(|b| b.voxel_volume.as_ref())
        .and_then(|v| v.water_radius_m)
        .unwrap_or(body_r - 1.0);
    for fs in &system.fish_schools {
        if fs.body_id != body_id || fs.biomass < 0.1 {
            continue;
        }
        let center = fs.local_dir * (water_r - 0.12);
        if center.distance_squared(cam_local_pos) > 120.0 * 120.0 {
            continue;
        }
        let basis = sphere_tangent_basis(fs.local_dir, fs.swim_axis);
        for k in 0..fs.fish_count.min(5) {
            let phase = fs.swim_phase + (k as f32) * 1.25;
            let off = basis.x_axis * (phase.sin() * 0.28) + basis.z_axis * (phase.cos() * 0.32);
            let p = center + off;
            append_oriented_box(
                &mut verts,
                &mut indices,
                p,
                basis,
                Vec3::new(0.038, 0.030, 0.085),
                [0.40, 0.84, 0.96],
                0.20,
            );
            append_oriented_box(
                &mut verts,
                &mut indices,
                p - basis.z_axis * 0.095,
                basis,
                Vec3::new(0.020, 0.036, 0.032),
                [0.96, 0.64, 0.28],
                0.15,
            );
        }
    }

    // 7. Crafted Vehicles (HandCart & OutriggerRaft with sail)
    for v in &system.vehicles {
        if v.body_id != body_id {
            continue;
        }
        if v.local_pos.distance_squared(cam_local_pos) > 160.0 * 160.0 {
            continue;
        }
        let up = v.local_pos.normalize_or_zero();
        let basis = sphere_tangent_basis(up, v.facing);
        append_voxel_vehicle(&mut verts, &mut indices, v, basis);
    }

    (verts, indices)
}
