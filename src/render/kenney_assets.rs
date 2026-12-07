use std::sync::OnceLock;

use glam::{Mat3, Mat4, Vec3};
use image::{ImageFormat, RgbaImage};

use crate::voxel::mesher::VoxelVertex;

#[derive(Clone, Debug)]
pub struct KenneyVert {
    pub pos: Vec3,
    pub normal: Vec3,
    pub color: [f32; 3],
    pub is_foliage: bool,
    pub height_norm: f32,
}

#[derive(Clone, Debug)]
pub struct KenneyMesh {
    pub verts: Vec<KenneyVert>,
    pub indices: Vec<u32>,
    pub height: f32,
}

pub struct KenneyLibrary {
    pub char_male: KenneyMesh,
    pub char_female: KenneyMesh,
    pub char_worker: KenneyMesh,
    pub tree_oak: KenneyMesh,
    pub tree_pine: KenneyMesh,
    pub tree_detailed: KenneyMesh,
    pub bush_detailed: KenneyMesh,
    pub stump: KenneyMesh,
    pub rock_cairn: KenneyMesh,
    pub campfire_pit: KenneyMesh,
    pub tent_canvas: KenneyMesh,
    pub tool_axe: KenneyMesh,
    pub tool_axe_iron: KenneyMesh,
    pub cart: KenneyMesh,
}

static LIB_CACHE: OnceLock<KenneyLibrary> = OnceLock::new();

pub fn global_kenney_library() -> &'static KenneyLibrary {
    LIB_CACHE.get_or_init(KenneyLibrary::load_embedded)
}

#[inline]
fn srgb_to_linear_u8(c: u8) -> f32 {
    ((c as f32) / 255.0).powf(2.2)
}

fn sample_rgba(img: &RgbaImage, u: f32, v: f32) -> [f32; 3] {
    let w = img.width().max(1);
    let h = img.height().max(1);
    let uf = u.rem_euclid(1.0);
    let vf = v.rem_euclid(1.0);
    let x = ((uf * (w as f32 - 1.0)).round() as u32).min(w - 1);
    let y = ((vf * (h as f32 - 1.0)).round() as u32).min(h - 1);
    let px = img.get_pixel(x, y);
    [
        srgb_to_linear_u8(px[0]),
        srgb_to_linear_u8(px[1]),
        srgb_to_linear_u8(px[2]),
    ]
}

fn collect_node_meshes(
    node: &gltf::Node,
    parent_xform: Mat4,
    bin: &[u8],
    colormap: Option<&RgbaImage>,
    verts: &mut Vec<KenneyVert>,
    indices: &mut Vec<u32>,
) {
    let local = Mat4::from_cols_array_2d(&node.transform().matrix());
    let world = parent_xform * local;

    if let Some(mesh) = node.mesh() {
        // Skinned glTF meshes encode vertex positions in rest pose directly; unskinned nodes use node world transform.
        let use_xform = if node.skin().is_some() { Mat4::IDENTITY } else { world };
        let normal_mat = Mat3::from_mat4(use_xform);

        for prim in mesh.primitives() {
            let reader = prim.reader(|buf| if buf.index() == 0 { Some(bin) } else { None });
            let Some(pos_iter) = reader.read_positions() else {
                continue;
            };
            let positions: Vec<[f32; 3]> = pos_iter.collect();
            let normals: Vec<[f32; 3]> = reader
                .read_normals()
                .map(|n| n.collect())
                .unwrap_or_else(|| vec![[0.0, 1.0, 0.0]; positions.len()]);
            let uvs: Vec<[f32; 2]> = reader
                .read_tex_coords(0)
                .map(|tc| tc.into_f32().collect())
                .unwrap_or_else(|| vec![[0.5, 0.5]; positions.len()]);

            let mat = prim.material();
            let mat_name = mat.name().unwrap_or("").to_ascii_lowercase();
            let is_foliage = mat_name.contains("leaf")
                || mat_name.contains("foliage")
                || mat_name.contains("bush");
            let pbr = mat.pbr_metallic_roughness();
            let has_tex = pbr.base_color_texture().is_some() && colormap.is_some();
            let factor = pbr.base_color_factor();
            let flat_col = [factor[0], factor[1], factor[2]];

            let base_idx = verts.len() as u32;
            for i in 0..positions.len() {
                let p = use_xform.transform_point3(Vec3::from(positions[i]));
                let n = (normal_mat * Vec3::from(normals[i])).normalize_or_zero();
                let color = if has_tex {
                    let img = colormap.unwrap();
                    let tex_c = sample_rgba(img, uvs[i][0], uvs[i][1]);
                    [
                        tex_c[0] * flat_col[0],
                        tex_c[1] * flat_col[1],
                        tex_c[2] * flat_col[2],
                    ]
                } else {
                    flat_col
                };
                verts.push(KenneyVert {
                    pos: p,
                    normal: if n.length_squared() > 1e-4 { n } else { Vec3::Y },
                    color,
                    is_foliage,
                    height_norm: 0.5,
                });
            }

            if let Some(ind_iter) = reader.read_indices() {
                for ix in ind_iter.into_u32() {
                    indices.push(base_idx + ix);
                }
            } else {
                for i in 0..(positions.len() as u32) {
                    indices.push(base_idx + i);
                }
            }
        }
    }

    for child in node.children() {
        collect_node_meshes(&child, world, bin, colormap, verts, indices);
    }
}

