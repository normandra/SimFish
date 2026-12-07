pub mod mesh_gen;
pub mod particles;
pub mod shaders;
pub mod voxel_art;

use std::collections::{HashMap, HashSet};
use std::sync::Arc;

use bytemuck::{Pod, Zeroable};
use glam::{IVec3, Mat4, Vec3, Vec4};
use wgpu::util::DeviceExt;
use winit::window::Window;

use crate::camera::CameraController;
use crate::render::mesh_gen::{
    append_voxel_cursor, build_body_entities_mesh, build_unit_cube_voxel_mesh, build_uv_sphere,
    LineVertex, SphereVertex,
};
use crate::render::particles::{ParticleSystem, ParticleVertex};
use crate::sim::solar_system::{BodyKind, PickedEntity, RaycastResult, SolarSystem};
use crate::voxel::chunk::{CHUNK_SIZE, MACRO_CHUNK_SPAN, MACRO_STRIDE};
use crate::voxel::mesher::{
    list_shell_macro_chunks, mesh_chunk, mesh_macro_chunk, VoxelVertex,
};

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct ShadowUniform {
    light_vp_rel: [[f32; 4]; 4],
    params: [f32; 4],
}

/// Extracts the 6 normalized Gribb-Hartmann frustum planes from a column-major view-projection matrix.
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

struct ChunkGpu {
    vbuf: wgpu::Buffer,
    ibuf: wgpu::Buffer,
    index_count: u32,
    local_center: Vec3,
    bounding_radius: f32,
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
    voxel_pipeline: wgpu::RenderPipeline,
    sun_pipeline: wgpu::RenderPipeline,
    water_pipeline: wgpu::RenderPipeline,
    atmo_pipeline: wgpu::RenderPipeline,
    lines_pipeline: wgpu::RenderPipeline,
    particle_pipeline: wgpu::RenderPipeline,

    sphere_vbuf: wgpu::Buffer,
    sphere_ibuf: wgpu::Buffer,
    sphere_index_count: u32,

    cube_vbuf: wgpu::Buffer,
    cube_ibuf: wgpu::Buffer,
    cube_index_count: u32,

    lines_vbuf: wgpu::Buffer,
    lines_capacity: usize,

    entity_vbuf: wgpu::Buffer,
    entity_vcap: usize,
    entity_ibuf: wgpu::Buffer,
    entity_icap: usize,

    particle_vbuf: wgpu::Buffer,
    particle_ibuf: wgpu::Buffer,
    particle_max_verts: usize,
    pub particles: ParticleSystem,

    chunks: HashMap<(usize, IVec3), ChunkGpu>,
    macro_chunks: HashMap<(usize, IVec3), ChunkGpu>,
    macro_initialized: HashSet<usize>,
    fine_ready_macros: HashSet<(usize, IVec3)>,
    empty_fine_chunks: HashSet<(usize, IVec3)>,
    pub egui_renderer: egui_wgpu::Renderer,
    pub last_rendered_chunks: usize,
    pub last_culled_chunks: usize,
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

        // Directional Solar Shadow resources (1024x1024 Depth32Float, WebGL2 safe)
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
        let layout_voxel_shadow = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("VoxelShadow Layout"),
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

