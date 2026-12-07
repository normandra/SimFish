pub mod mesh_gen;
pub mod particles;
pub mod shaders;

use std::collections::{HashMap, HashSet};
use std::sync::Arc;

use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3, Vec4};
use wgpu::util::DeviceExt;
use winit::window::Window;

use crate::camera::CameraController;
use crate::planet::cube_face_uv_to_dir;
use crate::planet::quadtree::{build_patch_mesh, select_visible_leaves, PatchKey, PlanetVertex};
use crate::render::mesh_gen::{
    append_impact_reticle, build_debris_batch_mesh, build_uv_sphere, LineVertex, SphereVertex,
};
use crate::render::particles::{ParticleSystem, ParticleVertex};
use crate::sim::solar_system::{BodyKind, SolarSystem, SurfaceHit};

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct ShadowUniform {
    light_vp_rel: [[f32; 4]; 4],
    params: [f32; 4],
}

pub fn extract_frustum_planes(vp: Mat4) -> [Vec4; 6] {
    let r0 = Vec4::new(vp.x_axis.x, vp.y_axis.x, vp.z_axis.x, vp.w_axis.x);
    let r1 = Vec4::new(vp.x_axis.y, vp.y_axis.y, vp.z_axis.y, vp.w_axis.y);
    let r2 = Vec4::new(vp.x_axis.z, vp.y_axis.z, vp.z_axis.z, vp.w_axis.z);
    let r3 = Vec4::new(vp.x_axis.w, vp.y_axis.w, vp.z_axis.w, vp.w_axis.w);
    let raw = [r3 + r0, r3 - r0, r3 + r1, r3 - r1, r2, r3 - r2];
    let mut out = [Vec4::ZERO; 6];
    for (i, p) in raw.iter().enumerate() {
        let len = p.truncate().length().max(1e-6);
        out[i] = *p / len;
    }
    out
}

