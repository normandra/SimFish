#[repr(u8)]
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum BlockId {
    Air = 0,
    Bedrock = 1,
    Stone = 2,
    CaveStone = 3,
    Dirt = 4,
    Grass = 5,
    Sand = 6,
    RedSandstone = 7,
    Snow = 8,
    Ice = 9,
    Basalt = 10,
    Magma = 11,
    OreCopper = 12,
    OreIron = 13,
    Crystal = 14,
    Wood = 15,
    Leaves = 16,
}

impl BlockId {
    #[inline]
    pub fn is_solid(self) -> bool {
        self != BlockId::Air
    }

    #[inline]
    pub fn is_breakable(self) -> bool {
        self != BlockId::Air && self != BlockId::Bedrock
    }

    pub fn display_name(self) -> &'static str {
        match self {
            BlockId::Air => "Air",
            BlockId::Bedrock => "Bedrock",
            BlockId::Stone => "Stone",
            BlockId::CaveStone => "Cave Stone",
            BlockId::Dirt => "Dirt",
            BlockId::Grass => "Grass Turf",
            BlockId::Sand => "Sand",
            BlockId::RedSandstone => "Red Sandstone",
            BlockId::Snow => "Alpine Snow",
            BlockId::Ice => "Glacial Ice",
            BlockId::Basalt => "Volcanic Basalt",
            BlockId::Magma => "Molten Magma",
            BlockId::OreCopper => "Copper Ore",
            BlockId::OreIron => "Iron Ore",
            BlockId::Crystal => "Luminous Crystal",
            BlockId::Wood => "Timber Trunk",
            BlockId::Leaves => "Canopy Foliage",
        }
    }

    #[inline]
    pub fn base_color(self) -> [f32; 3] {
        match self {
            BlockId::Air => [0.0, 0.0, 0.0],
            BlockId::Bedrock => [0.16, 0.16, 0.20],
            BlockId::Stone => [0.50, 0.52, 0.54],
            BlockId::CaveStone => [0.30, 0.31, 0.36],
            BlockId::Dirt => [0.49, 0.34, 0.22],
            BlockId::Grass => [0.31, 0.65, 0.26],
            BlockId::Sand => [0.85, 0.77, 0.53],
            BlockId::RedSandstone => [0.76, 0.38, 0.23],
            BlockId::Snow => [0.86, 0.92, 0.98],
            BlockId::Ice => [0.58, 0.82, 0.96],
            BlockId::Basalt => [0.22, 0.21, 0.24],
            BlockId::Magma => [1.0, 0.36, 0.08],
            BlockId::OreCopper => [0.68, 0.49, 0.36],
            BlockId::OreIron => [0.60, 0.55, 0.52],
            BlockId::Crystal => [0.38, 0.90, 0.96],
            BlockId::Wood => [0.43, 0.28, 0.16],
            BlockId::Leaves => [0.22, 0.56, 0.23],
        }
    }

    #[inline]
    pub fn emissive(self) -> f32 {
        match self {
            BlockId::Magma => 1.45,
            BlockId::Crystal => 1.15,
            _ => 0.0,
        }
    }

    pub fn placeable_palette() -> &'static [BlockId] {
        &[
            BlockId::Stone,
            BlockId::Dirt,
            BlockId::Grass,
            BlockId::Sand,
            BlockId::RedSandstone,
            BlockId::Snow,
            BlockId::Basalt,
            BlockId::Crystal,
            BlockId::Wood,
            BlockId::Leaves,
        ]
    }
}
