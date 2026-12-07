pub mod quadtree;

use std::f32::consts::{FRAC_PI_4, PI};

use glam::Vec3;

use crate::sim::world_config::WorldGenConfig;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PlanetArchetype {
    Temperate,
    Desert,
    Volcanic,
    Glacial,
    Molten,
}

#[derive(Clone, Copy, Debug)]
pub struct PlanetShockwave {
    pub origin_dir: Vec3,
    pub angular_radius: f32,
    pub max_angular_radius: f32,
    pub speed_rad_s: f32,
    pub intensity: f32,
    pub thermal_k: f32,
}

#[derive(Clone, Debug)]
pub struct CubeSpherePlanet {
    pub archetype: PlanetArchetype,
    pub base_radius_m: f32,
    pub grid_res: usize,
    pub max_quadtree_depth: u8,
    pub faces_elevation: [Vec<f32>; 6],
    pub faces_temp_k: [Vec<f32>; 6],
    pub faces_damage: [Vec<f32>; 6],
    pub water_level_m: Option<f32>,
    pub ocean_mass_frac: f32,
    pub ambient_temp_k: f32,
    pub mean_temp_k: f32,
    pub max_temp_k: f32,
    pub peak_radius_m: f32,
    pub crater_count: u32,
    pub seed_off: Vec3,
    pub tidal_axis: Vec3,
    pub tidal_stretch: f32,
    pub shockwaves: Vec<PlanetShockwave>,
    pub dirty_faces: [bool; 6],
    pub terrain_revision: u64,
}

/// Maps `(face, u, v)` with `u, v in [-1, 1]` onto a unit sphere using equal-area
/// tangent-warped cube-sphere coordinates. Outward winding `(dP/du x dP/dv) · dir > 0`.
#[inline]
pub fn cube_face_uv_to_dir(face: usize, u: f32, v: f32) -> Vec3 {
    let tu = (u.clamp(-1.0, 1.0) * FRAC_PI_4).tan();
    let tv = (v.clamp(-1.0, 1.0) * FRAC_PI_4).tan();
    let raw = match face {
        0 => Vec3::new(1.0, tv, -tu),
        1 => Vec3::new(-1.0, tv, tu),
        2 => Vec3::new(tu, 1.0, -tv),
        3 => Vec3::new(tu, -1.0, tv),
        4 => Vec3::new(tu, tv, 1.0),
        _ => Vec3::new(-tu, tv, -1.0),
    };
    raw.normalize()
}

/// Exact inverse mapping from unit sphere direction to `(face, u, v)` with `u, v in [-1, 1]`.
#[inline]
pub fn dir_to_cube_face_uv(dir: Vec3) -> (usize, f32, f32) {
    let d = dir.normalize_or_zero();
    if d.length_squared() < 1e-6 {
        return (4, 0.0, 0.0);
    }
    let ax = d.x.abs();
    let ay = d.y.abs();
    let az = d.z.abs();

    let (face, cu, cv) = if ax >= ay && ax >= az {
        if d.x >= 0.0 {
            (0, -d.z / ax, d.y / ax)
        } else {
            (1, d.z / ax, d.y / ax)
        }
    } else if ay >= az {
        if d.y >= 0.0 {
            (2, d.x / ay, -d.z / ay)
        } else {
            (3, d.x / ay, d.z / ay)
        }
    } else if d.z >= 0.0 {
        (4, d.x / az, d.y / az)
    } else {
        (5, -d.x / az, d.y / az)
    };

    let inv_pi_4 = 4.0 / PI;
    let u = (cu.clamp(-1.0, 1.0).atan() * inv_pi_4).clamp(-1.0, 1.0);
    let v = (cv.clamp(-1.0, 1.0).atan() * inv_pi_4).clamp(-1.0, 1.0);
    (face, u, v)
}

