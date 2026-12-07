use glam::Vec3;

use crate::voxel::volume::PlanetArchetype;

pub const MOISTURE_LON: usize = 24;
pub const MOISTURE_LAT: usize = 12;
pub const MOISTURE_CELLS: usize = MOISTURE_LON * MOISTURE_LAT;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StormKind {
    Rain,
    Blizzard,
    DustStorm,
    AshSquall,
}

impl StormKind {
    pub fn label(self) -> &'static str {
        match self {
            StormKind::Rain => "Rainstorm",
            StormKind::Blizzard => "Blizzard",
            StormKind::DustStorm => "Dust Squall",
            StormKind::AshSquall => "Ash Front",
        }
    }
}

#[derive(Clone, Debug)]
pub struct StormFront {
    pub body_id: usize,
    pub dir: Vec3,
    pub drift_axis: Vec3,
    pub drift_speed: f32,
    pub radius_rad: f32,
    pub intensity: f32,
    pub kind: StormKind,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct LocalWeather {
    pub rain: f32,
    pub snow: f32,
    pub wind: f32,
    pub temp_c: f32,
    pub soil_moisture: f32,
}

#[derive(Clone, Debug)]
pub struct PlanetaryWeather {
    pub storms: Vec<StormFront>,
    /// Per-body lat/lon moisture grid (bodies 0..5)
    pub soil_grids: Vec<[f32; MOISTURE_CELLS]>,
}

#[inline]
pub fn dir_to_grid_idx(dir: Vec3) -> usize {
    let d = dir.normalize_or_zero();
    let lon = d.z.atan2(d.x); // -pi..pi
    let u = ((lon / std::f32::consts::TAU) + 0.5).clamp(0.0, 0.999);
    let v = (d.y.asin() / std::f32::consts::PI + 0.5).clamp(0.0, 0.999);
    let ix = (u * MOISTURE_LON as f32) as usize;
    let iy = (v * MOISTURE_LAT as f32) as usize;
    iy * MOISTURE_LON + ix
}

#[inline]
pub fn grid_idx_to_dir(idx: usize) -> Vec3 {
    let ix = idx % MOISTURE_LON;
    let iy = idx / MOISTURE_LON;
    let u = (ix as f32 + 0.5) / MOISTURE_LON as f32;
    let v = (iy as f32 + 0.5) / MOISTURE_LAT as f32;
    let lon = (u - 0.5) * std::f32::consts::TAU;
    let lat = (v - 0.5) * std::f32::consts::PI;
    let cl = lat.cos();
    Vec3::new(cl * lon.cos(), lat.sin(), cl * lon.sin()).normalize()
}

impl PlanetaryWeather {
    pub fn new(seed: u64, wetness: f32) -> Self {
        let base_m = wetness.clamp(0.12, 0.92);
        let mut soil_grids = vec![[base_m; MOISTURE_CELLS]; 5];
        for (bi, grid) in soil_grids.iter_mut().enumerate() {
            for idx in 0..MOISTURE_CELLS {
                let d = grid_idx_to_dir(idx);
                let wave = ((d.x * 3.1 + d.z * 2.7 + seed as f32 * 0.13 + bi as f32).sin()) * 0.16;
                let mult = match bi {
                    1 => 0.25, // Dune arid
                    3 => 0.10, // Ember volcanic
                    4 => 0.65, // Rime frozen
                    _ => 1.0,
                };
                grid[idx] = ((base_m + wave) * mult).clamp(0.05, 0.98);
            }
        }

        let s_off = ((seed % 97) as f32) * 0.05;
        let storms = vec![
            StormFront {
                body_id: 2,
                dir: Vec3::new(0.7 + s_off, 0.45, 0.55).normalize(),
                drift_axis: Vec3::new(0.15, 0.96, -0.22).normalize(),
                drift_speed: 0.055,
                radius_rad: 0.48,
                intensity: (0.65 + wetness * 0.35).clamp(0.4, 1.0),
                kind: StormKind::Rain,
            },
            StormFront {
                body_id: 2,
                dir: Vec3::new(-0.6, -0.3, 0.72).normalize(),
                drift_axis: Vec3::new(-0.2, 0.92, 0.31).normalize(),
                drift_speed: 0.042,
                radius_rad: 0.42,
                intensity: 0.75,
                kind: StormKind::Rain,
            },
            StormFront {
                body_id: 1,
                dir: Vec3::new(0.8, 0.2, 0.4).normalize(),
                drift_axis: Vec3::Y,
                drift_speed: 0.08,
                radius_rad: 0.44,
                intensity: 0.68,
                kind: StormKind::DustStorm,
            },
            StormFront {
                body_id: 3,
                dir: Vec3::new(0.5, 0.6, 0.5).normalize(),
                drift_axis: Vec3::new(0.3, 0.9, 0.1).normalize(),
                drift_speed: 0.09,
                radius_rad: 0.46,
                intensity: 0.72,
                kind: StormKind::AshSquall,
            },
            StormFront {
                body_id: 4,
                dir: Vec3::new(0.6, 0.5, -0.5).normalize(),
                drift_axis: Vec3::new(-0.1, 0.98, 0.14).normalize(),
                drift_speed: 0.06,
                radius_rad: 0.50,
                intensity: 0.85,
                kind: StormKind::Blizzard,
            },
        ];

        Self { storms, soil_grids }
    }

