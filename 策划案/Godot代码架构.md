# Godot 代码架构（v3）

> 适用工程：`yongchang-killer`，Godot 4.7，Mobile，2D，GDScript。
> 玩法依据：`策划案/完整游戏策划案.md`（2026-11-24 第六轮）。
> 数据依据：工作簿 → `content/generated/design.json`；行为定义 → `content/abilities/*.json`。
> 本文只描述代码架构，不新增玩法规则。与策划案冲突时以策划案为准。
> **当前状态：核心方案已落地。** 正式 12 节点、B01–B32、关卡候选组、六道具、八事件和三位 Boss 已进入可玩工程；本文中的理想命令总线部分仍按现有 `RunService` / `AbilityEngine` / `BattleSim` 的轻量实现执行。

---

## 0. 本版结论

v2 的分层方向是对的（UI / 流程 / 本局 / 战斗 / 出怪 / 数据），但有三个结构性缺口，项目一旦开始写码就会失控：

1. **32 张人物卡、8 个盟约、8 个事件、6 种道具、3 个 Boss 的行为没有归宿。** v2 只能把它们硬塞进 `RosterSystem` / `EnemyUnit` / `event_system.gd`，最终必然变成 `if card_id == "B01": ...` 的长分支。
2. **状态变更没有单一入口。** v2 说“UI 只发命令”，但命令不存在统一执行器，战斗又允许“直接写 `BoardUnit.hp`”，同一份状态会有两套写路径。
3. **战斗与本局互相伸手。** v2 让战斗直接读写 `RunState`，导致战斗无法脱离整局单测，也无法做确定性回放。

本版用三个决定解决：

| 决定 | 做法 |
| --- | --- |
| 能力有归宿 | **触发器 + 条件 + 选择器 + 动作** 的组合式能力系统；新机制才加“原语”，普通卡只写数据 |
| 改状态只有一个入口 | **命令 → 校验 → 变更 → 事件 → 效果队列**；任何模块不得直接改别人的状态 |
| 战斗可独立运行 | 战斗只吃 `BattleLoadout`，只吐 `BattleReport`；由 `CarryOver` 写回本局 |

一句话概括数据流：

```text
玩家输入/系统定时
    → Command (意图)
    → CommandBus 校验
    → 唯一状态聚合体变更
    → 事件 + 效果队列（确定性顺序）
    → Snapshot (只读)
    → View 渲染 / 表现
```

### 0.1 已落地的复杂模块

| 模块 | 职责 |
| --- | --- |
| `domain/run/battle_card_settlement.gd` | 校验并应用战斗复制、召集落点、死亡回手、阵亡售价和战后复制入手 |
| `domain/battle/retinue.gd` | B05 开战复制、印章召集和跨关卡牌操作记录 |
| `domain/battle/watchtowers.gd` | B02 小塔、圆区、延伸射程和引爆 |
| `domain/battle/soul_towers.gd` | B01 原塔暂离、塔魔生命期、自爆与原位复位 |
| `domain/run/deck_choices.gd` | B01/B09/杜槐开战与事件共用的不可取消牌组选择 |
| `domain/spawn/spawn_director.gd` | 按固定时间轴发请求；候选组选择在 `RunService` |

新增卡牌优先复用触发＋动作和上述生命周期模块。只有“对象要暂时离开正常区域，之后必须恢复”或“关系建立/解除需要动态容量”这类机制才新增独立模块。

---

## 1. 硬约束

| 约束 | 对架构的直接影响 |
| --- | --- |
| 一局 12 节点单线 | `RunPlan` + 游标，不建路线图 |
| 8 普通 + 3 事件 + 1 Boss | 12 槽固定；Boss 必须是第 12 槽；战斗序号 1–9 由槽位推导 |
| 事件不重复、不相邻 | 开局枚举合法槽位组合，用 `run` 随机流选一组，不写重试循环 |
| 商店不占节点 | 第 3/5/7 场准备阶段的 `ShopSession`，不是 `NodePlan` |
| 固定 30 次逻辑更新/秒 | 逻辑、出怪、冷却、持续效果全部走固定 tick；渲染帧率不影响逻辑 |
| 出怪数据可自由调整 | 工作簿 `出怪时间轴` → JSON；`SpawnCatalog` 启动校验；`SpawnDirector` 只认 `SpawnEvent` |
| 定义只读 | `CardDef` / `EnemyDef` / `AbilityDef` 运行时不修改；受伤、层数、冷却写入实例 |
| 一张卡只有一个位置 | `CardInstance.zone ∈ {DECK, HAND, FIELD}`，任何时刻恰好一个 |
| 战斗结果只锁一次 | `BattleResult` 生成后幂等；结算流程以它为唯一依据 |
| 战斗内不能手动部署 | 部署/合成/买卖/冻结只在准备阶段；战斗中只有道具与自动技能 |
| 确定性 | 所有随机走命名流；所有遍历走有序集合；同一输入必得同一结果 |

---

## 2. 架构原则

1. **单一可变状态（Single Source of Truth）**
   每个域只有一个聚合根：本局是 `RunState`，单场是 `BattleState`。其他对象只读或只发命令。

2. **定义 / 实例分离**
   `*Def` 是只读内容（从 JSON 构建，全局共享）；`CardInstance` / `Unit` / `StatusInstance` 是运行态。运行态只通过 ID 引用定义，不复制定义字段。

3. **组合优于继承**
   卡牌不是 32 个类，而是 32 组“触发 + 条件 + 动作”的配置。只有真正的新机制（如塔魔、承伤转移、王诤减速）才实现为原语。

4. **命令-事件、单向数据流**
   命令表达意图，事件表达事实。UI 不能改状态；战斗不能改本局；出怪不能创建敌人节点。

5. **确定性优先**
   固定 tick、命名随机流、有序容器、显式排序键、效果队列深度优先。禁止 `randi()`、禁止依赖 `Dictionary` 遍历顺序。

6. **边界比文件数量重要**
   宁可 5 个职责清晰的模块，也不要 15 个互相调用的 `xxx_system.gd`。服务是**无状态函数集**，状态只在聚合体里。

7. **失败要响**
   内容错误在启动时一次性汇总并拒绝进游戏；运行时不变量在 debug 下 assert，release 下写日志并继续可恢复的部分。不静默跳过。

8. **先可测，再好看**
   领域层不 import `Node`、不碰 `SceneTree`、不读文件；全部可在 `--headless` 下单测。

---

## 3. 分层与依赖

```mermaid
flowchart TD
    UI[ui/ 屏幕与控件] -->|命令| APP[app/ GameFlow]
    APP --> RUN[domain/run]
    APP --> BATTLE[domain/battle]
    RUN -->|Loadout| BATTLE
    BATTLE -->|Report| RUN
    RUN --> SPAWN[domain/spawn]
    BATTLE --> SPAWN
    APP --> CONTENT[content/ 定义加载与校验]
    RUN --> KERNEL[kernel/ 命令·事件·效果·随机·时钟]
    BATTLE --> KERNEL
    RUN --> STATS[domain/stats]
    BATTLE --> STATS
    RUN --> SETTLE[domain/settlement]
    UI -->|只读| SNAP[Snapshot]
    RUN --> SNAP
    BATTLE --> SNAP
    APP --> SAVE[infrastructure/save]
```

依赖规则（违反即为架构错误）：

1. `ui/` 只能：发命令、读快照、播表现。禁止 import `domain/run` 以外的内部对象，禁止写状态。
2. `domain/battle` 不知道 `RunState`，只接收 `BattleLoadout`；结束后只产出 `BattleReport`。
3. `domain/spawn` 只认 `SpawnEvent` / `SpawnRequest`；不创建节点、不算伤害、不读 UI。
4. `content/` 只提供只读定义与校验；不包含规则逻辑。
5. `kernel/` 不依赖任何业务概念；`domain/*` 可以依赖 kernel，反过来不行。
6. `infrastructure/` 提供存档、平台能力；domain 通过接口注入，不直接调用 `FileAccess`（存档编码除外）。M10 的局末指标由 `RunService` 封口到 `state.metrics`，结算页再交给 `infrastructure/run_report.gd` 落盘。
7. 任何跨域通信走命令或事件，不直接持有对方聚合体。

---

## 4. 目录

