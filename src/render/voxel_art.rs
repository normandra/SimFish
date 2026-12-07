use glam::{Mat3, Quat, Vec3};

use crate::render::mesh_gen::append_oriented_box;
use crate::sim::colonist::{Colonist, StructureKind, WeaponKind, WorldStructure};
use crate::sim::flora::{FloraEntity, FloraHealth, FloraKind, FloraStage};
use crate::sim::vehicles::{Vehicle, VehicleKind};
use crate::sim::wildlife::{WildlifeAgent, WildlifeSpecies};
use crate::voxel::mesher::VoxelVertex;

/// Deterministic splitmix64-based hash returning `[0.0, 1.0)`.
#[inline]
pub fn hash_f32(seed: u64, salt: u64) -> f32 {
    let mut z = seed
        .wrapping_add(salt.wrapping_mul(0x9E37_79B9_7F4A_7C15))
        .wrapping_add(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^= z >> 31;
    ((z >> 40) as f32) / 16_777_216.0
}

#[inline]
fn lerp3(a: [f32; 3], b: [f32; 3], t: f32) -> [f32; 3] {
    let k = t.clamp(0.0, 1.0);
    [
        a[0] + (b[0] - a[0]) * k,
        a[1] + (b[1] - a[1]) * k,
        a[2] + (b[2] - a[2]) * k,
    ]
}

#[inline]
fn mul3(c: [f32; 3], s: f32) -> [f32; 3] {
    [
        (c[0] * s).clamp(0.0, 1.0),
        (c[1] * s).clamp(0.0, 1.0),
        (c[2] * s).clamp(0.0, 1.0),
    ]
}

/// Emits a grounded box whose local `(x, y, z)` center sits inside `origin + basis * local_center`.
#[inline]
fn emit_box(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    origin: Vec3,
    basis: Mat3,
    local_center: Vec3,
    half_extents: Vec3,
    color: [f32; 3],
    emissive: f32,
) {
    append_oriented_box(
        verts,
        indices,
        origin + basis * local_center,
        basis,
        half_extents,
        color,
        emissive,
    );
}

/// Emits a tilted box pivoted around `pivot_local` by local rotation `local_rot`.
#[inline]
fn emit_tilted_box(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    origin: Vec3,
    basis: Mat3,
    pivot_local: Vec3,
    local_rot: Quat,
    offset_from_pivot: Vec3,
    half_extents: Vec3,
    color: [f32; 3],
    emissive: f32,
) {
    let sub_basis = basis * Mat3::from_quat(local_rot);
    let world_center = origin + basis * pivot_local + sub_basis * offset_from_pivot;
    append_oriented_box(
        verts,
        indices,
        world_center,
        sub_basis,
        half_extents,
        color,
        emissive,
    );
}

/// Measures bounding `(min, max)` corners of a vertex slice; useful in unit tests & inspection.
pub fn measure_mesh_bounds(verts: &[VoxelVertex]) -> (Vec3, Vec3) {
    if verts.is_empty() {
        return (Vec3::ZERO, Vec3::ZERO);
    }
    let mut mn = Vec3::splat(f32::MAX);
    let mut mx = Vec3::splat(f32::MIN);
    for v in verts {
        let p = Vec3::from_array(v.pos);
        mn = mn.min(p);
        mx = mx.max(p);
    }
    (mn, mx)
}

const SKIN_TONES: [[f32; 3]; 5] = [
    [0.98, 0.83, 0.72],
    [0.93, 0.75, 0.60],
    [0.83, 0.62, 0.45],
    [0.64, 0.44, 0.30],
    [0.44, 0.29, 0.20],
];

const ROOF_PALETTE: [[f32; 3]; 4] = [
    [0.78, 0.34, 0.22], // Terracotta clay
    [0.28, 0.44, 0.60], // Cozy slate blue
    [0.34, 0.56, 0.34], // Mossy shingle green
    [0.64, 0.42, 0.24], // Warm cedar shake
];

/// Builds a stylized, Kenney-charm procedural micro-voxel colonist grounded cleanly at `y = 0`.
/// Adult height ranges procedurally from ~0.82m to ~0.92m (~4.3x a 0.20m Terra Minor terrain voxel).
pub fn append_voxel_colonist(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    c: &Colonist,
    basis: Mat3,
    selected: bool,
) {
    let origin = c.local_pos;
    let h_var = 0.94 + hash_f32(c.id, 1) * 0.12;
    let w_var = 0.94 + hash_f32(c.id, 2) * 0.14;
    let child_s = if c.age_days < 14.0 { 0.68 } else { 1.0 };
    let sy = h_var * child_s;
    let sx = w_var * child_s;

    let moving = !c.waypoints.is_empty();
    let stride = if moving { c.walk_phase.sin() * 0.48 } else { 0.0 };
    let bob = if moving {
        (c.walk_phase * 2.0).sin().abs() * 0.025 * sy
    } else {
        0.0
    };

    let skin = SKIN_TONES[(c.id as usize) % SKIN_TONES.len()];
    let tunic = c.tunic_color;
    let trim = lerp3(tunic, [1.0, 0.96, 0.88], 0.35);
    let pants = [0.24, 0.25, 0.31];
    let boot = [0.22, 0.14, 0.09];
    let belt = [0.18, 0.12, 0.08];
    let buckle = [0.94, 0.78, 0.26];
    let eye_col = [0.09, 0.09, 0.12];
    let cheek_col = lerp3(skin, [0.96, 0.48, 0.46], 0.42);
    let hair = c.hair_color;

    // 1. Swinging legs + boots anchored so boot bottom rests at y = 0.0 (plus walk bob)
    let hip_y = 0.27 * sy + bob;
    for &(side, swing) in &[(-1.0_f32, stride), (1.0_f32, -stride)] {
        let lx = side * 0.072 * sx;
        let hip = Vec3::new(lx, hip_y, 0.0);
        let q_leg = Quat::from_rotation_x(swing);
        // Upper trouser leg
        emit_tilted_box(
            verts,
            indices,
            origin,
            basis,
            hip,
            q_leg,
            Vec3::new(0.0, -0.095 * sy, 0.0),
            Vec3::new(0.052 * sx, 0.095 * sy, 0.055 * sx),
            pants,
            0.0,
        );
        // Leather boot (+toe cap slightly forward)
        emit_tilted_box(
            verts,
            indices,
            origin,
            basis,
            hip,
            q_leg,
            Vec3::new(0.0, -0.225 * sy, 0.012 * sx),
            Vec3::new(0.058 * sx, 0.045 * sy, 0.072 * sx),
            boot,
            0.0,
        );
    }

    // 2. Torso tunic, hem, shoulder collar & belted waist
    let torso_y = 0.43 * sy + bob;
    emit_box(
        verts,
        indices,
        origin,
        basis,
        Vec3::new(0.0, torso_y, 0.0),
        Vec3::new(0.145 * sx, 0.145 * sy, 0.095 * sx),
        tunic,
        0.0,
    );
    // Light collar / bib trim
    emit_box(
        verts,
        indices,
        origin,
        basis,
        Vec3::new(0.0, torso_y + 0.115 * sy, 0.015 * sx),
        Vec3::new(0.115 * sx, 0.032 * sy, 0.090 * sx),
        trim,
        0.0,
    );
    // Belt + brass buckle
    emit_box(
        verts,
        indices,
        origin,
        basis,
        Vec3::new(0.0, torso_y - 0.105 * sy, 0.0),
        Vec3::new(0.152 * sx, 0.026 * sy, 0.102 * sx),
        belt,
        0.0,
    );
    emit_box(
        verts,
        indices,
        origin,
        basis,
        Vec3::new(0.0, torso_y - 0.105 * sy, 0.105 * sx),
        Vec3::new(0.034 * sx, 0.028 * sy, 0.012 * sx),
        buckle,
        0.0,
    );

    // 3. Optional carried resource backpack
    let total_load = c.wood + c.stone + c.iron + c.food;
    if total_load > 0 {
        emit_box(
            verts,
            indices,
            origin,
            basis,
            Vec3::new(0.0, torso_y + 0.01 * sy, -0.14 * sx),
            Vec3::new(0.105 * sx, 0.115 * sy, 0.055 * sx),
            [0.48, 0.31, 0.18],
            0.0,
        );
        let top_col = if c.iron > 0 {
            [0.62, 0.72, 0.84]
        } else if c.stone > 0 {
            [0.58, 0.60, 0.64]
        } else if c.wood > 0 {
            [0.66, 0.44, 0.22]
        } else {
            [0.88, 0.34, 0.32]
        };
        emit_box(
            verts,
            indices,
            origin,
            basis,
            Vec3::new(0.0, torso_y + 0.145 * sy, -0.14 * sx),
            Vec3::new(0.075 * sx, 0.045 * sy, 0.045 * sx),
            top_col,
            0.0,
        );
    }

    // 4. Swinging arms + hands (+ equipped voxel weapon in right hand)
    let shoulder_y = torso_y + 0.105 * sy;
    for &(side, arm_swing, has_tool) in &[
        (-1.0_f32, -stride, false),
        (1.0_f32, stride, c.weapon != WeaponKind::None),
    ] {
        let sh = Vec3::new(side * 0.195 * sx, shoulder_y, 0.0);
        let pitch = if has_tool { -0.45 + arm_swing * 0.6 } else { arm_swing };
        let q_arm = Quat::from_rotation_x(pitch) * Quat::from_rotation_z(-side * 0.08);
        // Tunic sleeve
        emit_tilted_box(
            verts,
            indices,
            origin,
            basis,
            sh,
            q_arm,
            Vec3::new(0.0, -0.075 * sy, 0.0),
            Vec3::new(0.046 * sx, 0.085 * sy, 0.048 * sx),
            tunic,
            0.0,
        );
        // Bare voxel hand
        emit_tilted_box(
            verts,
            indices,
            origin,
            basis,
            sh,
            q_arm,
            Vec3::new(0.0, -0.185 * sy, 0.0),
            Vec3::new(0.040 * sx, 0.040 * sy, 0.042 * sx),
            skin,
            0.0,
        );

        if has_tool {
            let tool_basis = basis * Mat3::from_quat(q_arm);
            let hand_w = origin + basis * sh + tool_basis * Vec3::new(0.0, -0.195 * sy, 0.03 * sx);
            let haft_rot = tool_basis * Mat3::from_quat(Quat::from_rotation_x(-1.15));
            // Wooden haft
            append_oriented_box(
                verts,
                indices,
                hand_w + haft_rot * Vec3::new(0.0, 0.11 * sy, 0.0),
                haft_rot,
                Vec3::new(0.022 * sx, 0.17 * sy, 0.022 * sx),
                [0.48, 0.30, 0.16],
                0.0,
            );
            match c.weapon {
                WeaponKind::WoodClub => {
                    append_oriented_box(
                        verts,
                        indices,
                        hand_w + haft_rot * Vec3::new(0.0, 0.25 * sy, 0.0),
                        haft_rot,
                        Vec3::new(0.048 * sx, 0.095 * sy, 0.048 * sx),
                        [0.38, 0.24, 0.12],
                        0.0,
                    );
                }
                WeaponKind::StoneAxe => {
                    append_oriented_box(
                        verts,
                        indices,
                        hand_w + haft_rot * Vec3::new(0.0, 0.24 * sy, 0.055 * sx),
                        haft_rot,
                        Vec3::new(0.026 * sx, 0.068 * sy, 0.065 * sx),
                        [0.62, 0.65, 0.69],
                        0.0,
                    );
                }
                WeaponKind::IronAxe => {
                    append_oriented_box(
                        verts,
                        indices,
                        hand_w + haft_rot * Vec3::new(0.0, 0.24 * sy, 0.06 * sx),
                        haft_rot,
                        Vec3::new(0.024 * sx, 0.075 * sy, 0.072 * sx),
                        [0.74, 0.82, 0.92],
                        0.08,
                    );
                }
                WeaponKind::None => {}
            }
        }
    }

    // 5. Stylized Kenney voxel head + eyes + blush + 6 procedural hairstyles/hats
    let head_y = torso_y + 0.275 * sy;
    let hw = 0.125 * sx;
    let hh = 0.125 * sy;
    let hd = 0.120 * sx;
    emit_box(
        verts,
        indices,
        origin,
        basis,
        Vec3::new(0.0, head_y, 0.0),
        Vec3::new(hw, hh, hd),
        skin,
        0.0,
    );
    // Crisp dark voxel eyes
    for &ex in &[-0.052_f32, 0.052_f32] {
        emit_box(
            verts,
            indices,
            origin,
            basis,
            Vec3::new(ex * sx, head_y + 0.008 * sy, hd + 0.008 * sx),
            Vec3::new(0.020 * sx, 0.028 * sy, 0.012 * sx),
            eye_col,
            0.0,
        );
        // Subtle rosy cheek highlight
        emit_box(
            verts,
            indices,
            origin,
            basis,
            Vec3::new((ex * 1.45) * sx, head_y - 0.036 * sy, hd + 0.006 * sx),
            Vec3::new(0.022 * sx, 0.014 * sy, 0.009 * sx),
            cheek_col,
            0.0,
        );
    }

    // Hair / headgear styles (6 procedural variants per c.id)
    let hair_dark = mul3(hair, 0.84);
    let hair_hi = lerp3(hair, [1.0, 0.96, 0.86], 0.18);
    // Base top cap common to hairstyles 0..4
    match c.id % 6 {
        0 => {
            // Short textured crop
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh + 0.022 * sy, -0.01 * sx),
                Vec3::new(hw + 0.012 * sx, 0.034 * sy, hd + 0.012 * sx),
                hair,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + 0.01 * sy, -hd - 0.014 * sx),
                Vec3::new(hw + 0.010 * sx, hh * 0.78, 0.020 * sx),
                hair_dark,
                0.0,
            );
        }
        1 => {
            // Cozy bob cut framing cheeks
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh + 0.024 * sy, 0.0),
                Vec3::new(hw + 0.018 * sx, 0.036 * sy, hd + 0.016 * sx),
                hair_hi,
                0.0,
            );
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * (hw + 0.016 * sx), head_y - 0.01 * sy, -0.02 * sx),
                    Vec3::new(0.024 * sx, hh * 0.95, hd * 0.88),
                    hair,
                    0.0,
                );
            }
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y - 0.01 * sy, -hd - 0.016 * sx),
                Vec3::new(hw + 0.018 * sx, hh * 0.95, 0.024 * sx),
                hair_dark,
                0.0,
            );
        }
        2 => {
            // Ponytail at back
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh + 0.022 * sy, -0.01 * sx),
                Vec3::new(hw + 0.012 * sx, 0.032 * sy, hd + 0.012 * sx),
                hair,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + 0.02 * sy, -hd - 0.042 * sx),
                Vec3::new(0.048 * sx, 0.085 * sy, 0.042 * sx),
                hair_dark,
                0.0,
            );
        }
        3 => {
            // Twin side buns
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh + 0.020 * sy, 0.0),
                Vec3::new(hw + 0.010 * sx, 0.028 * sy, hd + 0.010 * sx),
                hair,
                0.0,
            );
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * (hw + 0.036 * sx), head_y + 0.075 * sy, -0.01 * sx),
                    Vec3::new(0.042 * sx, 0.048 * sy, 0.044 * sx),
                    hair_hi,
                    0.0,
                );
            }
        }
        4 => {
            // Kenney Explorer Brim Hat
            let hat_col = lerp3(tunic, [0.46, 0.30, 0.18], 0.55);
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh + 0.018 * sy, 0.0),
                Vec3::new(hw + 0.068 * sx, 0.020 * sy, hd + 0.068 * sx),
                hat_col,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh + 0.070 * sy, 0.0),
                Vec3::new(hw * 0.92, 0.046 * sy, hd * 0.92),
                mul3(hat_col, 1.12),
                0.0,
            );
        }
        _ => {
            // Tufted crest + bright village headband
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh + 0.028 * sy, 0.0),
                Vec3::new(hw * 0.82, 0.040 * sy, hd * 0.88),
                hair,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, head_y + hh - 0.012 * sy, 0.0),
                Vec3::new(hw + 0.016 * sx, 0.022 * sy, hd + 0.016 * sx),
                tunic,
                0.0,
            );
        }
    }

    // 6. Cyan-teal crown diamond when player-possessed, or golden beacon when selected
    if c.player_controlled {
        let diamond_b = basis * Mat3::from_quat(Quat::from_rotation_y(0.78) * Quat::from_rotation_x(0.65));
        append_oriented_box(
            verts,
            indices,
            origin + basis * Vec3::new(0.0, head_y + hh + 0.28, 0.0),
            diamond_b,
            Vec3::splat(0.095),
            [0.24, 0.96, 0.88],
            1.05,
        );
    } else if selected {
        let diamond_b = basis * Mat3::from_quat(Quat::from_rotation_y(0.78) * Quat::from_rotation_x(0.65));
        append_oriented_box(
            verts,
            indices,
            origin + basis * Vec3::new(0.0, head_y + hh + 0.24, 0.0),
            diamond_b,
            Vec3::splat(0.075),
            [1.0, 0.88, 0.24],
            0.95,
        );
    }
}

