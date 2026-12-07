use glam::{DVec3, Vec3};
use simfish::camera::touch::TouchTracker;
use simfish::camera::{CameraController, CameraInput, CameraMode};
use simfish::planet::quadtree::{build_patch_mesh, select_visible_leaves};
use simfish::planet::{cube_face_uv_to_dir, dir_to_cube_face_uv, CubeSpherePlanet, PlanetArchetype};
use simfish::sim::gravity::{compute_gravity_accel, compute_tidal_stretch, GravitySource};
use simfish::sim::solar_system::{BombKind, SolarSystem};
use simfish::sim::world_config::{DetailLevel, WorldGenConfig};
use winit::event::TouchPhase;

#[test]
fn test_cube_sphere_projection_bijection_and_smooth_normals() {
    for face in 0..6usize {
        for &u in &[-0.85_f32, -0.35, 0.0, 0.4, 0.85] {
            for &v in &[-0.85_f32, -0.25, 0.0, 0.5, 0.85] {
                let d = cube_face_uv_to_dir(face, u, v);
                assert!((d.length() - 1.0).abs() < 1e-4);
                let (rf, ru, rv) = dir_to_cube_face_uv(d);
                assert_eq!(rf, face, "Face mismatch for face={} u={} v={}", face, u, v);
                assert!((ru - u).abs() < 1e-3, "u mismatch: {} vs {}", ru, u);
                assert!((rv - v).abs() < 1e-3, "v mismatch: {} vs {}", rv, v);
            }
        }
    }

    let planet = CubeSpherePlanet::generate(PlanetArchetype::Temperate, 95.0, &WorldGenConfig::default(), 202);
    for face in 0..6 {
        let dir = cube_face_uv_to_dir(face, 0.15, -0.25);
        let nrm = planet.surface_normal_at_dir(dir);
        assert!(nrm.is_finite());
        assert!(nrm.dot(dir) > 0.35, "Outward normal expected on face {}", face);
    }
}

#[test]
fn test_quadtree_adaptive_subdivision_and_skirt_mesh() {
    let mut cfg = WorldGenConfig::default();
    cfg.detail = DetailLevel::Standard;
    let planet = CubeSpherePlanet::generate(PlanetArchetype::Desert, 80.0, &cfg, 101);

    let far_leaves = select_visible_leaves(&planet, Vec3::new(0.0, 0.0, 1200.0), 3);
    let near_leaves = select_visible_leaves(&planet, Vec3::new(0.0, 0.0, 105.0), 3);
    assert_eq!(far_leaves.len(), 6, "Far camera should use 6 coarse cube faces");
    assert!(
        near_leaves.len() > far_leaves.len(),
        "Close camera must refine quadtree patches: near={}, far={}",
        near_leaves.len(),
        far_leaves.len()
    );

    for key in near_leaves.iter().take(12) {
        if key.level > 0 {
            assert!(key.parent().is_some());
        } else {
            assert!(key.parent().is_none());
        }
        let (verts, idx) = build_patch_mesh(&planet, *key);
        assert!(!verts.is_empty());
        assert!(!idx.is_empty());
        assert_eq!(idx.len() % 3, 0);
        for v in &verts {
            assert!(v.pos.iter().all(|x| x.is_finite()));
            assert!(v.normal.iter().all(|x| x.is_finite()));
        }
    }

    // Verify micro-relief adds crisp local height variation beyond coarse grid
    let d_test = cube_face_uv_to_dir(0, 0.25, 0.35);
    let r_coarse = planet.surface_radius_at_dir_lod(d_test, 0.0);
    let r_fine = planet.surface_radius_at_dir_lod(d_test, 1.0);
    assert!(
        (r_fine - r_coarse).abs() > 1e-4,
        "Close-up LOD micro-relief should enrich surface geometry"
    );
}

#[test]
fn test_giant_bomb_crater_cooling_ocean_boil_and_raycast() {
    let mut sys = SolarSystem::new(WorldGenConfig::default());
    let pre_craters = sys.bodies[2].planet.as_ref().unwrap().crater_count;
    let pre_max_t = sys.bodies[2].planet.as_ref().unwrap().max_temp_k;
    let dir = Vec3::new(1.0, 0.25, 0.15).normalize();

    assert!(sys.detonate_bomb(2, dir, BombKind::GiantPlanetCracker));
    let pl_after = sys.bodies[2].planet.as_ref().unwrap();
    assert_eq!(pl_after.crater_count, pre_craters + 1);
    assert!(
        pl_after.max_temp_k > pre_max_t + 1500.0,
        "Giant bomb must inject extreme crater heat: {}",
        pl_after.max_temp_k
    );
    assert!(!pl_after.shockwaves.is_empty(), "Bomb must spawn shockwave ring");
    assert!(!sys.debris.is_empty(), "Bomb must eject ballistic SPH debris");

    // Verify smooth raycast hits cratered Terra Minor reliably
    let cam_origin = sys.bodies[2].pos + DVec3::new(260.0, 40.0, 20.0);
    let cam_dir = (sys.bodies[2].pos - cam_origin).normalize();
    let hit = sys.raycast_planets(cam_origin, cam_dir, 600.0);
    assert!(hit.is_some(), "Surface raycast must hit Terra Minor");
    assert_eq!(hit.unwrap().body_id, 2);

    // Superheated oceans must boil down and lava cools gradually
    if let Some(pl) = sys.bodies[2].planet.as_mut() {
        pl.apply_global_heating(1200.0, 0.5);
    }
    let peak_hot = sys.bodies[2].planet.as_ref().unwrap().mean_temp_k;
    for _ in 0..40 {
        sys.step(0.1);
    }
    let cooled = sys.bodies[2].planet.as_ref().unwrap();
    assert!(cooled.mean_temp_k < peak_hot, "Planet must cool radiatively over time");
    assert!(cooled.ocean_mass_frac < 1.0, "Superheated planet must boil oceans");
}

