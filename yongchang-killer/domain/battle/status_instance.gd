class_name StatusInstance
extends RefCounted

## 单场状态实例。M2 只使用 slow / stun；叠加规则按 id 刷新。

var id: StringName
var source_uid: int = 0
var stacks: int = 1
var value: float = 0.0
var expires_at: float = 0.0
var tick_interval: float = 0.0
var next_tick: float = 0.0
