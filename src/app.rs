use std::collections::HashSet;
use std::sync::Arc;

use winit::application::ApplicationHandler;
use winit::dpi::PhysicalSize;
use winit::event::{ElementState, MouseButton, MouseScrollDelta, WindowEvent};
use winit::event_loop::{ActiveEventLoop, EventLoop};
use winit::keyboard::{KeyCode, PhysicalKey};
use winit::window::{Window, WindowId};

use crate::camera::touch::TouchTracker;
use crate::camera::{CameraController, CameraInput, CameraMode};
use crate::render::GpuRenderer;
use crate::sim::solar_system::{PickedEntity, PlayerAction, RaycastResult, SolarSystem};
#[cfg(target_arch = "wasm32")]
use crate::sim::world_config::DetailLevel;
use crate::sim::world_config::WorldGenConfig;
use crate::ui::{apply_simfish_theme, draw_ui, TouchDigAction, UiCommand, UiState};

#[cfg(not(target_arch = "wasm32"))]
use std::time::Instant;
#[cfg(target_arch = "wasm32")]
use instant::Instant;
#[cfg(target_arch = "wasm32")]
use std::cell::RefCell;
#[cfg(target_arch = "wasm32")]
use std::rc::Rc;

#[cfg(target_arch = "wasm32")]
#[derive(Clone, Copy, Debug)]
struct DomTouch {
    id: u64,
    phase: winit::event::TouchPhase,
    logical_pos: [f32; 2],
    remaining_touches: u32,
    is_fresh_gesture: bool,
}

pub struct SimAppState {
    pub window: Arc<Window>,
    pub renderer: GpuRenderer,
    pub egui_ctx: egui::Context,
    pub egui_winit: egui_winit::State,
    pub system: SolarSystem,
    pub camera: CameraController,
    pub ui_state: UiState,
    pub keys: HashSet<KeyCode>,
    pub mouse_pos: [f32; 2],
    pub prev_mouse_pos: Option<[f32; 2]>,
    pub right_dragging: bool,
    pub left_dragging: bool,
    pub left_press_pos: Option<[f32; 2]>,
    pub scroll_accum: f32,
    pub touch_tracker: TouchTracker,
    pub last_touch_time: Option<Instant>,
    pub pending_egui_events: Vec<egui::Event>,
    #[cfg(target_arch = "wasm32")]
    dom_touches: Rc<RefCell<Vec<DomTouch>>>,
    pub hovered_hit: Option<RaycastResult>,
    pub last_frame: Instant,
}

#[cfg(target_arch = "wasm32")]
fn attach_dom_touch_bridge(queue: Rc<RefCell<Vec<DomTouch>>>) {
    use wasm_bindgen::closure::Closure;
    use wasm_bindgen::JsCast;
    use winit::event::TouchPhase;

    let Some(win) = web_sys::window() else {
        return;
    };
    let Some(doc) = win.document() else {
        return;
    };
    let Some(el) = doc.get_element_by_id("simfish-canvas") else {
        return;
    };
    let Ok(target) = el.clone().dyn_into::<web_sys::EventTarget>() else {
        return;
    };

    let opts = web_sys::AddEventListenerOptions::new();
    opts.set_passive(false);

    for (ev_name, phase) in [
        ("touchstart", TouchPhase::Started),
        ("touchmove", TouchPhase::Moved),
        ("touchend", TouchPhase::Ended),
        ("touchcancel", TouchPhase::Cancelled),
    ] {
        let q = queue.clone();
        let canvas_el = el.clone();
        let cb = Closure::<dyn FnMut(web_sys::TouchEvent)>::new(move |ev: web_sys::TouchEvent| {
            ev.prevent_default();
            let rect = canvas_el.get_bounding_client_rect();
            let touches = ev.changed_touches();
            let active_len = ev.touches().length();
            let changed_len = touches.length();
            let Ok(mut dst) = q.try_borrow_mut() else {
                return;
            };
            for i in 0..changed_len {
                if let Some(t) = touches.item(i) {
                    let lx = (t.client_x() as f64 - rect.left()) as f32;
                    let ly = (t.client_y() as f64 - rect.top()) as f32;
                    dst.push(DomTouch {
                        id: t.identifier() as u64,
                        phase,
                        logical_pos: [lx, ly],
                        remaining_touches: active_len,
                        is_fresh_gesture: phase == TouchPhase::Started
                            && active_len == changed_len
                            && i == 0,
                    });
                }
            }
        });
        let _ = target.add_event_listener_with_callback_and_add_event_listener_options(
            ev_name,
            cb.as_ref().unchecked_ref(),
            &opts,
        );
        cb.forget();
    }
}