```text
res://
├── project.godot
├── app/
│   ├── app_root.gd              # 唯一的 Autoload：组装服务、启动主流程、持有 GameFlow
│   ├── game_flow.gd             # 屏幕级状态机：MENU / INITIAL / MAP / PREP / EVENT / BATTLE / REWARD / OVER
│   ├── battle_session.gd        # 单场生命周期：准备门禁 → 运行 → 结果 → 结算入口
│   └── screen_router.gd         # 屏幕切换，只认 ScreenId
├── kernel/
│   ├── command.gd               # 命令基类：id/type/payload/root_id
│   ├── command_bus.gd           # 唯一执行入口：校验 → 应用 → 排空效果
│   ├── event_queue.gd           # 事件 FIFO + 深度优先排空 + 重入保护
│   ├── effect_engine.gd         # 触发器分发、排序、快照名单、挂起/恢复
│   ├── effect_frame.gd          # 一个正在执行的（可能挂起的）效果
│   ├── choice_bus.gd            # 挂起效果 ↔ 玩家选择
│   ├── clock.gd                 # 30Hz 累积器，纯逻辑
│   ├── rng_streams.gd           # run / shop / battle / drop 四条流
│   ├── ids.gd                   # uid / token / 效果实例号
│   ├── ordered_list.gd          # 需要稳定顺序的容器
│   └── log.gd                   # 结构化日志；debug 可开关
├── content/
│   ├── content_db.gd            # 合并 design.json + abilities/*.json，构建定义
│   ├── content_validator.gd     # 启动期校验，汇总错误/警告
│   ├── defs/
│   │   ├── card_def.gd
│   │   ├── item_def.gd          # 道具也走 CardInstance；提供卡形字段
│   │   ├── ability_def.gd       # 触发器/条件/选择器/动作的结构
│   │   ├── enemy_def.gd
│   │   ├── boss_def.gd
│   │   ├── item_def.gd
│   │   ├── event_def.gd
│   │   ├── pact_def.gd
│   │   ├── status_def.gd
│   │   └── skill_def.gd
│   ├── abilities/               # 手写行为定义（唯一行为入口）
│   │   ├── cards.json
│   │   ├── enemies.json
│   │   ├── bosses.json
│   │   ├── items.json
│   │   ├── events.json
│   │   ├── pacts.json
│   │   └── statuses.json
│   ├── schema/                  # JSON Schema，编辑器/CI 校验
│   ├── demo/
│   │   ├── manifest.json        # Demo 内容范围：卡/敌人/盟约/节点
│   │   ├── spawns.json          # Demo 出怪表
│   │   └── scenarios/
│   │       └── sandbox_01.json  # M1 战斗沙盒场景
│   ├── tuning/
│   │   ├── demo_baseline.json   # Demo 基线（占位数值）
│   │   └── override.example.json
│   └── generated/
│       └── design.json          # 由 tools/export_design.py 生成，不手改
├── domain/
│   ├── stats/
│   │   ├── stat_block.gd        # 由基础值 + 修正实时计算
│   │   ├── modifier.gd          # 带来源、带生命周期的修正
│   │   └── stat_paths.gd        # 属性名常量与合法值校验
│   ├── effects/
│   │   ├── ability_engine.gd    # 触发器分发、作用域、动作注册、日志
│   │   ├── selector.gd          # 目标选择器
│   │   ├── condition.gd         # 条件
│   │   ├── context.gd           # 效果执行上下文（run/battle 双栈）
│   │   └── primitives/          # 只有新机制才新增文件
│   │       ├── pact_stack.gd
│   │       ├── card_flow.gd     # 抽/洗/剔除/复制/进区
│   │       ├── damage.gd
│   │       ├── heal.gd
│   │       ├── status.gd
│   │       ├── summon.gd
│   │       ├── destroy_tower.gd # B01 塔魔
│   │       ├── damage_record.gd # B03 承伤记录/转移
│   │       └── speed_decay.gd   # B07 逐秒减速
│   ├── run/
│   │   ├── run_state.gd         # 聚合根
│   │   ├── run_plan.gd          # 12 节点生成与游标
│   │   ├── run_service.gd       # 本局生命周期与命令处理
│   │   ├── card_instance.gd
│   │   ├── ops/
│   │   │   ├── deck_ops.gd      # 抽牌/补牌/过牌/洗牌
│   │   │   ├── hand_ops.gd      # 冻结/容量/占位
│   │   │   ├── board_ops.gd     # 部署/撤离/容量/朝向
│   │   │   ├── fusion_ops.gd    # 合成/追加合成
│   │   │   ├── economy_ops.gd   # 金币/价格/出售
│   │   │   ├── shop_ops.gd      # 现货/刷新/购买
│   │   │   ├── pact_ops.gd      # 层数/临时层/成员
│   │   │   ├── event_ops.gd     # 事件选项与结算
│   │   │   └── reward_ops.gd    # 战后三选一
│   │   └── snapshot.gd
│   ├── battle/
│   │   ├── battle_state.gd      # 聚合根
│   │   ├── battle_sim.gd        # tick 编排
│   │   ├── battle_loadout.gd    # 进入战斗的只读输入
│   │   ├── battle_report.gd     # 离开战斗的只读输出
│   │   ├── battle_unit.gd       # 友方/敌方/召唤统一单位
│   │   ├── status_instance.gd   # 单场状态实例（减速/眩晕等）
│   │   ├── blocker.gd           # 阻挡关系
│   │   ├── targeting.gd         # 索敌与嘲讽
│   │   ├── geometry.gd          # 格子/坐标/四格/八格/圆/前后
│   │   ├── damage_pipeline.gd
│   │   ├── status_runtime.gd
│   │   ├── skill_runtime.gd     # 技力/充能/强化普攻/持续技能
│   │   ├── item_runtime.gd      # 道具与地面区域
│   │   ├── boss_runtime.gd      # 阶段与技能
│   │   ├── route.gd             # 折线路径
│   │   └── snapshot.gd
│   ├── spawn/
│   │   ├── spawn_event.gd
│   │   ├── spawn_request.gd
│   │   ├── spawn_catalog.gd
│   │   ├── spawn_director.gd
│   │   └── spawn_runtime.gd
│   └── settlement/
│       ├── settlement_service.gd
│       └── carryover.gd
├── infrastructure/
│   ├── save_codec.gd            # 聚合体 → 字典 → 文件
│   ├── save_service.gd          # 检查点与自动存档
│   ├── run_report.gd            # 局末指标 → user://runs/*.json
│   └── content_loader.gd        # JSON 读取（唯一允许读文件的地方）
├── ui/
│   ├── screens/                 # 每个屏幕 = 场景 + presenter 脚本
│   │   ├── main_menu/
│   │   ├── initial_pick/
│   │   ├── run_map/
│   │   ├── preparation/
│   │   ├── shop_panel/
│   │   ├── event/
│   │   ├── battle/
│   │   ├── reward/
│   │   ├── summary/             # Demo：本局结算 + 写 run_report
│   │   └── game_over/
│   ├── widgets/                 # card_view / unit_view / tooltip / counter
│   ├── interpolation.gd         # 渲染帧插值
│   └── theme/
└── tests/
    ├── run_tests.gd             # headless 入口：godot --headless --script
    ├── kernel/
    ├── content/
    ├── run/
    ├── battle/
    ├── spawn/
    └── golden/                  # 命令序列 + 期望状态哈希
```

命名：文件 `snake_case`，类 `PascalCase`，稳定 ID 用 `StringName`。**出怪保持独立目录与独立入口**，不能塞回战斗或 UI。

---

## 5. 运行时内核

### 5.1 启动与组装

只有一个 Autoload：`AppRoot`。它按固定顺序创建并注入：

```text
ContentLoader → ContentDB → ContentValidator
    → RNGStreams → CommandBus → EffectEngine → ChoiceBus
    → SaveService → RunService → GameFlow → ScreenRouter
```

`Boot.tscn` 是主场景，`AppRoot` 挂在其根节点或作为 Autoload。除 `AppRoot` 外不使用 Autoload；其余对象显式注入，便于测试时替换。

### 5.2 命令总线

所有状态变更都经过 `CommandBus.execute(cmd)`：

```text
execute(cmd):
  if resolving:                  # 效果回调里不许开新根命令
      return Result.fail("REENTRANT_COMMAND")
  handler = handlers[cmd.type]
  check = handler.validate(state, cmd)
  if not check.ok: return check
  handler.apply(state, cmd)      # 纯变更，不发 UI 信号
  events.emit(CommandApplied(cmd))
  effect_engine.drain()
  state.revision += 1
  snapshots.publish()
  return Result.ok()
```

规则：

- `validate` 与 `apply` 分开；校验失败时状态零改动。
- 需要玩家选择的效果在 `apply` 中途**挂起**，命令返回 `Result.suspended(choice_id)`；UI 弹出选择，`ResolveChoice` 命令恢复。
- 一个根命令内的所有效果排空后才发布快照，UI 永远看不到“半边状态”。

### 5.3 事件与效果队列

两种东西要分开：

- **事件**：已经发生的事实（`CardEnteredHand`、`EnemyDied`、`PactStacksChanged`），用于 UI 差分与监听。
- **效果**：规则对事件的响应（`OnEnemyDied → 杀人书 +2`），由 `EffectEngine` 执行。

`EffectEngine` 的核心约束：

