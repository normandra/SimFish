class_name TechTree
extends RefCounted
## Civilization technology tree progressing from Primitive Era through Stone, Timber, and Iron Ages.

signal tech_unlocked(tech_id: String, tech_data: Dictionary)
signal research_changed

const TECH_DEFS: Array[Dictionary] = [
	{
		"id": "stone_tools",
		"name": "Stone Knapping",
		"era": "Stone Age",
		"cost": 18.0,
		"prereqs": [],
		"desc": "Unlocks Storage Yard & +35% harvest/dig speed",
	},
	{
		"id": "silviculture",
		"name": "Seedcraft",
		"era": "Stone Age",
		"cost": 22.0,
		"prereqs": [],
		"desc": "Villagers plant tree seeds & +40% growth rate",
	},
	{
		"id": "timber_framing",
		"name": "Timber Carpentry",
		"era": "Timber Age",
		"cost": 30.0,
		"prereqs": ["stone_tools"],
		"desc": "Unlocks Timber Cottages with warm beds",
	},
	{
		"id": "deep_mining",
		"name": "Deep Mining",
		"era": "Timber Age",
		"cost": 34.0,
		"prereqs": ["stone_tools"],
		"desc": "Unlocks Copper & Iron Ore excavation",
	},
	{
		"id": "hearth_baking",
		"name": "Hearth Baking",
		"era": "Timber Age",
		"cost": 34.0,
		"prereqs": ["timber_framing"],
		"desc": "Unlocks Red Market Bakery & bread baking",
	},
	{
		"id": "metallurgy",
		"name": "Iron Smelting",
		"era": "Iron Age",
		"cost": 45.0,
		"prereqs": ["deep_mining", "timber_framing"],
		"desc": "Unlocks Green Village Forge & +40% tool speed",
	},
]

var unlocked: Dictionary = {}
var progress: Dictionary = {}
var active_tech_id: String = "stone_tools"


func is_unlocked(tech_id: String) -> bool:
	return bool(unlocked.get(tech_id, false))


func get_tech_def(tech_id: String) -> Dictionary:
	for td in TECH_DEFS:
		if td["id"] == tech_id:
			return td
	return {}


func can_research(tech_id: String) -> bool:
	if is_unlocked(tech_id):
		return false
	var td := get_tech_def(tech_id)
	if td.is_empty():
		return false
	for req in td["prereqs"]:
		if not is_unlocked(req):
			return false
	return true


func set_active_tech(tech_id: String) -> bool:
	if not can_research(tech_id):
		return false
	active_tech_id = tech_id
	research_changed.emit()
	return true


func unlock_tech(tech_id: String) -> void:
	if is_unlocked(tech_id):
		return
	var td := get_tech_def(tech_id)
	if td.is_empty():
		return
	unlocked[tech_id] = true
	progress[tech_id] = float(td["cost"])
	if active_tech_id == tech_id:
		active_tech_id = _pick_next_tech()
	tech_unlocked.emit(tech_id, td)
	research_changed.emit()


func add_research_points(amount: float) -> String:
	if active_tech_id.is_empty() or not can_research(active_tech_id):
		active_tech_id = _pick_next_tech()
	if active_tech_id.is_empty():
		return ""
	var td := get_tech_def(active_tech_id)
	if td.is_empty():
		return ""
	var cur := float(progress.get(active_tech_id, 0.0)) + amount
	var cost := float(td["cost"])
	progress[active_tech_id] = minf(cost, cur)
	if cur >= cost:
		var finished_id := active_tech_id
		unlock_tech(finished_id)
		return finished_id
	research_changed.emit()
	return ""


func _pick_next_tech() -> String:
	for td in TECH_DEFS:
		var tid: String = td["id"]
		if can_research(tid):
			return tid
	return ""


func get_active_progress_ratio() -> float:
	if active_tech_id.is_empty():
		return 1.0 if unlocked.size() >= TECH_DEFS.size() else 0.0
	var td := get_tech_def(active_tech_id)
	if td.is_empty():
		return 0.0
	return clampf(float(progress.get(active_tech_id, 0.0)) / float(td["cost"]), 0.0, 1.0)


func get_era_name() -> String:
	if is_unlocked("metallurgy"):
		return "Iron Age"
	if is_unlocked("timber_framing") or is_unlocked("deep_mining") or is_unlocked("hearth_baking"):
		return "Timber Age"
	if is_unlocked("stone_tools") or is_unlocked("silviculture"):
		return "Stone Age"
	return "Primitive Era"


func get_work_speed_mult() -> float:
	var mult := 1.0
	if is_unlocked("stone_tools"):
		mult += 0.35
	if is_unlocked("metallurgy"):
		mult += 0.40
	return mult


func get_growth_mult() -> float:
	return 1.40 if is_unlocked("silviculture") else 1.0


func get_all_techs() -> Array[Dictionary]:
	var res: Array[Dictionary] = []
	for td in TECH_DEFS:
		var tid: String = td["id"]
		var entry := td.duplicate()
		entry["unlocked"] = is_unlocked(tid)
		entry["available"] = can_research(tid)
		entry["active"] = (active_tech_id == tid)
		entry["progress"] = float(progress.get(tid, 0.0))
		res.append(entry)
	return res
