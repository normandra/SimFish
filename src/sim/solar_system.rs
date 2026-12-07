use std::collections::VecDeque;

use glam::{DQuat, DVec3, Vec3};

use crate::planet::{CubeSpherePlanet, PlanetArchetype};
use crate::sim::debris_sph::{
    detect_coalescing_moon_cluster, step_debris_sph, BodyCollider, DebrisImpactEvent,
    DebrisParticle,
};
use crate::sim::gravity::{compute_gravity_accel, compute_tidal_stretch, GravitySource, GRAVITY_G};
use crate::sim::world_config::WorldGenConfig;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BodyKind {
    Star,
    Planet,
    Moon,
    RoguePlanet,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BombKind {
    Thermonuclear,
    GiantPlanetCracker,
}

impl BombKind {
    pub fn label(self) -> &'static str {
        match self {
            BombKind::Thermonuclear => "Fusion Warhead",
            BombKind::GiantPlanetCracker => "Antimatter Planet-Cracker",
        }
    }
}

pub struct CelestialBody {
    pub id: usize,
    pub name: String,
    pub subtitle: &'static str,
    pub kind: BodyKind,
    pub parent_id: Option<usize>,
    pub alive: bool,
    pub pos: DVec3,
    pub vel: DVec3,
    pub acc: DVec3,
    pub rot: DQuat,
    pub spin_axis: DVec3,
    pub spin_rate: f64,
    pub mass: f64,
    pub initial_mass: f64,
    pub base_radius_m: f32,
    pub atmosphere_color: [f32; 4],
    pub planet: Option<CubeSpherePlanet>,
    pub roche_stress: f32,
    pub colliding_timer: f32,
    pub trail: VecDeque<DVec3>,
    trail_accum: f64,
}

impl CelestialBody {
    pub fn surface_outer_radius(&self) -> f64 {
        match &self.planet {
            Some(p) => p.peak_radius_m as f64,
            None => self.base_radius_m as f64,
        }
    }

    pub fn world_to_local_dir(&self, world_dir: DVec3) -> Vec3 {
        (self.rot.inverse() * world_dir).as_vec3().normalize_or_zero()
    }

    pub fn world_to_local_pos(&self, world_pos: DVec3) -> Vec3 {
        (self.rot.inverse() * (world_pos - self.pos)).as_vec3()
    }

    pub fn local_to_world_pos(&self, local_pos: Vec3) -> DVec3 {
        self.pos + (self.rot * local_pos.as_dvec3())
    }
}

#[derive(Clone, Debug)]
pub struct SurfaceHit {
    pub body_id: usize,
    pub world_pos: DVec3,
    pub world_normal: DVec3,
    pub local_dir: Vec3,
    pub distance: f64,
}

#[derive(Clone, Debug)]
pub struct ExplosionFlash {
    pub world_pos: DVec3,
    pub world_normal: DVec3,
    pub color: [f32; 4],
    pub particle_count: usize,
    pub base_speed: f32,
    pub size: f32,
    pub lifetime: f32,
}

pub struct SolarSystem {
    pub config: WorldGenConfig,
    pub bodies: Vec<CelestialBody>,
    pub debris: Vec<DebrisParticle>,
    pub pending_flashes: Vec<ExplosionFlash>,
    pub recent_events: VecDeque<String>,
    pub sim_time: f64,
    pub bomb_yield_scale: f32,
    pub projectile_speed_scale: f32,
    next_moon_seq: u32,
}