#[cfg(target_arch = "wasm32")]
fn canvas_css_width() -> Option<f32> {
    let win = web_sys::window()?;
    let doc = win.document()?;
    let el = doc.get_element_by_id("simfish-canvas")?;
    let w = el.get_bounding_client_rect().width() as f32;
    (w > 1.0).then_some(w)
}

#[cfg(target_arch = "wasm32")]
fn detect_web_mobile() -> bool {
    if let Some(win) = web_sys::window() {
        let narrow = win
            .inner_width()
            .ok()
            .and_then(|v| v.as_f64())
            .map_or(false, |w| w < 820.0);
        let has_touch = win.navigator().max_touch_points() > 0;
        return narrow || has_touch;
    }
    false
}

#[cfg(target_arch = "wasm32")]
fn notify_web_ready() {
    if let Some(win) = web_sys::window() {
        if let Ok(val) = js_sys::Reflect::get(&win, &wasm_bindgen::JsValue::from_str("__simfishReady")) {
            if let Ok(func) = wasm_bindgen::JsCast::dyn_into::<js_sys::Function>(val) {
                let _ = func.call0(&win);
            }
        }
    }
}

impl SimAppState {
    pub async fn new(window: Arc<Window>) -> Self {
        let sz = window.inner_size();
        let w = sz.width.max(1);
        let h = sz.height.max(1);
        let renderer = GpuRenderer::new_with_window(window.clone(), w, h).await;

        let egui_ctx = egui::Context::default();
        apply_simfish_theme(&egui_ctx);
        let egui_winit = egui_winit::State::new(
            egui_ctx.clone(),
            egui::ViewportId::ROOT,
            &window,
            Some(window.scale_factor() as f32),
            None,
            None,
        );

        #[allow(unused_mut)]
        let mut cfg = WorldGenConfig::default();
        #[allow(unused_assignments, unused_mut)]
        let mut is_mobile_touch = false;
        #[cfg(target_arch = "wasm32")]
        let dom_touches = Rc::new(RefCell::new(Vec::new()));
        #[cfg(target_arch = "wasm32")]
        {
            is_mobile_touch = detect_web_mobile();
            if is_mobile_touch {
                cfg.detail = DetailLevel::Compact;
            }
            attach_dom_touch_bridge(dom_touches.clone());
            notify_web_ready();
        }

        let system = SolarSystem::new(cfg.clone());
        let mut camera = CameraController::new();
        camera.focus_on_body(2, &system);
        let mut ui_state = UiState::new(cfg);
        ui_state.touch_mode = is_mobile_touch;

        Self {
            window,
            renderer,
            egui_ctx,
            egui_winit,
            system,
            camera,
            ui_state,
            keys: HashSet::new(),
            mouse_pos: [w as f32 * 0.5, h as f32 * 0.5],
            prev_mouse_pos: None,
            right_dragging: false,
            left_dragging: false,
            left_press_pos: None,
            scroll_accum: 0.0,
            touch_tracker: TouchTracker::new(),
            last_touch_time: None,
            pending_egui_events: Vec::new(),
            #[cfg(target_arch = "wasm32")]
            dom_touches,
            hovered_hit: None,
            last_frame: Instant::now(),
        }
    }

