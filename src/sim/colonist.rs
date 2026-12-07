use std::cmp::Ordering;
use std::collections::{BinaryHeap, HashMap, HashSet, VecDeque};

use glam::{IVec3, Vec3};

use crate::sim::goap::{plan_goal, GoapAction, GoapGoal, GoapState};
use crate::sim::tech::{TechId, TechKnowledge};
use crate::sim::world_config::{StartEra, WorldGenConfig};
use crate::voxel::block::BlockId;
use crate::voxel::volume::PlanetVoxelVolume;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum WeaponKind {
    None,
    WoodClub,
    StoneAxe,
    IronAxe,
}

impl WeaponKind {
    pub fn label(self) -> &'static str {
        match self {
            WeaponKind::None => "Unarmed",
            WeaponKind::WoodClub => "Wood Club",
            WeaponKind::StoneAxe => "Stone Axe",
            WeaponKind::IronAxe => "Iron Axe",
        }
    }

    pub fn combat_power(self) -> f32 {
        match self {
            WeaponKind::None => 4.0,
            WeaponKind::WoodClub => 9.0,
            WeaponKind::StoneAxe => 15.0,
            WeaponKind::IronAxe => 24.0,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StructureKind {
    Campfire,
    Shelter,
    Stockpile,
    Cairn,
    CropPlot,
}

impl StructureKind {
    pub fn display_name(self) -> &'static str {
        match self {
            StructureKind::Campfire => "Hearth Campfire",
            StructureKind::Shelter => "Timber Shelter",
            StructureKind::Stockpile => "Stone Stockpile",
            StructureKind::Cairn => "Memorial Cairn",
            StructureKind::CropPlot => "Farm Plot",
        }
    }
}

#[derive(Clone, Debug)]
pub struct WorldStructure {
    pub id: u64,
    pub body_id: usize,
    pub kind: StructureKind,
    pub local_pos: Vec3,
    pub normal: Vec3,
    pub builder_id: Option<u64>,
    pub tribe_id: Option<u64>,
    pub built_day: u32,
    pub label: String,
    pub epitaph: String,
    /// For crops: 0.0 (planted) -> 1.0 (ripe harvest); for fires: remaining ember strength
    pub progress: f32,
}

#[derive(Clone, Debug)]
pub struct Colonist {
    pub id: u64,
    pub name: String,
    pub body_id: usize,
    pub local_pos: Vec3,
    pub local_vel: Vec3,
    pub facing: Vec3,
    pub walk_phase: f32,
    pub alive: bool,
    pub player_controlled: bool,
    pub birth_day: u32,
    pub death_day: Option<u32>,
    pub cause_of_death: Option<String>,
    pub age_days: f32,
    pub max_age_days: f32,
    pub generation: u32,
    pub parent_a: Option<u64>,
    pub parent_b: Option<u64>,
    pub tribe_id: Option<u64>,
    pub hunger: f32,
    pub energy: f32,
    pub warmth: f32,
    pub social: f32,
    pub health: f32,
    pub wood: u16,
    pub stone: u16,
    pub iron: u16,
    pub food: u16,
    pub weapon: WeaponKind,
    pub tech: TechKnowledge,
    pub goal: GoapGoal,
    pub action: GoapAction,
    pub planned_chain: Vec<GoapAction>,
    pub action_timer: f32,
    pub replan_timer: f32,
    pub teach_cooldown: f32,
    pub reproduce_cooldown: f32,
    pub target_local: Option<Vec3>,
    pub target_block: Option<IVec3>,
    pub target_entity: Option<u64>,
    pub waypoints: VecDeque<Vec3>,
    pub tunic_color: [f32; 3],
    pub hair_color: [f32; 3],
    pub biography: Vec<String>,
}

const NAMES: [&str; 28] = [
    "Aeliana", "Bram", "Cora", "Dorian", "Elara", "Fenris", "Gideon", "Helena", "Ivor", "Jora",
    "Kael", "Lyra", "Maren", "Nils", "Orin", "Petra", "Quill", "Rowan", "Soren", "Talia", "Ursa",
    "Vance", "Wren", "Xander", "Yara", "Zane", "Bryn", "Opal",
];

const PALETTE: [[f32; 3]; 8] = [
    [0.84, 0.42, 0.24],
    [0.28, 0.64, 0.78],
    [0.44, 0.72, 0.36],
    [0.82, 0.66, 0.24],
    [0.68, 0.40, 0.72],
    [0.34, 0.50, 0.82],
    [0.78, 0.32, 0.46],
    [0.46, 0.74, 0.64],
];

const HAIR_PALETTE: [[f32; 3]; 5] = [
    [0.16, 0.12, 0.10],
    [0.42, 0.26, 0.14],
    [0.72, 0.56, 0.26],
    [0.58, 0.24, 0.14],
    [0.30, 0.28, 0.28],
];

impl Colonist {
    pub fn spawn_initial(
        id: u64,
        idx: usize,
        body_id: usize,
        vol: &PlanetVoxelVolume,
        cfg: &WorldGenConfig,
    ) -> Self {
        let seed_mix = cfg.seed.wrapping_add((idx as u64 + 1).wrapping_mul(0x517cc1b727220a95));
        let ang = ((seed_mix & 0xFFFF) as f32 / 65535.0) * std::f32::consts::TAU;
        let lat = ((((seed_mix >> 16) & 0xFFFF) as f32 / 65535.0) - 0.35) * 0.75;
        // Cluster around a cozy meadow in the sunlit hemisphere of Terra Minor
        let anchor = Vec3::new(0.58, 0.42, 0.35).normalize();
        let ref_v = if anchor.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        let t1 = anchor.cross(ref_v).normalize();
        let t2 = anchor.cross(t1).normalize();
        let radial = 0.025 + ((idx % 5) as f32) * 0.012;
        let base_dir = (anchor + (t1 * ang.cos() + t2 * (ang.sin() + lat * 0.25)) * radial).normalize();
        let land_dir = vol.find_dry_land_dir(base_dir);
        let surf_r = vol.ground_radius_at_dir(land_dir);
        let local_pos = land_dir * (surf_r + 0.04);
        let up = land_dir;
        let facing = up.cross(Vec3::Y).normalize_or_zero();
        let facing = if facing.length_squared() < 0.01 { Vec3::X } else { facing };

        let mut tech = TechKnowledge::new();
        if cfg.start_era == StartEra::Settled {
            tech.seed_settled_starter();
        } else if idx % 3 == 0 {
            tech.learn(TechId::Foraging);
        } else if idx % 3 == 1 {
            tech.learn(TechId::Knapping);
        }

        let name = NAMES[idx % NAMES.len()].to_string();
        let mut bio = Vec::new();
        bio.push(format!("Day 1: Arrived on Terra Minor ({})", cfg.start_era.label()));

        Self {
            id,
            name,
            body_id,
            local_pos,
            local_vel: Vec3::ZERO,
            facing,
            walk_phase: (idx as f32) * 0.9,
            alive: true,
            player_controlled: false,
            birth_day: 1,
            death_day: None,
            cause_of_death: None,
            age_days: 18.0 + (idx % 9) as f32 * 2.5,
            max_age_days: 72.0 + ((seed_mix >> 24) % 26) as f32,
            generation: 0,
            parent_a: None,
            parent_b: None,
            tribe_id: None,
            hunger: 84.0 - (idx % 4) as f32 * 6.0,
            energy: 88.0 - (idx % 3) as f32 * 7.0,
            warmth: 78.0 - (idx % 5) as f32 * 5.0,
            social: 72.0,
            health: 100.0,
            wood: if cfg.start_era == StartEra::Settled { 3 } else { 1 },
            stone: if cfg.start_era == StartEra::Settled { 2 } else { 0 },
            iron: 0,
            food: if cfg.start_era == StartEra::Settled { 3 } else { 1 },
            weapon: if cfg.start_era == StartEra::Settled {
                WeaponKind::WoodClub
            } else {
                WeaponKind::None
            },
            tech,
            goal: GoapGoal::ExploreWorld,
            action: GoapAction::WanderExplore,
            planned_chain: vec![GoapAction::WanderExplore],
            action_timer: 0.2 + (idx % 5) as f32 * 0.25,
            replan_timer: 0.1 * (idx as f32),
            teach_cooldown: 0.0,
            reproduce_cooldown: 12.0,
            target_local: None,
            target_block: None,
            target_entity: None,
            waypoints: VecDeque::new(),
            tunic_color: PALETTE[idx % PALETTE.len()],
            hair_color: HAIR_PALETTE[idx % HAIR_PALETTE.len()],
            biography: bio,
        }
    }

    pub fn push_bio(&mut self, entry: String) {
        self.biography.push(entry);
        if self.biography.len() > 16 {
            self.biography.remove(0);
        }
    }

    /// Tangent speed-aligned local coordinate axes for rendering/stepping on a spinning sphere.
    pub fn local_up(&self) -> Vec3 {
        self.local_pos.normalize_or_zero()
    }
}

// ---------- Spherical Surface A* Pathfinding ----------

const CUBE_GRID_N: i32 = 32;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
struct SphereCell {
    face: u8,
    u: i32,
    v: i32,
}

fn dir_to_cell(d: Vec3) -> SphereCell {
    let v = d.normalize_or_zero();
    let ax = v.x.abs();
    let ay = v.y.abs();
    let az = v.z.abs();
    let (face, sc, tc, ma) = if ax >= ay && ax >= az {
        if v.x >= 0.0 {
            (0, -v.z, -v.y, ax)
        } else {
            (1, v.z, -v.y, ax)
        }
    } else if ay >= ax && ay >= az {
        if v.y >= 0.0 {
            (2, v.x, v.z, ay)
        } else {
            (3, v.x, -v.z, ay)
        }
    } else if v.z >= 0.0 {
        (4, v.x, -v.y, az)
    } else {
        (5, -v.x, -v.y, az)
    };
    let inv = 1.0 / ma.max(1e-4);
    let nu = ((sc * inv * 0.5 + 0.5) * CUBE_GRID_N as f32)
        .floor()
        .clamp(0.0, (CUBE_GRID_N - 1) as f32) as i32;
    let nv = ((tc * inv * 0.5 + 0.5) * CUBE_GRID_N as f32)
        .floor()
        .clamp(0.0, (CUBE_GRID_N - 1) as f32) as i32;
    SphereCell {
        face,
        u: nu,
        v: nv,
    }
}

fn cell_to_dir(c: SphereCell) -> Vec3 {
    let su = ((c.u as f32 + 0.5) / CUBE_GRID_N as f32) * 2.0 - 1.0;
    let sv = ((c.v as f32 + 0.5) / CUBE_GRID_N as f32) * 2.0 - 1.0;
    let raw = match c.face {
        0 => Vec3::new(1.0, -sv, -su),
        1 => Vec3::new(-1.0, -sv, su),
        2 => Vec3::new(su, 1.0, sv),
        3 => Vec3::new(su, -1.0, -sv),
        4 => Vec3::new(su, -sv, 1.0),
        _ => Vec3::new(-su, -sv, -1.0),
    };
    raw.normalize()
}

#[derive(Clone, Copy)]
struct AStarOpen {
    f_score: i32,
    cell: SphereCell,
}

impl Ord for AStarOpen {
    fn cmp(&self, other: &Self) -> Ordering {
        other.f_score.cmp(&self.f_score)
    }
}

impl PartialOrd for AStarOpen {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl PartialEq for AStarOpen {
    fn eq(&self, other: &Self) -> bool {
        self.f_score == other.f_score && self.cell == other.cell
    }
}

impl Eq for AStarOpen {}

/// Computes a smoothed geodesic surface path across undulating terrain voxels
/// using Cube-Sphere tangent A*, avoiding deep ocean unless `allow_water` is set.
pub fn spherical_surface_path(
    vol: &PlanetVoxelVolume,
    start_local: Vec3,
    goal_local: Vec3,
    allow_water: bool,
) -> VecDeque<Vec3> {
    let s_dir = start_local.normalize_or_zero();
    let g_dir = goal_local.normalize_or_zero();
    if s_dir.length_squared() < 1e-4 || g_dir.length_squared() < 1e-4 {
        return VecDeque::from([goal_local]);
    }
    if s_dir.distance(g_dir) < 0.16 {
        let gr = vol.ground_radius_at_dir(g_dir);
        return VecDeque::from([g_dir * (gr + 0.04)]);
    }

    let start_cell = dir_to_cell(s_dir);
    let goal_cell = dir_to_cell(g_dir);
    let mut open = BinaryHeap::new();
    let mut came_from: HashMap<SphereCell, SphereCell> = HashMap::new();
    let mut g_score: HashMap<SphereCell, i32> = HashMap::new();
    let mut closed: HashSet<SphereCell> = HashSet::new();

    g_score.insert(start_cell, 0);
    open.push(AStarOpen {
        f_score: (s_dir.distance(g_dir) * 100.0) as i32,
        cell: start_cell,
    });

    let ang_step = 1.65 / CUBE_GRID_N as f32;
    let mut best_cell = start_cell;
    let mut best_h = i32::MAX;
    let mut exp = 0;

    while let Some(cur) = open.pop() {
        if cur.cell == goal_cell || exp >= 220 {
            best_cell = cur.cell;
            break;
        }
        if !closed.insert(cur.cell) {
            continue;
        }
        exp += 1;
        let cur_dir = cell_to_dir(cur.cell);
        let cur_r = vol.ground_radius_at_dir(cur_dir);
        let h_now = (cur_dir.distance(g_dir) * 100.0) as i32;
        if h_now < best_h {
            best_h = h_now;
            best_cell = cur.cell;
        }

        let ref_v = if cur_dir.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
        let t1 = cur_dir.cross(ref_v).normalize();
        let t2 = cur_dir.cross(t1).normalize();
        let cur_g = *g_score.get(&cur.cell).unwrap_or(&0);

        for (du, dv) in [
            (1.0_f32, 0.0_f32),
            (-1.0, 0.0),
            (0.0, 1.0),
            (0.0, -1.0),
            (0.72, 0.72),
            (-0.72, 0.72),
            (0.72, -0.72),
            (-0.72, -0.72),
        ] {
            let n_dir = (cur_dir + (t1 * du + t2 * dv) * ang_step).normalize();
            let n_cell = dir_to_cell(n_dir);
            if n_cell == cur.cell || closed.contains(&n_cell) {
                continue;
            }
            let c_dir = cell_to_dir(n_cell);
            let submerged = vol.is_submerged_at_dir(c_dir);
            if submerged && !allow_water && n_cell != goal_cell {
                continue;
            }
            let next_r = vol.ground_radius_at_dir(c_dir);
            let slope = (next_r - cur_r).abs();
            // Reject sheer multi-voxel vertical cliff walls unless minor climb
            if slope > vol.voxel_size * 2.6 {
                continue;
            }
            let step_cost = 10 + (slope * 10.0) as i32 + if submerged { 24 } else { 0 };
            let tent_g = cur_g + step_cost;
            if tent_g < *g_score.get(&n_cell).unwrap_or(&i32::MAX) {
                came_from.insert(n_cell, cur.cell);
                g_score.insert(n_cell, tent_g);
                let h = (c_dir.distance(g_dir) * 100.0) as i32;
                open.push(AStarOpen {
                    f_score: tent_g + h,
                    cell: n_cell,
                });
            }
        }
    }

    let mut path = Vec::new();
    let mut trace = best_cell;
    while let Some(&prev) = came_from.get(&trace) {
        let d = cell_to_dir(trace);
        let r = vol.ground_radius_at_dir(d);
        path.push(d * (r + 0.04));
        trace = prev;
    }
    path.reverse();
    let gr = vol.ground_radius_at_dir(g_dir);
    path.push(g_dir * (gr + 0.04));
    VecDeque::from(path)
}

/// Evaluates urgent needs, GOAP plan, spherical steering, voxel ground snapping,
/// physical resource extraction, campfire/shelter building, object research, and peer teaching.
pub fn step_colonists(
    colonists: &mut Vec<Colonist>,
    structures: &mut Vec<WorldStructure>,
    next_entity_id: &mut u64,
    volumes: &mut [Option<&mut PlanetVoxelVolume>],
    sun_local_dirs: &[Vec3],
    day_count: u32,
    dt: f64,
) -> (Vec<String>, Vec<(usize, IVec3, Vec3)>) {
    let dt_f = dt as f32;
    let mut highlights = Vec::new();
    let mut dig_events = Vec::new();

    // Precompute neighbor & structure snapshots for fast O(N) queries without aliasing borrows
    #[derive(Clone)]
    struct PeerSnap {
        id: u64,
        body_id: usize,
        local_pos: Vec3,
        known_count: usize,
    }
    let peer_snaps: Vec<PeerSnap> = colonists
        .iter()
        .filter(|c| c.alive)
        .map(|c| PeerSnap {
            id: c.id,
            body_id: c.body_id,
            local_pos: c.local_pos,
            known_count: c.tech.known.len(),
        })
        .collect();

    // Update each living colonist
    for i in 0..colonists.len() {
        if !colonists[i].alive {
            continue;
        }
        let body_id = colonists[i].body_id;
        let Some(Some(ref mut vol)) = volumes.get_mut(body_id) else {
            continue;
        };
        let sun_dir = sun_local_dirs.get(body_id).copied().unwrap_or(Vec3::Y);
        let loc_dir = colonists[i].local_pos.normalize_or_zero();
        let insolation = loc_dir.dot(sun_dir); // >0 day, <0 night

        // Passive needs drift
        colonists[i].age_days += dt_f / 24.0;
        colonists[i].hunger = (colonists[i].hunger - dt_f * 0.42).clamp(0.0, 100.0);
        colonists[i].energy = (colonists[i].energy - dt_f * 0.34).clamp(0.0, 100.0);
        colonists[i].social = (colonists[i].social - dt_f * 0.25).clamp(0.0, 100.0);
        colonists[i].teach_cooldown = (colonists[i].teach_cooldown - dt_f).max(0.0);
        colonists[i].reproduce_cooldown = (colonists[i].reproduce_cooldown - dt_f).max(0.0);
        colonists[i].replan_timer = (colonists[i].replan_timer - dt_f).max(0.0);

        let near_fire = structures
            .iter()
            .filter(|s| s.body_id == body_id && s.kind == StructureKind::Campfire)
            .min_by(|a, b| {
                a.local_pos
                    .distance_squared(colonists[i].local_pos)
                    .partial_cmp(&b.local_pos.distance_squared(colonists[i].local_pos))
                    .unwrap_or(Ordering::Equal)
            })
            .map(|s| (s.local_pos, s.local_pos.distance(colonists[i].local_pos)));

        let near_shelter = structures
            .iter()
            .filter(|s| s.body_id == body_id && s.kind == StructureKind::Shelter)
            .min_by(|a, b| {
                a.local_pos
                    .distance_squared(colonists[i].local_pos)
                    .partial_cmp(&b.local_pos.distance_squared(colonists[i].local_pos))
                    .unwrap_or(Ordering::Equal)
            })
            .map(|s| (s.local_pos, s.local_pos.distance(colonists[i].local_pos)));

        let has_fire_nearby = near_fire.as_ref().map_or(false, |(_, d)| *d < 11.0);
        let has_shelter_nearby = near_shelter.as_ref().map_or(false, |(_, d)| *d < 13.0);

        // Warmth responds to solar day/night + campfires + shelters
        let ambient_rate = if near_fire.as_ref().map_or(false, |(_, d)| *d < 3.6) {
            8.5
        } else if insolation > 0.1 {
            1.4
        } else {
            -1.05 * (if has_shelter_nearby { 0.45 } else { 1.0 })
        };
        colonists[i].warmth = (colonists[i].warmth + ambient_rate * dt_f).clamp(0.0, 100.0);

        if colonists[i].hunger <= 1.0 || colonists[i].warmth <= 1.0 {
            colonists[i].health = (colonists[i].health - dt_f * 1.6).max(0.0);
        } else if colonists[i].hunger > 35.0 && colonists[i].warmth > 25.0 {
            colonists[i].health = (colonists[i].health + dt_f * 0.65).min(100.0);
        }

        if colonists[i].player_controlled {
            let snap_dir = colonists[i].local_pos.normalize_or_zero();
            let snap_r = vol.ground_radius_at_dir(snap_dir);
            colonists[i].local_pos = snap_dir * (snap_r + 0.04);
            continue;
        }

        // Closest peer for local social / face-to-face teaching
        let nearest_peer = peer_snaps
            .iter()
            .filter(|p| p.id != colonists[i].id && p.body_id == body_id)
            .min_by(|a, b| {
                a.local_pos
                    .distance_squared(colonists[i].local_pos)
                    .partial_cmp(&b.local_pos.distance_squared(colonists[i].local_pos))
                    .unwrap_or(Ordering::Equal)
            })
            .cloned();

        // Replan GOAP goal when action finishes or urgent need arises
        let urgent_starving = colonists[i].hunger < 32.0 && colonists[i].action != GoapAction::ForageBerries && colonists[i].action != GoapAction::EatCarriedFood;
        let urgent_cold = colonists[i].warmth < 28.0 && colonists[i].action != GoapAction::WarmAtCampfire && colonists[i].action != GoapAction::BuildCampfire;

        if colonists[i].replan_timer <= 0.0 || urgent_starving || urgent_cold {
            let goal = if colonists[i].hunger < 45.0 {
                GoapGoal::SatisfyHunger
            } else if colonists[i].warmth < 38.0 {
                GoapGoal::RecoverWarmth
            } else if colonists[i].energy < 30.0 {
                GoapGoal::RecoverEnergy
            } else if !has_fire_nearby {
                GoapGoal::EstablishCamp
            } else if !has_shelter_nearby && colonists[i].tech.has(TechId::ShelterBuilding) {
                GoapGoal::BuildHome
            } else if colonists[i].teach_cooldown <= 0.0
                && nearest_peer
                    .as_ref()
                    .map_or(false, |p| p.local_pos.distance(colonists[i].local_pos) < 8.5 && p.known_count != colonists[i].tech.known.len())
            {
                GoapGoal::ShareKnowledge
            } else if colonists[i].tech.known.len() < 8 && ((colonists[i].id + day_count as u64) % 3 != 0) {
                GoapGoal::DiscoverCraft
            } else {
                GoapGoal::ExploreWorld
            };

            let state = GoapState {
                hunger_ok: colonists[i].hunger >= 55.0,
                warmth_ok: colonists[i].warmth >= 55.0,
                energy_ok: colonists[i].energy >= 55.0,
                social_ok: colonists[i].social >= 70.0,
                has_food: colonists[i].food > 0,
                has_wood: colonists[i].wood >= 2,
                has_stone: colonists[i].stone >= 2,
                has_iron: colonists[i].iron >= 1,
                near_campfire: has_fire_nearby,
                near_shelter: has_shelter_nearby,
                peer_nearby: nearest_peer
                    .as_ref()
                    .map_or(false, |p| p.local_pos.distance(colonists[i].local_pos) < 10.0),
                learned_tech: false,
                has_weapon: colonists[i].weapon != WeaponKind::None,
                soil_fertile: true,
                planted_crop: false,
                has_ripe_crop: structures
                    .iter()
                    .any(|s| s.body_id == body_id && s.kind == StructureKind::CropPlot && s.progress >= 0.99),
                drought_severe: false,
                explored: false,
            };

            let (next_act, chain) = plan_goal(state, goal, &colonists[i].tech);
            colonists[i].goal = goal;
            colonists[i].action = next_act;
            colonists[i].planned_chain = chain;
            colonists[i].replan_timer = 5.5;
            colonists[i].action_timer = 1.6;
            colonists[i].target_block = None;
            colonists[i].waypoints.clear();

            // Pick target coordinate for action
            let lp = colonists[i].local_pos;
            let picked_target: Option<(Vec3, Option<IVec3>)> = match next_act {
                GoapAction::ForageBerries | GoapAction::GatherWood => {
                    if let Some((c, _, wp)) =
                        vol.find_nearest_surface_block(lp, &[BlockId::Leaves, BlockId::Wood, BlockId::Grass], 18)
                    {
                        Some((wp, Some(c)))
                    } else {
                        None
                    }
                }
                GoapAction::MineStone => {
                    vol.find_nearest_surface_block(lp, &[BlockId::Stone, BlockId::CaveStone, BlockId::OreCopper], 18)
                        .map(|(c, _, wp)| (wp, Some(c)))
                }
                GoapAction::MineIron => {
                    vol.find_nearest_surface_block(lp, &[BlockId::OreIron, BlockId::Stone], 18)
                        .map(|(c, _, wp)| (wp, Some(c)))
                }
                GoapAction::StudyObject => {
                    vol.find_nearest_surface_block(
                        lp,
                        &[BlockId::Stone, BlockId::Wood, BlockId::OreIron, BlockId::Leaves, BlockId::Grass, BlockId::Sand],
                        18,
                    )
                    .map(|(c, _, wp)| (wp, Some(c)))
                }
                GoapAction::WarmAtCampfire => near_fire.as_ref().map(|(p, _)| (*p, None)),
                GoapAction::RestAtCamp => near_shelter
                    .as_ref()
                    .or(near_fire.as_ref())
                    .map(|(p, _)| (*p, None)),
                GoapAction::SocializeTeach => nearest_peer.as_ref().map(|p| {
                    colonists[i].target_entity = Some(p.id);
                    (p.local_pos, None)
                }),
                GoapAction::BuildCampfire | GoapAction::BuildShelter => {
                    let ang_step = (4.4 / (vol.radius_voxels * vol.voxel_size).max(15.0)).clamp(0.03, 0.22);
                    let offset_dir = (lp.normalize() + colonists[i].facing * ang_step).normalize();
                    let land = vol.find_dry_land_dir(offset_dir);
                    Some((land * (vol.ground_radius_at_dir(land) + 0.04), None))
                }
                GoapAction::EatCarriedFood => Some((lp, None)),
                _ => {
                    // Pick an exploratory waypoint along sphere tangent
                    let seed = (colonists[i].id as f32) * 1.7 + day_count as f32 * 0.8 + colonists[i].walk_phase;
                    let up = lp.normalize_or_zero();
                    let ref_v = if up.y.abs() > 0.9 { Vec3::X } else { Vec3::Y };
                    let t1 = up.cross(ref_v).normalize();
                    let t2 = up.cross(t1).normalize();
                    let wander_ang = (10.5 / (vol.radius_voxels * vol.voxel_size).max(15.0)).clamp(0.07, 0.42);
                    let cand_dir = (up + (t1 * seed.cos() + t2 * seed.sin()) * wander_ang).normalize();
                    let dry = vol.find_dry_land_dir(cand_dir);
                    Some((dry * (vol.ground_radius_at_dir(dry) + 0.04), None))
                }
            };

            if let Some((tgt, blk)) = picked_target {
                colonists[i].target_local = Some(tgt);
                colonists[i].target_block = blk;
                colonists[i].waypoints = spherical_surface_path(vol, lp, tgt, false);
            }
        }

        // Move along spherical waypoints
        let mut arrived = true;
        if let Some(wp) = colonists[i].waypoints.front().copied() {
            let cur_dir = colonists[i].local_pos.normalize_or_zero();
            let wp_dir = wp.normalize_or_zero();
            let arc_dist = cur_dir.distance(wp_dir) * colonists[i].local_pos.length().max(10.0);
            if arc_dist <= 0.75 {
                colonists[i].waypoints.pop_front();
                arrived = colonists[i].waypoints.is_empty();
            } else {
                arrived = false;
                let to_wp = wp - colonists[i].local_pos;
                let tangent = (to_wp - cur_dir * to_wp.dot(cur_dir)).normalize_or_zero();
                if tangent.length_squared() > 1e-4 {
                    let speed = 2.6_f32;
                    let step = tangent * (speed * dt_f);
                    let next_pos = colonists[i].local_pos + step;
                    let next_dir = next_pos.normalize_or_zero();
                    let next_r = vol.ground_radius_at_dir(next_dir);
                    colonists[i].local_pos = next_dir * (next_r + 0.04);
                    colonists[i].facing = tangent;
                    colonists[i].walk_phase =
                        (colonists[i].walk_phase + dt_f * 6.5).rem_euclid(std::f32::consts::TAU);
                }
            }
        }

        // Execute arrived action
        let cur_dir = colonists[i].local_pos.normalize_or_zero();
        if arrived {
            colonists[i].action_timer -= dt_f;
            if colonists[i].action_timer <= 0.0 {
                let act = colonists[i].action;
                match act {
                    GoapAction::EatCarriedFood => {
                        if colonists[i].food > 0 {
                            colonists[i].food -= 1;
                            colonists[i].hunger = (colonists[i].hunger + 44.0).min(100.0);
                        }
                    }
                    GoapAction::ForageBerries => {
                        colonists[i].food = (colonists[i].food + 2).min(12);
                        colonists[i].hunger = (colonists[i].hunger + 36.0).min(100.0);
                        let _ = colonists[i].tech.advance_research(TechId::Foraging, 0.35);
                    }
                    GoapAction::GatherWood => {
                        colonists[i].wood = (colonists[i].wood + 2).min(18);
                        if let Some(bc) = colonists[i].target_block {
                            let blk = vol.get_block(bc);
                            if blk == BlockId::Wood || blk == BlockId::Leaves {
                                let _ = vol.dig_voxel(bc);
                                dig_events.push((body_id, bc, cur_dir));
                            }
                        }
                        if let Some(unlocked) = colonists[i].tech.advance_research(TechId::Carpentry, 0.45) {
                            let msg = format!("{} discovered {}!", colonists[i].name, unlocked.display_name());
                            colonists[i].push_bio(format!("Day {}: Discovered {}", day_count, unlocked.display_name()));
                            highlights.push(msg);
                        }
                    }
                    GoapAction::MineStone => {
                        colonists[i].stone = (colonists[i].stone + 2).min(18);
                        if let Some(bc) = colonists[i].target_block {
                            let blk = vol.get_block(bc);
                            if blk == BlockId::Stone || blk == BlockId::CaveStone {
                                let _ = vol.dig_voxel(bc);
                                dig_events.push((body_id, bc, cur_dir));
                            }
                        }
                        if let Some(unlocked) = colonists[i].tech.advance_research(TechId::Knapping, 0.55) {
                            let msg = format!("{} mastered {}!", colonists[i].name, unlocked.display_name());
                            colonists[i].push_bio(format!("Day {}: Mastered {}", day_count, unlocked.display_name()));
                            highlights.push(msg);
                        }
                    }
                    GoapAction::MineIron => {
                        colonists[i].iron = (colonists[i].iron + 1).min(12);
                        if let Some(bc) = colonists[i].target_block {
                            if vol.get_block(bc) == BlockId::OreIron {
                                let _ = vol.dig_voxel(bc);
                                dig_events.push((body_id, bc, cur_dir));
                            }
                        }
                    }
                    GoapAction::BuildCampfire => {
                        if colonists[i].wood >= 1 {
                            colonists[i].wood -= 1;
                            let sid = *next_entity_id;
                            *next_entity_id += 1;
                            structures.push(WorldStructure {
                                id: sid,
                                body_id,
                                kind: StructureKind::Campfire,
                                local_pos: colonists[i].local_pos,
                                normal: cur_dir,
                                builder_id: Some(colonists[i].id),
                                tribe_id: colonists[i].tribe_id,
                                built_day: day_count,
                                label: format!("{}'s Hearth", colonists[i].name),
                                epitaph: String::new(),
                                progress: 1.0,
                            });
                            colonists[i].warmth = (colonists[i].warmth + 25.0).min(100.0);
                            let msg = format!("{} lit a Campfire on Day {}", colonists[i].name, day_count);
                            colonists[i].push_bio(format!("Day {}: Lit a campfire", day_count));
                            highlights.push(msg);
                        }
                    }
                    GoapAction::BuildShelter => {
                        if colonists[i].wood >= 2 && colonists[i].stone >= 1 {
                            colonists[i].wood -= 2;
                            colonists[i].stone -= 1;
                            let sid = *next_entity_id;
                            *next_entity_id += 1;
                            structures.push(WorldStructure {
                                id: sid,
                                body_id,
                                kind: StructureKind::Shelter,
                                local_pos: colonists[i].local_pos + colonists[i].facing * 0.7,
                                normal: cur_dir,
                                builder_id: Some(colonists[i].id),
                                tribe_id: colonists[i].tribe_id,
                                built_day: day_count,
                                label: format!("{}'s Shelter", colonists[i].name),
                                epitaph: String::new(),
                                progress: 1.0,
                            });
                            let msg = format!("{} raised a Shelter on Day {}", colonists[i].name, day_count);
                            colonists[i].push_bio(format!("Day {}: Built a shelter", day_count));
                            highlights.push(msg);
                        }
                    }
                    GoapAction::WarmAtCampfire => {
                        colonists[i].warmth = (colonists[i].warmth + 35.0).min(100.0);
                    }
                    GoapAction::RestAtCamp => {
                        colonists[i].energy = (colonists[i].energy + 42.0).min(100.0);
                    }
                    GoapAction::StudyObject => {
                        let studied = colonists[i]
                            .target_block
                            .map(|c| vol.get_block(c))
                            .unwrap_or(BlockId::Stone);
                        let target_tech = colonists[i].tech.pick_research_target(studied);
                        if let Some(t) = target_tech {
                            if let Some(unlocked) = colonists[i].tech.advance_research(t, 0.75) {
                                let msg = format!(
                                    "{} invented {} studying {}",
                                    colonists[i].name,
                                    unlocked.display_name(),
                                    studied.display_name()
                                );
                                colonists[i].push_bio(format!(
                                    "Day {}: Discovered {}",
                                    day_count,
                                    unlocked.display_name()
                                ));
                                highlights.push(msg);
                            }
                        }
                    }
                    GoapAction::SocializeTeach => {
                        colonists[i].social = (colonists[i].social + 28.0).min(100.0);
                        colonists[i].teach_cooldown = 9.0;
                    }
                    GoapAction::WanderExplore
                    | GoapAction::CraftWeapon
                    | GoapAction::TillAndSow
                    | GoapAction::HarvestCrop
                    | GoapAction::MigrateStep => {}
                }
                colonists[i].replan_timer = 0.0;
            }
        }

        // Ground snap radially after terrain actions so digging under feet settles immediately
        let snap_dir = colonists[i].local_pos.normalize_or_zero();
        let snap_r = vol.ground_radius_at_dir(snap_dir);
        colonists[i].local_pos = snap_dir * (snap_r + 0.04);
    }

    // Face-to-face knowledge exchange (strictly proximity <= 4.5m, zero global sync)
    let n = colonists.len();
    for i in 0..n {
        if !colonists[i].alive || colonists[i].action != GoapAction::SocializeTeach {
            continue;
        }
        let Some(peer_id) = colonists[i].target_entity else {
            continue;
        };
        let Some(j) = colonists.iter().position(|c| c.id == peer_id && c.alive) else {
            continue;
        };
        if i == j || colonists[i].body_id != colonists[j].body_id {
            continue;
        }
        if colonists[i].local_pos.distance(colonists[j].local_pos) <= 4.8 {
            if let Some(t) = colonists[i].tech.teachable_to(&colonists[j].tech) {
                let teacher_name = colonists[i].name.clone();
                let student_name = colonists[j].name.clone();
                colonists[j].tech.learn(t);
                colonists[j].social = (colonists[j].social + 22.0).min(100.0);
                colonists[j].push_bio(format!("Day {}: Learned {} from {}", day_count, t.display_name(), teacher_name));
                colonists[i].push_bio(format!("Day {}: Taught {} to {}", day_count, t.display_name(), student_name));
                highlights.push(format!("{} taught {} to {}", teacher_name, t.display_name(), student_name));
                colonists[i].target_entity = None;
            } else if let Some(t) = colonists[j].tech.teachable_to(&colonists[i].tech) {
                let teacher_name = colonists[j].name.clone();
                let student_name = colonists[i].name.clone();
                colonists[i].tech.learn(t);
                colonists[i].push_bio(format!("Day {}: Learned {} from {}", day_count, t.display_name(), teacher_name));
                colonists[j].push_bio(format!("Day {}: Taught {} to {}", day_count, t.display_name(), student_name));
                highlights.push(format!("{} taught {} to {}", teacher_name, t.display_name(), student_name));
                colonists[i].target_entity = None;
            }
        }
    }

    (highlights, dig_events)
}
