class_name SpawnCatalog
extends RefCounted

## 把 JSON 行转换成按 (time, 行号) 排序的 SpawnEvent 数组。
## 只做解析与排序，不做运行计时。


static func build(rows: Array, battle: int) -> Array:
	var events: Array = []
	var row_index := 0
	for row in rows:
		row_index += 1
		if not (row is Dictionary):
			continue
		if int(row.get("battle", 0)) != battle:
			continue
		events.append(SpawnEvent.new(row, row_index))

	events.sort_custom(func(a, b):
		if is_equal_approx(a.time, b.time):
			return a.row < b.row
		return a.time < b.time
	)
	return events


static func validate(events: Array, routes: Dictionary, enemy_defs: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	for event in events:
		var where := "出怪 %.1fs %s" % [event.time, str(event.enemy_id)]
		if event.time < 0.0:
			errors.append("%s: 时间不能为负" % where)
		if event.count <= 0:
			errors.append("%s: 数量必须 > 0" % where)
		if event.interval < 0.0:
			errors.append("%s: 间隔不能为负" % where)
		if not routes.has(event.route_id):
			errors.append("%s: 路线 %s 不存在" % [where, str(event.route_id)])
		var is_boss := str(event.enemy_id).begins_with("BOSS")
		if not is_boss and not enemy_defs.has(event.enemy_id):
			errors.append("%s: 未加载的敌人 ID" % where)
		if event.uses_mutation_stats:
			if is_boss or not event.valid_mutation_slots:
				errors.append("%s: mutationSlots 必须是普通敌人互异且有效的出场序号" % where)
	return errors
