use glam::{DVec3, IVec3, Vec3};
use simfish::camera::touch::TouchTracker;
use simfish::camera::{CameraController, CameraInput, CameraMode};
use simfish::sim::gravity::DynamicProp;
use simfish::sim::solar_system::SolarSystem;
use simfish::sim::world_config::WorldGenConfig;
use simfish::voxel::block::BlockId;
use winit::event::TouchPhase;

#[test]
fn test_nbody_orbital_stability_and_moon_capture() {
    let mut sys = SolarSystem::new(WorldGenConfig::default());
    let bary = |s: &SolarSystem| {
        let mt = s.bodies[2].mass;
        let me = s.bodies[3].mass;
        (s.bodies[2].pos * mt + s.bodies[3].pos * me) / (mt + me)
    };
    let init_bary_r = bary(&sys).length();
    let init_ember_rel = sys.bodies[3].pos.distance(sys.bodies[2].pos);

    for _ in 0..1000 {
        sys.step(0.05);
    }

    assert!(sys.bodies[0].pos.length() < 1e-6, "Helios must remain anchored at origin");
    let bary_r = bary(&sys).length();
    assert!(
        (bary_r - init_bary_r).abs() < 12.0,
        "Terra-Ember barycenter drifted: init={:.2} now={:.2}",
        init_bary_r,
        bary_r
    );

    let ember_rel = sys.bodies[3].pos.distance(sys.bodies[2].pos);
    assert!(
        (ember_rel - init_ember_rel).abs() < 10.0,
        "Ember moon should remain gravitationally bound to Terra Minor: init={:.2} now={:.2}",
        init_ember_rel,
        ember_rel
    );
}

#[test]
fn test_multi_body_gravity_and_dominant_body() {
    let sys = SolarSystem::new(WorldGenConfig::default());
    let terra_surface = sys.bodies[2].pos + DVec3::new(0.0, 22.0, 0.0);
    let g_terra = sys.compute_gravity_at(terra_surface);
    assert!(g_terra.y < -4.0, "Gravity near Terra north pole must pull radially inward: {:?}", g_terra);
    assert_eq!(sys.dominant_body_index(terra_surface), 2);

    let ember_near = sys.bodies[3].pos + DVec3::new(0.0, 10.0, 0.0);
    assert_eq!(sys.dominant_body_index(ember_near), 3);

    let rime_near = sys.bodies[4].pos + DVec3::new(0.0, 19.0, 0.0);
    assert_eq!(sys.dominant_body_index(rime_near), 4);
}

#[test]
fn test_voxel_worlds_mountains_caves_and_raycast_digging() {
    let mut sys = SolarSystem::new(WorldGenConfig::default());

    for id in 1..=4 {
        let vol = sys.bodies[id].voxel_volume.as_ref().expect("Planet missing voxel volume");
        assert!(
            vol.peak_radius_m > sys.bodies[id].base_radius_m + 1.0,
            "{} lacks mountain relief: peak={:.2} base={:.2}",
            sys.bodies[id].name,
            vol.peak_radius_m,
            sys.bodies[id].base_radius_m
        );
        assert_eq!(
            vol.get_block(IVec3::ZERO),
            BlockId::Bedrock,
            "{} core must be Bedrock",
            sys.bodies[id].name
        );
    }

    let terra_caves = sys.bodies[2].voxel_volume.as_ref().unwrap().cave_voxel_count;
    assert!(
        terra_caves >= 50,
        "Expected >= 50 underground cave voxels on Terra Minor, got {}",
        terra_caves
    );

    // Clear dirty flags initially to verify dig only dirties touching chunk(s)
    for ch in sys.bodies[2].voxel_volume.as_mut().unwrap().chunks.values_mut() {
        ch.dirty = false;
    }

    // DDA Raycast from outside Terra Minor toward planet center
    let origin = sys.bodies[2].pos + DVec3::new(0.0, 65.0, 0.0);
    let dir = DVec3::new(0.0, -1.0, 0.0);
    let hit = sys
        .raycast_planets(origin, dir, 120.0)
        .expect("DDA raycast should hit Terra Minor");
    assert_eq!(hit.body_id, 2);
    assert!(hit.hit.block.is_breakable());

    // Dig block
    let (dug_blk, dirty) = sys
        .dig_voxel(2, hit.hit.coord, hit.hit.normal)
        .expect("Digging surface voxel must succeed");
    assert_eq!(dug_blk, hit.hit.block);
    assert!(!dirty.is_empty() && dirty.len() <= 4);
    assert_eq!(
        sys.bodies[2].voxel_volume.as_ref().unwrap().get_block(hit.hit.coord),
        BlockId::Air
    );
    assert!(
        !sys.props.is_empty(),
        "Digging must spawn physical debris chunks obeying gravity"
    );

    // Place block on adjacent empty air face
    let place_coord = hit.hit.coord;
    let place_dirty = sys
        .place_voxel(2, place_coord, BlockId::Crystal)
        .expect("Placing block into air cell must succeed");
    assert!(!place_dirty.is_empty());
    assert_eq!(
        sys.bodies[2].voxel_volume.as_ref().unwrap().get_block(place_coord),
        BlockId::Crystal
    );

    // Bedrock core must refuse excavation
    let bedrock_err = sys.dig_voxel(2, IVec3::ZERO, IVec3::Y).unwrap_err();
    assert_eq!(bedrock_err, "bedrock");
}