impl SolarSystem {
    pub fn new(config: WorldGenConfig) -> Self {
        let sc = config.planet_scale.clamp(0.65, 1.45);
        let sun_mass = 220_000.0;
        let mut bodies = Vec::new();

        // 0. Helios (central star)
        bodies.push(CelestialBody {
            id: 0,
            name: "Helios".to_string(),
            subtitle: "G2V Main-Sequence Star",
            kind: BodyKind::Star,
            parent_id: None,
            alive: true,
            pos: DVec3::ZERO,
            vel: DVec3::ZERO,
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::Y,
            spin_rate: 0.04,
            mass: sun_mass,
            initial_mass: sun_mass,
            base_radius_m: 118.0,
            atmosphere_color: [1.0, 0.72, 0.24, 1.0],
            planet: None,
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });

        let circular_speed = |r: f64| (GRAVITY_G * sun_mass / r).sqrt();

        // 1. Dune — close-in terraced red sandstone canyon planet
        let r1 = 620.0;
        let v1 = circular_speed(r1);
        let p1_pos = DVec3::new(r1 * 0.48, 0.0, -r1 * 0.877);
        let p1_vel = DVec3::new(0.877 * v1, 0.0, 0.48 * v1);
        let p1_r = (56.0 * sc).clamp(32.0, 96.0);
        bodies.push(CelestialBody {
            id: 1,
            name: "Dune".to_string(),
            subtitle: "Tectonic Desert World",
            kind: BodyKind::Planet,
            parent_id: Some(0),
            alive: true,
            pos: p1_pos,
            vel: p1_vel,
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(0.06, 0.998, 0.0).normalize(),
            spin_rate: 0.055,
            mass: 320.0,
            initial_mass: 320.0,
            base_radius_m: p1_r,
            atmosphere_color: [0.95, 0.62, 0.34, 0.56],
            planet: Some(CubeSpherePlanet::generate(
                PlanetArchetype::Desert,
                p1_r,
                &config,
                101,
            )),
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });

        // 2. Terra Minor — flagship habitable planet with smooth mountain ranges, continents & ocean
        let r2 = 1220.0;
        let v2 = circular_speed(r2);
        let p2_pos = DVec3::new(r2, 0.0, 0.0);
        let p2_vel = DVec3::new(0.0, 0.0, -v2);
        let p2_r = (95.0 * sc).clamp(55.0, 145.0);
        let p2_mass = 980.0;
        bodies.push(CelestialBody {
            id: 2,
            name: "Terra Minor".to_string(),
            subtitle: "Temperate Ocean & Ridge World",
            kind: BodyKind::Planet,
            parent_id: Some(0),
            alive: true,
            pos: p2_pos,
            vel: p2_vel,
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(0.11, 0.994, 0.0).normalize(),
            spin_rate: 0.036,
            mass: p2_mass,
            initial_mass: p2_mass,
            base_radius_m: p2_r,
            atmosphere_color: [0.38, 0.72, 1.0, 0.78],
            planet: Some(CubeSpherePlanet::generate(
                PlanetArchetype::Temperate,
                p2_r,
                &config,
                202,
            )),
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });

        // 3. Ember — volcanic moon orbiting Terra Minor (prograde mutual N-body)
        let moon_orbit_r = (p2_r as f64) * 2.55;
        let moon_v = (GRAVITY_G * p2_mass / moon_orbit_r).sqrt();
        let moon_r = (26.0 * sc).clamp(16.0, 42.0);
        bodies.push(CelestialBody {
            id: 3,
            name: "Ember".to_string(),
            subtitle: "Volcanic Moon of Terra",
            kind: BodyKind::Moon,
            parent_id: Some(2),
            alive: true,
            pos: p2_pos + DVec3::new(0.0, 14.0, moon_orbit_r),
            vel: p2_vel + DVec3::new(moon_v, 0.0, 0.0),
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::Y,
            spin_rate: 0.09,
            mass: 48.0,
            initial_mass: 48.0,
            base_radius_m: moon_r,
            atmosphere_color: [0.98, 0.42, 0.16, 0.58],
            planet: Some(CubeSpherePlanet::generate(
                PlanetArchetype::Volcanic,
                moon_r,
                &config,
                303,
            )),
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });

        // 4. Rime — outer icy giant spires planet
        let r4 = 1860.0;
        let v4 = circular_speed(r4);
        let p4_pos = DVec3::new(-r4 * 0.65, 22.0, r4 * 0.76);
        let p4_vel = DVec3::new(-0.76 * v4, 0.0, -0.65 * v4);
        let p4_r = (72.0 * sc).clamp(44.0, 115.0);
        bodies.push(CelestialBody {
            id: 4,
            name: "Rime".to_string(),
            subtitle: "Cryogenic Ice-Spire World",
            kind: BodyKind::Planet,
            parent_id: Some(0),
            alive: true,
            pos: p4_pos,
            vel: p4_vel,
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(-0.14, 0.99, 0.0).normalize(),
            spin_rate: 0.048,
            mass: 540.0,
            initial_mass: 540.0,
            base_radius_m: p4_r,
            atmosphere_color: [0.62, 0.88, 1.0, 0.65],
            planet: Some(CubeSpherePlanet::generate(
                PlanetArchetype::Glacial,
                p4_r,
                &config,
                404,
            )),
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });

        let mut sys = Self {
            config,
            bodies,
            debris: Vec::with_capacity(512),
            pending_flashes: Vec::new(),
            recent_events: VecDeque::from(["Solar system initialized — Cube-Sphere N-Body Physics Ready".to_string()]),
            sim_time: 0.0,
            bomb_yield_scale: 1.0,
            projectile_speed_scale: 1.0,
            next_moon_seq: 1,
        };
        sys.recompute_body_accelerations();
        sys
    }

    pub fn push_event(&mut self, msg: impl Into<String>) {
        self.recent_events.push_front(msg.into());
        while self.recent_events.len() > 6 {
            self.recent_events.pop_back();
        }
    }

    pub fn dominant_body_index(&self, world_pos: DVec3) -> usize {
        let mut best_i = 0usize;
        let mut best_pull = -1.0_f64;
        for (i, b) in self.bodies.iter().enumerate() {
            if !b.alive {
                continue;
            }
            let d2 = b.pos.distance_squared(world_pos).max((b.base_radius_m as f64).powi(2));
            let pull = b.mass / d2;
            if pull > best_pull {
                best_pull = pull;
                best_i = i;
            }
        }
        best_i
    }

    pub fn compute_gravity_at(&self, world_pos: DVec3) -> DVec3 {
        let sources: Vec<GravitySource> = self
            .bodies
            .iter()
            .filter(|b| b.alive)
            .map(|b| GravitySource {
                body_id: b.id,
                pos: b.pos,
                mass: b.mass,
                min_radius: (b.base_radius_m as f64 * 0.85).max(8.0),
            })
            .collect();
        compute_gravity_accel(world_pos, &sources, None)
    }

    pub fn gravity_sources(&self) -> Vec<GravitySource> {
        self.bodies
            .iter()
            .filter(|b| b.alive)
            .map(|b| GravitySource {
                body_id: b.id,
                pos: b.pos,
                mass: b.mass,
                min_radius: (b.base_radius_m as f64 * 0.82).max(6.0),
            })
            .collect()
    }

    fn recompute_body_accelerations(&mut self) {
        let sources = self.gravity_sources();
        for b in &mut self.bodies {
            if !b.alive {
                b.acc = DVec3::ZERO;
                continue;
            }
            // Keep star anchored smoothly near origin to preserve solar reference frame clarity
            if b.kind == BodyKind::Star {
                b.acc = DVec3::ZERO;
            } else {
                b.acc = compute_gravity_accel(b.pos, &sources, Some(b.id));
            }
        }
    }

    pub fn raycast_planets(&self, origin: DVec3, dir: DVec3, max_dist: f64) -> Option<SurfaceHit> {
        let n_dir = dir.normalize_or_zero();
        if n_dir.length_squared() < 1e-4 {
            return None;
        }
        let mut best: Option<SurfaceHit> = None;
        for b in &self.bodies {
            if !b.alive {
                continue;
            }
            let Some(pl) = &b.planet else {
                continue;
            };
            let local_origin = b.world_to_local_pos(origin);
            let local_dir = b.world_to_local_dir(n_dir);
            if let Some((dist, local_hit, local_nrm)) =
                pl.raycast_surface(local_origin, local_dir, max_dist as f32)
            {
                let d64 = dist as f64;
                if best.as_ref().map_or(true, |cur| d64 < cur.distance) {
                    best = Some(SurfaceHit {
                        body_id: b.id,
                        world_pos: b.local_to_world_pos(local_hit),
                        world_normal: (b.rot * local_nrm.as_dvec3()).normalize_or_zero(),
                        local_dir: local_hit.normalize_or_zero(),
                        distance: d64,
                    });
                }
            }
        }
        best
    }

