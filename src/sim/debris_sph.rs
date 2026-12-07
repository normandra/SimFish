use std::collections::HashMap;

use glam::{DQuat, DVec3, IVec3, Vec3};

use crate::planet::CubeSpherePlanet;
use crate::sim::gravity::{compute_gravity_accel, GRAVITY_G, GravitySource};

#[derive(Clone, Debug)]
pub struct DebrisParticle {
    pub pos: DVec3,
    pub vel: DVec3,
    pub rot: DQuat,
    pub ang_vel: Vec3,
    pub mass: f64,
    pub radius: f32,
    pub temp_k: f32,
    pub base_color: [f32; 3],
    pub age: f32,
    pub max_age: f32,
    pub source_body_id: usize,
    pub is_molten: bool,
    pub is_impactor: bool,
}

#[derive(Clone, Debug)]
pub struct DebrisImpactEvent {
    pub body_id: usize,
    pub local_dir: Vec3,
    pub world_pos: DVec3,
    pub world_normal: DVec3,
    pub impact_vel: DVec3,
    pub impact_speed: f32,
    pub mass: f64,
    pub radius: f32,
    pub temp_k: f32,
    pub is_impactor: bool,
}

pub struct BodyCollider<'a> {
    pub id: usize,
    pub pos: DVec3,
    pub vel: DVec3,
    pub rot: DQuat,
    pub radius_m: f32,
    pub planet: Option<&'a CubeSpherePlanet>,
}

