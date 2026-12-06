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
            DetailLevel::Compact => 1.25,
            DetailLevel::Standard => 1.0,
            DetailLevel::Fine => 0.80,
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct WorldGenConfig {
    pub seed: u64,
    pub wetness: f32,
    pub detail: DetailLevel,
}

impl Default for WorldGenConfig {
    fn default() -> Self {
        Self {
            seed: 42,
            wetness: 0.52,
            detail: DetailLevel::Standard,
        }
    }
}