    /// Detonates a nuclear or planet-cracker bomb at `local_dir` on `body_id`, carving a real
    /// crater + rim + molten lava pool + expanding shockwave + orbital ballistic ejecta!
    pub fn detonate_bomb(&mut self, body_id: usize, local_dir: Vec3, bomb: BombKind) -> bool {
        let scale = self.bomb_yield_scale.clamp(0.4, 3.0);
        let Some(b) = self.bodies.iter_mut().find(|b| b.id == body_id && b.alive) else {
            return false;
        };
        let Some(pl) = b.planet.as_mut() else {
            return false;
        };

        let (rad_frac, depth_frac, heat_k, frag_count, eject_speed) = match bomb {
            BombKind::Thermonuclear => (0.14 * scale, 0.075 * scale, 2200.0 * scale, 18usize, 14.0),
            BombKind::GiantPlanetCracker => {
                (0.32 * scale, 0.18 * scale, 4100.0 * scale, 44usize, 26.0)
            }
        };

        let crater_r = (b.base_radius_m * rad_frac).clamp(5.0, b.base_radius_m * 0.75);
        let depth = (b.base_radius_m * depth_frac).clamp(2.5, b.base_radius_m * 0.42);
        pl.apply_crater_impact(local_dir, crater_r, depth, heat_k);

        let hit_local = pl.local_point_on_surface(local_dir);
        let world_pos = b.local_to_world_pos(hit_local);
        let world_nrm = (b.rot * local_dir.as_dvec3()).normalize_or_zero();
        let body_vel = b.vel;
        // Recoil impulse on planet inversely proportional to mass
        b.vel -= world_nrm * ((crater_r as f64 * 0.35) / b.mass.max(20.0));
        let b_id = b.id;
        let b_name = b.name.clone();

        // Spawn explosion flash
        self.pending_flashes.push(ExplosionFlash {
            world_pos,
            world_normal: world_nrm,
            color: match bomb {
                BombKind::Thermonuclear => [1.0, 0.68, 0.22, 0.98],
                BombKind::GiantPlanetCracker => [1.0, 0.38, 0.82, 1.0],
            },
            particle_count: frag_count + 14,
            base_speed: eject_speed * 0.8,
            size: (crater_r * 0.22).clamp(0.8, 7.5),
            lifetime: 1.35,
        });

        // Spawn ballistic incandescent ejecta particles
        let ref_v = if world_nrm.y.abs() > 0.9 { DVec3::X } else { DVec3::Y };
        let t1 = world_nrm.cross(ref_v).normalize();
        let t2 = world_nrm.cross(t1).normalize();
        for i in 0..frag_count {
            let h1 = ((i as f32 * 0.618_034 + self.sim_time as f32 * 1.7).fract()).abs();
            let h2 = (((i + 3) as f32 * 0.381_966).fract()).abs();
            let phi = h1 * std::f32::consts::TAU;
            let spread = 0.22 + h2 * 0.95;
            let cone_dir = (world_nrm + (t1 * (phi.cos() as f64) + t2 * (phi.sin() as f64)) * (spread as f64))
                .normalize();
            let spd = (eject_speed as f64) * (0.55 + h1 as f64 * 1.15) * (scale as f64);
            self.debris.push(DebrisParticle {
                pos: world_pos + world_nrm * (1.2 + (i % 3) as f64 * 0.6),
                vel: body_vel + cone_dir * spd,
                rot: DQuat::IDENTITY,
                ang_vel: Vec3::new((h1 - 0.5) * 6.0, (h2 - 0.5) * 6.0, (h1 * h2 - 0.25) * 6.0),
                mass: 0.18 * (scale as f64),
                radius: (0.65 + h2 * 1.45) * (crater_r * 0.045).clamp(0.5, 2.2),
                temp_k: (2100.0 + h1 * 1800.0).min(4500.0),
                base_color: [0.36, 0.28, 0.22],
                age: 0.0,
                max_age: 26.0,
                source_body_id: b_id,
                is_molten: true,
                is_impactor: false,
            });
        }

        self.push_event(format!(
            "{} hit {} (crater Ø {:.0}m)",
            bomb.label(),
            b_name,
            crater_r * 2.0
        ));
        true
    }

    pub fn launch_asteroid(&mut self, origin: DVec3, dir: DVec3, base_speed: f64, radius: f32) {
        let d = dir.normalize_or_zero();
        if d.length_squared() < 1e-4 {
            return;
        }
        let spd = base_speed * (self.projectile_speed_scale.clamp(0.4, 3.0) as f64);
        // Inherit orbital velocity of nearest planet so aimed shots stay on target!
        let near_i = self.dominant_body_index(origin);
        let ref_vel = self
            .bodies
            .get(near_i)
            .filter(|b| b.kind != BodyKind::Star && b.pos.distance(origin) < 600.0)
            .map_or(DVec3::ZERO, |b| b.vel);

        let r = radius.clamp(2.5, 16.0);
        self.debris.push(DebrisParticle {
            pos: origin + d * 4.0,
            vel: ref_vel + d * spd,
            rot: DQuat::IDENTITY,
            ang_vel: Vec3::new(1.8, 2.9, -1.3),
            mass: (r as f64).powi(3) * 0.045,
            radius: r,
            temp_k: 420.0,
            base_color: [0.46, 0.44, 0.42],
            age: 0.0,
            max_age: 45.0,
            source_body_id: usize::MAX,
            is_molten: false,
            is_impactor: true,
        });
        self.push_event(format!("Launched Asteroid (Ø {:.0}m, {:.0} m/s)", r * 2.0, spd));
    }

