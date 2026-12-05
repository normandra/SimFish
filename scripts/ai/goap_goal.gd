class_name GoapGoal
extends RefCounted
## Symbolic desired world state and priority score for GOAP planning.

var id: String
var display_name: String
var desired_state: Dictionary
var priority: float


func _init(p_id: String, p_display_name: String, p_desired_state: Dictionary, p_priority: float) -> void:
	id = p_id
	display_name = p_display_name
	desired_state = p_desired_state
	priority = p_priority
