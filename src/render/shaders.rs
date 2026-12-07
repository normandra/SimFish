pub const SKY_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>, // xyz = sun rel to cam, w = time
    params: vec4<f32>,      // x = aspect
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

    let gal = pow(1.0 - abs(dot(dir, normalize(vec3<f32>(0.24, 0.88, -0.40)))), 3.0);
    var col = vec3<f32>(0.012, 0.016, 0.032) + vec3<f32>(0.032, 0.044, 0.095) * gal;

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

    let sun_dir = normalize(frame.sun_rel_pos.xyz);
    let sdot = max(dot(dir, sun_dir), 0.0);
    col += vec3<f32>(1.0, 0.65, 0.24) * pow(sdot, 52.0) * 0.34;

    return vec4<f32>(col, 1.0);
}
"#;

pub const SHADOW_WGSL: &str = r#"
struct ShadowUniform {
    light_vp_rel: mat4x4<f32>,
    params: vec4<f32>,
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
    @location(2) albedo_ao: vec4<f32>,
    @location(3) thermal_meta: vec4<f32>,
};

@vertex
fn vs_main(in: VsIn) -> @builtin(position) vec4<f32> {
    let rp = (model.model_rel * vec4<f32>(in.pos, 1.0)).xyz;
    return shadow_u.light_vp_rel * vec4<f32>(rp, 1.0);
}
"#;

pub const PLANET_WGSL: &str = r#"
struct FrameUniform {
    view_proj: mat4x4<f32>,
    inv_view_proj: mat4x4<f32>,
    sun_rel_pos: vec4<f32>, // xyz = sun rel to cam, w = time
    params: vec4<f32>,
};

struct ModelUniform {
    model_rel: mat4x4<f32>,
    sun_to_body: vec4<f32>, // xyz = unit dir toward Helios
    atmo_tint: vec4<f32>,   // rgb = atmo color, w = strength
};

struct ShadowUniform {
    light_vp_rel: mat4x4<f32>,
    params: vec4<f32>, // x = enabled, y = shadow_texel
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
    @location(2) albedo_ao: vec4<f32>,
    @location(3) thermal_meta: vec4<f32>, // x=temp_norm, y=damage, z=shockwave_glow, w=elev_norm
};

struct VsOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) rel_pos: vec3<f32>,
    @location(1) world_nrm: vec3<f32>,
    @location(2) albedo_ao: vec4<f32>,
    @location(3) thermal_meta: vec4<f32>,
    @location(4) shadow_pos: vec4<f32>,
    @location(5) local_pos: vec3<f32>,
};

@vertex
fn vs_main(in: VsIn) -> VsOut {
    var out: VsOut;
    let rp = (model.model_rel * vec4<f32>(in.pos, 1.0)).xyz;
    out.clip_pos = frame.view_proj * vec4<f32>(rp, 1.0);
    out.rel_pos = rp;
    out.world_nrm = normalize((model.model_rel * vec4<f32>(in.normal, 0.0)).xyz);
    out.albedo_ao = in.albedo_ao;
    out.thermal_meta = in.thermal_meta;
    out.shadow_pos = shadow_u.light_vp_rel * vec4<f32>(rp + out.world_nrm * 0.14, 1.0);
    out.local_pos = in.pos;
    return out;
}

fn hash_pos(p: vec3<f32>) -> f32 {
    let q = fract(p * vec3<f32>(0.1031, 0.1030, 0.0973));
    let r = q + vec3<f32>(dot(q, q.yxz + vec3<f32>(33.33)));
    return fract((r.x + r.y) * r.z);
}

fn value_noise_3d(p: vec3<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (vec3<f32>(3.0) - 2.0 * f);

    let n000 = hash_pos(i + vec3<f32>(0.0, 0.0, 0.0));
    let n100 = hash_pos(i + vec3<f32>(1.0, 0.0, 0.0));
    let n010 = hash_pos(i + vec3<f32>(0.0, 1.0, 0.0));
    let n110 = hash_pos(i + vec3<f32>(1.0, 1.0, 0.0));
    let n001 = hash_pos(i + vec3<f32>(0.0, 0.0, 1.0));
    let n101 = hash_pos(i + vec3<f32>(1.0, 0.0, 1.0));
    let n011 = hash_pos(i + vec3<f32>(0.0, 1.0, 1.0));
    let n111 = hash_pos(i + vec3<f32>(1.0, 1.0, 1.0));

    let nx00 = mix(n000, n100, u.x);
    let nx10 = mix(n010, n110, u.x);
    let nx01 = mix(n001, n101, u.x);
    let nx11 = mix(n011, n111, u.x);
    let nxy0 = mix(nx00, nx10, u.y);
    let nxy1 = mix(nx01, nx11, u.y);
    return mix(nxy0, nxy1, u.z);
}

