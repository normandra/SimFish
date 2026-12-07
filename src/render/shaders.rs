pub const SKY_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>, // xyz = sun rel to cam, w = time
    params: vec4<f32>,      // x = aspect, y = unused, z = unused, w = unused
};

@group(0) @binding(0)
var<uniform> frame: FrameUniform;

struct VsOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) ndc: vec2<f32>,
};

@vertex
fn vs_main(@builtin(vertex_index) vid: u32) -> VsOut {
    var pts = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    let p = pts[vid];
    var out: VsOut;
    out.clip_pos = vec4<f32>(p, 0.9999, 1.0);
    out.ndc = p;
    return out;
}

fn hash_3d(p: vec3<f32>) -> f32 {
    let q = fract(p * vec3<f32>(0.1031, 0.1030, 0.0973));
    let r = q + vec3<f32>(dot(q, q.yxz + vec3<f32>(33.33)));
    return fract((r.x + r.y) * r.z);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let far_clip = frame.inv_view_proj * vec4<f32>(in.ndc, 1.0, 1.0);
    let dir = normalize(far_clip.xyz / far_clip.w);

    // Deep cosmic background gradient + faint milky-way band
    let gal = pow(1.0 - abs(dot(dir, normalize(vec3<f32>(0.24, 0.88, -0.40)))), 3.0);
    var col = vec3<f32>(0.012, 0.016, 0.032) + vec3<f32>(0.032, 0.044, 0.095) * gal;

    // Crisp circular pinpoint stars on layered spherical hash cells
    let g1 = dir * 320.0;
    let c1 = floor(g1);
    let f1 = fract(g1) - vec3<f32>(0.5);
    let h1 = hash_3d(c1);
    if h1 > 0.986 {
        let twinkle = 0.78 + 0.22 * sin(frame.sun_rel_pos.w * 1.9 + h1 * 120.0);
        let d_dot = length(f1);
        let disc = smoothstep(0.32, 0.06, d_dot) * smoothstep(0.986, 0.999, h1) * twinkle;
        let tint = mix(vec3<f32>(0.76, 0.86, 1.0), vec3<f32>(1.0, 0.88, 0.72), fract(h1 * 43.0));
        col += tint * disc * 1.55;
    }

    let g2 = dir * 165.0 + vec3<f32>(17.3);
    let c2 = floor(g2);
    let f2 = fract(g2) - vec3<f32>(0.5);
    let h2 = hash_3d(c2);
    if h2 > 0.993 {
        let disc2 = smoothstep(0.28, 0.05, length(f2)) * smoothstep(0.993, 0.9998, h2);
        col += vec3<f32>(0.94, 0.96, 1.0) * disc2 * 1.35;
    }

    // Subtle solar bloom halo
    let sun_dir = normalize(frame.sun_rel_pos.xyz);
    let sdot = max(dot(dir, sun_dir), 0.0);
    col += vec3<f32>(1.0, 0.65, 0.24) * pow(sdot, 52.0) * 0.34;

    return vec4<f32>(col, 1.0);
}
"#;

pub const SHADOW_WGSL: &str = r#"
struct ShadowUniform {
    light_vp_rel: mat4x4<f32>,
    params: vec4<f32>, // x = enabled (1.0/0.0)
};

struct ModelUniform {
    model_rel: mat4x4<f32>,
    sun_to_body: vec4<f32>,
    atmo_tint: vec4<f32>,
};

@group(0) @binding(0)
var<uniform> shadow_u: ShadowUniform;
@group(1) @binding(0)
var<uniform> model: ModelUniform;

struct VsIn {
    @location(0) pos: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) color_ao: vec4<f32>,
    @location(3) uv_emissive: vec4<f32>,
};

@vertex
fn vs_main(in: VsIn) -> @builtin(position) vec4<f32> {
    let rp = (model.model_rel * vec4<f32>(in.pos, 1.0)).xyz;
    return shadow_u.light_vp_rel * vec4<f32>(rp, 1.0);
}
"#;

pub const VOXEL_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>,
    params: vec4<f32>,
};

struct ModelUniform {
    model_rel: mat4x4<f32>,
    sun_to_body: vec4<f32>, // xyz = unit dir from body toward Helios
    atmo_tint: vec4<f32>,   // rgb = atmo color, w = strength
};

struct ShadowUniform {
    light_vp_rel: mat4x4<f32>,
    params: vec4<f32>, // x = shadow_enabled (1.0/0.0), y = shadow_texel
};

