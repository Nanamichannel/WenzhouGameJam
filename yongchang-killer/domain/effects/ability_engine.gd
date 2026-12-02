class_name AbilityEngine
extends RefCounted

## 触发器分发：按顺序执行卡牌能力，动作由运行态注册。
## 只负责“什么时候、按什么顺序、执行哪些动作”，不知道伤害/手牌/盟约的具体实现。

signal ability_fired(record: Dictionary)

const MAX_LOG := 200

var log: Array = []
var _actions: Dictionary = {}


func register_action(kind: String, handler: Callable) -> void:
	_actions[kind] = handler


func fire(trigger: StringName, entries: Array, env: Dictionary = {}) -> void:
	for entry in entries:
		var abilities = entry.get("abilities", [])
		if not (abilities is Array):
			continue
		for ability in abilities:
			if not (ability is Dictionary):
				continue
			if StringName(str(ability.get("trigger", ""))) != trigger:
				continue
			if not _scope_ok(str(ability.get("scope", "any")), str(entry.get("zone", ""))):
				continue

			var record := {
				"time": float(env.get("time", 0.0)),
				"card": str(entry.get("card_id", "")),
				"zone": str(entry.get("zone", "")),
				"trigger": str(trigger),
				"ability": str(ability.get("id", "")),
				"actions": [],
			}

			for action in ability.get("actions", []):
				if not (action is Dictionary):
					continue
				var kind := str(action.get("kind", ""))
				var handler = _actions.get(kind, null)
				if handler == null:
					record["actions"].append({"kind": kind, "error": "no_handler"})
					continue
				var result = handler.call(action, entry, env)
				record["actions"].append({"kind": kind, "result": result})

			log.append(record)
			if log.size() > MAX_LOG:
				log.pop_front()
			ability_fired.emit(record)


func _scope_ok(scope: String, zone: String) -> bool:
	match scope:
		"", "any":
			return true
		"field":
			return zone == "field"
		"hand":
			return zone == "hand"
		"hand_or_field":
			return zone == "hand" or zone == "field"
		_:
			return true