fn proc_rock_noise(p: vec3<f32>) -> f32 {
    let f1 = value_noise_3d(p * 0.42);
    let f2 = value_noise_3d(p * 1.15 + vec3<f32>(5.3, 1.7, 9.1));
    return f1 * 0.65 + f2 * 0.35;
}

fn proc_surface_height_detail(p: vec3<f32>) -> f32 {
    let a = value_noise_3d(p * 0.55);
    let b = value_noise_3d(p * 1.65 + vec3<f32>(11.3, 5.7, 2.9));
    let c = value_noise_3d(p * 4.20 - vec3<f32>(4.1, 9.2, 6.4));
    return a * 0.54 + b * 0.31 + c * 0.15;
}

fn blackbody_lava(t: f32) -> vec3<f32> {
    let k = clamp(t, 0.0, 1.4);
    let red = smoothstep(0.02, 0.35, k);
    let orange = smoothstep(0.28, 0.72, k);
    let white_hot = smoothstep(0.70, 1.25, k);
    return vec3<f32>(1.15, 0.18, 0.03) * red
         + vec3<f32>(0.65, 0.48, 0.05) * orange
         + vec3<f32>(0.85, 0.85, 0.72) * white_hot;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let base_n = normalize(in.world_nrm);
    let sun_dir = normalize(model.sun_to_body.xyz);

    // Distance-faded 3D procedural bump mapping so close-up terrain gains crisp rock & soil grain
    let cam_dist = length(in.rel_pos);
    let close_detail = smoothstep(260.0, 14.0, cam_dist);
    let eps = 0.16;
    let h0 = proc_surface_height_detail(in.local_pos);
    let hx = proc_surface_height_detail(in.local_pos + vec3<f32>(eps, 0.0, 0.0));
    let hy = proc_surface_height_detail(in.local_pos + vec3<f32>(0.0, eps, 0.0));
    let hz = proc_surface_height_detail(in.local_pos + vec3<f32>(0.0, 0.0, eps));
    let grad_local = vec3<f32>(hx - h0, hy - h0, hz - h0) / eps;
    let grad_world = (model.model_rel * vec4<f32>(grad_local, 0.0)).xyz;
    let tangent_grad = grad_world - base_n * dot(grad_world, base_n);
    let n = normalize(base_n - tangent_grad * (0.48 * close_detail));

    // Directional solar shadow PCF lookup (uniform control flow for WebGL2)
    let sh_ndc = in.shadow_pos.xyz / max(in.shadow_pos.w, 0.0001);
    let sh_uv = vec2<f32>(sh_ndc.x * 0.5 + 0.5, 0.5 - sh_ndc.y * 0.5);
    let sh_z = clamp(sh_ndc.z - 0.0024, 0.0, 1.0);
    let tx = max(shadow_u.params.y, 0.00097);
    let s0 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(-tx, -tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let s1 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(tx, -tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let s2 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(-tx, tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let s3 = textureSampleCompare(shadow_tex, shadow_samp, clamp(sh_uv + vec2<f32>(tx, tx), vec2<f32>(0.0), vec2<f32>(1.0)), sh_z);
    let raw_pcf = (s0 + s1 + s2 + s3) * 0.25;
    let in_sh_box = sh_uv.x > 0.01 && sh_uv.x < 0.99 && sh_uv.y > 0.01 && sh_uv.y < 0.99 && sh_ndc.z >= 0.0 && sh_ndc.z <= 1.0;
    let solar_vis = select(1.0, mix(0.34, 1.0, raw_pcf), shadow_u.params.x > 0.5 && in_sh_box);

    // Multi-frequency organic 3D rock/soil micro-detail + close-up strata contrast
    let detail = proc_rock_noise(in.local_pos * 0.72);
    let fine = proc_rock_noise(in.local_pos * 2.4 + vec3<f32>(7.1));
    let ridge_hi = proc_rock_noise(in.local_pos * 6.5 - vec3<f32>(3.4));
    var albedo = in.albedo_ao.rgb * (0.82 + detail * 0.16 + fine * 0.11 + ridge_hi * (0.04 + 0.10 * close_detail));

    // Cooled basalt crust cracks around molten craters
    let temp_n = in.thermal_meta.x;
    let damage = in.thermal_meta.y;
    let crack_pattern = abs(value_noise_3d(in.local_pos * 0.95 + vec3<f32>(detail * 2.4)) - 0.5) * 2.0;
    let crust_mask = smoothstep(0.14, 0.56, crack_pattern);
    if temp_n > 0.02 {
        // Dark cooled magma crust plates floating over glowing molten fissures
        albedo = mix(albedo, vec3<f32>(0.08, 0.07, 0.08), clamp(damage * 0.72 + temp_n * 0.42, 0.0, 0.92));
    }

    let ndl = dot(n, sun_dir);
    let wrap_diff = clamp((ndl + 0.12) / 1.12, 0.0, 1.0);
    let twilight = exp(-pow((ndl - 0.02) / 0.22, 2.0));

    let sky_fill = mix(
        vec3<f32>(0.04, 0.05, 0.10),
        model.atmo_tint.rgb * 0.40 + vec3<f32>(0.16, 0.18, 0.22),
        clamp(ndl * 0.5 + 0.5, 0.0, 1.0),
    );
    let direct_sun = (vec3<f32>(1.14, 1.06, 0.95) * wrap_diff + vec3<f32>(0.96, 0.44, 0.18) * twilight * 0.28) * solar_vis;

    let ao = in.albedo_ao.a;
    var lit = albedo * (sky_fill * 0.45 + direct_sun) * mix(0.56, 1.0, ao);

    // Blackbody thermal emission with dark magma crust plate contrast
    if temp_n > 0.015 {
        let fissure_glow = mix(1.18, 0.22, crust_mask * (1.0 - clamp((temp_n - 0.82) * 1.4, 0.0, 0.7)));
        let lava_col = blackbody_lava(temp_n * fissure_glow);
        let pulse = 0.92 + 0.08 * sin(frame.sun_rel_pos.w * 2.8 + detail * 6.0);
        lit += lava_col * pulse * 0.88;
    }

    // Expanding planetary shockwave plasma ring
    let sw = in.thermal_meta.z;
    if sw > 0.01 {
        lit += vec3<f32>(1.1, 0.66, 0.28) * sw * 0.95;
    }

    // Atmospheric Rayleigh/Mie limb scatter
    let view_dir = normalize(-in.rel_pos);
    let dist_fog = smoothstep(220.0, 1800.0, length(in.rel_pos)) * 0.07;
    let rim = pow(1.0 - max(dot(n, view_dir), 0.0), 3.1);
    lit = mix(
        lit,
        model.atmo_tint.rgb,
        (rim * model.atmo_tint.w * 0.42 + dist_fog) * clamp(ndl + 0.32, 0.06, 1.0),
    );

    // Soft highlight roll-off so molten cores retain rich orange-gold magma texture
    let mapped = lit / (lit * 0.55 + vec3<f32>(0.82));
    return vec4<f32>(clamp(mapped, vec3<f32>(0.0), vec3<f32>(1.0)), 1.0);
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
        let wv = sin(p.x * 14.0 + t * 2.2) * cos(p.z * 12.0 + t * 1.7) * 0.0022;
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
        let day_f = smoothstep(-0.32, 0.40, ndl);
        let forward_mie = pow(max(dot(view_dir, -sun_dir), 0.0), 6.0) * 0.32;
        let alpha = clamp((fresnel * 0.88 + forward_mie) * model.atmo_tint.a * (0.16 + 0.84 * day_f), 0.0, 0.68);
        let twilight = exp(-pow((ndl - 0.02) / 0.24, 2.0));
        let col = mix(model.atmo_tint.rgb, vec3<f32>(1.0, 0.56, 0.26), twilight * 0.52);
        return vec4<f32>(col, alpha);
    }

    let t = frame.sun_rel_pos.w;
    let p = normalize(in.local_pos);
    let rip = 0.5 + 0.5 * sin(p.x * 28.0 + t * 1.8) * cos(p.z * 26.0 - t * 1.4);
    let water_base = mix(model.atmo_tint.rgb * 0.60, model.atmo_tint.rgb * 1.15, rip * 0.50 + fresnel * 0.50);
    let day_light = clamp((ndl + 0.22) / 1.22, 0.10, 1.0);
    let half_v = normalize(sun_dir + view_dir);
    let spec = pow(max(dot(n, half_v), 0.0), 48.0) * smoothstep(-0.1, 0.2, ndl);
    let col = water_base * day_light + vec3<f32>(1.0, 0.94, 0.82) * spec * 0.95;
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
    let d = length(in.uv - vec2<f32>(0.5)) * 2.0;
    let alpha = smoothstep(1.0, 0.1, d) * in.color.a;
    return vec4<f32>(in.color.rgb, alpha);
}
"#;