```text
1. 触发名单在时机开始时快照：先场上（按部署序号），后手牌（按手牌顺序）。
   中途新生成/抽到的卡不插入本次名单，只处理它自己的获得。
2. 深度优先：一张卡的效果处理完，才处理下一张卡同一时机。
3. 同一张卡的多个目标：先算好加成值，再统一施加。
4. 挂起：需要选择时保存 pc 与局部变量，返回队列；选择后从 pc 继续。
5. 重入保护：效果内禁止 execute 新根命令；需要连锁时追加事件，不递归调用。
6. 死循环保护：单根命令效果上限（如 10,000 步），超出报错并中止本局。
```

排序键（稳定、可复现）：

```text
(trigger_time, phase_seq, zone_rank[FIELD=0, HAND=1], order_index, effect_seq)
```

`order_index`：场上 = 部署序号；手牌 = 当前从左到右序号。两者在卡离开/进入时更新，不做压缩重排（保留空洞，序号只增不减），避免“洗牌后顺序变了”导致的不确定。

### 5.4 选择协议

很多效果需要玩家输入：B01 开战剔除选名称、A1 获得时选剔除目标、事件 C 重选、事件 B/E 选候选、H 选实例。

统一为：

```gdscript
class ChoiceRequest:
    var id: int
    var kind: StringName      # "select_cards" / "select_option" / "select_cell" / "select_name"
    var prompt: String
    var candidates: Array     # 只含展示所需字段；不含内部对象
    var constraints: Dictionary
    var source: SourceRef     # 哪个效果发起的
```

流程：

```text
效果需要选择
  → ChoiceBus.request(req) → 挂起 EffectFrame
  → GameFlow 进入 AWAITING_CHOICE，冻结一切计时（战斗计时、出怪、补牌）
  → UI 渲染候选
  → ResolveChoice(choice_id, selection)
  → 校验选择合法 → 恢复 EffectFrame → 继续排空
```

这直接满足策划案“选完之前敌人入场计时不开始”“取消选择不扣资源”等要求，且不需要为每个选择写特例状态。

当前 Demo 的牌组选择由 `RunService` 通过 `DeckChoices` 管理，`choice_overlay` 只提交请求编号和候选值。牌组列表在每个请求开放时重新计算，提交时再次查验。入手触发暂停本次未完成的抽牌，随后继续补牌并执行一次准备开始。开战前触发放在构建 `BattleLoadout` 之前，`battle_start` 仍由战斗处理。战斗中的选择和任意效果队列挂起留待后续接入。

### 5.5 时钟

`Clock` 只做一件事：

```text
STEP = 1.0 / 30.0
accumulator += delta * speed
while accumulator >= STEP:
    accumulator -= STEP
    simulation.step(STEP)
```

- 暂停时不累积；倍速只缩放 `delta`，不改变 `STEP`。
- 逻辑内所有时间用 `float` 秒，累计误差由 `tick_index` 校正：`now = tick_index * STEP`。
- 持续效果、周期伤害、技能到期都注册到 `Timeline`：`due_at = now + duration`；每 tick 取出 `due_at <= now` 的任务，按 `(due_at, seq)` 排序执行。

### 5.6 随机流

四条独立流，各自保存 `seed + state`：

| 流 | 用途 |
| --- | --- |
| `run` | 节点槽位、事件抽取、初始选卡、奖励候选、Boss 选择 |
| `shop` | 商品生成、刷新 |
| `battle` | 战斗内概率、目标并列、Boss 技能随机 |
| `drop` | 预留 |

禁止使用全局 `randi()` / `randf()`。任何“距离相同随机一个”都走 `battle` 流，并记录取用点，保证回放一致。

### 5.7 ID 与来源

```gdscript
class SourceRef:
    var kind: StringName     # "card" / "pact" / "item" / "status" / "zone" / "boss" / "event" / "rule"
    var id: StringName       # 定义 ID 或实例 uid
    var instance: int         # 0 = 定义级
```

用途：

- 修正（modifier）撤销：按 `source` 一次性移除。
- 伤害归属：击杀记给哪个实例（B2 改写、道具击杀、召唤物击杀）。
- 日志与调试：每条状态变更都能回答“谁改的”。

### 5.8 快照与版本

聚合体每次变更 `revision += 1`。快照不是深拷贝整个状态，而是**只读视图对象**：

```gdscript
class RunSnapshot:
    var revision: int
    var gold: int
    var base_hp: int
    var hand: Array[CardView]
    var board: Array[UnitView]
    var pacts: Dictionary
    var node: NodeView
    var pending_choice: ChoiceView
```

UI 比较 `revision` 决定是否重建；同一 `revision` 的快照可安全共享。战斗快照额外带 `fx_events`（本 tick 的命中/治疗/死亡/弹出数字），供表现层播放，不参与规则。

### 5.9 错误策略

| 场景 | 行为 |
| --- | --- |
| 内容校验失败 | 启动中止，显示汇总报告，不进主菜单 |
| 命令校验失败 | 返回错误码，状态不变，UI 提示；不 assert |
| 不变量破坏（debug） | `assert` + 状态转储 |
| 不变量破坏（release） | 写日志，尝试继续；记录到 `user://error.log` |
| 效果超步数 | 中止当前命令，回滚到命令前快照（debug），release 中止本局 |

---

## 6. 内容层

### 6.1 数据归属

**不把行为塞进 xlsx，也不把数值硬编码进 GDScript。**

| 内容 | 唯一入口 | 运行时产物 |
| --- | --- | --- |
| 生命/攻击/攻速/阻挡/品质/职业/盟约归属 | 工作簿 `人物数值` | `design.json.cards` |
| 价格、补牌、行动点、品质权重、奖励 | 工作簿 `经济与概率`、`关卡总表` | `design.json.economy/progression` |
| 敌人基础数值、Boss 基础数值、地图、路线 | 工作簿对应表 | `design.json.enemies/bosses/map` |
| 出怪时间轴 | 工作簿 `出怪时间轴` | `design.json.spawns` |
| **卡牌/敌人/道具/事件/盟约/状态的行为** | `content/abilities/*.json` | `AbilityDef` 等定义 |
| 技能倍率、持续时间、触发阈值、状态时长 | `content/abilities/*.json` | 同上 |
| 图标、特效、音效、场景映射 | `ui/theme`、`*.tres` | 表现资源 |

跨表引用的数字在 abilities JSON 里用**引用**而不是复制：

```json
{ "kind": "add_pact_stacks", "pact": "A01",
  "amount": { "per_quality": { "white": 2, "blue": 3, "gold": 5 } } }
```

数值表里已经有的（价格、补牌目标等）不要在 abilities 里再写一遍；abilities 只写行为参数。

### 6.2 定义对象

```gdscript
class CardDef:
    var id: StringName            # B01..B32
    var name: String
    var quality: StringName       # white/blue/gold
    var job: StringName           # SS/ZS/RD/CK/FZ
    var hp: Array[float]          # [一星, 二星]
    var atk: Array[float]
    var interval: float
    var block: int
    var pacts: Array[StringName]
    var deploy_cost: int
    var merge_cost: int
    var merge_required: int       # 默认 3；B24 为 2
    var prices: Dictionary
    var abilities: Array[AbilityDef]
```

`AbilityDef` 是唯一的行为载体：

```gdscript
class AbilityDef:
    var id: StringName
    var trigger: StringName        # enter_hand / deploy / sell / destroyed / battle_start / ...
    var scope: StringName          # field / hand_or_field / any_zone / skill_active ...
    var conditions: Array          # 条件表
    var actions: Array             # 动作表
    var priority: int
```

文件外层统一带版本号，按 ID 与 `design.json` 合并；同名 ID 缺一边即校验失败：

```json
{
  "schemaVersion": 1,
  "cards": {
    "B18": { "abilities": [ /* ... */ ] }
  }
}
```

### 6.3 能力模型

**触发器**（时机）：

| trigger | 策划案对应 | 默认资格 |
| --- | --- | --- |
| `enter_hand` | 获得 | 卡实际进入手牌 |
| `deploy` | 部署时 | 刚完成部署 |
| `withdraw` | 撤离 | 主动撤离 |
| `sell` | 出售 | 手牌售出 |
| `destroyed` | 场上被摧毁 | 场上死亡 |
| `battle_start` | 开战时特性 | `scope` 决定手牌/场上 |
| `post_battle` | 战后特性 | 通常手牌；史际/王诤需站场 |
| `round_start` | 准备开始 | 手牌或场上 |
| `kill` | 击杀 | 归属本人 |
| `enemy_death` | 见证敌人死亡 | 手牌或场上 |
| `skill_activate` | 技能开启 | 站场 |
| `attack_landed` | 攻击命中 | 站场 |
| `damage_taken` | 受到伤害 | 站场 |
| `block_established` | 建立阻挡 | 站场 |
| `zone_enter` | 进入道具区域 | 单位在区域内 |
| `periodic` | 每秒/每跳 | 由 status/skill 携带 |