/// Builds a procedurally generated Kenney-style voxel tree or berry bush grounded at `y = 0`.
/// Mature Oak/Pine heights span ~2.2m..3.7m (~11..18 terrain voxels, 2.5x..4x colonist height).
pub fn append_voxel_flora(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    fl: &FloraEntity,
    basis: Mat3,
) {
    let origin = fl.local_pos;
    let size_var = 0.84 + hash_f32(fl.id, 10) * 0.34;
    let stage_s = match fl.stage {
        FloraStage::Seed => 0.18,
        FloraStage::Sapling => 0.48,
        FloraStage::Mature => 1.0,
        FloraStage::Ancient => 1.24,
        FloraStage::Stump => 1.0,
    };
    let s = size_var * stage_s;

    let bark = [
        0.44 + hash_f32(fl.id, 11) * 0.08,
        0.28 + hash_f32(fl.id, 12) * 0.05,
        0.16,
    ];
    let bark_dark = mul3(bark, 0.78);
    let heartwood = [0.76, 0.58, 0.36];

    // Stump
    if fl.stage == FloraStage::Stump {
        let sv = size_var;
        for ang_k in 0..4 {
            let a = (ang_k as f32) * std::f32::consts::FRAC_PI_2 + hash_f32(fl.id, 13) * 0.5;
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(a.cos() * 0.14 * sv, 0.07 * sv, a.sin() * 0.14 * sv),
                Vec3::new(0.08 * sv, 0.07 * sv, 0.08 * sv),
                bark_dark,
                0.0,
            );
        }
        emit_box(
            verts,
            indices,
            origin,
            basis,
            Vec3::new(0.0, 0.17 * sv, 0.0),
            Vec3::new(0.14 * sv, 0.17 * sv, 0.14 * sv),
            bark,
            0.0,
        );
        emit_box(
            verts,
            indices,
            origin,
            basis,
            Vec3::new(0.0, 0.345 * sv, 0.0),
            Vec3::new(0.115 * sv, 0.025 * sv, 0.115 * sv),
            heartwood,
            0.0,
        );
        return;
    }

    let base_leaf = match fl.kind {
        FloraKind::OakTree => [
            0.22 + hash_f32(fl.id, 14) * 0.12,
            0.60 + hash_f32(fl.id, 15) * 0.14,
            0.24 + hash_f32(fl.id, 16) * 0.08,
        ],
        FloraKind::PineTree => [
            0.14 + hash_f32(fl.id, 14) * 0.06,
            0.46 + hash_f32(fl.id, 15) * 0.12,
            0.26 + hash_f32(fl.id, 16) * 0.08,
        ],
        FloraKind::BerryBush => [
            0.20 + hash_f32(fl.id, 14) * 0.08,
            0.58 + hash_f32(fl.id, 15) * 0.12,
            0.28,
        ],
    };

    let (leaf_mid, has_leaves) = match fl.health {
        FloraHealth::Thriving => (base_leaf, true),
        FloraHealth::Parched => (lerp3(base_leaf, [0.76, 0.62, 0.22], 0.62), true),
        FloraHealth::Withered => (lerp3(base_leaf, [0.56, 0.36, 0.18], 0.78), true),
        FloraHealth::DeadSnag => ([0.40, 0.36, 0.32], false),
    };
    let leaf_dark = mul3(leaf_mid, 0.76);
    let leaf_sun = lerp3(leaf_mid, [0.84, 0.98, 0.42], 0.26);

    match fl.kind {
        FloraKind::OakTree => {
            // Root buttresses resting cleanly at y = 0
            for k in 0..4 {
                let a = (k as f32) * std::f32::consts::FRAC_PI_2 + 0.3;
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(a.cos() * 0.16 * s, 0.10 * s, a.sin() * 0.16 * s),
                    Vec3::new(0.085 * s, 0.10 * s, 0.085 * s),
                    bark_dark,
                    0.0,
                );
            }

            // Gently curved segmented trunk
            let lean_x = (hash_f32(fl.id, 20) - 0.5) * 0.22 * s;
            let lean_z = (hash_f32(fl.id, 21) - 0.5) * 0.22 * s;
            let trunk_h = 1.45 * s;
            for seg in 0..3 {
                let t0 = seg as f32 / 3.0;
                let t1 = (seg + 1) as f32 / 3.0;
                let tm = (t0 + t1) * 0.5;
                let rad = (0.145 - t0 * 0.032) * s;
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(lean_x * tm, tm * trunk_h, lean_z * tm),
                    Vec3::new(rad, (trunk_h / 6.0) + 0.02 * s, rad),
                    if seg == 0 { bark_dark } else { bark },
                    0.0,
                );
            }

            let fork_top = Vec3::new(lean_x, trunk_h, lean_z);
            let bough_count = if fl.id % 2 == 0 { 4 } else { 3 };
            for b in 0..bough_count {
                let ang = (b as f32 / bough_count as f32) * std::f32::consts::TAU
                    + hash_f32(fl.id, 30 + b as u64) * 0.65;
                let dist = (0.36 + hash_f32(fl.id, 40 + b as u64) * 0.28) * s;
                let bh = (0.28 + hash_f32(fl.id, 50 + b as u64) * 0.34) * s;
                let bx = fork_top.x + ang.cos() * dist;
                let bz = fork_top.z + ang.sin() * dist;
                // Angled wooden branch segment
                let mid = (fork_top + Vec3::new(bx, fork_top.y + bh, bz)) * 0.5;
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    mid,
                    Vec3::new(0.065 * s, 0.16 * s, 0.065 * s),
                    bark,
                    0.0,
                );

                if has_leaves {
                    let puff_r = (0.42 + hash_f32(fl.id, 60 + b as u64) * 0.18) * s;
                    let puff_h = (0.32 + hash_f32(fl.id, 70 + b as u64) * 0.14) * s;
                    let c = Vec3::new(bx, fork_top.y + bh + puff_h * 0.55, bz);
                    // Shaded bottom cluster + main cube + sunlit cap
                    emit_box(
                        verts,
                        indices,
                        origin,
                        basis,
                        c - Vec3::Y * (puff_h * 0.35),
                        Vec3::new(puff_r * 0.90, puff_h * 0.55, puff_r * 0.90),
                        leaf_dark,
                        0.0,
                    );
                    emit_box(
                        verts,
                        indices,
                        origin,
                        basis,
                        c,
                        Vec3::new(puff_r, puff_h, puff_r),
                        leaf_mid,
                        0.0,
                    );
                    emit_box(
                        verts,
                        indices,
                        origin,
                        basis,
                        c + Vec3::Y * (puff_h * 0.72),
                        Vec3::new(puff_r * 0.72, puff_h * 0.42, puff_r * 0.72),
                        leaf_sun,
                        0.0,
                    );
                }
            }

            // Lush upper crown cluster centered near tree top
            if has_leaves {
                let top_r = 0.62 * s;
                let top_h = 0.46 * s;
                let crown_c = fork_top + Vec3::Y * (0.72 * s);
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    crown_c,
                    Vec3::new(top_r, top_h, top_r),
                    leaf_mid,
                    0.0,
                );
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    crown_c + Vec3::Y * (top_h * 0.85),
                    Vec3::new(top_r * 0.68, top_h * 0.45, top_r * 0.68),
                    leaf_sun,
                    0.0,
                );
            }
        }
        FloraKind::PineTree => {
            // Root flares + tall straight trunk
            for k in 0..4 {
                let a = (k as f32) * std::f32::consts::FRAC_PI_2;
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(a.cos() * 0.13 * s, 0.08 * s, a.sin() * 0.13 * s),
                    Vec3::new(0.07 * s, 0.08 * s, 0.07 * s),
                    bark_dark,
                    0.0,
                );
            }
            let trunk_h = 2.65 * s;
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, trunk_h * 0.5, 0.0),
                Vec3::new(0.115 * s, trunk_h * 0.5, 0.115 * s),
                bark,
                0.0,
            );

            if has_leaves {
                let tiers = 5 + ((fl.id % 2) as usize);
                let start_y = 0.72 * s;
                let span_y = 2.15 * s;
                for ti in 0..tiers {
                    let frac = ti as f32 / (tiers as f32);
                    let tier_w = (0.76 - frac * 0.54) * s;
                    let tier_h = (0.26 - frac * 0.06) * s;
                    let y = start_y + frac * span_y;
                    let yaw = (ti as f32) * 0.42 + hash_f32(fl.id, 80 + ti as u64) * 0.3;
                    let col = if ti + 1 == tiers {
                        leaf_sun
                    } else if ti % 2 == 0 {
                        leaf_dark
                    } else {
                        leaf_mid
                    };
                    let tb = basis * Mat3::from_quat(Quat::from_rotation_y(yaw));
                    append_oriented_box(
                        verts,
                        indices,
                        origin + basis * Vec3::new(0.0, y, 0.0),
                        tb,
                        Vec3::new(tier_w, tier_h, tier_w),
                        col,
                        0.0,
                    );
                }
                // Crisp pine spire tip
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(0.0, start_y + span_y + 0.16 * s, 0.0),
                    Vec3::new(0.11 * s, 0.18 * s, 0.11 * s),
                    leaf_sun,
                    0.0,
                );
            }
        }
        FloraKind::BerryBush => {
            let bs = size_var * match fl.stage {
                FloraStage::Seed => 0.35,
                FloraStage::Sapling => 0.65,
                _ => 1.0,
            };
            // Woody base stem
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.08 * bs, 0.0),
                Vec3::new(0.07 * bs, 0.08 * bs, 0.07 * bs),
                bark_dark,
                0.0,
            );
            if has_leaves {
                let offsets = [
                    (0.0_f32, 0.28_f32, 0.0_f32, 0.25_f32, leaf_mid),
                    (0.16, 0.22, 0.11, 0.17, leaf_dark),
                    (-0.15, 0.21, -0.10, 0.18, leaf_dark),
                    (-0.08, 0.36, 0.12, 0.15, leaf_sun),
                ];
                for &(ox, oy, oz, r, col) in &offsets {
                    emit_box(
                        verts,
                        indices,
                        origin,
                        basis,
                        Vec3::new(ox * bs, oy * bs, oz * bs),
                        Vec3::new(r * bs, r * 0.85 * bs, r * bs),
                        col,
                        0.0,
                    );
                }
                if fl.berry_food > 0.35 {
                    for &(bx, by, bz) in &[
                        (0.24_f32, 0.30_f32, 0.14_f32),
                        (-0.22, 0.28, 0.16),
                        (0.08, 0.42, -0.18),
                        (-0.12, 0.24, -0.22),
                        (0.18, 0.22, -0.14),
                    ] {
                        emit_box(
                            verts,
                            indices,
                            origin,
                            basis,
                            Vec3::new(bx * bs, by * bs, bz * bs),
                            Vec3::splat(0.042 * bs),
                            [0.95, 0.20, 0.30],
                            0.18,
                        );
                    }
                }
            }
        }
    }
}

