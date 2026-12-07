use std::f32::consts::TAU;

use glam::Vec3;

use crate::sim::colonist::{Colonist, StructureKind, WorldStructure};
use crate::sim::goap::GoapAction;
use crate::sim::tech::TechId;
use crate::sim::weather::PlanetaryWeather;
use crate::sim::world_config::WorldGenConfig;
use crate::voxel::volume::{PlanetArchetype, PlanetVoxelVolume};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FloraKind {
    OakTree,
    PineTree,
    BerryBush,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FloraStage {
    Seed,
    Sapling,
    Mature,
    Ancient,
    Stump,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FloraHealth {
    Thriving,
    Parched,
    Withered,
    DeadSnag,
}

#[derive(Clone, Debug)]
pub struct FloraEntity {
    pub id: u64,
    pub body_id: usize,
    pub kind: FloraKind,
    pub local_pos: Vec3,
    pub normal: Vec3,
    pub stage: FloraStage,
    pub health: FloraHealth,
    pub hydration: f32,
    pub age: f32,
    pub growth: f32,
    pub berry_food: f32,
    /// Strictly wrapped mod TAU (`sway_phase = (sway_phase + dt * freq).rem_euclid(TAU)`)
    /// so long simulations never exhibit accelerated animation bugs!
    pub sway_phase: f32,
}

pub fn spawn_initial_flora(
    body_id: usize,
    vol: &PlanetVoxelVolume,
    cfg: &WorldGenConfig,
    next_id: &mut u64,
) -> Vec<FloraEntity> {
    let mut out = Vec::new();
    let count = ((260.0 * cfg.start_trees_density).round() as usize).clamp(40, 400);
    let tree_line = vol.radius_voxels * vol.voxel_size + (vol.max_relief * vol.voxel_size) * 0.68;

    // 1. Scenic starting woodland grove around the pioneer sunlit landing meadow
    let grove_center = Vec3::new(0.58, 0.42, 0.35).normalize();
    let ref_v = if grove_center.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
    let gt1 = grove_center.cross(ref_v).normalize();
    let gt2 = grove_center.cross(gt1).normalize();
    let golden = std::f32::consts::PI * (3.0 - 5.0_f32.sqrt());
    for i in 0..16 {
        let ang = golden * (i as f32) + 0.4;
        let rad = 0.048 + ((i % 4) as f32) * 0.025;
        let raw_dir = (grove_center + (gt1 * ang.cos() + gt2 * ang.sin()) * rad).normalize();
        if vol.is_submerged_at_dir(raw_dir) {
            continue;
        }
        let gr = vol.ground_radius_at_dir(raw_dir);
        if gr > tree_line {
            continue;
        }
        let id = *next_id;
        *next_id += 1;
        let kind = match i % 5 {
            0 => FloraKind::BerryBush,
            1 | 2 => FloraKind::PineTree,
            _ => FloraKind::OakTree,
        };
        out.push(FloraEntity {
            id,
            body_id,
            kind,
            local_pos: raw_dir * gr,
            normal: raw_dir,
            stage: FloraStage::Mature,
            health: FloraHealth::Thriving,
            hydration: cfg.wetness.clamp(0.40, 0.95),
            age: 22.0,
            growth: 0.85,
            berry_food: if kind == FloraKind::BerryBush { 1.0 } else { 0.0 },
            sway_phase: (id as f32 * 0.7).rem_euclid(TAU),
        });
    }

    // 2. Global Golden-angle Fibonacci distribution filtered onto dry land below alpine snowline
    for i in 0..(count * 3) {
        if out.len() >= count {
            break;
        }
        let y = 1.0 - (i as f32 / ((count * 3) as f32)) * 2.0;
        let r_xy = (1.0 - y * y).max(0.0).sqrt();
        let theta = golden * (i as f32) + ((cfg.seed % 31) as f32) * 0.21;
        let raw_dir = Vec3::new(theta.cos() * r_xy, y, theta.sin() * r_xy).normalize();
        if vol.is_submerged_at_dir(raw_dir) {
            continue;
        }
        let gr = vol.ground_radius_at_dir(raw_dir);
        if gr > tree_line {
            continue;
        }
        let id = *next_id;
        *next_id += 1;
        let kind = match i % 5 {
            0 => FloraKind::BerryBush,
            1 | 2 => FloraKind::PineTree,
            _ => FloraKind::OakTree,
        };
        let stage = if i % 7 == 0 {
            FloraStage::Sapling
        } else {
            FloraStage::Mature
        };
        out.push(FloraEntity {
            id,
            body_id,
            kind,
            local_pos: raw_dir * gr,
            normal: raw_dir,
            stage,
            health: FloraHealth::Thriving,
            hydration: cfg.wetness.clamp(0.35, 0.95),
            age: if stage == FloraStage::Mature { 24.0 } else { 4.0 },
            growth: if stage == FloraStage::Mature { 0.85 } else { 0.35 },
            berry_food: if kind == FloraKind::BerryBush { 1.0 } else { 0.0 },
            sway_phase: (id as f32 * 0.7).rem_euclid(TAU),
        });
    }
    out
}

pub fn step_flora_and_farming(
    flora: &mut Vec<FloraEntity>,
    structures: &mut Vec<WorldStructure>,
    colonists: &mut [Colonist],
    weather: &PlanetaryWeather,
    sun_local_dirs: &[Vec3],
    next_entity_id: &mut u64,
    day_count: u32,
    dt: f64,
) -> Vec<(String, Option<u64>)> {
    let dt_f = dt as f32;
    let mut events = Vec::new();

    // 1. Update flora hydration, growth stages, and bounded wind sway
    for f in flora.iter_mut() {
        let sun_d = sun_local_dirs.get(f.body_id).copied().unwrap_or(Vec3::Y);
        let w = weather.weather_at(f.body_id, PlanetArchetype::Temperate, f.normal, sun_d);

        // Wrapped phase prevents angular velocity accumulation over long sim_time
        let wind_freq = 0.8 + w.wind * 1.4;
        f.sway_phase = (f.sway_phase + dt_f * wind_freq).rem_euclid(TAU);

        if f.stage != FloraStage::Stump && f.health != FloraHealth::DeadSnag {
            let hyd_delta = w.rain * 0.14 + (w.soil_moisture - 0.32) * 0.025 - 0.004;
            f.hydration = (f.hydration + hyd_delta * dt_f).clamp(0.0, 1.0);
            f.age += dt_f * 0.15;

            if f.hydration >= 0.45 {
                f.health = FloraHealth::Thriving;
                f.growth = (f.growth + dt_f * 0.012).min(1.0);
                if f.kind == FloraKind::BerryBush {
                    f.berry_food = (f.berry_food + dt_f * 0.03).min(1.0);
                }
            } else if f.hydration >= 0.22 {
                f.health = FloraHealth::Parched;
            } else if f.hydration >= 0.09 {
                f.health = FloraHealth::Withered;
            } else {
                f.health = FloraHealth::DeadSnag;
            }

            f.stage = if f.growth < 0.15 {
                FloraStage::Seed
            } else if f.growth < 0.55 {
                FloraStage::Sapling
            } else if f.age > 90.0 {
                FloraStage::Ancient
            } else {
                FloraStage::Mature
            };
        }
    }

    // 2. Grow planted CropPlots proportionally to local rain & soil moisture
    for s in structures.iter_mut() {
        if s.kind != StructureKind::CropPlot {
            continue;
        }
        let sun_d = sun_local_dirs.get(s.body_id).copied().unwrap_or(Vec3::Y);
        let w = weather.weather_at(s.body_id, PlanetArchetype::Temperate, s.normal, sun_d);
        let rate = (w.soil_moisture * 0.045 + w.rain * 0.09).max(0.005);
        s.progress = (s.progress + rate * dt_f).min(1.0);
    }

    // 3. Colonist agriculture actions (TillAndSow / HarvestCrop) & drought migration checks
    for c in colonists.iter_mut() {
        if !c.alive {
            continue;
        }
        let c_dir = c.local_pos.normalize_or_zero();
        let sun_d = sun_local_dirs.get(c.body_id).copied().unwrap_or(Vec3::Y);
        let w = weather.weather_at(c.body_id, PlanetArchetype::Temperate, c_dir, sun_d);

        // Colonists with Agriculture occasionally plant a Farm Plot near settlement if moisture >= 0.28
        let crop_count = structures
            .iter()
            .filter(|s| s.body_id == c.body_id && s.kind == StructureKind::CropPlot)
            .count();
        if c.tech.has(TechId::Agriculture)
            && crop_count < 8
            && w.soil_moisture >= 0.26
            && c.food <= 4
            && c.action == GoapAction::ForageBerries
        {
            let sid = *next_entity_id;
            *next_entity_id += 1;
            let plot_pos = c.local_pos + c.facing * 0.9;
            let plot_dir = plot_pos.normalize_or_zero();
            structures.push(WorldStructure {
                id: sid,
                body_id: c.body_id,
                kind: StructureKind::CropPlot,
                local_pos: plot_dir * c.local_pos.length(),
                normal: plot_dir,
                builder_id: Some(c.id),
                tribe_id: c.tribe_id,
                built_day: day_count,
                label: format!("{}'s Farm Plot", c.name),
                epitaph: String::new(),
                progress: 0.15,
            });
            c.push_bio(format!("Day {}: Tilled and sowed a farm plot", day_count));
            events.push((format!("{} sowed a Farm Plot", c.name), Some(sid)));
        }

        // Harvest ripe nearby farm plots
        for st in structures.iter_mut() {
            if st.body_id == c.body_id
                && st.kind == StructureKind::CropPlot
                && st.progress >= 0.98
                && st.local_pos.distance(c.local_pos) <= 3.0
            {
                st.progress = 0.08;
                c.food = (c.food + 3).min(16);
                c.hunger = (c.hunger + 38.0).min(100.0);
                c.push_bio(format!("Day {}: Harvested golden grain", day_count));
                break;
            }
        }

        // Prolonged local drought migration steer toward wettest quadrant
        if w.soil_moisture < 0.15 && c.action == GoapAction::WanderExplore {
            let wet_dir = weather.wettest_dir_on_body(c.body_id);
            if wet_dir.distance(c_dir) > 0.35 {
                let target = wet_dir * c.local_pos.length();
                c.target_local = Some(target);
                c.action = GoapAction::MigrateStep;
            }
        }
    }

    events
}