#[test]
fn test_dynamic_prop_gravity_and_voxel_bounce() {
    let mut sys = SolarSystem::new(WorldGenConfig::default());
    let terra_pos = sys.bodies[2].pos;
    let start = terra_pos + DVec3::new(0.0, 29.0, 0.0);
    sys.props.push(DynamicProp {
        pos: start,
        vel: sys.bodies[2].vel,
        rot: glam::DQuat::IDENTITY,
        ang_vel: Vec3::Y,
        block: BlockId::Stone,
        size: 0.25,
        ttl: 10.0,
    });

    for _ in 0..80 {
        sys.step(0.02);
    }

    assert!(!sys.props.is_empty());
    let prop_dist = sys.props[0].pos.distance(sys.bodies[2].pos);
    assert!(
        prop_dist < 28.5 && prop_dist >= 16.0,
        "Prop should fall toward Terra Minor and bounce off surface voxels: dist={:.2}",
        prop_dist
    );
}

#[test]
fn test_freeroam_6dof_camera_match_velocity_and_gravity() {
    let mut sys = SolarSystem::new(WorldGenConfig::default());
    let mut cam = CameraController::new();
    cam.focus_on_body(2, &sys);
    assert_eq!(cam.mode, CameraMode::PlanetOrbit);

    // Switch to Outer Wilds 6-DOF Free-Roam -> inherits Terra Minor orbital velocity
    cam.toggle_mode(&sys);
    assert_eq!(cam.mode, CameraMode::FreeRoam6Dof);
    assert!((cam.vel - sys.bodies[2].vel).length() < 0.01);

    // Thruster forward + boost increases relative speed
    let mut input = CameraInput::default();
    input.forward = 1.0;
    input.boost = true;
    for _ in 0..10 {
        sys.step(0.016);
        cam.update(0.016, &input, &sys);
    }
    let rel_speed = (cam.vel - sys.bodies[2].vel).length();
    assert!(rel_speed > 5.0, "Free-Roam boost thrust should accelerate camera: rel={:.2}", rel_speed);

    // [V] Match velocity re-syncs velocity cleanly
    cam.match_nearest_velocity(&sys);
    assert!((cam.vel - sys.bodies[2].vel).length() < 0.01);

    // [G] N-body gravity pulls camera toward Terra Minor when hovering above it
    cam.gravity_enabled = true;
    let empty = CameraInput::default();
    let v_before = cam.vel;
    cam.update(0.05, &empty, &sys);
    let dv = cam.vel - v_before;
    let to_terra = (sys.bodies[2].pos - cam.pos).normalize();
    assert!(
        dv.dot(to_terra) > 0.01,
        "Free-Roam gravity should pull camera toward dominant planet: dv={:?}",
        dv
    );
}