    fn process_touch(
        &mut self,
        id: u64,
        phase: winit::event::TouchPhase,
        logical_pos: [f32; 2],
    ) {
        use winit::event::TouchPhase;

        self.ui_state.touch_mode = true;
        self.last_touch_time = Some(Instant::now());

        let pt_pos = egui::pos2(logical_pos[0], logical_pos[1]);
        let over_ui = match phase {
            TouchPhase::Started => {
                // Only fresh geometric layer hit-testing determines UI ownership — never
                // stale egui_resp.consumed / is_pointer_over_area() from a previous tap.
                self.egui_ctx.layer_id_at(pt_pos).is_some()
            }
            TouchPhase::Moved | TouchPhase::Ended | TouchPhase::Cancelled => {
                self.touch_tracker.is_ui_touch(id)
            }
        };

        let ppp = self.egui_ctx.pixels_per_point().max(1.0);
        if !over_ui {
            self.mouse_pos = [logical_pos[0] * ppp, logical_pos[1] * ppp];
        }

        if over_ui {
            let _ = self.touch_tracker.on_touch(id, phase, logical_pos, true);
            match phase {
                TouchPhase::Started => {
                    self.pending_egui_events.push(egui::Event::PointerMoved(pt_pos));
                    self.pending_egui_events.push(egui::Event::PointerButton {
                        pos: pt_pos,
                        button: egui::PointerButton::Primary,
                        pressed: true,
                        modifiers: egui::Modifiers::NONE,
                    });
                }
                TouchPhase::Moved => {
                    self.pending_egui_events.push(egui::Event::PointerMoved(pt_pos));
                }
                TouchPhase::Ended | TouchPhase::Cancelled => {
                    self.pending_egui_events.push(egui::Event::PointerButton {
                        pos: pt_pos,
                        button: egui::PointerButton::Primary,
                        pressed: false,
                        modifiers: egui::Modifiers::NONE,
                    });
                    self.pending_egui_events.push(egui::Event::PointerGone);
                }
            }
            return;
        }

        if let Some(tap_logical) = self.touch_tracker.on_touch(id, phase, logical_pos, false) {
            let sz = self.renderer.size;
            let vp = [sz[0] as f32, sz[1] as f32];
            let fb_tap = [tap_logical[0] * ppp, tap_logical[1] * ppp];
            let (orig, dir) = self.camera.screen_ray(fb_tap, vp);
            if self.ui_state.dig_mode {
                if let Some(hit) = self.system.raycast_planets(orig, dir, 420.0) {
                    match self.ui_state.touch_dig_action {
                        TouchDigAction::Break => {
                            if let Ok((blk, _)) = self.system.dig_voxel(
                                hit.body_id,
                                hit.hit.coord,
                                hit.hit.normal,
                            ) {
                                let c = blk.base_color();
                                self.renderer.particles.spawn_burst(
                                    hit.world_hit_pos,
                                    hit.world_normal.as_vec3(),
                                    [c[0], c[1], c[2], 0.92],
                                    8,
                                    0.18,
                                    0.75,
                                    2.4,
                                );
                            }
                        }
                        TouchDigAction::Place => {
                            let place_c = hit.hit.coord + hit.hit.normal;
                            let blk = self.system.selected_place_block;
                            let _ = self.system.place_voxel(hit.body_id, place_c, blk);
                        }
                    }
                }
            } else {
                self.ui_state.selected_entity = self.system.pick_entity(orig, dir, 420.0);
                if self.ui_state.selected_entity.is_none() {
                    self.camera.follow_colonist_id = None;
                }
            }
        }
    }

    fn apply_ui_command(&mut self, cmd: UiCommand) {
        match cmd {
            UiCommand::SetSpeed(s) => self.ui_state.sim_speed = s,
            UiCommand::FocusBody(id) => {
                self.system.release_possession();
                self.ui_state.show_chat_input = false;
                self.camera.focus_on_body(id, &self.system);
            }
            UiCommand::ToggleCameraMode => {
                self.system.release_possession();
                self.ui_state.show_chat_input = false;
                self.camera.toggle_mode(&self.system);
            }
            UiCommand::ToggleDigMode => self.ui_state.dig_mode = !self.ui_state.dig_mode,
            UiCommand::ToggleFreeRoamGravity => {
                self.camera.gravity_enabled = !self.camera.gravity_enabled
            }
            UiCommand::MatchNearestVelocity => self.camera.match_nearest_velocity(&self.system),
            UiCommand::SelectPlaceBlock(b) => self.system.selected_place_block = b,
            UiCommand::SelectEntity(sel) => {
                self.ui_state.selected_entity = sel.clone();
                if sel.is_none() {
                    self.camera.follow_colonist_id = None;
                }
            }
            UiCommand::ToggleFollowColonist(cid) => {
                self.camera.toggle_follow_colonist(cid, &self.system);
            }
            UiCommand::PossessColonist(cid) => {
                if self.system.possess_colonist(cid) {
                    self.ui_state.selected_entity = Some(PickedEntity::Colonist(cid));
                    self.ui_state.dig_mode = false;
                    self.ui_state.show_chat_input = false;
                    self.camera.focus_possessed_colonist(cid, &self.system);
                }
            }
            UiCommand::ReleasePossession => {
                self.system.release_possession();
                self.ui_state.show_chat_input = false;
                self.camera.follow_colonist_id = None;
            }
            UiCommand::PossessedAction(act) => {
                let is_attack = matches!(act, PlayerAction::Attack);
                let _ = self.system.perform_possessed_action(act);
                if let Some(pid) = self.system.possessed_colonist_id {
                    if let Some(c) = self.system.colonists.iter().find(|c| c.id == pid && c.alive) {
                        if let Some(b) = self.system.bodies.get(c.body_id) {
                            let wp = b.local_to_world_pos(c.local_pos + c.local_up() * 0.55);
                            let w_up = (b.rot * c.local_up().as_dvec3()).as_vec3();
                            let col = if is_attack {
                                [1.0, 0.35, 0.25, 0.9]
                            } else {
                                [0.35, 0.92, 0.72, 0.85]
                            };
                            self.renderer.particles.spawn_burst(wp, w_up, col, 6, 0.14, 0.65, 2.2);
                        }
                    }
                }
            }
            UiCommand::RegenerateWorld(cfg) => {
                self.system = SolarSystem::new(cfg);
                self.renderer.clear_chunks();
                self.ui_state.selected_entity = None;
                self.ui_state.show_chat_input = false;
                self.camera.focus_on_body(2, &self.system);
            }
        }
    }

