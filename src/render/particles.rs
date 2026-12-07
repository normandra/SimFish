use bytemuck::{Pod, Zeroable};
use glam::{DVec3, Vec3};

use crate::sim::solar_system::SolarSystem;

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
}

impl ParticleSystem {
    pub fn new(max_particles: usize) -> Self {
        Self {
            particles: Vec::with_capacity(max_particles.min(1024)),
            max_particles: max_particles.max(64),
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
            let ring_mix = if i % 3 == 0 { 0.35 } else { 0.85 };
            let v = (up * (1.15 - ring_mix * 0.4) + (t1 * ang.cos() + t2 * ang.sin()) * ring_mix)
                .normalize_or_zero()
                * (speed * (0.45 + (i % 5) as f32 * 0.16));
            self.particles.push(Particle {
                world_pos: center,
                vel: v,
                color: base_color,
                size: size * (0.75 + (i % 4) as f32 * 0.18),
                age: 0.0,
                max_age,
            });
        }
    }

    /// Consumes pending impact/bomb flash events from `SolarSystem` and advances active billboards.
    pub fn step(&mut self, system: &mut SolarSystem, dt: f32) {
        for flash in system.pending_flashes.drain(..) {
            self.spawn_burst(
                flash.world_pos,
                flash.world_normal.as_vec3(),
                flash.color,
                flash.particle_count,
                flash.size,
                flash.lifetime,
                flash.base_speed,
            );
        }

        for p in &mut self.particles {
            p.age += dt;
            p.world_pos += (p.vel * dt).as_dvec3();
        }
        self.particles.retain(|p| p.age < p.max_age);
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
            let s = p.size * (1.0 + 0.45 * t);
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
