pub mod touch;

use glam::{DQuat, DVec3, Vec3};

use crate::sim::solar_system::SolarSystem;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CameraMode {
    PlanetOrbit,
    FreeRoam6Dof,
}

#[derive(Default, Clone, Debug)]
pub struct CameraInput {
    pub forward: f64,
    pub right: f64,
    pub up: f64,
    pub roll: f64,
    pub roll_delta: f32,
    pub boost: bool,
    pub look_delta: [f32; 2],
    pub scroll_delta: f32,
}

pub struct CameraController {
    pub mode: CameraMode,
    pub pos: DVec3,
    pub vel: DVec3,
    pub orient: DQuat,
    pub focus_body: usize,
    pub follow_colonist_id: Option<u64>,
    pub orbit_distance: f64,
    pub orbit_rot: DQuat,
    pub gravity_enabled: bool,
    pub match_velocity_enabled: bool,
    pub matched_body_idx: Option<usize>,
    pub fov_rad: f32,
    pub local_gravity_g: f64,
    pub nearest_body_idx: usize,
    pub nearest_altitude_m: f64,
}

impl Default for CameraController {
    fn default() -> Self {
        Self::new()
    }
}

impl CameraController {
    pub fn new() -> Self {
        let orbit_rot = DQuat::from_euler(glam::EulerRot::YXZ, 0.55, -0.44, 0.0);
        Self {
            mode: CameraMode::PlanetOrbit,
            pos: DVec3::new(210.0, 20.0, 38.0),
            vel: DVec3::ZERO,
            orient: orbit_rot,
            focus_body: 2, // Start orbiting Terra Minor
            follow_colonist_id: None,
            orbit_distance: 215.0,
            orbit_rot,
            gravity_enabled: false,
            match_velocity_enabled: false,
            matched_body_idx: None,
            fov_rad: 50.0_f32.to_radians(),
            local_gravity_g: 0.0,
            nearest_body_idx: 2,
            nearest_altitude_m: 26.0,
        }
    }

    pub fn focus_on_body(&mut self, body_idx: usize, system: &SolarSystem) {
        if let Some(b) = system.bodies.get(body_idx) {
            self.focus_body = body_idx;
            self.follow_colonist_id = None;
            let base_r = b.surface_outer_radius();
            self.orbit_distance = match b.id {
                0 => 520.0,
                _ => (base_r * 2.35).clamp(42.0, 260.0),
            };
            self.mode = CameraMode::PlanetOrbit;
            self.match_velocity_enabled = false;
            self.sync_orbit_pose(system);
        }
    }

    pub fn focus_on_colonist(&mut self, colonist_id: u64, system: &SolarSystem) {
        if let Some(col) = system.colonists.iter().find(|c| c.id == colonist_id && c.alive) {
            self.focus_body = col.body_id;
            self.follow_colonist_id = Some(colonist_id);
            self.orbit_distance = self.orbit_distance.clamp(4.5, 14.0);
            self.mode = CameraMode::PlanetOrbit;
            self.match_velocity_enabled = false;
            self.sync_orbit_pose(system);
        }
    }

    pub fn focus_possessed_colonist(&mut self, colonist_id: u64, system: &SolarSystem) {
        if let Some(col) = system.colonists.iter().find(|c| c.id == colonist_id && c.alive) {
            self.focus_body = col.body_id;
            self.follow_colonist_id = Some(colonist_id);
            self.mode = CameraMode::PlanetOrbit;
            self.match_velocity_enabled = false;
            self.orbit_distance = 5.8;
            if let Some(b) = system.bodies.get(col.body_id) {
                let w_up = (b.rot * col.local_up().as_dvec3()).normalize();
                let w_fwd = (b.rot * col.facing.as_dvec3())
                    .try_normalize()
                    .unwrap_or_else(|| {
                        let rv = if w_up.y.abs() > 0.9 { DVec3::X } else { DVec3::Y };
                        w_up.cross(rv).normalize()
                    });
                let back = (-w_fwd * 0.88 + w_up * 0.44).normalize();
                let right = w_up.cross(back).normalize();
                let cam_up = back.cross(right).normalize();
                self.orbit_rot =
                    DQuat::from_mat3(&glam::DMat3::from_cols(right, cam_up, back)).normalize();
            }
            self.sync_orbit_pose(system);
        }
    }

