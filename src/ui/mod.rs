use egui::{Align2, Color32, CornerRadius, FontId, Pos2, Rect, RichText, Sense, Stroke, Vec2};

use crate::camera::{CameraController, CameraMode};
use crate::sim::solar_system::{BodyKind, BombKind, SolarSystem, SurfaceHit};
use crate::sim::world_config::{DetailLevel, WorldGenConfig};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SandboxTool {
    Inspect,
    Nuke,
    GiantBomb,
    Asteroid,
    RoguePlanet,
}

impl SandboxTool {
    pub fn label(self) -> &'static str {
        match self {
            SandboxTool::Inspect => "Inspect",
            SandboxTool::Nuke => "Nuke",
            SandboxTool::GiantBomb => "Giant Bomb",
            SandboxTool::Asteroid => "Asteroid",
            SandboxTool::RoguePlanet => "Rogue Planet",
        }
    }

    pub fn is_weapon(self) -> bool {
        self != SandboxTool::Inspect
    }
}

#[derive(Default, Clone, Copy, Debug)]
pub struct VirtualControlInput {
    pub forward: f64,
    pub right: f64,
    pub up: f64,
    pub boost: bool,
    pub zoom_delta: f32,
}

pub enum UiCommand {
    SetSpeed(f32),
    FocusBody(usize),
    ToggleCameraMode,
    ToggleFreeRoamGravity,
    MatchNearestVelocity,
    SetTool(SandboxTool),
    SetBombYield(f32),
    SetProjectileSpeed(f32),
    SpawnCollisionScenario,
    DetonateFocused(BombKind),
    ResetSolarSystem(WorldGenConfig),
}

pub struct UiState {
    pub sim_speed: f32,
    pub active_tool: SandboxTool,
    pub touch_mode: bool,
    pub show_inspector: bool,
    pub show_world_gen: bool,
    pub virtual_input: VirtualControlInput,
    pub draft_config: WorldGenConfig,
    pub last_rendered_patches: usize,
    pub last_culled_patches: usize,
    pub last_rendered_tris: u64,
}

impl UiState {
    pub fn new(cfg: WorldGenConfig) -> Self {
        Self {
            sim_speed: 1.0,
            active_tool: SandboxTool::Inspect,
            touch_mode: false,
            show_inspector: true,
            show_world_gen: false,
            virtual_input: VirtualControlInput::default(),
            draft_config: cfg,
            last_rendered_patches: 0,
            last_culled_patches: 0,
            last_rendered_tris: 0,
        }
    }

    pub fn reticle_radius_m(&self, system: &SolarSystem, hit: Option<&SurfaceHit>) -> f32 {
        let Some(h) = hit else {
            return 0.0;
        };
        let body_r = system
            .bodies
            .iter()
            .find(|b| b.id == h.body_id)
            .map_or(80.0, |b| b.base_radius_m);
        let scale = system.bomb_yield_scale.clamp(0.4, 3.0);
        match self.active_tool {
            SandboxTool::Nuke => (body_r * 0.14 * scale).clamp(4.0, body_r * 0.7),
            SandboxTool::GiantBomb => (body_r * 0.32 * scale).clamp(8.0, body_r * 0.8),
            SandboxTool::Asteroid => 7.0,
            SandboxTool::RoguePlanet => 22.0,
            SandboxTool::Inspect => 0.0,
        }
    }
}

pub fn apply_simfish_theme(ctx: &egui::Context) {
    let mut visuals = egui::Visuals::dark();
    visuals.window_corner_radius = CornerRadius::same(10);
    visuals.widgets.inactive.corner_radius = CornerRadius::same(6);
    visuals.widgets.hovered.corner_radius = CornerRadius::same(6);
    visuals.widgets.active.corner_radius = CornerRadius::same(6);
    visuals.window_fill = Color32::from_rgba_unmultiplied(12, 16, 28, 224);
    visuals.panel_fill = Color32::from_rgba_unmultiplied(12, 16, 28, 218);
    visuals.window_stroke = Stroke::new(1.0_f32, Color32::from_rgba_unmultiplied(110, 148, 210, 68));
    visuals.selection.bg_fill = Color32::from_rgb(218, 128, 48);
    visuals.override_text_color = Some(Color32::from_rgb(235, 232, 224));
    ctx.set_visuals(visuals);
}

#[inline]
fn panel_frame() -> egui::Frame {
    egui::Frame::window(&egui::Style::default())
        .fill(Color32::from_rgba_unmultiplied(12, 16, 28, 216))
        .stroke(Stroke::new(1.0_f32, Color32::from_rgba_unmultiplied(110, 148, 210, 62)))
        .corner_radius(10)
        .inner_margin(egui::Margin::same(8))
}