#[inline]
fn fbm_sphere(d: Vec3, seed_off: Vec3) -> f32 {
    let s = d + seed_off;
    let warp = Vec3::new(
        (s.y * 2.1 + s.z * 1.9).sin(),
        (s.z * 2.3 - s.x * 1.7).cos(),
        (s.x * 2.0 + s.y * 2.4).sin(),
    ) * 0.22;
    let p = s + warp;
    let v1 = (p.x * 2.9 + p.z * 2.3).sin() * (p.y * 2.7 - p.x * 1.8).cos();
    let v2 = (p.y * 5.6 - p.z * 4.4).sin() * (p.x * 5.2 + p.y * 3.4).cos();
    let v3 = ((p.x + p.y) * 9.1 - p.z * 7.2).sin();
    let v4 = ((p.z - p.x) * 16.3 + p.y * 13.7).cos();
    let v5 = ((p.x * 26.0 - p.y * 21.0 + p.z * 19.0).sin()) * 0.5;
    ((v1 * 0.46 + v2 * 0.26 + v3 * 0.14 + v4 * 0.09 + v5 * 0.05) * 0.5 + 0.5).clamp(0.0, 1.0)
}

#[inline]
fn ridged_sphere(d: Vec3, seed_off: Vec3) -> f32 {
    let s = d * 1.3 + seed_off * 0.72;
    let n1 = 1.0 - ((s.x * 2.8 + s.z * 2.2).sin() * (s.y * 2.5 - s.x * 1.7).cos()).abs();
    let n2 = 1.0 - ((s.y * 5.3 - s.z * 4.1).sin() * (s.x * 4.9 + s.y * 3.2).cos()).abs();
    let n3 = 1.0 - ((s.x + s.y) * 8.4 + s.z * 6.7).sin().abs();
    let n4 = 1.0 - ((s.y - s.z) * 15.2 + s.x * 12.1).sin().abs();
    (n1 * 0.46 + n2 * 0.28 + n3 * 0.16 + n4 * 0.10).clamp(0.0, 1.0)
}