#[inline]
pub fn sphere_in_frustum(planes: &[Vec4; 6], center: Vec3, radius: f32) -> bool {
    for p in planes {
        let dist = p.x * center.x + p.y * center.y + p.z * center.z + p.w;
        if dist < -radius {
            return false;
        }
    }
    true
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct FrameUniform {
    view_proj: [[f32; 4]; 4],
    inv_view_proj: [[f32; 4]; 4],
    sun_rel_pos: [f32; 4],
    params: [f32; 4],
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct ModelUniform {
    model_rel: [[f32; 4]; 4],
    sun_to_body: [f32; 4],
    atmo_tint: [f32; 4],
}

struct PatchGpu {
    vbuf: wgpu::Buffer,
    ibuf: wgpu::Buffer,
    index_count: u32,
    local_center: Vec3,
    bounding_radius: f32,
    revision: u64,
}

pub struct GpuRenderer {
    pub surface: Option<wgpu::Surface<'static>>,
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub config: wgpu::SurfaceConfiguration,
    pub size: [u32; 2],

    depth_view: wgpu::TextureView,
    frame_buf: wgpu::Buffer,
    frame_bg: wgpu::BindGroup,

    model_stride: usize,
    model_buf: wgpu::Buffer,
    model_bg: wgpu::BindGroup,

    shadow_view: wgpu::TextureView,
    shadow_buf: wgpu::Buffer,
    shadow_pass_bg: wgpu::BindGroup,
    shadow_sample_bg: wgpu::BindGroup,

    sky_pipeline: wgpu::RenderPipeline,
    shadow_pipeline: wgpu::RenderPipeline,
    planet_pipeline: wgpu::RenderPipeline,
    sun_pipeline: wgpu::RenderPipeline,
    water_pipeline: wgpu::RenderPipeline,
    atmo_pipeline: wgpu::RenderPipeline,
    lines_pipeline: wgpu::RenderPipeline,
    particle_pipeline: wgpu::RenderPipeline,

    sphere_vbuf: wgpu::Buffer,
    sphere_ibuf: wgpu::Buffer,
    sphere_index_count: u32,

    lines_vbuf: wgpu::Buffer,
    lines_capacity: usize,

    debris_vbuf: wgpu::Buffer,
    debris_vcap: usize,
    debris_ibuf: wgpu::Buffer,
    debris_icap: usize,

    particle_vbuf: wgpu::Buffer,
    particle_ibuf: wgpu::Buffer,
    particle_max_verts: usize,
    pub particles: ParticleSystem,

    planet_patches: HashMap<(usize, PatchKey), PatchGpu>,
    active_leaves: HashMap<usize, Vec<PatchKey>>,
    pub egui_renderer: egui_wgpu::Renderer,
    pub last_rendered_patches: usize,
    pub last_culled_patches: usize,
    pub last_rendered_triangles: u64,
}

impl GpuRenderer {
    pub async fn new_with_window(window: Arc<Window>, width: u32, height: u32) -> Self {
        #[cfg(target_arch = "wasm32")]
        let backends = wgpu::Backends::GL;
        #[cfg(not(target_arch = "wasm32"))]
        let backends = wgpu::Backends::all();

        let instance = wgpu::Instance::new(&wgpu::InstanceDescriptor {
            backends,
            ..Default::default()
        });
        let surface = instance
            .create_surface(window.clone())
            .expect("Failed to create wgpu surface");
        let adapter = instance
            .request_adapter(&wgpu::RequestAdapterOptions {
                power_preference: wgpu::PowerPreference::HighPerformance,
                compatible_surface: Some(&surface),
                force_fallback_adapter: false,
            })
            .await
            .expect("No suitable GPU adapter found");

        let caps = surface.get_capabilities(&adapter);
        let format = caps
            .formats
            .iter()
            .copied()
            .find(|f| f.is_srgb())
            .unwrap_or(caps.formats[0]);

        let limits = wgpu::Limits::downlevel_webgl2_defaults().using_resolution(adapter.limits());
        let (device, queue) = adapter
            .request_device(
                &wgpu::DeviceDescriptor {
                    label: Some("SimFish Device"),
                    required_features: wgpu::Features::empty(),
                    required_limits: limits,
                    memory_hints: Default::default(),
                },
                None,
            )
            .await
            .expect("Failed to request wgpu device");

        let max_dim = device.limits().max_texture_dimension_2d.max(1);
        let w = width.clamp(1, max_dim);
        let h = height.clamp(1, max_dim);
        let config = wgpu::SurfaceConfiguration {
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            format,
            width: w,
            height: h,
            present_mode: wgpu::PresentMode::AutoVsync,
            alpha_mode: caps.alpha_modes[0],
            view_formats: vec![],
            desired_maximum_frame_latency: 2,
        };
        surface.configure(&device, &config);

        Self::init_internal(Some(surface), device, queue, config)
    }

    #[cfg(not(target_arch = "wasm32"))]
    pub async fn new_headless(width: u32, height: u32) -> Self {
        let instance = wgpu::Instance::new(&wgpu::InstanceDescriptor {
            backends: wgpu::Backends::all(),
            ..Default::default()
        });
        let adapter = instance
            .request_adapter(&wgpu::RequestAdapterOptions {
                power_preference: wgpu::PowerPreference::HighPerformance,
                compatible_surface: None,
                force_fallback_adapter: false,
            })
            .await
            .expect("No GPU adapter found for headless capture");
        let limits = wgpu::Limits::downlevel_webgl2_defaults().using_resolution(adapter.limits());
        let (device, queue) = adapter
            .request_device(
                &wgpu::DeviceDescriptor {
                    label: Some("SimFish Headless"),
                    required_features: wgpu::Features::empty(),
                    required_limits: limits,
                    memory_hints: Default::default(),
                },
                None,
            )
            .await
            .expect("Failed to request headless device");
        let config = wgpu::SurfaceConfiguration {
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            format: wgpu::TextureFormat::Rgba8UnormSrgb,
            width: width.max(1),
            height: height.max(1),
            present_mode: wgpu::PresentMode::Fifo,
            alpha_mode: wgpu::CompositeAlphaMode::Opaque,
            view_formats: vec![],
            desired_maximum_frame_latency: 2,
        };
        Self::init_internal(None, device, queue, config)
    }

    fn init_internal(
        surface: Option<wgpu::Surface<'static>>,
        device: wgpu::Device,
        queue: wgpu::Queue,
        config: wgpu::SurfaceConfiguration,
    ) -> Self {
        let depth_view = Self::create_depth_view(&device, config.width, config.height);

        let frame_bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("Frame BGL"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                ty: wgpu::BindingType::Buffer {
                    ty: wgpu::BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                },
                count: None,
            }],
        });

        let model_bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("Model BGL"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                ty: wgpu::BindingType::Buffer {
                    ty: wgpu::BufferBindingType::Uniform,
                    has_dynamic_offset: true,
                    min_binding_size: std::num::NonZeroU64::new(
                        std::mem::size_of::<ModelUniform>() as u64,
                    ),
                },
                count: None,
            }],
        });

        let init_frame = FrameUniform {
            view_proj: Mat4::IDENTITY.to_cols_array_2d(),
            inv_view_proj: Mat4::IDENTITY.to_cols_array_2d(),
            sun_rel_pos: [0.0; 4],
            params: [1.0, 0.0, 0.0, 0.0],
        };
        let frame_buf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("Frame Uniform"),
            contents: bytemuck::bytes_of(&init_frame),
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
        });
        let frame_bg = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("Frame BG"),
            layout: &frame_bgl,
            entries: &[wgpu::BindGroupEntry {
                binding: 0,
                resource: frame_buf.as_entire_binding(),
            }],
        });

        let align = device.limits().min_uniform_buffer_offset_alignment.max(256) as usize;
        let model_stride = ((std::mem::size_of::<ModelUniform>() + align - 1) / align) * align;
        let max_models = 512;
        let model_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Dynamic Model Uniforms"),
            size: (model_stride * max_models) as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let model_bg = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("Model BG"),
            layout: &model_bgl,
            entries: &[wgpu::BindGroupEntry {
                binding: 0,
                resource: wgpu::BindingResource::Buffer(wgpu::BufferBinding {
                    buffer: &model_buf,
                    offset: 0,
                    size: std::num::NonZeroU64::new(std::mem::size_of::<ModelUniform>() as u64),
                }),
            }],
        });

        let layout_frame_only = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("FrameOnly Layout"),
            bind_group_layouts: &[&frame_bgl],
            push_constant_ranges: &[],
        });
        let layout_frame_model = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("FrameModel Layout"),
            bind_group_layouts: &[&frame_bgl, &model_bgl],
            push_constant_ranges: &[],
        });

        // Directional Solar Shadow resources
        const SHADOW_RES: u32 = 1024;
        let shadow_tex = device.create_texture(&wgpu::TextureDescriptor {
            label: Some("Solar Shadow Map"),
            size: wgpu::Extent3d {
                width: SHADOW_RES,
                height: SHADOW_RES,
                depth_or_array_layers: 1,
            },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::Depth32Float,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
        });
        let shadow_view = shadow_tex.create_view(&Default::default());
        let shadow_samp = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("Shadow Compare Sampler"),
            address_mode_u: wgpu::AddressMode::ClampToEdge,
            address_mode_v: wgpu::AddressMode::ClampToEdge,
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            compare: Some(wgpu::CompareFunction::LessEqual),
            ..Default::default()
        });
        let init_shadow = ShadowUniform {
            light_vp_rel: Mat4::IDENTITY.to_cols_array_2d(),
            params: [0.0, 1.0 / (SHADOW_RES as f32), 0.0, 0.0],
        };
        let shadow_buf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("Shadow Uniform"),
            contents: bytemuck::bytes_of(&init_shadow),
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
        });
        let shadow_pass_bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("ShadowPass BGL"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX,
                ty: wgpu::BindingType::Buffer {
                    ty: wgpu::BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                },
                count: None,
            }],
        });
        let shadow_pass_bg = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("ShadowPass BG"),
            layout: &shadow_pass_bgl,
            entries: &[wgpu::BindGroupEntry {
                binding: 0,
                resource: shadow_buf.as_entire_binding(),
            }],
        });
        let shadow_sample_bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("ShadowSample BGL"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Depth,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Comparison),
                    count: None,
                },
            ],
        });
        let shadow_sample_bg = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("ShadowSample BG"),
            layout: &shadow_sample_bgl,
            entries: &[
                wgpu::BindGroupEntry {
                    binding: 0,
                    resource: shadow_buf.as_entire_binding(),
                },
                wgpu::BindGroupEntry {
                    binding: 1,
                    resource: wgpu::BindingResource::TextureView(&shadow_view),
                },
                wgpu::BindGroupEntry {
                    binding: 2,
                    resource: wgpu::BindingResource::Sampler(&shadow_samp),
                },
            ],
        });
        let layout_shadow_pass = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("ShadowPass Layout"),
            bind_group_layouts: &[&shadow_pass_bgl, &model_bgl],
            push_constant_ranges: &[],
        });
        let layout_planet_shadow = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("PlanetShadow Layout"),
            bind_group_layouts: &[&frame_bgl, &model_bgl, &shadow_sample_bgl],
            push_constant_ranges: &[],
        });

        let format = config.format;

        // 1. Sky pipeline
        let sky_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("Sky WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::SKY_WGSL.into()),
        });
        let sky_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Sky Pipeline"),
            layout: Some(&layout_frame_only),
            vertex: wgpu::VertexState {
                module: &sky_sm,
                entry_point: Some("vs_main"),
                buffers: &[],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &sky_sm,
                entry_point: Some("fs_main"),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::REPLACE),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: false,
                depth_compare: wgpu::CompareFunction::Always,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        // 2. Smooth Cube-Sphere Planet + Debris pipeline
        let planet_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("Planet WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::PLANET_WGSL.into()),
        });
        let planet_vbl = wgpu::VertexBufferLayout {
            array_stride: std::mem::size_of::<PlanetVertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &[
                wgpu::VertexAttribute {
                    offset: 0,
                    shader_location: 0,
                    format: wgpu::VertexFormat::Float32x3,
                },
                wgpu::VertexAttribute {
                    offset: 12,
                    shader_location: 1,
                    format: wgpu::VertexFormat::Float32x3,
                },
                wgpu::VertexAttribute {
                    offset: 24,
                    shader_location: 2,
                    format: wgpu::VertexFormat::Float32x4,
                },
                wgpu::VertexAttribute {
                    offset: 40,
                    shader_location: 3,
                    format: wgpu::VertexFormat::Float32x4,
                },
            ],
        };
        let shadow_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("Shadow WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::SHADOW_WGSL.into()),
        });
        let shadow_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Shadow Pipeline"),
            layout: Some(&layout_shadow_pass),
            vertex: wgpu::VertexState {
                module: &shadow_sm,
                entry_point: Some("vs_main"),
                buffers: &[planet_vbl.clone()],
                compilation_options: Default::default(),
            },
            fragment: None,
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleList,
                front_face: wgpu::FrontFace::Ccw,
                cull_mode: Some(wgpu::Face::Back),
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: true,
                depth_compare: wgpu::CompareFunction::LessEqual,
                stencil: Default::default(),
                bias: wgpu::DepthBiasState {
                    constant: 2,
                    slope_scale: 1.5,
                    clamp: 0.0,
                },
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });
        let planet_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Planet Pipeline"),
            layout: Some(&layout_planet_shadow),
            vertex: wgpu::VertexState {
                module: &planet_sm,
                entry_point: Some("vs_main"),
                buffers: &[planet_vbl],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &planet_sm,
                entry_point: Some("fs_main"),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::REPLACE),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleList,
                front_face: wgpu::FrontFace::Ccw,
                cull_mode: Some(wgpu::Face::Back),
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: true,
                depth_compare: wgpu::CompareFunction::Less,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        // 3. Sun + Water + Atmo sphere pipelines
        let sphere_vbl = wgpu::VertexBufferLayout {
            array_stride: std::mem::size_of::<SphereVertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &[
                wgpu::VertexAttribute {
                    offset: 0,
                    shader_location: 0,
                    format: wgpu::VertexFormat::Float32x3,
                },
                wgpu::VertexAttribute {
                    offset: 12,
                    shader_location: 1,
                    format: wgpu::VertexFormat::Float32x3,
                },
            ],
        };
        let sun_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("Sun WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::SUN_SPHERE_WGSL.into()),
        });
        let sun_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Sun Pipeline"),
            layout: Some(&layout_frame_model),
            vertex: wgpu::VertexState {
                module: &sun_sm,
                entry_point: Some("vs_main"),
                buffers: &[sphere_vbl.clone()],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &sun_sm,
                entry_point: Some("fs_main"),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::REPLACE),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                front_face: wgpu::FrontFace::Ccw,
                cull_mode: Some(wgpu::Face::Back),
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: true,
                depth_compare: wgpu::CompareFunction::Less,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        let water_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("WaterAtmo WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::WATER_ATMO_WGSL.into()),
        });
        let water_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Water Pipeline"),
            layout: Some(&layout_frame_model),
            vertex: wgpu::VertexState {
                module: &water_sm,
                entry_point: Some("vs_main"),
                buffers: &[sphere_vbl.clone()],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &water_sm,
                entry_point: Some("fs_main"),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                front_face: wgpu::FrontFace::Ccw,
                cull_mode: Some(wgpu::Face::Back),
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: true,
                depth_compare: wgpu::CompareFunction::Less,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        let atmo_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Atmo Pipeline"),
            layout: Some(&layout_frame_model),
            vertex: wgpu::VertexState {
                module: &water_sm,
                entry_point: Some("vs_main"),
                buffers: &[sphere_vbl],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &water_sm,
                entry_point: Some("fs_main"),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                front_face: wgpu::FrontFace::Ccw,
                cull_mode: Some(wgpu::Face::Back),
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: false,
                depth_compare: wgpu::CompareFunction::Less,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        // 4. Lines pipeline (orbit tracks + targeting reticle)
        let lines_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("Lines WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::LINES_WGSL.into()),
        });
        let lines_vbl = wgpu::VertexBufferLayout {
            array_stride: std::mem::size_of::<LineVertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &[
                wgpu::VertexAttribute {
                    offset: 0,
                    shader_location: 0,
                    format: wgpu::VertexFormat::Float32x3,
                },
                wgpu::VertexAttribute {
                    offset: 12,
                    shader_location: 1,
                    format: wgpu::VertexFormat::Float32x4,
                },
            ],
        };
        let lines_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Lines Pipeline"),
            layout: Some(&layout_frame_only),
            vertex: wgpu::VertexState {
                module: &lines_sm,
                entry_point: Some("vs_main"),
                buffers: &[lines_vbl],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &lines_sm,
                entry_point: Some("fs_main"),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::LineList,
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: false,
                depth_compare: wgpu::CompareFunction::LessEqual,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        // 5. Particle VFX pipeline
        let part_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("Particle WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::PARTICLE_WGSL.into()),
        });
        let part_vbl = wgpu::VertexBufferLayout {
            array_stride: std::mem::size_of::<ParticleVertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &[
                wgpu::VertexAttribute {
                    offset: 0,
                    shader_location: 0,
                    format: wgpu::VertexFormat::Float32x3,
                },
                wgpu::VertexAttribute {
                    offset: 12,
                    shader_location: 1,
                    format: wgpu::VertexFormat::Float32x4,
                },
                wgpu::VertexAttribute {
                    offset: 28,
                    shader_location: 2,
                    format: wgpu::VertexFormat::Float32x2,
                },
            ],
        };
        let particle_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Particle Pipeline"),
            layout: Some(&layout_frame_only),
            vertex: wgpu::VertexState {
                module: &part_sm,
                entry_point: Some("vs_main"),
                buffers: &[part_vbl],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &part_sm,
                entry_point: Some("fs_main"),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
                compilation_options: Default::default(),
            }),
            primitive: wgpu::PrimitiveState {
                topology: wgpu::PrimitiveTopology::TriangleList,
                ..Default::default()
            },
            depth_stencil: Some(wgpu::DepthStencilState {
                format: wgpu::TextureFormat::Depth32Float,
                depth_write_enabled: false,
                depth_compare: wgpu::CompareFunction::LessEqual,
                stencil: Default::default(),
                bias: Default::default(),
            }),
            multisample: Default::default(),
            multiview: None,
            cache: None,
        });

        let (sv, si) = build_uv_sphere(48, 72);
        let sphere_vbuf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("Sphere VBuf"),
            contents: bytemuck::cast_slice(&sv),
            usage: wgpu::BufferUsages::VERTEX,
        });
        let sphere_ibuf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("Sphere IBuf"),
            contents: bytemuck::cast_slice(&si),
            usage: wgpu::BufferUsages::INDEX,
        });

        let lines_capacity = 8192;
        let lines_vbuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Lines VBuf"),
            size: (lines_capacity * std::mem::size_of::<LineVertex>()) as u64,
            usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let debris_vcap = 16_384;
        let debris_icap = 16_384;
        let debris_vbuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Debris VBuf"),
            size: (debris_vcap * std::mem::size_of::<PlanetVertex>()) as u64,
            usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let debris_ibuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Debris IBuf"),
            size: (debris_icap * std::mem::size_of::<u32>()) as u64,
            usage: wgpu::BufferUsages::INDEX | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let particle_max_verts = 4096;
        let particle_vbuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Particle VBuf"),
            size: (particle_max_verts * std::mem::size_of::<ParticleVertex>()) as u64,
            usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let particle_ibuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Particle IBuf"),
            size: ((particle_max_verts / 4 * 6) * std::mem::size_of::<u32>()) as u64,
            usage: wgpu::BufferUsages::INDEX | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let egui_renderer = egui_wgpu::Renderer::new(&device, format, None, 1, false);

        Self {
            surface,
            device,
            queue,
            size: [config.width, config.height],
            config,
            depth_view,
            frame_buf,
            frame_bg,
            model_stride,
            model_buf,
            model_bg,
            shadow_view,
            shadow_buf,
            shadow_pass_bg,
            shadow_sample_bg,
            sky_pipeline,
            shadow_pipeline,
            planet_pipeline,
            sun_pipeline,
            water_pipeline,
            atmo_pipeline,
            lines_pipeline,
            particle_pipeline,
            sphere_vbuf,
            sphere_ibuf,
            sphere_index_count: si.len() as u32,
            lines_vbuf,
            lines_capacity,
            debris_vbuf,
            debris_vcap,
            debris_ibuf,
            debris_icap,
            particle_vbuf,
            particle_ibuf,
            particle_max_verts,
            particles: ParticleSystem::new(1024),
            planet_patches: HashMap::new(),
            active_leaves: HashMap::new(),
            egui_renderer,
            last_rendered_patches: 0,
            last_culled_patches: 0,
            last_rendered_triangles: 0,
        }
    }

    fn create_depth_view(device: &wgpu::Device, width: u32, height: u32) -> wgpu::TextureView {
        let tex = device.create_texture(&wgpu::TextureDescriptor {
            label: Some("Depth32"),
            size: wgpu::Extent3d {
                width: width.max(1),
                height: height.max(1),
                depth_or_array_layers: 1,
            },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::Depth32Float,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            view_formats: &[],
        });
        tex.create_view(&Default::default())
    }

    pub fn resize(&mut self, width: u32, height: u32) {
        let max_dim = self.device.limits().max_texture_dimension_2d.max(1);
        let w = width.clamp(1, max_dim);
        let h = height.clamp(1, max_dim);
        if self.size == [w, h] {
            return;
        }
        self.size = [w, h];
        self.config.width = w;
        self.config.height = h;
        if let Some(surface) = &self.surface {
            surface.configure(&self.device, &self.config);
        }
        self.depth_view = Self::create_depth_view(&self.device, w, h);
    }

    pub fn clear_planet_meshes(&mut self) {
        self.planet_patches.clear();
        self.active_leaves.clear();
    }

    fn sync_planet_patches(
        &mut self,
        system: &SolarSystem,
        camera: &CameraController,
        patch_budget: usize,
    ) {
        let mut budget_left = patch_budget;
        let mut keep_keys: HashSet<(usize, PatchKey)> = HashSet::new();
        let mut build_queue: Vec<(f32, usize, PatchKey)> = Vec::new();
        let mut body_desired_leaves: Vec<(usize, Vec<PatchKey>)> = Vec::new();
        self.active_leaves.clear();

        for body in &system.bodies {
            if !body.alive {
                continue;
            }
            let Some(pl) = &body.planet else {
                continue;
            };
            let cam_local = (body.rot.inverse() * (camera.pos - body.pos)).as_vec3();
            let leaves = select_visible_leaves(pl, cam_local, pl.max_quadtree_depth);

            for face in 0..6u8 {
                keep_keys.insert((
                    body.id,
                    PatchKey {
                        face,
                        level: 0,
                        x: 0,
                        y: 0,
                    },
                ));
            }

            for &key in &leaves {
                let map_key = (body.id, key);
                let needs_build = match self.planet_patches.get(&map_key) {
                    Some(pg) => pg.revision != pl.terrain_revision,
                    None => true,
                };
                if needs_build {
                    let (u0, u1, v0, v1) = key.uv_bounds();
                    let dir_c = cube_face_uv_to_dir(key.face as usize, 0.5 * (u0 + u1), 0.5 * (v0 + v1));
                    let d2 = pl.local_point_on_surface(dir_c).distance_squared(cam_local);
                    // Always prioritize level 0 roots, then closest patches to camera
                    let priority = if key.level == 0 { -1.0 } else { d2 };
                    build_queue.push((priority, body.id, key));
                }
            }
            body_desired_leaves.push((body.id, leaves));
        }

        build_queue.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));

        for (priority, body_id, key) in build_queue {
            if budget_left == 0 && priority >= 0.0 {
                break;
            }
            let Some(pl) = system
                .bodies
                .iter()
                .find(|b| b.id == body_id && b.alive)
                .and_then(|b| b.planet.as_ref())
            else {
                continue;
            };
            if budget_left > 0 {
                budget_left -= 1;
            }
            let (verts, idx) = build_patch_mesh(pl, key);
            if !idx.is_empty() {
                let (u0, u1, v0, v1) = key.uv_bounds();
                let dir_c = cube_face_uv_to_dir(key.face as usize, 0.5 * (u0 + u1), 0.5 * (v0 + v1));
                let local_center = pl.local_point_on_surface(dir_c);
                let span = pl.base_radius_m * (u1 - u0);
                let bounding_radius = span * 1.18 + pl.base_radius_m * 0.14;
                let vbuf = self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                    label: Some("PlanetPatch VBuf"),
                    contents: bytemuck::cast_slice(&verts),
                    usage: wgpu::BufferUsages::VERTEX,
                });
                let ibuf = self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                    label: Some("PlanetPatch IBuf"),
                    contents: bytemuck::cast_slice(&idx),
                    usage: wgpu::BufferUsages::INDEX,
                });
                self.planet_patches.insert(
                    (body_id, key),
                    PatchGpu {
                        vbuf,
                        ibuf,
                        index_count: idx.len() as u32,
                        local_center,
                        bounding_radius,
                        revision: pl.terrain_revision,
                    },
                );
            }
        }

        // Resolve each desired leaf to itself or its nearest cached ancestor so zooming in
        // NEVER drops coverage / exposes sky holes while deeper patches finish building.
        for (body_id, leaves) in body_desired_leaves {
            let mut render_set: HashSet<PatchKey> = HashSet::with_capacity(leaves.len());
            let mut render_list = Vec::with_capacity(leaves.len());
            for leaf in leaves {
                let mut cur = Some(leaf);
                while let Some(k) = cur {
                    if self.planet_patches.contains_key(&(body_id, k)) {
                        keep_keys.insert((body_id, k));
                        if render_set.insert(k) {
                            render_list.push(k);
                        }
                        break;
                    }
                    cur = k.parent();
                }
            }
            self.active_leaves.insert(body_id, render_list);
        }

        self.planet_patches.retain(|k, _| keep_keys.contains(k));
    }

    fn encode_scene_and_ui(
        &mut self,
        target_view: &wgpu::TextureView,
        system: &mut SolarSystem,
        camera: &CameraController,
        hovered_hit: Option<&SurfaceHit>,
        reticle_radius_m: f32,
        patch_budget: usize,
        egui_ctx: Option<&egui::Context>,
        egui_shapes: Option<(Vec<egui::epaint::ClippedPrimitive>, egui::TexturesDelta)>,
    ) -> Result<(), String> {
        self.sync_planet_patches(system, camera, patch_budget);

        let w = self.config.width.max(1) as f32;
        let h = self.config.height.max(1) as f32;
        let aspect = w / h;

        let cam_fwd = (-(camera.orient * glam::DVec3::Z)).as_vec3();
        let cam_up = (camera.orient * glam::DVec3::Y).as_vec3();
        let view = Mat4::look_to_rh(Vec3::ZERO, cam_fwd, cam_up);
        let proj = Mat4::perspective_rh(camera.fov_rad, aspect, 0.25, 16000.0);
        let view_proj = proj * view;
        let inv_view_proj = view_proj.inverse();

        let sun_world = system.bodies.first().map_or(glam::DVec3::ZERO, |b| b.pos);
        let sun_rel = (sun_world - camera.pos).as_vec3();
        let frame_u = FrameUniform {
            view_proj: view_proj.to_cols_array_2d(),
            inv_view_proj: inv_view_proj.to_cols_array_2d(),
            sun_rel_pos: [sun_rel.x, sun_rel.y, sun_rel.z, system.sim_time as f32],
            params: [aspect, 0.0, 0.0, 0.0],
        };
        self.queue
            .write_buffer(&self.frame_buf, 0, bytemuck::bytes_of(&frame_u));

        let mut model_bytes: Vec<u8> = Vec::with_capacity(self.model_stride * 32);
        let push_model = |bytes: &mut Vec<u8>, m: &ModelUniform, stride: usize| -> u32 {
            let off = bytes.len() as u32;
            bytes.resize(bytes.len() + stride, 0);
            let raw = bytemuck::bytes_of(m);
            bytes[off as usize..off as usize + raw.len()].copy_from_slice(raw);
            off
        };

        let mut sun_draw: Option<u32> = None;
        let mut body_planet_draws: Vec<(usize, u32, Vec3, glam::Quat)> = Vec::new();
        let mut water_draws: Vec<u32> = Vec::new();
        let mut atmo_draws: Vec<u32> = Vec::new();

        for body in &system.bodies {
            if !body.alive {
                continue;
            }
            let rel = (body.pos - camera.pos).as_vec3();
            let sun_dir = (sun_world - body.pos).normalize_or_zero().as_vec3();

            if body.kind == BodyKind::Star {
                let m = ModelUniform {
                    model_rel: (Mat4::from_translation(rel)
                        * Mat4::from_scale(Vec3::splat(body.base_radius_m)))
                    .to_cols_array_2d(),
                    sun_to_body: [0.0, 1.0, 0.0, 0.0],
                    atmo_tint: body.atmosphere_color,
                };
                sun_draw = Some(push_model(&mut model_bytes, &m, self.model_stride));

                let corona_m = ModelUniform {
                    model_rel: (Mat4::from_translation(rel)
                        * Mat4::from_scale(Vec3::splat(body.base_radius_m * 1.18)))
                    .to_cols_array_2d(),
                    sun_to_body: [0.0, 1.0, 0.0, 1.0],
                    atmo_tint: [1.0, 0.62, 0.20, 0.56],
                };
                atmo_draws.push(push_model(&mut model_bytes, &corona_m, self.model_stride));
                continue;
            }

            let body_q = body.rot.as_quat();
            let m = ModelUniform {
                model_rel: (Mat4::from_translation(rel) * Mat4::from_quat(body_q))
                    .to_cols_array_2d(),
                sun_to_body: [sun_dir.x, sun_dir.y, sun_dir.z, 0.0],
                atmo_tint: body.atmosphere_color,
            };
            body_planet_draws.push((
                body.id,
                push_model(&mut model_bytes, &m, self.model_stride),
                rel,
                body_q,
            ));

            if let Some(pl) = &body.planet {
                if let (Some(wl), true) = (pl.water_level_m, pl.ocean_mass_frac > 0.03) {
                    let eff_wl = wl - (1.0 - pl.ocean_mass_frac) * (body.base_radius_m * 0.055);
                    let w_col = if pl.archetype == crate::planet::PlanetArchetype::Glacial {
                        [0.32, 0.64, 0.88, 0.72 * pl.ocean_mass_frac]
                    } else {
                        [0.12, 0.50, 0.76, 0.82 * pl.ocean_mass_frac]
                    };
                    let wm = ModelUniform {
                        model_rel: (Mat4::from_translation(rel)
                            * Mat4::from_quat(body_q)
                            * Mat4::from_scale(Vec3::splat(eff_wl)))
                        .to_cols_array_2d(),
                        sun_to_body: [sun_dir.x, sun_dir.y, sun_dir.z, 0.0],
                        atmo_tint: w_col,
                    };
                    water_draws.push(push_model(&mut model_bytes, &wm, self.model_stride));
                }

                if body.atmosphere_color[3] > 0.02 {
                    let atmo_r = (body.base_radius_m * 1.13).max(pl.peak_radius_m + 3.8);
                    let am = ModelUniform {
                        model_rel: (Mat4::from_translation(rel) * Mat4::from_scale(Vec3::splat(atmo_r)))
                            .to_cols_array_2d(),
                        sun_to_body: [sun_dir.x, sun_dir.y, sun_dir.z, 1.0],
                        atmo_tint: body.atmosphere_color,
                    };
                    atmo_draws.push(push_model(&mut model_bytes, &am, self.model_stride));
                }
            }
        }

        // Model uniform for camera-relative debris batch (`identity` model_rel)
        let debris_sun_dir = (sun_world - camera.pos).normalize_or_zero().as_vec3();
        let debris_mod_off = push_model(
            &mut model_bytes,
            &ModelUniform {
                model_rel: Mat4::IDENTITY.to_cols_array_2d(),
                sun_to_body: [debris_sun_dir.x, debris_sun_dir.y, debris_sun_dir.z, 0.0],
                atmo_tint: [1.0, 0.52, 0.20, 0.25],
            },
            self.model_stride,
        );

        if !model_bytes.is_empty() {
            self.queue.write_buffer(&self.model_buf, 0, &model_bytes);
        }

        // Batch SPH debris + asteroid impactor fragments
        let (deb_verts, deb_idx) = build_debris_batch_mesh(&system.debris, camera.pos);
        if deb_verts.len() > self.debris_vcap {
            self.debris_vcap = (deb_verts.len() * 2).max(16_384);
            self.debris_vbuf = self.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("Debris VBuf"),
                size: (self.debris_vcap * std::mem::size_of::<PlanetVertex>()) as u64,
                usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            });
        }
        if deb_idx.len() > self.debris_icap {
            self.debris_icap = (deb_idx.len() * 2).max(16_384);
            self.debris_ibuf = self.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("Debris IBuf"),
                size: (self.debris_icap * std::mem::size_of::<u32>()) as u64,
                usage: wgpu::BufferUsages::INDEX | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            });
        }
        if !deb_verts.is_empty() && !deb_idx.is_empty() {
            self.queue
                .write_buffer(&self.debris_vbuf, 0, bytemuck::cast_slice(&deb_verts));
            self.queue
                .write_buffer(&self.debris_ibuf, 0, bytemuck::cast_slice(&deb_idx));
        }

        // Build LineList for orbital trails + reference orbits + impact aim reticle
        let mut line_verts: Vec<LineVertex> = Vec::with_capacity(2048);
        for body in &system.bodies {
            if !body.alive || body.kind == BodyKind::Star {
                continue;
            }
            let orb_col = [
                body.atmosphere_color[0],
                body.atmosphere_color[1],
                body.atmosphere_color[2],
                if body.kind == BodyKind::Moon { 0.30 } else { 0.38 },
            ];
            let pts: Vec<Vec3> = body
                .trail
                .iter()
                .map(|p| (*p - camera.pos).as_vec3())
                .collect();
            for win in pts.windows(2) {
                line_verts.push(LineVertex {
                    pos: win[0].to_array(),
                    color: orb_col,
                });
                line_verts.push(LineVertex {
                    pos: win[1].to_array(),
                    color: orb_col,
                });
            }
            if body.kind == BodyKind::Planet {
                let r = body.pos.length() as f32;
                let segs = 64;
                for s in 0..segs {
                    let a0 = (s as f32 / segs as f32) * std::f32::consts::TAU;
                    let a1 = ((s + 1) as f32 / segs as f32) * std::f32::consts::TAU;
                    let p0 = glam::DVec3::new((a0.cos() * r) as f64, body.pos.y, (a0.sin() * r) as f64)
                        - camera.pos;
                    let p1 = glam::DVec3::new((a1.cos() * r) as f64, body.pos.y, (a1.sin() * r) as f64)
                        - camera.pos;
                    line_verts.push(LineVertex {
                        pos: p0.as_vec3().to_array(),
                        color: [orb_col[0], orb_col[1], orb_col[2], 0.14],
                    });
                    line_verts.push(LineVertex {
                        pos: p1.as_vec3().to_array(),
                        color: [orb_col[0], orb_col[1], orb_col[2], 0.14],
                    });
                }
            }
        }

        if let (Some(hit), true) = (hovered_hit, reticle_radius_m > 0.1) {
            let rel = (hit.world_pos - camera.pos).as_vec3();
            append_impact_reticle(
                &mut line_verts,
                rel,
                hit.world_normal.as_vec3(),
                reticle_radius_m,
                [1.0, 0.45, 0.18, 0.96],
            );
        }

        let line_count = line_verts.len().min(self.lines_capacity);
        if line_count > 0 {
            self.queue.write_buffer(
                &self.lines_vbuf,
                0,
                bytemuck::cast_slice(&line_verts[..line_count]),
            );
        }

        // Update Particle VFX billboards
        self.particles.step(system, 0.016);
        let cam_right = (camera.orient * glam::DVec3::X).as_vec3();
        let (p_verts, p_idx) = self
            .particles
            .build_billboard_vertices(camera.pos, cam_right, cam_up);
        let particle_idx_count = p_idx
            .len()
            .min((self.particle_max_verts / 4) * 6) as u32;
        if !p_verts.is_empty() && particle_idx_count > 0 {
            let max_v = p_verts.len().min(self.particle_max_verts);
            self.queue.write_buffer(
                &self.particle_vbuf,
                0,
                bytemuck::cast_slice(&p_verts[..max_v]),
            );
            self.queue.write_buffer(
                &self.particle_ibuf,
                0,
                bytemuck::cast_slice(&p_idx[..particle_idx_count as usize]),
            );
        }

        // Configure solar shadow map around nearest visible planet
        let shadow_caster = body_planet_draws
            .iter()
            .filter(|(bid, _, rel, _)| {
                system
                    .bodies
                    .iter()
                    .find(|b| b.id == *bid && b.alive)
                    .map_or(false, |b| b.planet.is_some() && rel.length() < b.base_radius_m + 380.0)
            })
            .min_by(|a, b| {
                a.2.length_squared()
                    .partial_cmp(&b.2.length_squared())
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
            .copied()
            .or_else(|| {
                body_planet_draws
                    .iter()
                    .find(|(bid, ..)| *bid == camera.focus_body)
                    .copied()
            });

        if let Some((sh_bid, _, sh_rel, _)) = shadow_caster {
            let body_r = system
                .bodies
                .iter()
                .find(|b| b.id == sh_bid)
                .map_or(95.0, |b| b.surface_outer_radius() as f32 + 6.0);
            let sun_dir = (sun_rel - sh_rel).normalize_or_zero();
            let up_ref = if sun_dir.y.abs() > 0.92 { Vec3::X } else { Vec3::Y };
            let sh_half = body_r + 18.0;
            let light_eye = sh_rel + sun_dir * (sh_half + 75.0);
            let l_view = Mat4::look_to_rh(light_eye, -sun_dir, up_ref);
            let l_proj = Mat4::orthographic_rh(
                -sh_half,
                sh_half,
                -sh_half,
                sh_half,
                4.0,
                sh_half * 2.0 + 150.0,
            );
            let su = ShadowUniform {
                light_vp_rel: (l_proj * l_view).to_cols_array_2d(),
                params: [1.0, 1.0 / 1024.0, 0.0, 0.0],
            };
            self.queue
                .write_buffer(&self.shadow_buf, 0, bytemuck::bytes_of(&su));
        } else {
            let su = ShadowUniform {
                light_vp_rel: Mat4::IDENTITY.to_cols_array_2d(),
                params: [0.0, 1.0 / 1024.0, 0.0, 0.0],
            };
            self.queue
                .write_buffer(&self.shadow_buf, 0, bytemuck::bytes_of(&su));
        }

        let frustum = extract_frustum_planes(view_proj);
        let mut encoder = self
            .device
            .create_command_encoder(&wgpu::CommandEncoderDescriptor {
                label: Some("Main Frame Encoder"),
            });

        // Pass 0: Helios Directional Depth Shadow Map
        if let Some((sh_bid, sh_mod_off, _, _)) = shadow_caster {
            let mut spass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("Solar Shadow Pass"),
                color_attachments: &[],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &self.shadow_view,
                    depth_ops: Some(wgpu::Operations {
                        load: wgpu::LoadOp::Clear(1.0),
                        store: wgpu::StoreOp::Store,
                    }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
            });
            spass.set_pipeline(&self.shadow_pipeline);
            spass.set_bind_group(0, &self.shadow_pass_bg, &[]);
            spass.set_bind_group(1, &self.model_bg, &[sh_mod_off]);
            if let Some(leaves) = self.active_leaves.get(&sh_bid) {
                for key in leaves {
                    if let Some(pg) = self.planet_patches.get(&(sh_bid, *key)) {
                        if pg.index_count > 0 {
                            spass.set_vertex_buffer(0, pg.vbuf.slice(..));
                            spass.set_index_buffer(pg.ibuf.slice(..), wgpu::IndexFormat::Uint32);
                            spass.draw_indexed(0..pg.index_count, 0, 0..1);
                        }
                    }
                }
            }
            if !deb_idx.is_empty() {
                spass.set_bind_group(1, &self.model_bg, &[debris_mod_off]);
                spass.set_vertex_buffer(0, self.debris_vbuf.slice(..));
                spass.set_index_buffer(self.debris_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                spass.draw_indexed(0..deb_idx.len() as u32, 0, 0..1);
            }
        }

        let mut total_patches_drawn = 0usize;
        let mut total_patches_culled = 0usize;
        let mut total_tris = 0u64;

        {
            let mut rpass = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("3D World Pass"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: target_view,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &self.depth_view,
                    depth_ops: Some(wgpu::Operations {
                        load: wgpu::LoadOp::Clear(1.0),
                        store: wgpu::StoreOp::Store,
                    }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
            });

            // 1. Skybox
            rpass.set_pipeline(&self.sky_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            rpass.draw(0..3, 0..1);

            // 2. Helios Sun sphere
            if let Some(sun_off) = sun_draw {
                rpass.set_pipeline(&self.sun_pipeline);
                rpass.set_bind_group(0, &self.frame_bg, &[]);
                rpass.set_bind_group(1, &self.model_bg, &[sun_off]);
                rpass.set_vertex_buffer(0, self.sphere_vbuf.slice(..));
                rpass.set_index_buffer(self.sphere_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                rpass.draw_indexed(0..self.sphere_index_count, 0, 0..1);
            }

            // 3. Smooth Cube-Sphere Planets + Molten/Rocky SPH Debris Chunks
            rpass.set_pipeline(&self.planet_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            rpass.set_bind_group(2, &self.shadow_sample_bg, &[]);
            for (body_id, mod_off, rel, body_q) in body_planet_draws {
                rpass.set_bind_group(1, &self.model_bg, &[mod_off]);
                if let Some(leaves) = self.active_leaves.get(&body_id) {
                    for key in leaves {
                        if let Some(pg) = self.planet_patches.get(&(body_id, *key)) {
                            if pg.index_count == 0 {
                                continue;
                            }
                            let p_rel = rel + body_q * pg.local_center;
                            if !sphere_in_frustum(&frustum, p_rel, pg.bounding_radius) {
                                total_patches_culled += 1;
                                continue;
                            }
                            rpass.set_vertex_buffer(0, pg.vbuf.slice(..));
                            rpass.set_index_buffer(pg.ibuf.slice(..), wgpu::IndexFormat::Uint32);
                            rpass.draw_indexed(0..pg.index_count, 0, 0..1);
                            total_patches_drawn += 1;
                            total_tris += (pg.index_count as u64) / 3;
                        }
                    }
                }
            }
            if !deb_idx.is_empty() {
                rpass.set_bind_group(1, &self.model_bg, &[debris_mod_off]);
                rpass.set_vertex_buffer(0, self.debris_vbuf.slice(..));
                rpass.set_index_buffer(self.debris_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                rpass.draw_indexed(0..deb_idx.len() as u32, 0, 0..1);
                total_tris += (deb_idx.len() as u64) / 3;
            }

            // 4. Dynamic Ocean Shells
            rpass.set_pipeline(&self.water_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            rpass.set_vertex_buffer(0, self.sphere_vbuf.slice(..));
            rpass.set_index_buffer(self.sphere_ibuf.slice(..), wgpu::IndexFormat::Uint32);
            for w_off in water_draws {
                rpass.set_bind_group(1, &self.model_bg, &[w_off]);
                rpass.draw_indexed(0..self.sphere_index_count, 0, 0..1);
            }

            // 5. Atmosphere halos & solar corona
            rpass.set_pipeline(&self.atmo_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            for a_off in atmo_draws {
                rpass.set_bind_group(1, &self.model_bg, &[a_off]);
                rpass.draw_indexed(0..self.sphere_index_count, 0, 0..1);
            }

            // 6. Orbital paths & impact reticle
            if line_count >= 2 {
                rpass.set_pipeline(&self.lines_pipeline);
                rpass.set_bind_group(0, &self.frame_bg, &[]);
                rpass.set_vertex_buffer(0, self.lines_vbuf.slice(..));
                rpass.draw(0..line_count as u32, 0..1);
            }

            // 7. Explosion flash billboards
            if particle_idx_count > 0 {
                rpass.set_pipeline(&self.particle_pipeline);
                rpass.set_bind_group(0, &self.frame_bg, &[]);
                rpass.set_vertex_buffer(0, self.particle_vbuf.slice(..));
                rpass.set_index_buffer(self.particle_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                rpass.draw_indexed(0..particle_idx_count, 0, 0..1);
            }
        }

        self.last_rendered_patches = total_patches_drawn;
        self.last_culled_patches = total_patches_culled;
        self.last_rendered_triangles = total_tris;

        if let (Some(ctx), Some((prims, tex_delta))) = (egui_ctx, egui_shapes) {
            for (id, delta) in &tex_delta.set {
                self.egui_renderer
                    .update_texture(&self.device, &self.queue, *id, delta);
            }
            let screen_desc = egui_wgpu::ScreenDescriptor {
                size_in_pixels: [self.config.width, self.config.height],
                pixels_per_point: ctx.pixels_per_point(),
            };
            let cmds = self.egui_renderer.update_buffers(
                &self.device,
                &self.queue,
                &mut encoder,
                &prims,
                &screen_desc,
            );
            self.queue.submit(cmds);

            {
                let mut ui_pass = encoder
                    .begin_render_pass(&wgpu::RenderPassDescriptor {
                        label: Some("Egui Overlay Pass"),
                        color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                            view: target_view,
                            resolve_target: None,
                            ops: wgpu::Operations {
                                load: wgpu::LoadOp::Load,
                                store: wgpu::StoreOp::Store,
                            },
                        })],
                        depth_stencil_attachment: None,
                        timestamp_writes: None,
                        occlusion_query_set: None,
                    })
                    .forget_lifetime();
                self.egui_renderer.render(&mut ui_pass, &prims, &screen_desc);
            }
            for id in &tex_delta.free {
                self.egui_renderer.free_texture(id);
            }
        }

        self.queue.submit(std::iter::once(encoder.finish()));
        Ok(())
    }

    pub fn render_surface(
        &mut self,
        system: &mut SolarSystem,
        camera: &CameraController,
        hovered_hit: Option<&SurfaceHit>,
        reticle_radius_m: f32,
        patch_budget: usize,
        egui_ctx: &egui::Context,
        egui_shapes: (Vec<egui::epaint::ClippedPrimitive>, egui::TexturesDelta),
    ) -> Result<(), wgpu::SurfaceError> {
        let Some(surface) = &self.surface else {
            return Ok(());
        };
        let output = surface.get_current_texture()?;
        let view = output.texture.create_view(&Default::default());
        let _ = self.encode_scene_and_ui(
            &view,
            system,
            camera,
            hovered_hit,
            reticle_radius_m,
            patch_budget,
            Some(egui_ctx),
            Some(egui_shapes),
        );
        output.present();
        Ok(())
    }

    #[cfg(not(target_arch = "wasm32"))]
    pub fn render_to_png(
        &mut self,
        path: &std::path::Path,
        system: &mut SolarSystem,
        camera: &CameraController,
        hovered_hit: Option<&SurfaceHit>,
        reticle_radius_m: f32,
        egui_ctx: &egui::Context,
        egui_shapes: (Vec<egui::epaint::ClippedPrimitive>, egui::TexturesDelta),
    ) -> Result<(), String> {
        let w = self.config.width;
        let h = self.config.height;
        let tex = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("ScreenshotTex"),
            size: wgpu::Extent3d {
                width: w,
                height: h,
                depth_or_array_layers: 1,
            },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: self.config.format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        let view = tex.create_view(&Default::default());
        self.encode_scene_and_ui(
            &view,
            system,
            camera,
            hovered_hit,
            reticle_radius_m,
            usize::MAX,
            Some(egui_ctx),
            Some(egui_shapes),
        )?;

        let align = wgpu::COPY_BYTES_PER_ROW_ALIGNMENT;
        let unpadded = w * 4;
        let padded = ((unpadded + align - 1) / align) * align;
        let readback = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Screenshot Readback"),
            size: (padded * h) as u64,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });

        let mut enc = self.device.create_command_encoder(&Default::default());
        enc.copy_texture_to_buffer(
            wgpu::TexelCopyTextureInfo {
                texture: &tex,
                mip_level: 0,
                origin: wgpu::Origin3d::ZERO,
                aspect: wgpu::TextureAspect::All,
            },
            wgpu::TexelCopyBufferInfo {
                buffer: &readback,
                layout: wgpu::TexelCopyBufferLayout {
                    offset: 0,
                    bytes_per_row: Some(padded),
                    rows_per_image: Some(h),
                },
            },
            wgpu::Extent3d {
                width: w,
                height: h,
                depth_or_array_layers: 1,
            },
        );
        self.queue.submit(std::iter::once(enc.finish()));

        let slice = readback.slice(..);
        let (tx, rx) = std::sync::mpsc::channel();
        slice.map_async(wgpu::MapMode::Read, move |res| {
            let _ = tx.send(res);
        });
        self.device.poll(wgpu::Maintain::Wait);
        rx.recv()
            .map_err(|e| e.to_string())?
            .map_err(|e| format!("{:?}", e))?;

        let data = slice.get_mapped_range();
        let mut pixels = vec![0u8; (w * h * 4) as usize];
        for row in 0..h as usize {
            let src_start = row * padded as usize;
            let dst_start = row * (w as usize * 4);
            pixels[dst_start..dst_start + (w as usize * 4)]
                .copy_from_slice(&data[src_start..src_start + (w as usize * 4)]);
        }
        drop(data);
        readback.unmap();

        image::save_buffer(path, &pixels, w, h, image::ColorType::Rgba8)
            .map_err(|e| e.to_string())
    }
}
