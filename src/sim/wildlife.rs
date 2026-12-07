use std::f32::consts::TAU;

use glam::Vec3;

use crate::sim::colonist::Colonist;
use crate::sim::flora::FloraEntity;
use crate::sim::tech::TechId;
use crate::sim::world_config::WorldGenConfig;
use crate::voxel::volume::PlanetVoxelVolume;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WildlifeSpecies {
    Rabbit,
    Deer,
    Fox,
    Wolf,
    IceHare,
    DuneBeetle,
}

impl WildlifeSpecies {
    pub fn display_name(self) -> &'static str {
        match self {
            WildlifeSpecies::Rabbit => "Meadow Rabbit",
            WildlifeSpecies::Deer => "Crown Deer",
            WildlifeSpecies::Fox => "Amber Fox",
            WildlifeSpecies::Wolf => "Timber Wolf",
            WildlifeSpecies::IceHare => "Glacial Hare",
            WildlifeSpecies::DuneBeetle => "Dune Scarab",
        }
    }

    pub fn is_predator(self) -> bool {
        matches!(self, WildlifeSpecies::Fox | WildlifeSpecies::Wolf)
    }

    pub fn speed(self) -> f32 {
        match self {
            WildlifeSpecies::Rabbit | WildlifeSpecies::IceHare => 2.9,
            WildlifeSpecies::Deer => 3.3,
            WildlifeSpecies::Fox => 3.5,
            WildlifeSpecies::Wolf => 3.8,
            WildlifeSpecies::DuneBeetle => 1.8,
        }
    }
}

#[derive(Clone, Debug)]
pub struct WildlifeAgent {
    pub id: u64,
    pub species: WildlifeSpecies,
    pub body_id: usize,
    pub local_pos: Vec3,
    pub facing: Vec3,
    pub walk_phase: f32,
    pub alive: bool,
    pub hunger: f32,
    pub health: f32,
    pub age_days: f32,
    pub max_age_days: f32,
    pub pack_id: Option<u64>,
    pub target_dir: Vec3,
    pub reproduce_cooldown: f32,
}

#[derive(Clone, Debug)]
pub struct FishSchool {
    pub id: u64,
    pub body_id: usize,
    pub local_dir: Vec3,
    pub swim_axis: Vec3,
    pub swim_phase: f32,
    pub fish_count: u8,
    pub biomass: f32,
}