    pub fn launch_rogue_planet(&mut self, origin: DVec3, dir: DVec3, base_speed: f64, radius_m: f32) {
        let d = dir.normalize_or_zero();
        if d.length_squared() < 1e-4 {
            return;
        }
        let spd = base_speed * (self.projectile_speed_scale.clamp(0.4, 3.0) as f64);
        let near_i = self.dominant_body_index(origin);
        let ref_vel = self
            .bodies
            .get(near_i)
            .filter(|b| b.kind != BodyKind::Star && b.pos.distance(origin) < 900.0)
            .map_or(DVec3::ZERO, |b| b.vel);

        let r = radius_m.clamp(24.0, 75.0);
        let mass = ((r as f64 / 95.0).powi(3) * 980.0).clamp(42.0, 780.0);
        let new_id = self.bodies.iter().map(|b| b.id).max().unwrap_or(0) + 1;
        let name = format!("Rogue-{}", new_id);
        self.bodies.push(CelestialBody {
            id: new_id,
            name: name.clone(),
            subtitle: "Colliding Dwarf Planet",
            kind: BodyKind::RoguePlanet,
            parent_id: None,
            alive: true,
            pos: origin + d * (r as f64 + 12.0),
            vel: ref_vel + d * spd,
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(0.25, 0.94, 0.22).normalize(),
            spin_rate: 0.14,
            mass,
            initial_mass: mass,
            base_radius_m: r,
            atmosphere_color: [1.0, 0.48, 0.22, 0.62],
            planet: Some(CubeSpherePlanet::generate(
                PlanetArchetype::Volcanic,
                r,
                &self.config,
                900 + new_id as u64 * 37,
            )),
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });
        self.recompute_body_accelerations();
        self.push_event(format!("Launched {} (Ø {:.0}m)", name, r * 2.0));
    }

    /// Spawns a dramatic Mars-sized rogue planet "Theia" on an oblique collision trajectory
    /// with Terra Minor (~4.5 sim seconds to impact), ideal for testing tidal stretching & rings!
    pub fn spawn_collision_scenario(&mut self) -> Option<usize> {
        let terra_idx = self
            .bodies
            .iter()
            .position(|b| b.id == 2 && b.alive)
            .or_else(|| {
                self.bodies
                    .iter()
                    .position(|b| b.alive && b.kind == BodyKind::Planet)
            })?;
        let t_pos = self.bodies[terra_idx].pos;
        let t_vel = self.bodies[terra_idx].vel;
        let t_r = self.bodies[terra_idx].base_radius_m;

        // Slightly offset normal vector produces an oblique giant-impact splash + orbiting ring
        let approach = DVec3::new(-0.82, 0.18, 0.54).normalize();
        let impact_offset = DVec3::new(0.15, 0.22, 0.96).normalize() * (t_r as f64 * 0.42);
        let spawn_pos = t_pos + approach * ((t_r as f64) * 3.1) + impact_offset;
        let spawn_vel = t_vel - approach * 34.0;
        let theia_r = (t_r * 0.56).clamp(24.0, 62.0);
        let theia_mass = (self.bodies[terra_idx].mass * 0.24).max(85.0);
        let new_id = self.bodies.iter().map(|b| b.id).max().unwrap_or(0) + 1;

        self.bodies.push(CelestialBody {
            id: new_id,
            name: "Theia".to_string(),
            subtitle: "Protoplanet Impactor",
            kind: BodyKind::RoguePlanet,
            parent_id: None,
            alive: true,
            pos: spawn_pos,
            vel: spawn_vel,
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(0.2, 0.96, 0.18).normalize(),
            spin_rate: 0.18,
            mass: theia_mass,
            initial_mass: theia_mass,
            base_radius_m: theia_r,
            atmosphere_color: [1.0, 0.52, 0.24, 0.65],
            planet: Some(CubeSpherePlanet::generate(
                PlanetArchetype::Molten,
                theia_r,
                &self.config,
                777 + new_id as u64,
            )),
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });
        self.recompute_body_accelerations();
        self.push_event(format!(
            "Collision alert: Theia approaching {} at 34 m/s!",
            self.bodies[terra_idx].name
        ));
        Some(new_id)
    }

    pub fn step(&mut self, dt_raw: f64) {
        if dt_raw <= 0.0 {
            return;
        }
        let dt_total = dt_raw.min(0.2);
        let sub_steps = if dt_total > 0.04 { 3 } else { 2 };
        let h = dt_total / (sub_steps as f64);

        for _ in 0..sub_steps {
            self.step_substep(h);
        }
    }

    fn step_substep(&mut self, h: f64) {
        self.sim_time += h;

        // 1. Velocity-Verlet first half: position + spin update
        for b in &mut self.bodies {
            if !b.alive {
                continue;
            }
            if b.kind != BodyKind::Star {
                b.pos += b.vel * h + b.acc * (0.5 * h * h);
            }
            let drot = DQuat::from_axis_angle(b.spin_axis, b.spin_rate * h);
            b.rot = (drot * b.rot).normalize();
            b.trail_accum += h;
            if b.trail_accum >= 0.35 && b.kind != BodyKind::Star {
                b.trail_accum = 0.0;
                b.trail.push_back(b.pos);
                while b.trail.len() > 140 {
                    b.trail.pop_front();
                }
            }
        }

        // 2. Mutual gravity accelerations at new positions & velocity completion
        let sources = self.gravity_sources();
        for b in &mut self.bodies {
            if !b.alive || b.kind == BodyKind::Star {
                continue;
            }
            let new_acc = compute_gravity_accel(b.pos, &sources, Some(b.id));
            b.vel += (b.acc + new_acc) * (0.5 * h);
            b.acc = new_acc;
        }

        // 3. Tidal stretching, Roche disruption, and planetary collisions
        self.resolve_tides_and_collisions(h);

        // 4. Advance planetary surface cooling, shockwaves & ocean boiling
        for b in &mut self.bodies {
            if b.alive {
                if let Some(pl) = b.planet.as_mut() {
                    pl.step_thermal_and_shockwaves(h as f32);
                }
            }
        }

        // 5. Advance SPH debris particles + apply debris impact craters
        let impacts = self.step_debris_internal(h);
        for ev in impacts {
            self.apply_debris_impact(ev);
        }

        // 6. Check if a bound orbital debris cluster can coalesce into a new moon
        self.check_moon_coalescence();
    }