impl CubeSpherePlanet {
    pub fn generate(
        archetype: PlanetArchetype,
        base_radius_m: f32,
        cfg: &WorldGenConfig,
        planet_salt: u64,
    ) -> Self {
        let grid_res = cfg.detail.face_grid_res().max(24);
        let max_quadtree_depth = cfg.detail.max_quadtree_depth();
        let cells = grid_res * grid_res;

        let mixed = cfg
            .seed
            .wrapping_add(planet_salt.wrapping_mul(0x9E37_79B9_7F4A_7C15));
        let sx = ((mixed & 0xFFFF) as f32 / 65535.0) * 18.0 - 9.0;
        let sy = (((mixed >> 16) & 0xFFFF) as f32 / 65535.0) * 18.0 - 9.0;
        let sz = (((mixed >> 32) & 0xFFFF) as f32 / 65535.0) * 18.0 - 9.0;
        let seed_off = Vec3::new(sx, sy, sz);

        let relief_scale = (base_radius_m * 0.085).clamp(2.2, 12.0);
        let ambient_temp_k = match archetype {
            PlanetArchetype::Temperate => 288.0,
            PlanetArchetype::Desert => 332.0,
            PlanetArchetype::Volcanic => 610.0,
            PlanetArchetype::Glacial => 165.0,
            PlanetArchetype::Molten => 1450.0,
        };
        let sea_thresh = match archetype {
            PlanetArchetype::Temperate => 0.34 + (cfg.wetness - 0.5) * 0.22,
            PlanetArchetype::Glacial => 0.36 + (cfg.wetness - 0.5) * 0.16,
            _ => 0.0,
        };

        let mut faces_elevation: [Vec<f32>; 6] = std::array::from_fn(|_| vec![0.0; cells]);
        let mut faces_temp_k: [Vec<f32>; 6] = std::array::from_fn(|_| vec![ambient_temp_k; cells]);
        let mut faces_damage: [Vec<f32>; 6] = std::array::from_fn(|_| vec![0.0; cells]);

        let mut peak_elev = 0.0_f32;
        let mut temp_sum = 0.0_f64;
        let mut max_temp = ambient_temp_k;

        for face in 0..6 {
            for iy in 0..grid_res {
                let v = (iy as f32 / (grid_res - 1) as f32) * 2.0 - 1.0;
                for ix in 0..grid_res {
                    let u = (ix as f32 / (grid_res - 1) as f32) * 2.0 - 1.0;
                    let dir = cube_face_uv_to_dir(face, u, v);
                    let cont = fbm_sphere(dir, seed_off);
                    let ridge = ridged_sphere(dir, seed_off).powf(1.8);

                    let (elev, t_k, dmg) = match archetype {
                        PlanetArchetype::Temperate => {
                            if cont < sea_thresh {
                                let depth_t = (cont / sea_thresh.max(0.05)).clamp(0.0, 1.0);
                                ((-0.75 + depth_t * 0.52) * relief_scale, ambient_temp_k, 0.0)
                            } else {
                                let land_t = ((cont - sea_thresh)
                                    / (1.0 - sea_thresh).max(0.15))
                                .clamp(0.0, 1.0);
                                let h = (land_t * 0.42 + ridge * 0.72 + (land_t * ridge) * 0.32)
                                    * relief_scale;
                                (h, ambient_temp_k - (h / relief_scale) * 28.0, 0.0)
                            }
                        }
                        PlanetArchetype::Desert => {
                            let mesa = ((cont * 0.72 + ridge * 0.48) * 6.0).floor() / 6.0;
                            let h = (mesa * 0.88 - 0.25 + ridge * 0.32) * relief_scale;
                            (h, ambient_temp_k + (1.0 - mesa) * 18.0, 0.05)
                        }
                        PlanetArchetype::Volcanic => {
                            let cp = dir * 3.6 + seed_off * 0.4;
                            let cald = (Vec3::new(cp.x.sin(), cp.y.sin(), cp.z.sin()).length()
                                * 0.5)
                                .clamp(0.0, 1.0);
                            if cald < 0.36 {
                                let lava_h = (-0.36 + cald * 0.4) * relief_scale;
                                (lava_h, 1950.0, 0.55)
                            } else {
                                (ridge * 0.92 * relief_scale, ambient_temp_k + (1.0 - cald) * 380.0, 0.22)
                            }
                        }
                        PlanetArchetype::Glacial => {
                            let trench = if cont < sea_thresh {
                                -0.45 * relief_scale
                            } else {
                                ridge.powf(1.35) * 0.96 * relief_scale
                            };
                            (trench, ambient_temp_k, 0.0)
                        }
                        PlanetArchetype::Molten => {
                            let crust = (cont * 0.55 + ridge * 0.45) * relief_scale * 0.55
                                - relief_scale * 0.15;
                            let fissure = if cont < 0.48 { 2450.0 } else { 1120.0 };
                            (crust, fissure, 0.65)
                        }
                    };

                    let idx = iy * grid_res + ix;
                    faces_elevation[face][idx] = elev;
                    faces_temp_k[face][idx] = t_k;
                    faces_damage[face][idx] = dmg;
                    peak_elev = peak_elev.max(elev);
                    temp_sum += t_k as f64;
                    max_temp = max_temp.max(t_k);
                }
            }
        }

        let water_level_m = match archetype {
            PlanetArchetype::Temperate => Some(base_radius_m - relief_scale * 0.10),
            PlanetArchetype::Glacial => Some(base_radius_m - relief_scale * 0.18),
            _ => None,
        };
        let ocean_mass_frac = if water_level_m.is_some() { 1.0 } else { 0.0 };
        let mean_temp_k = (temp_sum / (6 * cells) as f64) as f32;

        let mut planet = Self {
            archetype,
            base_radius_m,
            grid_res,
            max_quadtree_depth,
            faces_elevation,
            faces_temp_k,
            faces_damage,
            water_level_m,
            ocean_mass_frac,
            ambient_temp_k,
            mean_temp_k,
            max_temp_k: max_temp,
            peak_radius_m: base_radius_m + peak_elev,
            crater_count: 0,
            seed_off,
            tidal_axis: Vec3::X,
            tidal_stretch: 0.0,
            shockwaves: Vec::new(),
            dirty_faces: [true; 6],
            terrain_revision: 1,
        };
        planet.recompute_stats();
        planet
    }

