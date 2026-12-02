extends SceneTree

## 汇总 user://runs/*.json，给 M10 平衡调参用。
##   godot --headless --path . --script res://tools/analyze_runs.gd


func _initialize() -> void:
	var all_runs := _load_runs()
	var runs: Array = []
	var ignored := 0
	for run in all_runs:
		if float(run.get("durationSec", 0.0)) < 1.0:
			ignored += 1
		else:
			runs.append(run)
	if ignored > 0:
		print("忽略 %d 份不足 1 秒的报告（多为自动化测试）。" % ignored)
	if runs.is_empty():
		print("没有找到可用的 user://runs/*.json。先玩一局，结算页会自动写入。")
		quit()
		return

	var wins := 0
	var losses := 0
	var total_duration := 0.0
	var total_battles := 0
	var battle_stats: Dictionary = {}
	var loss_battles: Dictionary = {}
	var picks: Dictionary = {}
	var buys: Dictionary = {}

	for run in runs:
		var result := str(run.get("result", ""))
		if result == "win":
			wins += 1
		elif result == "lose":
			losses += 1
		total_duration += float(run.get("durationSec", 0.0))
		total_battles += int(run.get("battlesCompleted", 0))

		var log: Array = run.get("battleLog", []) if run.get("battleLog", []) is Array else []
		for entry in log:
			if not (entry is Dictionary):
				continue
			var battle := int(entry.get("battle", 0))
			var stat: Dictionary = battle_stats.get(battle, {"plays": 0, "wins": 0, "losses": 0, "sim": 0.0, "damage": 0, "gold": 0.0})
			stat["plays"] = int(stat["plays"]) + 1
			stat["sim"] = float(stat["sim"]) + float(entry.get("simSec", 0.0))
			stat["damage"] = int(stat["damage"]) + int(entry.get("damageToBase", 0))
			stat["gold"] = float(stat["gold"]) + float(entry.get("goldAfter", 0))
			if str(entry.get("result", "")) == "win":
				stat["wins"] = int(stat["wins"]) + 1
			else:
				stat["losses"] = int(stat["losses"]) + 1
				loss_battles[battle] = int(loss_battles.get(battle, 0)) + 1
			battle_stats[battle] = stat

		_merge_counts(picks, run.get("rewardPicks", {}))
		_merge_counts(buys, run.get("shopBuys", {}))

	print("== 试玩汇总：%d 局 ==" % runs.size())
	print("胜 %d / 负 %d    胜率 %.0f%%" % [wins, losses, 100.0 * float(wins) / maxf(1.0, float(runs.size()))])
	print("平均时长 %s    平均完成 %.1f 场" % [
		_format_time(total_duration / maxf(1.0, float(runs.size()))),
		float(total_battles) / maxf(1.0, float(runs.size())),
	])
	print("")

	print("每场：")
	for battle in _sorted_keys(battle_stats):
		var stat: Dictionary = battle_stats[battle]
		var plays := maxi(1, int(stat["plays"]))
		print("  第 %d 场：%d 次，胜 %d 负 %d，平均 %.0fs，平均承伤 %.1f，平均战后金币 %.0f" % [
			battle,
			int(stat["plays"]),
			int(stat["wins"]),
			int(stat["losses"]),
			float(stat["sim"]) / float(plays),
			float(stat["damage"]) / float(plays),
			float(stat["gold"]) / float(plays),
		])

	if not loss_battles.is_empty():
		print("")
		print("失败波次：")
		for battle in _sorted_keys(loss_battles):
			print("  第 %d 场失败 %d 次" % [battle, int(loss_battles[battle])])

	print("")
	print("奖励选择：%s" % _top_counts(picks))
	print("商店购买：%s" % _top_counts(buys))
	quit()


func _load_runs() -> Array:
	var dir := DirAccess.open("user://runs")
	if dir == null:
		return []
	var out: Array = []
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string("user://runs/" + file_name))
			if parsed is Dictionary:
				out.append(parsed)
		file_name = dir.get_next()
	dir.list_dir_end()
	return out


func _merge_counts(target: Dictionary, source) -> void:
	if not (source is Dictionary):
		return
	for key in source.keys():
		target[str(key)] = int(target.get(str(key), 0)) + int(source[key])


func _sorted_keys(data: Dictionary) -> Array:
	var keys: Array = data.keys()
	keys.sort()
	return keys


func _top_counts(counts: Dictionary, limit: int = 5) -> String:
	if counts.is_empty():
		return "无"
	var keys: Array = counts.keys()
	keys.sort_custom(func(a, b): return int(counts[a]) > int(counts[b]))
	var parts: Array[String] = []
	for index in range(mini(limit, keys.size())):
		var key: String = str(keys[index])
		parts.append("%s×%d" % [key, int(counts[key])])
	return "  ".join(PackedStringArray(parts))


func _format_time(seconds: float) -> String:
	var total := int(maxf(0.0, seconds))
	return "%02d:%02d" % [total / 60, total % 60]