**条件**：`zone_is`、`owner_is`、`phase_is`、`pact_at_least`、`hp_below_pct`、`has_legal_target`、`quality_is`、`star_is`、`charge_at_least`、`flag_is`、`target_is_ranged`、`target_has_tag`、`custom:<primitive>`。

**选择器**：`self`、`owner`、`front_adjacent`、`back_adjacent`、`allies_in_radius`、`enemies_in_radius`、`allies_in_grid(4|8)`、`enemies_in_grid(4|8)`、`lowest_hp_ally`、`highest_max_hp_enemy`、`highest_atk_enemy`、`nearest_enemy_to_base`、`deck_cards(match)`、`hand_cards(match)`、`random_from(list)`。

**动作**：`add_pact_stacks`、`grant_modifier`、`deal_damage`、`heal`、`apply_status`、`create_cards`、`move_card`、`purge_cards`、`draw_cards`、`gain_gold`、`gain_free_reroll`、`increase_next_draw`、`designate_next_draw`、`summon_unit`、`consume_action_points`、`set_price_override`、`grant_free_deploy`、`request_choice`、`custom:<primitive>`。

**值表达式**：动作参数可以是常量，也可以是从运行态读出的表达式。表达式覆盖 B06/B08/B21/B22/B23 这类“读层数/读次数”的卡，避免为它们各写原语：

| 表达式 | 含义 |
| --- | --- |
| `{"pact_stacks": "A08"}` | 当前有效层数 |
| `{"floor_div": [expr, 2]}` | 向下取整除法（B06 每 2 层） |
| `{"stat": "atk", "of": "$self"}` | 读取当前攻击等属性 |
| `{"stat": "max_hp", "of": "$target"}` | 读取目标属性 |
| `{"skill_uses": "$self"}` | 本场技能已发动次数（B08 的 x） |
| `{"quality_of": "$target"}` | 品质 → `white/blue/gold` |
| `{"count": "$purged"}` | 列表长度 |
| `{"add": [a, b]}` / `{"mul": [a, b]}` | 四则组合 |

组合规则：

- 90% 的卡只用上表组合即可表达。
- 新机制才新增原语；原语是**唯一**写 GDScript 行为的地方，且必须有单测。
- 原语注册在 `EffectEngine.primitives`，内容里用 `custom:<name>` 引用；未注册即校验失败。

### 6.4 示例

**B18 奋武·王沛（准备开始给攻击盟约 +10 层 / 部署抽一张）**

> 按 A05，B18 准备开始的“攻击＋10”是攻击小盟约 +10 层（全队攻击 +10%），不是本人固定加攻。

```json
{
  "id": "B18",
  "abilities": [
    {
      "id": "B18.round_atk",
      "trigger": "round_start",
      "scope": "hand_or_field",
      "actions": [
        { "kind": "add_pact_stacks", "pact": "A05", "amount": 10,
          "source": "self" }
      ]
    },
    {
      "id": "B18.deploy_draw",
      "trigger": "deploy",
      "actions": [ { "kind": "draw_cards", "count": 1 } ]
    }
  ]
}
```

**B01 杜槐（开战剔除）**

```json
{
  "id": "B01",
  "abilities": [
    {
      "id": "B01.scavenge",
      "trigger": "battle_start",
      "scope": "hand_or_field",
      "actions": [
        { "kind": "request_choice", "choice": "select_name",
          "pool": { "selector": "deck_cards", "match": { "type": "card" } },
          "as": "$name" },
        { "kind": "purge_cards",
          "selector": "deck_cards",
          "match": { "name": "$name" },
          "as": "$purged" },
        { "kind": "add_pact_stacks", "pact": "A01",
          "per": "$purged",
          "amount": { "per_quality": { "white": 2, "blue": 3, "gold": 5 },
                      "merged_multiplier": 3 },
          "source": "self" }
      ]
    }
  ]
}
```

**道具 治疗药水**

```json
{
  "id": "ITEM_HEAL",
  "use": "battle_only",
  "actions": [
    { "kind": "custom", "name": "create_field_zone",
      "radius": 1.5, "duration": 7.0,
      "tick_from": 1.0, "tick_every": 1.0,
      "effect": { "kind": "heal", "amount": 10, "target": "allies_in_zone" } }
  ]
}
```

### 6.5 校验

`ContentValidator` 在启动时一次性汇总：

1. `schemaVersion` 与代码一致；JSON Schema 通过。
2. 所有 `id` 唯一；跨表引用（pact、card、item、event、route、enemy）都存在。
3. 出怪：`battle ∈ 1..9`；`time ≥ 0`；`count > 0`；`interval ≥ 0`；`enemyId` 合法；`BOSS` 只出现在第 9 场且至少一条；`routeId ∈ map.routes`；第 2–9 场无出怪为警告。
4. 卡牌：星级数值为正；品质合法；盟约 ID 存在；`merge_required > 0`。
5. 能力：`trigger` 已注册；`selector`/`condition`/`action` 已注册；`custom` 原语存在；`scope` 合法。
6. 品质权重每档合计 100。
7. 地图：13×11 内坐标；路线点在可通行格；红门/大本营各至少一个。
8. 事件：8 个；选项的代价/收益字段完整。
9. 道具：6 个；半径/时长非负。
10. Boss：3 个；权重 ≥ 0 且总和 > 0。

错误阻止进游戏并写 `validation_report.txt`；警告只写日志。**当前基线：第 2–9 场未填出怪，属于预期警告。**

### 6.6 新增内容的动作

| 要加 | 改哪里 | 改核心代码？ |
| --- | --- | --- |
| 一张普通卡 | `cards.json` 加一个条目 | 否 |
| 一张需要新机制的卡 | `cards.json` + 一个原语类 + 单测 | 是（仅新机制） |
| 一个敌人 | 工作簿 `敌人数值` + `enemies.json` 行为 | 否 |
| 一个 Boss | `bosses.json` + （必要时）阶段原语 | 视机制 |
| 一个道具 | 工作簿 `道具` + `items.json` | 否 |
| 一个事件 | 工作簿 `事件` + `events.json` | 否 |
| 一个盟约 | `pacts.json` + 数值表 | 否 |
| 一种状态 | `statuses.json` | 否 |
| 一次出怪 | 工作簿 `出怪时间轴` | 否 |
| 一场战斗的数值 | 工作簿 `关卡总表` | 否 |

---

## 7. 属性与修正

### 7.1 `StatBlock`

字段固定，不允许“字典里塞任意 key”：

```gdscript
class StatBlock:
    var max_hp: float
    var atk: float
    var atk_interval: float
    var block: int
    var move_speed: float
    var attack_speed_pct: float      # 攻速，进入间隔换算
    var energy_recovery_pct: float   # 回转，独立
    var damage_bonus_pct: float      # 伤害提升
    var damage_taken_pct: float      # 易伤
    var damage_reduction_pct: float  # 减伤
    var crit_chance: float           # B23 用
    var crit_multiplier: float
```

### 7.2 公式（与策划案 9.1 一致）

```text
最终攻击 = max(0, 基础攻击 + 固定加值) × max(0, 1 + 攻击百分比合计)
人物伤害 = 最终攻击 × 技能倍率 × max(0, 1 + 伤害提升合计)
受伤     = 人物伤害 × max(0, 1 + 易伤合计) × (1 − 减伤合计)
攻击间隔 = 基础间隔 ÷ (1 + 攻速合计)        # ≤ 0 时暂停攻击
移动速度 = max(0, (基础 + 固定) × (1 + 移速合计))
回转回复 = 1 × (1 + 回转合计) 点/秒
```

同类型百分比相加，不同类型相乘。中间不取整，最终扣血/治疗四舍五入为整数。

### 7.3 修正记录

```gdscript
class Modifier:
    var stat: StringName
    var op: StringName        # FLAT / PCT_ADD / PCT_MULT / OVERRIDE
    var value: float
    var source: SourceRef
    var expires_at: float     # -1 = 永久（本场/本局由所有者决定）
    var condition: Callable   # 可选动态条件
```

规则：

- **基础值永不被修改**。`StatBlock` 每次读取时由 `base + sum(modifiers)` 计算；缓存按 `revision` 失效。
- 撤销按 `source` 精确移除；不按数值反算。
- 临时的最大生命变化保留已扣血/百分比，见策划案 9.3：增加上限保留已扣血；减少上限按当前百分比折算。
- 攻速变化保留攻击准备完成比例：存 `attack_progress ∈ [0,1)`，间隔改变后按比例换算剩余时间，不白送一次攻击。

### 7.4 取整

只允许一个入口：

```gdscript
static func finalize(value: float) -> int:
    return int(round(value))     # 四舍五入，负数先归零
```

