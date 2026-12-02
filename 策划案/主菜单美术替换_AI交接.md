# 主菜单美术替换交接（完成态）

更新日期：2026-12-02。项目：`N:/apps/GamejamWenzhou/yongchang-killer`。

## 当前状态

八组件美术已制作并接入。2026-11-29 菜单专项为 88 项通过，三个按钮完整 51 帧悬停循环通过。无需重新生成素材或重复实施替换。详细说明见 [验收记录](../yongchang-killer/docs/主菜单美术替换_验收.md)。

旧交接中的“尚未制作”和密钥阻塞说明已过时。历史全文保存在 [实施前记录](主菜单美术替换_实施前记录.md)，不作为当前待办。

## 交付位置

- 最终素材：`yongchang-killer/Cailiao/UI/开始页面/水墨主菜单/`，尺寸见同目录 `素材清单.json`。
- 八组件：背景、T1、T2、T3、标题、开始游戏、设置、图鉴。背景为完整不透明底图，其余七组件带 alpha。
- 截图与日志：**`yongchang-killer/build/menu_art_review/`**，位于项目目录内，不是仓库根目录的 build。
- 主菜单实机图：`02_idle.png`；静态组合：`组合预览.png`；独立组件：`八组件预览.png`。
- 素材复现：`tools/prepare_menu_art.py`，使用已有生成结果，无需重新请求图像接口。

## 接入与保留要求

启动入口为 `app/main.tscn`，菜单为 `scenes/主界面.tscn`，贴图主要由 `generated/背景.tscn` 引用，控制器为 `scripts/ui/mainmenu_controller.gd`。

三塔仍为独立 Sprite2D，原节点名、轴心、层级和进退场动画保留。按钮悬停、卷轴打开遮罩、抽卷、混合与收起交互保留。六种卷轴与三个卷柄已统一纸色。图案背景显示入口、星空及菜单月光柔光已移除；卷轴顶灯与初选红光保留。

不要重新启用旧背景或删除保留灯光。保留初选收牌、场上合成、HUD 等既有改动。工作区有大量其他未提交变更，不执行 reset/clean 或整仓回退。

## 验证与限制

历史专项日志：`menu_flow.log`、`hover_loop.log`。素材透明度、卷轴颜色及 329 行动画轨道一致性证据：`asset_validation.json`。

历史扩展 UI 冒烟为 197 项通过、15 项失败，范围见验收文档及 `ui_smoke.log`。未建立失败项的修复前基线，不能认定为此次替换导致，也不能宣称全项目测试通过。

在项目目录带渲染复验：

```powershell
& 'N:/apps/android_build/godot/Godot_v4.7.2-stable_win64_console.exe' --path . --script res://tools/test_menu_art_flow.gd
```

该脚本等待渲染帧并截图，不适合 headless 运行。编辑器中先 F8 停止旧游戏进程，再 F5。检查主菜单、三个按钮悬停、图鉴换卷/收起、设置切换、进入初选及返回。

## 2026-12-02 交接复核

已核实八组件资源引用、素材校验记录及历史专项日志存在。使用 Godot 4.7.2 标准版 / Vulkan 带渲染复跑菜单专项，退出码 1：`Opening retains the AE mask` 断言失败，位置为 `tools/test_menu_art_flow.gd:43`。日志：仓库根目录 `build/menu_handoff_recheck.log`。当前专项不能标为通过；需进一步区分卷轴遮罩行为与固定等待时间断言的影响。

本次复跑保存了入口、待机及悬停截图，覆盖同名文件；后续流程截图仍为历史验收结果。历史 88 项通过仅代表 2026-11-29 的记录。headless 尝试因脚本等待渲染帧而终止，不计为通过。此次交接整理未修改业务代码或素材。
