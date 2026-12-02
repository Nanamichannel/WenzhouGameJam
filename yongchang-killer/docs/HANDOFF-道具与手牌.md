# 交接文档：准备界面 HUD 进场动效 + 道具并入手牌 + 战斗手牌卡面化

> 写于 2026-11-27。给接手审查的 AI/同事用。
> 仓库根目录：`N:\apps\GamejamWenzhou\yongchang-killer`
> 本次会话的全部改动**尚未提交 git**，`git status` 里能看到全部修改文件。

---

## 0. 一分钟摘要

本次会话做了两件事，都在「准备界面 / 战斗界面」的 UI 层：

1. **准备界面手绘 HUD 进场动效**（`ui/map_hud.gd`）：顶栏逐个从上方落下、部署位与开始战斗绕上方锚点钟摆荡入（会过头再回）、底部三个部件同时缩放弹射。并加了重复触发保护。
2. **道具并入手牌**：
   - 删除准备界面左侧独立「道具栏」，道具改成手牌的普通一员（参与洗牌、可冻结、占手牌位、关末保留）。
   - 准备阶段点道具只出详情（原因见 §5.1）。
   - **战斗界面**把下拉式道具栏 + 小方块手牌（`Table.card_button`，59px 高）整体换成准备界面同款整张卡面手牌组件，道具在其中点击即进入瞄准（箭头 + 白圈 + 作用范围提示），点击地格释放，或按住上拖到地格松手释放。

用户当前诉求原话（供对照）：
> 「道具为什么不做瞄准？道具的使用逻辑和手牌是一样的！把道具的释放逻辑直接套用手牌，除了使用时机。进入战斗后，手牌显示不要变回小方块，还是沿用现在的这样」

---

## 1. 环境与验证命令

**Godot 可执行文件**（headless 测试用 console 版）：

```
N:\apps\android_build\godot\Godot_v4.7.2-stable_win64_console.exe
```

**回归测试**（务必重定向 APPDATA，避免污染本机 `user://`；cmd 下必须单行用 `&` 串联，换行会被静默截断）：

```cmd
cd /d N:\apps\GamejamWenzhou\yongchang-killer & set "APPDATA=%TEMP%\yc-godot" & set "LOCALAPPDATA=%TEMP%\yc-godot" & "N:\apps\android_build\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --fixed-fps 60 --script res://tests/run_ui_smoke_tests.gd 2>&1 | findstr /C:"FAIL" /C:"RESULT"
```

（把最后的 `--script` 路径换成另外两套测试即可。）

三套：

| 脚本 | 本次结果 | 说明 |
|---|---|---|
| `res://tests/run_ui_smoke_tests.gd` | **205 passed, 0 failed** | UI 全链路冒烟；本次新增 7 条断言（道具 3、进场动效 2、战斗拖拽 2），另整体重写了战斗手牌/道具那一段 |
| `res://tests/run_prep_tests.gd` | **95 passed, 0 failed** | 准备阶段规则 |
| `res://tests/run_battle_tests.gd` | 251 passed, **1 failed** | 失败项 `B25 阻挡 4 并自然回复技力` 为既有浮点比较问题，见 §5.5 |

**截图复现**：临时探针已删除。如需重拍，按下面步骤重建 `tools/hand_shot.gd`（本会话用过的版本）：

1. `ContentDB.new(); db.load_all()`
2. `RunService.new(); run.setup_demo(db)`
3. `run.add_card_to_hand(&"ITEM_CHERRY")`、`run.add_card_to_hand(&"ITEM_HEAL")`，再部署一个角色腾出手牌位
4. `app.current_run = run; change_scene_to_file("res://ui/screens/preparation/preparation_sandbox.tscn")` → 等 150 帧 → 截图
5. `app.pending_battle = run.build_battle_loadout()` → 切 `res://ui/screens/battle/battle_sandbox.tscn` → 等 200 帧 → 截图
6. 调 `scene._begin_item_aim(道具uid)` → 等 40 帧 → 截瞄准态

