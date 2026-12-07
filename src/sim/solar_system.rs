use std::collections::{HashMap, VecDeque};

use glam::{DQuat, DVec3, IVec3, Vec3};

use crate::sim::colonist::{step_colonists, Colonist, StructureKind, WorldStructure};
use crate::sim::flora::{spawn_initial_flora, step_flora_and_farming, FloraEntity};
use crate::sim::gravity::{compute_gravity_accel, DynamicProp, GravitySource, GRAVITY_G};
use crate::sim::society::{step_society, Relationship, Tribe};
use crate::sim::vehicles::{step_vehicles, Vehicle};
use crate::sim::weather::PlanetaryWeather;
use crate::sim::wildlife::{
    spawn_initial_wildlife_and_fish, step_wildlife_and_fishing, FishSchool, WildlifeAgent,
};
use crate::sim::world_config::{StartEra, WorldGenConfig};
use crate::voxel::block::BlockId;
use crate::voxel::volume::{PlanetArchetype, PlanetVoxelVolume, VoxelHit};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BodyKind {
    Star,
    Planet,
    Moon,
}

pub struct CelestialBody {
    pub id: usize,
    pub name: &'static str,
    pub subtitle: &'static str,
    pub kind: BodyKind,
    pub parent_id: Option<usize>,
    pub pos: DVec3,
    pub vel: DVec3,
    pub acc: DVec3,
    pub rel_pos: DVec3,
    pub rel_vel: DVec3,
    pub rel_acc: DVec3,
    pub rot: DQuat,
    pub spin_axis: DVec3,
    pub spin_rate: f64,
    pub mass: f64,
    pub base_radius_m: f32,
    pub atmosphere_color: [f32; 4],
    pub voxel_volume: Option<PlanetVoxelVolume>,
    pub trail: VecDeque<DVec3>,
    trail_accum: f64,
}

