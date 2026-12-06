class_name CairnEntity
extends InspectableEntity
## Memorial stone cairn left behind by a deceased villager, preserving their full Dwarf-Fortress chronicle.

const SCENE_ROCK := preload("res://assets/kenney/nature-kit/rock_smallA.glb")

var deceased_name: String = "Villager"
var cause_of_death: String = "old age"
var age_at_death: float = 0.0
var known_summary: String = "None (Primitive)"


func setup_cairn(npc: Node, cause: String, world: Node) -> void:
	if npc == null:
		return
	deceased_name = str(npc.npc_name)
	cause_of_death = cause
	age_at_death = float(npc.age_days)
	if npc.has_method("get_known_tech_summary"):
		known_summary = str(npc.get_known_tech_summary())

	var base_stone := SCENE_ROCK.instantiate()
	base_stone.scale = Vector3(1.5, 1.05, 1.4)
	add_child(base_stone)

	var top_stone := SCENE_ROCK.instantiate()
	top_stone.position = Vector3(0.03, 0.34, -0.02)
	top_stone.rotation_degrees = Vector3(8.0, 42.0, -5.0)
	top_stone.scale = Vector3(0.88, 0.78, 0.85)
	add_child(top_stone)

	if world != null and world.has_method("apply_stylized_materials"):
		world.apply_stylized_materials(base_stone, Color(0.56, 0.57, 0.60))
		world.apply_stylized_materials(top_stone, Color(0.64, 0.65, 0.68))

	history = PackedStringArray()
	if npc.has_method("get_history_entries"):
		for h in npc.get_history_entries(40):
			history.append(h)

	setup_pick_collider(0.65, 1.35, 1.35)


func get_inspect_data() -> Dictionary:
	return {
		"kind": "building",
		"title": "%s's Cairn" % deceased_name,
		"subtitle": "Memorial • %s" % cause_of_death.capitalize(),
		"icon_key": "stone",
		"bars": [
			{"label": "Age", "value": clampf(age_at_death, 0.0, 100.0), "color": "yellow"},
		],
		"stats": [
			"Deceased: %s" % deceased_name,
			"Cause: %s" % cause_of_death.capitalize(),
			"Lived: %.1f days" % age_at_death,
			"Knows: %s" % known_summary,
		],
		"history": get_history_entries(24),
	}