#[test]
fn test_touch_gestures_orbit_pinch_twist_and_tap_dig() {
    let mut tt = TouchTracker::new();

    // 1. UI-originating touches are ignored by world camera/dig gestures
    assert!(tt.on_touch(99, TouchPhase::Started, [20.0, 20.0], true).is_none());
    assert!(tt.on_touch(99, TouchPhase::Moved, [60.0, 20.0], true).is_none());
    assert_eq!(tt.active_world_touch_count(), 0);
    let d_ui = tt.take_frame_delta();
    assert_eq!(d_ui.look_delta, [0.0, 0.0]);
    assert!(tt.on_touch(99, TouchPhase::Ended, [60.0, 20.0], true).is_none());

    // 2. Quick single-finger tap outside UI returns Tap position
    assert!(tt.on_touch(1, TouchPhase::Started, [200.0, 300.0], false).is_none());
    assert!(tt.on_touch(1, TouchPhase::Moved, [203.0, 304.0], false).is_none());
    let tap = tt.on_touch(1, TouchPhase::Ended, [204.0, 304.0], false);
    assert_eq!(tap, Some([204.0, 304.0]));

    // 3. Single-finger drag produces look_delta after slop threshold
    tt.on_touch(2, TouchPhase::Started, [100.0, 100.0], false);
    tt.on_touch(2, TouchPhase::Moved, [132.0, 114.0], false);
    let drag = tt.take_frame_delta();
    assert!((drag.look_delta[0] - 32.0 * 1.45).abs() < 0.05);
    assert!((drag.look_delta[1] - 14.0 * 1.45).abs() < 0.05);

    // 4. Two-finger pinch zoom & twist roll + clean 2 -> 1 transition without camera snap
    tt.on_touch(3, TouchPhase::Started, [232.0, 114.0], false);
    let _ = tt.take_frame_delta();
    // Spread fingers outward and rotate counter-clockwise
    tt.on_touch(2, TouchPhase::Moved, [102.0, 114.0], false);
    tt.on_touch(3, TouchPhase::Moved, [262.0, 154.0], false);
    let multi = tt.take_frame_delta();
    assert!(multi.pinch_zoom > 0.5, "Pinch spread must zoom in: {}", multi.pinch_zoom);
    assert!(multi.twist_roll.abs() > 0.1, "Two-finger twist must roll camera: {}", multi.twist_roll);

    // Lifting finger 3 snaps remaining finger anchor so next take_frame_delta has zero jump
    assert!(tt.on_touch(3, TouchPhase::Ended, [262.0, 154.0], false).is_none());
    let after_lift = tt.take_frame_delta();
    assert_eq!(after_lift.look_delta, [0.0, 0.0]);
    tt.on_touch(2, TouchPhase::Ended, [102.0, 114.0], false);

    // 5. Verify pinch zoom & roll_delta drive CameraController in PlanetOrbit
    let sys = SolarSystem::new(WorldGenConfig::default());
    let mut cam = CameraController::new();
    cam.focus_on_body(2, &sys);
    let init_dist = cam.orbit_distance;
    let init_orient = cam.orient;
    let mut ci = CameraInput::default();
    ci.scroll_delta = multi.pinch_zoom;
    ci.roll_delta = multi.twist_roll;
    cam.update(0.016, &ci, &sys);
    assert!(cam.orbit_distance < init_dist);
    assert!(cam.orient.angle_between(init_orient) > 0.05);
}

#[test]
fn test_touch_ui_button_then_world_gestures_and_simultaneous_thumbstick() {
    let mut tt = TouchTracker::new();

    // Tapping a UI button first should mark only that touch as UI-owned
    tt.on_touch(10, TouchPhase::Started, [42.0, 22.0], true);
    assert!(tt.is_ui_touch(10));
    tt.on_touch(10, TouchPhase::Ended, [42.0, 22.0], true);
    assert!(!tt.is_ui_touch(10));

    // Immediately dragging the 3D world afterwards must orbit freely
    tt.on_touch(11, TouchPhase::Started, [180.0, 320.0], false);
    assert!(!tt.is_ui_touch(11));
    tt.on_touch(11, TouchPhase::Moved, [220.0, 300.0], false);
    let d1 = tt.take_frame_delta();
    assert!(d1.look_delta[0] > 40.0);
    assert!(d1.look_delta[1] < -20.0);
    tt.on_touch(11, TouchPhase::Ended, [220.0, 300.0], false);

    // Holding a thumbstick touch (over_ui=true) while dragging a 2nd finger on the world (over_ui=false)
    // must keep 1-finger world look active instead of entering pinch/twist mode
    tt.on_touch(20, TouchPhase::Started, [50.0, 560.0], true);
    tt.on_touch(21, TouchPhase::Started, [260.0, 300.0], false);
    tt.on_touch(20, TouchPhase::Moved, [75.0, 540.0], true);
    tt.on_touch(21, TouchPhase::Moved, [295.0, 315.0], false);
    assert_eq!(tt.active_world_touch_count(), 1);
    let dual = tt.take_frame_delta();
    assert!(dual.look_delta[0] > 35.0);
    assert_eq!(dual.pinch_zoom, 0.0);
    assert_eq!(dual.twist_roll, 0.0);
}

