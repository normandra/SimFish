use std::collections::BinaryHeap;
use std::cmp::Ordering;

use crate::sim::tech::{TechId, TechKnowledge};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum GoapGoal {
    SatisfyHunger,
    RecoverWarmth,
    RecoverEnergy,
    EstablishCamp,
    BuildHome,
    DiscoverCraft,
    ShareKnowledge,
    ExploreWorld,
    PrepareFarming,
    HarvestCrops,
    MigrateLand,
}

impl GoapGoal {
    pub fn label(self) -> &'static str {
        match self {
            GoapGoal::SatisfyHunger => "Find Food",
            GoapGoal::RecoverWarmth => "Seek Warmth",
            GoapGoal::RecoverEnergy => "Rest & Recover",
            GoapGoal::EstablishCamp => "Light Hearth",
            GoapGoal::BuildHome => "Raise Shelter",
            GoapGoal::DiscoverCraft => "Study & Innovate",
            GoapGoal::ShareKnowledge => "Meet & Teach",
            GoapGoal::ExploreWorld => "Scout Terrain",
            GoapGoal::PrepareFarming => "Tend Farm Plot",
            GoapGoal::HarvestCrops => "Harvest Crops",
            GoapGoal::MigrateLand => "Migrate for Rain",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum GoapAction {
    EatCarriedFood,
    ForageBerries,
    GatherWood,
    MineStone,
    MineIron,
    BuildCampfire,
    BuildShelter,
    WarmAtCampfire,
    RestAtCamp,
    StudyObject,
    SocializeTeach,
    CraftWeapon,
    TillAndSow,
    HarvestCrop,
    MigrateStep,
    WanderExplore,
}

impl GoapAction {
    pub fn label(self) -> &'static str {
        match self {
            GoapAction::EatCarriedFood => "Eating rations",
            GoapAction::ForageBerries => "Foraging wild food",
            GoapAction::GatherWood => "Chopping timber",
            GoapAction::MineStone => "Quarrying stone",
            GoapAction::MineIron => "Mining ore",
            GoapAction::BuildCampfire => "Building campfire",
            GoapAction::BuildShelter => "Constructing shelter",
            GoapAction::WarmAtCampfire => "Warming by hearth",
            GoapAction::RestAtCamp => "Resting safely",
            GoapAction::StudyObject => "Inspecting world voxels",
            GoapAction::SocializeTeach => "Teaching & bonding",
            GoapAction::CraftWeapon => "Forging tool/weapon",
            GoapAction::TillAndSow => "Tilling & sowing",
            GoapAction::HarvestCrop => "Harvesting grain",
            GoapAction::MigrateStep => "Migrating to greener land",
            GoapAction::WanderExplore => "Exploring planet",
        }
    }

    pub fn cost(self) -> u32 {
        match self {
            GoapAction::EatCarriedFood => 1,
            GoapAction::WarmAtCampfire | GoapAction::RestAtCamp | GoapAction::SocializeTeach => 2,
            GoapAction::ForageBerries | GoapAction::StudyObject | GoapAction::HarvestCrop => 2,
            GoapAction::GatherWood | GoapAction::MineStone | GoapAction::TillAndSow => 3,
            GoapAction::BuildCampfire | GoapAction::CraftWeapon | GoapAction::MigrateStep => 4,
            GoapAction::MineIron | GoapAction::BuildShelter => 5,
            GoapAction::WanderExplore => 6,
        }
    }

    pub fn can_perform(self, s: &GoapState, tech: &TechKnowledge) -> bool {
        match self {
            GoapAction::EatCarriedFood => s.has_food,
            GoapAction::ForageBerries => true,
            GoapAction::GatherWood => true,
            GoapAction::MineStone => tech.has(TechId::Knapping) || s.has_stone == false,
            GoapAction::MineIron => tech.has(TechId::Metallurgy),
            GoapAction::BuildCampfire => {
                !s.near_campfire && s.has_wood && tech.has(TechId::Firemaking)
            }
            GoapAction::BuildShelter => {
                !s.near_shelter
                    && s.has_wood
                    && s.has_stone
                    && tech.has(TechId::ShelterBuilding)
            }
            GoapAction::WarmAtCampfire => s.near_campfire,
            GoapAction::RestAtCamp => true,
            GoapAction::StudyObject => true,
            GoapAction::SocializeTeach => s.peer_nearby,
            GoapAction::CraftWeapon => {
                !s.has_weapon && (s.has_wood || s.has_stone || s.has_iron) && tech.has(TechId::Knapping)
            }
            GoapAction::TillAndSow => {
                tech.has(TechId::Agriculture) && s.soil_fertile && !s.has_ripe_crop
            }
            GoapAction::HarvestCrop => s.has_ripe_crop,
            GoapAction::MigrateStep => s.drought_severe,
            GoapAction::WanderExplore => true,
        }
    }

    pub fn apply(self, mut s: GoapState) -> GoapState {
        match self {
            GoapAction::EatCarriedFood => {
                s.hunger_ok = true;
                s.has_food = false;
            }
            GoapAction::ForageBerries => {
                s.has_food = true;
                s.hunger_ok = true;
            }
            GoapAction::GatherWood => s.has_wood = true,
            GoapAction::MineStone => s.has_stone = true,
            GoapAction::MineIron => s.has_iron = true,
            GoapAction::BuildCampfire => {
                s.has_wood = false;
                s.near_campfire = true;
                s.warmth_ok = true;
            }
            GoapAction::BuildShelter => {
                s.has_wood = false;
                s.has_stone = false;
                s.near_shelter = true;
                s.energy_ok = true;
            }
            GoapAction::WarmAtCampfire => s.warmth_ok = true,
            GoapAction::RestAtCamp => s.energy_ok = true,
            GoapAction::StudyObject => s.learned_tech = true,
            GoapAction::SocializeTeach => s.social_ok = true,
            GoapAction::CraftWeapon => s.has_weapon = true,
            GoapAction::TillAndSow => s.planted_crop = true,
            GoapAction::HarvestCrop => {
                s.has_ripe_crop = false;
                s.has_food = true;
                s.hunger_ok = true;
            }
            GoapAction::MigrateStep => {
                s.drought_severe = false;
                s.soil_fertile = true;
            }
            GoapAction::WanderExplore => {
                s.explored = true;
            }
        }
        s
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub struct GoapState {
    pub hunger_ok: bool,
    pub warmth_ok: bool,
    pub energy_ok: bool,
    pub social_ok: bool,
    pub has_food: bool,
    pub has_wood: bool,
    pub has_stone: bool,
    pub has_iron: bool,
    pub near_campfire: bool,
    pub near_shelter: bool,
    pub peer_nearby: bool,
    pub learned_tech: bool,
    pub has_weapon: bool,
    pub soil_fertile: bool,
    pub planted_crop: bool,
    pub has_ripe_crop: bool,
    pub drought_severe: bool,
    pub explored: bool,
}

impl GoapState {
    pub fn satisfies(self, goal: GoapGoal) -> bool {
        match goal {
            GoapGoal::SatisfyHunger => self.hunger_ok,
            GoapGoal::RecoverWarmth => self.warmth_ok,
            GoapGoal::RecoverEnergy => self.energy_ok,
            GoapGoal::EstablishCamp => self.near_campfire,
            GoapGoal::BuildHome => self.near_shelter,
            GoapGoal::DiscoverCraft => self.learned_tech,
            GoapGoal::ShareKnowledge => self.social_ok,
            GoapGoal::ExploreWorld => self.explored,
            GoapGoal::PrepareFarming => self.planted_crop,
            GoapGoal::HarvestCrops => self.has_food,
            GoapGoal::MigrateLand => !self.drought_severe,
        }
    }
}

const PLAN_ACTIONS: [GoapAction; 16] = [
    GoapAction::EatCarriedFood,
    GoapAction::ForageBerries,
    GoapAction::HarvestCrop,
    GoapAction::GatherWood,
    GoapAction::MineStone,
    GoapAction::MineIron,
    GoapAction::BuildCampfire,
    GoapAction::BuildShelter,
    GoapAction::WarmAtCampfire,
    GoapAction::RestAtCamp,
    GoapAction::StudyObject,
    GoapAction::SocializeTeach,
    GoapAction::CraftWeapon,
    GoapAction::TillAndSow,
    GoapAction::MigrateStep,
    GoapAction::WanderExplore,
];

#[derive(Clone, Eq, PartialEq)]
struct SearchNode {
    cost: u32,
    depth: u8,
    state: GoapState,
    chain: Vec<GoapAction>,
}

impl Ord for SearchNode {
    fn cmp(&self, other: &Self) -> Ordering {
        other
            .cost
            .cmp(&self.cost)
            .then_with(|| other.depth.cmp(&self.depth))
    }
}

impl PartialOrd for SearchNode {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

/// Forward-Dijkstra GOAP planner bounded to 5 steps; returns the first action
/// and full readable action chain to achieve `goal`.
pub fn plan_goal(
    initial: GoapState,
    goal: GoapGoal,
    tech: &TechKnowledge,
) -> (GoapAction, Vec<GoapAction>) {
    if initial.satisfies(goal) {
        return (GoapAction::WanderExplore, vec![GoapAction::WanderExplore]);
    }

    let mut heap = BinaryHeap::new();
    let mut visited = std::collections::HashSet::new();
    heap.push(SearchNode {
        cost: 0,
        depth: 0,
        state: initial,
        chain: Vec::new(),
    });

    while let Some(node) = heap.pop() {
        if node.state.satisfies(goal) && !node.chain.is_empty() {
            return (node.chain[0], node.chain);
        }
        if node.depth >= 5 {
            continue;
        }
        if !visited.insert(node.state) {
            continue;
        }
        for &act in &PLAN_ACTIONS {
            if !act.can_perform(&node.state, tech) {
                continue;
            }
            let next_s = act.apply(node.state);
            if next_s == node.state {
                continue;
            }
            let mut next_chain = node.chain.clone();
            next_chain.push(act);
            heap.push(SearchNode {
                cost: node.cost + act.cost(),
                depth: node.depth + 1,
                state: next_s,
                chain: next_chain,
            });
        }
    }

    // Fallback when prerequisites (e.g., Firemaking) still require research
    if matches!(goal, GoapGoal::EstablishCamp | GoapGoal::BuildHome) && !tech.known.is_empty() {
        return (GoapAction::StudyObject, vec![GoapAction::StudyObject]);
    }
    (GoapAction::WanderExplore, vec![GoapAction::WanderExplore])
}