    fn step_debris_internal(&mut self, h: f64) -> Vec<DebrisImpactEvent> {
        let sources = self.gravity_sources();
        let max_particles = if cfg!(target_arch = "wasm32") {
            320
        } else {
            650
        };
        let colliders: Vec<BodyCollider<'_>> = self
            .bodies
            .iter()
            .filter(|b| b.alive)
            .map(|b| BodyCollider {
                id: b.id,
                pos: b.pos,
                vel: b.vel,
                rot: b.rot,
                radius_m: b.base_radius_m,
                planet: b.planet.as_ref(),
            })
            .collect();
        step_debris_sph(&mut self.debris, h, &sources, &colliders, max_particles)
    }

    fn apply_debris_impact(&mut self, ev: DebrisImpactEvent) {
        let Some(b) = self.bodies.iter_mut().find(|b| b.id == ev.body_id && b.alive) else {
            return;
        };
        // Momentum & mass conservation
        let new_mass = (b.mass + ev.mass).max(1.0);
        b.vel = (b.vel * b.mass + (b.vel + ev.impact_vel) * ev.mass) / new_mass;
        b.mass = new_mass;

        let speed_ratio = (ev.impact_speed / 28.0).clamp(0.2, 2.5);
        let crater_r = (ev.radius * (1.8 + speed_ratio)).clamp(2.2, b.base_radius_m * 0.34);
        let depth = (crater_r * 0.42).clamp(1.0, b.base_radius_m * 0.18);
        let spike_k = if ev.is_impactor {
            (1800.0 * speed_ratio).clamp(800.0, 3600.0)
        } else {
            (ev.temp_k * 0.45 * speed_ratio).clamp(250.0, 2200.0)
        };

        if let Some(pl) = b.planet.as_mut() {
            if ev.impact_speed > 8.0 || ev.is_impactor {
                pl.apply_crater_impact(ev.local_dir, crater_r, depth, spike_k);
            }
        }

        if ev.is_impactor {
            self.pending_flashes.push(ExplosionFlash {
                world_pos: ev.world_pos,
                world_normal: ev.world_normal,
                color: [1.0, 0.58, 0.18, 0.96],
                particle_count: 26,
                base_speed: ev.impact_speed.clamp(10.0, 38.0),
                size: (ev.radius * 0.45).clamp(1.0, 6.0),
                lifetime: 1.15,
            });
            // Impactor splashes incandescent secondary ejecta
            let ref_v = if ev.world_normal.y.abs() > 0.9 {
                DVec3::X
            } else {
                DVec3::Y
            };
            let t1 = ev.world_normal.cross(ref_v).normalize();
            let t2 = ev.world_normal.cross(t1).normalize();
            let b_vel = b.vel;
            let b_id = b.id;
            let b_name = b.name.clone();
            for k in 0..14 {
                let phi = (k as f32 / 14.0) * std::f32::consts::TAU;
                let dir_c = (ev.world_normal
                    + (t1 * (phi.cos() as f64) + t2 * (phi.sin() as f64)) * 0.65)
                    .normalize();
                let spd = (ev.impact_speed as f64 * 0.35 + (k % 4) as f64 * 2.5).clamp(6.0, 24.0);
                self.debris.push(DebrisParticle {
                    pos: ev.world_pos + ev.world_normal * 1.4,
                    vel: b_vel + dir_c * spd,
                    rot: DQuat::IDENTITY,
                    ang_vel: Vec3::new(2.0, -3.0, 1.5),
                    mass: 0.12,
                    radius: (ev.radius * 0.28).clamp(0.6, 2.2),
                    temp_k: 2650.0,
                    base_color: [0.35, 0.25, 0.20],
                    age: 0.0,
                    max_age: 22.0,
                    source_body_id: b_id,
                    is_molten: true,
                    is_impactor: false,
                });
            }
            self.push_event(format!(
                "Asteroid struck {} at {:.0} m/s (crater Ø {:.0}m)",
                b_name,
                ev.impact_speed,
                crater_r * 2.0
            ));
        }
    }

