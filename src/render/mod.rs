pub mod mesh_gen;
pub mod shaders;

use std::collections::HashMap;
use std::sync::Arc;

use bytemuck::{Pod, Zeroable};
use glam::{IVec3, Mat4, Vec3};
use wgpu::util::DeviceExt;
use winit::window::Window;

use crate::camera::CameraController;
use crate::render::mesh_gen::{
    append_voxel_cursor, build_body_entities_mesh, build_unit_cube_voxel_mesh, build_uv_sphere,
    LineVertex, SphereVertex,
};
use crate::sim::solar_system::{BodyKind, PickedEntity, RaycastResult, SolarSystem};
use crate::voxel::mesher::{mesh_chunk, VoxelVertex};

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

    sky_pipeline: wgpu::RenderPipeline,
    voxel_pipeline: wgpu::RenderPipeline,
    sun_pipeline: wgpu::RenderPipeline,
    water_pipeline: wgpu::RenderPipeline,
    atmo_pipeline: wgpu::RenderPipeline,
    lines_pipeline: wgpu::RenderPipeline,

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

    chunks: HashMap<(usize, IVec3), ChunkGpu>,
    pub egui_renderer: egui_wgpu::Renderer,
    pub last_rendered_chunks: usize,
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
        let voxel_pipeline = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("Voxel Pipeline"),
            layout: Some(&layout_frame_model),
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

        let (sv, si) = build_uv_sphere(28, 44);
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

        let entity_vcap = 16_384;
        let entity_icap = 24_576;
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
            sky_pipeline,
            voxel_pipeline,
            sun_pipeline,
            water_pipeline,
            atmo_pipeline,
            lines_pipeline,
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
            chunks: HashMap::new(),
            egui_renderer,
            last_rendered_chunks: 0,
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
    }

    pub fn sync_dirty_chunks(&mut self, system: &mut SolarSystem) {
        for body in &mut system.bodies {
            let body_id = body.id;
            let Some(vol) = body.voxel_volume.as_mut() else {
                continue;
            };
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
                    continue;
                }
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
                self.chunks.insert(
                    (body_id, coord),
                    ChunkGpu {
                        vbuf,
                        ibuf,
                        index_count: idx.len() as u32,
                    },
                );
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
        egui_ctx: Option<&egui::Context>,
        egui_shapes: Option<(Vec<egui::epaint::ClippedPrimitive>, egui::TexturesDelta)>,
    ) -> Result<(), String> {
        self.sync_dirty_chunks(system);

        let w = self.config.width.max(1) as f32;
        let h = self.config.height.max(1) as f32;
        let aspect = w / h;

        let cam_fwd = (-(camera.orient * glam::DVec3::Z)).as_vec3();
        let cam_up = (camera.orient * glam::DVec3::Y).as_vec3();
        let view = Mat4::look_to_rh(Vec3::ZERO, cam_fwd, cam_up);
        let proj = Mat4::perspective_rh(camera.fov_rad, aspect, 0.25, 3200.0);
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
        let mut body_voxel_draws: Vec<(usize, u32)> = Vec::new();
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

            let m = ModelUniform {
                model_rel: (Mat4::from_translation(rel) * Mat4::from_quat(body.rot.as_quat()))
                    .to_cols_array_2d(),
                sun_to_body: [sun_dir.x, sun_dir.y, sun_dir.z, 0.0],
                atmo_tint: body.atmosphere_color,
            };
            body_voxel_draws.push((body.id, push_model(&mut model_bytes, &m, self.model_stride)));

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

                let atmo_r = (body.base_radius_m + 3.2).max(vol.peak_radius_m + 1.4);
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

        // Batch planet-local articulated colonists & structures per body
        let mut all_ev: Vec<VoxelVertex> = Vec::with_capacity(2048);
        let mut all_ei: Vec<u32> = Vec::with_capacity(3072);
        let mut body_entity_ranges: Vec<(u32, u32, u32)> = Vec::new(); // (mod_off, first_idx, idx_count)
        for &(body_id, mod_off) in &body_voxel_draws {
            let (ev, ei) = build_body_entities_mesh(system, body_id, selected_entity);
            if ei.is_empty() {
                continue;
            }
            let v_base = all_ev.len() as u32;
            let i_start = all_ei.len() as u32;
            all_ev.extend_from_slice(&ev);
            all_ei.extend(ei.into_iter().map(|ix| ix + v_base));
            body_entity_ranges.push((mod_off, i_start, all_ei.len() as u32 - i_start));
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

        let mut encoder = self
            .device
            .create_command_encoder(&wgpu::CommandEncoderDescriptor {
                label: Some("Main Frame Encoder"),
            });

        let mut total_chunks_drawn = 0usize;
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

            // 3. Planet voxel chunks & dynamic gravity debris props
            rpass.set_pipeline(&self.voxel_pipeline);
            rpass.set_bind_group(0, &self.frame_bg, &[]);
            for (body_id, mod_off) in body_voxel_draws {
                rpass.set_bind_group(1, &self.model_bg, &[mod_off]);
                for (&(bid, _), ch) in &self.chunks {
                    if bid == body_id && ch.index_count > 0 {
                        rpass.set_vertex_buffer(0, ch.vbuf.slice(..));
                        rpass.set_index_buffer(ch.ibuf.slice(..), wgpu::IndexFormat::Uint32);
                        rpass.draw_indexed(0..ch.index_count, 0, 0..1);
                        total_chunks_drawn += 1;
                        total_tris += (ch.index_count as u64) / 3;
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
                for (mod_off, first_i, cnt_i) in body_entity_ranges {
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

            // 5. Atmosphere halos & solar corona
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
        }

        self.last_rendered_chunks = total_chunks_drawn;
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
