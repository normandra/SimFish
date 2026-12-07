use std::collections::HashMap;

use glam::Vec3;

use crate::sim::colonist::{Colonist, StructureKind, WeaponKind, WorldStructure};
use crate::sim::goap::{GoapAction, GoapGoal};
use crate::sim::tech::{TechId, TechKnowledge};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RelationKind {
    Stranger,
    Acquaintance,
    Friend,
    Partner,
    Rival,
    ParentChild,
}

impl RelationKind {
    pub fn label(self) -> &'static str {
        match self {
            RelationKind::Stranger => "Stranger",
            RelationKind::Acquaintance => "Acquaintance",
            RelationKind::Friend => "Friend",
            RelationKind::Partner => "Partner",
            RelationKind::Rival => "Rival",
            RelationKind::ParentChild => "Kin",
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Relationship {
    pub affinity: f32, // -100..+100
    pub kind: RelationKind,
    pub last_day: u32,
}

impl Default for Relationship {
    fn default() -> Self {
        Self {
            affinity: 0.0,
            kind: RelationKind::Stranger,
            last_day: 1,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Tribe {
    pub id: u64,
    pub name: String,
    pub color: [f32; 3],
    pub founded_day: u32,
    pub body_id: usize,
    pub home_dir: Vec3,
}

#[inline]
pub fn pair_key(a: u64, b: u64) -> (u64, u64) {
    if a <= b { (a, b) } else { (b, a) }
}

const TRIBE_NAMES: [&str; 8] = [
    "Sunward Kin",
    "Ember Hearth",
    "Stonebound",
    "Mossfolk",
    "Starwatchers",
    "Oakridge Clan",
    "Canyon Walkers",
    "Tideborn",
];

const TRIBE_COLORS: [[f32; 3]; 8] = [
    [0.88, 0.44, 0.22],
    [0.24, 0.68, 0.84],
    [0.42, 0.76, 0.34],
    [0.86, 0.70, 0.22],
    [0.72, 0.42, 0.78],
    [0.32, 0.52, 0.86],
    [0.82, 0.34, 0.48],
    [0.42, 0.78, 0.68],
];

const CHILD_NAMES: [&str; 16] = [
    "Lark", "Rowan", "Briar", "Cyrus", "Faye", "Gale", "Haven", "Iris",
    "Jude", "Kestrel", "Linden", "Moss", "Nova", "Reed", "Sage", "Vale",
];

pub fn step_society(
    colonists: &mut Vec<Colonist>,
    structures: &mut Vec<WorldStructure>,
    relations: &mut HashMap<(u64, u64), Relationship>,
    tribes: &mut Vec<Tribe>,
    next_entity_id: &mut u64,
    next_tribe_id: &mut u64,
    day_count: u32,
    dt: f64,
) -> Vec<(String, Option<u64>)> {
    let mut events = Vec::new();
    let dt_f = dt as f32;

    // 1. Weapon crafting from discovered tech & personal stockpile
    for c in colonists.iter_mut() {
        if !c.alive {
            continue;
        }
        if c.tech.has(TechId::Metallurgy) && c.iron >= 1 && c.weapon < WeaponKind::IronAxe {
            c.iron -= 1;
            c.weapon = WeaponKind::IronAxe;
            c.push_bio(format!("Day {}: Forged an Iron Axe", day_count));
            events.push((format!("{} forged an Iron Axe", c.name), Some(c.id)));
        } else if c.tech.has(TechId::Knapping) && c.stone >= 1 && c.weapon < WeaponKind::StoneAxe {
            c.stone -= 1;
            c.weapon = WeaponKind::StoneAxe;
            c.push_bio(format!("Day {}: Knapped a Stone Axe", day_count));
        } else if c.wood >= 2 && c.weapon == WeaponKind::None {
            c.wood -= 1;
            c.weapon = WeaponKind::WoodClub;
        }
    }

    // 2. Proximity bonding, emergent tribe founding, scarcity theft/defense, and reproduction
    let mut new_children: Vec<Colonist> = Vec::new();
    let alive_count = colonists.iter().filter(|c| c.alive).count();
    let has_any_shelter = structures
        .iter()
        .any(|s| s.kind == StructureKind::Shelter || s.kind == StructureKind::Campfire);

    let len = colonists.len();
    for i in 0..len {
        if !colonists[i].alive {
            continue;
        }
        for j in (i + 1)..len {
            if !colonists[j].alive || colonists[i].body_id != colonists[j].body_id {
                continue;
            }
            let dist = colonists[i].local_pos.distance(colonists[j].local_pos);
            if dist > 5.5 {
                continue;
            }

            let id_a = colonists[i].id;
            let id_b = colonists[j].id;
            let key = pair_key(id_a, id_b);
            let is_kin = colonists[i].parent_a == Some(id_b)
                || colonists[i].parent_b == Some(id_b)
                || colonists[j].parent_a == Some(id_a)
                || colonists[j].parent_b == Some(id_a)
                || (colonists[i].parent_a.is_some()
                    && colonists[i].parent_a == colonists[j].parent_a);

            // Friendly social warmth & bond gain
            let rel = relations.entry(key).or_default();
            if rel.kind != RelationKind::Rival {
                rel.affinity = (rel.affinity + dt_f * 2.2).clamp(-100.0, 100.0);
                rel.last_day = day_count;
                if is_kin {
                    rel.kind = RelationKind::ParentChild;
                } else if rel.affinity >= 68.0
                    && colonists[i].age_days >= 14.0
                    && colonists[j].age_days >= 14.0
                {
                    if rel.kind != RelationKind::Partner {
                        rel.kind = RelationKind::Partner;
                        let name_i = colonists[i].name.clone();
                        let name_j = colonists[j].name.clone();
                        let msg = format!("{} and {} became Partners", name_i, name_j);
                        colonists[i].push_bio(format!("Day {}: Partnered with {}", day_count, name_j));
                        colonists[j].push_bio(format!("Day {}: Partnered with {}", day_count, name_i));
                        events.push((msg, Some(id_a)));
                    }
                } else if rel.affinity >= 38.0 {
                    rel.kind = RelationKind::Friend;
                } else if rel.affinity >= 12.0 {
                    rel.kind = RelationKind::Acquaintance;
                }
            }

            // Emergent tribe founding around a hearth/camp
            if rel.affinity >= 45.0 && has_any_shelter {
                let ta = colonists[i].tribe_id;
                let tb = colonists[j].tribe_id;
                if ta.is_none() && tb.is_none() {
                    let tid = *next_tribe_id;
                    *next_tribe_id += 1;
                    let t_idx = ((tid - 1) as usize) % TRIBE_NAMES.len();
                    let t_col = TRIBE_COLORS[t_idx];
                    let t_name = TRIBE_NAMES[t_idx].to_string();
                    let body_id = colonists[i].body_id;
                    let home_dir = colonists[i].local_pos.normalize_or_zero();
                    tribes.push(Tribe {
                        id: tid,
                        name: t_name.clone(),
                        color: t_col,
                        founded_day: day_count,
                        body_id,
                        home_dir,
                    });
                    colonists[i].tribe_id = Some(tid);
                    colonists[j].tribe_id = Some(tid);
                    colonists[i].tunic_color = t_col;
                    colonists[j].tunic_color = t_col;
                    events.push((
                        format!("{} & {} founded tribe {}", colonists[i].name, colonists[j].name, t_name),
                        Some(id_a),
                    ));
                } else if let (Some(t), None) = (ta, tb) {
                    if let Some(tr) = tribes.iter().find(|tr| tr.id == t) {
                        colonists[j].tribe_id = Some(t);
                        colonists[j].tunic_color = tr.color;
                    }
                } else if let (None, Some(t)) = (ta, tb) {
                    if let Some(tr) = tribes.iter().find(|tr| tr.id == t) {
                        colonists[i].tribe_id = Some(t);
                        colonists[i].tunic_color = tr.color;
                    }
                }
            }

            // Scarcity foraging raid / rivalry skirmish
            if dist <= 2.4 {
                let a_starving = colonists[i].hunger < 22.0 && colonists[i].food == 0 && colonists[j].food > 0;
                let b_starving = colonists[j].hunger < 22.0 && colonists[j].food == 0 && colonists[i].food > 0;
                if a_starving && !is_kin {
                    colonists[j].food -= 1;
                    colonists[i].food += 1;
                    let pwr_j = colonists[j].weapon.combat_power();
                    colonists[i].health = (colonists[i].health - pwr_j * 0.65).max(0.0);
                    let r = relations.entry(key).or_default();
                    r.affinity = (r.affinity - 35.0).clamp(-100.0, 100.0);
                    r.kind = RelationKind::Rival;
                    events.push((
                        format!("{} stole food from {} (Skirmish!)", colonists[i].name, colonists[j].name),
                        Some(id_i_or_j(id_a)),
                    ));
                } else if b_starving && !is_kin {
                    colonists[i].food -= 1;
                    colonists[j].food += 1;
                    let pwr_i = colonists[i].weapon.combat_power();
                    colonists[j].health = (colonists[j].health - pwr_i * 0.65).max(0.0);
                    let r = relations.entry(key).or_default();
                    r.affinity = (r.affinity - 35.0).clamp(-100.0, 100.0);
                    r.kind = RelationKind::Rival;
                    events.push((
                        format!("{} stole food from {} (Skirmish!)", colonists[j].name, colonists[i].name),
                        Some(id_b),
                    ));
                }
            }

            // Reproduction between healthy partnered adults
            let is_partner = relations
                .get(&key)
                .map_or(false, |r| r.kind == RelationKind::Partner);
            if is_partner
                && !is_kin
                && alive_count + new_children.len() < 34
                && colonists[i].reproduce_cooldown <= 0.0
                && colonists[j].reproduce_cooldown <= 0.0
                && colonists[i].hunger > 55.0
                && colonists[j].hunger > 55.0
                && colonists[i].health > 65.0
                && colonists[j].health > 65.0
            {
                let cid = *next_entity_id;
                *next_entity_id += 1;
                colonists[i].reproduce_cooldown = 42.0;
                colonists[j].reproduce_cooldown = 42.0;
                let cname = CHILD_NAMES[(cid as usize) % CHILD_NAMES.len()].to_string();
                let gen = colonists[i].generation.max(colonists[j].generation) + 1;
                let tribe_id = colonists[i].tribe_id.or(colonists[j].tribe_id);
                let tunic = colonists[i].tunic_color;
                let mut child_tech = TechKnowledge::new();
                if let Some(t) = colonists[i].tech.teachable_to(&child_tech) {
                    child_tech.learn(t);
                }

                let child = Colonist {
                    id: cid,
                    name: cname.clone(),
                    body_id: colonists[i].body_id,
                    local_pos: colonists[i].local_pos,
                    local_vel: Vec3::ZERO,
                    facing: colonists[i].facing,
                    walk_phase: 0.0,
                    alive: true,
                    birth_day: day_count,
                    player_controlled: false,
                    death_day: None,
                    cause_of_death: None,
                    age_days: 0.0,
                    max_age_days: 74.0 + ((cid % 19) as f32),
                    generation: gen,
                    parent_a: Some(id_a),
                    parent_b: Some(id_b),
                    tribe_id,
                    hunger: 88.0,
                    energy: 92.0,
                    warmth: 85.0,
                    social: 80.0,
                    health: 100.0,
                    wood: 0,
                    stone: 0,
                    iron: 0,
                    food: 1,
                    weapon: WeaponKind::None,
                    tech: child_tech,
                    goal: GoapGoal::ExploreWorld,
                    action: GoapAction::WanderExplore,
                    planned_chain: vec![GoapAction::WanderExplore],
                    action_timer: 1.0,
                    replan_timer: 0.5,
                    teach_cooldown: 4.0,
                    reproduce_cooldown: 24.0,
                    target_local: None,
                    target_block: None,
                    target_entity: None,
                    waypoints: Default::default(),
                    tunic_color: tunic,
                    hair_color: colonists[j].hair_color,
                    biography: vec![format!(
                        "Day {}: Born to {} & {} (Gen {})",
                        day_count, colonists[i].name, colonists[j].name, gen
                    )],
                };
                relations.insert(
                    pair_key(id_a, cid),
                    Relationship {
                        affinity: 85.0,
                        kind: RelationKind::ParentChild,
                        last_day: day_count,
                    },
                );
                relations.insert(
                    pair_key(id_b, cid),
                    Relationship {
                        affinity: 85.0,
                        kind: RelationKind::ParentChild,
                        last_day: day_count,
                    },
                );
                colonists[i].push_bio(format!("Day {}: Welcomed child {}", day_count, cname));
                colonists[j].push_bio(format!("Day {}: Welcomed child {}", day_count, cname));
                events.push((
                    format!(
                        "{} was born to {} & {} (Gen {})",
                        cname, colonists[i].name, colonists[j].name, gen
                    ),
                    Some(cid),
                ));
                new_children.push(child);
            }
        }
    }

    colonists.extend(new_children);

    // 3. Natural & tragic mortality -> permanent Memorial Cairns
    for c in colonists.iter_mut() {
        if !c.alive {
            continue;
        }
        let cause = if c.age_days >= c.max_age_days {
            Some("Old Age".to_string())
        } else if c.health <= 0.0 {
            if c.hunger <= 2.0 {
                Some("Starvation".to_string())
            } else if c.warmth <= 2.0 {
                Some("Exposure".to_string())
            } else {
                Some("Skirmish Wounds".to_string())
            }
        } else {
            None
        };

        if let Some(reason) = cause {
            c.alive = false;
            c.death_day = Some(day_count);
            c.cause_of_death = Some(reason.clone());
            c.push_bio(format!("Day {}: Passed away ({})", day_count, reason));

            let cairn_id = *next_entity_id;
            *next_entity_id += 1;
            let n = c.local_pos.normalize_or_zero();
            structures.push(WorldStructure {
                id: cairn_id,
                body_id: c.body_id,
                kind: StructureKind::Cairn,
                local_pos: c.local_pos,
                normal: if n.length_squared() > 0.01 { n } else { Vec3::Y },
                builder_id: Some(c.id),
                tribe_id: c.tribe_id,
                built_day: day_count,
                label: format!("Cairn of {}", c.name),
                epitaph: format!(
                    "{} · Lived {}y (D{}–D{}) · Cause: {}",
                    c.name,
                    c.age_days.floor() as u32,
                    c.birth_day,
                    day_count,
                    reason
                ),
                progress: 1.0,
            });
            events.push((
                format!("{} died on Day {} ({})", c.name, day_count, reason),
                Some(cairn_id),
            ));
        }
    }

    events
}

#[inline]
fn id_i_or_j(id: u64) -> u64 {
    id
}
