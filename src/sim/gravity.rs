use glam::{DQuat, DVec3, Vec3};

use crate::voxel::block::BlockId;
use crate::voxel::volume::PlanetVoxelVolume;

pub const GRAVITY_G: f64 = 1.0;

#[derive(Clone, Debug)]
pub struct GravitySource {
    pub pos: DVec3,
    pub mass: f64,
    pub min_radius: f64,
}

#[inline]
pub fn compute_gravity_accel(world_pos: DVec3, sources: &[GravitySource], ignore_idx: Option<usize>) -> DVec3 {
    let mut accel = DVec3::ZERO;
    for (idx, src) in sources.iter().enumerate() {
        if ignore_idx == Some(idx) {
            continue;
        }
        let to_body = src.pos - world_pos;
        let dist_sq = to_body.length_squared();
        let min_r_sq = src.min_radius * src.min_radius;
        let clamped_sq = dist_sq.max(min_r_sq);
        let dist = clamped_sq.sqrt();
        if dist > 1e-6 {
            accel += (to_body / dist) * (GRAVITY_G * src.mass / clamped_sq);
        }
    }
    accel
}

#[derive(Clone, Debug)]
pub struct DynamicProp {
    pub pos: DVec3,
    pub vel: DVec3,
    pub rot: DQuat,
    pub ang_vel: Vec3,
    pub block: BlockId,
    pub size: f32,
    pub ttl: f32,
}

impl DynamicProp {
    pub fn step(
        &mut self,
        dt: f64,
        sources: &[GravitySource],
        volumes: &[(usize, DVec3, DQuat, &PlanetVoxelVolume)],
    ) {
        self.ttl -= dt as f32;
        let accel = compute_gravity_accel(self.pos, sources, None);
        self.vel += accel * dt;
        self.pos += self.vel * dt;
        self.rot = DQuat::from_axis_angle(
            self.ang_vel.normalize_or_zero().as_dvec3(),
            (self.ang_vel.length() as f64) * dt,
        ) * self.rot;

        // Collide against the nearest planet's voxel grid in local space
        let mut best_idx = None;
        let mut best_d2 = f64::MAX;
        for (i, (_, b_pos, _, _)) in volumes.iter().enumerate() {
            let d2 = self.pos.distance_squared(*b_pos);
            if d2 < best_d2 {
                best_d2 = d2;
                best_idx = Some(i);
            }
        }
        if let Some(vi) = best_idx {
            let (_, b_pos, b_rot, vol) = volumes[vi];
            let max_r = (vol.peak_radius_m as f64) + 2.0;
            if best_d2 <= max_r * max_r {
                let local_p = (b_rot.inverse() * (self.pos - b_pos)).as_vec3();
                let v_coord = (local_p / vol.voxel_size).round().as_ivec3();
                if vol.get_block(v_coord).is_solid() {
                    let radial = (self.pos - b_pos).normalize_or_zero();
                    let vn = self.vel.dot(radial);
                    if vn < 0.0 {
                        self.vel -= radial * (vn * 1.45);
                        // Apply friction tangential damping
                        let v_rad = radial * self.vel.dot(radial);
                        let v_tan = (self.vel - v_rad) * 0.88;
                        self.vel = v_rad + v_tan;
                    }
                    self.pos += radial * (vol.voxel_size as f64 * 0.65);
                }
            }
        }
    }
}