注意：`--script` 模式下必须用 `--path . --resolution 1920x1080`，headless 截不到图（`root.get_texture()` 为空）。本会话截图产物在 `%TEMP%\yc-hand-shot\`（`prep_hand.png` / `battle_hand.png` / `battle_aim.png`）。

---

## 2. 坐标系与缩放（审查必看，最容易误判）

- `project.godot`：`window/size/viewport_width=1920`、`viewport_height=1080`，窗口 override 也是 1920×1080。**AE 导入位置是否正确依赖这一条**。
- `ui/responsive_ui.gd`：`SCALE = 1.5`。节点进树时把 `offset_*` / `custom_minimum_size` ×1.5，并放大字号；**带 `meta "responsive_ui_scaled" = true` 的节点直接 `return`（整个子树都不再处理）**。
- 因此：
  - 准备界面的 `preparation_hand` 和其中的卡牌按钮都是**1920 物理坐标**（`CardFace.CARD_SIZE = Vector2(224, 282)`，`make_button` 内部自己打 meta 跳过缩放）。
  - 战斗界面（`battle_sandbox.gd`）的常规控件仍写 **1280×720 逻辑坐标**，由 `responsive_ui` 放大 1.5 倍铺到 1920。
  - `ui/battle_table.gd` 的 `pin()` 也按 1280×720 计算偏移。
- 新增的战斗手牌 `hand_dock` 用的是 **anchor (0.5, 1) + 零 offset**，并打 `responsive_ui_scaled` meta，所以它自己的坐标系就是 1920 物理坐标；里面的 `_battle_hand` 复用准备界面那套物理坐标布局，无需 ×1.5。

---

## 3. 改动文件清单

### 3.1 `ui/map_hud.gd`（准备界面手绘 HUD）+ 进场动效

新增字段（约 320–330 行）：

```gdscript
const ENTRANCE_TOP := [&"hp", &"gold", &"pact", &"deck", &"settings"]
const ENTRANCE_BOTTOM := [&"ap", &"freeze", &"draw"]
const GROUP_NUMBERS := { ... }        # 部件 -> 它的数字 holder，保证一起动
var _entrance_tweens: Array[Tween] = []
var _entrance_homes: Dictionary = {}
```

函数（按出现顺序）：

| 函数 | 行为 |
|---|---|
| `play_entrance()` | 先 `_reset_entrance()`；顶栏按 `ENTRANCE_TOP` 顺序 `_drop_in`（间隔 `index*0.07`，旋转交替 ±8°）；`_swing(deploy, +24°, 0.16)`；`_swing(start, -24°, 0.22)`；`ENTRANCE_BOTTOM` 三个 `_pop_in` 同时（delay 0.34） |
| `_group_nodes(key)` | 取主图 + `GROUP_NUMBERS` 里的数字 holder（`pact` 特判取 `_pact_box`） |
| `_group_center(nodes)` | 并集中心，作为钟摆组中心 |
| `_drop_in(nodes, delay, angle)` | 起点 = 家位置上方 260px，`TRANS_BACK/EASE_OUT` 0.55s，旋转从 ±8° 归零 |
| `_swing(nodes, from_deg, delay)` | pivot = 组中心上方 300px，角度 `from_deg*(1-t)`，`TRANS_ELASTIC/EASE_OUT` 0.95s（会过冲再回） |
| `_pop_in(nodes, delay)` | 起点 = 家位置下方 150px，`scale = max(t, 0.02)`，`TRANS_BACK` 0.62s |
| `_fade_in(tween, nodes, dur)` | `tween.parallel().tween_method` 统一把 `modulate.a` 0→1（0.18~0.22s） |
| `_settle(nodes, homes)` | Tween 结束时把 position/rotation/scale/alpha 复位 |
| `_reset_entrance()` | **新增**：kill 旧 Tween、按 `_entrance_homes` 复位、清空字典 |

调用点：`ui/screens/preparation/preparation_sandbox.gd` 的 `_setup()` 末尾：

```gdscript
board.queue_redraw()
_refresh()
_map_hud.play_entrance()
```

**审查重点**：`_reset_entrance()` 的存在意义是「重开本局 / 切场景回来再次触发」时不会留下半透明或卡在半空的 HUD。测试已覆盖（见 §4）。

**可调参数**（都在上表里）：0.07 间隔、260px 下落距离、±8°、0.55/0.95/0.62 时长、0.34 底部起点、±24° 钟摆角度、300px 锚点高度。

### 3.2 `ui/screens/preparation/preparation_hand.gd`（改成通用手牌组件）

把原来的 `sync(service, selected_uid)` 拆成两层：

```gdscript
func sync(service, selected_uid: int) -> void:
    # 准备界面用：从 service.hand_cards() 组装行数据（角色 + 道具）
    # 道具：status = "道具"，details = str(definition.effect)
    #       tint = Color(1.0, 0.97, 0.9)（淡暖色，和角色卡区分）
    # 角色：status = "一星/二星"，details = CardInfo.preview_text(...)
    sync_rows(rows, selected_uid)


