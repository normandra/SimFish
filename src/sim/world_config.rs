#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DetailLevel {
    Compact,
    Standard,
    Fine,
}

impl DetailLevel {
    pub fn label(self) -> &'static str {
        match self {
            DetailLevel::Compact => "Compact (Fast)",
            DetailLevel::Standard => "Standard (Fine)",
            DetailLevel::Fine => "Ultra Fine",
        }
    }

    pub fn voxel_scale(self) -> f32 {
        match self {
            DetailLevel::Compact => 1.30,
            DetailLevel::Standard => 1.0,
            DetailLevel::Fine => 0.85,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StartEra {
    Dawn,
    Settled,
}

impl StartEra {
    pub fn label(self) -> &'static str {
        match self {
            StartEra::Dawn => "Dawn of Civilization",
            StartEra::Settled => "Established Village",
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct WorldGenConfig {
    pub seed: u64,
    pub wetness: f32,
    pub planet_scale: f32,
    pub start_humans: usize,
    pub start_animals: usize,
    pub start_trees_density: f32,
    pub start_era: StartEra,
    pub detail: DetailLevel,
}

impl Default for WorldGenConfig {
    fn default() -> Self {
        Self {
            seed: 42,
            wetness: 0.52,
            planet_scale: 1.0,
            start_humans: 8,
            start_animals: 12,
            start_trees_density: 1.0,
            start_era: StartEra::Dawn,
            detail: DetailLevel::Standard,
        }
    }
}
