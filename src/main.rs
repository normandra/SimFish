#[cfg(not(target_arch = "wasm32"))]
use std::path::PathBuf;

#[cfg(not(target_arch = "wasm32"))]
use glam::{DQuat, DVec3, IVec3};
#[cfg(not(target_arch = "wasm32"))]
use simfish::camera::{CameraController, CameraMode};
#[cfg(not(target_arch = "wasm32"))]
use simfish::render::GpuRenderer;
#[cfg(not(target_arch = "wasm32"))]
use simfish::sim::solar_system::{PickedEntity, RaycastResult, SolarSystem};
#[cfg(not(target_arch = "wasm32"))]
use simfish::sim::world_config::{StartEra, WorldGenConfig};
#[cfg(not(target_arch = "wasm32"))]
use simfish::ui::{apply_simfish_theme, draw_ui, SocietyTab, UiState};

#[cfg(not(target_arch = "wasm32"))]
fn render_screenshot_frame(
    renderer: &mut GpuRenderer,
    egui_ctx: &egui::Context,
    ui_state: &mut UiState,
    system: &mut SolarSystem,
    camera: &CameraController,
    hovered: Option<&RaycastResult>,
    width: u32,
    height: u32,
    out_path: &std::path::Path,
) {
    renderer.resize(width, height);
    ui_state.last_chunks_drawn = renderer.last_rendered_chunks;
    ui_state.last_chunks_culled = renderer.last_culled_chunks;
    ui_state.last_tris_drawn = renderer.last_rendered_triangles;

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
    renderer
        .render_to_png(
            out_path,
            system,
            camera,
            hovered,
            ui_state.selected_entity.as_ref(),
            ui_state.dig_mode,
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
    system.step(12.0); // Advance orbits slightly so trails populate cleanly
    let mut camera = CameraController::new();
    let mut ui_state = UiState::new(cfg.clone());

    // 1. Solar System Overview (Helios Sun, Dune, Terra Minor, Ember moon, Rime + orbit tracks)
    camera.mode = CameraMode::FreeRoam6Dof;
    let sun_target = DVec3::new(480.0, 0.0, 40.0);
    let eye1 = DVec3::new(560.0, 820.0, 1850.0);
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
        &out_dir.join("rust_solar_overview.png"),
    );

    // 2. Terra Minor Whole-Planet Orbital View (Macro-Voxel Continents, Snowy Ranges, Oceans, Forests)
    camera.focus_on_body(2, &system);
    camera.orbit_distance = 205.0;
    let sun_dir = (system.bodies[0].pos - system.bodies[2].pos).normalize();
    let look_from = (sun_dir * 0.72 + DVec3::Y * 0.56 + DVec3::Z * 0.40).normalize();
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
        &out_dir.join("rust_terra_closeup.png"),
    );

    // 3. Free-Roam 6-DOF + Dig Mode Stepped Quarry + Glowing Voxel Cursor (streamed fine 0.28m chunks)
    camera.toggle_mode(&system);
    ui_state.dig_mode = true;
    let terra_surf = system.bodies[2]
        .voxel_volume
        .as_ref()
        .map_or(92.0, |v| {
            v.surface_radius_at_dir(system.bodies[2].world_to_local_dir(look_from)) as f64
        });
    camera.pos = system.bodies[2].pos + look_from * (terra_surf + 12.0);
    camera.update(0.0, &Default::default(), &system);
    // Raycast from screen center onto sunlit Terra Minor surface and dig a 3-voxel shaft
    let (orig, dir) = camera.screen_ray([640.0, 360.0], [1280.0, 720.0]);
    if let Some(first_hit) = system.raycast_planets(orig, dir, 420.0) {
        let b_id = first_hit.body_id;
        let base_c = first_hit.hit.coord;
        let _ = system.dig_voxel(b_id, base_c, first_hit.hit.normal);
        let _ = system.dig_voxel(b_id, base_c + IVec3::new(1, 0, 0), first_hit.hit.normal);
        let _ = system.dig_voxel(b_id, base_c - first_hit.hit.normal, first_hit.hit.normal);
    }
    // Step 0.25s so bouncy physics debris chunks appear in flight!
    system.step(0.25);
    camera.pos = system.bodies[2].pos + look_from * (terra_surf + 11.5);
    camera.update(0.0, &Default::default(), &system);
    let (orig2, dir2) = camera.screen_ray([640.0, 360.0], [1280.0, 720.0]);
    let hover = system.raycast_planets(orig2, dir2, 420.0);
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        hover.as_ref(),
        1280,
        720,
        &out_dir.join("rust_freeroam_dug.png"),
    );

    // 4. Mobile 360x640 Free-Roam Touch Controls (thumbstick + thruster pad)
    ui_state.touch_mode = true;
    ui_state.dig_mode = false;
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        hover.as_ref(),
        360,
        640,
        &out_dir.join("rust_mobile_360.png"),
    );

    // 5. Mobile 360x640 Planet Orbit + Dig Mode (Break/Place toggle + zoom +/-)
    camera.toggle_mode(&system);
    camera.orbit_distance = 128.0;
    camera.sync_orbit_pose(&system);
    camera.update(0.0, &Default::default(), &system);
    ui_state.dig_mode = true;
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui_state,
        &mut system,
        &camera,
        hover.as_ref(),
        360,
        640,
        &out_dir.join("rust_mobile_dig_360.png"),
    );

    // 6. Settled Colony Close-Up with Colonists, Hearth, Shelter & Inspector Card
    let mut cfg6 = WorldGenConfig::default();
    cfg6.start_era = StartEra::Settled;
    let mut sys6 = SolarSystem::new(cfg6.clone());
    for _ in 0..80 {
        sys6.step(0.15);
    }
    renderer.clear_chunks();
    let mut ui6 = UiState::new(cfg6);
    ui6.selected_entity = sys6.colonists.first().map(|c| PickedEntity::Colonist(c.id));
    let mut cam6 = CameraController::new();
    if let Some(c0) = sys6.colonists.first() {
        cam6.focus_on_colonist(c0.id, &sys6);
        let wp_dir = (sys6.bodies[c0.body_id].rot * c0.local_up().as_dvec3()).normalize();
        let sun_dir6 = (sys6.bodies[0].pos - sys6.bodies[c0.body_id].pos).normalize();
        let tangent6 = (sun_dir6 - wp_dir * sun_dir6.dot(wp_dir))
            .try_normalize()
            .unwrap_or_else(|| {
                let ref_v = if wp_dir.y.abs() > 0.9 { DVec3::X } else { DVec3::Y };
                wp_dir.cross(ref_v).normalize()
            });
        let side6 = wp_dir.cross(tangent6).normalize();
        let look_from6 = (wp_dir * 0.42 + tangent6 * 0.80 + side6 * 0.42).normalize();
        let right6 = wp_dir.cross(look_from6).normalize();
        let up6 = look_from6.cross(right6).normalize();
        cam6.orbit_rot = DQuat::from_mat3(&glam::DMat3::from_cols(right6, up6, look_from6)).normalize();
        cam6.orbit_distance = 12.0;
        cam6.sync_orbit_pose(&sys6);
        cam6.update(0.0, &Default::default(), &sys6);
    }
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui6,
        &mut sys6,
        &cam6,
        None,
        1280,
        720,
        &out_dir.join("rust_colony_closeup.png"),
    );

    // 7. History Chronicle + Family Tree Drawer View
    ui6.show_history_drawer = true;
    ui6.show_colony_drawer = true;
    ui6.society_tab = SocietyTab::FamilyTree;
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui6,
        &mut sys6,
        &cam6,
        None,
        1280,
        720,
        &out_dir.join("rust_history_tree.png"),
    );

    // 8. Zoomed-Out Macro-Voxel Planet LOD Check (620m distance from Terra Minor + Ember)
    renderer.clear_chunks();
    let mut cam8 = CameraController::new();
    cam8.focus_on_body(2, &system);
    cam8.orbit_rot = camera.orbit_rot;
    cam8.orbit_distance = 620.0;
    cam8.sync_orbit_pose(&system);
    cam8.update(0.0, &Default::default(), &system);
    let mut ui8 = UiState::new(cfg.clone());
    render_screenshot_frame(
        &mut renderer,
        &egui_ctx,
        &mut ui8,
        &mut system,
        &cam8,
        None,
        1280,
        720,
        &out_dir.join("rust_zoomed_out_lod.png"),
    );

    // 9. Human Possession Third-Person View + Reworked Grouped HUD & Action Dock
    if let Some(c0_id) = sys6.colonists.first().map(|c| c.id) {
        renderer.clear_chunks();
        sys6.possess_colonist(c0_id);
        let _ = sys6.perform_possessed_action(simfish::sim::solar_system::PlayerAction::Work);
        if sys6.colonists.len() > 1 {
            let p0 = sys6.colonists[0].local_pos;
            sys6.colonists[1].local_pos = p0;
            let _ = sys6.perform_possessed_action(simfish::sim::solar_system::PlayerAction::Chat(Some(
                "Gather timber by the meadow!".to_string(),
            )));
        }
        let mut cam9 = CameraController::new();
        cam9.focus_possessed_colonist(c0_id, &sys6);
        cam9.update(0.0, &Default::default(), &sys6);
        let mut ui9 = UiState::new(cfg);
        ui9.selected_entity = Some(PickedEntity::Colonist(c0_id));
        render_screenshot_frame(
            &mut renderer,
            &egui_ctx,
            &mut ui9,
            &mut sys6,
            &cam9,
            None,
            1280,
            720,
            &out_dir.join("rust_possession_hud.png"),
        );
    }
}

#[cfg(not(target_arch = "wasm32"))]
fn main() {
    env_logger::init();
    let args: Vec<String> = std::env::args().collect();
    if let Some(pos) = args.iter().position(|a| a == "--screenshot-suite") {
        let dir = args
            .get(pos + 1)
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("build/screenshots"));
        run_screenshot_suite(dir);
        return;
    }
    simfish::app::run_native();
}

#[cfg(target_arch = "wasm32")]
fn main() {}
