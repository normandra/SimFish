use bytemuck::{Pod, Zeroable};
use glam::{IVec3, Mat3, Quat, Vec3};

use crate::sim::colonist::{StructureKind, WeaponKind};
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
                uv_emissive: [uv[0], uv[1], emissive, 2.0],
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

/// Batches all articulated colonists and structures on a given planet (`body_id`) into a single
/// planet-local VoxelVertex mesh drawn with the planet's `model_rel` matrix.
pub fn build_body_entities_mesh(
    system: &SolarSystem,
    body_id: usize,
    selected: Option<&PickedEntity>,
) -> (Vec<VoxelVertex>, Vec<u32>) {
    let mut verts = Vec::with_capacity(512);
    let mut indices = Vec::with_capacity(768);
    let t = (system.sim_time as f32).rem_euclid(std::f32::consts::TAU);

    // 1. Structures on this planet
    for s in &system.structures {
        if s.body_id != body_id {
            continue;
        }
        let basis = sphere_tangent_basis(s.normal, Vec3::X);
        let up = basis.y_axis;
        let is_sel = matches!(selected, Some(PickedEntity::Structure(id)) if *id == s.id);
        match s.kind {
            StructureKind::Campfire => {
                // Crossed timber logs + warm pulsing flame core
                let log_rot_a = basis * Mat3::from_quat(Quat::from_rotation_y(0.75));
                let log_rot_b = basis * Mat3::from_quat(Quat::from_rotation_y(-0.75));
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.08,
                    log_rot_a,
                    Vec3::new(0.32, 0.07, 0.08),
                    [0.36, 0.21, 0.10],
                    0.0,
                );
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.10,
                    log_rot_b,
                    Vec3::new(0.32, 0.07, 0.08),
                    [0.32, 0.18, 0.09],
                    0.0,
                );
                let pulse = 0.85 + 0.18 * (t * 6.0 + s.id as f32).sin();
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * (0.24 * pulse),
                    basis,
                    Vec3::new(0.14, 0.19 * pulse, 0.14),
                    [1.0, 0.56, 0.14],
                    0.95,
                );
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * (0.42 * pulse),
                    basis,
                    Vec3::new(0.08, 0.11 * pulse, 0.08),
                    [1.0, 0.88, 0.34],
                    1.1,
                );
            }
            StructureKind::Shelter => {
                // Timber walls + dark doorway + pitched ochre roof
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.36,
                    basis,
                    Vec3::new(0.54, 0.34, 0.48),
                    [0.62, 0.46, 0.28],
                    0.0,
                );
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.74,
                    basis,
                    Vec3::new(0.60, 0.13, 0.54),
                    [0.44, 0.26, 0.15],
                    0.0,
                );
                // Warm hearth window glow
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.36 + basis.z_axis * 0.46,
                    basis,
                    Vec3::new(0.14, 0.16, 0.05),
                    [0.98, 0.74, 0.28],
                    0.65,
                );
            }
            StructureKind::Stockpile => {
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.16,
                    basis,
                    Vec3::new(0.42, 0.16, 0.42),
                    [0.52, 0.50, 0.46],
                    0.0,
                );
            }
            StructureKind::Cairn => {
                // Stepped memorial stone cairn
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.12,
                    basis,
                    Vec3::new(0.30, 0.12, 0.30),
                    [0.48, 0.50, 0.54],
                    0.0,
                );
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.32,
                    basis,
                    Vec3::new(0.20, 0.11, 0.20),
                    [0.56, 0.58, 0.62],
                    0.0,
                );
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.49,
                    basis,
                    Vec3::new(0.11, 0.10, 0.11),
                    [0.72, 0.74, 0.78],
                    0.18,
                );
            }
            StructureKind::CropPlot => {
                // Tilled soil bed + green/golden stalks scaling with `progress`
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    s.local_pos + up * 0.05,
                    basis,
                    Vec3::new(0.55, 0.05, 0.55),
                    [0.34, 0.22, 0.12],
                    0.0,
                );
                let h = 0.06 + s.progress.clamp(0.0, 1.0) * 0.24;
                let stalk_col = if s.progress >= 0.85 {
                    [0.88, 0.76, 0.24]
                } else {
                    [0.34, 0.74, 0.26]
                };
                for &(ox, oz) in &[(-0.24, -0.24), (0.24, -0.24), (-0.24, 0.24), (0.24, 0.24)] {
                    append_oriented_box(
                        &mut verts,
                        &mut indices,
                        s.local_pos + up * (0.08 + h * 0.5) + basis.x_axis * ox + basis.z_axis * oz,
                        basis,
                        Vec3::new(0.09, h * 0.5, 0.09),
                        stalk_col,
                        0.0,
                    );
                }
            }
        }
        if is_sel {
            append_oriented_box(
                &mut verts,
                &mut indices,
                s.local_pos + up * 1.15,
                basis,
                Vec3::new(0.11, 0.11, 0.11),
                [1.0, 0.88, 0.25],
                0.9,
            );
        }
    }

    // 2. Colonists on this planet
    for c in &system.colonists {
        if !c.alive || c.body_id != body_id {
            continue;
        }
        let basis = sphere_tangent_basis(c.local_up(), c.facing);
        let up = basis.y_axis;
        let right = basis.x_axis;
        let fwd = basis.z_axis;
        let child_scale = if c.age_days < 14.0 { 0.68 } else { 1.0 };
        let stride = if c.waypoints.is_empty() {
            0.0
        } else {
            c.walk_phase.sin() * 0.11 * child_scale
        };

        // Legs (trousers)
        let leg_col = [0.24, 0.22, 0.28];
        append_oriented_box(
            &mut verts,
            &mut indices,
            c.local_pos + up * (0.17 * child_scale) - right * (0.09 * child_scale) + fwd * stride,
            basis,
            Vec3::new(0.075, 0.17, 0.08) * child_scale,
            leg_col,
            0.0,
        );
        append_oriented_box(
            &mut verts,
            &mut indices,
            c.local_pos + up * (0.17 * child_scale) + right * (0.09 * child_scale) - fwd * stride,
            basis,
            Vec3::new(0.075, 0.17, 0.08) * child_scale,
            leg_col,
            0.0,
        );

        // Torso (tribe/personal tunic)
        append_oriented_box(
            &mut verts,
            &mut indices,
            c.local_pos + up * (0.50 * child_scale),
            basis,
            Vec3::new(0.17, 0.20, 0.11) * child_scale,
            c.tunic_color,
            0.0,
        );

        // Arms swinging gently opposite legs
        append_oriented_box(
            &mut verts,
            &mut indices,
            c.local_pos + up * (0.50 * child_scale) - right * (0.22 * child_scale) - fwd * stride,
            basis,
            Vec3::new(0.06, 0.16, 0.06) * child_scale,
            c.tunic_color,
            0.0,
        );
        let right_hand_pos =
            c.local_pos + up * (0.50 * child_scale) + right * (0.22 * child_scale) + fwd * stride;
        append_oriented_box(
            &mut verts,
            &mut indices,
            right_hand_pos,
            basis,
            Vec3::new(0.06, 0.16, 0.06) * child_scale,
            c.tunic_color,
            0.0,
        );

        // Equipped tool / weapon
        if c.weapon != WeaponKind::None {
            let w_col = match c.weapon {
                WeaponKind::WoodClub => [0.54, 0.34, 0.16],
                WeaponKind::StoneAxe => [0.64, 0.66, 0.70],
                WeaponKind::IronAxe => [0.80, 0.84, 0.90],
                WeaponKind::None => [1.0, 1.0, 1.0],
            };
            append_oriented_box(
                &mut verts,
                &mut indices,
                right_hand_pos + fwd * (0.14 * child_scale) + up * (0.08 * child_scale),
                basis,
                Vec3::new(0.035, 0.15, 0.04) * child_scale,
                w_col,
                0.0,
            );
        }

        // Head & hair cap
        let skin = [0.88, 0.72, 0.60];
        append_oriented_box(
            &mut verts,
            &mut indices,
            c.local_pos + up * (0.83 * child_scale),
            basis,
            Vec3::new(0.14, 0.14, 0.14) * child_scale,
            skin,
            0.0,
        );
        append_oriented_box(
            &mut verts,
            &mut indices,
            c.local_pos + up * (0.95 * child_scale),
            basis,
            Vec3::new(0.148, 0.055, 0.148) * child_scale,
            c.hair_color,
            0.0,
        );

        // Golden selection beacon if selected
        if matches!(selected, Some(PickedEntity::Colonist(id)) if *id == c.id) {
            append_oriented_box(
                &mut verts,
                &mut indices,
                c.local_pos + up * (1.26 * child_scale),
                basis,
                Vec3::new(0.11, 0.11, 0.11),
                [1.0, 0.88, 0.25],
                0.95,
            );
        }
    }

    // 3. Living Flora entities (trees, saplings, berry bushes) with bounded wind sway
    for fl in &system.flora {
        if fl.body_id != body_id {
            continue;
        }
        let sway_ang = fl.sway_phase.sin() * 0.045;
        let basis = sphere_tangent_basis(fl.normal, Vec3::X)
            * Mat3::from_quat(Quat::from_rotation_z(sway_ang));
        let up = basis.y_axis;
        let scale = match fl.stage {
            FloraStage::Seed => 0.28,
            FloraStage::Sapling => 0.56,
            FloraStage::Mature => 0.92,
            FloraStage::Ancient => 1.15,
            FloraStage::Stump => 0.35,
        };
        if fl.kind != FloraKind::BerryBush {
            append_oriented_box(
                &mut verts,
                &mut indices,
                fl.local_pos + up * (0.28 * scale),
                basis,
                Vec3::new(0.11, 0.30, 0.11) * scale,
                [0.42, 0.27, 0.15],
                0.0,
            );
        }
        if fl.stage != FloraStage::Stump {
            let leaf_col = match fl.health {
                FloraHealth::Thriving => match fl.kind {
                    FloraKind::PineTree => [0.18, 0.48, 0.24],
                    FloraKind::OakTree => [0.28, 0.62, 0.24],
                    FloraKind::BerryBush => [0.24, 0.58, 0.28],
                },
                FloraHealth::Parched => [0.68, 0.60, 0.24],
                FloraHealth::Withered => [0.54, 0.38, 0.20],
                FloraHealth::DeadSnag => [0.36, 0.32, 0.28],
            };
            let crown_h = if fl.kind == FloraKind::BerryBush { 0.22 } else { 0.66 };
            let crown_r = if fl.kind == FloraKind::BerryBush { 0.26 } else { 0.34 };
            append_oriented_box(
                &mut verts,
                &mut indices,
                fl.local_pos + up * (crown_h * scale),
                basis,
                Vec3::new(crown_r, crown_r * 0.85, crown_r) * scale,
                leaf_col,
                0.0,
            );
            if fl.kind == FloraKind::BerryBush && fl.berry_food > 0.4 {
                append_oriented_box(
                    &mut verts,
                    &mut indices,
                    fl.local_pos + up * (crown_h * scale + 0.10) + basis.x_axis * 0.14,
                    basis,
                    Vec3::new(0.06, 0.06, 0.06),
                    [0.92, 0.22, 0.32],
                    0.12,
                );
            }
        }
    }

    // 4. Drifting storm cloud clusters in upper atmosphere of planets
    let body_alt = system
        .bodies
        .get(body_id)
        .map_or(22.0, |b| b.base_radius_m + 3.4);
    for st in &system.weather.storms {
        if st.body_id != body_id {
            continue;
        }
        let basis = sphere_tangent_basis(st.dir, st.drift_axis);
        let cloud_col = match st.kind {
            StormKind::Rain => [0.64, 0.72, 0.86],
            StormKind::Blizzard => [0.88, 0.94, 1.0],
            StormKind::DustStorm => [0.88, 0.62, 0.38],
            StormKind::AshSquall => [0.42, 0.36, 0.38],
        };
        for &(ox, oz, w, l) in &[
            (0.0_f32, 0.0_f32, 1.6_f32, 1.3_f32),
            (1.3, 0.6, 1.1, 0.9),
            (-1.2, -0.5, 1.2, 1.0),
        ] {
            let p = (st.dir + basis.x_axis * (ox * 0.08) + basis.z_axis * (oz * 0.08)).normalize()
                * (body_alt + 0.35);
            append_oriented_box(
                &mut verts,
                &mut indices,
                p,
                basis,
                Vec3::new(w, 0.22, l),
                cloud_col,
                0.08,
            );
        }
    }

    (verts, indices)
}