    fn update_and_render(&mut self) {
        let now = Instant::now();
        let dt_real = now
            .saturating_duration_since(self.last_frame)
            .as_secs_f64()
            .clamp(0.001, 0.05);
        self.last_frame = now;

        // Ensure egui pixels_per_point matches CSS logical pixels 1:1 on wasm32
        #[cfg(target_arch = "wasm32")]
        let web_ppp = canvas_css_width()
            .map(|css_w| (self.renderer.size[0] as f32 / css_w).clamp(0.5, 6.0))
            .unwrap_or_else(|| self.egui_ctx.pixels_per_point().clamp(1.0, 6.0));
        #[cfg(target_arch = "wasm32")]
        {
            self.egui_ctx.set_pixels_per_point(web_ppp);
            let queued: Vec<DomTouch> = self
                .dom_touches
                .try_borrow_mut()
                .map(|mut q| q.drain(..).collect())
                .unwrap_or_default();
            for ev in queued {
                if ev.is_fresh_gesture {
                    self.touch_tracker.clear();
                }
                self.process_touch(ev.id, ev.phase, ev.logical_pos);
                if matches!(
                    ev.phase,
                    winit::event::TouchPhase::Ended | winit::event::TouchPhase::Cancelled
                ) && ev.remaining_touches == 0
                {
                    self.touch_tracker.clear();
                }
            }
        }

        // 1. Advance N-body orbital solar system
        let sim_dt = dt_real * (self.ui_state.sim_speed as f64);
        self.system.step(sim_dt);

        // 2. Build CameraInput from held keys + drag delta
        let mut cam_in = CameraInput::default();
        if !self.egui_ctx.wants_keyboard_input() {
            if self.keys.contains(&KeyCode::KeyW) || self.keys.contains(&KeyCode::ArrowUp) {
                cam_in.forward += 1.0;
            }
            if self.keys.contains(&KeyCode::KeyS) || self.keys.contains(&KeyCode::ArrowDown) {
                cam_in.forward -= 1.0;
            }
            if self.keys.contains(&KeyCode::KeyD) || self.keys.contains(&KeyCode::ArrowRight) {
                cam_in.right += 1.0;
            }
            if self.keys.contains(&KeyCode::KeyA) || self.keys.contains(&KeyCode::ArrowLeft) {
                cam_in.right -= 1.0;
            }
            if self.keys.contains(&KeyCode::Space) {
                cam_in.up += 1.0;
            }
            if self.keys.contains(&KeyCode::ControlLeft)
                || self.keys.contains(&KeyCode::ControlRight)
                || self.keys.contains(&KeyCode::KeyC)
            {
                cam_in.up -= 1.0;
            }
            if self.keys.contains(&KeyCode::KeyQ) {
                cam_in.roll += 1.0;
            }
            if self.keys.contains(&KeyCode::KeyE) {
                cam_in.roll -= 1.0;
            }
            cam_in.boost = self.keys.contains(&KeyCode::ShiftLeft)
                || self.keys.contains(&KeyCode::ShiftRight);
        }

        // Combine keyboard/mouse input with multi-touch gestures & virtual on-screen controls
        let touch_delta = self.touch_tracker.take_frame_delta();
        let touch_count = self.touch_tracker.active_world_touch_count();
        let touch_now = Instant::now();
        let recent_touch = self
            .last_touch_time
            .map_or(false, |t| touch_now.saturating_duration_since(t).as_secs_f32() < 0.45);

        let drag_active = (self.right_dragging || (self.left_dragging && !self.ui_state.dig_mode))
            && touch_count == 0
            && !recent_touch;
        if drag_active && !self.egui_ctx.wants_pointer_input() {
            if let Some(prev) = self.prev_mouse_pos {
                cam_in.look_delta = [self.mouse_pos[0] - prev[0], self.mouse_pos[1] - prev[1]];
            }
        }
        cam_in.look_delta[0] += touch_delta.look_delta[0];
        cam_in.look_delta[1] += touch_delta.look_delta[1];
        cam_in.forward += self.ui_state.virtual_input.forward;
        cam_in.right += self.ui_state.virtual_input.right;
        cam_in.up += self.ui_state.virtual_input.up;
        cam_in.boost |= self.ui_state.virtual_input.boost;
        cam_in.roll_delta = touch_delta.twist_roll;

        self.prev_mouse_pos = Some(self.mouse_pos);
        cam_in.scroll_delta =
            self.scroll_accum + touch_delta.pinch_zoom + self.ui_state.virtual_input.zoom_delta;
        self.scroll_accum = 0.0;

        if self.system.possessed_colonist_id.is_some() {
            let cam_fwd = (-(self.camera.orient * glam::DVec3::Z)).as_vec3();
            let cam_right = (self.camera.orient * glam::DVec3::X).as_vec3();
            self.system.move_possessed_colonist(
                cam_fwd,
                cam_right,
                cam_in.forward as f32,
                cam_in.right as f32,
                cam_in.boost,
                dt_real as f32,
            );
            cam_in.forward = 0.0;
            cam_in.right = 0.0;
        }

        self.camera.update(dt_real, &cam_in, &self.system);

        // 3. Hover DDA raycast in Dig Mode
        let sz = self.renderer.size;
        let vp = [sz[0] as f32, sz[1] as f32];
        let over_ui = self.egui_ctx.is_pointer_over_area();
        if self.ui_state.dig_mode && !over_ui && !recent_touch {
            let (orig, dir) = self.camera.screen_ray(self.mouse_pos, vp);
            self.hovered_hit = self.system.raycast_planets(orig, dir, 420.0);
        } else {
            self.hovered_hit = None;
        }

        // 4. Build egui frame & dispatch UI commands
        self.ui_state.last_chunks_drawn = self.renderer.last_rendered_chunks;
        self.ui_state.last_chunks_culled = self.renderer.last_culled_chunks;
        self.ui_state.last_tris_drawn = self.renderer.last_rendered_triangles;

        let mut raw_input = self.egui_winit.take_egui_input(&self.window);
        if !self.pending_egui_events.is_empty() {
            raw_input.events.extend(self.pending_egui_events.drain(..));
        }
        #[cfg(target_arch = "wasm32")]
        {
            raw_input
                .viewports
                .entry(egui::ViewportId::ROOT)
                .and_modify(|v| v.native_pixels_per_point = Some(web_ppp));
        }

        let mut pending_cmds = Vec::new();
        let full_output = self.egui_ctx.run(raw_input, |ctx| {
            pending_cmds = draw_ui(
                ctx,
                &mut self.ui_state,
                &self.system,
                &self.camera,
                self.hovered_hit.as_ref(),
            );
        });
        self.egui_winit
            .handle_platform_output(&self.window, full_output.platform_output);
        let clipped = self
            .egui_ctx
            .tessellate(full_output.shapes, full_output.pixels_per_point);

        #[cfg(target_arch = "wasm32")]
        let fine_budget = if self.ui_state.touch_mode { 2 } else { 6 };
        #[cfg(not(target_arch = "wasm32"))]
        let fine_budget = 14;

        match self.renderer.render_surface(
            &mut self.system,
            &self.camera,
            self.hovered_hit.as_ref(),
            self.ui_state.selected_entity.as_ref(),
            self.ui_state.dig_mode,
            fine_budget,
            &self.egui_ctx,
            (clipped, full_output.textures_delta),
        ) {
            Ok(_) => {}
            Err(wgpu::SurfaceError::Lost | wgpu::SurfaceError::Outdated) => {
                self.renderer
                    .resize(self.renderer.size[0], self.renderer.size[1]);
            }
            Err(e) => {
                log::warn!("Surface render warning: {:?}", e);
            }
        }

        for cmd in pending_cmds {
            self.apply_ui_command(cmd);
        }
    }

