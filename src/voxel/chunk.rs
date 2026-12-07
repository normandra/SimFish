use crate::voxel::block::BlockId;

pub const CHUNK_SIZE: usize = 16;
pub const CHUNK_VOLUME: usize = CHUNK_SIZE * CHUNK_SIZE * CHUNK_SIZE;
pub const MACRO_CHUNK_SPAN: i32 = 4;
pub const MACRO_STRIDE: i32 = 8;

#[derive(Clone)]
pub struct VoxelChunk {
    blocks: Vec<BlockId>,
    pub dirty: bool,
    pub solid_count: u16,
}

impl VoxelChunk {
    pub fn new() -> Self {
        Self {
            blocks: vec![BlockId::Air; CHUNK_VOLUME],
            dirty: true,
            solid_count: 0,
        }
    }

    #[inline]
    fn idx(x: usize, y: usize, z: usize) -> usize {
        x + y * CHUNK_SIZE + z * CHUNK_SIZE * CHUNK_SIZE
    }

    #[inline]
    pub fn get(&self, x: usize, y: usize, z: usize) -> BlockId {
        self.blocks[Self::idx(x, y, z)]
    }

    #[inline]
    pub fn set(&mut self, x: usize, y: usize, z: usize, block: BlockId) -> BlockId {
        let i = Self::idx(x, y, z);
        let prev = self.blocks[i];
        if prev != block {
            if prev.is_solid() && !block.is_solid() {
                self.solid_count = self.solid_count.saturating_sub(1);
            } else if !prev.is_solid() && block.is_solid() {
                self.solid_count = self.solid_count.saturating_add(1);
            }
            self.blocks[i] = block;
            self.dirty = true;
        }
        prev
    }
}

impl Default for VoxelChunk {
    fn default() -> Self {
        Self::new()
    }
}