pub fn load_glb_mesh(
    glb_bytes: &[u8],
    fallback_colormap_png: Option<&[u8]>,
    target_height: f32,
) -> KenneyMesh {
    let gltf = gltf::Gltf::from_slice(glb_bytes).expect("Valid Kenney GLB");
    let bin = gltf.blob.as_deref().unwrap_or(&[]);

    // Decode sibling or embedded PNG colormap cleanly
    let decoded_png = fallback_colormap_png.and_then(|bytes| {
        image::load_from_memory_with_format(bytes, ImageFormat::Png)
            .ok()
            .map(|im| im.to_rgba8())
    });

    let mut verts = Vec::new();
    let mut indices = Vec::new();

    if let Some(scene) = gltf.default_scene().or_else(|| gltf.scenes().next()) {
        for node in scene.nodes() {
            collect_node_meshes(
                &node,
                Mat4::IDENTITY,
                bin,
                decoded_png.as_ref(),
                &mut verts,
                &mut indices,
            );
        }
    }

    if verts.is_empty() {
        return KenneyMesh {
            verts,
            indices,
            height: target_height,
        };
    }

    let mut min_p = Vec3::splat(f32::MAX);
    let mut max_p = Vec3::splat(f32::MIN);
    for v in &verts {
        min_p = min_p.min(v.pos);
        max_p = max_p.max(v.pos);
    }
    let raw_h = (max_p.y - min_p.y).max(0.01);
    let cx = (min_p.x + max_p.x) * 0.5;
    let cz = (min_p.z + max_p.z) * 0.5;
    let scale = target_height / raw_h;

    for v in &mut verts {
        let shifted = Vec3::new(v.pos.x - cx, v.pos.y - min_p.y, v.pos.z - cz) * scale;
        v.pos = shifted;
        v.height_norm = (shifted.y / target_height).clamp(0.0, 1.0);
    }

    KenneyMesh {
        verts,
        indices,
        height: target_height,
    }
}

