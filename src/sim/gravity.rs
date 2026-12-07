use glam::{DVec3, Vec3};

pub const GRAVITY_G: f64 = 1.0;

#[derive(Clone, Debug)]
pub struct GravitySource {
    pub body_id: usize,
    pub pos: DVec3,
    pub mass: f64,
    pub min_radius: f64,
}

#[inline]
pub fn compute_gravity_accel(
    world_pos: DVec3,
    sources: &[GravitySource],
    ignore_body_id: Option<usize>,
) -> DVec3 {
    let mut accel = DVec3::ZERO;
    for src in sources {
        if ignore_body_id == Some(src.body_id) {
            continue;
        }
        let to_body = src.pos - world_pos;
        let dist_sq = to_body.length_squared();
        let min_r_sq = src.min_radius * src.min_radius;
        let clamped_sq = dist_sq.max(min_r_sq);
        let dist = clamped_sq.sqrt();
        if dist > 1e-6 {
            accel += (to_body / dist) * (GRAVITY_G * src.mass / clamped_sq);
        }
    }
    accel
}

/// Computes rigid-fluid Roche limit `d = 2.44 * R_primary * (rho_primary / rho_secondary)^(1/3)`.
#[inline]
pub fn roche_limit_distance(
    primary_radius_m: f64,
    primary_mass: f64,
    secondary_radius_m: f64,
    secondary_mass: f64,
) -> f64 {
    let v1 = primary_radius_m.powi(3).max(1.0);
    let v2 = secondary_radius_m.powi(3).max(1.0);
    let rho1 = (primary_mass / v1).max(1e-6);
    let rho2 = (secondary_mass / v2).max(1e-6);
    2.44 * primary_radius_m * (rho1 / rho2).cbrt().clamp(0.5, 2.5)
}

/// Computes normalized tidal stretch intensity (`0.0..=0.45`) and world-space tidal axis
/// exerted by `other` onto `body`, plus Roche disruption stress (`> 1.0` = tearing apart).
#[inline]
pub fn compute_tidal_stretch(
    body_pos: DVec3,
    body_mass: f64,
    body_radius_m: f64,
    other_pos: DVec3,
    other_mass: f64,
    other_radius_m: f64,
) -> (Vec3, f32, f32) {
    let delta = other_pos - body_pos;
    let dist = delta.length().max(body_radius_m + 1.0);
    let axis = (delta / dist).as_vec3();

    let roche = roche_limit_distance(other_radius_m, other_mass, body_radius_m, body_mass);
    let roche_stress = ((roche / dist) as f32).clamp(0.0, 2.5);
    // Planets stay spherical at normal orbital radii; strong quadrupole stretching engages
    // smoothly as bodies approach or enter the Roche disruption zone.
    let ratio = (other_mass / body_mass.max(1.0)) * (body_radius_m / dist).powi(3);
    let tide_onset = ((roche_stress - 0.55).max(0.0) * 0.32).clamp(0.0, 0.26);
    let stretch = tide_onset.max(((ratio * 0.65 - 0.02).max(0.0)) as f32).clamp(0.0, 0.26);
    (axis, stretch, roche_stress)
}