    fn resolve_tides_and_collisions(&mut self, h: f64) {
        let len = self.bodies.len();
        let mut shed_spawns: Vec<(usize, DVec3, DVec3, f64, f32)> = Vec::new();
        let mut collision_pairs: Vec<(usize, usize)> = Vec::new();

        for i in 0..len {
            if !self.bodies[i].alive {
                continue;
            }
            let mut max_stretch = 0.0_f32;
            let mut max_stress = 0.0_f32;
            let mut best_axis_world = Vec3::X;
            let mut best_primary = None;

            for j in 0..len {
                if i == j || !self.bodies[j].alive {
                    continue;
                }
                let bi = &self.bodies[i];
                let bj = &self.bodies[j];
                let dist = bi.pos.distance(bj.pos);
                let sum_r = (bi.base_radius_m + bj.base_radius_m) as f64;
                if i < j && dist < sum_r * 1.02 {
                    collision_pairs.push((i, j));
                }

                if bi.kind != BodyKind::Star && bj.mass > bi.mass * 1.15 {
                    let (axis, stretch, stress) = compute_tidal_stretch(
                        bi.pos,
                        bi.mass,
                        bi.base_radius_m as f64,
                        bj.pos,
                        bj.mass,
                        bj.base_radius_m as f64,
                    );
                    if stress > max_stress {
                        max_stress = stress;
                    }
                    if stretch > max_stretch {
                        max_stretch = stretch;
                        best_axis_world = axis;
                        best_primary = Some(j);
                    }
                }
            }

            let bi = &mut self.bodies[i];
            bi.roche_stress = max_stress;
            if let Some(pl) = bi.planet.as_mut() {
                pl.tidal_axis = (bi.rot.inverse() * best_axis_world.as_dvec3())
                    .as_vec3()
                    .normalize_or_zero();
                pl.tidal_stretch = max_stretch;
            }

            // Inside Roche limit: strip incandescent fragments from elongated tips!
            if max_stress > 1.05 && bi.kind != BodyKind::Star && bi.mass > 4.0 {
                if let Some(_pj) = best_primary {
                    let strip_mass = (bi.mass * 0.04 * h).min(bi.mass * 0.25);
                    if strip_mass > 0.05 && ((self.sim_time * 12.0) as u64 % 2 == 0) {
                        let tip_dir = best_axis_world.as_dvec3();
                        let side = if (self.debris.len() % 2) == 0 { 1.0 } else { -1.0 };
                        let p_pos = bi.pos + tip_dir * (side * bi.base_radius_m as f64 * 1.08);
                        let p_vel = bi.vel + tip_dir * (side * 6.5);
                        shed_spawns.push((bi.id, p_pos, p_vel, strip_mass, 2.2));
                        bi.mass = (bi.mass - strip_mass).max(1.0);
                        bi.base_radius_m = (bi.base_radius_m * (1.0 - 0.012 * h as f32)).max(6.0);
                        if let Some(pl) = bi.planet.as_mut() {
                            pl.base_radius_m = bi.base_radius_m;
                            pl.apply_global_heating(80.0 * h as f32, 0.08 * h as f32);
                        }
                    }
                }
            }
        }

        for (src_id, pos, vel, mass, r) in shed_spawns {
            self.debris.push(DebrisParticle {
                pos,
                vel,
                rot: DQuat::IDENTITY,
                ang_vel: Vec3::new(1.2, 2.1, -1.6),
                mass,
                radius: r,
                temp_k: 1850.0,
                base_color: [0.35, 0.22, 0.16],
                age: 0.0,
                max_age: 40.0,
                source_body_id: src_id,
                is_molten: true,
                is_impactor: false,
            });
        }

        for (i, j) in collision_pairs {
            self.step_body_collision(i, j, h);
        }
    }

