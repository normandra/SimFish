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
use crate::sim::solar_system::{RaycastResult, SolarSystem};
#[cfg(target_arch = "wasm32")]
use crate::sim::world_config::DetailLevel;
use crate::sim::world_config::WorldGenConfig;
use crate::ui::{apply_simfish_theme, draw_ui, TouchDigAction, UiCommand, UiState};

#[cfg(not(target_arch = "wasm32"))]
use std::time::Instant;
#[cfg(target_arch = "wasm32")]
use instant::Instant;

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
    pub scroll_accum: f32,
    pub touch_tracker: TouchTracker,
    pub last_touch_time: Option<Instant>,
    pub hovered_hit: Option<RaycastResult>,
    pub last_frame: Instant,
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
        {
            is_mobile_touch = detect_web_mobile();
            if is_mobile_touch {
                cfg.detail = DetailLevel::Compact;
            }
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
            scroll_accum: 0.0,
            touch_tracker: TouchTracker::new(),
            last_touch_time: None,
            hovered_hit: None,
            last_frame: Instant::now(),
        }
    }

    fn apply_ui_command(&mut self, cmd: UiCommand) {
        match cmd {
            UiCommand::SetSpeed(s) => self.ui_state.sim_speed = s,
            UiCommand::FocusBody(id) => self.camera.focus_on_body(id, &self.system),
            UiCommand::ToggleCameraMode => self.camera.toggle_mode(&self.system),
            UiCommand::ToggleDigMode => self.ui_state.dig_mode = !self.ui_state.dig_mode,
            UiCommand::ToggleFreeRoamGravity => {
                self.camera.gravity_enabled = !self.camera.gravity_enabled
            }
            UiCommand::MatchNearestVelocity => self.camera.match_nearest_velocity(&self.system),
            UiCommand::SelectPlaceBlock(b) => self.system.selected_place_block = b,
            UiCommand::RegenerateWorld(cfg) => {
                self.system = SolarSystem::new(cfg);
                self.renderer.clear_chunks();
                self.camera.focus_on_body(2, &self.system);
            }
        }
    }

    fn update_and_render(&mut self) {
        let now = Instant::now();
        let dt_real = (now - self.last_frame).as_secs_f64().clamp(0.001, 0.05);
        self.last_frame = now;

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
        let recent_touch = self
            .last_touch_time
            .map_or(false, |t| now.duration_since(t).as_secs_f32() < 0.25);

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

        self.camera.update(dt_real, &cam_in, &self.system);

        // 3. Hover DDA raycast in Dig Mode
        let sz = self.renderer.size;
        let vp = [sz[0] as f32, sz[1] as f32];
        let over_ui = self.egui_ctx.is_pointer_over_area();
        if self.ui_state.dig_mode && !over_ui {
            let (orig, dir) = self.camera.screen_ray(self.mouse_pos, vp);
            self.hovered_hit = self.system.raycast_planets(orig, dir, 140.0);
        } else {
            self.hovered_hit = None;
        }

        // 4. Build egui frame & dispatch UI commands
        self.ui_state.last_chunks_drawn = self.renderer.last_rendered_chunks;
        self.ui_state.last_tris_drawn = self.renderer.last_rendered_triangles;

        let raw_input = self.egui_winit.take_egui_input(&self.window);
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

        match self.renderer.render_surface(
            &mut self.system,
            &self.camera,
            self.hovered_hit.as_ref(),
            self.ui_state.dig_mode,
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
        let egui_resp = self.egui_winit.on_window_event(&self.window, event);

        match event {
            WindowEvent::CloseRequested => event_loop.exit(),
            WindowEvent::Resized(new_size) => {
                self.renderer.resize(new_size.width, new_size.height);
            }
            WindowEvent::CursorMoved { position, .. } => {
                self.mouse_pos = [position.x as f32, position.y as f32];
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
            WindowEvent::Touch(touch) => {
                self.ui_state.touch_mode = true;
                self.last_touch_time = Some(Instant::now());
                let pos = [touch.location.x as f32, touch.location.y as f32];
                let ppp = self.egui_ctx.pixels_per_point().max(1.0);
                let pt_pos = egui::pos2(pos[0] / ppp, pos[1] / ppp);
                let over_ui = egui_resp.consumed
                    || self.egui_ctx.layer_id_at(pt_pos).is_some()
                    || self.egui_ctx.is_pointer_over_area();

                if !over_ui {
                    self.mouse_pos = pos;
                }

                if let Some(tap_pos) =
                    self.touch_tracker
                        .on_touch(touch.id, touch.phase, pos, over_ui)
                {
                    if self.ui_state.dig_mode {
                        let sz = self.renderer.size;
                        let vp = [sz[0] as f32, sz[1] as f32];
                        let (orig, dir) = self.camera.screen_ray(tap_pos, vp);
                        if let Some(hit) = self.system.raycast_planets(orig, dir, 140.0) {
                            match self.ui_state.touch_dig_action {
                                TouchDigAction::Break => {
                                    let _ = self.system.dig_voxel(
                                        hit.body_id,
                                        hit.hit.coord,
                                        hit.hit.normal,
                                    );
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
            }
            WindowEvent::MouseInput { button, state, .. } => {
                let pressed = *state == ElementState::Pressed;
                let recent_touch = self
                    .last_touch_time
                    .map_or(false, |t| Instant::now().duration_since(t).as_secs_f32() < 0.25);
                if recent_touch {
                    return;
                }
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
                        if pressed && self.ui_state.dig_mode && !egui_resp.consumed {
                            let sz = self.renderer.size;
                            let vp = [sz[0] as f32, sz[1] as f32];
                            let (orig, dir) = self.camera.screen_ray(self.mouse_pos, vp);
                            if let Some(hit) = self.system.raycast_planets(orig, dir, 140.0) {
                                match self.ui_state.touch_dig_action {
                                    TouchDigAction::Break => {
                                        let _ = self.system.dig_voxel(
                                            hit.body_id,
                                            hit.hit.coord,
                                            hit.hit.normal,
                                        );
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
                                KeyCode::Digit1 => self.camera.focus_on_body(0, &self.system),
                                KeyCode::Digit2 => self.camera.focus_on_body(1, &self.system),
                                KeyCode::Digit3 => self.camera.focus_on_body(2, &self.system),
                                KeyCode::Digit4 => self.camera.focus_on_body(3, &self.system),
                                KeyCode::Digit5 => self.camera.focus_on_body(4, &self.system),
                                _ => {}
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