    pub fn handle_window_event(&mut self, event: &WindowEvent, event_loop: &ActiveEventLoop) {
        let recent_touch = self
            .last_touch_time
            .map_or(false, |t| Instant::now().saturating_duration_since(t).as_secs_f32() < 0.45);
        let is_touch_or_compat = matches!(event, WindowEvent::Touch(_))
            || (recent_touch
                && matches!(
                    event,
                    WindowEvent::CursorMoved { .. }
                        | WindowEvent::MouseInput { .. }
                        | WindowEvent::CursorLeft { .. }
                        | WindowEvent::CursorEntered { .. }
                ));

        let egui_resp = if is_touch_or_compat {
            egui_winit::EventResponse {
                consumed: false,
                repaint: false,
            }
        } else {
            self.egui_winit.on_window_event(&self.window, event)
        };

        match event {
            WindowEvent::CloseRequested => event_loop.exit(),
            WindowEvent::Resized(new_size) => {
                self.renderer.resize(new_size.width, new_size.height);
            }
            WindowEvent::CursorMoved { position, .. } => {
                if !recent_touch {
                    self.mouse_pos = [position.x as f32, position.y as f32];
                }
            }
            WindowEvent::MouseWheel { delta, .. } => {
                if !egui_resp.consumed && !self.egui_ctx.is_pointer_over_area() {
                    let y = match delta {
                        MouseScrollDelta::LineDelta(_, dy) => *dy,
                        MouseScrollDelta::PixelDelta(p) => (p.y as f32) * 0.04,
                    };
                    self.scroll_accum += y;
                }
            }
            WindowEvent::Touch(_touch) => {
                #[cfg(not(target_arch = "wasm32"))]
                {
                    let ppp = self.egui_ctx.pixels_per_point().max(1.0);
                    let logical_pos = [
                        _touch.location.x as f32 / ppp,
                        _touch.location.y as f32 / ppp,
                    ];
                    self.process_touch(_touch.id, _touch.phase, logical_pos);
                }
            }
            WindowEvent::MouseInput { button, state, .. } => {
                if recent_touch {
                    return;
                }
                let pressed = *state == ElementState::Pressed;
                match button {
                    MouseButton::Right => {
                        self.right_dragging = pressed;
                        if pressed && self.ui_state.dig_mode && !egui_resp.consumed {
                            if let Some(hit) = self.hovered_hit.clone() {
                                let place_c = hit.hit.coord + hit.hit.normal;
                                let blk = self.system.selected_place_block;
                                let _ = self.system.place_voxel(hit.body_id, place_c, blk);
                            }
                        }
                    }
                    MouseButton::Left => {
                        self.left_dragging = pressed;
                        if pressed {
                            if !egui_resp.consumed && !self.egui_ctx.is_pointer_over_area() {
                                self.left_press_pos = Some(self.mouse_pos);
                            } else {
                                self.left_press_pos = None;
                            }
                        } else if let Some(press_p) = self.left_press_pos.take() {
                            let dx = self.mouse_pos[0] - press_p[0];
                            let dy = self.mouse_pos[1] - press_p[1];
                            if !self.ui_state.dig_mode
                                && (dx * dx + dy * dy).sqrt() <= 6.0
                                && !egui_resp.consumed
                            {
                                let sz = self.renderer.size;
                                let vp = [sz[0] as f32, sz[1] as f32];
                                let (orig, dir) = self.camera.screen_ray(self.mouse_pos, vp);
                                self.ui_state.selected_entity =
                                    self.system.pick_entity(orig, dir, 420.0);
                                if self.ui_state.selected_entity.is_none() {
                                    self.camera.follow_colonist_id = None;
                                }
                            }
                        }
                        if pressed && self.ui_state.dig_mode && !egui_resp.consumed {
                            let sz = self.renderer.size;
                            let vp = [sz[0] as f32, sz[1] as f32];
                            let (orig, dir) = self.camera.screen_ray(self.mouse_pos, vp);
                            if let Some(hit) = self.system.raycast_planets(orig, dir, 420.0) {
                                match self.ui_state.touch_dig_action {
                                    TouchDigAction::Break => {
                                        if let Ok((blk, _)) = self.system.dig_voxel(
                                            hit.body_id,
                                            hit.hit.coord,
                                            hit.hit.normal,
                                        ) {
                                            let c = blk.base_color();
                                            self.renderer.particles.spawn_burst(
                                                hit.world_hit_pos,
                                                hit.world_normal.as_vec3(),
                                                [c[0], c[1], c[2], 0.92],
                                                8,
                                                0.18,
                                                0.75,
                                                2.4,
                                            );
                                        }
                                    }
                                    TouchDigAction::Place => {
                                        let place_c = hit.hit.coord + hit.hit.normal;
                                        let blk = self.system.selected_place_block;
                                        let _ = self.system.place_voxel(hit.body_id, place_c, blk);
                                    }
                                }
                            }
                        }
                    }
                    _ => {}
                }
            }
            WindowEvent::KeyboardInput { event: kev, .. } => {
                if let PhysicalKey::Code(code) = kev.physical_key {
                    if kev.state == ElementState::Pressed {
                        self.keys.insert(code);
                        if !kev.repeat && !self.egui_ctx.wants_keyboard_input() {
                            if self.system.possessed_colonist_id.is_some() {
                                match code {
                                    KeyCode::KeyE => {
                                        self.apply_ui_command(UiCommand::PossessedAction(
                                            PlayerAction::Work,
                                        ));
                                    }
                                    KeyCode::KeyR => {
                                        self.apply_ui_command(UiCommand::PossessedAction(
                                            PlayerAction::Chat(None),
                                        ));
                                    }
                                    KeyCode::Space => {
                                        self.apply_ui_command(UiCommand::PossessedAction(
                                            PlayerAction::Attack,
                                        ));
                                    }
                                    KeyCode::Escape | KeyCode::KeyP => {
                                        self.apply_ui_command(UiCommand::ReleasePossession);
                                    }
                                    KeyCode::Tab => {
                                        self.apply_ui_command(UiCommand::ToggleCameraMode);
                                    }
                                    _ => {}
                                }
                            } else {
                                match code {
                                    KeyCode::Tab => self.camera.toggle_mode(&self.system),
                                    KeyCode::KeyX => self.ui_state.dig_mode = !self.ui_state.dig_mode,
                                    KeyCode::Escape => self.ui_state.dig_mode = false,
                                    KeyCode::KeyV => {
                                        if self.camera.mode == CameraMode::FreeRoam6Dof {
                                            self.camera.match_nearest_velocity(&self.system);
                                        }
                                    }
                                    KeyCode::KeyG => {
                                        if self.camera.mode == CameraMode::FreeRoam6Dof {
                                            self.camera.gravity_enabled = !self.camera.gravity_enabled;
                                        }
                                    }
                                    KeyCode::KeyF => {
                                        if let Some(PickedEntity::Colonist(cid)) =
                                            self.ui_state.selected_entity
                                        {
                                            self.camera.toggle_follow_colonist(cid, &self.system);
                                        }
                                    }
                                    KeyCode::KeyP => {
                                        if let Some(PickedEntity::Colonist(cid)) =
                                            self.ui_state.selected_entity
                                        {
                                            self.apply_ui_command(UiCommand::PossessColonist(cid));
                                        }
                                    }
                                    KeyCode::Digit1 => self.camera.focus_on_body(0, &self.system),
                                    KeyCode::Digit2 => self.camera.focus_on_body(1, &self.system),
                                    KeyCode::Digit3 => self.camera.focus_on_body(2, &self.system),
                                    KeyCode::Digit4 => self.camera.focus_on_body(3, &self.system),
                                    KeyCode::Digit5 => self.camera.focus_on_body(4, &self.system),
                                    _ => {}
                                }
                            }
                        }
                    } else {
                        self.keys.remove(&code);
                    }
                }
            }
            WindowEvent::RedrawRequested => {
                self.update_and_render();
            }
            _ => {}
        }
    }
}