禁止在中间步骤取整。B23 的暴击、反伤、盟约叠加都在最终一步取整。

---

## 8. 本局域

### 8.1 `RunState`

| 子状态 | 内容 |
| --- | --- |
| `plan` | 12 个 `NodePlan`、游标、当前节点 |
| `cards` | `uid → CardInstance`（唯一实例表） |
| `zones` | `deck: Array[uid]`（有序）、`hand: Array[uid]`（有序）、`field: Dictionary[cell, uid]` |
| `board` | `uid → BoardUnit`（位置、朝向、血量、部署序号、占用容量） |
| `pacts` | 永久层、临时层（按来源）、已开启标记 |
| `economy` | 金币、免费刷新、付费刷新计数、商店累计消费、印章、剔除数、下次补牌增量 |
| `shop` | 当前会话、9 个现货、已售、报价版本、首次入店 |
| `rewards` | 本轮候选、已领取轮次 |
| `event` | 当前事件、已选项、重选次数 |
| `meta` | 种子、品质权重档、Boss 选择、H 指定、冻结额度、道具使用记录、汤和恢复记录 |
| `revision` | 快照版本 |

**所有 `uid` 只出现在一个区域**。`Roster` 不是独立状态：实例表在 `cards`，区域是索引。这样天然满足“一张卡一个位置”。

### 8.2 不变量

debug 下每次命令后检查：

1. `cards` 的每个 uid 恰好出现在 `deck/hand/field` 之一。
2. `hand` 数量 ≤ 容量（汤和道具占位为 0）。
3. `field` 的每个 uid 有对应 `board`；`board` 里每个 uid 在 `field`。
4. 部署容量消耗 = Σ 卡占用（白蓝 1、金 2、召唤 0、塔魔继承被替换者）。
5. 冻结数 ≤ 下一场基础补牌目标。
6. `plan` 恰好 12 槽；Boss 在第 12 槽；事件槽不相邻。
7. `shop` 现货 ≤ 9；人物名/道具名各自不重复。
8. `pacts` 层数 ≥ 0；临时层按来源可完整撤销。

### 8.3 卡牌实例

```gdscript
class CardInstance:
    var uid: int
    var def_id: StringName
    var kind: StringName      # character / item；道具与人物共用区域、冻结、洗牌、出售
    var star: int = 1
    var upgrades: int = 0          # 追加合成次数
    var zone: StringName
    var hp: int                    # 持久生命，撤离/跨关保留
    var flags: Dictionary          # see below
    var price_override: int = -1
    var base_scale: float = 1.0
```

`flags`：

| flag | 含义 | 来源 |
| --- | --- | --- |
| `cannot_merge` | 不能作合成材料 | 王沛复制品 |
| `is_summon_copy` | 召唤复制品，可售不可合 | A1 保护、B10 复制 |
| `no_skill` | 无技能召集单位 | 王沛召集 |
| `no_deploy_slot` | 不占部署位 | 王沛召集、小塔 |
| `taunt_level` | 嘲讽等级 | 召集单位 |
| `free_deploy` | 本准备阶段一次优惠部署 | 合成产物 |

复制规则集中在一个函数：

```gdscript
func clone_card(src: CardInstance, overrides: Dictionary) -> CardInstance
```

必须明确：保留名称/品质/星级/`upgrades`/固定售价/`cannot_merge`；不保留当前生命以外的伤势之外的临时状态、冻结、技力、部署优惠、战斗状态。新增复制来源时只改这一处。

### 8.4 牌组、手牌、补牌

- **抽牌是随机的**（策划案 6.4），不是队首；`deck` 保持顺序只是为了日志与回放稳定。
- H 指定：`meta.designated_uid`；下一次实际从牌组抽取时优先取它，消耗指定，只占原本一次抽牌名额。
- `draw_to(target)`：

```text
goal = min(基础补牌 + 下次补牌增量, 容量)
下次补牌增量 = 0
while 占位数 < goal and deck 非空:
    if designated 有效: uid = designated; 消耗指定
    else:               uid = rng.run.pick(deck)
    if 占位数 >= 容量:               # 满手：这一抽已消耗指定，但卡回牌组
        move(uid, DECK); continue
    move(uid, HAND)
    emit CardEnteredHand(uid)
    处理该事件的获得效果（可能挂起）
    抽到的新增量只写入下一次，不改本次 goal
```

- 指定不增加抽牌名额；只改变“这一次抽哪张”。
- 指定目标已被剔除/移出牌组 → 指定失效，不改成同名另一张。

- 满手：后入卡直接回牌组，不触发获得。
- 汤和在场：道具不占位、不占冻结额度、无需冻结自动保留。
- 关末洗牌：未冻结的普通手牌回牌组；冻结留下；汤和在场道具全留。

### 8.5 部署、撤离、合成

- 部署：准备阶段；手牌；合法地形；容量；行动点（白蓝 2 / 金 3 / 优惠 0 或 1）。
- 撤离：0 点；保留当前生命；下次部署从初始技力开始；满手直接回牌组。
- 合成：材料必须在手牌或场上；牌组不能作材料；B24 首次 2 张，其余 3 张；最高二星；追加合成默认关闭。
- 产物：满血、技力 0、回手、触发获得、一次优惠部署；满手进牌组不触发。
- 场上容量：`deploy_slots` 来自 `progression`；金卡占 2；召唤 0；塔魔继承。

### 8.6 经济与商店

价格是纯函数，集中实现并单测：

```text
卖出价 = round(
    交易基准
    × max(0.1, 0.5 × 当前生命 / 当前最大生命)
    × (1 + 0.05 × 商店层数)       # 仅商店盟约成员
)
```

- 交易基准：一星白 10 / 蓝 30 / 金 80；二星 = 一星 ×3（B24 为 ×2）；`price_override` 优先。
- 道具售价 = 购买价 × 50%，四舍五入，无盟约加成。
- 商店：6 人物 + 3 道具；首次入店免费生成；刷新重新生成 9 格；免费次数优先；付费 5×n；计数跨商店。
- 购买人物：支付金币 → 3 张同名进牌组（不触发获得）；道具：1 份进手牌，满则牌组。

### 8.7 盟约

- 有效层数 = 永久层 + Σ 临时层（按来源）。
- 全队修正与成员额外修正分开计算；成员表来自 `A09`，不从名字推断。
- 人物发动加层时，由 `pact_ops.add()` 自动判断该人物是否为 A03 成员并附加成员额外值；内容配置不写这个开关，避免每张卡各写一遍。
- A03 的全局推进只在准备开始执行一次；不视为人物发动，不享成员额外值。
- B2 的临时层按自己的来源记录，结束只撤销自己的部分。

### 8.8 事件

`EventDef` 是数据：

```json
{
  "id": "EV_C",
  "options": [
    { "id": "cross", "cost": [], "actions": [{ "kind": "purge_cards", "selector": "shown" }] },
    { "id": "reroll", "repeatable": true,
      "cost": [{ "kind": "base_hp", "amount": 1 }],
      "actions": [{ "kind": "request_choice", "choice": "select_deck_card_instance" }] },
    { "id": "leave", "actions": [] }
  ]
}
```

- 事件的生命/金币代价直接作用于 `RunState`，不走商店消费。
- 事件剔除计入献祭剔除数，但不触发“场上被摧毁/出售/合成”。
- `repeatable` 只在 C 上使用；其余执行一次后进入下一节点。
- 选项在确认前展示全部代价与结果；取消不扣资源。
- **事件节点不推进战斗序号、不发行动点、不触发准备开始/每回合/战后、不更新品质权重**；这些管线只在战斗节点运行。

### 8.9 节点与流程

**生成**：枚举 `1..11` 中所有“3 个互不相邻”的组合（共 84 种），用 `run` 流选一组；再随机分配 3 个不重复事件；剩余 8 槽按顺序填战斗 1–8；第 12 槽为 Boss（战斗 9）。无重试循环、无失败分支。`design.json.nodeLayout` 只是工作簿里的示例，运行时不照抄，按本规则重新生成。

**屏幕状态机**：

```text
MENU → INITIAL_PICK → MAP
MAP → PREP（战斗节点）→ BATTLE → SETTLE → REWARD → WASH → MAP
MAP → EVENT（事件节点）→ MAP
MAP → RUN_COMPLETE（Boss 结束）
BATTLE(失败) → GAME_OVER
```

**准备开始顺序**（不可交换）：

1. 行动点重置（8/10）。
2. 计算本次补牌目标 = 基础 + 增量；增量清零。
3. 逐张抽牌并即时结算获得（可能挂起选择）。
4. 汤和读取金币 → 商店 +1 层（每次商店回合一次）。
5. A03 全局推进。
6. 每回合人物效果（B17/B18 等）。
7. 进入可操作准备；第 3/5/7 场开放商店。