impl CelestialBody {
    pub fn surface_outer_radius(&self) -> f64 {
        match &self.voxel_volume {
            Some(v) => v.peak_radius_m as f64,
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
pub struct RaycastResult {
    pub body_id: usize,
    pub hit: VoxelHit,
    pub world_hit_pos: DVec3,
    pub world_normal: DVec3,
}

#[derive(Clone, Debug)]
pub enum PickedEntity {
    Colonist(u64),
    Structure(u64),
}

#[derive(Clone, Debug)]
pub struct HistoryEntry {
    pub day: u32,
    pub summary: String,
    pub entity_id: Option<u64>,
}

pub struct SolarSystem {
    pub config: WorldGenConfig,
    pub bodies: Vec<CelestialBody>,
    pub props: Vec<DynamicProp>,
    pub colonists: Vec<Colonist>,
    pub structures: Vec<WorldStructure>,
    pub flora: Vec<FloraEntity>,
    pub wildlife: Vec<WildlifeAgent>,
    pub fish_schools: Vec<FishSchool>,
    pub vehicles: Vec<Vehicle>,
    pub weather: PlanetaryWeather,
    pub relations: HashMap<(u64, u64), Relationship>,
    pub tribes: Vec<Tribe>,
    pub history: VecDeque<HistoryEntry>,
    pub next_entity_id: u64,
    pub next_tribe_id: u64,
    pub sim_time: f64,
    pub day_count: u32,
    pub selected_place_block: BlockId,
    pub last_status_msg: String,
    pub dug_total: u64,
    pub placed_total: u64,
    sim_accum: f64,
}

impl SolarSystem {
    pub fn new(config: WorldGenConfig) -> Self {
        let weather = PlanetaryWeather::new(config.seed, config.wetness);
        let mut sys = Self {
            config,
            bodies: Vec::new(),
            props: Vec::new(),
            colonists: Vec::new(),
            structures: Vec::new(),
            flora: Vec::new(),
            wildlife: Vec::new(),
            fish_schools: Vec::new(),
            vehicles: Vec::new(),
            weather,
            relations: HashMap::new(),
            tribes: Vec::new(),
            history: VecDeque::new(),
            next_entity_id: 1,
            next_tribe_id: 1,
            sim_time: 0.0,
            day_count: 1,
            selected_place_block: BlockId::Stone,
            last_status_msg: "Colonists settling Terra Minor & orbiting voxel worlds".to_string(),
            dug_total: 0,
            placed_total: 0,
            sim_accum: 0.0,
        };
        sys.rebuild_all();
        sys
    }

    pub fn push_history(&mut self, summary: impl Into<String>, entity_id: Option<u64>) {
        self.history.push_front(HistoryEntry {
            day: self.day_count,
            summary: summary.into(),
            entity_id,
        });
        while self.history.len() > 80 {
            self.history.pop_back();
        }
    }

    pub fn rebuild_all(&mut self) {
        self.bodies.clear();
        self.props.clear();
        self.colonists.clear();
        self.structures.clear();
        self.flora.clear();
        self.wildlife.clear();
        self.fish_schools.clear();
        self.vehicles.clear();
        self.weather = PlanetaryWeather::new(self.config.seed, self.config.wetness);
        self.relations.clear();
        self.tribes.clear();
        self.history.clear();
        self.next_entity_id = 1;
        self.next_tribe_id = 1;
        self.sim_time = 0.0;
        self.day_count = 1;
        self.dug_total = 0;
        self.placed_total = 0;
        self.sim_accum = 0.0;

        let p_scale = self.config.planet_scale.clamp(0.75, 1.35);
        let sun_mass = 1_600_000.0_f64;

        // 0: Helios (Central Star)
        self.bodies.push(CelestialBody {
            id: 0,
            name: "Helios",
            subtitle: "Solar Plasma Star",
            kind: BodyKind::Star,
            parent_id: None,
            pos: DVec3::ZERO,
            vel: DVec3::ZERO,
            acc: DVec3::ZERO,
            rel_pos: DVec3::ZERO,
            rel_vel: DVec3::ZERO,
            rel_acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::Y,
            spin_rate: 0.04,
            mass: sun_mass,
            base_radius_m: 110.0,
            atmosphere_color: [1.0, 0.62, 0.18, 0.92],
            voxel_volume: None,
            trail: VecDeque::new(),
            trail_accum: 0.0,
        });

        // 1: Dune (Inner Arid Canyon World)
        let dune_r = 520.0_f64;
        let dune_ang = 0.56_f64;
        let dune_nrm = DVec3::new(0.02, 1.0, -0.01).normalize();
        let dune_off = DVec3::new(dune_ang.cos(), 0.02, dune_ang.sin()).normalize() * dune_r;
        let dune_tan = dune_off.cross(dune_nrm).normalize();
        let dune_speed = (GRAVITY_G * sun_mass / dune_r).sqrt();
        let dune_vel = dune_tan * dune_speed;
        let dune_rad = 56.0 * p_scale;
        let dune_vol = PlanetVoxelVolume::generate(
            PlanetArchetype::Desert,
            dune_rad,
            0.32,
            &self.config,
            101,
        );
        self.bodies.push(CelestialBody {
            id: 1,
            name: "Dune",
            subtitle: "Red Canyon World",
            kind: BodyKind::Planet,
            parent_id: Some(0),
            pos: dune_off,
            vel: dune_vel,
            acc: DVec3::ZERO,
            rel_pos: dune_off,
            rel_vel: dune_vel,
            rel_acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(0.08, 1.0, 0.03).normalize(),
            spin_rate: 0.012,
            mass: 45_000.0,
            base_radius_m: dune_rad,
            atmosphere_color: [0.96, 0.54, 0.28, 0.52],
            voxel_volume: Some(dune_vol),
            trail: VecDeque::from([dune_off]),
            trail_accum: 0.0,
        });

        // 2: Terra Minor (Main Habitable 180m Voxel Homeworld — ~212 colonists across diameter!)
        let terra_r = 920.0_f64;
        let terra_mass = 130_000.0_f64;
        let terra_off = DVec3::new(terra_r, 0.0, 0.0);
        let terra_speed = (GRAVITY_G * sun_mass / terra_r).sqrt();
        let terra_vel = DVec3::new(0.0, 0.0, terra_speed);
        let terra_rad = 90.0 * p_scale;
        let terra_vol = PlanetVoxelVolume::generate(
            PlanetArchetype::Temperate,
            terra_rad,
            0.28,
            &self.config,
            202,
        );
        self.bodies.push(CelestialBody {
            id: 2,
            name: "Terra Minor",
            subtitle: "Alpine & Cave Homeworld",
            kind: BodyKind::Planet,
            parent_id: Some(0),
            pos: terra_off,
            vel: terra_vel,
            acc: DVec3::ZERO,
            rel_pos: terra_off,
            rel_vel: terra_vel,
            rel_acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(0.05, 1.0, -0.04).normalize(),
            spin_rate: 0.006,
            mass: terra_mass,
            base_radius_m: terra_rad,
            atmosphere_color: [0.36, 0.72, 0.98, 0.64],
            voxel_volume: Some(terra_vol),
            trail: VecDeque::from([terra_off]),
            trail_accum: 0.0,
        });

        // 3: Ember (Volcanic Moon orbiting Terra Minor)
        let ember_r = 195.0_f64;
        let ember_ang = 1.05_f64;
        let ember_mass = 12_000.0_f64;
        let ember_nrm = DVec3::new(-0.08, 1.0, 0.05).normalize();
        let ember_off = DVec3::new(ember_ang.cos(), 0.08, ember_ang.sin()).normalize() * ember_r;
        let ember_tan = ember_off.cross(ember_nrm).normalize();
        let ember_rel_speed = (GRAVITY_G * terra_mass / ember_r).sqrt();
        let ember_rel_vel = ember_tan * ember_rel_speed;
        let ember_pos = terra_off + ember_off;
        let ember_vel = terra_vel + ember_rel_vel;
        let ember_rad = 30.0 * p_scale;
        let ember_vol = PlanetVoxelVolume::generate(
            PlanetArchetype::Volcanic,
            ember_rad,
            0.28,
            &self.config,
            303,
        );
        self.bodies.push(CelestialBody {
            id: 3,
            name: "Ember",
            subtitle: "Volcanic Moon",
            kind: BodyKind::Moon,
            parent_id: Some(2),
            pos: ember_pos,
            vel: ember_vel,
            acc: DVec3::ZERO,
            rel_pos: ember_off,
            rel_vel: ember_rel_vel,
            rel_acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(-0.10, 1.0, 0.06).normalize(),
            spin_rate: 0.015,
            mass: ember_mass,
            base_radius_m: ember_rad,
            atmosphere_color: [0.98, 0.34, 0.12, 0.56],
            voxel_volume: Some(ember_vol),
            trail: VecDeque::from([ember_pos]),
            trail_accum: 0.0,
        });

        // 4: Rime (Outer Glacial World)
        let rime_r = 1450.0_f64;
        let rime_ang = -0.44_f64;
        let rime_nrm = DVec3::new(-0.02, 1.0, 0.03).normalize();
        let rime_off = DVec3::new(rime_ang.cos(), -0.02, rime_ang.sin()).normalize() * rime_r;
        let rime_tan = rime_off.cross(rime_nrm).normalize();
        let rime_speed = (GRAVITY_G * sun_mass / rime_r).sqrt();
        let rime_vel = rime_tan * rime_speed;
        let rime_rad = 68.0 * p_scale;
        let rime_vol = PlanetVoxelVolume::generate(
            PlanetArchetype::Glacial,
            rime_rad,
            0.32,
            &self.config,
            404,
        );
        self.bodies.push(CelestialBody {
            id: 4,
            name: "Rime",
            subtitle: "Glacial Crystal World",
            kind: BodyKind::Planet,
            parent_id: Some(0),
            pos: rime_off,
            vel: rime_vel,
            acc: DVec3::ZERO,
            rel_pos: rime_off,
            rel_vel: rime_vel,
            rel_acc: DVec3::ZERO,
            rot: DQuat::IDENTITY,
            spin_axis: DVec3::new(0.02, 1.0, 0.09).normalize(),
            spin_rate: 0.008,
            mass: 65_000.0,
            base_radius_m: rime_rad,
            atmosphere_color: [0.58, 0.80, 1.0, 0.58],
            voxel_volume: Some(rime_vol),
            trail: VecDeque::from([rime_off]),
            trail_accum: 0.0,
        });

        // Compute initial hierarchical orbital accelerations for Velocity Verlet
        for i in 1..self.bodies.len() {
            if let Some(pid) = self.bodies[i].parent_id {
                let p_mass = self.bodies[pid].mass;
                let r = self.bodies[i].rel_pos;
                let d2 = r.length_squared().max(1.0);
                let a = -r.normalize() * (GRAVITY_G * p_mass / d2);
                self.bodies[i].rel_acc = a;
                self.bodies[i].acc = a;
            }
        }

        // Spawn wildlife & coastal fish across bodies
        {
            let vol_refs: Vec<Option<&PlanetVoxelVolume>> =
                self.bodies.iter().map(|b| b.voxel_volume.as_ref()).collect();
            let (ani, fsh) =
                spawn_initial_wildlife_and_fish(&vol_refs, &self.config, &mut self.next_entity_id);
            self.wildlife = ani;
            self.fish_schools = fsh;
        }

        // Spawn autonomous colonists & living flora on Terra Minor (body 2)
        if let Some(terra_vol) = self.bodies.get(2).and_then(|b| b.voxel_volume.as_ref()) {
            self.flora = spawn_initial_flora(2, terra_vol, &self.config, &mut self.next_entity_id);
            let count = self.config.start_humans.clamp(1, 32);
            for idx in 0..count {
                let id = self.next_entity_id;
                self.next_entity_id += 1;
                let c = Colonist::spawn_initial(id, idx, 2, terra_vol, &self.config);
                self.colonists.push(c);
            }
            if self.config.start_era == StartEra::Settled && !self.colonists.is_empty() {
                let base_dir = self.colonists[0].local_pos.normalize_or_zero();
                let hearth_r = terra_vol.ground_radius_at_dir(base_dir);
                let fid = self.next_entity_id;
                self.next_entity_id += 1;
                self.structures.push(WorldStructure {
                    id: fid,
                    body_id: 2,
                    kind: StructureKind::Campfire,
                    local_pos: base_dir * (hearth_r + 0.04),
                    normal: base_dir,
                    builder_id: Some(self.colonists[0].id),
                    tribe_id: None,
                    built_day: 1,
                    label: "Founders' Hearth".to_string(),
                    epitaph: String::new(),
                    progress: 1.0,
                });
                let sid_dir = (base_dir + Vec3::new(0.036, 0.014, -0.028)).normalize();
                let sh_dir = terra_vol.find_dry_land_dir(sid_dir);
                let sh_r = terra_vol.ground_radius_at_dir(sh_dir);
                let sh_id = self.next_entity_id;
                self.next_entity_id += 1;
                self.structures.push(WorldStructure {
                    id: sh_id,
                    body_id: 2,
                    kind: StructureKind::Shelter,
                    local_pos: sh_dir * (sh_r + 0.04),
                    normal: sh_dir,
                    builder_id: Some(self.colonists[0].id),
                    tribe_id: None,
                    built_day: 1,
                    label: "First Longhouse".to_string(),
                    epitaph: String::new(),
                    progress: 1.0,
                });
            }
            self.push_history(
                format!(
                    "{} pioneers landed on Terra Minor ({})",
                    count,
                    self.config.start_era.label()
                ),
                self.colonists.first().map(|c| c.id),
            );
        }
    }

    pub fn gravity_sources(&self) -> Vec<GravitySource> {
        self.bodies
            .iter()
            .map(|b| GravitySource {
                pos: b.pos,
                mass: b.mass,
                min_radius: (b.base_radius_m as f64) * 0.45,
            })
            .collect()
    }

    pub fn compute_gravity_at(&self, world_pos: DVec3) -> DVec3 {
        let sources = self.gravity_sources();
        compute_gravity_accel(world_pos, &sources, None)
    }

    pub fn dominant_body_index(&self, world_pos: DVec3) -> usize {
        let mut best_i = 0;
        let mut best_pull = -1.0_f64;
        for (i, b) in self.bodies.iter().enumerate() {
            let d2 = world_pos.distance_squared(b.pos).max(b.base_radius_m as f64);
            let pull = b.mass / d2;
            if pull > best_pull {
                best_pull = pull;
                best_i = i;
            }
        }
        best_i
    }

    pub fn step(&mut self, dt_total: f64) {
        if dt_total <= 0.0 {
            return;
        }
        let substeps = ((dt_total / 0.02).ceil() as usize).clamp(1, 16);
        let dt = dt_total / (substeps as f64);

        for _ in 0..substeps {
            self.step_verlet(dt);
        }

        self.sim_time += dt_total;
        self.day_count = 1 + (self.sim_time / 24.0) as u32;

        // Tick colonists at clean <= 0.08s biological steps
        self.sim_accum += dt_total;
        if self.sim_accum >= 0.03 {
            let bio_dt = self.sim_accum.min(0.18);
            self.sim_accum = 0.0;

            let sun_pos = self.bodies.first().map_or(DVec3::ZERO, |b| b.pos);
            let sun_local_dirs: Vec<Vec3> = self
                .bodies
                .iter()
                .map(|b| (b.rot.inverse() * (sun_pos - b.pos)).as_vec3().normalize_or_zero())
                .collect();

            let (highlights, _digs) = {
                let mut vols: Vec<Option<&mut PlanetVoxelVolume>> =
                    self.bodies.iter_mut().map(|b| b.voxel_volume.as_mut()).collect();
                step_colonists(
                    &mut self.colonists,
                    &mut self.structures,
                    &mut self.next_entity_id,
                    &mut vols,
                    &sun_local_dirs,
                    self.day_count,
                    bio_dt,
                )
            };

            for h in highlights {
                self.last_status_msg = h.clone();
                self.push_history(h, None);
            }

            let soc_events = step_society(
                &mut self.colonists,
                &mut self.structures,
                &mut self.relations,
                &mut self.tribes,
                &mut self.next_entity_id,
                &mut self.next_tribe_id,
                self.day_count,
                bio_dt,
            );
            for (msg, eid) in soc_events {
                self.last_status_msg = msg.clone();
                self.push_history(msg, eid);
            }

            self.weather.step(&sun_local_dirs, bio_dt);
            let flora_ev = step_flora_and_farming(
                &mut self.flora,
                &mut self.structures,
                &mut self.colonists,
                &self.weather,
                &sun_local_dirs,
                &mut self.next_entity_id,
                self.day_count,
                bio_dt,
            );
            for (msg, eid) in flora_ev {
                self.last_status_msg = msg.clone();
                self.push_history(msg, eid);
            }

            let (wild_ev, veh_ev) = {
                let vol_refs: Vec<Option<&PlanetVoxelVolume>> =
                    self.bodies.iter().map(|b| b.voxel_volume.as_ref()).collect();
                let w_ev = step_wildlife_and_fishing(
                    &mut self.wildlife,
                    &mut self.fish_schools,
                    &mut self.colonists,
                    &self.flora,
                    &vol_refs,
                    &mut self.next_entity_id,
                    self.day_count,
                    bio_dt,
                );
                let v_ev = step_vehicles(
                    &mut self.vehicles,
                    &mut self.colonists,
                    &mut self.relations,
                    &vol_refs,
                    &mut self.next_entity_id,
                    self.day_count,
                );
                (w_ev, v_ev)
            };
            for (msg, eid) in wild_ev.into_iter().chain(veh_ev) {
                self.last_status_msg = msg.clone();
                self.push_history(msg, eid);
            }
        }
    }

    /// Ray-sphere intersection against living colonists & world structures for tap/click selection.
    pub fn pick_entity(
        &self,
        world_origin: DVec3,
        world_dir: DVec3,
        max_dist: f64,
    ) -> Option<PickedEntity> {
        let dir = world_dir.normalize_or_zero();
        if dir.length_squared() < 1e-4 {
            return None;
        }
        let mut best_t = max_dist;
        let mut best: Option<PickedEntity> = None;

        for c in &self.colonists {
            if !c.alive {
                continue;
            }
            let Some(b) = self.bodies.get(c.body_id) else {
                continue;
            };
            let up = c.local_up();
            let wp = b.local_to_world_pos(c.local_pos + up * 0.48);
            let oc = wp - world_origin;
            let t = oc.dot(dir);
            if t < 0.0 || t > best_t {
                continue;
            }
            let d2 = oc.length_squared() - t * t;
            if d2 <= 0.72 * 0.72 {
                best_t = t;
                best = Some(PickedEntity::Colonist(c.id));
            }
        }

        for s in &self.structures {
            let Some(b) = self.bodies.get(s.body_id) else {
                continue;
            };
            let wp = b.local_to_world_pos(s.local_pos + s.normal * 0.50);
            let oc = wp - world_origin;
            let t = oc.dot(dir);
            if t < 0.0 || t > best_t {
                continue;
            }
            let d2 = oc.length_squared() - t * t;
            if d2 <= 0.95 * 0.95 {
                best_t = t;
                best = Some(PickedEntity::Structure(s.id));
            }
        }

        best
    }

    fn step_verlet(&mut self, dt: f64) {
        let half_dt2 = 0.5 * dt * dt;
        // 1. Hierarchical Symplectic Velocity-Verlet for celestial bodies (parent-child clean keplerian + multi-body free props)
        for i in 1..self.bodies.len() {
            if let Some(pid) = self.bodies[i].parent_id {
                let b = &mut self.bodies[i];
                b.rel_pos += b.rel_vel * dt + b.rel_acc * half_dt2;
                let p_mass = self.bodies[pid].mass;
                let r = self.bodies[i].rel_pos;
                let d2 = r.length_squared().max(1.0);
                let new_acc = -r.normalize() * (GRAVITY_G * p_mass / d2);
                let old_acc = self.bodies[i].rel_acc;
                self.bodies[i].rel_vel += (old_acc + new_acc) * (0.5 * dt);
                self.bodies[i].rel_acc = new_acc;
                self.bodies[i].acc = new_acc;
            }
        }
        // Propagate hierarchical world transforms in topological order (parents before children)
        for i in 1..self.bodies.len() {
            if let Some(pid) = self.bodies[i].parent_id {
                let p_pos = self.bodies[pid].pos;
                let p_vel = self.bodies[pid].vel;
                let b = &mut self.bodies[i];
                b.pos = p_pos + b.rel_pos;
                b.vel = p_vel + b.rel_vel;
            }
        }
        for b in &mut self.bodies {
            b.rot = DQuat::from_axis_angle(b.spin_axis, b.spin_rate * dt) * b.rot;
            b.trail_accum += dt;
            if b.kind != BodyKind::Star && b.trail_accum >= 0.35 {
                b.trail_accum = 0.0;
                if b.trail.back().map_or(true, |last| last.distance(b.pos) > 3.5) {
                    b.trail.push_back(b.pos);
                    while b.trail.len() > 140 {
                        b.trail.pop_front();
                    }
                }
            }
        }

        // 2. Step dynamic physical debris chunks under full N-body gravity
        let sources = self.gravity_sources();
        let vol_refs: Vec<(usize, DVec3, DQuat, &PlanetVoxelVolume)> = self
            .bodies
            .iter()
            .filter_map(|b| {
                b.voxel_volume
                    .as_ref()
                    .map(|vol| (b.id, b.pos, b.rot, vol))
            })
            .collect();

        for p in &mut self.props {
            p.step(dt, &sources, &vol_refs);
        }
        self.props.retain(|p| p.ttl > 0.0);
    }

    pub fn raycast_planets(
        &self,
        world_origin: DVec3,
        world_dir: DVec3,
        max_dist: f64,
    ) -> Option<RaycastResult> {
        let dir = world_dir.normalize_or_zero();
        if dir.length_squared() < 0.001 {
            return None;
        }
        let mut best: Option<RaycastResult> = None;
        let mut best_dist = max_dist as f32;

        for b in &self.bodies {
            let Some(vol) = &b.voxel_volume else {
                continue;
            };
            // Quick bounding-sphere reject before DDA
            let rel = world_origin - b.pos;
            let bound = vol.peak_radius_m as f64 + (vol.voxel_size as f64) * 5.0;
            let proj = rel.dot(dir);
            let perp2 = rel.length_squared() - proj * proj;
            if perp2 > bound * bound && rel.length_squared() > bound * bound {
                continue;
            }
            if proj > 0.0 && rel.length_squared() > bound * bound {
                continue;
            }

            let inv_rot = b.rot.inverse();
            let local_origin = (inv_rot * rel).as_vec3();
            let local_dir = (inv_rot * dir).as_vec3().normalize_or_zero();
            if let Some(hit) = vol.raycast_voxel(local_origin, local_dir, best_dist) {
                if hit.distance < best_dist {
                    best_dist = hit.distance;
                    let local_hit = local_origin + local_dir * hit.distance;
                    let world_hit_pos = b.local_to_world_pos(local_hit);
                    let world_normal = (b.rot * hit.normal.as_dvec3()).normalize_or_zero();
                    best = Some(RaycastResult {
                        body_id: b.id,
                        hit,
                        world_hit_pos,
                        world_normal,
                    });
                }
            }
        }
        best
    }

    pub fn dig_voxel(
        &mut self,
        body_id: usize,
        coord: IVec3,
        normal: IVec3,
    ) -> Result<(BlockId, Vec<IVec3>), &'static str> {
        let Some(body) = self.bodies.get_mut(body_id) else {
            return Err("invalid_body");
        };
        let b_pos = body.pos;
        let b_vel = body.vel;
        let b_rot = body.rot;
        let Some(vol) = body.voxel_volume.as_mut() else {
            return Err("no_voxels");
        };
        let vs = vol.voxel_size;
        let res = vol.dig_voxel(coord)?;
        let (dug_block, _dirty) = &res;
        self.dug_total += 1;
        self.last_status_msg = format!("Excavated {} on {}", dug_block.display_name(), body.name);

        // Spawn 2 buoyant physical voxel chunks obeying gravity around this world
        let local_center = coord.as_vec3() * vs;
        let local_n = normal.as_vec3().normalize_or_zero();
        for k in 0..2 {
            let side = if k == 0 { 1.0 } else { -1.0 };
            let perp = Vec3::new(local_n.z * side, 0.35, -local_n.x * side);
            let world_p = b_pos + b_rot * (local_center + local_n * (vs * 0.6)).as_dvec3();
            let world_v = b_vel
                + (b_rot * (local_n * 3.4 + perp * 1.4).as_dvec3());
            self.props.push(DynamicProp {
                pos: world_p,
                vel: world_v,
                rot: DQuat::IDENTITY,
                ang_vel: Vec3::new(3.1 * side, 4.4, -2.6 * side),
                block: *dug_block,
                size: vs * 0.42,
                ttl: 5.5,
            });
        }
        Ok(res)
    }

    pub fn place_voxel(
        &mut self,
        body_id: usize,
        coord: IVec3,
        block: BlockId,
    ) -> Result<Vec<IVec3>, &'static str> {
        let Some(body) = self.bodies.get_mut(body_id) else {
            return Err("invalid_body");
        };
        let Some(vol) = body.voxel_volume.as_mut() else {
            return Err("no_voxels");
        };
        let res = vol.place_voxel(coord, block)?;
        self.placed_total += 1;
        self.last_status_msg = format!("Placed {} on {}", block.display_name(), body.name);
        Ok(res)
    }
}
