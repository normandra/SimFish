use std::collections::{HashMap, VecDeque};
use std::f32::consts::TAU;

use glam::{DQuat, DVec3, IVec3, Vec3};

use crate::sim::colonist::{step_colonists, Colonist, StructureKind, WeaponKind, WorldStructure};
use crate::sim::flora::{spawn_initial_flora, step_flora_and_farming, FloraEntity, FloraKind, FloraStage};
use crate::sim::gravity::{compute_gravity_accel, DynamicProp, GravitySource, GRAVITY_G};
use crate::sim::society::{pair_key, step_society, RelationKind, Relationship, Tribe};
use crate::sim::tech::TechId;
use crate::sim::vehicles::{step_vehicles, Vehicle};
use crate::sim::weather::PlanetaryWeather;
use crate::sim::wildlife::{
    spawn_initial_wildlife_and_fish, step_wildlife_and_fishing, FishSchool, WildlifeAgent,
};
use crate::sim::world_config::{StartEra, WorldGenConfig};
use crate::voxel::block::BlockId;
use crate::voxel::volume::{PlanetArchetype, PlanetVoxelVolume, VoxelHit};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PlayerAction {
    Work,
    BuildCampfire,
    BuildShelter,
    PlantCrop,
    CraftWeapon,
    Eat,
    Rest,
    Chat(Option<String>),
    Attack,
}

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
    pub possessed_colonist_id: Option<u64>,
    pub possession_feed: VecDeque<String>,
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
            possessed_colonist_id: None,
            possession_feed: VecDeque::new(),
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
        self.possessed_colonist_id = None;
        self.possession_feed.clear();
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

            if let Some(pid) = self.possessed_colonist_id {
                let still_alive = self.colonists.iter().any(|c| c.id == pid && c.alive);
                if !still_alive {
                    self.possessed_colonist_id = None;
                    self.push_possession_msg("Possessed colonist fell — returned control to camera");
                }
            }
        }
    }

    pub fn push_possession_msg(&mut self, msg: impl Into<String>) {
        self.possession_feed.push_front(msg.into());
        while self.possession_feed.len() > 5 {
            self.possession_feed.pop_back();
        }
    }

    pub fn possess_colonist(&mut self, id: u64) -> bool {
        for c in &mut self.colonists {
            c.player_controlled = false;
        }
        if let Some(c) = self.colonists.iter_mut().find(|c| c.id == id && c.alive) {
            c.player_controlled = true;
            c.waypoints.clear();
            let cname = c.name.clone();
            self.possessed_colonist_id = Some(id);
            self.last_status_msg = format!("Possessing {}", cname);
            self.push_possession_msg(format!(
                "Controlling {} — WASD walk · E work · R chat · Space attack",
                cname
            ));
            true
        } else {
            self.possessed_colonist_id = None;
            false
        }
    }

    pub fn release_possession(&mut self) {
        if let Some(pid) = self.possessed_colonist_id.take() {
            if let Some(c) = self.colonists.iter_mut().find(|c| c.id == pid) {
                c.player_controlled = false;
                c.replan_timer = 0.0;
                self.last_status_msg = format!("Released control of {}", c.name);
            }
        }
    }

    pub fn move_possessed_colonist(
        &mut self,
        world_cam_fwd: Vec3,
        world_cam_right: Vec3,
        move_fwd: f32,
        move_right: f32,
        sprint: bool,
        dt: f32,
    ) {
        let Some(pid) = self.possessed_colonist_id else {
            return;
        };
        if dt <= 0.0 || (move_fwd.abs() < 0.01 && move_right.abs() < 0.01) {
            return;
        }
        let Some(cidx) = self.colonists.iter().position(|c| c.id == pid && c.alive) else {
            return;
        };
        let body_id = self.colonists[cidx].body_id;
        let Some(body) = self.bodies.get(body_id) else {
            return;
        };
        let Some(vol) = body.voxel_volume.as_ref() else {
            return;
        };

        let inv_rot = body.rot.inverse();
        let cam_f_loc = (inv_rot * world_cam_fwd.as_dvec3()).as_vec3();
        let cam_r_loc = (inv_rot * world_cam_right.as_dvec3()).as_vec3();
        let up = self.colonists[cidx].local_up();

        let tang_f = (cam_f_loc - up * cam_f_loc.dot(up)).normalize_or_zero();
        let tang_r = (cam_r_loc - up * cam_r_loc.dot(up)).normalize_or_zero();
        let desired = (tang_f * move_fwd + tang_r * move_right).normalize_or_zero();
        if desired.length_squared() < 1e-4 {
            return;
        }

        let cur_r = self.colonists[cidx].local_pos.length();
        let speed = if sprint { 5.4 } else { 3.2 };
        let next_pos = self.colonists[cidx].local_pos + desired * (speed * dt);
        let next_dir = next_pos.normalize_or_zero();
        if vol.is_submerged_at_dir(next_dir) {
            return;
        }
        let next_r = vol.ground_radius_at_dir(next_dir);
        if (next_r - cur_r).abs() > vol.voxel_size * 4.2 {
            return;
        }
        self.colonists[cidx].local_pos = next_dir * (next_r + 0.04);
        self.colonists[cidx].facing = desired;
        self.colonists[cidx].walk_phase =
            (self.colonists[cidx].walk_phase + dt * if sprint { 10.5 } else { 7.2 }).rem_euclid(TAU);
        if sprint {
            self.colonists[cidx].energy = (self.colonists[cidx].energy - dt * 1.4).max(0.0);
        }
    }

    pub fn perform_possessed_action(&mut self, action: PlayerAction) -> String {
        let Some(pid) = self.possessed_colonist_id else {
            return "No colonist possessed".to_string();
        };
        let Some(cidx) = self.colonists.iter().position(|c| c.id == pid && c.alive) else {
            self.possessed_colonist_id = None;
            return "Possessed colonist is no longer alive".to_string();
        };

        let body_id = self.colonists[cidx].body_id;
        let my_pos = self.colonists[cidx].local_pos;
        let my_up = self.colonists[cidx].local_up();
        let my_facing = self.colonists[cidx].facing.normalize_or_zero();
        let my_name = self.colonists[cidx].name.clone();
        let day = self.day_count;

        let msg = match action {
            PlayerAction::Work => {
                // 1. Harvest ripe Farm Plot nearby
                if let Some(sidx) = self.structures.iter().position(|s| {
                    s.body_id == body_id
                        && s.kind == StructureKind::CropPlot
                        && s.progress >= 0.80
                        && s.local_pos.distance(my_pos) < 3.6
                }) {
                    self.structures[sidx].progress = 0.05;
                    self.colonists[cidx].food = (self.colonists[cidx].food + 3).min(16);
                    self.colonists[cidx].energy = (self.colonists[cidx].energy - 4.0).max(0.0);
                    let mut out = format!("{} harvested a Farm Plot (+3 Food)", my_name);
                    if let Some(t) = self.colonists[cidx].tech.advance_research(TechId::Agriculture, 0.5) {
                        out = format!("{} mastered {}", my_name, t.display_name());
                    }
                    self.colonists[cidx].push_bio(format!("Day {}: Harvested Farm Plot", day));
                    out
                } else {
                    // 2. Check nearby living Flora (BerryBush / OakTree / PineTree)
                    let nearest_flora = self
                        .flora
                        .iter()
                        .enumerate()
                        .filter(|(_, f)| {
                            f.body_id == body_id
                                && f.stage != FloraStage::Stump
                                && f.local_pos.distance(my_pos) < 4.5
                        })
                        .min_by(|(_, a), (_, b)| {
                            a.local_pos
                                .distance_squared(my_pos)
                                .partial_cmp(&b.local_pos.distance_squared(my_pos))
                                .unwrap_or(std::cmp::Ordering::Equal)
                        })
                        .map(|(idx, f)| (idx, f.kind, f.berry_food));

                    if let Some((fidx, fkind, berries)) = nearest_flora {
                        match fkind {
                            FloraKind::BerryBush if berries > 0.25 => {
                                self.flora[fidx].berry_food = (self.flora[fidx].berry_food - 0.5).max(0.0);
                                self.colonists[cidx].food = (self.colonists[cidx].food + 2).min(16);
                                self.colonists[cidx].hunger = (self.colonists[cidx].hunger + 22.0).min(100.0);
                                let _ = self.colonists[cidx].tech.advance_research(TechId::Foraging, 0.5);
                                self.colonists[cidx].push_bio(format!("Day {}: Foraged wild berries", day));
                                format!("{} foraged berries (+2 Food)", my_name)
                            }
                            _ => {
                                self.colonists[cidx].wood = (self.colonists[cidx].wood + 2).min(24);
                                self.colonists[cidx].energy = (self.colonists[cidx].energy - 5.0).max(0.0);
                                let mut out = format!("{} chopped timber (+2 Wood)", my_name);
                                if let Some(t) = self.colonists[cidx].tech.advance_research(TechId::Carpentry, 0.55) {
                                    out = format!("{} discovered {}!", my_name, t.display_name());
                                    self.push_history(out.clone(), Some(pid));
                                }
                                out
                            }
                        }
                    } else if let Some(vol) = self.bodies.get_mut(body_id).and_then(|b| b.voxel_volume.as_mut()) {
                        // 3. Mine nearby surface/cave voxel
                        if let Some((coord, blk, _)) = vol.find_nearest_surface_block(
                            my_pos,
                            &[BlockId::OreIron, BlockId::OreCopper, BlockId::Stone, BlockId::CaveStone, BlockId::Crystal],
                            8,
                        ) {
                            let _ = vol.dig_voxel(coord);
                            match blk {
                                BlockId::OreIron => {
                                    self.colonists[cidx].iron = (self.colonists[cidx].iron + 1).min(16);
                                    let _ = self.colonists[cidx].tech.advance_research(TechId::Metallurgy, 0.6);
                                    format!("{} mined Iron Ore (+1 Iron)", my_name)
                                }
                                BlockId::OreCopper | BlockId::Stone | BlockId::CaveStone => {
                                    self.colonists[cidx].stone = (self.colonists[cidx].stone + 2).min(24);
                                    let _ = self.colonists[cidx].tech.advance_research(TechId::Knapping, 0.6);
                                    let _ = self.colonists[cidx].tech.advance_research(TechId::Masonry, 0.45);
                                    format!("{} quarried {} (+2 Stone)", my_name, blk.display_name())
                                }
                                _ => {
                                    self.colonists[cidx].stone = (self.colonists[cidx].stone + 1).min(24);
                                    format!("{} gathered {}", my_name, blk.display_name())
                                }
                            }
                        } else {
                            self.colonists[cidx].food = (self.colonists[cidx].food + 1).min(16);
                            let mut out = format!("{} foraged the meadow (+1 Food)", my_name);
                            if let Some(t) = self.colonists[cidx].tech.pick_research_target(BlockId::Grass) {
                                if let Some(unl) = self.colonists[cidx].tech.advance_research(t, 0.6) {
                                    out = format!("{} discovered {}!", my_name, unl.display_name());
                                    self.push_history(out.clone(), Some(pid));
                                }
                            }
                            out
                        }
                    } else {
                        format!("{} searched the ground", my_name)
                    }
                }
            }
            PlayerAction::BuildCampfire => {
                if let Some(vol) = self.bodies.get(body_id).and_then(|b| b.voxel_volume.as_ref()) {
                    let r = vol.radius_voxels * vol.voxel_size;
                    let ang = (2.0 / r.max(15.0)).clamp(0.015, 0.12);
                    let dir = vol.find_dry_land_dir((my_up + my_facing * ang).normalize());
                    let gr = vol.ground_radius_at_dir(dir);
                    if self.colonists[cidx].wood > 0 {
                        self.colonists[cidx].wood -= 1;
                    }
                    let sid = self.next_entity_id;
                    self.next_entity_id += 1;
                    self.structures.push(WorldStructure {
                        id: sid,
                        body_id,
                        kind: StructureKind::Campfire,
                        local_pos: dir * (gr + 0.04),
                        normal: dir,
                        builder_id: Some(pid),
                        tribe_id: self.colonists[cidx].tribe_id,
                        built_day: day,
                        label: format!("{}'s Campfire", my_name),
                        epitaph: String::new(),
                        progress: 1.0,
                    });
                    self.colonists[cidx].tech.learn(TechId::Firemaking);
                    self.colonists[cidx].warmth = (self.colonists[cidx].warmth + 25.0).min(100.0);
                    let m = format!("{} lit a Campfire", my_name);
                    self.colonists[cidx].push_bio(format!("Day {}: Lit a campfire", day));
                    self.push_history(m.clone(), Some(sid));
                    m
                } else {
                    "Cannot build here".to_string()
                }
            }
            PlayerAction::BuildShelter => {
                if self.colonists[cidx].wood < 2 && self.colonists[cidx].stone < 2 {
                    "Need 2 Wood or 2 Stone — press Work [E] near trees or stone".to_string()
                } else if let Some(vol) = self.bodies.get(body_id).and_then(|b| b.voxel_volume.as_ref()) {
                    if self.colonists[cidx].wood >= 2 {
                        self.colonists[cidx].wood -= 2;
                    } else {
                        self.colonists[cidx].stone -= 2;
                    }
                    let r = vol.radius_voxels * vol.voxel_size;
                    let ang = (2.8 / r.max(15.0)).clamp(0.02, 0.16);
                    let dir = vol.find_dry_land_dir((my_up + my_facing * ang).normalize());
                    let gr = vol.ground_radius_at_dir(dir);
                    let sid = self.next_entity_id;
                    self.next_entity_id += 1;
                    self.structures.push(WorldStructure {
                        id: sid,
                        body_id,
                        kind: StructureKind::Shelter,
                        local_pos: dir * (gr + 0.04),
                        normal: dir,
                        builder_id: Some(pid),
                        tribe_id: self.colonists[cidx].tribe_id,
                        built_day: day,
                        label: format!("{}'s Cottage", my_name),
                        epitaph: String::new(),
                        progress: 1.0,
                    });
                    self.colonists[cidx].tech.learn(TechId::ShelterBuilding);
                    let m = format!("{} built a Cottage Shelter", my_name);
                    self.colonists[cidx].push_bio(format!("Day {}: Built a cottage", day));
                    self.push_history(m.clone(), Some(sid));
                    m
                } else {
                    "Cannot build here".to_string()
                }
            }
            PlayerAction::PlantCrop => {
                if let Some(vol) = self.bodies.get(body_id).and_then(|b| b.voxel_volume.as_ref()) {
                    let r = vol.radius_voxels * vol.voxel_size;
                    let ang = (2.0 / r.max(15.0)).clamp(0.015, 0.12);
                    let dir = vol.find_dry_land_dir((my_up + my_facing * ang).normalize());
                    let gr = vol.ground_radius_at_dir(dir);
                    let sid = self.next_entity_id;
                    self.next_entity_id += 1;
                    self.structures.push(WorldStructure {
                        id: sid,
                        body_id,
                        kind: StructureKind::CropPlot,
                        local_pos: dir * (gr + 0.04),
                        normal: dir,
                        builder_id: Some(pid),
                        tribe_id: self.colonists[cidx].tribe_id,
                        built_day: day,
                        label: format!("{}'s Farm", my_name),
                        epitaph: String::new(),
                        progress: 0.18,
                    });
                    self.colonists[cidx].tech.learn(TechId::Agriculture);
                    let m = format!("{} planted a Farm Plot", my_name);
                    self.colonists[cidx].push_bio(format!("Day {}: Planted a farm", day));
                    m
                } else {
                    "Cannot farm here".to_string()
                }
            }
            PlayerAction::CraftWeapon => {
                let c = &mut self.colonists[cidx];
                if c.iron >= 1 && c.weapon < WeaponKind::IronAxe {
                    c.iron -= 1;
                    c.weapon = WeaponKind::IronAxe;
                    c.tech.learn(TechId::Metallurgy);
                    let m = format!("{} forged an Iron Axe!", my_name);
                    c.push_bio(format!("Day {}: Forged an Iron Axe", day));
                    self.push_history(m.clone(), Some(pid));
                    m
                } else if c.stone >= 1 && c.weapon < WeaponKind::StoneAxe {
                    c.stone -= 1;
                    c.weapon = WeaponKind::StoneAxe;
                    c.tech.learn(TechId::Knapping);
                    let m = format!("{} crafted a Stone Axe!", my_name);
                    c.push_bio(format!("Day {}: Crafted a Stone Axe", day));
                    m
                } else if c.wood >= 1 && c.weapon < WeaponKind::WoodClub {
                    c.wood -= 1;
                    c.weapon = WeaponKind::WoodClub;
                    let m = format!("{} carved a Wood Club!", my_name);
                    c.push_bio(format!("Day {}: Carved a Wood Club", day));
                    m
                } else {
                    format!("Already holding {} (gather Iron/Stone/Wood with E)", c.weapon.label())
                }
            }
            PlayerAction::Eat => {
                let c = &mut self.colonists[cidx];
                if c.food > 0 {
                    c.food -= 1;
                    c.hunger = (c.hunger + 42.0).min(100.0);
                    c.health = (c.health + 12.0).min(100.0);
                    format!("{} ate food (+42 Hunger, +12 HP)", my_name)
                } else {
                    "No Food in pack — use Work [E] to forage berries or hunt!".to_string()
                }
            }
            PlayerAction::Rest => {
                let near_shelter = self.structures.iter().any(|s| {
                    s.body_id == body_id
                        && matches!(s.kind, StructureKind::Campfire | StructureKind::Shelter)
                        && s.local_pos.distance(my_pos) < 5.5
                });
                let c = &mut self.colonists[cidx];
                c.energy = (c.energy + 34.0).min(100.0);
                if near_shelter {
                    c.warmth = (c.warmth + 24.0).min(100.0);
                    format!("{} rested by hearth (+34 Energy, +24 Warmth)", my_name)
                } else {
                    format!("{} caught a breather (+34 Energy)", my_name)
                }
            }
            PlayerAction::Chat(custom_text) => {
                let peer = self
                    .colonists
                    .iter()
                    .enumerate()
                    .filter(|(idx, p)| *idx != cidx && p.alive && p.body_id == body_id)
                    .map(|(idx, p)| (idx, p.local_pos.distance(my_pos)))
                    .filter(|(_, d)| *d <= 8.5)
                    .min_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal))
                    .map(|(idx, _)| idx);

                if let Some(pidx) = peer {
                    let peer_id = self.colonists[pidx].id;
                    let peer_name = self.colonists[pidx].name.clone();
                    self.colonists[cidx].social = (self.colonists[cidx].social + 24.0).min(100.0);
                    self.colonists[pidx].social = (self.colonists[pidx].social + 24.0).min(100.0);

                    let rel = self.relations.entry(pair_key(pid, peer_id)).or_default();
                    rel.affinity = (rel.affinity + 16.0).clamp(-100.0, 100.0);
                    rel.last_day = day;
                    if rel.kind != RelationKind::ParentChild {
                        if rel.affinity >= 68.0
                            && self.colonists[cidx].age_days >= 14.0
                            && self.colonists[pidx].age_days >= 14.0
                        {
                            rel.kind = RelationKind::Partner;
                        } else if rel.affinity >= 38.0 {
                            rel.kind = RelationKind::Friend;
                        } else if rel.affinity >= 12.0 {
                            rel.kind = RelationKind::Acquaintance;
                        }
                    }

                    // Face-to-face tech exchange while chatting
                    let mut learned_note = String::new();
                    if let Some(t) = self.colonists[pidx].tech.teachable_to(&self.colonists[cidx].tech) {
                        self.colonists[cidx].tech.learn(t);
                        learned_note = format!(" · Learned {}", t.display_name());
                    } else if let Some(t) = self.colonists[cidx].tech.teachable_to(&self.colonists[pidx].tech) {
                        self.colonists[pidx].tech.learn(t);
                        learned_note = format!(" · Taught {}", t.display_name());
                    }

                    let clean = custom_text.unwrap_or_default().trim().to_string();
                    let chat_msg = if clean.is_empty() {
                        format!(
                            "{} chatted warmly with {} (+16 Bond{})",
                            my_name, peer_name, learned_note
                        )
                    } else {
                        format!(
                            "{} to {}: \"{}\" (+16 Bond{})",
                            my_name, peer_name, clean, learned_note
                        )
                    };
                    self.colonists[cidx].push_bio(format!("Day {}: Chatted with {}", day, peer_name));
                    self.colonists[pidx].push_bio(format!("Day {}: Talked with {}", day, my_name));
                    self.push_history(chat_msg.clone(), Some(pid));
                    chat_msg
                } else {
                    "No colonist within 8.5m to chat with — walk closer first".to_string()
                }
            }
            PlayerAction::Attack => {
                let reach = 5.5_f32;
                let dmg = self.colonists[cidx].weapon.combat_power() + 12.0;

                let near_wild = self
                    .wildlife
                    .iter()
                    .enumerate()
                    .filter(|(_, w)| w.alive && w.body_id == body_id)
                    .map(|(idx, w)| (idx, w.local_pos.distance(my_pos)))
                    .filter(|(_, d)| *d <= reach)
                    .min_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));

                let near_human = self
                    .colonists
                    .iter()
                    .enumerate()
                    .filter(|(idx, o)| *idx != cidx && o.alive && o.body_id == body_id)
                    .map(|(idx, o)| (idx, o.local_pos.distance(my_pos)))
                    .filter(|(_, d)| *d <= reach)
                    .min_by(|a, b| a.1.partial_cmp(&b.1).unwrap_or(std::cmp::Ordering::Equal));

                enum AttackTarget {
                    Wildlife(usize),
                    Colonist(usize),
                }
                let chosen = match (near_wild, near_human) {
                    (Some((wi, wd)), Some((hi, hd))) => {
                        if wd <= hd {
                            Some(AttackTarget::Wildlife(wi))
                        } else {
                            Some(AttackTarget::Colonist(hi))
                        }
                    }
                    (Some((wi, _)), None) => Some(AttackTarget::Wildlife(wi)),
                    (None, Some((hi, _))) => Some(AttackTarget::Colonist(hi)),
                    (None, None) => None,
                };

                match chosen {
                    Some(AttackTarget::Wildlife(wi)) => {
                        let sp_name = self.wildlife[wi].species.display_name();
                        self.wildlife[wi].health = (self.wildlife[wi].health - dmg).max(0.0);
                        if self.wildlife[wi].health <= 0.0 {
                            self.wildlife[wi].alive = false;
                            self.colonists[cidx].food = (self.colonists[cidx].food + 3).min(16);
                            let m = format!("{} hunted a {} (+3 Food)", my_name, sp_name);
                            self.colonists[cidx].push_bio(format!("Day {}: Hunted a {}", day, sp_name));
                            self.push_history(m.clone(), Some(pid));
                            m
                        } else {
                            if self.wildlife[wi].species.is_predator() {
                                self.colonists[cidx].health =
                                    (self.colonists[cidx].health - 6.0).max(0.0);
                            }
                            format!(
                                "{} struck {} for {:.0} dmg ({:.0} HP left)",
                                my_name, sp_name, dmg, self.wildlife[wi].health
                            )
                        }
                    }
                    Some(AttackTarget::Colonist(hi)) => {
                        let target_id = self.colonists[hi].id;
                        let target_name = self.colonists[hi].name.clone();
                        let rel = self.relations.entry(pair_key(pid, target_id)).or_default();
                        rel.affinity = (rel.affinity - 38.0).clamp(-100.0, 100.0);
                        rel.kind = RelationKind::Rival;
                        rel.last_day = day;

                        self.colonists[hi].health = (self.colonists[hi].health - dmg).max(0.0);
                        if self.colonists[hi].health <= 0.0 {
                            self.colonists[hi].alive = false;
                            self.colonists[hi].death_day = Some(day);
                            self.colonists[hi].cause_of_death = Some(format!("Slain by {}", my_name));
                            let n = self.colonists[hi].local_pos.normalize_or_zero();
                            let cairn_id = self.next_entity_id;
                            self.next_entity_id += 1;
                            self.structures.push(WorldStructure {
                                id: cairn_id,
                                body_id,
                                kind: StructureKind::Cairn,
                                local_pos: self.colonists[hi].local_pos,
                                normal: if n.length_squared() > 0.01 { n } else { Vec3::Y },
                                builder_id: Some(pid),
                                tribe_id: self.colonists[hi].tribe_id,
                                built_day: day,
                                label: format!("Cairn of {}", target_name),
                                epitaph: format!(
                                    "{} · Fallen in duel vs {} (Day {})",
                                    target_name, my_name, day
                                ),
                                progress: 1.0,
                            });
                            let m = format!("{} defeated {} in combat", my_name, target_name);
                            self.colonists[cidx].push_bio(format!("Day {}: Defeated {}", day, target_name));
                            self.push_history(m.clone(), Some(cairn_id));
                            m
                        } else {
                            let retal = self.colonists[hi].weapon.combat_power() * 0.45;
                            self.colonists[cidx].health =
                                (self.colonists[cidx].health - retal).max(0.0);
                            format!(
                                "{} struck {} for {:.0} dmg ({:.0} HP left)",
                                my_name, target_name, dmg, self.colonists[hi].health
                            )
                        }
                    }
                    None => format!(
                        "{} swung {} (no target within 5.5m)",
                        my_name,
                        self.colonists[cidx].weapon.label()
                    ),
                }
            }
        };

        self.last_status_msg = msg.clone();
        self.push_possession_msg(msg.clone());
        msg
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