    pub fn toggle_follow_colonist(&mut self, colonist_id: u64, system: &SolarSystem) {
        if self.follow_colonist_id == Some(colonist_id) {
            self.focus_on_body(self.focus_body, system);
        } else {
            self.focus_on_colonist(colonist_id, system);
        }
    }

    pub fn toggle_mode(&mut self, system: &SolarSystem) {
        match self.mode {
            CameraMode::PlanetOrbit => {
                self.follow_colonist_id = None;
                self.mode = CameraMode::FreeRoam6Dof;
                if let Some(b) = system.bodies.get(self.focus_body) {
                    // Inherit current planet orbital velocity on entry so the world stays right beside you!
                    self.vel = b.vel;
                    self.matched_body_idx = Some(self.focus_body);
                    self.match_velocity_enabled = true;
                }
            }
            CameraMode::FreeRoam6Dof => {
                let nearest = system.dominant_body_index(self.pos);
                self.focus_body = nearest;
                if let Some(b) = system.bodies.get(nearest) {
                    self.orbit_distance =
                        (self.pos.distance(b.pos)).clamp(b.surface_outer_radius() * 1.15, 2200.0);
                    self.orbit_rot = self.orient;
                }
                self.mode = CameraMode::PlanetOrbit;
            }
        }
    }

    pub fn match_nearest_velocity(&mut self, system: &SolarSystem) {
        let idx = if self.focus_body < system.bodies.len() {
            let d_focus = system.bodies[self.focus_body].pos.distance(self.pos);
            let near = system.dominant_body_index(self.pos);
            if d_focus < 360.0 { self.focus_body } else { near }
        } else {
            system.dominant_body_index(self.pos)
        };
        if let Some(b) = system.bodies.get(idx) {
            self.vel = b.vel;
            self.matched_body_idx = Some(idx);
            self.match_velocity_enabled = true;
        }
    }

    pub fn sync_orbit_pose(&mut self, system: &SolarSystem) {
        if let Some(cid) = self.follow_colonist_id {
            if let Some(col) = system.colonists.iter().find(|c| c.id == cid && c.alive) {
                if let Some(b) = system.bodies.get(col.body_id) {
                    let target = b.local_to_world_pos(col.local_pos + col.local_up() * 0.55);
                    let back = self.orbit_rot * DVec3::Z;
                    self.pos = target + back * self.orbit_distance;
                    self.vel = b.vel;
                    self.orient = self.orbit_rot;
                    return;
                }
            }
            self.follow_colonist_id = None;
        }
        if let Some(b) = system.bodies.get(self.focus_body) {
            let back = self.orbit_rot * DVec3::Z;
            self.pos = b.pos + back * self.orbit_distance;
            self.vel = b.vel;
            self.orient = self.orbit_rot;
        }
    }

