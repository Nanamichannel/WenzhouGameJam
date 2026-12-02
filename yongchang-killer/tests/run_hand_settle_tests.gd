extends SceneTree

const Hand = preload("res://ui/screens/preparation/preparation_hand.gd")
const Hud = preload("res://ui/map_hud.gd")

var failed := false

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func run() -> void:
	var hud := Hud.new()
	root.add_child(hud)
	hud.set_deployment_aiming(true)
	var start: TextureButton = hud.button(&"start")
	check(start.disabled and start.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and is_equal_approx(start.self_modulate.a, 0.5), "部署时开始按钮半透明且穿透")
	hud.set_deployment_aiming(false)
	check(not start.disabled and start.mouse_filter == Control.MOUSE_FILTER_STOP
		and is_equal_approx(start.self_modulate.a, 1.0), "取消部署后恢复按钮")
	var hand := Hand.new()
	root.add_child(hand)
	hand.sync_rows([{"uid": 1}, {"uid": 2}], 0)
	await create_timer(0.8).timeout
	var before: float = hand.button_for(1).position.y
	hand.play_battle_settle()
	await create_timer(0.18).timeout
	check(hand.button_for(1).position.y < before - 10.0, "收牌先向上提")
	check(hand._visual_focus() == 0, "收牌期间悬停不打断")
	await create_timer(0.65).timeout
	check(hand.button_for(1).position.y > before + 30.0
		and is_equal_approx(hand._battle_exposure, hand._values[&"aim_others_exposure"]),
		"两张手牌下沉至部署时邻牌高度")
	var values:Dictionary=hand._values.duplicate(true)
	hand.set_motion(values,0)
	check(is_equal_approx(hand._battle_exposure,values[&"aim_others_exposure"]),"更新F4参数不会把收起的手牌弹回准备高度")
	hand.play_battle_settle(false)
	check(is_equal_approx(hand._battle_exposure,values[&"aim_others_exposure"]),"场景交接后保持战斗收起高度")
	hand.queue_free()
	hud.queue_free()
	quit(1 if failed else 0)