    #[inline]
    pub fn sample_fields(&self, dir: Vec3) -> (f32, f32, f32) {
        let (face, u, v) = dir_to_cube_face_uv(dir);
        let n = (self.grid_res - 1) as f32;
        let gx = ((u * 0.5 + 0.5) * n).clamp(0.0, n);
        let gy = ((v * 0.5 + 0.5) * n).clamp(0.0, n);

        let x0 = (gx.floor() as usize).min(self.grid_res - 1);
        let y0 = (gy.floor() as usize).min(self.grid_res - 1);
        let x1 = (x0 + 1).min(self.grid_res - 1);
        let y1 = (y0 + 1).min(self.grid_res - 1);
        let fx = gx - x0 as f32;
        let fy = gy - y0 as f32;

        let i00 = y0 * self.grid_res + x0;
        let i10 = y0 * self.grid_res + x1;
        let i01 = y1 * self.grid_res + x0;
        let i11 = y1 * self.grid_res + x1;

        let bilerp = |arr: &[f32]| -> f32 {
            let a = arr[i00] + (arr[i10] - arr[i00]) * fx;
            let b = arr[i01] + (arr[i11] - arr[i01]) * fx;
            a + (b - a) * fy
        };

        (
            bilerp(&self.faces_elevation[face]),
            bilerp(&self.faces_temp_k[face]),
            bilerp(&self.faces_damage[face]),
        )
    }

    #[inline]
    pub fn tidal_scale_at_dir(&self, dir: Vec3) -> f32 {
        if self.tidal_stretch <= 1e-4 {
            return 1.0;
        }
        let cos_a = dir.dot(self.tidal_axis).clamp(-1.0, 1.0);
        // Volume-preserving prolate quadrupole P2(cos theta) = 0.5 * (3 cos^2 - 1)
        let p2 = 0.5 * (3.0 * cos_a * cos_a - 1.0);
        (1.0 + self.tidal_stretch * p2).clamp(0.76, 1.32)
    }

    #[inline]
    pub fn procedural_micro_relief(&self, dir: Vec3, base_elev: f32, damage: f32) -> f32 {
        let relief_amp = (self.base_radius_m * 0.015).clamp(0.35, 1.8);
        let p = dir * 18.0 + self.seed_off * 1.7;
        let r1 = 1.0 - ((p.x * 1.1 + p.z * 0.9).sin() * (p.y * 1.2 - p.x * 0.7).cos()).abs();
        let p2 = dir * 44.0 - self.seed_off * 2.3;
        let r2 = (p2.x.sin() * p2.y.cos() + p2.z.sin()).abs() * 0.5;
        let p3 = dir * 88.0 + self.seed_off * 3.1;
        let r3 = (p3.x * 0.8 + p3.y * 0.7 - p3.z * 0.9).sin() * 0.5 + 0.5;

        // Stronger crags on high land and shattered crater zones, gentler on underwater seabeds
        let land_mask = ((base_elev / (self.base_radius_m * 0.03).max(1.0)) + 0.45).clamp(0.18, 1.15);
        let frac_mask = land_mask + damage * 0.75;
        ((r1 * 0.52 + r2 * 0.30 + r3 * 0.18) - 0.42) * relief_amp * frac_mask
    }