    /// Continuous multi-substep planet collision simulation:
    /// transfers momentum/spin inelastically, crushes & melts both worlds' contact hemispheres,
    /// sprays glowing SPH collar jets, shrinks the impactor gradually, and shatters its residual
    /// core once pulverized into a molten orbital debris ring.
    fn step_body_collision(&mut self, i: usize, j: usize, h: f64) {
        if !self.bodies[i].alive || !self.bodies[j].alive {
            return;
        }
        let (surv, imp) = if self.bodies[i].kind == BodyKind::Star {
            (i, j)
        } else if self.bodies[j].kind == BodyKind::Star {
            (j, i)
        } else if self.bodies[i].mass >= self.bodies[j].mass {
            (i, j)
        } else {
            (j, i)
        };

        let s_pos = self.bodies[surv].pos;
        let s_vel = self.bodies[surv].vel;
        let s_mass = self.bodies[surv].mass;
        let s_r = self.bodies[surv].base_radius_m;
        let s_rot = self.bodies[surv].rot;
        let s_name = self.bodies[surv].name.clone();
        let s_is_star = self.bodies[surv].kind == BodyKind::Star;

        let i_pos = self.bodies[imp].pos;
        let i_vel = self.bodies[imp].vel;
        let i_mass = self.bodies[imp].mass;
        let i_init_mass = self.bodies[imp].initial_mass.max(1.0);
        let i_r = self.bodies[imp].base_radius_m;
        let i_rot = self.bodies[imp].rot;
        let i_name = self.bodies[imp].name.clone();
        let first_contact = self.bodies[imp].colliding_timer == 0.0;
        self.bodies[imp].colliding_timer += h as f32;

        let delta = i_pos - s_pos;
        let dist = delta.length().max(1.0);
        let sum_r = (s_r + i_r) as f64;
        let overlap = (sum_r - dist).max(0.0);
        let overlap_frac = (overlap / (i_r as f64 * 1.45)).clamp(0.05, 1.0);
        let impact_dir_world = delta / dist;
        let contact_world = s_pos + impact_dir_world * (s_r as f64).min(dist * 0.65);

        let rel_vel = i_vel - s_vel;
        let rel_speed = rel_vel.length();
        let v_close = -rel_vel.dot(impact_dir_world);
        let v_tan = rel_vel + impact_dir_world * v_close;

        // 1. Continuous inelastic drag & angular spin-up (conserving linear momentum)
        let mu = (s_mass * i_mass) / (s_mass + i_mass).max(1.0);
        let mut dp = DVec3::ZERO;
        if v_close > 0.0 {
            let brake = ((0.85 + 3.2 * overlap_frac) * h).clamp(0.0, 0.92);
            dp += impact_dir_world * (-v_close * brake * mu);
        }
        dp += v_tan * ((0.35 * overlap_frac * h).clamp(0.0, 0.6) * mu);

        if !s_is_star {
            self.bodies[surv].vel += dp / s_mass.max(1.0);
            self.bodies[surv].spin_rate += 0.05 * h;
        }
        self.bodies[imp].vel -= dp / i_mass.max(1.0);
        self.bodies[imp].spin_rate += 0.14 * h;

        if first_contact {
            self.push_event(format!(
                "GIANT IMPACT: {} is crushing into {} ({:.0} m/s)!",
                i_name, s_name, rel_speed
            ));
            self.pending_flashes.push(ExplosionFlash {
                world_pos: contact_world,
                world_normal: impact_dir_world,
                color: [1.0, 0.80, 0.34, 1.0],
                particle_count: 52,
                base_speed: (rel_speed as f32 * 0.65).clamp(12.0, 48.0),
                size: (i_r * 0.22).clamp(2.0, 8.5),
                lifetime: 1.4,
            });
        }

        // 2. Star swallow path
        if s_is_star {
            let dm = (i_mass * (0.65 + 1.8 * overlap_frac) * h).min(i_mass);
            let new_i_m = (i_mass - dm).max(0.0);
            self.bodies[surv].mass += dm;
            if new_i_m < i_init_mass * 0.12 || dist < (s_r as f64) * 0.55 {
                self.bodies[surv].mass += new_i_m;
                self.bodies[imp].alive = false;
                self.push_event(format!("{} was vaporized inside {}!", i_name, s_name));
            } else {
                let scale_r = ((new_i_m / i_mass).cbrt() as f32).clamp(0.5, 1.0);
                let new_r = (i_r * scale_r).max(6.0);
                self.bodies[imp].mass = new_i_m;
                self.bodies[imp].base_radius_m = new_r;
                if let Some(pl) = self.bodies[imp].planet.as_mut() {
                    pl.base_radius_m = new_r;
                    pl.apply_global_heating((1200.0 * h) as f32, 0.15 * h as f32);
                }
            }
            return;
        }

        // 3. Bilateral surface crushing + thermal melt + molten collar jets
        let contact_r = (i_r * (0.48 + 0.72 * overlap_frac as f32)).clamp(10.0, s_r * 0.92);
        let crush_depth = ((i_r * 0.32 + rel_speed as f32 * 0.14) * (h as f32 * 1.35)).clamp(0.35, i_r * 0.22);
        let heat_step = ((950.0 + rel_speed as f32 * 38.0) * (h as f32 * 1.4)).clamp(40.0, 1450.0);

        let surv_local_dir = (s_rot.inverse() * impact_dir_world).as_vec3().normalize_or_zero();
        let imp_local_dir = (i_rot.inverse() * (-impact_dir_world)).as_vec3().normalize_or_zero();

        if let Some(pl) = self.bodies[surv].planet.as_mut() {
            pl.apply_collision_crush(surv_local_dir, contact_r, crush_depth, heat_step, true);
            pl.apply_global_heating(heat_step * 0.12, 0.04 * h as f32);
        }
        if let Some(pl) = self.bodies[imp].planet.as_mut() {
            pl.apply_collision_crush(imp_local_dir, contact_r * 1.15, crush_depth * 1.45, heat_step * 1.4, false);
            pl.apply_global_heating(heat_step * 0.28, 0.12 * h as f32);
        }

        // Continuous mass ablation & molten SPH collar spray
        let col_t = self.bodies[imp].colliding_timer as f64;
        let dm = (i_mass * (0.45 + 1.25 * overlap_frac + (col_t * 0.24).min(1.1)) * h)
            .min(i_mass * 0.65);
        let absorbed = dm * 0.58;
        let ejected = dm * 0.42;

        let new_s_mass = s_mass + absorbed;
        let grow_s = ((new_s_mass / s_mass).cbrt() as f32).clamp(1.0, 1.05);
        let new_s_r = (s_r * grow_s).min(s_r * 1.28);
        self.bodies[surv].mass = new_s_mass;
        self.bodies[surv].base_radius_m = new_s_r;
        if let Some(pl) = self.bodies[surv].planet.as_mut() {
            pl.base_radius_m = new_s_r;
        }

        let new_i_mass = (i_mass - dm).max(0.0);
        let shrink_i = ((new_i_mass / i_mass.max(1.0)).cbrt() as f32).clamp(0.4, 1.0);
        let new_i_r = (i_r * shrink_i).max(6.0);
        let rel_shrink = (new_i_r / i_r.max(1.0)).clamp(0.4, 1.0);
        self.bodies[imp].mass = new_i_mass;
        self.bodies[imp].base_radius_m = new_i_r;
        self.bodies[imp].atmosphere_color[3] =
            (self.bodies[imp].atmosphere_color[3] * (1.0 - 0.85 * h as f32)).max(0.0);
        if let Some(pl) = self.bodies[imp].planet.as_mut() {
            pl.base_radius_m = new_i_r;
            for f in 0..6 {
                for e in &mut pl.faces_elevation[f] {
                    *e *= rel_shrink;
                }
            }
            pl.recompute_stats();
        }

        let tangent = v_tan
            .try_normalize()
            .unwrap_or_else(|| {
                let rv = if impact_dir_world.y.abs() > 0.9 { DVec3::X } else { DVec3::Y };
                impact_dir_world.cross(rv).normalize()
            });
        let binorm = impact_dir_world.cross(tangent).normalize();
        let circ_v = (GRAVITY_G * new_s_mass / ((s_r as f64) * 1.55)).sqrt();

        let jet_count = if cfg!(target_arch = "wasm32") { 4usize } else { 7usize };
        let frag_mass = (ejected / jet_count as f64).max(0.12);
        for k in 0..jet_count {
            let phase = ((self.sim_time * 17.0 + k as f64 * 0.618).fract()) as f32;
            let phi = phase * std::f32::consts::TAU;
            let radial_collar = (tangent * (phi.cos() as f64) + binorm * (phi.sin() as f64)).normalize();
            let spray_dir = (radial_collar * 0.85 + impact_dir_world * (0.25 + 0.45 * phase as f64)).normalize();
            let orb_dir = spray_dir.cross(binorm).try_normalize().unwrap_or(tangent);
            let jet_v = self.bodies[surv].vel
                + orb_dir * (circ_v * (0.65 + 0.55 * phase as f64))
                + spray_dir * (10.0 + rel_speed * 0.45 * (0.4 + phase as f64));
            self.debris.push(DebrisParticle {
                pos: contact_world + radial_collar * (contact_r as f64 * 0.55),
                vel: jet_v,
                rot: DQuat::IDENTITY,
                ang_vel: Vec3::new((phase - 0.5) * 6.0, (0.5 - phase) * 5.0, phase * 4.0),
                mass: frag_mass,
                radius: (1.5 + phase * 3.0).clamp(1.3, 4.8),
                temp_k: (2600.0 + phase * 1800.0).min(4600.0),
                base_color: [0.38, 0.22, 0.14],
                age: 0.0,
                max_age: 65.0,
                source_body_id: self.bodies[surv].id,
                is_molten: true,
                is_impactor: false,
            });
        }

        if ((self.sim_time * 14.0) as u64) % 4 == 0 {
            self.pending_flashes.push(ExplosionFlash {
                world_pos: contact_world,
                world_normal: tangent,
                color: [1.0, 0.56, 0.18, 0.88],
                particle_count: 14,
                base_speed: (rel_speed as f32 * 0.55).clamp(12.0, 36.0),
                size: (i_r * 0.16).clamp(1.6, 6.0),
                lifetime: 0.95,
            });
        }

        // 4. Final core shatter once the impactor has lost >80% mass, shrunk tiny, or deeply merged
        if new_i_mass < i_init_mass * 0.20 || new_i_r <= 14.0 || dist < (s_r as f64) * 0.50 {
            let rem_m = self.bodies[imp].mass;
            let s_cur_m = self.bodies[surv].mass;
            let total_m = (s_cur_m + rem_m * 0.55).max(1.0);
            self.bodies[surv].vel = (self.bodies[surv].vel * s_cur_m + self.bodies[imp].vel * rem_m)
                / (s_cur_m + rem_m).max(1.0);
            self.bodies[surv].mass = total_m;
            self.bodies[imp].alive = false;

            let burst_n = if cfg!(target_arch = "wasm32") { 42usize } else { 70usize };
            let b_mass = ((rem_m * 0.45) / burst_n as f64).max(0.15);
            for k in 0..burst_n {
                let u = ((k as f32 * 0.618_034).fract()).abs();
                let v = (((k + 5) as f32 * 0.754_877).fract()).abs();
                let phi = u * std::f32::consts::TAU;
                let out_d = (impact_dir_world * (0.35 + v as f64 * 0.55)
                    + (tangent * (phi.cos() as f64) + binorm * (phi.sin() as f64)) * 0.92)
                    .normalize();
                let orb_d = out_d.cross(binorm).try_normalize().unwrap_or(tangent);
                self.debris.push(DebrisParticle {
                    pos: i_pos + out_d * (new_i_r as f64 * (0.6 + u as f64)),
                    vel: self.bodies[surv].vel + orb_d * (circ_v * (0.85 + 0.35 * v as f64)) + out_d * (8.0 + u as f64 * 12.0),
                    rot: DQuat::IDENTITY,
                    ang_vel: Vec3::new((u - 0.5) * 5.0, (v - 0.5) * 5.0, 2.5),
                    mass: b_mass,
                    radius: (1.6 + v * 3.2).clamp(1.4, 5.2),
                    temp_k: (2800.0 + u * 1600.0).min(4600.0),
                    base_color: [0.40, 0.24, 0.16],
                    age: 0.0,
                    max_age: 65.0,
                    source_body_id: self.bodies[surv].id,
                    is_molten: true,
                    is_impactor: false,
                });
            }

            self.pending_flashes.push(ExplosionFlash {
                world_pos: i_pos,
                world_normal: impact_dir_world,
                color: [1.0, 0.74, 0.30, 1.0],
                particle_count: 68,
                base_speed: 38.0,
                size: (i_r * 0.25).clamp(2.5, 9.0),
                lifetime: 1.6,
            });
            self.push_event(format!(
                "{} shattered into a molten debris ring around {}!",
                i_name, s_name
            ));
        }
    }