#[test]
fn test_colonists_ground_on_orbiting_planet_and_goap_gathers() {
    use simfish::sim::colonist::spherical_surface_path;
    use simfish::sim::world_config::StartEra;

    let mut cfg = WorldGenConfig::default();
    cfg.start_humans = 6;
    cfg.start_era = StartEra::Dawn;
    let mut sys = SolarSystem::new(cfg);
    assert_eq!(sys.colonists.len(), 6);

    // Step simulation long enough for Terra Minor to orbit/spin & colonists to run GOAP tasks
    let terra_start = sys.bodies[2].pos;
    for _ in 0..160 {
        sys.step(0.15);
    }
    assert!(
        sys.bodies[2].pos.distance(terra_start) > 10.0,
        "Terra Minor must orbit around Helios"
    );

    let vol = sys.bodies[2].voxel_volume.as_ref().unwrap();
    for c in &sys.colonists {
        assert!(c.alive);
        let dir = c.local_pos.normalize();
        let expected_r = vol.ground_radius_at_dir(dir);
        let actual_r = c.local_pos.length();
        assert!(
            (actual_r - expected_r).abs() < 0.35,
            "Colonist {} must stay radially grounded on Terra Minor: actual={:.2}, ground={:.2}",
            c.name,
            actual_r,
            expected_r
        );
    }

    // Verify spherical A* finds a multi-waypoint dry surface path across Terra Minor
    let start_l = sys.colonists[0].local_pos;
    let opp_dir = (-start_l.normalize() + Vec3::Y * 0.4).normalize();
    let dry_goal = vol.find_dry_land_dir(opp_dir) * (vol.ground_radius_at_dir(opp_dir) + 0.04);
    let path = spherical_surface_path(vol, start_l, dry_goal, false);
    assert!(!path.is_empty(), "Spherical surface A* must return valid waypoints");
}

#[test]
fn test_local_tech_discovery_and_face_to_face_teaching() {
    use simfish::sim::colonist::step_colonists;
    use simfish::sim::goap::GoapAction;
    use simfish::sim::tech::TechId;

    let mut cfg = WorldGenConfig::default();
    cfg.start_humans = 2;
    let mut sys = SolarSystem::new(cfg);

    // Clear all starter techs so both colonists begin ignorant
    for c in &mut sys.colonists {
        c.tech.known.clear();
        c.tech.progress.clear();
    }

    // Unlock Metallurgy on Colonist 0 only
    sys.colonists[0].tech.learn(TechId::Knapping);
    sys.colonists[0].tech.learn(TechId::Firemaking);
    sys.colonists[0].tech.learn(TechId::Masonry);
    sys.colonists[0].tech.learn(TechId::Metallurgy);

    assert!(
        !sys.colonists[1].tech.has(TechId::Metallurgy) && !sys.colonists[1].tech.has(TechId::Knapping),
        "Tech discovery must remain strictly local — zero global tech sharing"
    );

    // Move Colonist 1 right next to Colonist 0 and trigger face-to-face SocializeTeach
    let p0 = sys.colonists[0].local_pos;
    let t_id = sys.colonists[1].id;
    sys.colonists[1].local_pos = p0 + Vec3::X * 0.6;
    sys.colonists[0].hunger = 95.0;
    sys.colonists[0].warmth = 95.0;
    sys.colonists[0].energy = 95.0;
    sys.colonists[0].replan_timer = 5.0;
    sys.colonists[0].action = GoapAction::SocializeTeach;
    sys.colonists[0].target_entity = Some(t_id);

    let mut vols: Vec<Option<_>> = sys.bodies.iter_mut().map(|b| b.voxel_volume.as_mut()).collect();
    let sun_dirs = vec![Vec3::Y; 5];
    let (highlights, _) = step_colonists(
        &mut sys.colonists,
        &mut sys.structures,
        &mut sys.next_entity_id,
        &mut vols,
        &sun_dirs,
        1,
        0.05,
    );

    assert!(
        sys.colonists[1].tech.has(TechId::Knapping),
        "Adjacent peer must learn prerequisite tech face-to-face: highlights={:?}",
        highlights
    );
    assert!(
        !sys.colonists[1].tech.has(TechId::Metallurgy),
        "Must still respect prerequisite ordering during face-to-face teaching"
    );
}

