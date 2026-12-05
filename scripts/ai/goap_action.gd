class_name GoapAction
extends RefCounted
## Base GOAP action with symbolic preconditions/effects, cost, and execution lifecycle.

enum Status { RUNNING, COMPLETED, FAILED }

var id: String = "action"
var display_name: String = "Action"
var cost: float = 1.0
var interaction_range: float = 1.35
var preconditions: Dictionary = {}
var effects: Dictionary = {}


func check_procedural_precondition(_npc: Node, _world: Node) -> bool:
	return true


func get_target_position(npc: Node, _world: Node) -> Vector3:
	return npc.global_position


func on_start(_npc: Node, _world: Node) -> bool:
	return true


func perform(_npc: Node, _world: Node, _delta: float) -> int:
	return Status.COMPLETED


func on_abort(_npc: Node, _world: Node) -> void:
	pass


func get_active_anim() -> String:
	return "interact-right"