**战后顺序**：人物战后效果 → 金币 → 品质权重 → 奖励候选 → 领奖 → 关末洗牌。

### 8.10 出局与回写

`SettlementService` 负责：

1. 读取 `BattleReport`。
2. 写回存活单位生命（卡 `hp`、位置、朝向、星级、永久状态）。
3. 晋升存活召唤物为跨关单位（策划案：王沛召集存活者保留血量和位置）。
4. 清理临时修正、技力、充能、持续技能。
5. 计算金币（无伤奖励、商店盟约）；**大本营不自动回血**。
6. 按本场胜利更新品质权重（第二场的两轮共用同一档）。
7. 生成奖励、等待领取；轮次取 `progression.postBattlePicks`（第 2 场 2 轮，其余普通场 1 轮，Boss 0 轮）。
8. 关末洗牌。
9. 推进节点。

---

## 9. 战斗域

### 9.1 单场生命周期

```text
CREATED
  → PREBATTLE    # 开战特性（B01/B05/B27）；可能需要选择
  → RUNNING      # 出怪计时开始
  → FINISHED     # 结果锁定
  → DISPOSED
```

`PREBATTLE` 是关键：**选完之前 `SpawnDirector` 不 start**。B05 复制两张进牌组、B27 +3 回转也在这一步完成。

### 9.2 输入输出

```gdscript
class AllyInit:                          # 值对象，不引用 RunState 的对象
    var uid: int
    var def_id: StringName
    var star: int
    var upgrades: int
    var hp: int
    var flags: Dictionary
    var cell: Vector2i
    var facing: StringName

class BattleLoadout:
    var battle_index: int
    var allies: Array[AllyInit]          # 场上单位快照（含当前生命）
    var board: Dictionary                # cell → uid, 朝向
    var pacts: Dictionary                # 有效层数
    var action_points: int
    var items: Array[ItemInstance]
    var boss_id: StringName
    var spawns: Array[SpawnEvent]
    var seed: int
```

```gdscript
class BattleReport:
    var result: StringName               # WIN / LOSE
    var survivors: Dictionary            # uid → {hp, cell, facing}
    var summoned_survivors: Array
    var base_hp: int
    var damage_taken_by_ally: Dictionary
    var gold_earned: int
    var kill_events: Array
    var fx_timeline: Array               # 可选，用于结算展示
```

战斗中不读写 `RunState`。这场战斗可以脱离整局运行并单测。

### 9.3 每 tick 顺序

| 序 | 步骤 | 说明 |
| ---: | --- | --- |
| 1 | 命令 | 道具使用、暂停等已接受的命令 |
| 2 | 出怪 | `SpawnDirector.advance(STEP)`；发 `SpawnRequest` |
| 3 | 创建敌人 | `EnemyFactory` 按请求创建，登记 token |
| 4 | 移动 | 沿路线推进；阻挡检测；漏怪扣血 |
| 5 | 回复 | 自然技力、充能、持续效果计时 |
| 6 | 周期效果 | `due_at <= now` 的伤害/治疗，按 `(due_at, seq)` |
| 7 | 到期 | 状态/技能到期，撤销修正 |
| 8 | 索敌 | 按嘲讽与默认规则选目标 |
| 9 | 攻击/技能 | 普攻、强化普攻、技能开启 |
| 10 | 伤害结算 | 伤害管线、死亡、反伤、转移 |
| 11 | 死亡清理 | 移除、通知出怪器、召唤物清理 |
| 12 | 胜负 | 基地归零优先失败；清场且全部入场则胜利 |
| 13 | 快照/表现 | 发布 `BattleSnapshot` 与 `fx_events` |

新敌人创建在移动之前，保证同一 tick 能被阻挡/索敌看到。若需要“生成后下一 tick 才行动”，给 `Unit` 加 `spawn_grace_ticks`，**不要改出怪顺序**。

### 9.4 单位与阻挡

统一 `Unit`：

```gdscript
class Unit:
    var uid: int
    var kind: StringName          # CARD / SUMMON / ENEMY / BOSS_SUMMON
    var def_id: StringName
    var card_uid: int             # CARD 时关联
    var cell: Vector2i
    var pos: Vector2
    var facing: StringName        # up/right/down/left
    var hp: int                   # 当前生命；上限读 stats.max_hp
    var stats: StatBlock
    var statuses: Array[StatusInstance]
    var block_capacity: int
    var blocked_by: int           # 敌人：阻挡自己的友方 uid
    var blocks: Array[int]        # 友方：正在阻挡的敌人
    var energy: float
    var attack_progress: float
    var skill: SkillRuntime
```

阻挡规则：

- 敌人遇到第一个仍有容量的友方 → 建立 `BlockerLink`，停止移动。
- 被阻挡的敌人只攻击阻挡者；阻挡者死亡/撤离 → 解除，敌人继续。
- 阻挡容量实时变化（D2 每次建立 +1，敌人离开 -1），不做永久堆积。

### 9.5 索敌与几何

`geometry.gd` 提供纯函数：

```text
cell_to_world / world_to_cell
neighbors4 / neighbors8（不含自身）
circle(center, radius)
front_cell(unit) / back_cell(unit)
facing_from_base(unit, base_cells)
```

索敌：

```text
1. 若被阻挡 → 目标 = 阻挡者（唯一）。
2. 否则按攻击类型：
   近战且未被阻挡 → 不攻击。
   远程 → 范围内候选。
3. 候选先按攻击范围过滤，再按嘲讽等级：+1 > 0 > -1。
4. 同级：敌方 → 距大本营最近；并列 → 攻击最高；再并列 → battle 流随机。
   我方 → 默认同上；技能明确写出优先目标时，先按技能选择，再套用并列规则。
5. 同一次动作内只随机一次，不反复改选。
```

远程/近战由普通攻击能力判定，不由技能决定。

### 9.6 伤害管线

```text
DamageRequest {
  source: SourceRef,
  target_uid: int,
  amount: float,             # 已乘技能倍率
  kind: ATTACK|SKILL|PERIODIC|REFLECT|ITEM|TRUE,
  can_reflect: bool,
  can_lifesteal: bool,
  tags: Array[StringName]
}
```

结算顺序：

1. 读取目标当前 `StatBlock`（易伤、减伤、时停）。
2. `applied = amount × (1 + vuln) × (1 - reduction)`；时停 → 0。
3. 扣血；记录 `damage_taken_by_ally`（用于无伤奖励）。
4. 触发 `damage_taken`（受击回复、C1 反伤、B23 反伤）。
5. 反伤以 `applied` 为基数，生成 `kind=REFLECT, can_reflect=false` 的新请求；**反伤不再反伤**。
6. 死亡检查：只结算一次；A1 保护优先替换普通死亡。
7. 击杀归属：记录 `killer: SourceRef`；B2 有效时可改写；道具击杀归道具，但仍触发王德的“见证死亡”。

### 9.7 状态

`StatusInstance`：

```gdscript
var id: StringName       # burn/poison/slow/stun/bind/taunt/timestop/...
var source: SourceRef
var stacks: int
var expires_at: float
var snapshot: Dictionary  # 施放时的攻击、伤害提升等
```

`statuses.json` 定义每种状态的：

- 叠加规则（刷新时长 / 叠层 / 独立实例 / 取最高）
- 修正（移速、攻速、攻击、易伤、减伤）
- 周期效果（每 0.5 秒、每秒；首次触发时点）
- 限制（阻止移动/攻击/技能/受伤）

关键规则落到配置：

- 灼烧：保存施加时攻击与伤害提升；每 0.5 秒跳伤；刷新并更新快照。
- 时停：受伤 0、仍可被选为目标、占阻挡、刷新为 10 秒不叠层。
- 嘲讽：等级 +1/0/-1；同名不叠加；同时有 +1 与 -1 抵消为 0。

### 9.8 技力与技能

```gdscript
class SkillRuntime:
    var def: SkillDef
    var mode: StringName        # natural / attack / hit
    var energy: float
    var required: float
    var charge_max: int
    var charges: int
    var active_until: float
    var active: bool
    var pending_enhance: bool   # 强化普攻待发
    var staged_energy: float    # B22 两段
```

规则：

- 自然回复：`1 × (1 + 回转)` 点/秒；技能持续期间不回。
- 攻击/受击回复：每次有效动作原始剩余减 `(1 + 回转)`；显示“还需几次”时四舍五入。
- 强化普攻：技力满只代表准备好；有目标的下一次实际普攻才发动，发动后清空。
- 充能：最多 2 份；一次消耗一份；溢出继续填下一份。
- 两段（B22）：普通 30 / 蓄力 60；无目标继续积攒到 60；有目标按当前档发动，保留余量。
- 技能开启产生的加层/修正，在“开启”时机处理；伤害使用开启后的数值。

### 9.9 道具与地面区域

