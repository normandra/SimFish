use crate::camera::{CameraController, CameraMode};
use crate::sim::society::{pair_key, RelationKind};
use crate::sim::solar_system::{PickedEntity, PlayerAction, RaycastResult, SolarSystem};
use crate::sim::world_config::{DetailLevel, StartEra, WorldGenConfig};
use crate::voxel::block::BlockId;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TouchDigAction {
    Break,
    Place,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SocietyTab {
    Roster,
    Bonds,
    FamilyTree,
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
    SelectEntity(Option<PickedEntity>),
    ToggleFollowColonist(u64),
    PossessColonist(u64),
    ReleasePossession,
    PossessedAction(PlayerAction),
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
    pub show_colony_drawer: bool,
    pub show_history_drawer: bool,
    pub society_tab: SocietyTab,
    pub selected_entity: Option<PickedEntity>,
    pub show_chat_input: bool,
    pub chat_draft: String,
    pub draft_config: WorldGenConfig,
    pub draft_seed_str: String,
    pub last_chunks_drawn: usize,
    pub last_chunks_culled: usize,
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
            show_colony_drawer: false,
            show_history_drawer: false,
            society_tab: SocietyTab::Roster,
            selected_entity: None,
            show_chat_input: false,
            chat_draft: String::new(),
            draft_config: config,
            draft_seed_str,
            last_chunks_drawn: 0,
            last_chunks_culled: 0,
            last_tris_drawn: 0,
        }
    }
}