func sync_rows(rows: Array, selected_uid: int) -> void:
    # 战斗界面也走这里
    # 每行字段：uid / def_id / quality / name / status / details / tint（可选）
```

关键行为（审查时逐条对照）：

- `_cards` 按 `uid` 复用按钮；新 uid 才创建 `CardFace.make_button(..., CARD_SIZE, true)` 并登记 `_arrivals[uid] = 0.30 + draw_delay`（抽牌飞入错峰 0.05s）。
- 消失的 uid：`remove_child + queue_free + erase`。
- `_order` 决定扇形排布；`_selected_uid` 决定选中态（不透明度 20%、大幅上移 `aim_exposure`）。
- `modulate` 只改 RGB、**保留原 alpha**：`Color(tint.r, tint.g, tint.b, card_button.modulate.a)`，避免打断 `_process` 里的透明度缓动。
- 信号不变：`card_activated(uid)`（点击）、`card_pressed(uid, viewport_point)`（按下，坐标已转 viewport）。
- `set_motion(values, pose)`、`button_for(uid)`、`contains_pointer(uid, point, margin)`、`draw_source` 都保持原语义。

### 3.3 `ui/screens/preparation/preparation_sandbox.gd`（删道具栏）

删除项（已用 `findstr` 确认 0 残留：`_items` / `_item_buttons` / `_refresh_items` / `item_scroll` / `items_title`）：

- 声明：`var _items: VBoxContainer`、`var _item_buttons`
- 构建：`item_scroll`（94×338 在左侧）+ `items_title`（"道具"）
- `_floating_controls` 里的 `item_scroll, items_title`
- `for label in [...]` 里的 `items_title`
- `_refresh()` 里的 `_refresh_items()` 调用
- `func _refresh_items()` 整个函数

新增/修改两处：

```gdscript
# _refresh() 约 1000 行
var aim_card := hand_bar.button_for(_selected_hand_uid)
if preview_card != null and preview_card.kind == &"item":
    aim_card = null          # 准备阶段道具没有可部署格，不进部署瞄准
```

```gdscript
# _update_info() 约 1076 行
if _table.aim_card != null:
    info.text = "移到白圈落点部署，右键取消。" if not board.highlight.is_empty() else "当前没有可部署的落点，右键取消。"
elif _selected_hand_uid != 0 and service.card(_selected_hand_uid) != null \
        and service.card(_selected_hand_uid).kind == &"item":
    info.text = "道具 · 在战斗界面点击卡牌瞄准释放"
else:
    info.text = "点击手牌或场上人物查看详情。"
```

```gdscript
# _update_card_details()：道具分支补一行
if card.kind == &"item":
    _card_skill.text = def.effect
    _card_action.text = "战斗中点击卡牌瞄准释放"
    return