    pub fn update(&mut self, dt_real: f64, input: &CameraInput, system: &SolarSystem) {
        let dt = dt_real.clamp(0.0, 0.05);

        let possessing = system.possessed_colonist_id.is_some();

        match self.mode {
            CameraMode::PlanetOrbit => {
                if possessing {
                    self.follow_colonist_id = system.possessed_colonist_id;
                }
                if input.look_delta[0].abs() > 1e-4 || input.look_delta[1].abs() > 1e-4 {
                    let sens = 0.0048_f64;
                    let yaw = -(input.look_delta[0] as f64) * sens;
                    let pitch = -(input.look_delta[1] as f64) * sens;
                    let loc_up = self.orbit_rot * DVec3::Y;
                    let loc_right = self.orbit_rot * DVec3::X;
                    self.orbit_rot =
                        (DQuat::from_axis_angle(loc_up, yaw)
                            * DQuat::from_axis_angle(loc_right, pitch)
                            * self.orbit_rot)
                            .normalize();
                }

                // WASD orbits around the world only when NOT driving a possessed colonist
                if !possessing
                    && (input.forward.abs() > 0.01
                        || input.right.abs() > 0.01
                        || input.roll.abs() > 0.01)
                {
                    let rate = 1.35 * dt;
                    let loc_right = self.orbit_rot * DVec3::X;
                    let loc_up = self.orbit_rot * DVec3::Y;
                    let loc_fwd = -(self.orbit_rot * DVec3::Z);
                    let q = DQuat::from_axis_angle(loc_up, -input.right * rate)
                        * DQuat::from_axis_angle(loc_right, input.forward * rate)
                        * DQuat::from_axis_angle(loc_fwd, input.roll * rate * 1.1);
                    self.orbit_rot = (q * self.orbit_rot).normalize();
                }

                // Keep third-person horizon level with the colonist's local planet up while walking on sphere
                if possessing {
                    if let Some(pid) = system.possessed_colonist_id {
                        if let Some(col) = system.colonists.iter().find(|c| c.id == pid && c.alive) {
                            if let Some(b) = system.bodies.get(col.body_id) {
                                let w_up = (b.rot * col.local_up().as_dvec3()).normalize();
                                let back = (self.orbit_rot * DVec3::Z).normalize();
                                let new_right = w_up.cross(back);
                                if new_right.length_squared() > 0.02 {
                                    let r = new_right.normalize();
                                    let u = back.cross(r).normalize();
                                    self.orbit_rot =
                                        DQuat::from_mat3(&glam::DMat3::from_cols(r, u, back))
                                            .normalize();
                                }
                            }
                        }
                    }
                }

                if input.roll_delta.abs() > 1e-4 {
                    let loc_fwd = -(self.orbit_rot * DVec3::Z);
                    self.orbit_rot =
                        (DQuat::from_axis_angle(loc_fwd, input.roll_delta as f64) * self.orbit_rot)
                            .normalize();
                }

                if input.scroll_delta.abs() > 1e-4 {
                    let factor = (1.0 - (input.scroll_delta as f64) * 0.11).clamp(0.75, 1.35);
                    let (min_z, max_z) = if possessing {
                        (3.2, 18.0)
                    } else if self.follow_colonist_id.is_some() {
                        (3.5, 3600.0)
                    } else {
                        (
                            system
                                .bodies
                                .get(self.focus_body)
                                .map_or(18.0, |b| b.surface_outer_radius() + 3.5),
                            3600.0,
                        )
                    };
                    self.orbit_distance = (self.orbit_distance * factor).clamp(min_z, max_z);
                }

                self.sync_orbit_pose(system);
            }
            CameraMode::FreeRoam6Dof => {
                if input.look_delta[0].abs() > 1e-4 || input.look_delta[1].abs() > 1e-4 {
                    let sens = 0.0042_f64;
                    let yaw = -(input.look_delta[0] as f64) * sens;
                    let pitch = -(input.look_delta[1] as f64) * sens;
                    let loc_up = self.orient * DVec3::Y;
                    let loc_right = self.orient * DVec3::X;
                    self.orient =
                        (DQuat::from_axis_angle(loc_up, yaw)
                            * DQuat::from_axis_angle(loc_right, pitch)
                            * self.orient)
                            .normalize();
                }

                if input.roll.abs() > 0.01 {
                    let loc_fwd = -(self.orient * DVec3::Z);
                    let q = DQuat::from_axis_angle(loc_fwd, input.roll * 1.65 * dt);
                    self.orient = (q * self.orient).normalize();
                }
                if input.roll_delta.abs() > 1e-4 {
                    let loc_fwd = -(self.orient * DVec3::Z);
                    self.orient =
                        (DQuat::from_axis_angle(loc_fwd, input.roll_delta as f64) * self.orient)
                            .normalize();
                }

                let fwd = -(self.orient * DVec3::Z);
                let right = self.orient * DVec3::X;
                let up = self.orient * DVec3::Y;
                let thrust_dir = fwd * input.forward + right * input.right + up * input.up;

                let alt_scale = (self.nearest_altitude_m / 25.0).clamp(0.55, 6.0);
                let base_accel = (if input.boost { 125.0 } else { 34.0 }) * alt_scale;
                let has_thrust = thrust_dir.length_squared() > 0.001;
                if has_thrust {
                    self.vel += thrust_dir.normalize() * base_accel * dt;
                }

                // Scroll wheel adjusts forward kick cleanly in free-roam
                if input.scroll_delta.abs() > 1e-4 {
                    self.vel += fwd * (input.scroll_delta as f64) * (if input.boost { 18.0 } else { 6.0 }) * alt_scale;
                }

                if self.gravity_enabled {
                    let grav = system.compute_gravity_at(self.pos);
                    self.vel += grav * dt;
                } else if !has_thrust {
                    // Inertial space-suit damping relative to matched body when match-velocity is active
                    let ref_vel = if self.match_velocity_enabled {
                        self.matched_body_idx
                            .and_then(|idx| system.bodies.get(idx))
                            .map_or(DVec3::ZERO, |b| b.vel)
                    } else {
                        DVec3::ZERO
                    };
                    let rel = self.vel - ref_vel;
                    let damp = (-2.6 * dt).exp();
                    self.vel = ref_vel + rel * damp;
                }

                self.pos += self.vel * dt;

                // Soft surface boundary so camera doesn't clip through planet cores in Free-Roam
                for b in &system.bodies {
                    let offset = self.pos - b.pos;
                    let dist = offset.length();
                    let min_cam_r = if b.id == 0 {
                        (b.base_radius_m as f64) + 8.0
                    } else {
                        let surf = b
                            .voxel_volume
                            .as_ref()
                            .map_or(b.base_radius_m as f64, |v| {
                                v.surface_radius_at_dir(b.world_to_local_dir(offset.normalize_or_zero())) as f64
                            });
                        surf + 1.35
                    };
                    if dist < min_cam_r && dist > 1e-5 {
                        let n = offset / dist;
                        self.pos = b.pos + n * min_cam_r;
                        let vn = self.vel.dot(n);
                        if vn < 0.0 {
                            self.vel -= n * vn;
                        }
                    }
                }
            }
        }

        // Update telemetry
        let grav = system.compute_gravity_at(self.pos);
        self.local_gravity_g = grav.length() / 16.0;
        let near_i = system.dominant_body_index(self.pos);
        self.nearest_body_idx = near_i;
        if let Some(nb) = system.bodies.get(near_i) {
            let surf_r = nb.surface_outer_radius();
            self.nearest_altitude_m = (self.pos.distance(nb.pos) - surf_r).max(0.0);
        }
    }

    pub fn screen_ray(&self, screen_pos: [f32; 2], viewport: [f32; 2]) -> (DVec3, DVec3) {
        let w = viewport[0].max(1.0);
        let h = viewport[1].max(1.0);
        let ndc_x = (2.0 * screen_pos[0] / w) - 1.0;
        let ndc_y = 1.0 - (2.0 * screen_pos[1] / h);
        let aspect = w / h;
        let tan_half_fov = (self.fov_rad * 0.5).tan();
        let view_dir = Vec3::new(ndc_x * aspect * tan_half_fov, ndc_y * tan_half_fov, -1.0).normalize();
        let world_dir = (self.orient * view_dir.as_dvec3()).normalize();
        (self.pos, world_dir)
    }
}