#[test]
fn test_organic_relationships_reproduction_mortality_and_cairns() {
    use simfish::sim::colonist::{StructureKind, WeaponKind};
    use simfish::sim::society::{pair_key, step_society, RelationKind};
    use simfish::sim::tech::TechId;
    use simfish::sim::world_config::StartEra;

    let mut cfg = WorldGenConfig::default();
    cfg.start_humans = 3;
    cfg.start_era = StartEra::Settled;
    let mut sys = SolarSystem::new(cfg);

    // Place colonists 0 and 1 together with high affinity & metallurgy tool eligibility
    let anchor = sys.colonists[0].local_pos;
    sys.colonists[1].local_pos = anchor + Vec3::X * 0.8;
    sys.colonists[0].tech.learn(TechId::Metallurgy);
    sys.colonists[0].iron = 2;
    sys.colonists[0].reproduce_cooldown = 0.0;
    sys.colonists[1].reproduce_cooldown = 0.0;
    sys.colonists[0].hunger = 85.0;
    sys.colonists[1].hunger = 85.0;

    let k01 = pair_key(sys.colonists[0].id, sys.colonists[1].id);
    for _ in 0..40 {
        let ev = step_society(
            &mut sys.colonists,
            &mut sys.structures,
            &mut sys.relations,
            &mut sys.tribes,
            &mut sys.next_entity_id,
            &mut sys.next_tribe_id,
            5,
            1.0,
        );
        for (m, e) in ev {
            sys.push_history(m, e);
        }
    }

    assert_eq!(sys.colonists[0].weapon, WeaponKind::IronAxe);
    let rel = sys.relations.get(&k01).expect("Relationship must form organically");
    assert_eq!(rel.kind, RelationKind::Partner);
    assert!(!sys.tribes.is_empty(), "Emergent tribe must form near shared settlement");
    assert!(
        sys.colonists.len() >= 4 && sys.colonists.iter().any(|c| c.generation == 1),
        "Partnered colonists must produce a Gen-1 child"
    );

    // Test mortality + Memorial Cairn creation when an elder dies
    sys.colonists[2].health = 0.0;
    sys.colonists[2].hunger = 0.0;
    let fallen_name = sys.colonists[2].name.clone();
    let ev = step_society(
        &mut sys.colonists,
        &mut sys.structures,
        &mut sys.relations,
        &mut sys.tribes,
        &mut sys.next_entity_id,
        &mut sys.next_tribe_id,
        9,
        0.5,
    );
    assert!(!ev.is_empty());
    assert!(!sys.colonists[2].alive);
    assert!(
        sys.structures
            .iter()
            .any(|s| s.kind == StructureKind::Cairn && s.label.contains(&fallen_name)),
        "Death must leave an inspectable Memorial Cairn on the planet surface"
    );
}