pub fn spawn_initial_wildlife_and_fish(
    vols: &[Option<&PlanetVoxelVolume>],
    cfg: &WorldGenConfig,
    next_id: &mut u64,
) -> (Vec<WildlifeAgent>, Vec<FishSchool>) {
    let mut animals = Vec::new();
    let mut fish = Vec::new();
    let golden = std::f32::consts::PI * (3.0 - 5.0_f32.sqrt());

    // 1. Terra Minor (body 2) multi-species wildlife (localized meadows + global distribution)
    if let Some(Some(terra)) = vols.get(2) {
        let count = cfg.start_animals.clamp(0, 42);
        let meadow = Vec3::new(0.58, 0.42, 0.35).normalize();
        let ref_v = if meadow.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        let mt1 = meadow.cross(ref_v).normalize();
        let mt2 = meadow.cross(mt1).normalize();
        for i in 0..count {
            let cand = if i < count / 3 {
                let th = golden * (i as f32) + 0.9;
                let r = 0.07 + (i as f32) * 0.018;
                (meadow + (mt1 * th.cos() + mt2 * th.sin()) * r).normalize()
            } else {
                let y = 0.8 - ((i as f32 + 0.5) / count.max(1) as f32) * 1.6;
                let r_xy = (1.0 - y * y).max(0.0).sqrt();
                let th = golden * (i as f32 + 5.0) + (cfg.seed as f32) * 0.17;
                Vec3::new(th.cos() * r_xy, y, th.sin() * r_xy).normalize()
            };
            let dry = terra.find_dry_land_dir(cand);
            let gr = terra.ground_radius_at_dir(dry);
            let sp = match i % 7 {
                0 | 1 | 2 => WildlifeSpecies::Rabbit,
                3 | 4 => WildlifeSpecies::Deer,
                5 => WildlifeSpecies::Fox,
                _ => WildlifeSpecies::Wolf,
            };
            let id = *next_id;
            *next_id += 1;
            let facing = dry.cross(Vec3::Y).normalize_or_zero();
            let facing = if facing.length_squared() < 0.01 { Vec3::X } else { facing };
            animals.push(WildlifeAgent {
                id,
                species: sp,
                body_id: 2,
                local_pos: dry * (gr + 0.03),
                facing,
                walk_phase: (id as f32).rem_euclid(TAU),
                alive: true,
                hunger: 82.0,
                health: 100.0,
                age_days: 4.0 + (i % 6) as f32,
                max_age_days: if sp == WildlifeSpecies::Rabbit { 28.0 } else { 44.0 },
                pack_id: if sp == WildlifeSpecies::Wolf { Some(1) } else { None },
                target_dir: dry,
                reproduce_cooldown: 10.0,
            });
        }

        // 2. Coastal FishSchools in submerged Terra Minor oceans
        for i in 0..48 {
            if fish.len() >= 6 {
                break;
            }
            let y = 0.7 - (i as f32 / 48.0) * 1.4;
            let r_xy = (1.0 - y * y).max(0.0).sqrt();
            let th = golden * (i as f32 * 2.1);
            let d = Vec3::new(th.cos() * r_xy, y, th.sin() * r_xy).normalize();
            if terra.is_submerged_at_dir(d) {
                let id = *next_id;
                *next_id += 1;
                let axis = d.cross(Vec3::Y).normalize_or_zero();
                let axis = if axis.length_squared() < 0.01 { Vec3::X } else { axis };
                fish.push(FishSchool {
                    id,
                    body_id: 2,
                    local_dir: d,
                    swim_axis: axis,
                    swim_phase: (id as f32 * 1.1).rem_euclid(TAU),
                    fish_count: 5,
                    biomass: 1.0,
                });
            }
        }
    }

    // 3. Dune Beetles (body 1) & Glacial Hares (body 4)
    if let Some(Some(dune)) = vols.get(1) {
        for i in 0..3 {
            let d = Vec3::new(0.6 + i as f32 * 0.3, 0.3, -0.5 + i as f32 * 0.4).normalize();
            let gr = dune.ground_radius_at_dir(d);
            let id = *next_id;
            *next_id += 1;
            animals.push(WildlifeAgent {
                id,
                species: WildlifeSpecies::DuneBeetle,
                body_id: 1,
                local_pos: d * (gr + 0.03),
                facing: Vec3::Z,
                walk_phase: 0.0,
                alive: true,
                hunger: 85.0,
                health: 100.0,
                age_days: 5.0,
                max_age_days: 40.0,
                pack_id: None,
                target_dir: d,
                reproduce_cooldown: 20.0,
            });
        }
    }
    if let Some(Some(rime)) = vols.get(4) {
        for i in 0..3 {
            let d = rime.find_dry_land_dir(Vec3::new(0.4, 0.5 + i as f32 * 0.2, 0.6).normalize());
            let gr = rime.ground_radius_at_dir(d);
            let id = *next_id;
            *next_id += 1;
            animals.push(WildlifeAgent {
                id,
                species: WildlifeSpecies::IceHare,
                body_id: 4,
                local_pos: d * (gr + 0.03),
                facing: Vec3::X,
                walk_phase: 0.0,
                alive: true,
                hunger: 85.0,
                health: 100.0,
                age_days: 5.0,
                max_age_days: 35.0,
                pack_id: None,
                target_dir: d,
                reproduce_cooldown: 20.0,
            });
        }
    }

    (animals, fish)
}

