#[cfg(not(target_arch = "wasm32"))]
use std::path::PathBuf;

#[cfg(not(target_arch = "wasm32"))]
use glam::{DQuat, DVec3};
#[cfg(not(target_arch = "wasm32"))]
use simfish::camera::{CameraController, CameraMode};
#[cfg(not(target_arch = "wasm32"))]
use simfish::render::GpuRenderer;
#[cfg(not(target_arch = "wasm32"))]
use simfish::sim::solar_system::{BombKind, SolarSystem, SurfaceHit};
#[cfg(not(target_arch = "wasm32"))]
use simfish::sim::world_config::WorldGenConfig;
#[cfg(not(target_arch = "wasm32"))]
use simfish::ui::{apply_simfish_theme, draw_ui, SandboxTool, UiState};

#[cfg(not(target_arch = "wasm32"))]
fn render_screenshot_frame(
    renderer: &mut GpuRenderer,
    egui_ctx: &egui::Context,
    ui_state: &mut UiState,
    system: &mut SolarSystem,
    camera: &CameraController,
    hovered: Option<&SurfaceHit>,
    width: u32,
    height: u32,
    out_path: &std::path::Path,
) {
    renderer.resize(width, height);
    ui_state.last_rendered_patches = renderer.last_rendered_patches;
    ui_state.last_culled_patches = renderer.last_culled_patches;
    ui_state.last_rendered_tris = renderer.last_rendered_triangles;

    let raw = egui::RawInput {
        screen_rect: Some(egui::Rect::from_min_size(
            egui::Pos2::ZERO,
            egui::vec2(width as f32, height as f32),
        )),
        ..Default::default()
    };
    let mut out = egui::FullOutput::default();
    for pass in 0..3 {
        let mut r = raw.clone();
        r.time = Some(pass as f64 * 0.25);
        out = egui_ctx.run(r, |ctx| {
            let _ = draw_ui(ctx, ui_state, system, camera, hovered);
        });
        if pass < 2 {
            for (id, delta) in &out.textures_delta.set {
                renderer
                    .egui_renderer
                    .update_texture(&renderer.device, &renderer.queue, *id, delta);
            }
            for id in &out.textures_delta.free {
                renderer.egui_renderer.free_texture(id);
            }
        }
    }
    let prims = egui_ctx.tessellate(out.shapes, out.pixels_per_point);
    let reticle_r = ui_state.reticle_radius_m(system, hovered);
    renderer
        .render_to_png(
            out_path,
            system,
            camera,
            hovered,
            reticle_r,
            egui_ctx,
            (prims, out.textures_delta),
        )
        .expect("Failed to save screenshot PNG");
    println!("[SCREENSHOT] Saved {}", out_path.display());
}

