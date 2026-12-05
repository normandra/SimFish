class_name GoapPlanner
extends RefCounted
## Lowest-cost forward Dijkstra planner over symbolic world-state dictionaries.

const MAX_PLAN_DEPTH: int = 6


static func plan(
	npc: Node,
	world: Node,
	start_state: Dictionary,
	goal: GoapGoal,
	available_actions: Array[GoapAction]
) -> Array[GoapAction]:
	if _satisfies(start_state, goal.desired_state):
		return []

	var usable: Array[GoapAction] = []
	for action in available_actions:
		if action.check_procedural_precondition(npc, world):
			usable.append(action)

	var frontier: Array[Dictionary] = [{
		"state": start_state.duplicate(),
		"cost": 0.0,
		"actions": [] as Array[GoapAction],
	}]
	var best_cost_by_key: Dictionary = {
		_state_key(start_state): 0.0,
	}

	while not frontier.is_empty():
		# Pop lowest-cost node
		var best_idx := 0
		for i in range(1, frontier.size()):
			if frontier[i]["cost"] < frontier[best_idx]["cost"]:
				best_idx = i
		var current: Dictionary = frontier[best_idx]
		frontier.remove_at(best_idx)

		var curr_state: Dictionary = current["state"]
		var curr_cost: float = current["cost"]
		var curr_actions: Array[GoapAction] = current["actions"]

		if _satisfies(curr_state, goal.desired_state):
			return curr_actions

		if curr_actions.size() >= MAX_PLAN_DEPTH:
			continue

		for action in usable:
			if not _satisfies(curr_state, action.preconditions):
				continue
			var next_state := curr_state.duplicate()
			var changed := false
			for k in action.effects.keys():
				if not next_state.has(k) or next_state[k] != action.effects[k]:
					next_state[k] = action.effects[k]
					changed = true
			if not changed:
				continue

			var next_cost := curr_cost + maxf(0.01, action.cost)
			var key := _state_key(next_state)
			if best_cost_by_key.has(key) and best_cost_by_key[key] <= next_cost:
				continue
			best_cost_by_key[key] = next_cost

			var next_actions: Array[GoapAction] = curr_actions.duplicate()
			next_actions.append(action)
			frontier.append({
				"state": next_state,
				"cost": next_cost,
				"actions": next_actions,
			})

	return []


static func _satisfies(state: Dictionary, requirement: Dictionary) -> bool:
	for k in requirement.keys():
		if not state.has(k) or state[k] != requirement[k]:
			return false
	return true


static func _state_key(state: Dictionary) -> String:
	var keys := state.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k in keys:
		parts.append("%s=%s" % [str(k), str(state[k])])
	return "|".join(parts)
