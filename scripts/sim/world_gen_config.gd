class_name WorldGenConfig
extends RefCounted
## Configuration parameters for procedural world generation at simulation startup.

enum PlanetSize { SMALL, MEDIUM, LARGE }
enum StartEra { DAWN, EARLY_VILLAGE, THRIVING_SETTLEMENT }

var world_seed: int = 0 # 0 = baseline deterministic layout; non-zero = procedural seeded continents
var planet_size: int = PlanetSize.MEDIUM
var starting_humans: int = 6
var starting_animals: int = 8
var starting_trees: int = 16
var wetness: float = 0.50
var start_era: int = StartEra.DAWN


static func create_default() -> RefCounted:
	return new()


func duplicate_config() -> RefCounted:
	var c := new()
	c.world_seed = world_seed
	c.planet_size = planet_size
	c.starting_humans = starting_humans
	c.starting_animals = starting_animals
	c.starting_trees = starting_trees
	c.wetness = wetness
	c.start_era = start_era
	return c


func get_planet_radius() -> float:
	match planet_size:
		PlanetSize.SMALL:
			return 18.0
		PlanetSize.LARGE:
			return 30.0
		_:
			return 24.0


func get_water_radius() -> float:
	return get_planet_radius() - 0.38


func get_face_res() -> int:
	match planet_size:
		PlanetSize.SMALL:
			return 16
		PlanetSize.LARGE:
			return 24
		_:
			return 20


func get_size_label() -> String:
	match planet_size:
		PlanetSize.SMALL:
			return "Small"
		PlanetSize.LARGE:
			return "Large"
		_:
			return "Medium"


func get_wetness_label() -> String:
	if wetness < 0.20:
		return "Arid"
	elif wetness < 0.40:
		return "Dry"
	elif wetness < 0.60:
		return "Balanced"
	elif wetness < 0.80:
		return "Lush"
	return "Oceanic"


func get_era_label() -> String:
	match start_era:
		StartEra.EARLY_VILLAGE:
			return "Early Village"
		StartEra.THRIVING_SETTLEMENT:
			return "Thriving Settlement"
		_:
			return "Dawn Era"


func get_era_summary() -> String:
	match start_era:
		StartEra.EARLY_VILLAGE:
			return "Fire, stone tools, hearth, stockpile & shelter already established."
		StartEra.THRIVING_SETTLEMENT:
			return "Established settlement with cottage, tilled farms, tools & transport."
		_:
			return "Pure primitive beginning — no tools, buildings, or shared knowledge."