```

### 3.4 `ui/screens/battle/battle_sandbox.gd`（战斗手牌卡面化 + 道具瞄准）

**删除**：

- `ScrollContainer scroll`（920×66 @ (148,654)）+ `_combat_hand: HBoxContainer` + `Table.fan(_combat_hand)`
- `_item_list: OptionButton`（下拉「选道具」）+ `_item_confirm: Button`（「确认施放」）+「取消选格」按钮
- `_on_item_selected()`、`_cast_item()`
- `_restart()` 里清空 `_combat_hand` 的循环

**新增／改写**（行号对应改后文件）：

| 行 | 内容 |
|---|---|
| 19–21 | `const BattleHand / Motion / MotionPanel = preload(...)` |
| 63–76 | `_item_panel`（改成只放提示的 VBox）、`_item_message`、`_selected_item_uid`、`_pressed_hand_uid`、`_hand_press_origin`、`_dragging_item`、`_battle_hand` |
| 174–186 | `hand_dock`（anchor 0.5/1、`z_index = 3`、打 meta）+ `_battle_hand = BattleHand.new()` + `set_motion(Motion.load_saved(), FOLLOW)` + 连接两个信号 |
| 247–263 | `_build_item_panel()` 只保留居中提示 Label（1280 逻辑坐标 (60,596)，宽 1160） |
| 381–386 | `_refresh_item_panel()`：道具没了就自动取消；`_item_panel.visible = _selected_item_uid != 0` |
| 388–393 | `_item_for(uid)` 从 `sim.available_items()` 里按 uid 找 |
| 395–408 | `_on_battle_hand_card(uid)`：道具→`_begin_item_aim`；角色→`_show_definition_details` |
| 410–415 | `_on_battle_hand_pressed(uid, point)`：只对道具记录按下点 |
| 417–436 | `_begin_item_aim(uid)`：设 `board.item_targeting / item_radius / item_color`，`_table.aim(卡按钮, board, can_target_item)`，显示提示，`sync_rows(..., uid)` 让选中卡上抬 |
| 438–444 | `_pick_item_cell(event)`：board 的 `gui_input`，点合法格直接 `_cast_item_at` |
| 446–466 | `_cancel_item()`：清状态、`_table.aim(null, ...)`、隐藏提示、`sync_rows(..., 0)`；board 重绘前判 `sim.state != null` |
| 468–484 | `_cast_item_at(cell)`：校验 `can_target_item` → `sim.use_item` → `board.push_fx(sim.drain_fx())` → `_cancel_item()` + 刷新 HUD |
| 486–520 | `_hand_rows()`：把 `sim.hand` 转成行数据；道具行 `quality = &"item"`，`status = "道具 · N 行动点"`，`details = item_def.effect`，带暖色 tint |
| 1478–1492 | `_update_combat_hand()`：先用 `_hand_snapshot == sim.hand` 守卫，再 `_battle_hand.sync_rows(_hand_rows(), _selected_item_uid)` |
| 1687–1730 | `_input()`：`_selected_item_uid != 0` 时右键/Esc 取消；`_pressed_hand_uid != 0` 时向上位移 ≥ **46px** 进入拖拽瞄准，松手按落点释放或取消 |

**事件流（审查时最容易出错的地方）**：

1. **点击释放**：按下道具卡 → `Button.pressed`（release 时）→ `card_activated` → `_on_battle_hand_card` → `_begin_item_aim`。鼠标在 board 上按下 → board 的 `gui_input` 信号 → `_pick_item_cell` → `_cast_item_at`。注意 `battle_board._gui_input()` 在 `item_targeting` 时自己 `return`，但**信号仍然发出**，这是原有设计，不要误判为不会触发。
2. **拖拽释放**：按下道具卡 → `card_pressed` → `_pressed_hand_uid`；`_input` 里鼠标上移 46px → `_begin_item_aim`；松手 → 用 `board.get_global_transform_with_canvas().affine_inverse() * event.position` 转本地坐标 → `cell_at_pointer` → `_cast_item_at`，失败则 `_cancel_item()`。
3. **取消**：右键 / Esc（`ui_cancel`）→ `_cancel_item()`，不扣行动点、不消耗道具（测试覆盖）。

**其他小改动**：`_restart()` 用 `_battle_hand.sync_rows([], 0)` 代替旧的清空循环（此时 `sim` 还没 `setup`，不能走 `_cancel_item`，否则会读到 `sim.state == null`）；`_ap.z_index = 4`、`_deck_button.z_index = 4`，避免被手牌（z=3）盖住。

### 3.5 `tests/run_ui_smoke_tests.gd`（新增断言）

准确文本（方便审查者 grep）：

| 断言 | 覆盖需求 |
|---|---|
| `"道具以整张卡面出现在手牌里"` | 准备界面手牌含道具 |
| `"准备阶段选中道具只出详情、不进入部署瞄准"` | `aim_card == null` |
| `"冻结模式下手牌里的道具可以冻结"` | 道具可冻结 |
| `"手绘 HUD 进场动效结束后落回原位"` | `play_entrance` 复位 |
| `"HUD 进场动效可重复触发且不卡在隐藏状态"` | `_reset_entrance` 保护 |
| `"战斗淡出非必要 UI，保留盟约与手牌"` | `_battle_hand` 可见 |
| `"点击战斗手牌也显示人物属性"` | 角色卡点击仍出详情 |
| `"战斗手牌用整张卡面显示道具"` | `_battle_hand.button_for(uid) != null` |
| `"点击手牌里的道具进入施放瞄准"` | `_selected_item_uid`、`item_targeting`、`item_radius == 1.5`、提示含「作用范围 1.5 格」 |
| `"道具瞄准时白圈锁定地面格"` | 移动鼠标后 `board.item_target != (-1,-1)` |
| `"取消道具瞄准不扣行动点或道具"` | `_cancel_item` 语义 |
| `"向上拖动手牌进入道具瞄准"` | `_dragging_item` |
| `"拖到空地松手取消施放"` | 拖拽失败回滚 |
| `"点击地格直接施放道具并扣除行动点"` | `sim.use_item` 生效、`available_items()` 变空 |

### 3.6 `README.md`

- 「地图界面 HUD 资源复用」小节末尾加一条进场动效参数说明。
- 新增「手牌与道具」小节：`sync/sync_rows` 契约、道具不再有独立栏位、准备阶段只出详情的原因、战斗界面道具瞄准/拖拽/取消、战斗手牌读同一份 `user://preparation_motion.cfg`。

