extends SceneTree

const Run = preload("res://domain/run/run_service.gd")
const DB = preload("res://content/content_db.gd")
const OUT := "N:/apps/GamejamWenzhou/build/initial_buttons_inventory_review"
var checks := 0
var failures := 0

func _initialize() -> void:
	_go.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1; printerr("FAIL ", label)
	else: print("PASS ", label)

func shot(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(OUT)
	root.get_texture().get_image().save_png(OUT.path_join(label+".png"))

func _find_buttons(node: Node, title: String) -> Array[Button]:
	var found: Array[Button] = []
	if node is Button and node.text == title: found.append(node)
	for child in node.get_children(): found.append_array(_find_buttons(child,title))
	return found

func _go() -> void:
	create_timer(50).timeout.connect(func(): quit(1))
	root.size = Vector2i(1920,1080)
	var app := root.get_node("App")
	change_scene_to_file("res://app/main.tscn")
	await scene_changed
	var menu: Node = await current_scene.wait_for_animated_menu()
	menu._start_pick_transition()
	await create_timer(1.65).timeout
	var pick = menu.get_node("InitialPick")
	var back: Button = _find_buttons(pick,"返回主菜单")[0]
	check(_find_buttons(pick,"查看卡组").is_empty(), "初选页已删除查看卡组")
	check(pick._confirm.get_theme_stylebox("normal") is StyleBoxTexture
		and back.get_theme_stylebox("normal") is StyleBoxTexture, "两个操作按钮使用生成纸面素材")
	check(pick._confirm.get_theme_font("font") == pick.ACTION_FONT
		and back.get_theme_font("font") == pick.ACTION_FONT, "按钮文字与游戏使用同一行楷字体")
	check(pick._ae_stage.get_node("矩形 1").self_modulate.a == 0.0, "原灰色按钮底图不再叠加")
	check(pick._confirm.disabled, "未选满三种人物时进入按钮保持门禁")
	await shot("01_initial_disabled")
	for id in pick._buttons.keys().slice(0,3): pick._toggle_card(true,id)
	check(not pick._confirm.disabled, "选满三种人物后进入按钮可用")
	await shot("02_initial_selected")
	pick._confirm.pressed.emit()
	await scene_changed
	var page = current_scene
	await create_timer(0.2).timeout
	check(page.scene_file_path.ends_with("run_map.tscn") and app.current_run != null,
		"新按钮沿用真实确认、收牌和选关流程")
	check(page._item_entries().is_empty(), "初始无道具时栏内完全为空")
	check(page._textures.items.resource_path.ends_with("items_empty.png"), "道具底图使用清空玉佩和钱袋的新图")
	await shot("03_inventory_empty")
	var run = app.current_run
	var shop_row: Dictionary = run.current_battle_row()
	shop_row["shop"] = true
	run.state.shop_active = true
	run.state.gold = 1000
	run.state.shop_offers = [{"kind":"item","defId":"ITEM_HEAL","name":"治疗药水","price":45,"sold":false}]
	check(run.buy_offer(0).ok, "购买真实治疗药水")
	page._refresh()
	var entries: Array = page._item_entries()
	check(entries.size() == 1 and entries[0].id == &"ITEM_HEAL" and entries[0].count == 3,
		"只有实际持有的药水出现，并合并为真实数量")
	await shot("04_inventory_purchased")
	# Move an existing potion from deck to hand without changing its ownership.
	var potion_uid := 0
	for uid in run.state.deck:
		if run.card(uid).kind == &"item": potion_uid = uid; break
	run.state.deck.erase(potion_uid)
	run.state.hand.append(potion_uid)
	check(page._item_entries()[0].count == 3, "药水抽入手牌后不会漏计或多计")
	run.state.hand.erase(potion_uid)
	run.state.spent_items[potion_uid] = run.card(potion_uid)
	check(page._item_entries()[0].count == 2, "已使用药水不继续占用道具栏数量")
	for uid in run.state.deck.duplicate():
		if run.card(uid).kind == &"item": run.state.deck.erase(uid)
	check(page._item_entries().is_empty(), "实际药水全部离开持有区后恢复空栏")
	# The standalone initial-pick route shares the same button assets and removal.
	change_scene_to_file("res://ui/screens/initial_pick/initial_pick.tscn")
	await scene_changed
	pick = current_scene
	check(_find_buttons(pick,"查看卡组").is_empty()
		and pick._confirm.get_theme_stylebox("normal") is StyleBoxTexture,
		"独立初选入口同步移除旧按钮并接入新样式")
	print("RESULT initial buttons and inventory: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