/// Builds a procedurally stylized Kenney-aesthetic structure grounded cleanly at `y = 0`.
pub fn append_voxel_structure(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    s: &WorldStructure,
    basis: Mat3,
    sim_t: f32,
    selected: bool,
) {
    let origin = s.local_pos;
    let var = 0.90 + hash_f32(s.id, 100) * 0.20;

    match s.kind {
        StructureKind::Campfire => {
            // Stone pebble ring
            let ring_n = 7 + (s.id % 2) as usize;
            for i in 0..ring_n {
                let a = (i as f32 / ring_n as f32) * std::f32::consts::TAU;
                let r = 0.29 * var;
                let sh = 0.82 + hash_f32(s.id, 110 + i as u64) * 0.26;
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(a.cos() * r, 0.065, a.sin() * r),
                    Vec3::new(0.085, 0.065, 0.085),
                    mul3([0.52, 0.53, 0.56], sh),
                    0.0,
                );
            }
            // Crossed charred timber logs
            for &yaw in &[0.35_f32, 1.92_f32] {
                let lb = basis * Mat3::from_quat(Quat::from_rotation_y(yaw));
                append_oriented_box(
                    verts,
                    indices,
                    origin + basis * Vec3::new(0.0, 0.07, 0.0),
                    lb,
                    Vec3::new(0.24 * var, 0.045, 0.05),
                    [0.32, 0.20, 0.11],
                    0.0,
                );
            }
            // Glowing ember bed + pulsing multi-voxel flames
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.05, 0.0),
                Vec3::new(0.14, 0.04, 0.14),
                [0.88, 0.26, 0.08],
                0.75,
            );
            let pulse = 0.86 + 0.22 * (sim_t * 6.0 + s.id as f32).sin();
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.21 * pulse, 0.0),
                Vec3::new(0.095, 0.14 * pulse, 0.095),
                [1.0, 0.54, 0.12],
                0.98,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.02, 0.36 * pulse, -0.01),
                Vec3::new(0.052, 0.095 * pulse, 0.052),
                [1.0, 0.88, 0.30],
                1.20,
            );
        }
        StructureKind::Shelter => {
            // Cozy timber cottage ~1.45m..1.65m tall (1.7x person height)
            let w = (0.58 + hash_f32(s.id, 120) * 0.12) * var;
            let d = (0.52 + hash_f32(s.id, 121) * 0.12) * var;
            let wall_h = 0.78 + hash_f32(s.id, 122) * 0.10;
            let roof_col = ROOF_PALETTE[(s.id as usize) % ROOF_PALETTE.len()];
            let roof_hi = lerp3(roof_col, [1.0, 0.96, 0.88], 0.18);
            let stone = [0.54, 0.54, 0.58];
            let wall_col = [0.88, 0.81, 0.68];
            let timber = [0.42, 0.26, 0.14];

            // Stone foundation
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.07, 0.0),
                Vec3::new(w + 0.05, 0.07, d + 0.05),
                stone,
                0.0,
            );
            // Front stone step
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.045, d + 0.12),
                Vec3::new(0.18, 0.045, 0.08),
                mul3(stone, 1.08),
                0.0,
            );
            // Warm plank walls
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.14 + wall_h * 0.5, 0.0),
                Vec3::new(w, wall_h * 0.5, d),
                wall_col,
                0.0,
            );
            // 4 corner timber posts
            for &(px, pz) in &[(-w, -d), (w, -d), (-w, d), (w, d)] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(px, 0.14 + wall_h * 0.5, pz),
                    Vec3::new(0.065, wall_h * 0.52, 0.065),
                    timber,
                    0.0,
                );
            }
            // Dark timber doorway on front +Z
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.43, d + 0.025),
                Vec3::new(0.14, 0.29, 0.03),
                [0.24, 0.14, 0.08],
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.74, d + 0.03),
                Vec3::new(0.17, 0.04, 0.035),
                timber,
                0.0,
            );
            // Glowing warm amber windows on X sides
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * (w + 0.02), 0.52, 0.0),
                    Vec3::new(0.026, 0.12, 0.12),
                    [1.0, 0.80, 0.34],
                    0.75,
                );
            }
            // Stepped pitched voxel gable roof (3 tiers)
            let roof_y = 0.14 + wall_h;
            for tier in 0..3 {
                let tf = tier as f32;
                let rw = (w + 0.12) * (1.0 - tf * 0.30);
                let rd = d + 0.10;
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(0.0, roof_y + 0.09 + tf * 0.16, 0.0),
                    Vec3::new(rw, 0.09, rd),
                    if tier == 2 { roof_hi } else { roof_col },
                    0.0,
                );
            }
            // Stone chimney
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(-w * 0.55, roof_y + 0.42, -d * 0.45),
                Vec3::new(0.10, 0.24, 0.10),
                stone,
                0.0,
            );
        }
        StructureKind::Stockpile => {
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.055, 0.0),
                Vec3::new(0.42 * var, 0.055, 0.42 * var),
                [0.46, 0.32, 0.18],
                0.0,
            );
            // Stacked crates & stone blocks
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(-0.16, 0.22, -0.12),
                Vec3::new(0.14, 0.12, 0.14),
                [0.68, 0.48, 0.26],
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.16, 0.21, 0.12),
                Vec3::new(0.13, 0.11, 0.13),
                [0.56, 0.58, 0.62],
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.02, 0.42, -0.06),
                Vec3::new(0.11, 0.10, 0.11),
                [0.74, 0.54, 0.30],
                0.0,
            );
        }
        StructureKind::Cairn => {
            let slabs = [
                (0.28_f32, 0.075_f32, 0.0_f32, 0.0_f32),
                (0.23, 0.19, 0.02, -0.02),
                (0.18, 0.31, -0.02, 0.02),
                (0.14, 0.43, 0.01, 0.01),
                (0.10, 0.55, 0.0, -0.01),
            ];
            for (i, &(r, y, ox, oz)) in slabs.iter().enumerate() {
                let c = mul3([0.54, 0.56, 0.60], 0.88 + hash_f32(s.id, 130 + i as u64) * 0.22);
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(ox, y, oz),
                    Vec3::new(r, 0.065, r * 0.88),
                    c,
                    0.0,
                );
            }
            // Soft luminescent memorial rune capstone
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.67, 0.0),
                Vec3::new(0.07, 0.08, 0.07),
                [0.52, 0.88, 1.0],
                0.55,
            );
        }
        StructureKind::CropPlot => {
            // Timber bed rails + dark rich soil
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.04, 0.0),
                Vec3::new(0.48, 0.04, 0.48),
                [0.44, 0.29, 0.15],
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.065, 0.0),
                Vec3::new(0.43, 0.035, 0.43),
                [0.24, 0.16, 0.09],
                0.0,
            );
            let h = 0.08 + s.progress.clamp(0.0, 1.0) * 0.34;
            let stalk_col = if s.progress >= 0.85 {
                [0.92, 0.78, 0.24]
            } else {
                [0.36, 0.78, 0.26]
            };
            for &ox in &[-0.24_f32, 0.0, 0.24] {
                for &oz in &[-0.24_f32, 0.0, 0.24] {
                    emit_box(
                        verts,
                        indices,
                        origin,
                        basis,
                        Vec3::new(ox, 0.09 + h * 0.5, oz),
                        Vec3::new(0.048, h * 0.5, 0.048),
                        stalk_col,
                        0.0,
                    );
                }
            }
        }
    }

    if selected {
        let top_y = match s.kind {
            StructureKind::Shelter => 1.92,
            _ => 1.05,
        };
        let db = basis * Mat3::from_quat(Quat::from_rotation_y(0.78) * Quat::from_rotation_x(0.65));
        append_oriented_box(
            verts,
            indices,
            origin + basis * Vec3::new(0.0, top_y, 0.0),
            db,
            Vec3::splat(0.085),
            [1.0, 0.88, 0.24],
            0.95,
        );
    }
}