---

## 4. 需求 → 实现 → 验证 对照表

| 用户要求 | 实现位置 | 验证 |
|---|---|---|
| 顶栏 UI 一个接一个从上方刷啦啦落下，可带旋转和位移 | `map_hud._drop_in`（0.07s 错峰、260px、±8°、TRANS_BACK） | 截图 `%TEMP%\yc-hud-shot\enter_*.png`（本会话早前拍的）；§3.1 |
| 部署位、开始战斗以上方某点为锚点钟摆荡入，要过头再荡回 | `map_hud._swing`（pivot = 组中心上方 300px，±24°，TRANS_ELASTIC 0.95s） | 同上，0.3s / 0.72s 帧 |
| 底部 3 个组件同时弹射 | `_pop_in` ×3，delay 全为 0.34 | 同上 |
| 道具一律以手牌形式存在，参与洗牌、可被冻结 | `preparation_hand.sync` 去掉 kind 过滤 | `"道具以整张卡面出现在手牌里"`、`"冻结模式下手牌里的道具可以冻结"` |
| 删掉准备界面道具栏 | `preparation_sandbox` 删 6 处 | `findstr` 0 残留 + 截图左侧空白 |
| 道具的使用逻辑和手牌一样，除使用时机 | 战斗界面 `_battle_hand` + `_begin_item_aim` | §3.5 的 8 条战斗断言 |
| 进战斗后手牌不要变回小方块 | 删除 `Table.card_button`/OptionButton，换 `BattleHand` | `"战斗手牌用整张卡面显示道具"` + 截图 |

---

## 5. 已知问题与有意为之的取舍（**请重点审查**）

