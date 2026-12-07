use std::collections::HashMap;

use glam::Vec3;

use crate::sim::colonist::Colonist;
use crate::sim::society::{pair_key, Relationship};
use crate::sim::tech::TechId;
use crate::voxel::volume::PlanetVoxelVolume;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum VehicleKind {
    HandCart,
    OutriggerRaft,
}

impl VehicleKind {
    pub fn display_name(self) -> &'static str {
        match self {
            VehicleKind::HandCart => "Hand Cart",
            VehicleKind::OutriggerRaft => "Outrigger Raft",
        }
    }
}

#[derive(Clone, Debug)]
pub struct Vehicle {
    pub id: u64,
    pub kind: VehicleKind,
    pub body_id: usize,
    pub local_pos: Vec3,
    pub facing: Vec3,
    pub owner_id: u64,
    pub rider_id: Option<u64>,
    pub built_day: u32,
}

pub fn step_vehicles(
    vehicles: &mut Vec<Vehicle>,
    colonists: &mut [Colonist],
    relations: &mut HashMap<(u64, u64), Relationship>,
    vols: &[Option<&PlanetVoxelVolume>],
    next_id: &mut u64,
    day_count: u32,
) -> Vec<(String, Option<u64>)> {
    let mut events = Vec::new();

    // 1. Craft HandCart (Cartwright) or OutriggerRaft (Seafaring)
    for c in colonists.iter_mut() {
        if !c.alive || vehicles.len() >= 12 {
            continue;
        }
        let owns_any = vehicles.iter().any(|v| v.owner_id == c.id);
        if owns_any {
            continue;
        }
        let submerged_near = vols
            .get(c.body_id)
            .and_then(|v| v.as_ref())
            .map_or(false, |vol| {
                vol.is_submerged_at_dir((c.local_pos.normalize() + c.facing * 0.25).normalize())
            });

        if c.tech.has(TechId::Seafaring) && c.wood >= 2 && (submerged_near || vehicles.iter().filter(|v| v.kind == VehicleKind::OutriggerRaft).count() < 2) {
            c.wood -= 2;
            let vid = *next_id;
            *next_id += 1;
            vehicles.push(Vehicle {
                id: vid,
                kind: VehicleKind::OutriggerRaft,
                body_id: c.body_id,
                local_pos: c.local_pos + c.facing * 0.8,
                facing: c.facing,
                owner_id: c.id,
                rider_id: Some(c.id),
                built_day: day_count,
            });
            c.push_bio(format!("Day {}: Built an Outrigger Raft", day_count));
            events.push((format!("{} launched an Outrigger Raft", c.name), Some(c.id)));
        } else if c.tech.has(TechId::Cartwright) && c.wood >= 2 {
            c.wood -= 2;
            let vid = *next_id;
            *next_id += 1;
            vehicles.push(Vehicle {
                id: vid,
                kind: VehicleKind::HandCart,
                body_id: c.body_id,
                local_pos: c.local_pos + c.facing * 0.7,
                facing: c.facing,
                owner_id: c.id,
                rider_id: Some(c.id),
                built_day: day_count,
            });
            c.push_bio(format!("Day {}: Crafted a Hand Cart", day_count));
            events.push((format!("{} built a Hand Cart", c.name), Some(c.id)));
        }
    }

    // 2. Owner riding + friendly borrowing vs scarcity theft
    let col_names: HashMap<u64, String> =
        colonists.iter().map(|c| (c.id, c.name.clone())).collect();
    for v in vehicles.iter_mut() {
        // Keep vehicle synced with active rider if alive & nearby
        if let Some(rid) = v.rider_id {
            if let Some(c) = colonists.iter().find(|c| c.id == rid && c.alive && c.body_id == v.body_id) {
                v.facing = c.facing;
                let base_r = match v.kind {
                    VehicleKind::OutriggerRaft => vols
                        .get(v.body_id)
                        .and_then(|vol| vol.as_ref())
                        .and_then(|vol| vol.water_radius_m)
                        .unwrap_or_else(|| c.local_pos.length())
                        .max(c.local_pos.length()),
                    VehicleKind::HandCart => c.local_pos.length(),
                };
                let dir = (c.local_pos + c.facing * 0.55).normalize_or_zero();
                v.local_pos = dir * base_r;
                continue;
            } else {
                v.rider_id = None;
            }
        }

        // Idle vehicle: nearby desperate rival can steal ownership, friend can borrow
        for c in colonists.iter() {
            if !c.alive || c.body_id != v.body_id || c.id == v.owner_id {
                continue;
            }
            if c.local_pos.distance(v.local_pos) <= 2.2 {
                let rel = relations.entry(pair_key(c.id, v.owner_id)).or_default();
                if rel.affinity >= 30.0 {
                    v.rider_id = Some(c.id);
                    break;
                } else if c.hunger < 30.0 || rel.affinity <= -15.0 {
                    let old_owner = col_names.get(&v.owner_id).cloned().unwrap_or_else(|| "a pioneer".to_string());
                    rel.affinity = (rel.affinity - 30.0).clamp(-100.0, 100.0);
                    v.owner_id = c.id;
                    v.rider_id = Some(c.id);
                    events.push((
                        format!("{} stole {}'s {}", c.name, old_owner, v.kind.display_name()),
                        Some(c.id),
                    ));
                    break;
                }
            }
        }
    }

    events
}