```text
UseItem → 消耗 1 份 + 行动点（汤和在场为 0）
        → 选择中心点（ChoiceRequest: select_cell）
        → 创建 FieldZone 或即时结算
```

`FieldZone`：

```gdscript
var center: Vector2
var radius: float
var expires_at: float
var effect_def: Dictionary
var affected: Dictionary     # uid → 本 tick 是否在区域内
```

每 tick：

1. 计算区域内单位集合（含边界）。
2. 新进入者施加区域修正；离开者撤销该来源的修正；区域到期全部撤销。
3. 周期效果按 `tick_from/tick_every` 执行；同名区域重叠对同一单位只算一份（取最早仍有效者）。

时停是即时命中名单，不跟随移动，也不在区域结束时补算。

### 9.10 敌人与 Boss

- `EnemyDef`：生命/攻击/移速/间隔/射程/阻挡/标签/技能。
- 5 类敌人行为：
  - 战士：近战，命中吸血 +10（待定字段按配置）。
  - 射手：远程，持续伤害 + 八格范围伤害。
  - 刺客：高速，周期性闪现。
  - 肉盾：高血，周期性眩晕。
  - 辅助：鼓舞/削弱/召唤（召唤物 10 血、嘲讽、不动不攻）。
- `BossRuntime`：通用阶段机（血量阈值、无敌窗口、阶段后修正、定时召唤），三个 Boss 只写配置；半血锁血、召唤计数、每存活敌人加成用原语或配置参数表达。
- Boss 也是普通 `Unit` 的一种，死亡后不自动结束战斗；仍需清场。

### 9.11 出怪（独立模块）

边界不变：

```gdscript
class SpawnDirector:
    signal spawn_requested(request: SpawnRequest)
    signal all_spawned()
    signal cleared()

    func setup(events: Array[SpawnEvent], enemy_cap: int = 0) -> void
    func start() -> void
    func advance(delta: float) -> void
    func notify_enemy_finished(token: int) -> void
    func is_all_spawned() -> bool
    func is_cleared() -> bool
    func preview() -> Array[Dictionary]
```

算法（保持 v2，已验证可测）：

```text
event: { data: SpawnEvent, spawned: int, next_at: float }
director: { events(按 time, 行号排序), index, running[], now, active_tokens, active_count }

advance(dt):
  if not running: return
  now += dt
  while index < n and events[index].time <= now:
      running.append(RunEvent(events[index])); index += 1
  for r in running: pump(r)
  if index >= n and all(r.spawned >= r.data.count): emit all_spawned once

pump(r):
  while r.spawned < r.data.count:
      if cap > 0 and active_count >= cap: break
      if now < r.next_at: break
      req = make_request(r)
      r.spawned += 1
      r.next_at = now + r.data.interval
      active_count += 1
      active_tokens[req.token] = r
      emit spawn_requested(req)
```

关键行为：

- `interval = 0`：同一 tick 连发 `count` 个。
- 同一时间多行：按 `时间` 升序、同时间按表内行号升序。
- `notify_enemy_finished` 幂等；重复通知不减计数、不重复发 `cleared`。
- 没有出怪数据的关卡：`BattleSession` 拒绝开战，不能空场判胜；调试开关可显式允许。

### 9.12 胜负

- 失败：大本营生命 ≤ 0，优先于胜利。
- 胜利：`is_all_spawned()` 且场上无存活敌人且无待处理死亡/召唤。
- Boss 死亡不结束；漏怪已消失，不要求全歼。
- 同 tick 归零与清场：失败优先，写在 `BattleResult`，不依赖节点顺序。

### 9.13 快照与表现

`BattleSnapshot` 每 tick 发布一次：

```text
units[{uid, def_id, pos, hp, max_hp, statuses[], attacking, facing}]
zones[]
projectiles[]（如后续需要）
base_hp
spawn_progress
fx_events[]      # 本 tick 的命中/治疗/死亡/数字
```

视图只做两件事：按 uid 维护节点；用 `prev_pos → pos` 做渲染帧插值。表现帧率与 30Hz 解耦。

---

## 10. 界面层

### 10.1 屏幕

| 屏幕 | 职责 | 关键命令 |
| --- | --- | --- |
| `main_menu` | 开始/继续/设置 | `StartRun` |
| `initial_pick` | 六选三 | `ChooseInitial` |
| `run_map` | 12 节点、预览、进入 | `AdvanceNode` |
| `preparation` | 手牌、场上、敌人预览、开战 | `DeployCard` / `WithdrawCard` / `MergeCards` / `FreezeCard` / `StartBattle` |
| `shop_panel` | 9 格现货、买卖、刷新 | `BuyOffer` / `SellCard` / `RefreshShop` |
| `event` | 事件文本与选项 | `ChooseEventOption` |
| `battle` | 战场、道具、暂停、倍速 | `UseItem` |
| `reward` | 三选一（可跳过） | `ClaimReward` |
| `game_over` | 胜负与返回 | `ReturnToMenu` |
| 通用 `choice_overlay` | 任意 `ChoiceRequest` | `ResolveChoice` |

### 10.2 Presenter 规则

- 每个屏幕一个场景 + 一个 presenter 脚本；presenter 只持有 `RunSnapshot` / `BattleSnapshot` 与 `CommandBus`。
- 不在 UI 里计算价格、抽牌、伤害、盟约层数；需要展示的派生值由快照提供。
- UI 不做状态缓存；重建以 `revision` 为准。
- 动画只是对快照差异的表现，不改变逻辑时间。

### 10.3 选择与输入

`ChoiceBus` → `choice_overlay` 渲染；确认后发 `ResolveChoice`。选择期间：
- 战斗不计时、不出怪；
- 准备阶段其他操作禁用；
- 取消 = 不提交，不扣资源（除非规则明确已支付，如事件 C 的重选费）。

---

## 11. 存档

只存**稳定检查点**：节点预览、准备阶段、商店关闭后、事件完成后、奖励待领取。战斗中不存。

```json
{
  "formatVersion": 1,
  "contentVersion": "schemaVersion=2+abilities=1",
  "seed": 123456,
  "run": { "...": "RunState 的可序列化子集" },
  "rng": { "run": [seed, state], "shop": [...], "battle": [...] }
}
```

规则：

- 序列化只写 uid 与 def_id，不写运行时对象。
- 恢复时先建定义，再建实例，再按区域索引恢复。
- `formatVersion` 不匹配拒绝读取；`contentVersion` 不匹配提示“数据已更新”，允许开新局。
- 自动存档在每次进入稳定检查点时触发；手动存档同一入口。

---

## 12. 测试

领域层全部可 headless。建议自带一个 ~80 行的断言运行器（`tests/run_tests.gd`），不引第三方框架。

| 层 | 必测 |
| --- | --- |
| kernel | 命令校验失败零改动；效果深度优先；挂起/恢复；重入保护；超步数保护 |
| stats | 公式四则；来源撤销；上限增加保留已扣血；攻速改变保留进度 |
| content | schema；跨表引用；出怪校验；权重合计；重复 ID |
| run | 12 节点枚举无相邻；六选三保底；补牌目标/容量/增量；H 指定；洗牌；合成；价格公式 |
| spawn | v2 的 8 条用例全部保留（0 秒、间隔、同时、排序、上限、幂等、all_spawned/cleared、空场拒绝） |
| battle | 阻挡/穿行；远程索敌；嘲讽分级；伤害管线；反伤不递归；死亡一次；时停；漏怪；胜负优先级 |
| effects | 每张卡至少 1 条场景测试；B01/B03/B07/B22/B23/B27 各 3 条边界 |
| determine | 同一 seed + 同一命令序列 → 状态哈希一致；倍速/暂停不改变结果 |
| golden | `tests/golden/*.json`：命令序列 + 期望哈希，CI 回归 |

强制项：

- `tests/battle` 不启动场景、不加载贴图。
- 所有随机测试固定 seed。
- 新增原语必须附测试；没有测试的原语不允许合并。

---

## 13. 扩展手册

| 想改 | 去哪 | 是否需要动核心 |
| --- | --- | --- |
| 调数值 | 工作簿 → 导出 | 否 |
| 改出怪 | 工作簿 `出怪时间轴` → 导出 | 否 |
| 加一张普通卡 | `cards.json` | 否 |
| 加一张机制卡 | `cards.json` + 原语 + 测试 | 是（仅新机制） |
| 加敌人 | 工作簿 + `enemies.json` | 否 |
| 加 Boss | `bosses.json`（+ 阶段原语） | 视情况 |
| 加道具 | 工作簿 + `items.json` | 否 |
| 加事件 | 工作簿 + `events.json` | 否 |
| 加盟约 | `pacts.json` + 数值 | 否 |
| 加状态 | `statuses.json` | 否 |
| 加屏幕 | `ui/screens/` + `GameFlow` 一个分支 | 是（流程） |
| 改价格/奖励规则 | `ops/*` 纯函数 + 测试 | 是（规则） |