#[inline]
fn short_body_label(name: &str) -> &str {
    match name {
        "Terra Minor" => "Terra",
        other => other,
    }
}

pub fn draw_ui(
    ctx: &egui::Context,
    ui_state: &mut UiState,
    system: &SolarSystem,
    camera: &CameraController,
    _hovered_hit: Option<&SurfaceHit>,
) -> Vec<UiCommand> {
    let mut cmds = Vec::new();
    let screen = ctx.screen_rect();
    let compact = screen.width() < 640.0;
    let margin = if compact { 6.0 } else { 10.0 };

    // -------------------------------------------------------------------------
    // 1. TOP-LEFT: System, Time Speed & Collision Launcher
    // -------------------------------------------------------------------------
    egui::Area::new(egui::Id::new("top_left_system"))
        .anchor(Align2::LEFT_TOP, Vec2::new(margin, margin))
        .show(ctx, |ui| {
            panel_frame().show(ui, |ui| {
                ui.set_max_width(if compact {
                    (screen.width() - 2.0 * margin).max(200.0)
                } else {
                    440.0
                });
                ui.horizontal_wrapped(|ui| {
                    ui.spacing_mut().item_spacing = Vec2::new(4.0, 4.0);
                    ui.label(
                        RichText::new("SimFish")
                            .strong()
                            .size(13.5)
                            .color(Color32::from_rgb(248, 210, 128)),
                    );

                    for &(lbl, sp) in &[("||", 0.0_f32), ("1x", 1.0), ("4x", 4.0), ("16x", 16.0)] {
                        let active = (ui_state.sim_speed - sp).abs() < 0.05;
                        let btn = egui::Button::new(RichText::new(lbl).size(11.0))
                            .selected(active);
                        if ui.add(btn).clicked() {
                            cmds.push(UiCommand::SetSpeed(sp));
                        }
                    }

                    let collide_btn = egui::Button::new(
                        RichText::new("Collide Worlds!")
                            .size(11.0)
                            .strong()
                            .color(Color32::from_rgb(255, 232, 200)),
                    )
                    .fill(Color32::from_rgb(175, 58, 32));
                    if ui.add(collide_btn).clicked() {
                        cmds.push(UiCommand::SpawnCollisionScenario);
                    }

                    if ui.add(egui::Button::new(RichText::new("Reset").size(11.0))).clicked() {
                        cmds.push(UiCommand::ResetSolarSystem(ui_state.draft_config.clone()));
                    }
                    if ui
                        .add(
                            egui::Button::new(RichText::new("Gen").size(11.0))
                                .selected(ui_state.show_world_gen),
                        )
                        .clicked()
                    {
                        ui_state.show_world_gen = !ui_state.show_world_gen;
                    }
                });

                ui.add_space(3.0);
                ui.horizontal_wrapped(|ui| {
                    ui.spacing_mut().item_spacing = Vec2::new(4.0, 3.0);
                    for b in system.bodies.iter().filter(|b| b.alive) {
                        let selected = camera.focus_body == b.id && camera.mode == CameraMode::PlanetOrbit;
                        let label = short_body_label(&b.name);
                        let mut txt = RichText::new(label).size(11.0);
                        if b.kind == BodyKind::RoguePlanet {
                            txt = txt.color(Color32::from_rgb(255, 164, 96)).strong();
                        }
                        if ui.add(egui::Button::new(txt).selected(selected)).clicked() {
                            cmds.push(UiCommand::FocusBody(b.id));
                        }
                    }
                });
            });
        });

    // -------------------------------------------------------------------------
    // 2. TOP-RIGHT (Desktop) / ROW-2 (Mobile): Camera Mode & Physics Destruction Tools
    // -------------------------------------------------------------------------
    let tools_anchor = if compact {
        (Align2::LEFT_TOP, Vec2::new(margin, margin + 68.0))
    } else {
        (Align2::RIGHT_TOP, Vec2::new(-margin, margin))
    };
    egui::Area::new(egui::Id::new("top_right_tools"))
        .anchor(tools_anchor.0, tools_anchor.1)
        .show(ctx, |ui| {
            panel_frame().show(ui, |ui| {
                ui.set_max_width(if compact {
                    (screen.width() - 2.0 * margin).max(200.0)
                } else {
                    420.0
                });
                ui.horizontal_wrapped(|ui| {
                    ui.spacing_mut().item_spacing = Vec2::new(4.0, 4.0);
                    let mode_lbl = match camera.mode {
                        CameraMode::PlanetOrbit => "Orbit Cam",
                        CameraMode::FreeRoam6Dof => "Free-Roam",
                    };
                    if ui
                        .add(
                            egui::Button::new(RichText::new(mode_lbl).size(11.0).strong())
                                .selected(camera.mode == CameraMode::FreeRoam6Dof),
                        )
                        .clicked()
                    {
                        cmds.push(UiCommand::ToggleCameraMode);
                    }

                    if camera.mode == CameraMode::FreeRoam6Dof {
                        if ui.add(egui::Button::new(RichText::new("Match V").size(11.0))).clicked() {
                            cmds.push(UiCommand::MatchNearestVelocity);
                        }
                        if ui
                            .add(
                                egui::Button::new(RichText::new("Grav").size(11.0))
                                    .selected(camera.gravity_enabled),
                            )
                            .clicked()
                        {
                            cmds.push(UiCommand::ToggleFreeRoamGravity);
                        }
                    }

                    if ui
                        .add(
                            egui::Button::new(RichText::new("HUD").size(11.0))
                                .selected(ui_state.show_inspector),
                        )
                        .clicked()
                    {
                        ui_state.show_inspector = !ui_state.show_inspector;
                    }
                });

                ui.add_space(3.0);
                ui.horizontal_wrapped(|ui| {
                    ui.spacing_mut().item_spacing = Vec2::new(4.0, 3.0);
                    for tool in [
                        SandboxTool::Inspect,
                        SandboxTool::Nuke,
                        SandboxTool::GiantBomb,
                        SandboxTool::Asteroid,
                        SandboxTool::RoguePlanet,
                    ] {
                        let active = ui_state.active_tool == tool;
                        let mut rt = RichText::new(tool.label()).size(11.0);
                        if active && tool.is_weapon() {
                            rt = rt.strong().color(Color32::from_rgb(255, 224, 175));
                        }
                        let mut btn = egui::Button::new(rt).selected(active);
                        if active && tool.is_weapon() {
                            btn = btn.fill(Color32::from_rgb(172, 74, 34));
                        }
                        if ui.add(btn).clicked() {
                            cmds.push(UiCommand::SetTool(tool));
                        }
                    }
                });
            });
        });

    // -------------------------------------------------------------------------
    // 3. RIGHT DRAWER: Focused Body Telemetry, Tool Tuning & Impact Feed
    // -------------------------------------------------------------------------
    if ui_state.show_inspector && (!compact || ui_state.active_tool.is_weapon()) {
        let top_off = if compact { 142.0 } else { 78.0 };
        egui::Area::new(egui::Id::new("right_telemetry"))
            .anchor(Align2::RIGHT_TOP, Vec2::new(-margin, top_off))
            .show(ctx, |ui| {
                panel_frame().show(ui, |ui| {
                    ui.set_width(if compact { 210.0 } else { 255.0 });

                    if let Some(body) = system
                        .bodies
                        .iter()
                        .find(|b| b.id == camera.focus_body && b.alive)
                    {
                        ui.horizontal(|ui| {
                            ui.label(
                                RichText::new(&body.name)
                                    .strong()
                                    .size(13.0)
                                    .color(Color32::from_rgb(248, 210, 128)),
                            );
                            ui.label(
                                RichText::new(format!("M {:.0}", body.mass))
                                    .size(10.5)
                                    .color(Color32::from_rgb(162, 176, 200)),
                            );
                        });
                        ui.label(
                            RichText::new(body.subtitle)
                                .size(10.5)
                                .color(Color32::from_rgb(172, 182, 198)),
                        );

                        if let Some(pl) = &body.planet {
                            ui.separator();
                            egui::Grid::new("planet_stats_grid")
                                .num_columns(2)
                                .spacing([10.0, 2.0])
                                .show(ui, |ui| {
                                    ui.label(RichText::new("Radius").size(10.5));
                                    ui.label(RichText::new(format!("{:.1} m", pl.base_radius_m)).size(10.5));
                                    ui.end_row();

                                    ui.label(RichText::new("Mean / Peak T").size(10.5));
                                    ui.label(
                                        RichText::new(format!(
                                            "{:.0}K / {:.0}K",
                                            pl.mean_temp_k, pl.max_temp_k
                                        ))
                                        .size(10.5)
                                        .color(if pl.max_temp_k > 1100.0 {
                                            Color32::from_rgb(255, 148, 84)
                                        } else {
                                            Color32::from_rgb(220, 228, 238)
                                        }),
                                    );
                                    ui.end_row();

                                    ui.label(RichText::new("Oceans").size(10.5));
                                    ui.label(
                                        RichText::new(if pl.water_level_m.is_some() {
                                            format!("{:.0}%", pl.ocean_mass_frac * 100.0)
                                        } else {
                                            "None".to_string()
                                        })
                                        .size(10.5),
                                    );
                                    ui.end_row();

                                    ui.label(RichText::new("Craters / Roche").size(10.5));
                                    ui.label(
                                        RichText::new(format!(
                                            "{} / {:.0}%",
                                            pl.crater_count,
                                            body.roche_stress * 100.0
                                        ))
                                        .size(10.5),
                                    );
                                    ui.end_row();
                                });
                        }
                    }

                    ui.separator();
                    match ui_state.active_tool {
                        SandboxTool::Nuke | SandboxTool::GiantBomb => {
                            let mut yield_s = system.bomb_yield_scale;
                            ui.label(
                                RichText::new(format!("Tap planet to drop {}", ui_state.active_tool.label()))
                                    .size(10.5)
                                    .color(Color32::from_rgb(255, 200, 130)),
                            );
                            if ui
                                .add(egui::Slider::new(&mut yield_s, 0.5..=2.5).text("Yield"))
                                .changed()
                            {
                                cmds.push(UiCommand::SetBombYield(yield_s));
                            }
                            let bk = if ui_state.active_tool == SandboxTool::Nuke {
                                BombKind::Thermonuclear
                            } else {
                                BombKind::GiantPlanetCracker
                            };
                            if ui.button("Detonate on Focused World").clicked() {
                                cmds.push(UiCommand::DetonateFocused(bk));
                            }
                        }
                        SandboxTool::Asteroid | SandboxTool::RoguePlanet => {
                            let mut spd_s = system.projectile_speed_scale;
                            ui.label(
                                RichText::new(format!("Tap/Click sky or planet to fire {}", ui_state.active_tool.label()))
                                    .size(10.5)
                                    .color(Color32::from_rgb(255, 200, 130)),
                            );
                            if ui
                                .add(egui::Slider::new(&mut spd_s, 0.5..=2.5).text("Speed"))
                                .changed()
                            {
                                cmds.push(UiCommand::SetProjectileSpeed(spd_s));
                            }
                        }
                        SandboxTool::Inspect => {
                            ui.label(
                                RichText::new(format!(
                                    "SPH Debris: {}  |  Patches: {} ({}k tris)",
                                    system.debris.len(),
                                    ui_state.last_rendered_patches,
                                    ui_state.last_rendered_tris / 1000
                                ))
                                .size(10.0)
                                .color(Color32::from_rgb(160, 174, 198)),
                            );
                        }
                    }

                    if !system.recent_events.is_empty() {
                        ui.separator();
                        for ev in system.recent_events.iter().take(3) {
                            ui.label(
                                RichText::new(format!("• {}", ev))
                                    .size(10.0)
                                    .color(Color32::from_rgb(198, 210, 228)),
                            );
                        }
                    }
                });
            });
    }

    // -------------------------------------------------------------------------
    // 4. OPTIONAL WORLD GENERATOR POPOVER
    // -------------------------------------------------------------------------
    if ui_state.show_world_gen {
        egui::Area::new(egui::Id::new("world_gen_panel"))
            .anchor(Align2::LEFT_TOP, Vec2::new(margin, 86.0))
            .show(ctx, |ui| {
                panel_frame().show(ui, |ui| {
                    ui.set_width(245.0);
                    ui.label(RichText::new("Solar System Seed & Scale").strong().size(12.0));
                    let mut seed_i = ui_state.draft_config.seed as i32;
                    if ui.add(egui::Slider::new(&mut seed_i, 1..=999).text("Seed")).changed() {
                        ui_state.draft_config.seed = seed_i.max(1) as u64;
                    }
                    ui.add(egui::Slider::new(&mut ui_state.draft_config.wetness, 0.1..=0.9).text("Oceans"));
                    ui.add(egui::Slider::new(&mut ui_state.draft_config.planet_scale, 0.7..=1.35).text("Scale"));
                    ui.horizontal(|ui| {
                        for d in [DetailLevel::Compact, DetailLevel::Standard, DetailLevel::Fine] {
                            if ui
                                .selectable_label(ui_state.draft_config.detail == d, d.label())
                                .clicked()
                            {
                                ui_state.draft_config.detail = d;
                            }
                        }
                    });
                    if ui.button("Rebuild Solar System").clicked() {
                        cmds.push(UiCommand::ResetSolarSystem(ui_state.draft_config.clone()));
                        ui_state.show_world_gen = false;
                    }
                });
            });
    }

    // -------------------------------------------------------------------------
    // 5. MOBILE TOUCH CONTROLS (Virtual Thumbstick + Thrust + Zoom +/-)
    // -------------------------------------------------------------------------
    ui_state.virtual_input = VirtualControlInput::default();
    if ui_state.touch_mode {
        if camera.mode == CameraMode::FreeRoam6Dof {
            let stick_r = 46.0;
            let stick_origin = Pos2::new(margin + stick_r + 12.0, screen.height() - margin - stick_r - 12.0);
            egui::Area::new(egui::Id::new("touch_thumbstick"))
                .fixed_pos(Pos2::new(stick_origin.x - stick_r - 6.0, stick_origin.y - stick_r - 6.0))
                .show(ctx, |ui| {
                    let size = Vec2::splat((stick_r + 6.0) * 2.0);
                    let (rect, resp) = ui.allocate_exact_size(size, Sense::drag());
                    let c = rect.center();
                    let p = ui.painter();
                    p.circle(
                        c,
                        stick_r,
                        Color32::from_rgba_unmultiplied(18, 26, 44, 150),
                        Stroke::new(1.5_f32, Color32::from_rgba_unmultiplied(150, 185, 235, 130)),
                    );
                    let mut knob = c;
                    if resp.dragged() {
                        if let Some(pt) = resp.interact_pointer_pos() {
                            let d = pt - c;
                            let len = d.length();
                            let clamped = if len > stick_r { d * (stick_r / len) } else { d };
                            knob = c + clamped;
                            ui_state.virtual_input.right = (clamped.x / stick_r) as f64;
                            ui_state.virtual_input.forward = (-clamped.y / stick_r) as f64;
                        }
                    }
                    p.circle_filled(knob, 18.0, Color32::from_rgba_unmultiplied(248, 210, 128, 210));
                });

            egui::Area::new(egui::Id::new("touch_thruster_btns"))
                .anchor(Align2::RIGHT_BOTTOM, Vec2::new(-margin, -margin))
                .show(ctx, |ui| {
                    panel_frame().show(ui, |ui| {
                        ui.vertical(|ui| {
                            let up = ui.add_sized([54.0, 36.0], egui::Button::new("UP"));
                            let dn = ui.add_sized([54.0, 36.0], egui::Button::new("DN"));
                            let bst = ui.add_sized([54.0, 36.0], egui::Button::new("BOOST"));
                            if up.is_pointer_button_down_on() {
                                ui_state.virtual_input.up += 1.0;
                            }
                            if dn.is_pointer_button_down_on() {
                                ui_state.virtual_input.up -= 1.0;
                            }
                            if bst.is_pointer_button_down_on() {
                                ui_state.virtual_input.boost = true;
                            }
                        });
                    });
                });
        } else {
            // Orbit mode compact +/- zoom pill bottom-right
            egui::Area::new(egui::Id::new("touch_orbit_zoom"))
                .anchor(Align2::RIGHT_BOTTOM, Vec2::new(-margin, -margin))
                .show(ctx, |ui| {
                    panel_frame().show(ui, |ui| {
                        ui.horizontal(|ui| {
                            let zin = ui.add_sized([42.0, 38.0], egui::Button::new(RichText::new("+").size(18.0)));
                            let zout = ui.add_sized([42.0, 38.0], egui::Button::new(RichText::new("-").size(18.0)));
                            if zin.is_pointer_button_down_on() {
                                ui_state.virtual_input.zoom_delta += 0.55;
                            }
                            if zout.is_pointer_button_down_on() {
                                ui_state.virtual_input.zoom_delta -= 0.55;
                            }
                        });
                    });
                });
        }
    }

    // Hint strip when no weapon is active & desktop
    if !compact && ui_state.active_tool == SandboxTool::Inspect {
        egui::Area::new(egui::Id::new("bottom_hint"))
            .anchor(Align2::CENTER_BOTTOM, Vec2::new(0.0, -8.0))
            .interactable(false)
            .show(ctx, |ui| {
                ui.label(
                    RichText::new("Drag: Orbit | Scroll/Pinch: Zoom | 1-5: Focus | B: Giant Bomb | C: Collide Worlds | Tab: Free-Roam")
                        .font(FontId::proportional(10.5))
                        .color(Color32::from_rgba_unmultiplied(195, 206, 226, 175)),
                );
            });
    }

    let _ = Rect::NOTHING;
    cmds
}