@group(0) @binding(0)
var<uniform> frame: FrameUniform;
@group(1) @binding(0)
var<uniform> model: ModelUniform;
@group(2) @binding(0)
var<uniform> shadow_u: ShadowUniform;
@group(2) @binding(1)
var shadow_tex: texture_depth_2d;
@group(2) @binding(2)
var shadow_samp: sampler_comparison;

struct VsIn {
    @location(0) pos: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) color_ao: vec4<f32>,
    @location(3) uv_emissive: vec4<f32>,
};

struct VsOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) rel_pos: vec3<f32>,
    @location(1) world_nrm: vec3<f32>,
    @location(2) color_ao: vec4<f32>,
    @location(3) uv_emissive: vec4<f32>,
    @location(4) shadow_pos: vec4<f32>,
};

@vertex
fn vs_main(in: VsIn) -> VsOut {
    var out: VsOut;
    let rp = (model.model_rel * vec4<f32>(in.pos, 1.0)).xyz;
    out.clip_pos = frame.view_proj * vec4<f32>(rp, 1.0);
    out.rel_pos = rp;
    out.world_nrm = normalize((model.model_rel * vec4<f32>(in.normal, 0.0)).xyz);
    out.color_ao = in.color_ao;
    out.uv_emissive = in.uv_emissive;
    // Slight normal offset reduces shadow acne without peter-panning
    out.shadow_pos = shadow_u.light_vp_rel * vec4<f32>(rp + out.world_nrm * 0.08, 1.0);
    return out;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let n = normalize(in.world_nrm);
    let sun_dir = normalize(model.sun_to_body.xyz);
    let block_id = i32(round(in.uv_emissive.w));

    // Directional solar shadow PCF lookup (uniform control flow for WebGL2)
    let sh_ndc = in.shadow_pos.xyz / max(in.shadow_pos.w, 0.0001);
    let sh_uv = vec2<f32>(sh_ndc.x * 0.5 + 0.5, 0.5 - sh_ndc.y * 0.5);
    let sh_z = clamp(sh_ndc.z - 0.0022, 0.0, 1.0);
    let tx = max(shadow_u.params.y, 0.00097);
    let s0 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(-tx, -tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let s1 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(tx, -tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let s2 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(-tx, tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let s3 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(tx, tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let raw_pcf = (s0 + s1 + s2 + s3) * 0.25;
    let in_sh_box = sh_uv.x > 0.01 && sh_uv.x < 0.99 && sh_uv.y > 0.01 && sh_uv.y < 0.99 && sh_ndc.z >= 0.0 && sh_ndc.z <= 1.0;
    let solar_vis = select(1.0, mix(0.32, 1.0, raw_pcf), shadow_u.params.x > 0.5 && in_sh_box);

    // Procedural 8x8 blocky texel variation ONLY for terrain voxels (block_id >= 0);
    // procedural Kenney-style micro-voxel entity meshes pass block_id = -1.0 for clean crisp bevels.
    var albedo = in.color_ao.rgb;
    var gx = 0.0;
    var gy = 0.0;
    let edge = min(min(in.uv_emissive.x, 1.0 - in.uv_emissive.x), min(in.uv_emissive.y, 1.0 - in.uv_emissive.y));
    if block_id >= 0 {
        gx = floor(in.uv_emissive.x * 8.0);
        gy = floor(in.uv_emissive.y * 8.0);
        let cell_h = fract(sin(gx * 12.9898 + gy * 78.233 + in.uv_emissive.w * 19.3) * 43758.5453);
        albedo = albedo * (0.91 + cell_h * 0.16);

        // Distinct copper/iron ore flecks
        if block_id == 12 {
            if cell_h > 0.74 {
                albedo = mix(vec3<f32>(0.92, 0.50, 0.22), vec3<f32>(0.30, 0.74, 0.64), step(0.88, cell_h));
            } else {
                albedo = vec3<f32>(0.42, 0.43, 0.46) * (0.9 + cell_h * 0.14);
            }
        } else if block_id == 13 {
            if cell_h > 0.75 {
                albedo = vec3<f32>(0.88, 0.78, 0.68);
            } else {
                albedo = vec3<f32>(0.40, 0.40, 0.44) * (0.9 + cell_h * 0.14);
            }
        }

        // Subtle crisp edge bevel frame per terrain voxel
        let bevel = smoothstep(0.0, 0.075, edge);
        albedo *= mix(0.84, 1.02, bevel);
    } else {
        // Subtle clean micro-voxel bevel for Kenney-style procedural colonists, trees & shelters
        let bevel = smoothstep(0.0, 0.045, edge);
        albedo *= mix(0.92, 1.02, bevel);
    }

    let ndl = dot(n, sun_dir);
    let wrap_diff = clamp((ndl + 0.18) / 1.18, 0.0, 1.0);
    let twilight = exp(-pow((ndl - 0.02) / 0.24, 2.0));

    // Ambient bounces (sunlit atmosphere fill vs cool starlight on night side)
    let sky_fill = mix(vec3<f32>(0.08, 0.10, 0.18), model.atmo_tint.rgb * 0.42 + vec3<f32>(0.18, 0.20, 0.24), clamp(ndl * 0.5 + 0.5, 0.0, 1.0));
    let direct_sun = (vec3<f32>(1.14, 1.07, 0.96) * wrap_diff + vec3<f32>(0.95, 0.44, 0.18) * twilight * 0.26) * solar_vis;

    let ao = in.color_ao.a;
    var lit = albedo * (sky_fill * 0.52 + direct_sun) * mix(0.55, 1.0, ao);

    // Emissive magma, campfire flames & luminescent crystals
    let em = in.uv_emissive.z;
    if em > 0.05 {
        let pulse = 0.85 + 0.22 * sin(frame.sun_rel_pos.w * 2.4 + gx * 0.7 + gy);
        lit += albedo * em * pulse;
    }

    // Subtle volumetric atmospheric aerial perspective rim (kept light so zoomed-out macro-voxel planets stay crisp)
    let view_dir = normalize(-in.rel_pos);
    let dist_fog = smoothstep(140.0, 1200.0, length(in.rel_pos)) * 0.08;
    let rim = pow(1.0 - max(dot(n, view_dir), 0.0), 3.0);
    lit = mix(lit, model.atmo_tint.rgb, (rim * model.atmo_tint.w * 0.40 + dist_fog) * clamp(ndl + 0.35, 0.08, 1.0));

    return vec4<f32>(lit, 1.0);
}
"#;

pub const SUN_SPHERE_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>,
    params: vec4<f32>,
};

struct ModelUniform {
    model_rel: mat4x4<f32>,
    sun_to_body: vec4<f32>,
    atmo_tint: vec4<f32>,
};

@group(0) @binding(0)
var<uniform> frame: FrameUniform;
@group(1) @binding(0)
var<uniform> model: ModelUniform;

struct VsIn {
    @location(0) pos: vec3<f32>,
    @location(1) normal: vec3<f32>,
};

struct VsOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) local_pos: vec3<f32>,
    @location(1) world_nrm: vec3<f32>,
    @location(2) rel_pos: vec3<f32>,
};

@vertex
fn vs_main(in: VsIn) -> VsOut {
    var out: VsOut;
    let rp = (model.model_rel * vec4<f32>(in.pos, 1.0)).xyz;
    out.clip_pos = frame.view_proj * vec4<f32>(rp, 1.0);
    out.local_pos = in.pos;
    out.world_nrm = normalize((model.model_rel * vec4<f32>(in.normal, 0.0)).xyz);
    out.rel_pos = rp;
    return out;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let t = frame.sun_rel_pos.w;
    let p = normalize(in.local_pos);
    let swirl = sin(p.x * 7.0 + t * 1.1) * cos(p.y * 6.5 - t * 0.8) * sin(p.z * 8.0 + t * 0.7);
    let cells = 0.5 + 0.5 * swirl;
    let view_dir = normalize(-in.rel_pos);
    let ndv = clamp(dot(normalize(in.world_nrm), view_dir), 0.0, 1.0);
    let core = mix(vec3<f32>(1.0, 0.45, 0.12), vec3<f32>(1.18, 0.94, 0.52), clamp(cells * 0.65 + ndv * 0.45, 0.0, 1.0));
    return vec4<f32>(core, 1.0);
}
"#;

pub const WATER_ATMO_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>,
    params: vec4<f32>,
};