impl KenneyLibrary {
    fn load_embedded() -> Self {
        let char_tex = include_bytes!("../../assets/kenney/mini-characters/Textures/colormap.png");
        let surv_tex = include_bytes!("../../assets/kenney/survival-kit/Textures/colormap.png");
        let town_tex = include_bytes!("../../assets/kenney/fantasy-town-kit/Textures/colormap.png");

        Self {
            char_male: load_glb_mesh(
                include_bytes!("../../assets/kenney/mini-characters/character-male-a.glb"),
                Some(char_tex),
                1.08,
            ),
            char_female: load_glb_mesh(
                include_bytes!("../../assets/kenney/mini-characters/character-female-a.glb"),
                Some(char_tex),
                1.06,
            ),
            char_worker: load_glb_mesh(
                include_bytes!("../../assets/kenney/mini-characters/character-worker.glb"),
                Some(char_tex),
                1.08,
            ),
            tree_oak: load_glb_mesh(
                include_bytes!("../../assets/kenney/nature-kit/tree_oak.glb"),
                None,
                2.05,
            ),
            tree_pine: load_glb_mesh(
                include_bytes!("../../assets/kenney/nature-kit/tree_pineDefaultA.glb"),
                None,
                2.35,
            ),
            tree_detailed: load_glb_mesh(
                include_bytes!("../../assets/kenney/nature-kit/tree_detailed.glb"),
                None,
                2.20,
            ),
            bush_detailed: load_glb_mesh(
                include_bytes!("../../assets/kenney/nature-kit/plant_bushDetailed.glb"),
                None,
                0.78,
            ),
            stump: load_glb_mesh(
                include_bytes!("../../assets/kenney/nature-kit/stump_roundDetailed.glb"),
                None,
                0.42,
            ),
            rock_cairn: load_glb_mesh(
                include_bytes!("../../assets/kenney/nature-kit/rock_largeA.glb"),
                None,
                0.75,
            ),
            campfire_pit: load_glb_mesh(
                include_bytes!("../../assets/kenney/survival-kit/campfire-pit.glb"),
                Some(surv_tex),
                0.55,
            ),
            tent_canvas: load_glb_mesh(
                include_bytes!("../../assets/kenney/survival-kit/tent-canvas.glb"),
                Some(surv_tex),
                1.28,
            ),
            tool_axe: load_glb_mesh(
                include_bytes!("../../assets/kenney/survival-kit/tool-axe.glb"),
                Some(surv_tex),
                0.46,
            ),
            tool_axe_iron: load_glb_mesh(
                include_bytes!("../../assets/kenney/survival-kit/tool-axe-upgraded.glb"),
                Some(surv_tex),
                0.50,
            ),
            cart: load_glb_mesh(
                include_bytes!("../../assets/kenney/fantasy-town-kit/cart.glb"),
                Some(town_tex),
                0.85,
            ),
        }
    }
}

/// Emits a KenneyMesh into planet-local VoxelVertex buffers with smooth stylized shading
/// (`uv_emissive.w = -1.0`), optional foliage tinting, optional tribe tunic accent, and walk bob.
#[allow(clippy::too_many_arguments)]
pub fn append_kenney_mesh(
    mesh: &KenneyMesh,
    verts: &mut Vec<VoxelVertex>,
    indices: &mut Vec<u32>,
    origin: Vec3,
    basis: Mat3,
    scale: f32,
    foliage_tint: Option<[f32; 3]>,
    torso_accent: Option<[f32; 3]>,
    walk_stride: f32,
    emissive: f32,
) {
    let base = verts.len() as u32;
    let rot_mat = basis;
    verts.reserve(mesh.verts.len());
    for v in &mesh.verts {
        let mut lp = v.pos * scale;
        // Subtle bipedal stride swing on character legs while keeping upper body upright
        if walk_stride.abs() > 0.001 && v.height_norm < 0.36 {
            let side = if lp.x >= 0.0 { 1.0 } else { -1.0 };
            lp.z += walk_stride * side * (1.0 - v.height_norm / 0.36) * 0.16 * scale;
        }
        let p = origin + rot_mat * lp;
        let n = (rot_mat * v.normal).normalize_or_zero();
        let mut col = v.color;
        if v.is_foliage {
            if let Some(ft) = foliage_tint {
                col = [
                    col[0] * 0.35 + ft[0] * 0.65,
                    col[1] * 0.35 + ft[1] * 0.65,
                    col[2] * 0.35 + ft[2] * 0.65,
                ];
            }
        } else if let Some(acc) = torso_accent {
            if v.height_norm > 0.35 && v.height_norm < 0.66 {
                col = [
                    col[0] * 0.55 + acc[0] * 0.45,
                    col[1] * 0.55 + acc[1] * 0.45,
                    col[2] * 0.55 + acc[2] * 0.45,
                ];
            }
        }
        verts.push(VoxelVertex {
            pos: p.to_array(),
            normal: n.to_array(),
            color_ao: [col[0], col[1], col[2], 1.0],
            uv_emissive: [0.5, 0.5, emissive, -1.0],
        });
    }
    indices.extend(mesh.indices.iter().map(|ix| base + ix));
}
