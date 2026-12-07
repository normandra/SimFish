use std::collections::HashMap;
use winit::event::TouchPhase;

#[derive(Clone, Debug)]
struct TouchPoint {
    last_pos: [f32; 2],
    curr_pos: [f32; 2],
    moved_dist: f32,
    started_over_ui: bool,
}

#[derive(Default, Clone, Copy, Debug)]
pub struct TouchFrameDelta {
    pub look_delta: [f32; 2],
    pub pinch_zoom: f32,
    pub twist_roll: f32,
}

#[derive(Default, Debug)]
pub struct TouchTracker {
    points: HashMap<u64, TouchPoint>,
    multi_touch_active: bool,
}

impl TouchTracker {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn active_world_touch_count(&self) -> usize {
        self.points.values().filter(|p| !p.started_over_ui).count()
    }

    pub fn is_ui_touch(&self, id: u64) -> bool {
        self.points
            .get(&id)
            .map_or(false, |p| p.started_over_ui)
    }

    pub fn active_ui_touch_id(&self) -> Option<u64> {
        self.points
            .iter()
            .find_map(|(&id, p)| if p.started_over_ui { Some(id) } else { None })
    }

    pub fn clear(&mut self) {
        self.points.clear();
        self.multi_touch_active = false;
    }

    /// Processes a touch event in logical CSS coordinates. Returns `Some(pos)` if a quick
    /// world tap (zero multi-touch & moved <= 14 px) ended outside UI panels.
    pub fn on_touch(
        &mut self,
        id: u64,
        phase: TouchPhase,
        pos: [f32; 2],
        over_ui: bool,
    ) -> Option<[f32; 2]> {
        match phase {
            TouchPhase::Started => {
                self.points.insert(
                    id,
                    TouchPoint {
                        last_pos: pos,
                        curr_pos: pos,
                        moved_dist: 0.0,
                        started_over_ui: over_ui,
                    },
                );
                if self.active_world_touch_count() >= 2 {
                    self.multi_touch_active = true;
                }
                None
            }
            TouchPhase::Moved => {
                if let Some(tp) = self.points.get_mut(&id) {
                    let dx = pos[0] - tp.curr_pos[0];
                    let dy = pos[1] - tp.curr_pos[1];
                    tp.moved_dist += (dx * dx + dy * dy).sqrt();
                    tp.curr_pos = pos;
                }
                None
            }
            TouchPhase::Ended | TouchPhase::Cancelled => {
                let removed = self.points.remove(&id);
                let remaining_world = self.active_world_touch_count();
                if remaining_world == 1 {
                    // Reset remaining finger anchor so 2 -> 1 transitions never snap the camera
                    for tp in self.points.values_mut() {
                        if !tp.started_over_ui {
                            tp.last_pos = tp.curr_pos;
                        }
                    }
                }
                let was_multi = self.multi_touch_active;
                if remaining_world == 0 {
                    self.multi_touch_active = false;
                }
                if phase == TouchPhase::Ended && !was_multi {
                    if let Some(tp) = removed {
                        if !tp.started_over_ui && tp.moved_dist <= 14.0 {
                            return Some(pos);
                        }
                    }
                }
                None
            }
        }
    }

    /// Computes incremental look, pinch-zoom, and twist-roll deltas since the previous frame
    /// in logical CSS points.
    pub fn take_frame_delta(&mut self) -> TouchFrameDelta {
        let mut world_ids: Vec<u64> = self
            .points
            .iter()
            .filter_map(|(&id, p)| if !p.started_over_ui { Some(id) } else { None })
            .collect();
        world_ids.sort_unstable();

        let mut out = TouchFrameDelta::default();

        if world_ids.len() == 1 {
            let id = world_ids[0];
            if let Some(tp) = self.points.get_mut(&id) {
                if tp.moved_dist > 3.0 {
                    let dx = (tp.curr_pos[0] - tp.last_pos[0]) * 1.45;
                    let dy = (tp.curr_pos[1] - tp.last_pos[1]) * 1.45;
                    if dx.is_finite() && dy.is_finite() {
                        out.look_delta = [dx.clamp(-160.0, 160.0), dy.clamp(-160.0, 160.0)];
                    }
                }
                tp.last_pos = tp.curr_pos;
            }
        } else if world_ids.len() >= 2 {
            let p0 = self.points[&world_ids[0]].clone();
            let p1 = self.points[&world_ids[1]].clone();

            let prev_v = [p1.last_pos[0] - p0.last_pos[0], p1.last_pos[1] - p0.last_pos[1]];
            let curr_v = [p1.curr_pos[0] - p0.curr_pos[0], p1.curr_pos[1] - p0.curr_pos[1]];

            let prev_d = (prev_v[0] * prev_v[0] + prev_v[1] * prev_v[1]).sqrt();
            let curr_d = (curr_v[0] * curr_v[0] + curr_v[1] * curr_v[1]).sqrt();
            if prev_d.is_finite() && curr_d.is_finite() && prev_d > 10.0 && curr_d > 10.0 {
                let zoom = (curr_d - prev_d) * 0.065;
                if zoom.is_finite() {
                    out.pinch_zoom = zoom.clamp(-8.0, 8.0);
                }
                let a0 = prev_v[1].atan2(prev_v[0]);
                let a1 = curr_v[1].atan2(curr_v[0]);
                let mut da = a1 - a0;
                if da.is_finite() {
                    while da > std::f32::consts::PI {
                        da -= std::f32::consts::TAU;
                    }
                    while da < -std::f32::consts::PI {
                        da += std::f32::consts::TAU;
                    }
                    out.twist_roll = (da * 1.4).clamp(-0.6, 0.6);
                }
            }

            for id in world_ids {
                if let Some(tp) = self.points.get_mut(&id) {
                    tp.last_pos = tp.curr_pos;
                }
            }
        }

        out
    }
}