#[cfg(not(target_arch = "wasm32"))]
fn run_screenshot_suite(out_dir: PathBuf) {
    std::fs::create_dir_all(&out_dir).expect("Create output directory");
    let mut renderer = pollster::block_on(GpuRenderer::new_headless(1280, 720));
    let egui_ctx = egui::Context::default();
    apply_simfish_theme(&egui_ctx);

    let cfg = WorldGenConfig::default();
    let mut system = SolarSystem::new(cfg.clone());
    system.step(10.0);
    let mut camera = CameraController::new();
    let mut ui_state = UiState::new(cfg.clone());

    // 1. Solar System Overview
    camera.mode = CameraMode::FreeRoam6Dof;
    let sun_target = DVec3::new(380.0, 0.0, 40.0);
    let eye1 = DVec3::new(520.0, 920.0, 2100.0);
    let fwd1 = (sun_target - eye1).normalize();
    let right1 = fwd1.cross(DVec3::Y).normalize();
    let up1 = right1.cross(fwd1).normalize();
    camera.pos = eye1;
    camera.orient = DQuat::from_mat3(&glam::DMat3::from_cols(right1, up1, -fwd1)).normalize();
    camera.update(0.0, &Default::default(), &system);
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        None,
        1280,
        720,
        &out_dir.join("solar_overview.png"),
    );

    // 2. Smooth Cube-Sphere Terra Minor Closeup
    camera.focus_on_body(2, &system);
    camera.orbit_distance = 225.0;
    let sun_dir = (system.bodies[0].pos - system.bodies[2].pos).normalize();
    let look_from = (sun_dir * 0.76 + DVec3::Y * 0.48 + DVec3::Z * 0.42).normalize();
    let right2 = DVec3::Y.cross(look_from).normalize();
    let up2 = look_from.cross(right2).normalize();
    camera.orbit_rot = DQuat::from_mat3(&glam::DMat3::from_cols(right2, up2, look_from)).normalize();
    camera.sync_orbit_pose(&system);
    camera.update(0.0, &Default::default(), &system);
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        None,
        1280,
        720,
        &out_dir.join("terra_smooth_closeup.png"),
    );

    // 2b. Deep Close-Up Zoom onto Terra Minor surface (~18m above mountain ridge)
    camera.orbit_distance = 114.0;
    camera.sync_orbit_pose(&system);
    camera.update(0.0, &Default::default(), &system);
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        None,
        1280,
        720,
        &out_dir.join("terra_surface_zoom.png"),
    );
    camera.orbit_distance = 225.0;
    camera.sync_orbit_pose(&system);
    camera.update(0.0, &Default::default(), &system);

    // 3. Giant Bomb Crater + Shockwave Ring + Molten Lava + Ejecta
    ui_state.active_tool = SandboxTool::GiantBomb;
    let hit_local_dir = system.bodies[2].world_to_local_dir(look_from);
    system.detonate_bomb(2, hit_local_dir, BombKind::GiantPlanetCracker);
    system.step(0.65);
    camera.sync_orbit_pose(&system);
    camera.update(0.0, &Default::default(), &system);
    let (r_orig, r_dir) = camera.screen_ray([640.0, 360.0], [1280.0, 720.0]);
    let hover = system.raycast_planets(r_orig, r_dir, 3500.0);
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        hover.as_ref(),
        1280,
        720,
        &out_dir.join("giant_bomb_crater.png"),
    );

    // 4a. Mid-Collision: Theia actively crushing into Terra Minor while both planets are alive!
    let theia_id = system.spawn_collision_scenario().expect("Spawn Theia");
    for _ in 0..160 {
        system.step(0.08);
        let theia_colliding = system
            .bodies
            .iter()
            .find(|b| b.id == theia_id)
            .map_or(false, |b| b.alive && b.colliding_timer > 0.35);
        if theia_colliding {
            camera.focus_on_body(2, &system);
            camera.orbit_distance = 285.0;
            camera.sync_orbit_pose(&system);
            camera.update(0.0, &Default::default(), &system);
            ui_state.active_tool = SandboxTool::Inspect;
            render_screenshot_frame(
                &mut renderer,
                &egui_ctx,
                &mut ui_state,
                &mut system,
                &camera,
                None,
                1280,
                720,
                &out_dir.join("planet_mid_collision.png"),
            );
            break;
        }
    }

    // 4b. Post-shatter Debris Ring around molten Terra Minor
    for _ in 0..70 {
        system.step(0.08);
    }
    camera.focus_on_body(2, &system);
    camera.orbit_distance = 310.0;
    camera.sync_orbit_pose(&system);
    camera.update(0.0, &Default::default(), &system);
    ui_state.active_tool = SandboxTool::Inspect;
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        None,
        1280,
        720,
        &out_dir.join("planet_collision.png"),
    );

    // 5. Mobile 390x844 Viewport
    ui_state.touch_mode = true;
    ui_state.show_inspector = false;
    camera.focus_on_body(2, &system);
    camera.orbit_distance = 250.0;
    camera.sync_orbit_pose(&system);
    camera.update(0.0, &Default::default(), &system);
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        None,
        390,
        844,
        &out_dir.join("mobile_360.png"),
    );
}

#[cfg(not(target_arch = "wasm32"))]
fn main() {
    env_logger::init();
    let args: Vec<String> = std::env::args().collect();
    if let Some(pos) = args.iter().position(|a| a == "--screenshot-suite") {
        let out_dir = args
            .get(pos + 1)
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("build/screenshots"));
        run_screenshot_suite(out_dir);
        return;
    }
    simfish::app::run_native();
}

#[cfg(target_arch = "wasm32")]
fn main() {}