/// Builds a procedurally stylized Kenney-aesthetic wildlife creature grounded at `y = 0`.
pub fn append_voxel_wildlife(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    w: &WildlifeAgent,
    basis: Mat3,
) {
    let origin = w.local_pos;
    let sc = 0.90 + hash_f32(w.id, 200) * 0.22;
    let hop = if matches!(w.species, WildlifeSpecies::Rabbit | WildlifeSpecies::IceHare) {
        w.walk_phase.sin().abs() * 0.10 * sc
    } else {
        0.0
    };
    let stride = w.walk_phase.sin() * 0.36;

    match w.species {
        WildlifeSpecies::Deer => {
            let coat = [0.68, 0.45, 0.24];
            let belly = [0.92, 0.86, 0.74];
            let antler = [0.88, 0.80, 0.64];
            let leg_h = 0.28 * sc;
            for &(lx, lz, sg) in &[
                (-0.085_f32, 0.17_f32, stride),
                (0.085, 0.17, -stride),
                (-0.085, -0.17, -stride),
                (0.085, -0.17, stride),
            ] {
                emit_tilted_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(lx * sc, leg_h, lz * sc),
                    Quat::from_rotation_x(sg),
                    Vec3::new(0.0, -leg_h * 0.5, 0.0),
                    Vec3::new(0.030 * sc, leg_h * 0.5, 0.032 * sc),
                    mul3(coat, 0.88),
                    0.0,
                );
            }
            // Body + cream underbelly + white tail puff
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.41 * sc, 0.0),
                Vec3::new(0.135 * sc, 0.135 * sc, 0.26 * sc),
                coat,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.31 * sc, 0.0),
                Vec3::new(0.115 * sc, 0.05 * sc, 0.21 * sc),
                belly,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.45 * sc, -0.28 * sc),
                Vec3::new(0.045 * sc, 0.055 * sc, 0.055 * sc),
                belly,
                0.0,
            );
            // Neck + sculpted head + dark eyes + branched antlers
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.58 * sc, 0.22 * sc),
                Vec3::new(0.068 * sc, 0.125 * sc, 0.075 * sc),
                coat,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.68 * sc, 0.28 * sc),
                Vec3::new(0.082 * sc, 0.078 * sc, 0.11 * sc),
                coat,
                0.0,
            );
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * 0.068 * sc, 0.70 * sc, 0.34 * sc),
                    Vec3::splat(0.018 * sc),
                    [0.08, 0.08, 0.10],
                    0.0,
                );
                // Branched antler
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * 0.08 * sc, 0.82 * sc, 0.24 * sc),
                    Vec3::new(0.018 * sc, 0.085 * sc, 0.018 * sc),
                    antler,
                    0.0,
                );
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * 0.12 * sc, 0.86 * sc, 0.27 * sc),
                    Vec3::new(0.042 * sc, 0.018 * sc, 0.042 * sc),
                    antler,
                    0.0,
                );
            }
        }
        WildlifeSpecies::Fox | WildlifeSpecies::Wolf => {
            let is_fox = w.species == WildlifeSpecies::Fox;
            let coat = if is_fox { [0.90, 0.42, 0.15] } else { [0.46, 0.49, 0.54] };
            let chest = if is_fox { [0.96, 0.92, 0.86] } else { [0.76, 0.78, 0.82] };
            let leg_c = if is_fox { [0.22, 0.16, 0.14] } else { mul3(coat, 0.85) };
            let leg_h = if is_fox { 0.14 * sc } else { 0.20 * sc };
            let body_h = if is_fox { 0.23 * sc } else { 0.31 * sc };
            let body_ext = if is_fox {
                Vec3::new(0.095 * sc, 0.095 * sc, 0.20 * sc)
            } else {
                Vec3::new(0.12 * sc, 0.12 * sc, 0.24 * sc)
            };
            for &(lx, lz, sg) in &[
                (-0.07_f32, 0.13_f32, stride),
                (0.07, 0.13, -stride),
                (-0.07, -0.13, -stride),
                (0.07, -0.13, stride),
            ] {
                emit_tilted_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(lx * sc, leg_h, lz * sc),
                    Quat::from_rotation_x(sg),
                    Vec3::new(0.0, -leg_h * 0.5, 0.0),
                    Vec3::new(0.028 * sc, leg_h * 0.5, 0.028 * sc),
                    leg_c,
                    0.0,
                );
            }
            emit_box(verts, indices, origin, basis, Vec3::new(0.0, body_h, 0.0), body_ext, coat, 0.0);
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, body_h + 0.02 * sc, body_ext.z * 0.82),
                Vec3::new(body_ext.x * 0.76, body_ext.y * 0.82, 0.05 * sc),
                chest,
                0.0,
            );
            let head_c = Vec3::new(0.0, body_h + 0.10 * sc, body_ext.z + 0.05 * sc);
            emit_box(
                verts,
                indices,
                origin,
                basis,
                head_c,
                Vec3::splat(body_ext.x * 0.78),
                coat,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                head_c + Vec3::new(0.0, -0.02 * sc, 0.09 * sc),
                Vec3::new(body_ext.x * 0.42, body_ext.x * 0.36, 0.055 * sc),
                coat,
                0.0,
            );
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    head_c + Vec3::new(side * 0.06 * sc, 0.09 * sc, -0.01 * sc),
                    Vec3::new(0.024 * sc, 0.048 * sc, 0.024 * sc),
                    leg_c,
                    0.0,
                );
            }
            // Bushy tail + white fox tip
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, body_h + 0.03 * sc, -body_ext.z - 0.10 * sc),
                Vec3::new(0.045 * sc, 0.045 * sc, 0.11 * sc),
                coat,
                0.0,
            );
            if is_fox {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(0.0, body_h + 0.03 * sc, -body_ext.z - 0.21 * sc),
                    Vec3::new(0.04 * sc, 0.04 * sc, 0.05 * sc),
                    chest,
                    0.0,
                );
            }
        }
        WildlifeSpecies::Rabbit | WildlifeSpecies::IceHare => {
            let coat = if w.species == WildlifeSpecies::IceHare {
                [0.92, 0.96, 1.0]
            } else {
                [0.86, 0.76, 0.64]
            };
            let base_y = hop;
            // Feet at y = 0 + hop
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * 0.065 * sc, base_y + 0.025 * sc, 0.04 * sc),
                    Vec3::new(0.032 * sc, 0.025 * sc, 0.06 * sc),
                    mul3(coat, 0.92),
                    0.0,
                );
            }
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, base_y + 0.11 * sc, 0.0),
                Vec3::new(0.095 * sc, 0.085 * sc, 0.13 * sc),
                coat,
                0.0,
            );
            // Cotton tail
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, base_y + 0.12 * sc, -0.15 * sc),
                Vec3::splat(0.042 * sc),
                [0.98, 0.98, 0.98],
                0.0,
            );
            // Head + tall tilted ears
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, base_y + 0.20 * sc, 0.10 * sc),
                Vec3::splat(0.072 * sc),
                coat,
                0.0,
            );
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_tilted_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * 0.045 * sc, base_y + 0.26 * sc, 0.08 * sc),
                    Quat::from_rotation_z(-side * 0.16),
                    Vec3::new(0.0, 0.065 * sc, 0.0),
                    Vec3::new(0.022 * sc, 0.068 * sc, 0.022 * sc),
                    coat,
                    0.0,
                );
            }
        }
        WildlifeSpecies::DuneBeetle => {
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.09 * sc, 0.0),
                Vec3::new(0.13 * sc, 0.07 * sc, 0.16 * sc),
                [0.18, 0.58, 0.54],
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.14 * sc, -0.02 * sc),
                Vec3::new(0.08 * sc, 0.03 * sc, 0.10 * sc),
                [0.86, 0.72, 0.26],
                0.05,
            );
            for &lz in &[-0.09_f32, 0.0, 0.09] {
                for &side in &[-1.0_f32, 1.0_f32] {
                    emit_box(
                        verts,
                        indices,
                        origin,
                        basis,
                        Vec3::new(side * 0.15 * sc, 0.035 * sc, lz * sc),
                        Vec3::new(0.045 * sc, 0.02 * sc, 0.02 * sc),
                        [0.16, 0.22, 0.24],
                        0.0,
                    );
                }
            }
        }
    }
}