**判断标准**：如果新增内容需要改 `battle_sim.gd` 或 `run_service.gd` 的主流程，说明抽象漏了；先补扩展点，再写内容。

---

## 14. 里程碑

> 详细到“可验收模块”的执行顺序、Demo 范围与验收脚本见 `策划案/Demo制作顺序.md`；本节只保留总体阶段。

按“先闭环、后铺量”排。每个里程碑结束都必须可运行、可测试。

| 里程碑 | 内容 | 完成标准 |
| --- | --- | --- |
| M0 数据与内核 | 内容加载/校验、命令总线、效果队列、随机流、出怪 | headless 测试通过；能打印 9 场出怪预览；空场拒绝开战 |
| M1 战斗闭环 | 1 条路线、2 类敌人、1 张卡、伤害/阻挡/胜负/快照 | 不启 UI 也能打赢/打输一场；确定性回放一致 |
| M2 本局闭环 | 12 节点、初始选卡、补牌、部署、结算、奖励、洗牌 | 用占位战斗打完一局；存档/读档一致 |
| M3 能力系统 | 触发器/动作/原语、32 卡、8 盟约、商店、6 道具、8 事件 | 每张卡有场景测试；改 JSON 即改行为 |
| M4 表现与打磨 | 9 个屏幕、插值、特效、音效、存档 UI、平衡 | 真机可玩一局；无阻塞性 bug |

**取舍建议**：32 张卡对 jam 体量偏大。M3 先做 10–12 张覆盖各触发器类型的卡（B01、B05、B17、B18、B19、B20、B24、B25、B29、B30、B31、B32），验证扩展性，再批量补剩余卡。不要在 M1 之前写 UI。

**垂直切片（推荐首周目标）**：1 场战斗 + 3 张卡 + 1 个盟约 + 1 个道具 + 完整“准备 → 战斗 → 结算 → 下一场”循环。它比“9 场占位战斗”更能暴露架构问题。

---

## 15. 已知缺口与风险

| 项 | 影响 | 处理 |
| --- | --- | --- |
| 工作簿文件名不一致 | 文档写 `关卡设计_工作版.xlsx`；磁盘上是 `数值表和关卡数据.xlsx`；`design.json.source` 仍是旧名 | 统一命名后再跑导出；导出器加“文件不存在”明确报错 |
| 工作簿中的技能字段是自然语言 | 不能直接运行 | 行为进 `abilities/*.json`，工作簿只留说明/引用 |
| 第 2–9 场无出怪 | 无法开战 | 填表；或调试开关允许空场 |
| 地图未定稿 | 部署格/路线/朝向不可最终确定 | `map.cells` 可替换；几何用格边长参数化 |
| 敌人 `+` 字段含义未定 | 数值不确定 | 配置拆 `Base/Add`，含义确定前按 `Base` 跑 |
| 32 卡工作量 | 排期风险 | 先 12 卡验证系统，再批量 |
| `project.godot` 有 `[dotnet]` 配置但无 C# 工程 | 可能误开 C# | 确定 GDScript 后删除该段 |
| 无代码 | 所有测试为空 | 从 M0 开始；本文作为验收基线 |

---

## 16. 与 v2 的差异

| v2 | v3 | 原因 |
| --- | --- | --- |
| 10 个 `*_system.gd` 各持一部分状态 | `RunState` 聚合 + 无状态 `ops/*` | 单一写入口；存档简单；可单测 |
| 无能力系统 | `AbilityDef` + 触发器/动作 + 原语 | 32 卡可维护 |
| 战斗直接读写 `RunState` | `BattleLoadout` / `BattleReport` | 战斗独立、确定性回放 |
| 选择散落在各系统 | 统一 `ChoiceRequest` / `ResolveChoice` | 满足“选完才开战”等规则 |
| `SpawnDirector` 好，但未接选择门禁 | 增加 `PREBATTLE` 状态 | B01/B05/B27 |
| 无 `StatBlock` 结构 | 固定字段 + 来源化修正 | 公式可验证 |
| 召唤物只有模糊一句 | 统一 `Unit` + flag；存活可跨关 | 策划案 5.1/B05 |
| UI 无 presenter 约定 | 快照 + revision + 只发命令 | 防止 UI 改状态 |
| 测试只覆盖出怪 | 分层测试 + 黄金回放 | 回归能力 |
| 无里程碑 | M0–M4 | jam 排期 |

保留不动的部分：出怪模块的接口与算法、12 节点生成规则、数据导出管线、命令/事件的命名风格、`design.json` 的字段结构。

---

## 附录 A：命令表

| 命令 | 校验 | 成功事件 |
| --- | --- | --- |
| `StartRun` | 无进行中的局 | `RunStarted` |
| `ChooseInitial` | 6 候选、选 3、不重复 | `CardAddedToDeck` ×9 |
| `AdvanceNode` | 当前节点已完成 | `NodeEntered` |
| `DeployCard` | 准备阶段、手牌、地形、容量、行动点 | `UnitDeployed`、`CardZoneChanged` |
| `WithdrawCard` | 准备阶段、场上 | `UnitWithdrawn`、`CardZoneChanged` |
| `MergeCards` | 准备阶段、材料合法、行动点 | `CardsMerged`、`CardEnteredHand` |
| `FreezeCard` / `UnfreezeCard` | 准备阶段、冻结额度 | `CardFrozen` / `CardUnfrozen` |
| `BuyOffer` | 商店开放、现货、金币、报价版本 | `GoldChanged`、`CardAddedToDeck` / `CardAddedToHand` |
| `SellCard` | 手牌、可售 | `CardSold`、`GoldChanged` |
| `RefreshShop` | 商店开放、免费次数或金币 | `ShopRefreshed` |
| `ChooseEventOption` | 事件节点、条件、支付 | `EventResolved` |
| `ResolveChoice` | 存在挂起选择、选择合法 | `ChoiceResolved` |
| `UseItem` | 战斗中、手牌有道具、行动点 | `ItemUsed`、`EffectQueued` |
| `StartBattle` | 准备完成、编队合法 | `BattleStarted` |
| `FinishBattle` | 结果已锁定 | `BattleSettled` |
| `ClaimReward` | 奖励待领取、选项合法 | `CardAddedToDeck` |
| `AbandonRun` | 无 | `RunAbandoned` |

事件统一字段：`event_id`、`root_command_id`、`type`、`battle_id`、`source`、`target`、`seq`、必要快照（卡离开原区域后仍能读取定义、盟约、售价）。

---

## 附录 B：行为词表（摘要）

### 触发器

`enter_hand` `deploy` `withdraw` `sell` `destroyed` `battle_start` `post_battle` `round_start` `kill` `enemy_death` `skill_activate` `attack_landed` `damage_taken` `block_established` `zone_enter` `periodic`

### 条件

`zone_is(zone)` `scope_is` `phase_is` `pact_at_least(id,n)` `hp_below_pct(v)` `has_legal_target` `quality_is` `star_is` `charge_at_least(n)` `flag_is(flag)` `custom(name)`

### 选择器

`self` `owner` `front_adjacent` `back_adjacent` `allies_in_radius(r)` `enemies_in_radius(r)` `allies_in_grid(4|8)` `enemies_in_grid(4|8)` `lowest_hp_ally` `highest_max_hp_enemy` `highest_atk_enemy` `nearest_enemy_to_base` `deck_cards(match)` `hand_cards(match)` `random_from(list)`

### 动作

`add_pact_stacks` `grant_modifier` `deal_damage` `heal` `apply_status` `create_cards` `move_card` `purge_cards` `draw_cards` `gain_gold` `gain_free_reroll` `increase_next_draw` `designate_next_draw` `summon_unit` `consume_action_points` `set_price_override` `grant_free_deploy` `request_choice` `custom(name)`

### 原语（需要写 GDScript）

`destroy_towers_at_battle_start`（B01）、`tower_demon`（B01）、`damage_transfer`（B03）、`damage_record`（B03）、`speed_decay_field`（B07）、`escalating_skill`（B08）、`seal_assembly`（B05）、`circle_zone`（B02）、`create_field_zone`（道具）、`boss_phase_machine`（Boss）、`enemy_ability`（按需）。

---

## 附录 C：参考

- 玩法与数值：`策划案/完整游戏策划案.md`
- 待补清单：`策划案/待补充内容清单.md`
- 数据导出：`tools/export_design.py`（`--check` 只校验）
- 工作簿生成：`tools/build_design_workbook.py`（只用于重建模板，会覆盖已填数据，运行前备份）
- Godot 工程：`yongchang-killer/project.godot`
- 上一版架构：`策划案/历史版本/Godot代码架构_重写前_20261124_2310.md`