#[test]
fn test_nbody_stability_and_planet_collision_with_debris() {
    let mut sys = SolarSystem::new(WorldGenConfig::default());
    let terra_start = sys.bodies[2].pos;
    for _ in 0..80 {
        sys.step(0.1);
    }
    assert!(
        sys.bodies[2].pos.distance(terra_start) > 10.0,
        "Terra Minor must orbit smoothly under Verlet N-body gravity"
    );
    assert!(sys.bodies[3].alive && sys.bodies[3].pos.distance(sys.bodies[2].pos) < 420.0);

    // Spawn Mars-sized rogue planet Theia on collision course with Terra Minor
    let theia_id = sys.spawn_collision_scenario().expect("Spawn Theia");
    let theia_init_m = sys.bodies.iter().find(|b| b.id == theia_id).unwrap().mass;
    let theia_init_r = sys.bodies.iter().find(|b| b.id == theia_id).unwrap().base_radius_m;

    let mut saw_mid_crushing = false;
    let mut shattered = false;
    for _ in 0..220 {
        sys.step(0.08);
        if let Some(t) = sys.bodies.iter().find(|b| b.id == theia_id) {
            if t.alive && t.colliding_timer > 0.15 {
                saw_mid_crushing = true;
                assert!(
                    t.mass < theia_init_m && t.base_radius_m < theia_init_r,
                    "Theia must visibly ablate & shrink during impact instead of popping out"
                );
                assert!(
                    !sys.debris.is_empty(),
                    "Active crushing collision must spray SPH debris jets"
                );
            }
            if !t.alive {
                shattered = true;
                break;
            }
        }
    }
    assert!(
        saw_mid_crushing,
        "Theia must stay alive across multiple substeps while crushing into Terra Minor"
    );
    assert!(shattered, "Theia must eventually shatter once its core is pulverized");
    assert!(
        sys.debris.len() >= 40,
        "Giant planet collision must leave a molten SPH debris cloud: {}",
        sys.debris.len()
    );
    let terra = &sys.bodies[2];
    assert!(
        terra.planet.as_ref().unwrap().max_temp_k > 1400.0,
        "Giant collision must melt impact basin"
    );
}

#[test]
fn test_roche_tidal_stretch_and_gravity_accel() {
    let sources = vec![
        GravitySource {
            body_id: 0,
            pos: DVec3::ZERO,
            mass: 1000.0,
            min_radius: 10.0,
        },
    ];
    let g = compute_gravity_accel(DVec3::new(100.0, 0.0, 0.0), &sources, None);
    assert!(g.x < 0.0 && g.y.abs() < 1e-9);

    let (axis, stretch, stress) = compute_tidal_stretch(
        DVec3::new(120.0, 0.0, 0.0),
        40.0,
        25.0,
        DVec3::ZERO,
        1000.0,
        90.0,
    );
    assert!(axis.x < -0.9);
    assert!(stretch > 0.01);
    assert!(stress > 1.0, "Moon close to primary must exceed Roche limit: {}", stress);
}

#[test]
fn test_freeroam_camera_and_touch_resilience() {
    let sys = SolarSystem::new(WorldGenConfig::default());
    let mut cam = CameraController::new();
    cam.focus_on_body(2, &sys);
    cam.toggle_mode(&sys);
    assert_eq!(cam.mode, CameraMode::FreeRoam6Dof);
    assert!(cam.vel.distance(sys.bodies[2].vel) < 1e-4);

    let mut ci = CameraInput::default();
    ci.forward = 1.0;
    ci.boost = true;
    cam.update(0.016, &ci, &sys);
    assert!(cam.pos.is_finite());

    let mut tt = TouchTracker::new();
    tt.on_touch(1, TouchPhase::Started, [100.0, 200.0], false);
    tt.on_touch(2, TouchPhase::Started, [220.0, 200.0], false);
    tt.on_touch(2, TouchPhase::Moved, [260.0, 230.0], false);
    let d = tt.take_frame_delta();
    assert!(d.pinch_zoom > 0.2);
    assert!(d.twist_roll.abs() > 0.01);

    // Dropped touchend recovery & non-finite guard
    tt.clear();
    assert_eq!(tt.active_world_touch_count(), 0);
    tt.on_touch(3, TouchPhase::Started, [f32::NAN, 120.0], false);
    tt.on_touch(4, TouchPhase::Started, [200.0, 120.0], false);
    let safe = tt.take_frame_delta();
    assert_eq!(safe.twist_roll, 0.0);
    assert!(safe.pinch_zoom.abs() <= 8.0);
}