    pub fn step(&mut self, sun_local_dirs: &[Vec3], dt: f64) {
        let dt_f = dt as f32;
        for st in &mut self.storms {
            let rot = glam::Quat::from_axis_angle(st.drift_axis, st.drift_speed * dt_f);
            st.dir = (rot * st.dir).normalize();
        }

        // Update Terra Minor soil hydrology (and lightweight solar evaporation on all worlds)
        for bi in 1..self.soil_grids.len() {
            let sun_d = sun_local_dirs.get(bi).copied().unwrap_or(Vec3::Y);
            for cell in 0..MOISTURE_CELLS {
                let c_dir = grid_idx_to_dir(cell);
                let insol = c_dir.dot(sun_d).max(0.0);
                let evap = insol * 0.012 * dt_f;
                let mut precip = 0.0_f32;
                for st in &self.storms {
                    if st.body_id == bi && st.kind == StormKind::Rain {
                        let ang = c_dir.dot(st.dir).clamp(-1.0, 1.0).acos();
                        if ang < st.radius_rad {
                            let falloff = 1.0 - ang / st.radius_rad;
                            precip += st.intensity * falloff * 0.085 * dt_f;
                        }
                    }
                }
                let val = &mut self.soil_grids[bi][cell];
                *val = (*val + precip - evap).clamp(0.06, 0.98);
            }
        }
    }

    pub fn weather_at(
        &self,
        body_id: usize,
        archetype: PlanetArchetype,
        local_dir: Vec3,
        sun_local_dir: Vec3,
    ) -> LocalWeather {
        let idx = dir_to_grid_idx(local_dir);
        let soil_moisture = self
            .soil_grids
            .get(body_id)
            .map_or(0.5, |g| g[idx]);

        let mut rain = 0.0_f32;
        let mut snow = 0.0_f32;
        let mut wind = 0.22_f32;
        for st in &self.storms {
            if st.body_id != body_id {
                continue;
            }
            let ang = local_dir.normalize_or_zero().dot(st.dir).clamp(-1.0, 1.0).acos();
            if ang < st.radius_rad {
                let s = (1.0 - ang / st.radius_rad) * st.intensity;
                wind = wind.max(0.35 + s * 0.65);
                match st.kind {
                    StormKind::Rain => rain = rain.max(s),
                    StormKind::Blizzard => snow = snow.max(s),
                    StormKind::DustStorm | StormKind::AshSquall => {}
                }
            }
        }

        let sun_dot = local_dir.normalize_or_zero().dot(sun_local_dir);
        let base_t = match archetype {
            PlanetArchetype::Temperate => 16.0,
            PlanetArchetype::Desert => 36.0,
            PlanetArchetype::Volcanic => 64.0,
            PlanetArchetype::Glacial => -22.0,
        };
        let temp_c = base_t + sun_dot * 11.0 - rain * 5.0 - snow * 12.0;

        LocalWeather {
            rain,
            snow,
            wind,
            temp_c,
            soil_moisture,
        }
    }

    pub fn wettest_dir_on_body(&self, body_id: usize) -> Vec3 {
        let Some(grid) = self.soil_grids.get(body_id) else {
            return Vec3::Y;
        };
        let mut best_idx = 0;
        let mut best_v = -1.0_f32;
        for (i, &v) in grid.iter().enumerate() {
            if v > best_v {
                best_v = v;
                best_idx = i;
            }
        }
        grid_idx_to_dir(best_idx)
    }
}