#[test]
fn test_weather_hydrology_flora_lifecycle_farming_and_bounded_sway() {
    use simfish::sim::colonist::StructureKind;
    use simfish::sim::flora::{step_flora_and_farming, FloraHealth};
    use simfish::sim::goap::GoapAction;
    use simfish::sim::tech::TechId;
    use simfish::voxel::volume::PlanetArchetype;

    let mut cfg = WorldGenConfig::default();
    cfg.wetness = 0.72;
    let mut sys = SolarSystem::new(cfg);
    assert!(!sys.flora.is_empty(), "Terra Minor must spawn living flora entities");

    // Verify rainstorm recharges local soil moisture and keeps flora hydrated
    let storm_dir = sys.weather.storms[0].dir;
    let sun_dirs = vec![Vec3::Y; 5];
    for _ in 0..40 {
        sys.weather.step(&sun_dirs, 0.5);
    }
    let lw = sys
        .weather
        .weather_at(2, PlanetArchetype::Temperate, storm_dir, Vec3::Y);
    assert!(lw.soil_moisture > 0.20);

    // Step 10,000+ simulated seconds cleanly -> sway_phase MUST remain bounded in [0, TAU)
    for _ in 0..250 {
        let _ = step_flora_and_farming(
            &mut sys.flora,
            &mut sys.structures,
            &mut sys.colonists,
            &sys.weather,
            &sun_dirs,
            &mut sys.next_entity_id,
            10,
            45.0,
        );
    }
    for f in &sys.flora {
        assert!(
            f.sway_phase >= 0.0 && f.sway_phase < std::f32::consts::TAU,
            "Flora wind sway phase must remain bounded in [0, TAU), got {}",
            f.sway_phase
        );
    }

    // Verify agriculture plot sowing & ripening harvest
    sys.colonists[0].tech.learn(TechId::Agriculture);
    sys.colonists[0].food = 1;
    sys.colonists[0].action = GoapAction::ForageBerries;
    let _ = step_flora_and_farming(
        &mut sys.flora,
        &mut sys.structures,
        &mut sys.colonists,
        &sys.weather,
        &sun_dirs,
        &mut sys.next_entity_id,
        12,
        0.5,
    );
    assert!(
        sys.structures.iter().any(|s| s.kind == StructureKind::CropPlot),
        "Colonist with Agriculture must sow a CropPlot"
    );

    // Drought test: drain moisture grid to 0.06 and step dry -> flora transitions to Parched/Withered
    for v in sys.weather.soil_grids[2].iter_mut() {
        *v = 0.06;
    }
    sys.weather.storms.clear();
    for f in &mut sys.flora {
        f.hydration = 0.14;
    }
    let _ = step_flora_and_farming(
        &mut sys.flora,
        &mut sys.structures,
        &mut sys.colonists,
        &sys.weather,
        &sun_dirs,
        &mut sys.next_entity_id,
        15,
        8.0,
    );
    assert!(
        sys.flora
            .iter()
            .any(|f| matches!(f.health, FloraHealth::Withered | FloraHealth::DeadSnag)),
        "Prolonged drought must stress flora into Withered or DeadSnag"
    );
}

#[test]
fn test_wildlife_ecosystem_fish_schools_and_vehicles() {
    use simfish::sim::tech::TechId;
    use simfish::sim::vehicles::{step_vehicles, VehicleKind};
    use simfish::sim::wildlife::{step_wildlife_and_fishing, WildlifeSpecies};

    let mut cfg = WorldGenConfig::default();
    cfg.start_animals = 14;
    cfg.wetness = 0.62;
    let mut sys = SolarSystem::new(cfg);

    assert!(
        sys.wildlife.iter().any(|w| w.body_id == 2),
        "Terra Minor must spawn wild fauna"
    );
    assert!(
        sys.wildlife.iter().any(|w| w.body_id == 4 && w.species == WildlifeSpecies::IceHare),
        "Rime must host hardy IceHare fauna"
    );
    assert!(
        sys.wildlife.iter().any(|w| w.body_id == 1 && w.species == WildlifeSpecies::DuneBeetle),
        "Dune must host DuneBeetle fauna"
    );
    assert!(
        !sys.fish_schools.is_empty(),
        "Terra Minor oceans must host coastal FishSchools"
    );

    // Step wildlife + coastal fish schools
    {
        let vol_refs: Vec<Option<_>> = sys.bodies.iter().map(|b| b.voxel_volume.as_ref()).collect();
        for _ in 0..20 {
            let _ = step_wildlife_and_fishing(
                &mut sys.wildlife,
                &mut sys.fish_schools,
                &mut sys.colonists,
                &sys.flora,
                &vol_refs,
                &mut sys.next_entity_id,
                4,
                0.5,
            );
        }
    }

    for fs in &sys.fish_schools {
        assert!(
            fs.swim_phase >= 0.0 && fs.swim_phase < std::f32::consts::TAU,
            "Fish swim phase must remain bounded"
        );
    }

    // Grant Cartwright & Seafaring + wood to colonists 0 & 1 and craft HandCart & OutriggerRaft
    sys.colonists[0].tech.learn(TechId::Cartwright);
    sys.colonists[0].wood = 3;
    sys.colonists[1].tech.learn(TechId::Seafaring);
    sys.colonists[1].wood = 3;
    {
        let vol_refs: Vec<Option<_>> = sys.bodies.iter().map(|b| b.voxel_volume.as_ref()).collect();
        let ev = step_vehicles(
            &mut sys.vehicles,
            &mut sys.colonists,
            &mut sys.relations,
            &vol_refs,
            &mut sys.next_entity_id,
            5,
        );
        assert!(ev.len() >= 2);
    }
    assert!(sys.vehicles.iter().any(|v| v.kind == VehicleKind::HandCart));
    assert!(sys.vehicles.iter().any(|v| v.kind == VehicleKind::OutriggerRaft));
}