fn draw_need_bar(ui: &mut egui::Ui, label: &str, pct: f32, col: egui::Color32) {
    let frac = (pct / 100.0).clamp(0.0, 1.0);
    ui.horizontal(|ui| {
        ui.allocate_ui_with_layout(
            egui::vec2(52.0, 14.0),
            egui::Layout::left_to_right(egui::Align::Center),
            |ui| {
                ui.label(
                    egui::RichText::new(label)
                        .size(10.5)
                        .color(egui::Color32::from_rgb(185, 192, 206)),
                );
            },
        );
        let (rect, _) = ui.allocate_exact_size(egui::vec2(118.0, 8.0), egui::Sense::hover());
        let p = ui.painter();
        p.rect_filled(rect, 3.0, egui::Color32::from_rgb(30, 34, 46));
        let fill_col = if frac < 0.28 {
            egui::Color32::from_rgb(228, 86, 72)
        } else {
            col
        };
        let fill_rect = egui::Rect::from_min_size(
            rect.min,
            egui::vec2(rect.width() * frac, rect.height()),
        );
        p.rect_filled(fill_rect, 3.0, fill_col);
    });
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

fn tinted_button(
    ui: &mut egui::Ui,
    label: &str,
    fill: egui::Color32,
    text_col: egui::Color32,
    touch_tall: bool,
) -> egui::Response {
    let h = if touch_tall { 31.0 } else { 25.0 };
    ui.add(
        egui::Button::new(egui::RichText::new(label).size(12.0).strong().color(text_col))
            .fill(fill)
            .min_size(egui::vec2(28.0, h)),
    )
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
    let narrow = screen.width() < 760.0;
    let show_touch_pads = ui_state.touch_mode || screen.width() < 640.0;
    let possessing = system.possessed_colonist_id;

    // 1A. Top-Left Group: World & Time Bar (Sim Day, Time Speed, Celestial Body Focus)
    let world_bar_resp = egui::Area::new(egui::Id::new("world_time_bar"))
        .anchor(egui::Align2::LEFT_TOP, egui::vec2(10.0, 8.0))
        .show(ctx, |ui| {
            let max_w = (screen.width() - 20.0).max(200.0);
            ui.set_max_width(max_w);
            egui::Frame::NONE
                .fill(egui::Color32::from_rgba_unmultiplied(15, 18, 26, 236))
                .stroke(egui::Stroke::new(
                    1.0_f32,
                    egui::Color32::from_rgba_unmultiplied(245, 200, 110, 64),
                ))
                .corner_radius(egui::CornerRadius::same(8))
                .inner_margin(egui::Margin::symmetric(8, 5))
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
                            let active = possessing.is_none()
                                && camera.mode == CameraMode::PlanetOrbit
                                && camera.focus_body == b.id;
                            if chip_button(ui, short, active, show_touch_pads).clicked() {
                                cmds.push(UiCommand::FocusBody(b.id));
                            }
                        }
                    });
                });
        });

    let world_bottom = world_bar_resp.response.rect.bottom();

    // 1B. Top-Right Group: Modes, Society & System Bar (Desktop: Top-Right; Mobile: Stacked cleanly below World bar)
    let (modes_anchor, modes_off) = if narrow {
        (egui::Align2::LEFT_TOP, egui::vec2(10.0, world_bottom + 6.0))
    } else {
        (egui::Align2::RIGHT_TOP, egui::vec2(-10.0, 8.0))
    };
    let modes_bar_resp = egui::Area::new(egui::Id::new("modes_views_bar"))
        .anchor(modes_anchor, modes_off)
        .show(ctx, |ui| {
            let max_w = (screen.width() - 20.0).max(200.0);
            ui.set_max_width(max_w);
            egui::Frame::NONE
                .fill(egui::Color32::from_rgba_unmultiplied(15, 18, 26, 236))
                .stroke(egui::Stroke::new(
                    1.0_f32,
                    egui::Color32::from_rgba_unmultiplied(110, 198, 248, 68),
                ))
                .corner_radius(egui::CornerRadius::same(8))
                .inner_margin(egui::Margin::symmetric(8, 5))
                .show(ui, |ui| {
                    ui.horizontal_wrapped(|ui| {
                        if let Some(pid) = possessing {
                            let pname = system
                                .colonists
                                .iter()
                                .find(|c| c.id == pid)
                                .map_or("Human", |c| c.name.as_str());
                            if tinted_button(
                                ui,
                                &format!("Playing: {}", pname),
                                egui::Color32::from_rgb(42, 178, 162),
                                egui::Color32::from_rgb(12, 18, 20),
                                show_touch_pads,
                            )
                            .clicked()
                            {
                                cmds.push(UiCommand::SelectEntity(Some(PickedEntity::Colonist(pid))));
                            }
                        }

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

                        ui.separator();

                        if chip_button(ui, "History", ui_state.show_history_drawer, show_touch_pads)
                            .clicked()
                        {
                            ui_state.show_history_drawer = !ui_state.show_history_drawer;
                        }

                        if chip_button(ui, "Society", ui_state.show_colony_drawer, show_touch_pads)
                            .clicked()
                        {
                            ui_state.show_colony_drawer = !ui_state.show_colony_drawer;
                        }

                        ui.separator();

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

    let modes_bottom = modes_bar_resp.response.rect.bottom();
    let left_top_y = if narrow {
        modes_bottom + 6.0
    } else {
        world_bottom + 6.0
    };
    let right_top_y = modes_bottom + 6.0;
    let narrow_top_y = left_top_y;
    let mut narrow_after_telemetry_y = narrow_top_y;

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
        let fr_resp = egui::Area::new(egui::Id::new("freeroam_hud"))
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
                                        "{} chunks ({} culled) · {} tris",
                                        ui_state.last_chunks_drawn,
                                        ui_state.last_chunks_culled,
                                        ui_state.last_tris_drawn
                                    ))
                                    .size(10.5)
                                    .color(egui::Color32::from_rgb(138, 148, 166)),
                                );
                            }
                        });
                    });
            });
        if show_touch_pads {
            narrow_after_telemetry_y = fr_resp.response.rect.bottom() + 6.0;
        }
    }

    // 3. Dig Mode Palette + Tap/Mouse Action Toggle (Break / Place)
    let mut dig_bottom_y = right_top_y;
    if ui_state.dig_mode {
        let anchor_dir = if narrow {
            egui::Align2::LEFT_TOP
        } else {
            egui::Align2::RIGHT_TOP
        };
        let off = if narrow {
            egui::vec2(10.0, narrow_after_telemetry_y)
        } else {
            egui::vec2(-10.0, right_top_y)
        };
        let dig_resp = egui::Area::new(egui::Id::new("dig_panel"))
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
                    });
            });
        dig_bottom_y = dig_resp.response.rect.bottom() + 6.0;
        if narrow {
            narrow_after_telemetry_y = dig_bottom_y;
        }
    }

    // 3b-i. World History Highlights Chronicle Drawer
    if ui_state.show_history_drawer {
        let hist_x = 10.0;
        egui::Area::new(egui::Id::new("history_chronicle"))
            .anchor(egui::Align2::LEFT_TOP, egui::vec2(hist_x, narrow_top_y))
            .show(ctx, |ui| {
                ui.set_max_width((screen.width() - 20.0).min(310.0));
                egui::Frame::NONE
                    .fill(egui::Color32::from_rgba_unmultiplied(15, 18, 26, 240))
                    .stroke(egui::Stroke::new(
                        1.0_f32,
                        egui::Color32::from_rgba_unmultiplied(245, 200, 110, 80),
                    ))
                    .corner_radius(egui::CornerRadius::same(9))
                    .inner_margin(egui::Margin::symmetric(10, 8))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            ui.label(
                                egui::RichText::new(format!(
                                    "World Chronicle · {} Tribes",
                                    system.tribes.len()
                                ))
                                .strong()
                                .size(12.5)
                                .color(egui::Color32::from_rgb(248, 210, 128)),
                            );
                            if chip_button(ui, "X", false, show_touch_pads).clicked() {
                                ui_state.show_history_drawer = false;
                            }
                        });
                        ui.add_space(2.0);
                        egui::ScrollArea::vertical().max_height(220.0).show(ui, |ui| {
                            if system.history.is_empty() {
                                ui.label(
                                    egui::RichText::new("History unfolds as colonists explore...")
                                        .size(11.0)
                                        .color(egui::Color32::from_rgb(165, 174, 190)),
                                );
                            } else {
                                for h in &system.history {
                                    ui.horizontal_wrapped(|ui| {
                                        let txt = format!("D{} · {}", h.day, h.summary);
                                        if let Some(eid) = h.entity_id {
                                            if ui
                                                .add(egui::Button::new(
                                                    egui::RichText::new(txt).size(10.8).color(
                                                        egui::Color32::from_rgb(218, 224, 236),
                                                    ),
                                                ))
                                                .clicked()
                                            {
                                                if system.colonists.iter().any(|c| c.id == eid && c.alive) {
                                                    cmds.push(UiCommand::SelectEntity(Some(
                                                        PickedEntity::Colonist(eid),
                                                    )));
                                                } else if system.structures.iter().any(|s| s.id == eid) {
                                                    cmds.push(UiCommand::SelectEntity(Some(
                                                        PickedEntity::Structure(eid),
                                                    )));
                                                }
                                            }
                                        } else {
                                            ui.label(
                                                egui::RichText::new(txt)
                                                    .size(10.8)
                                                    .color(egui::Color32::from_rgb(200, 208, 220)),
                                            );
                                        }
                                    });
                                }
                            }
                        });
                    });
            });
    }

    // 3b-ii. Society Drawer: Roster / Bonds Graph / Family Tree
    if ui_state.show_colony_drawer {
        let alive_cnt = system.colonists.iter().filter(|c| c.alive).count();
        let bonds_off = if ui_state.show_history_drawer && !narrow {
            egui::vec2(330.0, narrow_top_y)
        } else {
            egui::vec2(10.0, narrow_top_y)
        };
        egui::Area::new(egui::Id::new("colony_roster"))
            .anchor(egui::Align2::LEFT_TOP, bonds_off)
            .show(ctx, |ui| {
                ui.set_max_width((screen.width() - 20.0).min(315.0));
                egui::Frame::NONE
                    .fill(egui::Color32::from_rgba_unmultiplied(16, 18, 25, 242))
                    .stroke(egui::Stroke::new(
                        1.0_f32,
                        egui::Color32::from_rgba_unmultiplied(245, 200, 110, 72),
                    ))
                    .corner_radius(egui::CornerRadius::same(9))
                    .inner_margin(egui::Margin::symmetric(10, 8))
                    .show(ui, |ui| {
                        ui.horizontal_wrapped(|ui| {
                            ui.label(
                                egui::RichText::new(format!("Society · {} Alive", alive_cnt))
                                    .strong()
                                    .size(12.5)
                                    .color(egui::Color32::from_rgb(248, 210, 128)),
                            );
                            if chip_button(
                                ui,
                                "Roster",
                                ui_state.society_tab == SocietyTab::Roster,
                                show_touch_pads,
                            )
                            .clicked()
                            {
                                ui_state.society_tab = SocietyTab::Roster;
                            }
                            if chip_button(
                                ui,
                                "Bonds",
                                ui_state.society_tab == SocietyTab::Bonds,
                                show_touch_pads,
                            )
                            .clicked()
                            {
                                ui_state.society_tab = SocietyTab::Bonds;
                            }
                            if chip_button(
                                ui,
                                "Tree",
                                ui_state.society_tab == SocietyTab::FamilyTree,
                                show_touch_pads,
                            )
                            .clicked()
                            {
                                ui_state.society_tab = SocietyTab::FamilyTree;
                            }
                            if chip_button(ui, "X", false, show_touch_pads).clicked() {
                                ui_state.show_colony_drawer = false;
                            }
                        });

                        ui.add_space(4.0);
                        match ui_state.society_tab {
                            SocietyTab::Roster => {
                                egui::ScrollArea::vertical().max_height(215.0).show(ui, |ui| {
                                    for c in system.colonists.iter().filter(|c| c.alive) {
                                        let selected = matches!(
                                            ui_state.selected_entity,
                                            Some(PickedEntity::Colonist(id)) if id == c.id
                                        );
                                        let is_possessed = possessing == Some(c.id);
                                        ui.horizontal(|ui| {
                                            if chip_button(ui, &c.name, selected, show_touch_pads)
                                                .clicked()
                                            {
                                                cmds.push(UiCommand::SelectEntity(Some(
                                                    PickedEntity::Colonist(c.id),
                                                )));
                                            }
                                            if tinted_button(
                                                ui,
                                                if is_possessed { "Playing" } else { "Play" },
                                                if is_possessed {
                                                    egui::Color32::from_rgb(42, 178, 162)
                                                } else {
                                                    egui::Color32::from_rgb(42, 54, 72)
                                                },
                                                if is_possessed {
                                                    egui::Color32::from_rgb(12, 18, 20)
                                                } else {
                                                    egui::Color32::from_rgb(180, 232, 224)
                                                },
                                                show_touch_pads,
                                            )
                                            .clicked()
                                            {
                                                if is_possessed {
                                                    cmds.push(UiCommand::ReleasePossession);
                                                } else {
                                                    cmds.push(UiCommand::PossessColonist(c.id));
                                                }
                                            }
                                            ui.label(
                                                egui::RichText::new(c.action.label())
                                                    .size(10.5)
                                                    .color(egui::Color32::from_rgb(178, 188, 204)),
                                            );
                                        });
                                    }
                                });
                            }
                            SocietyTab::Bonds => {
                                let w = 285.0_f32.min(screen.width() - 42.0);
                                let h = 215.0_f32;
                                let (rect, resp) = ui.allocate_exact_size(
                                    egui::vec2(w, h),
                                    egui::Sense::click(),
                                );
                                let p = ui.painter_at(rect);
                                p.rect_filled(
                                    rect,
                                    6.0,
                                    egui::Color32::from_rgba_unmultiplied(10, 12, 18, 220),
                                );

                                let people: Vec<_> = system.colonists.iter().take(18).collect();
                                let n = people.len().max(1);
                                let c_pt = rect.center();
                                let rad = (w.min(h) * 0.36).max(35.0);
                                let mut positions = std::collections::HashMap::new();
                                for (idx, c) in people.iter().enumerate() {
                                    let ang = (idx as f32 / n as f32) * std::f32::consts::TAU
                                        - std::f32::consts::FRAC_PI_2;
                                    positions.insert(
                                        c.id,
                                        c_pt + egui::vec2(ang.cos() * rad, ang.sin() * rad),
                                    );
                                }

                                // Draw edges between bonded colonists
                                for i in 0..people.len() {
                                    for j in (i + 1)..people.len() {
                                        let a = people[i].id;
                                        let b = people[j].id;
                                        if let Some(rel) = system.relations.get(&pair_key(a, b)) {
                                            if rel.kind == RelationKind::Stranger {
                                                continue;
                                            }
                                            let edge_col = match rel.kind {
                                                RelationKind::Partner => {
                                                    egui::Color32::from_rgb(245, 200, 72)
                                                }
                                                RelationKind::Friend => {
                                                    egui::Color32::from_rgb(84, 206, 124)
                                                }
                                                RelationKind::ParentChild => {
                                                    egui::Color32::from_rgb(96, 182, 245)
                                                }
                                                RelationKind::Rival => {
                                                    egui::Color32::from_rgb(232, 86, 74)
                                                }
                                                _ => egui::Color32::from_rgba_unmultiplied(
                                                    150, 160, 180, 90,
                                                ),
                                            };
                                            p.line_segment(
                                                [positions[&a], positions[&b]],
                                                egui::Stroke::new(1.6_f32, edge_col),
                                            );
                                        }
                                    }
                                }

                                // Draw nodes & handle clicks
                                let click_pos =
                                    if resp.clicked() { resp.interact_pointer_pos() } else { None };
                                for c in people {
                                    let pt = positions[&c.id];
                                    let nc = if c.alive {
                                        egui::Color32::from_rgb(
                                            (c.tunic_color[0] * 255.0) as u8,
                                            (c.tunic_color[1] * 255.0) as u8,
                                            (c.tunic_color[2] * 255.0) as u8,
                                        )
                                    } else {
                                        egui::Color32::from_rgb(100, 104, 114)
                                    };
                                    p.circle_filled(pt, 10.5, nc);
                                    if matches!(
                                        ui_state.selected_entity,
                                        Some(PickedEntity::Colonist(id)) if id == c.id
                                    ) {
                                        p.circle_stroke(
                                            pt,
                                            13.0,
                                            egui::Stroke::new(2.0_f32, egui::Color32::GOLD),
                                        );
                                    }
                                    let short_n = if c.alive {
                                        c.name.chars().take(5).collect::<String>()
                                    } else {
                                        format!("{}†", c.name.chars().take(4).collect::<String>())
                                    };
                                    p.text(
                                        pt + egui::vec2(0.0, 15.0),
                                        egui::Align2::CENTER_TOP,
                                        short_n,
                                        egui::FontId::proportional(9.5),
                                        egui::Color32::from_rgb(225, 228, 236),
                                    );
                                    if let Some(cp) = click_pos {
                                        if cp.distance(pt) <= 15.0 {
                                            cmds.push(UiCommand::SelectEntity(Some(
                                                PickedEntity::Colonist(c.id),
                                            )));
                                        }
                                    }
                                }
                            }
                            SocietyTab::FamilyTree => {
                                let w = 285.0_f32.min(screen.width() - 42.0);
                                let h = 215.0_f32;
                                let (rect, resp) = ui.allocate_exact_size(
                                    egui::vec2(w, h),
                                    egui::Sense::click(),
                                );
                                let p = ui.painter_at(rect);
                                p.rect_filled(
                                    rect,
                                    6.0,
                                    egui::Color32::from_rgba_unmultiplied(10, 12, 18, 220),
                                );

                                let max_gen = system
                                    .colonists
                                    .iter()
                                    .map(|c| c.generation)
                                    .max()
                                    .unwrap_or(0)
                                    .max(1);
                                let mut node_pos = std::collections::HashMap::new();
                                for gen in 0..=max_gen {
                                    let row: Vec<_> = system
                                        .colonists
                                        .iter()
                                        .filter(|c| c.generation == gen)
                                        .collect();
                                    let row_y = rect.top()
                                        + 24.0
                                        + (gen as f32 / max_gen as f32) * (h - 52.0);
                                    let cnt = row.len().max(1);
                                    for (idx, c) in row.iter().enumerate() {
                                        let x = rect.left()
                                            + ((idx as f32 + 0.5) / cnt as f32) * w;
                                        node_pos.insert(c.id, egui::pos2(x, row_y));
                                    }
                                }

                                // Lineage edges parent -> child
                                for c in &system.colonists {
                                    if let Some(&child_p) = node_pos.get(&c.id) {
                                        for par in [c.parent_a, c.parent_b].into_iter().flatten() {
                                            if let Some(&par_p) = node_pos.get(&par) {
                                                p.line_segment(
                                                    [par_p, child_p],
                                                    egui::Stroke::new(
                                                        1.5_f32,
                                                        egui::Color32::from_rgba_unmultiplied(
                                                            132, 198, 245, 190,
                                                        ),
                                                    ),
                                                );
                                            }
                                        }
                                    }
                                }

                                let click_pos =
                                    if resp.clicked() { resp.interact_pointer_pos() } else { None };
                                for c in &system.colonists {
                                    let Some(&pt) = node_pos.get(&c.id) else {
                                        continue;
                                    };
                                    let col = if c.alive {
                                        egui::Color32::from_rgb(
                                            (c.tunic_color[0] * 255.0) as u8,
                                            (c.tunic_color[1] * 255.0) as u8,
                                            (c.tunic_color[2] * 255.0) as u8,
                                        )
                                    } else {
                                        egui::Color32::from_rgb(92, 96, 108)
                                    };
                                    p.circle_filled(pt, 9.0, col);
                                    let lbl = if c.alive {
                                        c.name.chars().take(6).collect::<String>()
                                    } else {
                                        format!("{}†", c.name.chars().take(5).collect::<String>())
                                    };
                                    p.text(
                                        pt + egui::vec2(0.0, 11.0),
                                        egui::Align2::CENTER_TOP,
                                        lbl,
                                        egui::FontId::proportional(9.5),
                                        egui::Color32::from_rgb(225, 228, 236),
                                    );
                                    if let Some(cp) = click_pos {
                                        if cp.distance(pt) <= 14.0 {
                                            cmds.push(UiCommand::SelectEntity(Some(
                                                PickedEntity::Colonist(c.id),
                                            )));
                                        }
                                    }
                                }
                            }
                        }
                    });
            });
    }

    // 3c. Selected Colonist or Structure Inspector Card (anchored below Top-Right Modes / Dig Panel)
    if let Some(sel) = ui_state.selected_entity.clone() {
        let insp_anchor = if narrow {
            egui::Align2::LEFT_TOP
        } else {
            egui::Align2::RIGHT_TOP
        };
        let insp_off = if narrow {
            egui::vec2(10.0, narrow_after_telemetry_y)
        } else if ui_state.dig_mode {
            egui::vec2(-10.0, dig_bottom_y)
        } else {
            egui::vec2(-10.0, right_top_y)
        };
        egui::Area::new(egui::Id::new("entity_inspector"))
            .anchor(insp_anchor, insp_off)
            .show(ctx, |ui| {
                ui.set_max_width((screen.width() - 20.0).min(280.0));
                egui::Frame::NONE
                    .fill(egui::Color32::from_rgba_unmultiplied(15, 18, 26, 240))
                    .stroke(egui::Stroke::new(
                        1.0_f32,
                        egui::Color32::from_rgba_unmultiplied(110, 198, 248, 86),
                    ))
                    .corner_radius(egui::CornerRadius::same(9))
                    .inner_margin(egui::Margin::symmetric(10, 8))
                    .show(ui, |ui| match sel {
                        PickedEntity::Colonist(cid) => {
                            if let Some(col) = system.colonists.iter().find(|c| c.id == cid) {
                                let is_possessed = possessing == Some(cid);
                                ui.horizontal_wrapped(|ui| {
                                    ui.label(
                                        egui::RichText::new(format!(
                                            "{} · {}y",
                                            col.name,
                                            col.age_days.floor() as u32
                                        ))
                                        .strong()
                                        .size(13.0)
                                        .color(egui::Color32::from_rgb(248, 210, 128)),
                                    );
                                    if col.alive {
                                        if tinted_button(
                                            ui,
                                            if is_possessed { "Release" } else { "Possess" },
                                            if is_possessed {
                                                egui::Color32::from_rgb(206, 84, 72)
                                            } else {
                                                egui::Color32::from_rgb(42, 178, 162)
                                            },
                                            egui::Color32::from_rgb(14, 16, 18),
                                            show_touch_pads,
                                        )
                                        .clicked()
                                        {
                                            if is_possessed {
                                                cmds.push(UiCommand::ReleasePossession);
                                            } else {
                                                cmds.push(UiCommand::PossessColonist(cid));
                                            }
                                        }
                                    }
                                    let following = camera.follow_colonist_id == Some(cid);
                                    if chip_button(ui, "Follow [F]", following, show_touch_pads)
                                        .clicked()
                                    {
                                        cmds.push(UiCommand::ToggleFollowColonist(cid));
                                    }
                                    if chip_button(ui, "X", false, show_touch_pads).clicked() {
                                        cmds.push(UiCommand::SelectEntity(None));
                                    }
                                });
                                let mode_line = if is_possessed {
                                    "Player Controlled".to_string()
                                } else {
                                    format!("{} -> {}", col.goal.label(), col.action.label())
                                };
                                ui.label(
                                    egui::RichText::new(mode_line)
                                    .size(11.0)
                                    .color(if is_possessed {
                                        egui::Color32::from_rgb(104, 240, 224)
                                    } else {
                                        egui::Color32::from_rgb(176, 216, 242)
                                    }),
                                );
                                let tribe_lbl = col
                                    .tribe_id
                                    .and_then(|tid| system.tribes.iter().find(|t| t.id == tid))
                                    .map_or("Independent", |t| t.name.as_str());
                                let status_line = if col.alive {
                                    format!("{} · {} · Gen {}", tribe_lbl, col.weapon.label(), col.generation)
                                } else {
                                    format!(
                                        "Deceased ({})",
                                        col.cause_of_death.as_deref().unwrap_or("Unknown")
                                    )
                                };
                                ui.label(
                                    egui::RichText::new(status_line)
                                        .size(10.2)
                                        .color(egui::Color32::from_rgb(185, 192, 206)),
                                );
                                ui.add_space(3.0);
                                draw_need_bar(
                                    ui,
                                    "Health",
                                    col.health,
                                    egui::Color32::from_rgb(228, 92, 92),
                                );
                                draw_need_bar(
                                    ui,
                                    "Food",
                                    col.hunger,
                                    egui::Color32::from_rgb(104, 198, 118),
                                );
                                draw_need_bar(
                                    ui,
                                    "Warmth",
                                    col.warmth,
                                    egui::Color32::from_rgb(242, 168, 74),
                                );
                                draw_need_bar(
                                    ui,
                                    "Energy",
                                    col.energy,
                                    egui::Color32::from_rgb(96, 178, 238),
                                );
                                draw_need_bar(
                                    ui,
                                    "Social",
                                    col.social,
                                    egui::Color32::from_rgb(206, 138, 224),
                                );
                                ui.add_space(4.0);
                                let techs = col.tech.known_sorted();
                                if !techs.is_empty() {
                                    let names: Vec<&str> =
                                        techs.iter().map(|t| t.display_name()).collect();
                                    ui.label(
                                        egui::RichText::new(format!("Knows: {}", names.join(" · ")))
                                            .size(10.5)
                                            .color(egui::Color32::from_rgb(218, 206, 172)),
                                    );
                                }
                                if !col.biography.is_empty() {
                                    ui.add_space(2.0);
                                    for b in col.biography.iter().rev().take(3) {
                                        ui.label(
                                            egui::RichText::new(b)
                                                .size(10.0)
                                                .color(egui::Color32::from_rgb(164, 172, 186)),
                                        );
                                    }
                                }
                            } else {
                                cmds.push(UiCommand::SelectEntity(None));
                            }
                        }
                        PickedEntity::Structure(sid) => {
                            if let Some(st) = system.structures.iter().find(|s| s.id == sid) {
                                ui.horizontal(|ui| {
                                    ui.label(
                                        egui::RichText::new(&st.label)
                                            .strong()
                                            .size(13.0)
                                            .color(egui::Color32::from_rgb(248, 210, 128)),
                                    );
                                    if chip_button(ui, "X", false, show_touch_pads).clicked() {
                                        cmds.push(UiCommand::SelectEntity(None));
                                    }
                                });
                                ui.label(
                                    egui::RichText::new(format!(
                                        "{} · Built Day {}",
                                        st.kind.display_name(),
                                        st.built_day
                                    ))
                                    .size(11.0)
                                    .color(egui::Color32::from_rgb(176, 216, 242)),
                                );
                                if !st.epitaph.is_empty() {
                                    ui.label(egui::RichText::new(&st.epitaph).size(10.5));
                                }
                            } else {
                                cmds.push(UiCommand::SelectEntity(None));
                            }
                        }
                    });
            });
    }

    // 3d. Human Possession Action Dock (Desktop: Bottom-Center; Mobile: Clean Top Strip)
    if let Some(pid) = possessing {
        if let Some(col) = system.colonists.iter().find(|c| c.id == pid && c.alive) {
            let (dock_anchor, dock_off, dock_max_w) = if show_touch_pads {
                (
                    egui::Align2::LEFT_TOP,
                    egui::vec2(10.0, narrow_after_telemetry_y),
                    (screen.width() - 20.0).min(460.0),
                )
            } else {
                (
                    egui::Align2::CENTER_BOTTOM,
                    egui::vec2(0.0, -10.0),
                    (screen.width() - 40.0).min(660.0),
                )
            };
            egui::Area::new(egui::Id::new("possession_dock"))
                .anchor(dock_anchor, dock_off)
                .show(ctx, |ui| {
                    ui.set_max_width(dock_max_w);
                    egui::Frame::NONE
                        .fill(egui::Color32::from_rgba_unmultiplied(12, 18, 24, 242))
                        .stroke(egui::Stroke::new(
                            1.2_f32,
                            egui::Color32::from_rgba_unmultiplied(64, 224, 208, 118),
                        ))
                        .corner_radius(egui::CornerRadius::same(10))
                        .inner_margin(egui::Margin::symmetric(12, 8))
                        .show(ui, |ui| {
                            if let Some(last_line) = system.possession_feed.front() {
                                ui.label(
                                    egui::RichText::new(last_line)
                                        .size(11.0)
                                        .color(egui::Color32::from_rgb(138, 236, 220)),
                                );
                            }
                            ui.horizontal_wrapped(|ui| {
                                ui.label(
                                    egui::RichText::new(format!(
                                        "{} · HP {:.0}% · {} · W:{} S:{} I:{} F:{}",
                                        col.name,
                                        col.health,
                                        col.weapon.label(),
                                        col.wood,
                                        col.stone,
                                        col.iron,
                                        col.food
                                    ))
                                    .size(11.5)
                                    .strong()
                                    .color(egui::Color32::from_rgb(236, 240, 246)),
                                );
                                if tinted_button(
                                    ui,
                                    "Release [Esc]",
                                    egui::Color32::from_rgb(92, 42, 46),
                                    egui::Color32::from_rgb(245, 218, 218),
                                    show_touch_pads,
                                )
                                .clicked()
                                {
                                    cmds.push(UiCommand::ReleasePossession);
                                }
                            });
                            ui.add_space(3.0);
                            ui.horizontal_wrapped(|ui| {
                                if chip_button(ui, "Work [E]", false, show_touch_pads).clicked() {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::Work));
                                }
                                if chip_button(ui, "Eat", false, show_touch_pads).clicked() {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::Eat));
                                }
                                if chip_button(ui, "Rest", false, show_touch_pads).clicked() {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::Rest));
                                }
                                ui.separator();
                                if chip_button(ui, "Fire", false, show_touch_pads).clicked() {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::BuildCampfire));
                                }
                                if chip_button(ui, "Shelter", false, show_touch_pads).clicked() {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::BuildShelter));
                                }
                                if chip_button(ui, "Farm", false, show_touch_pads).clicked() {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::PlantCrop));
                                }
                                if chip_button(ui, "Craft", false, show_touch_pads).clicked() {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::CraftWeapon));
                                }
                                ui.separator();
                                if chip_button(
                                    ui,
                                    "Chat [R]",
                                    ui_state.show_chat_input,
                                    show_touch_pads,
                                )
                                .clicked()
                                {
                                    ui_state.show_chat_input = !ui_state.show_chat_input;
                                }
                                if tinted_button(
                                    ui,
                                    "Attack [Space]",
                                    egui::Color32::from_rgb(196, 62, 54),
                                    egui::Color32::from_rgb(252, 244, 240),
                                    show_touch_pads,
                                )
                                .clicked()
                                {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::Attack));
                                }
                            });
                            if ui_state.show_chat_input {
                                ui.add_space(4.0);
                                ui.horizontal(|ui| {
                                    let te = ui.add(
                                        egui::TextEdit::singleline(&mut ui_state.chat_draft)
                                            .desired_width((dock_max_w - 175.0).max(110.0))
                                            .hint_text("Say something to a nearby colonist..."),
                                    );
                                    let enter_hit = te.lost_focus()
                                        && ui.input(|i| i.key_pressed(egui::Key::Enter));
                                    if enter_hit
                                        || chip_button(ui, "Send", true, show_touch_pads).clicked()
                                    {
                                        let txt = std::mem::take(&mut ui_state.chat_draft);
                                        cmds.push(UiCommand::PossessedAction(PlayerAction::Chat(
                                            Some(txt),
                                        )));
                                        ui_state.show_chat_input = false;
                                    }
                                    if chip_button(ui, "Wave", false, show_touch_pads).clicked() {
                                        cmds.push(UiCommand::PossessedAction(PlayerAction::Chat(
                                            None,
                                        )));
                                        ui_state.show_chat_input = false;
                                    }
                                });
                            }
                        });
                });
        }
    }

    // 4. Mobile Touch Virtual Controls (Possessed Walk+Actions OR Free-Roam Thrusters OR Orbit Zoom)
    if show_touch_pads {
        if possessing.is_some() {
            let stick_pos = egui::pos2(12.0, (screen.height() - 118.0).max(120.0));
            egui::Area::new(egui::Id::new("touch_walk_stick"))
                .fixed_pos(stick_pos)
                .show(ctx, |ui| {
                    let (fwd, right) = draw_virtual_thumbstick(ui, 52.0);
                    ui_state.virtual_input.forward = fwd;
                    ui_state.virtual_input.right = right;
                });

            let act_pos = egui::pos2(
                (screen.width() - 96.0).max(140.0),
                (screen.height() - 174.0).max(120.0),
            );
            egui::Area::new(egui::Id::new("touch_possess_actions"))
                .fixed_pos(act_pos)
                .show(ctx, |ui| {
                    egui::Frame::NONE
                        .fill(egui::Color32::from_rgba_unmultiplied(12, 18, 24, 212))
                        .stroke(egui::Stroke::new(
                            1.0_f32,
                            egui::Color32::from_rgba_unmultiplied(64, 224, 208, 96),
                        ))
                        .corner_radius(egui::CornerRadius::same(10))
                        .inner_margin(egui::Margin::symmetric(8, 8))
                        .show(ui, |ui| {
                            ui.vertical(|ui| {
                                if chip_button_sized(ui, "WORK", false, egui::vec2(70.0, 34.0))
                                    .clicked()
                                {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::Work));
                                }
                                if chip_button_sized(ui, "CHAT", false, egui::vec2(70.0, 34.0))
                                    .clicked()
                                {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::Chat(None)));
                                }
                                if ui
                                    .add(
                                        egui::Button::new(
                                            egui::RichText::new("ATK")
                                                .size(12.0)
                                                .strong()
                                                .color(egui::Color32::WHITE),
                                        )
                                        .fill(egui::Color32::from_rgb(196, 62, 54))
                                        .min_size(egui::vec2(70.0, 34.0)),
                                    )
                                    .clicked()
                                {
                                    cmds.push(UiCommand::PossessedAction(PlayerAction::Attack));
                                }
                                if chip_button_sized(
                                    ui,
                                    "SPRINT",
                                    ui_state.touch_boost_latched,
                                    egui::vec2(70.0, 32.0),
                                )
                                .clicked()
                                {
                                    ui_state.touch_boost_latched = !ui_state.touch_boost_latched;
                                }
                                ui_state.virtual_input.boost = ui_state.touch_boost_latched;
                            });
                        });
                });
        } else if camera.mode == CameraMode::FreeRoam6Dof {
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
                            ("Possess / P / Esc", "Take or release control of a colonist"),
                            ("WASD / E / R / Space", "Walk / Work / Chat / Attack while possessed"),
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
                ui.set_max_width((screen.width() - 32.0).min(330.0));
                ui.horizontal(|ui| {
                    ui.label("Seed:");
                    ui.text_edit_singleline(&mut ui_state.draft_seed_str);
                });
                ui.add(
                    egui::Slider::new(&mut ui_state.draft_config.planet_scale, 0.75..=1.35)
                        .text("Planet Size"),
                );
                ui.add(
                    egui::Slider::new(&mut ui_state.draft_config.wetness, 0.10..=0.90)
                        .text("Ocean / Wetness"),
                );
                ui.add(
                    egui::Slider::new(&mut ui_state.draft_config.start_humans, 2..=24)
                        .text("Starting Humans"),
                );
                ui.add(
                    egui::Slider::new(&mut ui_state.draft_config.start_animals, 0..=36)
                        .text("Starting Animals"),
                );
                ui.add(
                    egui::Slider::new(&mut ui_state.draft_config.start_trees_density, 0.25..=2.0)
                        .text("Forest Density"),
                );
                ui.horizontal_wrapped(|ui| {
                    ui.label("Era:");
                    for era in [StartEra::Dawn, StartEra::Settled] {
                        if chip_button(
                            ui,
                            era.label(),
                            ui_state.draft_config.start_era == era,
                            show_touch_pads,
                        )
                        .clicked()
                        {
                            ui_state.draft_config.start_era = era;
                        }
                    }
                });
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