struct ModelUniform {
    model_rel: mat4x4<f32>,
    sun_to_body: vec4<f32>, // xyz = dir to Helios, w = mode (0 = water, 1 = atmosphere halo)
    atmo_tint: vec4<f32>,   // rgb = color, a = alpha scale
};

@group(0) @binding(0)
var<uniform> frame: FrameUniform;
@group(1) @binding(0)
var<uniform> model: ModelUniform;

struct VsIn {
    @location(0) pos: vec3<f32>,
    @location(1) normal: vec3<f32>,
};

struct VsOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) local_pos: vec3<f32>,
    @location(1) world_nrm: vec3<f32>,
    @location(2) rel_pos: vec3<f32>,
};

@vertex
fn vs_main(in: VsIn) -> VsOut {
    var out: VsOut;
    var p = in.pos;
    if model.sun_to_body.w < 0.5 {
        let t = frame.sun_rel_pos.w;
        let wv = sin(p.x * 12.0 + t * 2.2) * cos(p.z * 11.0 + t * 1.7) * 0.0028;
        p += in.normal * wv;
    }
    let rp = (model.model_rel * vec4<f32>(p, 1.0)).xyz;
    out.clip_pos = frame.view_proj * vec4<f32>(rp, 1.0);
    out.local_pos = p;
    out.world_nrm = normalize((model.model_rel * vec4<f32>(in.normal, 0.0)).xyz);
    out.rel_pos = rp;
    return out;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let n = normalize(in.world_nrm);
    let view_dir = normalize(-in.rel_pos);
    let sun_dir = normalize(model.sun_to_body.xyz);
    let fresnel = pow(1.0 - max(dot(n, view_dir), 0.0), 2.5);
    let ndl = dot(n, sun_dir);

    if model.sun_to_body.w > 0.5 {
        // Volumetric Rayleigh/Mie limb twilight & planetary atmospheric haze
        let day_f = smoothstep(-0.32, 0.40, ndl);
        let forward_mie = pow(max(dot(view_dir, -sun_dir), 0.0), 6.0) * 0.32;
        let alpha = clamp((fresnel * 0.88 + forward_mie) * model.atmo_tint.a * (0.16 + 0.84 * day_f), 0.0, 0.68);
        let twilight = exp(-pow((ndl - 0.02) / 0.24, 2.0));
        let col = mix(model.atmo_tint.rgb, vec3<f32>(1.0, 0.56, 0.26), twilight * 0.52);
        return vec4<f32>(col, alpha);
    }

    // Translucent ocean with subtle ripples and solar glint
    let t = frame.sun_rel_pos.w;
    let p = normalize(in.local_pos);
    let rip = 0.5 + 0.5 * sin(p.x * 26.0 + t * 1.8) * cos(p.z * 24.0 - t * 1.4);
    let water_base = mix(model.atmo_tint.rgb * 0.65, model.atmo_tint.rgb * 1.15, rip * 0.55 + fresnel * 0.45);
    let day_light = clamp((ndl + 0.22) / 1.22, 0.14, 1.0);
    let half_v = normalize(sun_dir + view_dir);
    let spec = pow(max(dot(n, half_v), 0.0), 42.0) * smoothstep(-0.1, 0.2, ndl);
    let col = water_base * day_light + vec3<f32>(1.0, 0.94, 0.82) * spec * 0.85;
    let alpha = clamp(0.76 + fresnel * 0.18, 0.72, 0.94);
    return vec4<f32>(col, alpha);
}
"#;

