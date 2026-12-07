#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DetailLevel {
    Compact,
    Standard,
    Fine,
}

impl DetailLevel {
    pub fn label(self) -> &'static str {
        match self {
            DetailLevel::Compact => "Compact (Mobile)",
            DetailLevel::Standard => "Standard",
            DetailLevel::Fine => "Ultra",
        }
    }

    pub fn face_grid_res(self) -> usize {
        match self {
            DetailLevel::Compact => 64,
            DetailLevel::Standard => 88,
            DetailLevel::Fine => 112,
        }
    }

    pub fn max_quadtree_depth(self) -> u8 {
        match self {
            DetailLevel::Compact => 3,
            DetailLevel::Standard => 4,
            DetailLevel::Fine => 4,
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct WorldGenConfig {
    pub seed: u64,
    pub wetness: f32,
    pub planet_scale: f32,
    pub detail: DetailLevel,
}

impl Default for WorldGenConfig {
    fn default() -> Self {
        Self {
            seed: 42,
            wetness: 0.52,
            planet_scale: 1.0,
            detail: DetailLevel::Standard,
        }
    }
}