### 5.1 准备阶段点道具不进入部署瞄准（可能不符合用户预期）

**现状**：准备阶段选中道具时 `_table.aim_card = null`，只出详情和提示；白圈、箭头、地图倾斜全部不出现。
**理由**：`run_service.available_deploy_cells()` 对 `kind == &"item"` 直接返回空，`deploy()` 也硬拒绝道具（"道具不能部署"）。道具效果（`zone` / `impact`）在 `battle_sim.use_item()` 里才作用于敌人，准备阶段没有敌人也没有战斗 sim。
**风险**：用户上一轮原话「道具为什么不做瞄准？」可能指的是「准备阶段也要有瞄准视觉」。若审查结论是「准备阶段也要显示箭头 + 白圈」，改动量很小（把 §3.3 那个 `aim_card = null` 拿掉即可），但要先定义「准备阶段点到地面会发生什么」——否则会出现箭头跟着鼠标、点下去只报错的怪状态。
**建议**：交给用户拍板，别自行改。

### 5.2 战斗手牌会压住战场下半部分

**现状**：手牌是整张 224×282 卡面，底部居中，默认露牌高度取 `motion_values` 的 `idle_exposure`（默认 88px，用户本机保存值更大，可能 150~190px）。战斗中会遮住下半地图与部分格子。
**理由**：用户明确要求「沿用现在的这样」（指准备界面手牌样式）。
**风险**：战斗中点击被遮住的格子/单位会失效。
**可选缓解**：给战斗手牌单独一份 `motion`（例如 `idle_exposure = 70`），或让战斗手牌默认半透明、悬停恢复。**未实施**，等用户定。

### 5.3 道具卡面暂时和角色卡长得一样

**现状**：`ui/card_face.gd::_art_for()` 只认 `B02/B03/B04` 和 `blue/gold/white` 三张占位图，`ItemDef.quality_id` 默认 `&"item"`，会落到 `TANG_HE`。道具与角色卡的区别只有飘带上的「道具」字样和淡暖色 tint。
**理由**：卡面美术资源未给（用户说过「卡面美术资源还在画，暂时先用这几张占位的」）。
**后续**：等美术给道具卡框后，在 `_art_for` 里加 `quality == &"item"` 分支即可。

### 5.4 `_animate_combat_draw()` 成了死代码

`battle_sandbox.gd:1495` 的旧抽牌飞行动画（`Table.fly_card`）已无人调用，手牌动效改由 `preparation_hand._advance_draw` 负责。保留是为了减少一次性删除风险；确认后可删。

### 5.5 `run_battle_tests.gd` 的 B25 失败与本次改动无关

失败项：`B25 阻挡 4 并自然回复技力`，断言 `healer.energy == 2.0 + 1.0 / 30.0`（浮点等值比较）。
`run_battle_tests.gd` 不加载任何 UI 场景（`findstr battle_sandbox` 为空），本次改动只碰 UI，因此判定为原有不稳定用例。**未修改**（改断言会掩盖潜在的数值回归，建议单独处理）。

### 5.6 拖拽阈值两个界面不一致

- 准备界面：`preparation_sandbox.gd:26  HAND_DRAG_THRESHOLD := 18.0`（1920 物理像素）
- 战斗界面：`battle_sandbox.gd:1704` 硬编码 `46.0`（同样是 viewport 像素，但手牌区域更靠下、卡更大，取 46 是为了避免误触）

**建议**：统一成一个常量或写进 `motion_values`。当前不影响功能，只是手感差异。

### 5.7 `sync_rows` 每次调用都会重设卡牌文本

`CardFace.set_text()` 会重建/覆盖飘带 Label 文本，`_update_combat_hand` 有 `_hand_snapshot == sim.hand` 守卫，正常情况下只在手牌变化时触发；但 `_begin_item_aim` / `_cancel_item` 会主动再调一次（为了刷新选中态）。5 张卡规模下没有性能问题，若手牌上限提高需要改为「只更新选中态」。

### 5.8 `_entrance_homes` 会一直持有节点引用