pub enum Runner {
    Loading(Option<Arc<Window>>),
    Ready(SimAppState),
}

impl ApplicationHandler for Runner {
    fn resumed(&mut self, event_loop: &ActiveEventLoop) {
        if let Runner::Loading(pending) = self {
            #[allow(unused_mut)]
            let mut attrs = Window::default_attributes()
                .with_title("SimFish — Voxel Solar System")
                .with_inner_size(PhysicalSize::new(1280, 720));

            #[cfg(target_arch = "wasm32")]
            {
                use winit::platform::web::WindowAttributesExtWebSys;
                let canvas = web_sys::window()
                    .and_then(|w| w.document())
                    .and_then(|d| d.get_element_by_id("simfish-canvas"))
                    .and_then(|el| wasm_bindgen::JsCast::dyn_into::<web_sys::HtmlCanvasElement>(el).ok());
                if let Some(c) = canvas {
                    attrs = attrs.with_canvas(Some(c));
                }
            }

            let win = Arc::new(event_loop.create_window(attrs).expect("Create window"));
            *pending = Some(win.clone());

            #[cfg(not(target_arch = "wasm32"))]
            {
                let app = pollster::block_on(SimAppState::new(win));
                *self = Runner::Ready(app);
            }

            #[cfg(target_arch = "wasm32")]
            {
                // Synchronously initialize WebGL/WebGPU? Wait: spawn_local requires channel or state!
                let win_c = win.clone();
                let ptr = self as *mut Runner;
                // Wait: raw pointer across await is unsafe if moved. Let's use Rc<RefCell<Option<SimAppState>>>!
                let _ = (win_c, ptr);
            }
        }
    }