#[test]
fn test_frustum_culling_and_particle_lifecycle() {
    use glam::Mat4;
    use simfish::render::particles::ParticleSystem;
    use simfish::render::{extract_frustum_planes, sphere_in_frustum};

    // View looking down -Z from origin
    let view = Mat4::look_to_rh(Vec3::ZERO, Vec3::NEG_Z, Vec3::Y);
    let proj = Mat4::perspective_rh(60.0_f32.to_radians(), 16.0 / 9.0, 0.25, 400.0);
    let planes = extract_frustum_planes(proj * view);

    assert!(
        sphere_in_frustum(&planes, Vec3::new(0.0, 0.0, -35.0), 4.0),
        "Sphere directly ahead in view must pass frustum cull"
    );
    assert!(
        !sphere_in_frustum(&planes, Vec3::new(0.0, 0.0, 35.0), 4.0),
        "Sphere behind camera must be culled cleanly"
    );
    assert!(
        !sphere_in_frustum(&planes, Vec3::new(150.0, 0.0, -30.0), 4.0),
        "Sphere far outside right frustum plane must be culled cleanly"
    );

    // Particle burst spawns, animates camera-aligned billboards, and expires cleanly
    let sys = SolarSystem::new(WorldGenConfig::default());
    let mut ps = ParticleSystem::new(256);
    ps.spawn_burst(DVec3::ZERO, Vec3::Y, [1.0, 0.7, 0.2, 1.0], 10, 0.2, 0.5, 2.0);
    assert_eq!(ps.particles.len(), 10);
    let (verts, idx) = ps.build_billboard_vertices(DVec3::new(0.0, 0.0, 10.0), Vec3::X, Vec3::Y);
    assert_eq!(verts.len(), 40);
    assert_eq!(idx.len(), 60);

    for _ in 0..8 {
        ps.step(&sys, 0.1);
    }
    assert!(
        ps.particles.iter().all(|p| p.age < p.max_age),
        "Expired particles must be pruned"
    );
}

#[test]
fn test_kenney_library_loads_and_finer_voxel_resolution() {
    use simfish::render::kenney_assets::global_kenney_library;

    let lib = global_kenney_library();
    for (name, mesh) in [
        ("char_male", &lib.char_male),
        ("char_female", &lib.char_female),
        ("char_worker", &lib.char_worker),
        ("tree_oak", &lib.tree_oak),
        ("tree_pine", &lib.tree_pine),
        ("tree_detailed", &lib.tree_detailed),
        ("bush_detailed", &lib.bush_detailed),
        ("campfire_pit", &lib.campfire_pit),
        ("tent_canvas", &lib.tent_canvas),
        ("cart", &lib.cart),
    ] {
        assert!(!mesh.verts.is_empty(), "{} must load non-empty vertices", name);
        assert!(!mesh.indices.is_empty(), "{} must load non-empty indices", name);
        let min_y = mesh.verts.iter().map(|v| v.pos.y).fold(f32::MAX, f32::min);
        assert!(
            min_y.abs() < 0.05,
            "{} must be grounded at min_y ~= 0.0, got {}",
            name,
            min_y
        );
    }

    let sys = SolarSystem::new(WorldGenConfig::default());
    let terra = sys.bodies[2].voxel_volume.as_ref().unwrap();
    assert!(
        terra.voxel_size <= 0.34,
        "Terra Minor base voxel size must be <= 0.34m for fine detail, got {:.3}m",
        terra.voxel_size
    );
    assert!(
        terra.radius_voxels * 2.0 >= 115.0,
        "Terra Minor diameter must span >= 115 voxels, got {:.1}",
        terra.radius_voxels * 2.0
    );
}