    #[inline]
    pub fn surface_radius_at_dir_lod(&self, dir: Vec3, micro_weight: f32) -> f32 {
        let d = dir.normalize_or_zero();
        let (elev, _, damage) = self.sample_fields(d);
        let micro = if micro_weight > 0.01 {
            self.procedural_micro_relief(d, elev, damage) * micro_weight
        } else {
            0.0
        };
        let r = (self.base_radius_m + elev + micro).max(self.base_radius_m * 0.25);
        r * self.tidal_scale_at_dir(d)
    }

    #[inline]
    pub fn surface_radius_at_dir(&self, dir: Vec3) -> f32 {
        self.surface_radius_at_dir_lod(dir, 1.0)
    }

    #[inline]
    pub fn local_point_on_surface_lod(&self, dir: Vec3, micro_weight: f32) -> Vec3 {
        let d = dir.normalize_or_zero();
        d * self.surface_radius_at_dir_lod(d, micro_weight)
    }

    #[inline]
    pub fn local_point_on_surface(&self, dir: Vec3) -> Vec3 {
        self.local_point_on_surface_lod(dir, 1.0)
    }

    #[inline]
    pub fn surface_normal_at_dir_lod(&self, dir: Vec3, eps: f32, micro_weight: f32) -> Vec3 {
        let d = dir.normalize_or_zero();
        if d.length_squared() < 1e-6 {
            return Vec3::Y;
        }
        let ref_v = if d.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        let t1 = d.cross(ref_v).normalize();
        let t2 = d.cross(t1).normalize();
        let p_u0 = self.local_point_on_surface_lod((d - t1 * eps).normalize(), micro_weight);
        let p_u1 = self.local_point_on_surface_lod((d + t1 * eps).normalize(), micro_weight);
        let p_v0 = self.local_point_on_surface_lod((d - t2 * eps).normalize(), micro_weight);
        let p_v1 = self.local_point_on_surface_lod((d + t2 * eps).normalize(), micro_weight);
        let n = (p_u1 - p_u0).cross(p_v1 - p_v0).normalize_or_zero();
        if n.dot(d) < 0.0 {
            -n
        } else if n.length_squared() > 0.01 {
            n
        } else {
            d
        }
    }

    #[inline]
    pub fn surface_normal_at_dir(&self, dir: Vec3) -> Vec3 {
        self.surface_normal_at_dir_lod(dir, 0.008, 1.0)
    }

