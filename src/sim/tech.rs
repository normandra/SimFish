use std::collections::{HashMap, HashSet};

use crate::voxel::block::BlockId;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum TechId {
    Foraging,
    Knapping,
    Firemaking,
    Carpentry,
    Masonry,
    ShelterBuilding,
    Metallurgy,
    Agriculture,
    Cartwright,
    Seafaring,
}

pub const ALL_TECHS: [TechId; 10] = [
    TechId::Foraging,
    TechId::Knapping,
    TechId::Firemaking,
    TechId::Carpentry,
    TechId::Masonry,
    TechId::ShelterBuilding,
    TechId::Metallurgy,
    TechId::Agriculture,
    TechId::Cartwright,
    TechId::Seafaring,
];

impl TechId {
    pub fn display_name(self) -> &'static str {
        match self {
            TechId::Foraging => "Foraging",
            TechId::Knapping => "Stone Knapping",
            TechId::Firemaking => "Firemaking",
            TechId::Carpentry => "Carpentry",
            TechId::Masonry => "Masonry",
            TechId::ShelterBuilding => "Shelter Building",
            TechId::Metallurgy => "Metallurgy",
            TechId::Agriculture => "Agriculture",
            TechId::Cartwright => "Cartwrighting",
            TechId::Seafaring => "Seafaring",
        }
    }

    pub fn era_name(self) -> &'static str {
        match self {
            TechId::Foraging | TechId::Knapping => "Dawn Era",
            TechId::Firemaking | TechId::Carpentry => "Hearth Age",
            TechId::Masonry | TechId::ShelterBuilding => "Settlement Age",
            TechId::Agriculture | TechId::Seafaring | TechId::Cartwright => "Craft Age",
            TechId::Metallurgy => "Iron Age",
        }
    }

    pub fn prereqs(self) -> &'static [TechId] {
        match self {
            TechId::Foraging => &[],
            TechId::Knapping => &[],
            TechId::Firemaking => &[TechId::Knapping],
            TechId::Carpentry => &[TechId::Knapping],
            TechId::Masonry => &[TechId::Knapping],
            TechId::ShelterBuilding => &[TechId::Carpentry],
            TechId::Agriculture => &[TechId::Foraging],
            TechId::Cartwright => &[TechId::Carpentry],
            TechId::Seafaring => &[TechId::Carpentry],
            TechId::Metallurgy => &[TechId::Firemaking, TechId::Masonry],
        }
    }

    pub fn research_cost(self) -> f32 {
        match self {
            TechId::Foraging | TechId::Knapping => 1.0,
            TechId::Firemaking | TechId::Carpentry | TechId::Masonry => 1.35,
            TechId::ShelterBuilding | TechId::Agriculture => 1.6,
            TechId::Cartwright | TechId::Seafaring => 1.85,
            TechId::Metallurgy => 2.2,
        }
    }

    /// Physical voxel material most closely inspiring discovery when studied up close.
    pub fn primary_study_block(self) -> BlockId {
        match self {
            TechId::Foraging | TechId::Agriculture => BlockId::Leaves,
            TechId::Knapping | TechId::Masonry => BlockId::Stone,
            TechId::Firemaking | TechId::Carpentry | TechId::ShelterBuilding | TechId::Cartwright => {
                BlockId::Wood
            }
            TechId::Seafaring => BlockId::Sand,
            TechId::Metallurgy => BlockId::OreIron,
        }
    }

    pub fn can_unlock(self, known: &HashSet<TechId>) -> bool {
        !known.contains(&self) && self.prereqs().iter().all(|req| known.contains(req))
    }
}

/// Strictly personal local technology knowledge owned by one colonist.
/// Zero global tech state — colonists only learn via hands-on object study or
/// face-to-face teaching from another colonist.
#[derive(Clone, Debug, Default)]
pub struct TechKnowledge {
    pub known: HashSet<TechId>,
    pub progress: HashMap<TechId, f32>,
}

impl TechKnowledge {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn seed_settled_starter(&mut self) {
        for t in [
            TechId::Foraging,
            TechId::Knapping,
            TechId::Firemaking,
            TechId::Carpentry,
            TechId::ShelterBuilding,
        ] {
            self.known.insert(t);
        }
    }

    #[inline]
    pub fn has(&self, tech: TechId) -> bool {
        self.known.contains(&tech)
    }

    pub fn learn(&mut self, tech: TechId) -> bool {
        self.progress.remove(&tech);
        self.known.insert(tech)
    }

    pub fn known_sorted(&self) -> Vec<TechId> {
        let mut out: Vec<TechId> = self.known.iter().copied().collect();
        out.sort();
        out
    }

    /// Picks the best unlockable tech related to inspecting a physical block type.
    pub fn pick_research_target(&self, studied: BlockId) -> Option<TechId> {
        let mut fallback = None;
        for t in ALL_TECHS {
            if !t.can_unlock(&self.known) {
                continue;
            }
            if t.primary_study_block() == studied
                || (studied == BlockId::OreCopper && t == TechId::Metallurgy)
                || (studied == BlockId::Grass && t == TechId::Agriculture)
                || (studied == BlockId::Ice && t == TechId::Seafaring)
            {
                return Some(t);
            }
            if fallback.is_none() {
                fallback = Some(t);
            }
        }
        fallback
    }

    /// Advances research toward an unlockable tech; returns `Some(tech)` once threshold is reached.
    pub fn advance_research(&mut self, tech: TechId, amount: f32) -> Option<TechId> {
        if !tech.can_unlock(&self.known) {
            return None;
        }
        let cur = self.progress.entry(tech).or_insert(0.0);
        *cur += amount;
        if *cur >= tech.research_cost() {
            self.learn(tech);
            return Some(tech);
        }
        None
    }

    /// Selects a technology that `self` knows and `recipient` does NOT know yet (respecting
    /// prereqs, or foundational techs directly) for face-to-face teaching.
    pub fn teachable_to(&self, recipient: &TechKnowledge) -> Option<TechId> {
        let mut candidates: Vec<TechId> = self
            .known
            .iter()
            .copied()
            .filter(|t| t.can_unlock(&recipient.known))
            .collect();
        candidates.sort();
        candidates.first().copied()
    }
}