    fn window_event(
        &mut self,
        event_loop: &ActiveEventLoop,
        _window_id: WindowId,
        event: WindowEvent,
    ) {
        if let Runner::Ready(app) = self {
            app.handle_window_event(&event, event_loop);
        }
    }

    fn about_to_wait(&mut self, _event_loop: &ActiveEventLoop) {
        match self {
            Runner::Ready(app) => app.window.request_redraw(),
            Runner::Loading(Some(win)) => win.request_redraw(),
            Runner::Loading(None) => {}
        }
    }
}

#[cfg(not(target_arch = "wasm32"))]
pub fn run_native() {
    let event_loop = EventLoop::new().expect("Create event loop");
    let mut runner = Runner::Loading(None);
    let _ = event_loop.run_app(&mut runner);
}

#[cfg(target_arch = "wasm32")]
pub fn run_wasm() {
    use std::cell::RefCell;
    use std::rc::Rc;

    struct WasmRunner {
        state: Rc<RefCell<Option<SimAppState>>>,
        started: bool,
    }

    impl ApplicationHandler for WasmRunner {
        fn resumed(&mut self, event_loop: &ActiveEventLoop) {
            if self.started {
                return;
            }
            self.started = true;
            use winit::platform::web::WindowAttributesExtWebSys;
            #[allow(unused_mut)]
            let mut attrs = Window::default_attributes().with_title("SimFish — Voxel Solar System");
            let canvas = web_sys::window()
                .and_then(|w| w.document())
                .and_then(|d| d.get_element_by_id("simfish-canvas"))
                .and_then(|el| wasm_bindgen::JsCast::dyn_into::<web_sys::HtmlCanvasElement>(el).ok());
            if let Some(c) = canvas {
                attrs = attrs.with_canvas(Some(c));
            }
            let win = Arc::new(event_loop.create_window(attrs).expect("Create canvas window"));
            let state_rc = self.state.clone();
            wasm_bindgen_futures::spawn_local(async move {
                let app = SimAppState::new(win).await;
                app.window.request_redraw();
                *state_rc.borrow_mut() = Some(app);
            });
        }

        fn window_event(
            &mut self,
            event_loop: &ActiveEventLoop,
            _window_id: WindowId,
            event: WindowEvent,
        ) {
            if let Ok(mut guard) = self.state.try_borrow_mut() {
                if let Some(app) = guard.as_mut() {
                    app.handle_window_event(&event, event_loop);
                }
            }
        }

        fn about_to_wait(&mut self, _event_loop: &ActiveEventLoop) {
            if let Ok(guard) = self.state.try_borrow() {
                if let Some(app) = guard.as_ref() {
                    app.window.request_redraw();
                }
            }
        }
    }

    let event_loop = EventLoop::new().expect("Create WASM event loop");
    let runner = WasmRunner {
        state: Rc::new(RefCell::new(None)),
        started: false,
    };
    use winit::platform::web::EventLoopExtWebSys;
    event_loop.spawn_app(runner);
}