    /// Carves a physically shaped impact crater (bowl, central rebound peak, raised rim,
    /// ejecta blanket, molten heat injection, and radial shockwave ring) seamlessly across
    /// all cube faces touched by the angular crater cone.
    pub fn apply_crater_impact(
        &mut self,
        local_dir: Vec3,
        crater_radius_m: f32,
        depth_m: f32,
        thermal_spike_k: f32,
    ) {
        let center_dir = local_dir.normalize_or_zero();
        if center_dir.length_squared() < 1e-6 {
            return;
        }
        let crater_rad = crater_radius_m.max(1.5);
        let angular_r = (crater_rad / self.base_radius_m.max(8.0)).clamp(0.03, 2.2);
        let influence_ang = (angular_r * 2.15).min(PI);
        let cos_limit = influence_ang.cos();
        let depth = depth_m.clamp(0.4, self.base_radius_m * 0.52);

        for face in 0..6 {
            let mut touched = false;
            for iy in 0..self.grid_res {
                let v = (iy as f32 / (self.grid_res - 1) as f32) * 2.0 - 1.0;
                for ix in 0..self.grid_res {
                    let u = (ix as f32 / (self.grid_res - 1) as f32) * 2.0 - 1.0;
                    let dir = cube_face_uv_to_dir(face, u, v);
                    let dot = dir.dot(center_dir).clamp(-1.0, 1.0);
                    if dot < cos_limit {
                        continue;
                    }
                    let ang = dot.acos();
                    let x = ang / angular_r;
                    if x >= 2.15 {
                        continue;
                    }
                    touched = true;
                    let idx = iy * self.grid_res + ix;

                    let delta_h = if x < 0.85 {
                        let bowl = -(1.0 - (x / 0.85).powi(2)) * depth;
                        // Complex central rebound peak for large impacts
                        let peak = if crater_rad > 9.0 && x < 0.28 {
                            (1.0 - (x / 0.28).powi(2)) * depth * 0.34
                        } else {
                            0.0
                        };
                        bowl + peak
                    } else if x < 1.38 {
                        let t = (x - 0.85) / 0.53;
                        let bell = (1.0 - (2.0 * t - 1.0).powi(2)).max(0.0);
                        bell * depth * 0.34
                    } else {
                        let t = 1.0 - ((x - 1.38) / 0.77).clamp(0.0, 1.0);
                        t * t * depth * 0.11
                    };

                    let min_elev = -self.base_radius_m * 0.62;
                    let new_e = (self.faces_elevation[face][idx] + delta_h)
                        .clamp(min_elev, self.base_radius_m * 0.45);
                    self.faces_elevation[face][idx] = new_e;

                    let heat_falloff = if x < 0.95 {
                        (1.0 - x * 0.38).clamp(0.25, 1.0)
                    } else {
                        ((1.0 - ((x - 0.95) / 1.2).clamp(0.0, 1.0)).powi(2)) * 0.62
                    };
                    let injected_t = (self.faces_temp_k[face][idx]
                        + thermal_spike_k * heat_falloff)
                        .min(4800.0);
                    self.faces_temp_k[face][idx] = injected_t;

                    let dmg_add = ((1.0 - x / 2.15).max(0.0)).powf(1.3) * 0.95;
                    self.faces_damage[face][idx] =
                        (self.faces_damage[face][idx] + dmg_add).clamp(0.0, 1.0);
                }
            }
            if touched {
                self.dirty_faces[face] = true;
            }
        }

        let max_ang = (angular_r * 3.8).clamp(0.45, PI);
        self.shockwaves.push(PlanetShockwave {
            origin_dir: center_dir,
            angular_radius: (angular_r * 0.35).max(0.02),
            max_angular_radius: max_ang,
            speed_rad_s: (0.45 + crater_rad * 0.018).clamp(0.45, 1.9),
            intensity: (thermal_spike_k / 2400.0).clamp(0.45, 2.5),
            thermal_k: thermal_spike_k * 0.18,
        });
        if self.shockwaves.len() > 8 {
            self.shockwaves.remove(0);
        }

        self.crater_count = self.crater_count.saturating_add(1);
        self.terrain_revision = self.terrain_revision.wrapping_add(1);
        self.recompute_stats();
    }

    /// Continuously crushes and superheats a wide planetary contact zone during an active
    /// planet-planet collision (`push_rim = true` raises molten walls on the target, while
    /// `push_rim = false` caves in and flattens the crashing impactor's leading face).
    pub fn apply_collision_crush(
        &mut self,
        local_dir: Vec3,
        contact_radius_m: f32,
        crush_depth_m: f32,
        thermal_spike_k: f32,
        push_rim: bool,
    ) {
        let center_dir = local_dir.normalize_or_zero();
        if center_dir.length_squared() < 1e-6 {
            return;
        }
        let ang_r = (contact_radius_m.max(4.0) / self.base_radius_m.max(8.0)).clamp(0.08, 1.85);
        let influence_ang = (ang_r * 1.65).min(PI);
        let cos_limit = influence_ang.cos();
        let depth = crush_depth_m.clamp(0.1, self.base_radius_m * 0.25);

        for face in 0..6 {
            let mut touched = false;
            for iy in 0..self.grid_res {
                let v = (iy as f32 / (self.grid_res - 1) as f32) * 2.0 - 1.0;
                for ix in 0..self.grid_res {
                    let u = (ix as f32 / (self.grid_res - 1) as f32) * 2.0 - 1.0;
                    let dir = cube_face_uv_to_dir(face, u, v);
                    let dot = dir.dot(center_dir).clamp(-1.0, 1.0);
                    if dot < cos_limit {
                        continue;
                    }
                    let x = dot.acos() / ang_r;
                    if x >= 1.65 {
                        continue;
                    }
                    touched = true;
                    let idx = iy * self.grid_res + ix;

                    let delta_h = if x < 0.92 {
                        -(1.0 - (x / 0.92).powi(2)) * depth
                    } else if push_rim {
                        let t = (x - 0.92) / 0.73;
                        let bell = (1.0 - (2.0 * t - 1.0).powi(2)).max(0.0);
                        bell * depth * 0.42
                    } else {
                        -(1.0 - ((x - 0.92) / 0.73).clamp(0.0, 1.0)) * depth * 0.35
                    };

                    let min_elev = -self.base_radius_m * 0.68;
                    self.faces_elevation[face][idx] = (self.faces_elevation[face][idx] + delta_h)
                        .clamp(min_elev, self.base_radius_m * 0.48);

                    let heat_f = (1.0 - x / 1.65).clamp(0.15, 1.0);
                    self.faces_temp_k[face][idx] =
                        (self.faces_temp_k[face][idx] + thermal_spike_k * heat_f).min(4800.0);
                    self.faces_damage[face][idx] =
                        (self.faces_damage[face][idx] + heat_f * 0.35).clamp(0.0, 1.0);
                }
            }
            if touched {
                self.dirty_faces[face] = true;
            }
        }
        self.terrain_revision = self.terrain_revision.wrapping_add(1);
        self.recompute_stats();
    }

