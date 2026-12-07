use bytemuck::{Pod, Zeroable};
use glam::Vec3;

use crate::planet::{cube_face_uv_to_dir, CubeSpherePlanet, PlanetArchetype};

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct PlanetVertex {
    pub pos: [f32; 3],
    pub normal: [f32; 3],
    pub albedo_ao: [f32; 4],
    pub thermal_meta: [f32; 4], // x=temp_norm, y=damage, z=shockwave_glow, w=elev_norm
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct PatchKey {
    pub face: u8,
    pub level: u8,
    pub x: u16,
    pub y: u16,
}

impl PatchKey {
    #[inline]
    pub fn parent(self) -> Option<Self> {
        if self.level == 0 {
            None
        } else {
            Some(Self {
                face: self.face,
                level: self.level - 1,
                x: self.x / 2,
                y: self.y / 2,
            })
        }
    }

    #[inline]
    pub fn uv_bounds(self) -> (f32, f32, f32, f32) {
        let cells = (1u32 << self.level) as f32;
        let inv = 2.0 / cells;
        let u0 = -1.0 + (self.x as f32) * inv;
        let u1 = u0 + inv;
        let v0 = -1.0 + (self.y as f32) * inv;
        let v1 = v0 + inv;
        (u0, u1, v0, v1)
    }
}

pub fn select_visible_leaves(
    planet: &CubeSpherePlanet,
    cam_local_pos: Vec3,
    max_depth: u8,
) -> Vec<PatchKey> {
    let mut leaves = Vec::with_capacity(96);
    let max_d = max_depth.min(4);
    for face in 0..6u8 {
        subdivide_patch(
            planet,
            PatchKey {
                face,
                level: 0,
                x: 0,
                y: 0,
            },
            cam_local_pos,
            max_d,
            &mut leaves,
        );
    }
    leaves
}

fn subdivide_patch(
    planet: &CubeSpherePlanet,
    key: PatchKey,
    cam_local_pos: Vec3,
    max_depth: u8,
    out: &mut Vec<PatchKey>,
) {
    let (u0, u1, v0, v1) = key.uv_bounds();
    let um = 0.5 * (u0 + u1);
    let vm = 0.5 * (v0 + v1);
    let dir_c = cube_face_uv_to_dir(key.face as usize, um, vm);
    let surf_c = planet.local_point_on_surface(dir_c);
    let patch_arc_m = planet.base_radius_m * (u1 - u0) * 0.95;

    // Back-hemisphere patches behind the planet horizon stay coarse so quadtree budget
    // concentrates 100% on the foreground terrain the player is zooming into.
    if key.level >= 1 && (surf_c - cam_local_pos).dot(dir_c) > patch_arc_m * 1.15 {
        out.push(key);
        return;
    }

    let dist = cam_local_pos.distance(surf_c).max(2.5);
    let ratio = patch_arc_m / dist;

    let split_thresh = match key.level {
        0 => 0.36,
        1 => 0.40,
        2 => 0.44,
        _ => 0.48,
    };

    if key.level < max_depth && ratio > split_thresh {
        let next_lvl = key.level + 1;
        let bx = key.x * 2;
        let by = key.y * 2;
        for dy in 0..2 {
            for dx in 0..2 {
                subdivide_patch(
                    planet,
                    PatchKey {
                        face: key.face,
                        level: next_lvl,
                        x: bx + dx,
                        y: by + dy,
                    },
                    cam_local_pos,
                    max_depth,
                    out,
                );
            }
        }
    } else {
        out.push(key);
    }
}

#[inline]
fn lerp3(a: [f32; 3], b: [f32; 3], t: f32) -> [f32; 3] {
    let s = t.clamp(0.0, 1.0);
    [
        a[0] + (b[0] - a[0]) * s,
        a[1] + (b[1] - a[1]) * s,
        a[2] + (b[2] - a[2]) * s,
    ]
}

#[inline]
fn surface_biome_color(
    planet: &CubeSpherePlanet,
    dir: Vec3,
    nrm: Vec3,
    elev_m: f32,
    damage: f32,
) -> [f32; 3] {
    let rel_h = (elev_m / (planet.base_radius_m * 0.085).max(1.0)).clamp(-1.0, 1.5);
    let slope = (1.0 - nrm.dot(dir).clamp(0.0, 1.0)).clamp(0.0, 1.0);
    let lat = dir.y.abs();

    let mut col = match planet.archetype {
        PlanetArchetype::Temperate => {
            if rel_h < -0.05 {
                lerp3([0.14, 0.24, 0.30], [0.56, 0.52, 0.42], (rel_h + 0.65) / 0.60)
            } else if rel_h < 0.06 {
                [0.78, 0.72, 0.52] // coastal sand
            } else if lat > 0.78 || rel_h > 0.78 {
                lerp3([0.52, 0.54, 0.56], [0.92, 0.95, 0.99], (rel_h - 0.68).max(lat - 0.75) * 3.2)
            } else if rel_h > 0.48 {
                lerp3([0.34, 0.48, 0.28], [0.46, 0.44, 0.42], (rel_h - 0.48) * 3.0)
            } else {
                lerp3([0.24, 0.52, 0.26], [0.42, 0.56, 0.28], rel_h * 1.8)
            }
        }
        PlanetArchetype::Desert => {
            let strata = (rel_h * 5.0).fract().abs();
            let base = lerp3([0.74, 0.45, 0.26], [0.88, 0.68, 0.42], rel_h * 0.65 + 0.3);
            lerp3(base, [0.56, 0.28, 0.18], strata * 0.35)
        }
        PlanetArchetype::Volcanic => {
            lerp3([0.14, 0.13, 0.14], [0.34, 0.24, 0.20], (rel_h + 0.3) * 0.8)
        }
        PlanetArchetype::Glacial => {
            lerp3([0.52, 0.72, 0.88], [0.90, 0.95, 0.99], (rel_h + 0.3) * 0.9)
        }
        PlanetArchetype::Molten => [0.18, 0.14, 0.13],
    };

    // Steep rocky cliffs expose underlying stone strata
    if slope > 0.20 {
        let cliff_col = match planet.archetype {
            PlanetArchetype::Desert => [0.54, 0.30, 0.20],
            PlanetArchetype::Glacial => [0.38, 0.56, 0.74],
            PlanetArchetype::Volcanic | PlanetArchetype::Molten => [0.12, 0.11, 0.12],
            PlanetArchetype::Temperate => [0.42, 0.41, 0.40],
        };
        col = lerp3(col, cliff_col, ((slope - 0.20) * 2.1).min(0.88));
    }

    // Scorched glassy basalt tint around fresh crater impacts
    if damage > 0.02 {
        col = lerp3(col, [0.13, 0.12, 0.13], damage * 0.85);
    }

    col
}

/// Builds a crack-free `9x9` patch mesh with edge skirts for LOD transitions.
pub fn build_patch_mesh(
    planet: &CubeSpherePlanet,
    key: PatchKey,
) -> (Vec<PlanetVertex>, Vec<u32>) {
    const N: usize = 13;
    let (u0, u1, v0, v1) = key.uv_bounds();
    let span_m = planet.base_radius_m * (u1 - u0);
    let skirt_depth = (span_m * 0.045).clamp(0.35, planet.base_radius_m * 0.12);

    let mut verts = Vec::with_capacity(N * N + N * 4);
    let mut indices = Vec::with_capacity((N - 1) * (N - 1) * 6 + (N - 1) * 24);

    let normal_eps = (0.012 / (1u32 << key.level) as f32).clamp(0.0009, 0.012);
    let micro_weight = (0.35 + (key.level as f32) * 0.22).clamp(0.35, 1.0);

    let make_vertex = |dir: Vec3, extra_inward: f32| -> PlanetVertex {
        let (elev, temp_k, damage) = planet.sample_fields(dir);
        let surf_p = planet.local_point_on_surface_lod(dir, micro_weight) - dir * extra_inward;
        let nrm = planet.surface_normal_at_dir_lod(dir, normal_eps, micro_weight);
        let albedo = surface_biome_color(planet, dir, nrm, elev, damage);
        let cur_ao = (1.0 - (1.0 - nrm.dot(dir).clamp(0.0, 1.0)) * 0.22).clamp(0.65, 1.0);

        // Temperature normalization: 600K = faint ember onset -> 2800K+ = blinding yellow-white
        let temp_norm = ((temp_k - 580.0) / 2200.0).clamp(0.0, 1.4);

        let mut sw_glow = 0.0_f32;
        for sw in &planet.shockwaves {
            let ang = dir.dot(sw.origin_dir).clamp(-1.0, 1.0).acos();
            let band = (ang - sw.angular_radius).abs();
            let ring_w = 0.075 + sw.angular_radius * 0.04;
            if band < ring_w {
                let fade = (1.0 - sw.angular_radius / sw.max_angular_radius).max(0.0);
                let g = (1.0 - band / ring_w) * sw.intensity * fade;
                sw_glow = sw_glow.max(g);
            }
        }

        let elev_norm = (elev / (planet.base_radius_m * 0.085).max(1.0)).clamp(-1.0, 1.5);
        PlanetVertex {
            pos: surf_p.to_array(),
            normal: nrm.to_array(),
            albedo_ao: [albedo[0], albedo[1], albedo[2], cur_ao],
            thermal_meta: [temp_norm, damage, sw_glow, elev_norm],
        }
    };

    for iy in 0..N {
        let fv = iy as f32 / (N - 1) as f32;
        let v = v0 + (v1 - v0) * fv;
        for ix in 0..N {
            let fu = ix as f32 / (N - 1) as f32;
            let u = u0 + (u1 - u0) * fu;
            let dir = cube_face_uv_to_dir(key.face as usize, u, v);
            verts.push(make_vertex(dir, 0.0));
        }
    }

    // Core grid triangles (CCW outward)
    for iy in 0..(N - 1) {
        for ix in 0..(N - 1) {
            let i00 = (iy * N + ix) as u32;
            let i10 = (iy * N + ix + 1) as u32;
            let i01 = ((iy + 1) * N + ix) as u32;
            let i11 = ((iy + 1) * N + ix + 1) as u32;
            indices.extend_from_slice(&[i00, i10, i11, i00, i11, i01]);
        }
    }

    // 4 edge skirts tucked slightly inward so neighboring LOD patches never reveal sky cracks
    let mut add_edge_skirt = |edge_indices: [usize; N], flip: bool| {
        let base_skirt = verts.len() as u32;
        for &src_i in &edge_indices {
            let v = verts[src_i];
            let p = Vec3::from_array(v.pos);
            let dir = p.normalize_or_zero();
            let mut sv = v;
            sv.pos = (p - dir * skirt_depth).to_array();
            verts.push(sv);
        }
        for k in 0..(N - 1) {
            let a = edge_indices[k] as u32;
            let b = edge_indices[k + 1] as u32;
            let sa = base_skirt + k as u32;
            let sb = base_skirt + k as u32 + 1;
            if flip {
                indices.extend_from_slice(&[b, a, sa, b, sa, sb]);
            } else {
                indices.extend_from_slice(&[a, b, sb, a, sb, sa]);
            }
        }
    };

    let bottom: [usize; N] = std::array::from_fn(|ix| ix);
    let top: [usize; N] = std::array::from_fn(|ix| (N - 1) * N + ix);
    let left: [usize; N] = std::array::from_fn(|iy| iy * N);
    let right: [usize; N] = std::array::from_fn(|iy| iy * N + (N - 1));

    add_edge_skirt(bottom, true);
    add_edge_skirt(top, false);
    add_edge_skirt(left, false);
    add_edge_skirt(right, true);

    (verts, indices)
}