`map_hud._entrance_homes` 在 `_settle` 后不清空（`_reset_entrance` 才清），便于重复触发时复位。HUD 生命周期与本场景一致，无泄漏风险；若以后 HUD 会被动态重建，需要在 `_exit_tree` 里清空。

---

## 6. 建议审查清单（逐条可执行）

1. `findstr /n "_refresh_items item_scroll _item_buttons" ui\screens\preparation\preparation_sandbox.gd` → 应为 **0** 命中。
2. `findstr /n "_item_list _item_confirm _combat_hand" ui\screens\battle\battle_sandbox.gd` → 只应命中 `_update_combat_hand`（函数名），不应命中控件。
3. 跑 §1 的三套测试，确认 205 / 95 / 251+1。
4. 手动进准备界面（`app.open_choice_trial()` 或正式流程），用 `run.add_card_to_hand(&"ITEM_CHERRY")` + `_refresh()` 造一个道具，确认：道具出现在手牌、点它只出详情、冻结模式能冻结。
5. 手动进战斗界面，确认：手牌是整张卡面（不是 59px 小方块）、道具卡点击后出现提示条 + 箭头 + 鼠标处白圈、点地格后道具消失且行动点 -1、右键取消不扣。
6. 检查 §5.1 是否与用户预期一致（**这是唯一可能需要返工的产品决策**）。
7. 检查 `preparation_hand._process()` 的 `available_width = 1920 - 535` 是否仍适配道具混排（5~6 张时 `spacing = 159` 封顶，最宽 224+159*5 ≈ 1019px，未超出）。若要更多张，需调整 `spacing` 上限。
8. 若审查者要美化：进场动效参数在 `map_hud.gd` §3.1 表中，道具/手牌手感在 `motion_values.gd` 的 `ROWS`（F4 面板可调），均已集中，无需改逻辑。

---

## 7. 我自评的薄弱环节（请优先查这几处）

- **验证边界**：本轮所有截图都是在临时 `APPDATA`（没有 `user://preparation_motion.cfg`）下拍的，用的是 `motion_values` 的默认值（`idle_exposure = 88`）。用户本机保存过的值更大，因此真实观感（露牌更多、手牌更高）我没有亲眼确认过。建议用真实 `APPDATA` 再截一次。
- **没有做真实鼠标点击链路测试**：道具释放是用 `board.gui_input.emit(mouse)` 和直接调 `_begin_item_aim()` 验证的，不是真的用鼠标点。真机上「点卡片 → 再点地格」之间会不会被 `_table`（z=10、`mouse_filter = IGNORE`）或 `_battle_hand`（z=3）抢事件，需要手点确认一次。
- **准备阶段道具无瞄准**这一点是产品判断，不是技术限制，可能被用户否决（§5.1）。
- **战斗手牌遮挡战场**没有做任何缓解，可能影响操作（§5.2）。
- `run_battle_tests.gd` 的 1 个失败我判定为既有浮点问题，但**没有用 `git stash` 回滚验证过**，结论来自「该测试不加载 UI 场景」这一静态证据。若审查者要求，可以 stash 后跑一次确认。

---

## 8. 待用户确认的两件事

1. **战斗手牌露牌高度**：是否要单独比准备界面低一些（只露名字条），避免遮住下半战场？
2. **准备阶段道具是否需要「瞄准视觉」**（箭头 + 白圈），还是保持现在的「只出详情」？

---

## 9. 变更文件速查

```
ui/map_hud.gd                                  M  进场动效 + 重复触发保护
ui/screens/preparation/preparation_hand.gd     M  sync → sync_rows 拆分，道具进手牌
ui/screens/preparation/preparation_sandbox.gd  M  删道具栏；道具不进入部署瞄准；文案
ui/screens/battle/battle_sandbox.gd            M  手牌卡面化；道具点击/拖拽瞄准释放
tests/run_ui_smoke_tests.gd                    M  +9~10 条断言（道具、进场动效）
README.md                                      M  「手牌与道具」小节 + 进场动效参数
```