    pub fn apply_global_heating(&mut self, delta_k: f32, blast_damage: f32) {
        for face in 0..6 {
            for idx in 0..self.faces_temp_k[face].len() {
                self.faces_temp_k[face][idx] =
                    (self.faces_temp_k[face][idx] + delta_k).clamp(50.0, 4800.0);
                if blast_damage > 0.0 {
                    self.faces_damage[face][idx] =
                        (self.faces_damage[face][idx] + blast_damage).clamp(0.0, 1.0);
                }
            }
            self.dirty_faces[face] = true;
        }
        self.terrain_revision = self.terrain_revision.wrapping_add(1);
        self.recompute_stats();
    }

    pub fn step_thermal_and_shockwaves(&mut self, dt: f32) {
        if dt <= 0.0 {
            return;
        }
        let mut any_visual_change = false;

        // 1. Expand planetary shockwaves & warm surface slightly along front
        if !self.shockwaves.is_empty() {
            any_visual_change = true;
            for sw in &mut self.shockwaves {
                sw.angular_radius += sw.speed_rad_s * dt;
            }
            self.shockwaves
                .retain(|sw| sw.angular_radius < sw.max_angular_radius);
        }

        // 2. Radiative cooling + hot zone thermal diffusion
        let cool_rate = (0.042 * dt).clamp(0.0, 0.35);
        for face in 0..6 {
            let mut face_hot_changed = false;
            for t in &mut self.faces_temp_k[face] {
                let excess = *t - self.ambient_temp_k;
                if excess.abs() > 8.0 {
                    // Faster radiative loss when molten (T^4 feel), gentle taper below 900K
                    let boost = if *t > 1200.0 { 2.2 } else { 1.0 };
                    *t -= excess * cool_rate * boost;
                    face_hot_changed = true;
                }
            }
            if face_hot_changed {
                self.dirty_faces[face] = true;
                any_visual_change = true;
            }
        }

        // 3. Boil off oceans when planet mean or high-heat crust exceeds boiling point (373K)
        if self.ocean_mass_frac > 0.0 && self.mean_temp_k > 373.0 {
            let boil = ((self.mean_temp_k - 373.0) / 1100.0) * dt * 0.28;
            self.ocean_mass_frac = (self.ocean_mass_frac - boil).max(0.0);
            if self.ocean_mass_frac <= 0.001 {
                self.ocean_mass_frac = 0.0;
            }
        }

        if any_visual_change {
            self.terrain_revision = self.terrain_revision.wrapping_add(1);
            self.recompute_stats();
        }
    }