        // 2. Voxel opaque pipeline
        let voxel_sm = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("Voxel WGSL"),
            source: wgpu::ShaderSource::Wgsl(shaders::VOXEL_WGSL.into()),
        });
        let voxel_vbl = wgpu::VertexBufferLayout {
            array_stride: std::mem::size_of::<VoxelVertex>() as u64,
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
                buffers: &[voxel_vbl.clone()],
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
        let voxel_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Voxel Pipeline"),
            layout: Some(&layout_voxel_shadow),
            vertex: wgpu::VertexState {
                module: &voxel_sm,
                entry_point: Some("vs_main"),
                buffers: &[voxel_vbl],
                compilation_options: Default::default(),
            },
            fragment: Some(wgpu::FragmentState {
                module: &voxel_sm,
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

        // 4. Lines pipeline (orbit tracks + voxel dig/place cursor)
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

        // 5. Alpha-blended camera-facing Particle VFX pipeline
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

        let (cv, ci) = build_unit_cube_voxel_mesh();
        let cube_vbuf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("Cube VBuf"),
            contents: bytemuck::cast_slice(&cv),
            usage: wgpu::BufferUsages::VERTEX,
        });
        let cube_ibuf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("Cube IBuf"),
            contents: bytemuck::cast_slice(&ci),
            usage: wgpu::BufferUsages::INDEX,
        });

        let lines_capacity = 4096;
        let lines_vbuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Lines VBuf"),
            size: (lines_capacity * std::mem::size_of::<LineVertex>()) as u64,
            usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });

        let entity_vcap = 65_536;
        let entity_icap = 131_072;
        let entity_vbuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Entities VBuf"),
            size: (entity_vcap * std::mem::size_of::<VoxelVertex>()) as u64,
            usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let entity_ibuf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("Entities IBuf"),
            size: (entity_icap * std::mem::size_of::<u32>()) as u64,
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
            voxel_pipeline,
            sun_pipeline,
            water_pipeline,
            atmo_pipeline,
            lines_pipeline,
            particle_pipeline,
            sphere_vbuf,
            sphere_ibuf,
            sphere_index_count: si.len() as u32,
            cube_vbuf,
            cube_ibuf,
            cube_index_count: ci.len() as u32,
            lines_vbuf,
            lines_capacity,
            entity_vbuf,
            entity_vcap,
            entity_ibuf,
            entity_icap,
            particle_vbuf,
            particle_ibuf,
            particle_max_verts,
            particles: ParticleSystem::new(1024),
            chunks: HashMap::new(),
            macro_chunks: HashMap::new(),
            macro_initialized: HashSet::new(),
            fine_ready_macros: HashSet::new(),
            empty_fine_chunks: HashSet::new(),
            egui_renderer,
            last_rendered_chunks: 0,
            last_culled_chunks: 0,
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

    pub fn clear_chunks(&mut self) {
        self.chunks.clear();
        self.macro_chunks.clear();
        self.macro_initialized.clear();
        self.fine_ready_macros.clear();
        self.empty_fine_chunks.clear();
    }

    pub fn sync_streaming_chunks(
        &mut self,
        system: &mut SolarSystem,
        camera: &CameraController,
        fine_budget: usize,
    ) {
        #[cfg(target_arch = "wasm32")]
        const FINE_ENTER_DIST: f32 = 52.0;
        #[cfg(target_arch = "wasm32")]
        const FINE_EXIT_DIST: f32 = 78.0;
        #[cfg(not(target_arch = "wasm32"))]
        const FINE_ENTER_DIST: f32 = 64.0;
        #[cfg(not(target_arch = "wasm32"))]
        const FINE_EXIT_DIST: f32 = 92.0;
        let mut budget_left = fine_budget;

        for body in &mut system.bodies {
            let body_id = body.id;
            let body_pos = body.pos;
            let body_rot = body.rot;
            let body_r = body.base_radius_m;
            let Some(vol) = body.voxel_volume.as_mut() else {
                continue;
            };
            let macro_world_span = (MACRO_CHUNK_SPAN * (CHUNK_SIZE as i32)) as f32 * vol.voxel_size;
            let fine_world_span = (CHUNK_SIZE as f32) * vol.voxel_size;
            let macro_radius = macro_world_span * 0.87 + vol.voxel_size * (MACRO_STRIDE as f32);

            // Step A: Build initial Macro-Chunk shell once per body, plus any edited macro-chunks
            let init_now = !self.macro_initialized.contains(&body_id);
            let mcoords_to_build: Vec<IVec3> = if init_now {
                self.macro_initialized.insert(body_id);
                vol.dirty_macro_chunks.clear();
                list_shell_macro_chunks(vol)
            } else {
                vol.dirty_macro_chunks.drain().collect()
            };
            for mc in mcoords_to_build {
                let (lverts, lidx) = mesh_macro_chunk(vol, mc);
                if lidx.is_empty() {
                    self.macro_chunks.remove(&(body_id, mc));
                    continue;
                }
                let vbuf = self
                    .device
                    .create_buffer_init(&wgpu::util::BufferInitDescriptor {
                        label: Some("MacroChunk VBuf"),
                        contents: bytemuck::cast_slice(&lverts),
                        usage: wgpu::BufferUsages::VERTEX,
                    });
                let ibuf = self
                    .device
                    .create_buffer_init(&wgpu::util::BufferInitDescriptor {
                        label: Some("MacroChunk IBuf"),
                        contents: bytemuck::cast_slice(&lidx),
                        usage: wgpu::BufferUsages::INDEX,
                    });
                let local_center =
                    (mc.as_vec3() + Vec3::splat(0.5)) * macro_world_span - Vec3::splat(0.5 * vol.voxel_size);
                self.macro_chunks.insert(
                    (body_id, mc),
                    ChunkGpu {
                        vbuf,
                        ibuf,
                        index_count: lidx.len() as u32,
                        local_center,
                        bounding_radius: macro_radius,
                    },
                );
            }

            // Step B: Remesh already-loaded dirty fine chunks
            let dirty_coords: Vec<IVec3> = vol
                .chunks
                .iter()
                .filter_map(|(&coord, ch)| if ch.dirty { Some(coord) } else { None })
                .collect();
            for coord in dirty_coords {
                let (verts, idx) = mesh_chunk(vol, coord);
                if let Some(ch) = vol.chunks.get_mut(&coord) {
                    ch.dirty = false;
                }
                if idx.is_empty() {
                    self.chunks.remove(&(body_id, coord));
                    self.empty_fine_chunks.insert((body_id, coord));
                    continue;
                }
                self.empty_fine_chunks.remove(&(body_id, coord));
                let vbuf = self
                    .device
                    .create_buffer_init(&wgpu::util::BufferInitDescriptor {
                        label: Some("Chunk VBuf"),
                        contents: bytemuck::cast_slice(&verts),
                        usage: wgpu::BufferUsages::VERTEX,
                    });
                let ibuf = self
                    .device
                    .create_buffer_init(&wgpu::util::BufferInitDescriptor {
                        label: Some("Chunk IBuf"),
                        contents: bytemuck::cast_slice(&idx),
                        usage: wgpu::BufferUsages::INDEX,
                    });
                let local_center =
                    (coord.as_vec3() * (CHUNK_SIZE as f32) + Vec3::splat(CHUNK_SIZE as f32 * 0.5))
                        * vol.voxel_size;
                let bounding_radius = fine_world_span * 0.87 + vol.voxel_size;
                self.chunks.insert(
                    (body_id, coord),
                    ChunkGpu {
                        vbuf,
                        ibuf,
                        index_count: idx.len() as u32,
                        local_center,
                        bounding_radius,
                    },
                );
            }

            // Step C: Fine-chunk streaming & distance eviction around camera
            let cam_rel_len = (body_pos - camera.pos).length() as f32;
            let cam_local = (body_rot.inverse() * (camera.pos - body_pos)).as_vec3();

            // Evict distant fine chunks (persistent `vol.edits` remain intact!)
            let far_exit = cam_rel_len > body_r + FINE_EXIT_DIST + 45.0;
            let to_evict_gpu: Vec<IVec3> = self
                .chunks
                .iter()
                .filter_map(|(&(bid, cc), ch)| {
                    if bid != body_id {
                        return None;
                    }
                    if far_exit || ch.local_center.distance(cam_local) > FINE_EXIT_DIST {
                        Some(cc)
                    } else {
                        None
                    }
                })
                .collect();
            for cc in to_evict_gpu {
                self.chunks.remove(&(body_id, cc));
                vol.evict_chunk(cc);
                let mc = cc.div_euclid(IVec3::splat(MACRO_CHUNK_SPAN));
                self.fine_ready_macros.remove(&(body_id, mc));
            }
            let to_evict_empty: Vec<IVec3> = self
                .empty_fine_chunks
                .iter()
                .filter_map(|&(bid, cc)| {
                    if bid != body_id {
                        return None;
                    }
                    let c_center = (cc.as_vec3() * (CHUNK_SIZE as f32) + Vec3::splat(CHUNK_SIZE as f32 * 0.5))
                        * vol.voxel_size;
                    if far_exit || c_center.distance(cam_local) > FINE_EXIT_DIST {
                        Some(cc)
                    } else {
                        None
                    }
                })
                .collect();
            for cc in to_evict_empty {
                self.empty_fine_chunks.remove(&(body_id, cc));
                let mc = cc.div_euclid(IVec3::splat(MACRO_CHUNK_SPAN));
                self.fine_ready_macros.remove(&(body_id, mc));
            }
            if far_exit {
                self.fine_ready_macros.retain(|&(bid, _)| bid != body_id);
                continue;
            }

            if cam_rel_len < body_r + 140.0 {
                let mut near_macros: Vec<(f32, IVec3)> = self
                    .macro_chunks
                    .iter()
                    .filter_map(|(&(bid, mc), mch)| {
                        if bid != body_id {
                            return None;
                        }
                        let d = mch.local_center.distance(cam_local);
                        if d <= FINE_ENTER_DIST {
                            Some((d, mc))
                        } else {
                            None
                        }
                    })
                    .collect();
                near_macros.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));

                for (_, mc) in near_macros {
                    if self.fine_ready_macros.contains(&(body_id, mc)) {
                        continue;
                    }
                    let mut all_ready = true;
                    'macro_children: for dz in 0..MACRO_CHUNK_SPAN {
                        for dy in 0..MACRO_CHUNK_SPAN {
                            for dx in 0..MACRO_CHUNK_SPAN {
                                let cc = mc * MACRO_CHUNK_SPAN + IVec3::new(dx, dy, dz);
                                if self.chunks.contains_key(&(body_id, cc))
                                    || self.empty_fine_chunks.contains(&(body_id, cc))
                                {
                                    continue;
                                }
                                if budget_left == 0 {
                                    all_ready = false;
                                    break 'macro_children;
                                }
                                budget_left -= 1;
                                if vol.ensure_chunk(cc) {
                                    let (verts, idx) = mesh_chunk(vol, cc);
                                    if let Some(ch) = vol.chunks.get_mut(&cc) {
                                        ch.dirty = false;
                                    }
                                    if idx.is_empty() {
                                        self.empty_fine_chunks.insert((body_id, cc));
                                    } else {
                                        let vbuf = self.device.create_buffer_init(
                                            &wgpu::util::BufferInitDescriptor {
                                                label: Some("Chunk VBuf"),
                                                contents: bytemuck::cast_slice(&verts),
                                                usage: wgpu::BufferUsages::VERTEX,
                                            },
                                        );
                                        let ibuf = self.device.create_buffer_init(
                                            &wgpu::util::BufferInitDescriptor {
                                                label: Some("Chunk IBuf"),
                                                contents: bytemuck::cast_slice(&idx),
                                                usage: wgpu::BufferUsages::INDEX,
                                            },
                                        );
                                        let local_center = (cc.as_vec3() * (CHUNK_SIZE as f32)
                                            + Vec3::splat(CHUNK_SIZE as f32 * 0.5))
                                            * vol.voxel_size;
                                        let bounding_radius = fine_world_span * 0.87 + vol.voxel_size;
                                        self.chunks.insert(
                                            (body_id, cc),
                                            ChunkGpu {
                                                vbuf,
                                                ibuf,
                                                index_count: idx.len() as u32,
                                                local_center,
                                                bounding_radius,
                                            },
                                        );
                                    }
                                } else {
                                    self.empty_fine_chunks.insert((body_id, cc));
                                }
                            }
                        }
                    }
                    if all_ready {
                        self.fine_ready_macros.insert((body_id, mc));
                    }
                }
            }
        }
    }

    fn encode_scene_and_ui(
        &mut self,
        target_view: &wgpu::TextureView,
        system: &mut SolarSystem,
        camera: &CameraController,
        hovered_hit: Option<&RaycastResult>,
        selected_entity: Option<&PickedEntity>,
        dig_mode: bool,
        fine_budget: usize,
        egui_ctx: Option<&egui::Context>,
        egui_shapes: Option<(Vec<egui::epaint::ClippedPrimitive>, egui::TexturesDelta)>,
    ) -> Result<(), String> {
        self.sync_streaming_chunks(system, camera, fine_budget);

        let w = self.config.width.max(1) as f32;
        let h = self.config.height.max(1) as f32;
        let aspect = w / h;

        let cam_fwd = (-(camera.orient * glam::DVec3::Z)).as_vec3();
        let cam_up = (camera.orient * glam::DVec3::Y).as_vec3();
        let view = Mat4::look_to_rh(Vec3::ZERO, cam_fwd, cam_up);
        let proj = Mat4::perspective_rh(camera.fov_rad, aspect, 0.25, 12000.0);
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

        // Build model uniform array padded cleanly to model_stride
        let mut model_bytes: Vec<u8> = Vec::with_capacity(self.model_stride * 64);
        let push_model = |bytes: &mut Vec<u8>, m: &ModelUniform, stride: usize| -> u32 {
            let off = bytes.len() as u32;
            bytes.resize(bytes.len() + stride, 0);
            let raw = bytemuck::bytes_of(m);
            bytes[off as usize..off as usize + raw.len()].copy_from_slice(raw);
            off
        };

        let mut sun_draw: Option<(u32, f32)> = None;
        let mut body_voxel_draws: Vec<(usize, u32, Vec3, glam::Quat)> = Vec::new();
        let mut water_draws: Vec<u32> = Vec::new();
        let mut atmo_draws: Vec<u32> = Vec::new();
        let mut prop_draws: Vec<u32> = Vec::new();

        for body in &system.bodies {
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
                let off = push_model(&mut model_bytes, &m, self.model_stride);
                sun_draw = Some((off, body.base_radius_m));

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
            body_voxel_draws.push((
                body.id,
                push_model(&mut model_bytes, &m, self.model_stride),
                rel,
                body_q,
            ));

            if let Some(vol) = &body.voxel_volume {
                if let Some(wr) = vol.water_radius_m {
                    let w_col = if vol.archetype == crate::voxel::volume::PlanetArchetype::Glacial {
                        [0.32, 0.64, 0.88, 0.72]
                    } else {
                        [0.14, 0.52, 0.76, 0.82]
                    };
                    let wm = ModelUniform {
                        model_rel: (Mat4::from_translation(rel)
                            * Mat4::from_quat(body.rot.as_quat())
                            * Mat4::from_scale(Vec3::splat(wr)))
                        .to_cols_array_2d(),
                        sun_to_body: [sun_dir.x, sun_dir.y, sun_dir.z, 0.0],
                        atmo_tint: w_col,
                    };
                    water_draws.push(push_model(&mut model_bytes, &wm, self.model_stride));
                }

                let atmo_r = (body.base_radius_m * 1.13).max(vol.peak_radius_m + 3.5);
                let am = ModelUniform {
                    model_rel: (Mat4::from_translation(rel)
                        * Mat4::from_scale(Vec3::splat(atmo_r)))
                    .to_cols_array_2d(),
                    sun_to_body: [sun_dir.x, sun_dir.y, sun_dir.z, 1.0],
                    atmo_tint: body.atmosphere_color,
                };
                atmo_draws.push(push_model(&mut model_bytes, &am, self.model_stride));
            }
        }

        for p in system.props.iter().take(128) {
            let rel = (p.pos - camera.pos).as_vec3();
            let sun_dir = (sun_world - p.pos).normalize_or_zero().as_vec3();
            let col = p.block.base_color();
            let pm = ModelUniform {
                model_rel: (Mat4::from_translation(rel)
                    * Mat4::from_quat(p.rot.as_quat())
                    * Mat4::from_scale(Vec3::splat(p.size)))
                .to_cols_array_2d(),
                sun_to_body: [sun_dir.x, sun_dir.y, sun_dir.z, 0.0],
                atmo_tint: [col[0], col[1], col[2], 0.35],
            };
            prop_draws.push(push_model(&mut model_bytes, &pm, self.model_stride));
        }

        if !model_bytes.is_empty() {
            self.queue.write_buffer(&self.model_buf, 0, &model_bytes);
        }

        // Build LineList for faint solar orbit paths + active Dig Mode cursor box
        let mut line_verts: Vec<LineVertex> = Vec::with_capacity(1024);
        for body in &system.bodies {
            if body.kind == BodyKind::Star {
                continue;
            }
            let orb_col = [
                body.atmosphere_color[0],
                body.atmosphere_color[1],
                body.atmosphere_color[2],
                if body.kind == BodyKind::Moon { 0.22 } else { 0.28 },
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
            // Also draw clean reference orbital circle around Helios for planets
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

        if dig_mode {
            if let Some(hit) = hovered_hit {
                if let Some(b) = system.bodies.get(hit.body_id) {
                    if let Some(vol) = &b.voxel_volume {
                        let rel = (b.pos - camera.pos).as_vec3();
                        let col = if hit.hit.block.is_breakable() {
                            [1.0, 0.88, 0.25, 0.98]
                        } else {
                            [0.98, 0.24, 0.22, 0.98]
                        };
                        append_voxel_cursor(
                            &mut line_verts,
                            rel,
                            b.rot.as_quat(),
                            hit.hit.coord,
                            vol.voxel_size,
                            col,
                        );
                    }
                }
            }
        }

        let line_count = line_verts.len().min(self.lines_capacity);
        if line_count > 0 {
            self.queue.write_buffer(
                &self.lines_vbuf,
                0,
                bytemuck::cast_slice(&line_verts[..line_count]),
            );
        }

        // Batch planet-local articulated colonists, structures, flora, wildlife & vehicles per body
        let mut all_ev: Vec<VoxelVertex> = Vec::with_capacity(4096);
        let mut all_ei: Vec<u32> = Vec::with_capacity(6144);
        let mut body_entity_ranges: Vec<(usize, u32, u32, u32)> = Vec::new(); // (body_id, mod_off, first_idx, idx_count)
        for &(body_id, mod_off, rel, _) in &body_voxel_draws {
            let Some(b) = system.bodies.get(body_id) else {
                continue;
            };
            if rel.length() > b.base_radius_m * 4.5 {
                continue;
            }
            let cam_local = (b.rot.inverse() * (camera.pos - b.pos)).as_vec3();
            let (ev, ei) = build_body_entities_mesh(system, body_id, selected_entity, cam_local);
            if ei.is_empty() {
                continue;
            }
            let v_base = all_ev.len() as u32;
            let i_start = all_ei.len() as u32;
            all_ev.extend_from_slice(&ev);
            all_ei.extend(ei.into_iter().map(|ix| ix + v_base));
            body_entity_ranges.push((body_id, mod_off, i_start, all_ei.len() as u32 - i_start));
        }

        if all_ev.len() > self.entity_vcap {
            self.entity_vcap = (all_ev.len() * 2).max(16_384);
            self.entity_vbuf = self.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("Entities VBuf"),
                size: (self.entity_vcap * std::mem::size_of::<VoxelVertex>()) as u64,
                usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            });
        }
        if all_ei.len() > self.entity_icap {
            self.entity_icap = (all_ei.len() * 2).max(24_576);
            self.entity_ibuf = self.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("Entities IBuf"),
                size: (self.entity_icap * std::mem::size_of::<u32>()) as u64,
                usage: wgpu::BufferUsages::INDEX | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            });
        }
        if !all_ev.is_empty() && !all_ei.is_empty() {
            self.queue.write_buffer(&self.entity_vbuf, 0, bytemuck::cast_slice(&all_ev));
            self.queue.write_buffer(&self.entity_ibuf, 0, bytemuck::cast_slice(&all_ei));
        }

        // Update Particle VFX billboards in camera-relative world coordinates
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

        // Configure Directional Solar Shadow Map (dynamic close-up frustum near surface vs full planet in orbit)
        let shadow_caster = body_voxel_draws
            .iter()
            .filter(|(bid, _, rel, _)| {
                system
                    .bodies
                    .get(*bid)
                    .map_or(false, |b| b.voxel_volume.is_some() && rel.length() < b.base_radius_m + 220.0)
            })
            .min_by(|a, b| {
                a.2.length_squared()
                    .partial_cmp(&b.2.length_squared())
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
            .copied()
            .or_else(|| {
                body_voxel_draws
                    .iter()
                    .find(|(bid, ..)| *bid == camera.focus_body)
                    .copied()
            });

        if let Some((sh_bid, _, sh_rel, _)) = shadow_caster {
            let body_r = system
                .bodies
                .get(sh_bid)
                .map_or(90.0, |b| b.surface_outer_radius() as f32 + 4.0);
            let sun_dir = (sun_rel - sh_rel).normalize_or_zero();
            let up_ref = if sun_dir.y.abs() > 0.92 { Vec3::X } else { Vec3::Y };
            let cam_alt = (sh_rel.length() - body_r).max(0.0);
            let (focus_rel, sh_half) = if cam_alt < 65.0 && sh_rel.length() > 1e-3 {
                let patch_dir = (-sh_rel).normalize();
                (
                    sh_rel + patch_dir * (body_r - 2.0),
                    (cam_alt * 1.2 + 26.0).clamp(26.0, body_r + 16.0),
                )
            } else {
                (sh_rel, body_r + 16.0)
            };
            let light_eye = focus_rel + sun_dir * (sh_half + 64.0);
            let l_view = Mat4::look_to_rh(light_eye, -sun_dir, up_ref);
            let l_proj = Mat4::orthographic_rh(
                -sh_half,
                sh_half,
                -sh_half,
                sh_half,
                4.0,
                sh_half * 2.0 + 128.0,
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
            for (&(bid, mc), mch) in &self.macro_chunks {
                if bid != sh_bid {
                    continue;
                }
                if self.fine_ready_macros.contains(&(bid, mc)) {
                    for dz in 0..MACRO_CHUNK_SPAN {
                        for dy in 0..MACRO_CHUNK_SPAN {
                            for dx in 0..MACRO_CHUNK_SPAN {
                                let cc = mc * MACRO_CHUNK_SPAN + IVec3::new(dx, dy, dz);
                                if let Some(ch) = self.chunks.get(&(bid, cc)) {
                                    if ch.index_count > 0 {
                                        spass.set_vertex_buffer(0, ch.vbuf.slice(..));
                                        spass.set_index_buffer(ch.ibuf.slice(..), wgpu::IndexFormat::Uint32);
                                        spass.draw_indexed(0..ch.index_count, 0, 0..1);
                                    }
                                }
                            }
                        }
                    }
                } else if mch.index_count > 0 {
                    spass.set_vertex_buffer(0, mch.vbuf.slice(..));
                    spass.set_index_buffer(mch.ibuf.slice(..), wgpu::IndexFormat::Uint32);
                    spass.draw_indexed(0..mch.index_count, 0, 0..1);
                }
            }
            for &(ebid, e_off, first_i, cnt_i) in &body_entity_ranges {
                if ebid == sh_bid {
                    spass.set_bind_group(1, &self.model_bg, &[e_off]);
                    spass.set_vertex_buffer(0, self.entity_vbuf.slice(..));
                    spass.set_index_buffer(self.entity_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                    spass.draw_indexed(first_i..(first_i + cnt_i), 0, 0..1);
                }
            }
        }

        let mut total_chunks_drawn = 0usize;
        let mut total_chunks_culled = 0usize;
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
            if let Some((sun_off, _)) = sun_draw {
                rpass.set_pipeline(&self.sun_pipeline);
                rpass.set_bind_group(0, &self.frame_bg, &[]);
                rpass.set_bind_group(1, &self.model_bg, &[sun_off]);
                rpass.set_vertex_buffer(0, self.sphere_vbuf.slice(..));
                rpass.set_index_buffer(self.sphere_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                rpass.draw_indexed(0..self.sphere_index_count, 0, 0..1);
            }

            // 3. Planet voxel chunks (2-level Macro-Chunk / Fine-Chunk streaming + frustum culling), props & entities
            rpass.set_pipeline(&self.voxel_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            rpass.set_bind_group(2, &self.shadow_sample_bg, &[]);
            for (body_id, mod_off, rel, body_q) in body_voxel_draws {
                rpass.set_bind_group(1, &self.model_bg, &[mod_off]);
                for (&(bid, mc), mch) in &self.macro_chunks {
                    if bid != body_id {
                        continue;
                    }
                    if self.fine_ready_macros.contains(&(bid, mc)) {
                        for dz in 0..MACRO_CHUNK_SPAN {
                            for dy in 0..MACRO_CHUNK_SPAN {
                                for dx in 0..MACRO_CHUNK_SPAN {
                                    let cc = mc * MACRO_CHUNK_SPAN + IVec3::new(dx, dy, dz);
                                    if let Some(ch) = self.chunks.get(&(bid, cc)) {
                                        if ch.index_count == 0 {
                                            continue;
                                        }
                                        let chunk_rel = rel + body_q * ch.local_center;
                                        if !sphere_in_frustum(&frustum, chunk_rel, ch.bounding_radius) {
                                            total_chunks_culled += 1;
                                            continue;
                                        }
                                        rpass.set_vertex_buffer(0, ch.vbuf.slice(..));
                                        rpass.set_index_buffer(ch.ibuf.slice(..), wgpu::IndexFormat::Uint32);
                                        rpass.draw_indexed(0..ch.index_count, 0, 0..1);
                                        total_chunks_drawn += 1;
                                        total_tris += (ch.index_count as u64) / 3;
                                    }
                                }
                            }
                        }
                    } else if mch.index_count > 0 {
                        let m_rel = rel + body_q * mch.local_center;
                        if !sphere_in_frustum(&frustum, m_rel, mch.bounding_radius) {
                            total_chunks_culled += 1;
                            continue;
                        }
                        rpass.set_vertex_buffer(0, mch.vbuf.slice(..));
                        rpass.set_index_buffer(mch.ibuf.slice(..), wgpu::IndexFormat::Uint32);
                        rpass.draw_indexed(0..mch.index_count, 0, 0..1);
                        total_chunks_drawn += 1;
                        total_tris += (mch.index_count as u64) / 3;
                    }
                }
            }
            for mod_off in prop_draws {
                rpass.set_bind_group(1, &self.model_bg, &[mod_off]);
                rpass.set_vertex_buffer(0, self.cube_vbuf.slice(..));
                rpass.set_index_buffer(self.cube_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                rpass.draw_indexed(0..self.cube_index_count, 0, 0..1);
                total_tris += 12;
            }
            if !body_entity_ranges.is_empty() {
                rpass.set_vertex_buffer(0, self.entity_vbuf.slice(..));
                rpass.set_index_buffer(self.entity_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                for (_, mod_off, first_i, cnt_i) in body_entity_ranges {
                    rpass.set_bind_group(1, &self.model_bg, &[mod_off]);
                    rpass.draw_indexed(first_i..(first_i + cnt_i), 0, 0..1);
                    total_tris += (cnt_i as u64) / 3;
                }
            }

            // 4. Translucent ocean shells
            rpass.set_pipeline(&self.water_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            rpass.set_vertex_buffer(0, self.sphere_vbuf.slice(..));
            rpass.set_index_buffer(self.sphere_ibuf.slice(..), wgpu::IndexFormat::Uint32);
            for w_off in water_draws {
                rpass.set_bind_group(1, &self.model_bg, &[w_off]);
                rpass.draw_indexed(0..self.sphere_index_count, 0, 0..1);
            }

            // 5. Volumetric Atmosphere halos & solar corona
            rpass.set_pipeline(&self.atmo_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            for a_off in atmo_draws {
                rpass.set_bind_group(1, &self.model_bg, &[a_off]);
                rpass.draw_indexed(0..self.sphere_index_count, 0, 0..1);
            }

            // 6. Orbital paths & voxel cursor wireframe
            if line_count >= 2 {
                rpass.set_pipeline(&self.lines_pipeline);
                rpass.set_bind_group(0, &self.frame_bg, &[]);
                rpass.set_vertex_buffer(0, self.lines_vbuf.slice(..));
                rpass.draw(0..line_count as u32, 0..1);
            }

            // 7. Particle VFX billboards
            if particle_idx_count > 0 {
                rpass.set_pipeline(&self.particle_pipeline);
                rpass.set_bind_group(0, &self.frame_bg, &[]);
                rpass.set_vertex_buffer(0, self.particle_vbuf.slice(..));
                rpass.set_index_buffer(self.particle_ibuf.slice(..), wgpu::IndexFormat::Uint32);
                rpass.draw_indexed(0..particle_idx_count, 0, 0..1);
            }
        }

        self.last_rendered_chunks = total_chunks_drawn;
        self.last_culled_chunks = total_chunks_culled;
        self.last_rendered_triangles = total_tris;

        // 7. Overlay egui pass
        if let (Some(ctx), Some((prims, tex_delta))) = (egui_ctx, egui_shapes) {
            for (id, delta) in &tex_delta.set {
                self.egui_renderer.update_texture(&self.device, &self.queue, *id, delta);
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
        hovered_hit: Option<&RaycastResult>,
        selected_entity: Option<&PickedEntity>,
        dig_mode: bool,
        fine_budget: usize,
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
            selected_entity,
            dig_mode,
            fine_budget,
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
        hovered_hit: Option<&RaycastResult>,
        selected_entity: Option<&PickedEntity>,
        dig_mode: bool,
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
            selected_entity,
            dig_mode,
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
