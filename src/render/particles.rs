use bytemuck::{Pod, Zeroable};
use glam::{DVec3, Vec3};

use crate::sim::flora::FloraHealth;
use crate::sim::solar_system::{BodyKind, SolarSystem};
use crate::sim::weather::StormKind;

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct ParticleVertex {
    pub pos: [f32; 3],
    pub color: [f32; 4],
    pub uv: [f32; 2],
}

#[derive(Clone, Debug)]
pub struct Particle {
    pub world_pos: DVec3,
    pub vel: Vec3,
    pub color: [f32; 4],
    pub size: f32,
    pub age: f32,
    pub max_age: f32,
}

#[derive(Default)]
pub struct ParticleSystem {
    pub particles: Vec<Particle>,
    max_particles: usize,
    spawn_accum: f32,
}

impl ParticleSystem {
    pub fn new(max_particles: usize) -> Self {
        Self {
            particles: Vec::with_capacity(max_particles.min(1024)),
            max_particles: max_particles.max(64),
            spawn_accum: 0.0,
        }
    }

    pub fn spawn_burst(
        &mut self,
        center: DVec3,
        outward: Vec3,
        base_color: [f32; 4],
        count: usize,
        size: f32,
        max_age: f32,
        speed: f32,
    ) {
        let up = outward.normalize_or_zero();
        let ref_v = if up.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        let t1 = up.cross(ref_v).normalize_or_zero();
        let t2 = up.cross(t1).normalize_or_zero();

        for i in 0..count {
            if self.particles.len() >= self.max_particles {
                self.particles.remove(0);
            }
            let ang = (i as f32 / count.max(1) as f32) * std::f32::consts::TAU;
            let v = (up * 0.85 + (t1 * ang.cos() + t2 * ang.sin()) * 0.65).normalize_or_zero()
                * speed;
            self.particles.push(Particle {
                world_pos: center,
                vel: v,
                color: base_color,
                size,
                age: 0.0,
                max_age,
            });
        }
    }

    /// Advances active VFX particles and emits subtle ambient embers, weather precipitation,
    /// and solar corona sparkles around active worlds.
    pub fn step(&mut self, system: &SolarSystem, dt: f32) {
        for p in &mut self.particles {
            p.age += dt;
            p.world_pos += (p.vel * dt).as_dvec3();
        }
        self.particles.retain(|p| p.age < p.max_age);

        self.spawn_accum += dt;
        if self.spawn_accum < 0.09 {
            return;
        }
        self.spawn_accum = 0.0;

        // Campfire embers rising along planet local normal
        for s in system.structures.iter().take(16) {
            if s.kind == crate::sim::colonist::StructureKind::Campfire {
                if let Some(b) = system.bodies.get(s.body_id) {
                    let wp = b.local_to_world_pos(s.local_pos + s.normal * 0.45);
                    let w_up = (b.rot * s.normal.as_dvec3()).as_vec3().normalize_or_zero();
                    let jitter = ((system.sim_time * 7.3 + s.id as f64).sin() as f32) * 0.35;
                    self.spawn_burst(
                        wp,
                        w_up + Vec3::new(jitter, 0.2, -jitter),
                        [1.0, 0.64, 0.18, 0.85],
                        1,
                        0.12,
                        1.2,
                        1.1,
                    );
                }
            }
        }

        // Precipitation drops/snowflakes inside planetary StormFronts
        for (idx, st) in system.weather.storms.iter().enumerate() {
            if let Some(b) = system.bodies.get(st.body_id) {
                if b.kind == BodyKind::Star {
                    continue;
                }
                let r = b.base_radius_m + (b.base_radius_m * 0.17).max(4.0);
                let phase = ((system.sim_time * 3.7 + idx as f64 * 1.9).sin() as f32) * 0.22;
                let n = st.dir;
                let ref_v = if n.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
                let t1 = n.cross(ref_v).normalize();
                let drop_dir = (n + t1 * phase).normalize();
                let wp = b.local_to_world_pos(drop_dir * r);
                let inward = -(b.rot * drop_dir.as_dvec3()).as_vec3().normalize_or_zero();
                let col = match st.kind {
                    StormKind::Rain => [0.58, 0.78, 0.98, 0.68],
                    StormKind::Blizzard => [0.94, 0.97, 1.0, 0.80],
                    StormKind::DustStorm => [0.88, 0.60, 0.34, 0.60],
                    StormKind::AshSquall => [0.68, 0.42, 0.26, 0.62],
                };
                self.spawn_burst(wp, inward, col, 1, 0.14, 0.85, 2.8);
            }
        }

        // Thriving bloom pollen / ember dust hint if pool has spare capacity
        if self.particles.len() < 120 {
            if let Some(fl) = system
                .flora
                .iter()
                .find(|f| f.health == FloraHealth::Thriving)
            {
                if let Some(b) = system.bodies.get(fl.body_id) {
                    let wp = b.local_to_world_pos(fl.local_pos + fl.normal * 0.9);
                    let w_up = (b.rot * fl.normal.as_dvec3()).as_vec3().normalize_or_zero();
                    self.spawn_burst(wp, w_up, [0.54, 0.92, 0.46, 0.55], 1, 0.08, 1.1, 0.45);
                }
            }
        }
    }

    pub fn build_billboard_vertices(
        &self,
        cam_pos: DVec3,
        cam_right: Vec3,
        cam_up: Vec3,
    ) -> (Vec<ParticleVertex>, Vec<u32>) {
        let mut verts = Vec::with_capacity(self.particles.len() * 4);
        let mut idx = Vec::with_capacity(self.particles.len() * 6);
        for p in &self.particles {
            let t = (p.age / p.max_age.max(0.01)).clamp(0.0, 1.0);
            let alpha = p.color[3] * (1.0 - t);
            let rel = (p.world_pos - cam_pos).as_vec3();
            let s = p.size * (1.0 - 0.35 * t);
            let col = [p.color[0], p.color[1], p.color[2], alpha];
            let base = verts.len() as u32;
            let r = cam_right * s;
            let u = cam_up * s;
            verts.push(ParticleVertex {
                pos: (rel - r - u).to_array(),
                color: col,
                uv: [0.0, 0.0],
            });
            verts.push(ParticleVertex {
                pos: (rel + r - u).to_array(),
                color: col,
                uv: [1.0, 0.0],
            });
            verts.push(ParticleVertex {
                pos: (rel + r + u).to_array(),
                color: col,
                uv: [1.0, 1.0],
            });
            verts.push(ParticleVertex {
                pos: (rel - r + u).to_array(),
                color: col,
                uv: [0.0, 1.0],
            });
            idx.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
        }
        (verts, idx)
    }
}