pub fn step_wildlife_and_fishing(
    animals: &mut Vec<WildlifeAgent>,
    fish: &mut Vec<FishSchool>,
    colonists: &mut [Colonist],
    flora: &[FloraEntity],
    vols: &[Option<&PlanetVoxelVolume>],
    next_id: &mut u64,
    day_count: u32,
    dt: f64,
) -> Vec<(String, Option<u64>)> {
    let dt_f = dt as f32;
    let mut events = Vec::new();

    // Snapshot for predator-prey & mate detection
    let snaps: Vec<(u64, WildlifeSpecies, usize, Vec3, Option<u64>, bool)> = animals
        .iter()
        .map(|a| (a.id, a.species, a.body_id, a.local_pos, a.pack_id, a.alive))
        .collect();

    let mut newborns = Vec::new();
    let total_alive = animals.iter().filter(|a| a.alive).count();

    for idx in 0..animals.len() {
        if !animals[idx].alive {
            continue;
        }
        let body_id = animals[idx].body_id;
        let Some(Some(vol)) = vols.get(body_id) else {
            continue;
        };

        animals[idx].age_days += dt_f / 24.0;
        animals[idx].hunger = (animals[idx].hunger - dt_f * 0.35).clamp(0.0, 100.0);
        animals[idx].reproduce_cooldown = (animals[idx].reproduce_cooldown - dt_f).max(0.0);

        let cur_dir = animals[idx].local_pos.normalize_or_zero();
        let sp = animals[idx].species;

        // Steering: predator hunt vs herbivore flee/graze
        let mut desired_tangent = Vec3::ZERO;
        if sp.is_predator() {
            // Find closest non-predator prey on same body
            if let Some((_, _, _, prey_p, _, _)) = snaps
                .iter()
                .filter(|(_, s2, b2, _, _, al)| *al && *b2 == body_id && !s2.is_predator())
                .min_by(|a, b| {
                    a.3.distance_squared(animals[idx].local_pos)
                        .partial_cmp(&b.3.distance_squared(animals[idx].local_pos))
                        .unwrap_or(std::cmp::Ordering::Equal)
                })
            {
                let to_prey = *prey_p - animals[idx].local_pos;
                desired_tangent = (to_prey - cur_dir * to_prey.dot(cur_dir)).normalize_or_zero();
                // Coordinated wolf pack assist: gravitate slightly toward packmate if far
                if let Some(pid) = animals[idx].pack_id {
                    for (_, _, b2, mate_p, p2, al) in &snaps {
                        if *al && *b2 == body_id && *p2 == Some(pid) {
                            let d = mate_p.distance(animals[idx].local_pos);
                            if d > 2.5 && d < 12.0 {
                                let tm = *mate_p - animals[idx].local_pos;
                                desired_tangent = (desired_tangent
                                    + (tm - cur_dir * tm.dot(cur_dir)).normalize_or_zero() * 0.25)
                                    .normalize_or_zero();
                            }
                        }
                    }
                }
            }
        } else {
            // Flee nearby predators within 6.5m
            if let Some((_, _, _, pred_p, _, _)) = snaps.iter().find(|(_, s2, b2, p2, _, al)| {
                *al && *b2 == body_id && s2.is_predator() && p2.distance(animals[idx].local_pos) < 6.5
            }) {
                let away = animals[idx].local_pos - *pred_p;
                desired_tangent = (away - cur_dir * away.dot(cur_dir)).normalize_or_zero();
            } else if animals[idx].hunger < 70.0 {
                // Graze near flora
                if let Some(fl) = flora
                    .iter()
                    .filter(|f| f.body_id == body_id)
                    .min_by(|a, b| {
                        a.local_pos
                            .distance_squared(animals[idx].local_pos)
                            .partial_cmp(&b.local_pos.distance_squared(animals[idx].local_pos))
                            .unwrap_or(std::cmp::Ordering::Equal)
                    })
                {
                    if fl.local_pos.distance(animals[idx].local_pos) < 1.6 {
                        animals[idx].hunger = (animals[idx].hunger + 22.0 * dt_f).min(100.0);
                    } else {
                        let to_fl = fl.local_pos - animals[idx].local_pos;
                        desired_tangent = (to_fl - cur_dir * to_fl.dot(cur_dir)).normalize_or_zero();
                    }
                }
            }
        }

        if desired_tangent.length_squared() < 0.01 {
            // Gentle wandering arc
            let turn = ((animals[idx].id as f32 * 1.3 + animals[idx].walk_phase).sin()) * 0.45 * dt_f;
            let rot = glam::Quat::from_axis_angle(cur_dir, turn);
            desired_tangent = (rot * animals[idx].facing).normalize_or_zero();
        }

        if desired_tangent.length_squared() > 0.01 {
            let next_p = animals[idx].local_pos + desired_tangent * (sp.speed() * dt_f);
            let next_d = next_p.normalize_or_zero();
            if !vol.is_submerged_at_dir(next_d) {
                let nr = vol.ground_radius_at_dir(next_d);
                animals[idx].local_pos = next_d * (nr + 0.03);
                animals[idx].facing = desired_tangent;
            } else {
                animals[idx].facing = -desired_tangent;
            }
            animals[idx].walk_phase =
                (animals[idx].walk_phase + dt_f * 7.5).rem_euclid(TAU);
        }

        // Reproduction between nearby same-species adults
        if total_alive + newborns.len() < 42
            && animals[idx].reproduce_cooldown <= 0.0
            && animals[idx].hunger > 65.0
            && animals[idx].age_days >= 6.0
        {
            if let Some((mate_id, _, _, _, _, _)) = snaps.iter().find(|(id2, s2, b2, p2, _, al)| {
                *al && *id2 > animals[idx].id
                    && *s2 == sp
                    && *b2 == body_id
                    && p2.distance(animals[idx].local_pos) < 3.2
            }) {
                let _ = mate_id;
                animals[idx].reproduce_cooldown = 36.0;
                let nid = *next_id;
                *next_id += 1;
                newborns.push(WildlifeAgent {
                    id: nid,
                    species: sp,
                    body_id,
                    local_pos: animals[idx].local_pos,
                    facing: animals[idx].facing,
                    walk_phase: 0.0,
                    alive: true,
                    hunger: 85.0,
                    health: 100.0,
                    age_days: 0.0,
                    max_age_days: animals[idx].max_age_days,
                    pack_id: animals[idx].pack_id,
                    target_dir: cur_dir,
                    reproduce_cooldown: 24.0,
                });
            }
        }
    }

    // Predation resolution (Wolves / Foxes catching nearby Rabbit / Deer)
    let n_ani = animals.len();
    for i in 0..n_ani {
        if !animals[i].alive || !animals[i].species.is_predator() || animals[i].hunger > 85.0 {
            continue;
        }
        for j in 0..n_ani {
            if i == j || !animals[j].alive || animals[j].species.is_predator() {
                continue;
            }
            if animals[i].body_id == animals[j].body_id
                && animals[i].local_pos.distance(animals[j].local_pos) <= 1.25
            {
                animals[j].health = (animals[j].health - 38.0 * dt_f).max(0.0);
                if animals[j].health <= 0.0 {
                    animals[j].alive = false;
                    animals[i].hunger = (animals[i].hunger + 55.0).min(100.0);
                }
                break;
            }
        }
    }
    animals.extend(newborns);
    for a in animals.iter_mut() {
        if a.alive && (a.hunger <= 0.5 || a.age_days >= a.max_age_days || a.health <= 0.0) {
            a.alive = false;
        }
    }
    animals.retain(|a| a.alive);

    // Coastal FishSchools + shoreline fishing by colonists
    for fs in fish.iter_mut() {
        fs.swim_phase = (fs.swim_phase + dt_f * 4.0).rem_euclid(TAU);
        fs.biomass = (fs.biomass + dt_f * 0.025).min(1.0);
        if let Some(Some(vol)) = vols.get(fs.body_id) {
            let rot = glam::Quat::from_axis_angle(fs.swim_axis, 0.09 * dt_f);
            let cand = (rot * fs.local_dir).normalize();
            if vol.is_submerged_at_dir(cand) {
                fs.local_dir = cand;
            } else {
                fs.swim_axis = -fs.swim_axis;
            }
        }
    }

    for c in colonists.iter_mut() {
        if !c.alive || (!c.tech.has(TechId::Foraging) && !c.tech.has(TechId::Seafaring)) {
            continue;
        }
        if c.food >= 5 {
            continue;
        }
        let body_r = vols
            .get(c.body_id)
            .and_then(|v| v.as_ref())
            .and_then(|v| v.water_radius_m)
            .unwrap_or(19.5);
        for fs in fish.iter_mut() {
            if fs.body_id == c.body_id && fs.biomass >= 0.35 {
                let fp = fs.local_dir * body_r;
                if fp.distance(c.local_pos) <= 5.5 {
                    fs.biomass -= 0.25;
                    c.food += 2;
                    c.hunger = (c.hunger + 22.0).min(100.0);
                    c.push_bio(format!("Day {}: Caught fresh fish on the coast", day_count));
                    events.push((format!("{} caught fish along the coast", c.name), Some(c.id)));
                    break;
                }
            }
        }
    }

    events
}