    pub fn recompute_stats(&mut self) {
        let mut max_e = f32::MIN;
        let mut max_t = 0.0_f32;
        let mut sum_t = 0.0_f64;
        let mut count = 0usize;
        for face in 0..6 {
            for (&e, &t) in self.faces_elevation[face]
                .iter()
                .zip(self.faces_temp_k[face].iter())
            {
                max_e = max_e.max(e);
                max_t = max_t.max(t);
                sum_t += t as f64;
                count += 1;
            }
        }
        self.peak_radius_m = (self.base_radius_m + max_e) * (1.0 + self.tidal_stretch * 1.05);
        self.max_temp_k = max_t;
        self.mean_temp_k = if count > 0 {
            (sum_t / count as f64) as f32
        } else {
            self.ambient_temp_k
        };
    }

    /// Analytical bounding-sphere entry + sphere-marched bisection raycast onto the displaced
    /// cube-sphere surface in local planet space. Returns `(distance_m, local_hit, local_normal)`.
    pub fn raycast_surface(
        &self,
        local_origin_m: Vec3,
        local_dir_m: Vec3,
        max_dist_m: f32,
    ) -> Option<(f32, Vec3, Vec3)> {
        let dir = local_dir_m.normalize_or_zero();
        if dir.length_squared() < 1e-4 {
            return None;
        }
        let bound_r = self.peak_radius_m + 3.0;
        let mut t_start = 0.0_f32;
        let o2 = local_origin_m.length_squared();
        let b = local_origin_m.dot(dir);
        let c = o2 - bound_r * bound_r;
        let disc = b * b - c;
        if disc < 0.0 {
            return None;
        }
        let sqrt_disc = disc.sqrt();
        if o2 > bound_r * bound_r {
            let entry = -b - sqrt_disc;
            if entry > max_dist_m {
                return None;
            }
            t_start = entry.max(0.0);
        }
        let t_exit = (-b + sqrt_disc).min(max_dist_m);
        if t_exit <= t_start {
            return None;
        }

        let step_m = (self.base_radius_m * 0.032).clamp(0.45, 2.8);
        let mut t_prev = t_start;
        let mut t = t_start;
        let mut prev_signed = {
            let p = local_origin_m + dir * t;
            let plen = p.length();
            plen - self.surface_radius_at_dir(p / plen.max(1e-5))
        };
        if prev_signed <= 0.0 {
            let hit_dir = local_origin_m.normalize_or_zero();
            let surf_p = hit_dir * self.surface_radius_at_dir(hit_dir);
            return Some((0.0, surf_p, self.surface_normal_at_dir(hit_dir)));
        }

        while t < t_exit {
            t = (t + step_m).min(t_exit);
            let p = local_origin_m + dir * t;
            let plen = p.length();
            let surf_r = self.surface_radius_at_dir(p / plen.max(1e-5));
            let signed = plen - surf_r;
            if signed <= 0.0 {
                // Refine hit with 8 binary bisection steps
                let mut lo = t_prev;
                let mut hi = t;
                for _ in 0..8 {
                    let mid = 0.5 * (lo + hi);
                    let mp = local_origin_m + dir * mid;
                    let mlen = mp.length();
                    let ms = mlen - self.surface_radius_at_dir(mp / mlen.max(1e-5));
                    if ms <= 0.0 {
                        hi = mid;
                    } else {
                        lo = mid;
                    }
                }
                let t_hit = 0.5 * (lo + hi);
                let hit_p = local_origin_m + dir * t_hit;
                let hit_dir = hit_p.normalize_or_zero();
                let exact_p = hit_dir * self.surface_radius_at_dir(hit_dir);
                let nrm = self.surface_normal_at_dir(hit_dir);
                return Some((t_hit, exact_p, nrm));
            }
            t_prev = t;
            let _ = prev_signed;
            prev_signed = signed;
        }
        None
    }
}