/// Integrates all debris/SPH particles under N-body gravity, short-range spatial-hash
/// SPH pressure repulsion + viscosity + mutual self-gravity clumping, radiative cooling,
/// and exact surface collision detection against all celestial bodies.
pub fn step_debris_sph(
    particles: &mut Vec<DebrisParticle>,
    dt: f64,
    sources: &[GravitySource],
    colliders: &[BodyCollider<'_>],
    max_particles: usize,
) -> Vec<DebrisImpactEvent> {
    if particles.is_empty() || dt <= 0.0 {
        return Vec::new();
    }
    if particles.len() > max_particles {
        particles.drain(0..(particles.len() - max_particles));
    }

    let dt_f32 = dt as f32;
    let n = particles.len();

    // 1. Spatial-hash neighborhood acceleration (SPH pressure + viscosity + soft self-gravity)
    let cell_size = 18.0_f64;
    let inv_cell = 1.0 / cell_size;
    let mut grid: HashMap<IVec3, Vec<usize>> = HashMap::with_capacity(n);
    for (idx, p) in particles.iter().enumerate() {
        let cell = IVec3::new(
            (p.pos.x * inv_cell).floor() as i32,
            (p.pos.y * inv_cell).floor() as i32,
            (p.pos.z * inv_cell).floor() as i32,
        );
        grid.entry(cell).or_default().push(idx);
    }

    let mut sph_acc = vec![DVec3::ZERO; n];
    for (i, pi) in particles.iter().enumerate() {
        let c = IVec3::new(
            (pi.pos.x * inv_cell).floor() as i32,
            (pi.pos.y * inv_cell).floor() as i32,
            (pi.pos.z * inv_cell).floor() as i32,
        );
        let mut a = DVec3::ZERO;
        let mut checked = 0usize;
        for dz in -1..=1 {
            for dy in -1..=1 {
                for dx in -1..=1 {
                    let nc = c + IVec3::new(dx, dy, dz);
                    let Some(bucket) = grid.get(&nc) else {
                        continue;
                    };
                    for &j in bucket {
                        if i == j {
                            continue;
                        }
                        if checked > 24 {
                            break;
                        }
                        checked += 1;
                        let pj = &particles[j];
                        let diff = pj.pos - pi.pos;
                        let d2 = diff.length_squared();
                        let h = ((pi.radius + pj.radius) as f64 * 2.4).max(3.5);
                        if d2 < 1e-6 || d2 > (cell_size * cell_size) {
                            continue;
                        }
                        let d = d2.sqrt();
                        let dir = diff / d;
                        if d < h {
                            // Short-range SPH cubic-like repulsion + XSPH viscosity
                            let q = 1.0 - (d / h);
                            let rep = 95.0 * q * q;
                            a -= dir * rep;
                            let rel_v = pj.vel - pi.vel;
                            a += rel_v * (1.8 * q);
                        } else {
                            // Weak local self-gravity clumps orbital rings gently
                            a += dir * (GRAVITY_G * pj.mass / d2.max(9.0)) * 2.5;
                        }
                    }
                }
            }
        }
        sph_acc[i] = a;
    }

    // 2. Integrate velocity, position, spin, thermal cooling, and planet collisions
    let mut impacts = Vec::new();
    let mut keep = Vec::with_capacity(n);

    for (i, mut p) in particles.drain(..).enumerate() {
        p.age += dt_f32;
        if p.age >= p.max_age {
            continue;
        }

        let grav = compute_gravity_accel(p.pos, sources, None);
        let total_acc = grav + sph_acc[i];
        p.vel += total_acc * dt;
        p.pos += p.vel * dt;

        let ang_len = p.ang_vel.length();
        if ang_len > 1e-4 {
            p.rot = DQuat::from_axis_angle(
                (p.ang_vel / ang_len).as_dvec3(),
                (ang_len * dt_f32) as f64,
            ) * p.rot;
        }

        // Radiative cooling toward deep space (~180K)
        if p.temp_k > 220.0 {
            let cool = (p.temp_k - 220.0) * (0.08 * dt_f32).clamp(0.0, 0.3);
            p.temp_k -= cool;
        }

        // Check surface impact against closest celestial body
        let mut hit_body: Option<DebrisImpactEvent> = None;
        for col in colliders {
            let max_bound = col
                .planet
                .map_or(col.radius_m as f64, |pl| pl.peak_radius_m as f64)
                + (p.radius as f64)
                + 2.0;
            let rel = p.pos - col.pos;
            let dist = rel.length();
            if dist > max_bound {
                continue;
            }
            let world_dir = if dist > 1e-4 {
                rel / dist
            } else {
                DVec3::Y
            };
            let local_dir = (col.rot.inverse() * world_dir).as_vec3().normalize_or_zero();
            let surf_r = col.planet.map_or(col.radius_m as f64, |pl| {
                pl.surface_radius_at_dir(local_dir) as f64
            });
            if dist <= surf_r + (p.radius as f64 * 0.45) {
                let rel_vel = p.vel - col.vel;
                let impact_speed = rel_vel.length() as f32;
                let world_nrm = col.planet.map_or(world_dir, |pl| {
                    col.rot * pl.surface_normal_at_dir(local_dir).as_dvec3()
                });
                hit_body = Some(DebrisImpactEvent {
                    body_id: col.id,
                    local_dir,
                    world_pos: col.pos + world_dir * surf_r,
                    world_normal: world_nrm.normalize_or_zero(),
                    impact_vel: rel_vel,
                    impact_speed,
                    mass: p.mass,
                    radius: p.radius,
                    temp_k: p.temp_k,
                    is_impactor: p.is_impactor,
                });
                break;
            }
        }

        if let Some(ev) = hit_body {
            impacts.push(ev);
        } else {
            keep.push(p);
        }
    }

    *particles = keep;
    impacts
}

/// Detects a dense, gravitationally bound debris clump orbiting outside its host planet
/// that has accumulated enough fragments (`>= 24`) to coalesce into a new natural moon.
pub fn detect_coalescing_moon_cluster(
    particles: &[DebrisParticle],
    colliders: &[BodyCollider<'_>],
) -> Option<(usize, DVec3, DVec3, f64, f32, Vec<usize>)> {
    if particles.len() < 26 {
        return None;
    }
    let cell_size = 24.0_f64;
    let inv = 1.0 / cell_size;
    let mut cells: HashMap<IVec3, Vec<usize>> = HashMap::new();
    for (i, p) in particles.iter().enumerate() {
        if p.age < 2.2 {
            continue;
        }
        let key = IVec3::new(
            (p.pos.x * inv).floor() as i32,
            (p.pos.y * inv).floor() as i32,
            (p.pos.z * inv).floor() as i32,
        );
        cells.entry(key).or_default().push(i);
    }

    for indices in cells.values() {
        if indices.len() < 24 {
            continue;
        }
        let mut total_m = 0.0_f64;
        let mut pos_sum = DVec3::ZERO;
        let mut vel_sum = DVec3::ZERO;
        for &i in indices {
            let p = &particles[i];
            total_m += p.mass;
            pos_sum += p.pos * p.mass;
            vel_sum += p.vel * p.mass;
        }
        if total_m <= 1e-3 {
            continue;
        }
        let com_pos = pos_sum / total_m;
        let com_vel = vel_sum / total_m;

        // Require safe clearance outside every planet's surface so moons don't spawn intersecting
        let mut safe_host: Option<(usize, f64)> = None;
        let mut valid = true;
        for col in colliders {
            let d = com_pos.distance(col.pos);
            let min_clear = (col.radius_m as f64) * 1.48;
            if d < min_clear {
                valid = false;
                break;
            }
            if safe_host.map_or(true, |(_, bd)| d < bd) {
                safe_host = Some((col.id, d));
            }
        }
        if !valid {
            continue;
        }
        if let Some((host_id, _)) = safe_host {
            let moon_r = (total_m.cbrt() * 3.8).clamp(9.0, 26.0) as f32;
            return Some((host_id, com_pos, com_vel, total_m, moon_r, indices.clone()));
        }
    }
    None
}