    fn check_moon_coalescence(&mut self) {
        if self.bodies.len() >= 14 {
            return;
        }
        let colliders: Vec<BodyCollider<'_>> = self
            .bodies
            .iter()
            .filter(|b| b.alive)
            .map(|b| BodyCollider {
                id: b.id,
                pos: b.pos,
                vel: b.vel,
                rot: b.rot,
                radius_m: b.base_radius_m,
                planet: b.planet.as_ref(),
            })
            .collect();
        let Some((host_id, com_pos, com_vel, total_m, moon_r, consumed_indices)) =
            detect_coalescing_moon_cluster(&self.debris, &colliders)
        else {
            return;
        };

        // Remove consumed particles in reverse index order
        let mut sorted = consumed_indices;
        sorted.sort_unstable();
        sorted.dedup();
        for idx in sorted.into_iter().rev() {
            if idx < self.debris.len() {
                self.debris.swap_remove(idx);
            }
        }

        let new_id = self.bodies.iter().map(|b| b.id).max().unwrap_or(0) + 1;
        let moon_names = ["Selene", "Luna-II", "Phaethon", "Aegis", "Nyx"];
        let name = moon_names[(self.next_moon_seq as usize - 1) % moon_names.len()].to_string();
        self.next_moon_seq += 1;

        self.bodies.push(CelestialBody {
            id: new_id,
            name: name.clone(),
            subtitle: "Coalesced Impact Moon",
            kind: BodyKind::Moon,
            parent_id: Some(host_id),
            alive: true,
            pos: com_pos,
            vel: com_vel,
            acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::Y,
            spin_rate: 0.14,
            mass: total_m.max(12.0),
            initial_mass: total_m.max(12.0),
            base_radius_m: moon_r,
            atmosphere_color: [1.0, 0.56, 0.24, 0.55],
            planet: Some(CubeSpherePlanet::generate(
                PlanetArchetype::Molten,
                moon_r,
                &self.config,
                1200 + new_id as u64,
            )),
            roche_stress: 0.0,
            colliding_timer: 0.0,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });
        self.recompute_body_accelerations();
        self.push_event(format!("Debris coalesced into new moon {}!", name));
    }
}
