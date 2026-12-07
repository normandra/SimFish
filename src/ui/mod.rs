use crate::camera::{CameraController, CameraMode};
use crate::sim::solar_system::{RaycastResult, SolarSystem};
use crate::sim::world_config::{DetailLevel, WorldGenConfig};
use crate::voxel::block::BlockId;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TouchDigAction {
    Break,
    Place,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct VirtualTouchInput {
    pub forward: f64,
    pub right: f64,
    pub up: f64,
    pub boost: bool,
    pub zoom_delta: f32,
}

#[derive(Clone, Debug)]
pub enum UiCommand {
    SetSpeed(f32),
    FocusBody(usize),
    ToggleCameraMode,
    ToggleDigMode,
    ToggleFreeRoamGravity,
    MatchNearestVelocity,
    SelectPlaceBlock(BlockId),
    RegenerateWorld(WorldGenConfig),
}

pub struct UiState {
    pub sim_speed: f32,
    pub dig_mode: bool,
    pub touch_mode: bool,
    pub touch_dig_action: TouchDigAction,
    pub touch_boost_latched: bool,
    pub virtual_input: VirtualTouchInput,
    pub show_help: bool,
    pub show_world_modal: bool,
    pub draft_config: WorldGenConfig,
    pub draft_seed_str: String,
    pub last_chunks_drawn: usize,
    pub last_tris_drawn: u64,
}

impl UiState {
    pub fn new(config: WorldGenConfig) -> Self {
        let draft_seed_str = config.seed.to_string();
        Self {
            sim_speed: 1.0,
            dig_mode: false,
            touch_mode: false,
            touch_dig_action: TouchDigAction::Break,
            touch_boost_latched: false,
            virtual_input: VirtualTouchInput::default(),
            show_help: false,
            show_world_modal: false,
            draft_config: config,
            draft_seed_str,
            last_chunks_drawn: 0,
            last_tris_drawn: 0,
        }
    }
}

pub fn apply_simfish_theme(ctx: &egui::Context) {
    let mut style = (*ctx.style()).clone();
    style.animation_time = 0.0;
    style.spacing.item_spacing = egui::vec2(6.0, 5.0);
    style.spacing.button_padding = egui::vec2(8.0, 4.0);
    let mut visuals = egui::Visuals::dark();
    visuals.window_fill = egui::Color32::from_rgba_unmultiplied(16, 18, 25, 240);
    visuals.panel_fill = egui::Color32::from_rgba_unmultiplied(16, 18, 25, 232);
    visuals.widgets.inactive.bg_fill = egui::Color32::from_rgb(36, 40, 52);
    visuals.widgets.inactive.fg_stroke =
        egui::Stroke::new(1.0_f32, egui::Color32::from_rgb(225, 224, 218));
    visuals.widgets.hovered.bg_fill = egui::Color32::from_rgb(56, 62, 78);
    visuals.widgets.active.bg_fill = egui::Color32::from_rgb(212, 152, 54);
    visuals.widgets.inactive.corner_radius = egui::CornerRadius::same(6);
    visuals.widgets.hovered.corner_radius = egui::CornerRadius::same(6);
    visuals.widgets.active.corner_radius = egui::CornerRadius::same(6);
    visuals.window_corner_radius = egui::CornerRadius::same(10);
    style.visuals = visuals;
    ctx.set_style(style);
}

fn chip_button_sized(
    ui: &mut egui::Ui,
    label: &str,
    active: bool,
    min_size: egui::Vec2,
) -> egui::Response {
    let fill = if active {
        egui::Color32::from_rgb(198, 136, 42)
    } else {
        egui::Color32::from_rgb(34, 38, 50)
    };
    let text_col = if active {
        egui::Color32::from_rgb(18, 16, 14)
    } else {
        egui::Color32::from_rgb(232, 230, 224)
    };
    ui.add(
        egui::Button::new(egui::RichText::new(label).size(12.0).color(text_col))
            .fill(fill)
            .min_size(min_size),
    )
}

fn chip_button(ui: &mut egui::Ui, label: &str, active: bool, touch_tall: bool) -> egui::Response {
    let h = if touch_tall { 31.0 } else { 25.0 };
    chip_button_sized(ui, label, active, egui::vec2(28.0, h))
}

fn draw_virtual_thumbstick(ui: &mut egui::Ui, radius: f32) -> (f64, f64) {
    let size = egui::vec2(radius * 2.0, radius * 2.0);
    let (rect, resp) = ui.allocate_exact_size(size, egui::Sense::drag());
    let center = rect.center();
    let max_r = radius - 14.0;

    let mut nx = 0.0_f32;
    let mut ny = 0.0_f32;
    let mut active = false;
    if resp.dragged() {
        if let Some(p) = resp.interact_pointer_pos() {
            let mut d = p - center;
            let len = d.length();
            if len > max_r && len > 0.001 {
                d = d / len * max_r;
            }
            nx = (d.x / max_r).clamp(-1.0, 1.0);
            ny = (d.y / max_r).clamp(-1.0, 1.0);
            active = true;
        }
    }

    let painter = ui.painter();
    painter.circle_filled(
        center,
        radius - 2.0,
        egui::Color32::from_rgba_unmultiplied(14, 20, 30, 188),
    );
    painter.circle_stroke(
        center,
        radius - 2.0,
        egui::Stroke::new(
            1.5_f32,
            egui::Color32::from_rgba_unmultiplied(92, 186, 245, if active { 180 } else { 96 }),
        ),
    );
    painter.line_segment(
        [center - egui::vec2(max_r * 0.55, 0.0), center + egui::vec2(max_r * 0.55, 0.0)],
        egui::Stroke::new(1.0_f32, egui::Color32::from_rgba_unmultiplied(120, 170, 210, 48)),
    );
    painter.line_segment(
        [center - egui::vec2(0.0, max_r * 0.55), center + egui::vec2(0.0, max_r * 0.55)],
        egui::Stroke::new(1.0_f32, egui::Color32::from_rgba_unmultiplied(120, 170, 210, 48)),
    );

    let knob_pos = center + egui::vec2(nx * max_r, ny * max_r);
    painter.circle_filled(
        knob_pos,
        18.0,
        if active {
            egui::Color32::from_rgba_unmultiplied(96, 198, 255, 225)
        } else {
            egui::Color32::from_rgba_unmultiplied(72, 130, 176, 175)
        },
    );
    painter.text(
        center + egui::vec2(0.0, -radius + 12.0),
        egui::Align2::CENTER_CENTER,
        "FWD",
        egui::FontId::proportional(9.5),
        egui::Color32::from_rgba_unmultiplied(185, 224, 248, 170),
    );

    // Screen up (-ny) -> Forward thrust; Screen right (+nx) -> Right strafe
    ((-ny) as f64, nx as f64)
}

pub fn draw_ui(
    ctx: &egui::Context,
    ui_state: &mut UiState,
    system: &SolarSystem,
    camera: &CameraController,
    hovered_hit: Option<&RaycastResult>,
) -> Vec<UiCommand> {
    let mut cmds = Vec::new();
    ui_state.virtual_input = VirtualTouchInput::default();

    let screen = ctx.screen_rect();
    let narrow = screen.width() < 640.0;
    let show_touch_pads = ui_state.touch_mode || narrow;

    // 1. Compact Responsive Top Toolbar
    egui::Area::new(egui::Id::new("top_toolbar"))
        .anchor(egui::Align2::LEFT_TOP, egui::vec2(10.0, 8.0))
        .show(ctx, |ui| {
            let max_w = (screen.width() - 20.0).max(200.0);
            ui.set_max_width(max_w);
            egui::Frame::NONE
                .fill(egui::Color32::from_rgba_unmultiplied(16, 18, 25, 234))
                .stroke(egui::Stroke::new(
                    1.0_f32,
                    egui::Color32::from_rgba_unmultiplied(245, 200, 110, 64),
                ))
                .corner_radius(egui::CornerRadius::same(8))
                .inner_margin(egui::Margin::symmetric(8, 6))
                .show(ui, |ui| {
                    ui.horizontal_wrapped(|ui| {
                        ui.label(
                            egui::RichText::new(format!("D{}", system.day_count))
                                .size(12.0)
                                .strong()
                                .color(egui::Color32::from_rgb(248, 210, 128)),
                        );

                        for &(spd, lbl) in &[(0.0, "||"), (1.0, "1x"), (2.0, "2x"), (5.0, "5x")] {
                            if chip_button(
                                ui,
                                lbl,
                                (ui_state.sim_speed - spd).abs() < 0.05,
                                show_touch_pads,
                            )
                            .clicked()
                            {
                                cmds.push(UiCommand::SetSpeed(spd));
                            }
                        }

                        ui.separator();

                        for b in &system.bodies {
                            let short = match b.id {
                                0 => "Sun",
                                2 => "Terra",
                                _ => b.name,
                            };
                            let active =
                                camera.mode == CameraMode::PlanetOrbit && camera.focus_body == b.id;
                            if chip_button(ui, short, active, show_touch_pads).clicked() {
                                cmds.push(UiCommand::FocusBody(b.id));
                            }
                        }

                        ui.separator();

                        let cam_lbl = match camera.mode {
                            CameraMode::PlanetOrbit => "Orbit",
                            CameraMode::FreeRoam6Dof => "Free-Roam",
                        };
                        if chip_button(
                            ui,
                            cam_lbl,
                            camera.mode == CameraMode::FreeRoam6Dof,
                            show_touch_pads,
                        )
                        .clicked()
                        {
                            cmds.push(UiCommand::ToggleCameraMode);
                        }

                        if chip_button(ui, "Dig", ui_state.dig_mode, show_touch_pads).clicked() {
                            cmds.push(UiCommand::ToggleDigMode);
                        }

                        if chip_button(ui, "New", ui_state.show_world_modal, show_touch_pads)
                            .clicked()
                        {
                            ui_state.show_world_modal = !ui_state.show_world_modal;
                        }

                        if chip_button(ui, "?", ui_state.show_help, show_touch_pads).clicked() {
                            ui_state.show_help = !ui_state.show_help;
                        }
                    });
                });
        });

    // Determine clean vertical offset under toolbar for stacked mobile drawers
    let narrow_top_y = if narrow { 90.0 } else { 52.0 };
    let narrow_after_telemetry_y =
        if narrow && camera.mode == CameraMode::FreeRoam6Dof { 150.0 } else { narrow_top_y };

    // 2. Outer Wilds Free-Roam Telemetry HUD
    if camera.mode == CameraMode::FreeRoam6Dof {
        let (anchor, offset, max_w) = if show_touch_pads {
            (
                egui::Align2::LEFT_TOP,
                egui::vec2(10.0, narrow_top_y),
                (screen.width() - 20.0).min(360.0),
            )
        } else {
            (
                egui::Align2::LEFT_BOTTOM,
                egui::vec2(10.0, -10.0),
                (screen.width() - 20.0).min(360.0),
            )
        };
        egui::Area::new(egui::Id::new("freeroam_hud"))
            .anchor(anchor, offset)
            .show(ctx, |ui| {
                ui.set_max_width(max_w);
                egui::Frame::NONE
                    .fill(egui::Color32::from_rgba_unmultiplied(14, 18, 26, 232))
                    .stroke(egui::Stroke::new(
                        1.0_f32,
                        egui::Color32::from_rgba_unmultiplied(92, 186, 245, 86),
                    ))
                    .corner_radius(egui::CornerRadius::same(8))
                    .inner_margin(egui::Margin::symmetric(10, 6))
                    .show(ui, |ui| {
                        let near = system.bodies.get(camera.nearest_body_idx);
                        let near_name = near.map_or("Deep Space", |b| b.name);
                        let rel_vel = near.map_or(camera.vel.length(), |b| (camera.vel - b.vel).length());
                        ui.horizontal_wrapped(|ui| {
                            ui.label(
                                egui::RichText::new(format!(
                                    "{} ({:.0}m) · {:.1}m/s · {:.2}g",
                                    near_name, camera.nearest_altitude_m, rel_vel, camera.local_gravity_g
                                ))
                                .size(11.5)
                                .color(egui::Color32::from_rgb(185, 224, 248)),
                            );
                        });
                        ui.horizontal_wrapped(|ui| {
                            if chip_button(ui, "Match [V]", camera.match_velocity_enabled, show_touch_pads)
                                .clicked()
                            {
                                cmds.push(UiCommand::MatchNearestVelocity);
                            }
                            if chip_button(ui, "Grav [G]", camera.gravity_enabled, show_touch_pads)
                                .clicked()
                            {
                                cmds.push(UiCommand::ToggleFreeRoamGravity);
                            }
                            if !show_touch_pads {
                                ui.label(
                                    egui::RichText::new(format!(
                                        "{} chunks · {} tris",
                                        ui_state.last_chunks_drawn, ui_state.last_tris_drawn
                                    ))
                                    .size(10.5)
                                    .color(egui::Color32::from_rgb(138, 148, 166)),
                                );
                            }
                        });
                    });
            });
    }

    // 3. Dig Mode Palette + Tap/Mouse Action Toggle (Break / Place)
    if ui_state.dig_mode {
        let anchor_dir = if narrow {
            egui::Align2::LEFT_TOP
        } else {
            egui::Align2::RIGHT_TOP
        };
        let off = if narrow {
            egui::vec2(10.0, narrow_after_telemetry_y)
        } else {
            egui::vec2(-10.0, 8.0)
        };
        egui::Area::new(egui::Id::new("dig_panel"))
            .anchor(anchor_dir, off)
            .show(ctx, |ui| {
                ui.set_max_width(if narrow { (screen.width() - 20.0).min(265.0) } else { 255.0 });
                egui::Frame::NONE
                    .fill(egui::Color32::from_rgba_unmultiplied(16, 18, 25, 234))
                    .stroke(egui::Stroke::new(
                        1.0_f32,
                        egui::Color32::from_rgba_unmultiplied(245, 200, 110, 74),
                    ))
                    .corner_radius(egui::CornerRadius::same(8))
                    .inner_margin(egui::Margin::symmetric(10, 7))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            ui.label(
                                egui::RichText::new("Dig [X]")
                                    .strong()
                                    .size(12.5)
                                    .color(egui::Color32::from_rgb(248, 210, 128)),
                            );
                            if chip_button(
                                ui,
                                "Break",
                                ui_state.touch_dig_action == TouchDigAction::Break,
                                show_touch_pads,
                            )
                            .clicked()
                            {
                                ui_state.touch_dig_action = TouchDigAction::Break;
                            }
                            if chip_button(
                                ui,
                                "Place",
                                ui_state.touch_dig_action == TouchDigAction::Place,
                                show_touch_pads,
                            )
                            .clicked()
                            {
                                ui_state.touch_dig_action = TouchDigAction::Place;
                            }
                        });

                        if let Some(hit) = hovered_hit {
                            let bname = system.bodies.get(hit.body_id).map_or("World", |b| b.name);
                            let break_note = if hit.hit.block.is_breakable() {
                                "Tap/LMB Break · RMB Place"
                            } else {
                                "Core Bedrock (Unbreakable)"
                            };
                            ui.label(
                                egui::RichText::new(format!(
                                    "{}: {} ({}, {}, {})",
                                    bname,
                                    hit.hit.block.display_name(),
                                    hit.hit.coord.x,
                                    hit.hit.coord.y,
                                    hit.hit.coord.z
                                ))
                                .size(11.0),
                            );
                            ui.label(
                                egui::RichText::new(break_note)
                                    .size(10.5)
                                    .color(egui::Color32::from_rgb(178, 184, 198)),
                            );
                        } else {
                            ui.label(
                                egui::RichText::new("Tap or click any block to excavate")
                                    .size(11.0)
                                    .color(egui::Color32::from_rgb(178, 184, 198)),
                            );
                        }

                        if !show_touch_pads || ui_state.touch_dig_action == TouchDigAction::Place {
                            ui.add_space(3.0);
                            ui.horizontal_wrapped(|ui| {
                                for &blk in BlockId::placeable_palette() {
                                    let label = match blk {
                                        BlockId::RedSandstone => "RedStone",
                                        BlockId::Crystal => "Crystal",
                                        _ => blk.display_name(),
                                    };
                                    let short = label.split_whitespace().next().unwrap_or(label);
                                    if chip_button(
                                        ui,
                                        short,
                                        system.selected_place_block == blk,
                                        show_touch_pads,
                                    )
                                    .clicked()
                                    {
                                        cmds.push(UiCommand::SelectPlaceBlock(blk));
                                    }
                                }
                            });
                        }

                        ui.label(
                            egui::RichText::new(format!(
                                "Dug: {}  ·  Placed: {}",
                                system.dug_total, system.placed_total
                            ))
                            .size(10.5)
                            .color(egui::Color32::from_rgb(160, 170, 186)),
                        );
                    });
            });
    }

    // 4. Mobile Touch Virtual Controls (Bottom-Left Thumbstick + Bottom-Right Thrusters / Zoom)
    if show_touch_pads {
        if camera.mode == CameraMode::FreeRoam6Dof {
            let stick_pos = egui::pos2(12.0, (screen.height() - 118.0).max(120.0));
            egui::Area::new(egui::Id::new("touch_thumbstick"))
                .fixed_pos(stick_pos)
                .show(ctx, |ui| {
                    let (fwd, right) = draw_virtual_thumbstick(ui, 52.0);
                    ui_state.virtual_input.forward = fwd;
                    ui_state.virtual_input.right = right;
                });

            let thr_pos = egui::pos2(
                (screen.width() - 90.0).max(140.0),
                (screen.height() - 138.0).max(120.0),
            );
            egui::Area::new(egui::Id::new("touch_thruster_pad"))
                .fixed_pos(thr_pos)
                .show(ctx, |ui| {
                    egui::Frame::NONE
                        .fill(egui::Color32::from_rgba_unmultiplied(14, 18, 26, 200))
                        .stroke(egui::Stroke::new(
                            1.0_f32,
                            egui::Color32::from_rgba_unmultiplied(92, 186, 245, 76),
                        ))
                        .corner_radius(egui::CornerRadius::same(10))
                        .inner_margin(egui::Margin::symmetric(8, 8))
                        .show(ui, |ui| {
                            ui.vertical(|ui| {
                                let up_resp =
                                    chip_button_sized(ui, "UP", false, egui::vec2(62.0, 36.0));
                                if up_resp.is_pointer_button_down_on() {
                                    ui_state.virtual_input.up += 1.0;
                                }
                                let dn_resp =
                                    chip_button_sized(ui, "DN", false, egui::vec2(62.0, 36.0));
                                if dn_resp.is_pointer_button_down_on() {
                                    ui_state.virtual_input.up -= 1.0;
                                }
                                if chip_button_sized(
                                    ui,
                                    "BOOST",
                                    ui_state.touch_boost_latched,
                                    egui::vec2(62.0, 34.0),
                                )
                                .clicked()
                                {
                                    ui_state.touch_boost_latched = !ui_state.touch_boost_latched;
                                }
                                ui_state.virtual_input.boost = ui_state.touch_boost_latched;
                            });
                        });
                });
        } else {
            // PlanetOrbit mobile quick zoom +/- buttons + gesture hint
            let zoom_pos = egui::pos2(
                (screen.width() - 68.0).max(160.0),
                (screen.height() - 104.0).max(120.0),
            );
            egui::Area::new(egui::Id::new("touch_orbit_zoom"))
                .fixed_pos(zoom_pos)
                .show(ctx, |ui| {
                    egui::Frame::NONE
                        .fill(egui::Color32::from_rgba_unmultiplied(16, 18, 25, 210))
                        .stroke(egui::Stroke::new(
                            1.0_f32,
                            egui::Color32::from_rgba_unmultiplied(245, 200, 110, 64),
                        ))
                        .corner_radius(egui::CornerRadius::same(10))
                        .inner_margin(egui::Margin::symmetric(6, 6))
                        .show(ui, |ui| {
                            ui.vertical(|ui| {
                                let zin = chip_button_sized(ui, "+", false, egui::vec2(42.0, 38.0));
                                if zin.is_pointer_button_down_on() {
                                    ui_state.virtual_input.zoom_delta += 0.45;
                                }
                                let zout = chip_button_sized(ui, "-", false, egui::vec2(42.0, 38.0));
                                if zout.is_pointer_button_down_on() {
                                    ui_state.virtual_input.zoom_delta -= 0.45;
                                }
                            });
                        });
                });

            let hint_pos = egui::pos2(10.0, (screen.height() - 38.0).max(120.0));
            egui::Area::new(egui::Id::new("touch_orbit_hint"))
                .fixed_pos(hint_pos)
                .show(ctx, |ui| {
                    egui::Frame::NONE
                        .fill(egui::Color32::from_rgba_unmultiplied(16, 18, 25, 196))
                        .corner_radius(egui::CornerRadius::same(6))
                        .inner_margin(egui::Margin::symmetric(8, 5))
                        .show(ui, |ui| {
                            ui.label(
                                egui::RichText::new("Drag: Orbit · Pinch: Zoom · Twist: Roll")
                                    .size(10.5)
                                    .color(egui::Color32::from_rgb(192, 198, 210)),
                            );
                        });
                });
        }
    }

    // 5. Controls Drawer
    if ui_state.show_help {
        egui::Window::new("Solar & Touch Controls")
            .collapsible(false)
            .resizable(false)
            .default_width(300.0)
            .anchor(egui::Align2::LEFT_TOP, egui::vec2(10.0, narrow_top_y))
            .show(ctx, |ui| {
                ui.set_max_width((screen.width() - 24.0).min(320.0));
                egui::Grid::new("help_grid")
                    .spacing([12.0, 5.0])
                    .show(ui, |ui| {
                        for (k, v) in [
                            ("1-Finger Drag", "Orbit planet or Free-Roam look"),
                            ("2-Finger Pinch", "Zoom or forward/back thrust"),
                            ("2-Finger Twist", "Roll camera around view axis"),
                            ("Tap (Dig Mode)", "Break or Place voxel block"),
                            ("Tab / Free-Roam", "Switch Orbit <-> 6-DOF Flight"),
                            ("WASD + Space/C", "Thrusters (or on-screen pads)"),
                            ("V / G / Shift", "Match Velocity / Gravity / Boost"),
                            ("1 - 5 / X", "Focus Worlds / Toggle Dig Mode"),
                        ] {
                            ui.label(
                                egui::RichText::new(k)
                                    .strong()
                                    .size(11.0)
                                    .color(egui::Color32::from_rgb(248, 210, 128)),
                            );
                            ui.label(egui::RichText::new(v).size(11.0));
                            ui.end_row();
                        }
                    });
                ui.add_space(6.0);
                ui.horizontal(|ui| {
                    if chip_button(
                        ui,
                        if ui_state.touch_mode {
                            "Touch Pads: ON"
                        } else {
                            "Touch Pads: OFF"
                        },
                        ui_state.touch_mode,
                        show_touch_pads,
                    )
                    .clicked()
                    {
                        ui_state.touch_mode = !ui_state.touch_mode;
                    }
                    if ui.button("Close").clicked() {
                        ui_state.show_help = false;
                    }
                });
            });
    }

    // 6. Procedural Solar System Generator Modal
    if ui_state.show_world_modal {
        egui::Window::new("Generate Solar System")
            .collapsible(false)
            .resizable(false)
            .anchor(egui::Align2::CENTER_CENTER, egui::Vec2::ZERO)
            .show(ctx, |ui| {
                ui.set_max_width((screen.width() - 32.0).min(310.0));
                ui.horizontal(|ui| {
                    ui.label("Seed:");
                    ui.text_edit_singleline(&mut ui_state.draft_seed_str);
                });
                ui.add(
                    egui::Slider::new(&mut ui_state.draft_config.wetness, 0.10..=0.90)
                        .text("Ocean / Wetness"),
                );
                ui.horizontal_wrapped(|ui| {
                    ui.label("Voxel Detail:");
                    for d in [DetailLevel::Compact, DetailLevel::Standard, DetailLevel::Fine] {
                        if chip_button(
                            ui,
                            d.label(),
                            ui_state.draft_config.detail == d,
                            show_touch_pads,
                        )
                        .clicked()
                        {
                            ui_state.draft_config.detail = d;
                        }
                    }
                });
                ui.add_space(6.0);
                ui.horizontal(|ui| {
                    if ui.button("Generate System").clicked() {
                        let parsed = ui_state.draft_seed_str.trim().parse::<u64>().unwrap_or(42);
                        ui_state.draft_config.seed = parsed;
                        cmds.push(UiCommand::RegenerateWorld(ui_state.draft_config.clone()));
                        ui_state.show_world_modal = false;
                    }
                    if ui.button("Cancel").clicked() {
                        ui_state.show_world_modal = false;
                    }
                });
            });
    }

    cmds
}