/// Builds a procedurally stylized Kenney-aesthetic HandCart or OutriggerRaft grounded at `y = 0`.
pub fn append_voxel_vehicle(
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    v: &Vehicle,
    basis: Mat3,
) {
    let origin = v.local_pos;
    let var = 0.94 + hash_f32(v.id, 300) * 0.12;
    let timber = [0.56, 0.36, 0.18];
    let dark_wood = [0.34, 0.21, 0.10];

    match v.kind {
        VehicleKind::HandCart => {
            // Spoked wheels touching y = 0.0
            for &side in &[-1.0_f32, 1.0_f32] {
                let wx = side * 0.34 * var;
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(wx, 0.17 * var, -0.02),
                    Vec3::new(0.04, 0.17 * var, 0.17 * var),
                    dark_wood,
                    0.0,
                );
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(wx, 0.17 * var, -0.02),
                    Vec3::new(0.048, 0.07 * var, 0.07 * var),
                    [0.72, 0.56, 0.34],
                    0.0,
                );
            }
            // Bed & slatted sides
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.24 * var, -0.02),
                Vec3::new(0.28 * var, 0.045, 0.36 * var),
                timber,
                0.0,
            );
            for &side in &[-1.0_f32, 1.0_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * 0.25 * var, 0.37 * var, -0.02),
                    Vec3::new(0.035, 0.095, 0.36 * var),
                    timber,
                    0.0,
                );
                // Pull handles forward
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(side * 0.18 * var, 0.29 * var, 0.44 * var),
                    Vec3::new(0.028, 0.028, 0.18 * var),
                    dark_wood,
                    0.0,
                );
            }
            // Cargo crate
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.37 * var, -0.05),
                Vec3::new(0.16 * var, 0.10 * var, 0.18 * var),
                [0.78, 0.60, 0.32],
                0.0,
            );
        }
        VehicleKind::OutriggerRaft => {
            // Lashed-log hull grounded at y = 0
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.07, 0.0),
                Vec3::new(0.32 * var, 0.07, 0.72 * var),
                timber,
                0.0,
            );
            // Outrigger pontoon + crossbeams
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.56 * var, 0.055, 0.0),
                Vec3::new(0.07, 0.055, 0.48 * var),
                dark_wood,
                0.0,
            );
            for &bz in &[-0.28_f32, 0.28_f32] {
                emit_box(
                    verts,
                    indices,
                    origin,
                    basis,
                    Vec3::new(0.28 * var, 0.13, bz * var),
                    Vec3::new(0.30 * var, 0.03, 0.035),
                    dark_wood,
                    0.0,
                );
            }
            // Mast & striped Kenney sail
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.72 * var, 0.06),
                Vec3::new(0.04, 0.60 * var, 0.04),
                dark_wood,
                0.0,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.88 * var, 0.12),
                Vec3::new(0.38 * var, 0.34 * var, 0.032),
                [0.96, 0.94, 0.88],
                0.04,
            );
            emit_box(
                verts,
                indices,
                origin,
                basis,
                Vec3::new(0.0, 0.88 * var, 0.125),
                Vec3::new(0.38 * var, 0.09 * var, 0.035),
                [0.86, 0.34, 0.24],
                0.04,
            );
        }
    }
}