pub const LINES_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>,
    params: vec4<f32>,
};

@group(0) @binding(0)
var<uniform> frame: FrameUniform;

struct VsIn {
    @location(0) pos: vec3<f32>,
    @location(1) color: vec4<f32>,
};

struct VsOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) color: vec4<f32>,
};

@vertex
fn vs_main(in: VsIn) -> VsOut {
    var out: VsOut;
    out.clip_pos = frame.view_proj * vec4<f32>(in.pos, 1.0);
    out.color = in.color;
    return out;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    return in.color;
}
"#;

pub const PARTICLE_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>,
    params: vec4<f32>,
};

@group(0) @binding(0)
var<uniform> frame: FrameUniform;

struct VsIn {
    @location(0) pos: vec3<f32>,
    @location(1) color: vec4<f32>,
    @location(2) uv: vec2<f32>,
};

struct VsOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) color: vec4<f32>,
    @location(1) uv: vec2<f32>,
};

@vertex
fn vs_main(in: VsIn) -> VsOut {
    var out: VsOut;
    out.clip_pos = frame.view_proj * vec4<f32>(in.pos, 1.0);
    out.color = in.color;
    out.uv = in.uv;
    return out;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let d = length(in.uv - vec2<f32>(0.5, 0.5)) * 2.0;
    let soft = clamp(1.0 - d * d, 0.0, 1.0);
    if soft <= 0.02 {
        discard;
    }
    return vec4<f32>(in.color.rgb, in.color.a * soft);
}
"#;
