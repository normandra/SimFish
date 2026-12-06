use crate::camera::{CameraController, CameraMode};
use crate::sim::solar_system::{RaycastResult, SolarSystem};
use crate::sim::world_config::{DetailLevel, WorldGenConfig};
use crate::voxel::block::BlockId;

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
    visuals.widgets.inactive.fg_stroke = egui::Stroke::new(1.0_f32, egui::Color32::from_rgb(225, 224, 218));
    visuals.widgets.hovered.bg_fill = egui::Color32::from_rgb(56, 62, 78);
    visuals.widgets.active.bg_fill = egui::Color32::from_rgb(212, 152, 54);
    visuals.widgets.inactive.corner_radius = egui::CornerRadius::same(6);
    visuals.widgets.hovered.corner_radius = egui::CornerRadius::same(6);
    visuals.widgets.active.corner_radius = egui::CornerRadius::same(6);
    visuals.window_corner_radius = egui::CornerRadius::same(10);
    style.visuals = visuals;
    ctx.set_style(style);
}

fn chip_button(ui: &mut egui::Ui, label: &str, active: bool) -> egui::Response {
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
            .min_size(egui::vec2(26.0, 25.0)),
    )
}

pub fn draw_ui(
    ctx: &egui::Context,
    ui_state: &mut UiState,
    system: &SolarSystem,
    camera: &CameraController,
    hovered_hit: Option<&RaycastResult>,
) -> Vec<UiCommand> {
    let mut cmds = Vec::new();
    let screen = ctx.screen_rect();
    let narrow = screen.width() < 640.0;

    // 1. Compact Responsive Top Toolbar
    egui::Area::new(egui::Id::new("top_toolbar"))
        .anchor(egui::Align2::LEFT_TOP, egui::vec2(10.0, 10.0))
        .show(ctx, |ui| {
            let max_w = (screen.width() - 20.0).max(200.0);
            ui.set_max_width(max_w);
            egui::Frame::NONE
                .fill(egui::Color32::from_rgba_unmultiplied(16, 18, 25, 234))
                .stroke(egui::Stroke::new(1.0_f32, egui::Color32::from_rgba_unmultiplied(245, 200, 110, 64)))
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
                            if chip_button(ui, lbl, (ui_state.sim_speed - spd).abs() < 0.05).clicked() {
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
                            let active = camera.mode == CameraMode::PlanetOrbit && camera.focus_body == b.id;
                            if chip_button(ui, short, active).clicked() {
                                cmds.push(UiCommand::FocusBody(b.id));
                            }
                        }

                        ui.separator();

                        let cam_lbl = match camera.mode {
                            CameraMode::PlanetOrbit => "Orbit",
                            CameraMode::FreeRoam6Dof => "Free-Roam",
                        };
                        if chip_button(ui, cam_lbl, camera.mode == CameraMode::FreeRoam6Dof).clicked() {
                            cmds.push(UiCommand::ToggleCameraMode);
                        }

                        if chip_button(ui, "Dig", ui_state.dig_mode).clicked() {
                            cmds.push(UiCommand::ToggleDigMode);
                        }

                        if chip_button(ui, "New", ui_state.show_world_modal).clicked() {
                            ui_state.show_world_modal = !ui_state.show_world_modal;
                        }

                        if chip_button(ui, "?", ui_state.show_help).clicked() {
                            ui_state.show_help = !ui_state.show_help;
                        }
                    });
                });
        });

    // 2. Dig Mode Palette + Voxel Inspector Pill (Top-Right on desktop, cleanly below TopBar on narrow portrait)
    if ui_state.dig_mode {
        let anchor_dir = if narrow {
            egui::Align2::LEFT_TOP
        } else {
            egui::Align2::RIGHT_TOP
        };
        let off = if narrow {
            egui::vec2(10.0, 82.0)
        } else {
            egui::vec2(-10.0, 10.0)
        };
        egui::Area::new(egui::Id::new("dig_panel"))
            .anchor(anchor_dir, off)
            .show(ctx, |ui| {
                ui.set_max_width(if narrow { (screen.width() - 20.0).min(270.0) } else { 250.0 });
                egui::Frame::NONE
                    .fill(egui::Color32::from_rgba_unmultiplied(16, 18, 25, 234))
                    .stroke(egui::Stroke::new(1.0_f32, egui::Color32::from_rgba_unmultiplied(245, 200, 110, 74)))
                    .corner_radius(egui::CornerRadius::same(8))
                    .inner_margin(egui::Margin::symmetric(10, 8))
                    .show(ui, |ui| {
                        ui.label(
                            egui::RichText::new("Voxel Excavation [X]")
                                .strong()
                                .size(13.0)
                                .color(egui::Color32::from_rgb(248, 210, 128)),
                        );
                        if let Some(hit) = hovered_hit {
                            let bname = system
                                .bodies
                                .get(hit.body_id)
                                .map_or("World", |b| b.name);
                            let break_note = if hit.hit.block.is_breakable() {
                                "LMB Dig · RMB Place"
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
                                .size(11.5),
                            );
                            ui.label(
                                egui::RichText::new(break_note)
                                    .size(11.0)
                                    .color(egui::Color32::from_rgb(178, 184, 198)),
                            );
                        } else {
                            ui.label(
                                egui::RichText::new("Point at any planet block to excavate")
                                    .size(11.0)
                                    .color(egui::Color32::from_rgb(178, 184, 198)),
                            );
                        }

                        ui.add_space(4.0);
                        ui.label(egui::RichText::new("Place Block (RMB):").size(11.0));
                        ui.horizontal_wrapped(|ui| {
                            for &blk in BlockId::placeable_palette() {
                                let label = match blk {
                                    BlockId::RedSandstone => "RedStone",
                                    BlockId::Crystal => "Crystal",
                                    _ => blk.display_name(),
                                };
                                let short = label.split_whitespace().next().unwrap_or(label);
                                if chip_button(ui, short, system.selected_place_block == blk).clicked() {
                                    cmds.push(UiCommand::SelectPlaceBlock(blk));
                                }
                            }
                        });
                        ui.add_space(2.0);
                        ui.label(
                            egui::RichText::new(format!(
                                "Dug: {}  ·  Placed: {}",
                                system.dug_total, system.placed_total
                            ))
                            .size(11.0)
                            .color(egui::Color32::from_rgb(160, 170, 186)),
                        );
                    });
            });
    }

    // 3. Outer Wilds Free-Roam Telemetry HUD (Bottom-Left)
    if camera.mode == CameraMode::FreeRoam6Dof {
        egui::Area::new(egui::Id::new("freeroam_hud"))
            .anchor(egui::Align2::LEFT_BOTTOM, egui::vec2(10.0, -10.0))
            .show(ctx, |ui| {
                ui.set_max_width((screen.width() - 20.0).min(360.0));
                egui::Frame::NONE
                    .fill(egui::Color32::from_rgba_unmultiplied(14, 18, 26, 234))
                    .stroke(egui::Stroke::new(1.0_f32, egui::Color32::from_rgba_unmultiplied(92, 186, 245, 86)))
                    .corner_radius(egui::CornerRadius::same(8))
                    .inner_margin(egui::Margin::symmetric(10, 7))
                    .show(ui, |ui| {
                        let near = system.bodies.get(camera.nearest_body_idx);
                        let near_name = near.map_or("Deep Space", |b| b.name);
                        let rel_vel = near.map_or(camera.vel.length(), |b| (camera.vel - b.vel).length());
                        ui.horizontal_wrapped(|ui| {
                            ui.label(
                                egui::RichText::new(format!(
                                    "NEAR: {} ({:.1}m) · REL VEL: {:.1} m/s · GRAV: {:.2}g",
                                    near_name, camera.nearest_altitude_m, rel_vel, camera.local_gravity_g
                                ))
                                .size(11.5)
                                .color(egui::Color32::from_rgb(185, 224, 248)),
                            );
                        });
                        ui.horizontal_wrapped(|ui| {
                            if chip_button(ui, "Match Vel [V]", camera.match_velocity_enabled).clicked() {
                                cmds.push(UiCommand::MatchNearestVelocity);
                            }
                            if chip_button(ui, "Gravity [G]", camera.gravity_enabled).clicked() {
                                cmds.push(UiCommand::ToggleFreeRoamGravity);
                            }
                            ui.label(
                                egui::RichText::new(format!(
                                    "{} chunks · {} tris",
                                    ui_state.last_chunks_drawn, ui_state.last_tris_drawn
                                ))
                                .size(10.5)
                                .color(egui::Color32::from_rgb(138, 148, 166)),
                            );
                        });
                    });
            });
    }

    // 4. Controls Drawer
    if ui_state.show_help {
        egui::Window::new("Solar & Voxel Controls")
            .collapsible(false)
            .resizable(false)
            .default_width(290.0)
            .anchor(egui::Align2::LEFT_TOP, egui::vec2(10.0, if narrow { 82.0 } else { 52.0 }))
            .show(ctx, |ui| {
                egui::Grid::new("help_grid").spacing([14.0, 5.0]).show(ui, |ui| {
                    for (k, v) in [
                        ("Tab", "Switch Orbit / 6-DOF Free-Roam"),
                        ("1 - 5", "Focus Helios / Dune / Terra / Ember / Rime"),
                        ("WASD", "Orbit sphere (Orbit) or Thrust (Free-Roam)"),
                        ("Space / C", "Up / Down thruster in Free-Roam"),
                        ("Q / E", "Roll spacecraft / camera"),
                        ("Shift", "4x thruster boost in Free-Roam"),
                        ("V / G", "Match target velocity / Toggle N-body gravity"),
                        ("X / Dig", "Toggle Minecraft Dig & Place mode"),
                        ("RMB Drag", "Look / orbit camera"),
                        ("Scroll", "Zoom or forward impulse"),
                    ] {
                        ui.label(egui::RichText::new(k).strong().size(11.5).color(egui::Color32::from_rgb(248, 210, 128)));
                        ui.label(egui::RichText::new(v).size(11.5));
                        ui.end_row();
                    }
                });
                ui.add_space(4.0);
                if ui.button("Close").clicked() {
                    ui_state.show_help = false;
                }
            });
    }

    // 5. Procedural Solar System Generator Modal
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
                ui.horizontal(|ui| {
                    ui.label("Voxel Detail:");
                    for d in [DetailLevel::Compact, DetailLevel::Standard, DetailLevel::Fine] {
                        if chip_button(ui, d.label(), ui_state.draft_config.detail == d).clicked() {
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
