# 原版规则追踪矩阵（P3 模拟核心）

目标版本：`dt-5f31d5ac6080a546`（交接包 `0.1.0`）  
验收命令：`python sanguo-three-kingdoms-research/handoff/tests/run.py --adapter tools/original/godot_sim_adapter.py`  
Godot 4.7 无窗口运行 `client/scripts/sim/`，**93 / 93 场景通过，976 / 976 观察点一致**，共覆盖 33 条规则。其中 AI 有 5 个场景、246 个观察点。

## 已接入模拟核心的规则

| 规则 ID | 模块 | 交接等级 | 新实现位置 | 说明与差异 |
|---|---|---|---|---|
| `CORE-R101` | CORE | PARTIAL | [sim_math.gd](../../client/scripts/sim/sim_math.gd) `clock_gate` | 主循环空闲节流门限；每次放行对应的游戏日历步长仍未知，模拟核心固定步长 `FIXED_DT = 0.05` 标为 `PLACEHOLDER`。 |
| `CORE-R102` | CORE | PARTIAL | [sim_math.gd](../../client/scripts/sim/sim_math.gd) `rng_step` | MSVC CRT LCG 随机源。 |
| `WORLD-R001` | WORLD | PARTIAL | [sim_grid.gd](../../client/scripts/sim/sim_grid.gd) `find_perimeter_cell` | 按右/上/左/下边界夹紧环搜首个合格格。 |
| `SCENARIO-R001` | SCENARIO | PARTIAL | [sim_grid.gd](../../client/scripts/sim/sim_grid.gd) `startup_worker_search` | 开局民夫搜格中心与 5 次创建循环。 |
| `SCENARIO-R302` | SCENARIO | PARTIAL | [sim_grid.gd](../../client/scripts/sim/sim_grid.gd) `skirmish_opening_params` | 遭遇战城市等级与资源等级初始值。 |
| `VISION-R001` | VISION | PARTIAL | [sim_grid.gd](../../client/scripts/sim/sim_grid.gd) `cursor_pick_stage` | 优先目标（类别 210，曼哈顿距离 ≤ 40）与迷雾拦截。 |
| `ECON-R001` | ECON | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 税率设置 0..100 夹紧。 |
| `ECON-R002` | ECON | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 税收计算与 `ownerKind==3` 双倍及 u16 回绕。 |
| `ECON-R003` | ECON | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 税率滑条草稿增减、确认与取消。 |
| `POP-R001` | POP | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 人口按民心更新。 |
| `POP-R002` | POP | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 人口分档（0/1/2）。 |
| `POP-R003` | POP | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 劳力上限（上限 70，u16 回绕）。 |
| **`POP-R004`** | POP | **A / READY_FOR_REWRITE** | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 单次城市人口更新（完整覆盖江陵实机边界）。 |
| `PROD-R001` | PROD | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 牌楼招募排队（上限 10）。 |
| `PROD-R002` | PROD | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 取消招募队列。 |
| `PROD-R003` | PROD | PARTIAL | [sim_city.gd](../../client/scripts/sim/sim_city.gd) `step_state` | 招募进度推进与交付。 |
| `UNIT-R101` | UNIT | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `worker_gain_xp` | 民夫经验与 1..4 级升级。 |
| `UNIT-R102` | UNIT | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `worker_carry_capacity` | 民夫负重与科研加成。 |
| `BUILD-R101` | BUILD | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `building_refresh_hp` | 建筑上限耐久刷新与当前生命等比缩放。 |
| `BUILD-R301` | BUILD | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `building_construction_stage` | 施工三阶段判定。 |
| `COMBAT-R001` | COMBAT | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `merchant_attacked` | 商人受击民心惩罚与冷却门限。 |
| `COMBAT-R002` | COMBAT | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `combat_damage_modifier` | 出伤覆写标志位与暴击判定。 |
| `GENERAL-R001` | GENERAL | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `general_skill_prefix` | 个人技能连续前缀。 |
| `GENERAL-R002` | GENERAL | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `general_skill_refresh` | 通用与个人技能刷新排序（上限 14）。 |
| `TECH-R101` | TECH | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `tech_tier` | 科技分阶（1..4）。 |
| `TECH-R102` | TECH | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `tech_cost_quote` | 科技报价与势力折扣。 |
| `TECH-R103` | TECH | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `tech_accumulate_modifier` | 科技修正 u32 累加。 |
| `AI-R001` | AI | PARTIAL | [sim_rules.gd](../../client/scripts/sim/sim_rules.gd) `ai_recruit_choose` | 电脑招募难度除数与资金门槛。 |
| `AI-R002` | AI | PARTIAL | [skirmish_ai_rules.gd](../../client/scripts/sim/skirmish_ai_rules.gd) | 普通遭遇战开局物资与正向入库。 |
| `AI-R003` | AI | PARTIAL | [skirmish_ai_rules.gd](../../client/scripts/sim/skirmish_ai_rules.gd) | 建设请求累加、排除在办项和优先级选择。 |
| `AI-R004` | AI | PARTIAL | [skirmish_ai_rules.gd](../../client/scripts/sim/skirmish_ai_rules.gd) | 富裕等级和练兵需求门槛。 |
| `AI-R005` | AI | PARTIAL | [skirmish_ai_rules.gd](../../client/scripts/sim/skirmish_ai_rules.gd) | 村庄区域评分和派队门槛。 |
| `SAVE-R101` | SAVE | PARTIAL | [sim_math.gd](../../client/scripts/sim/sim_math.gd) `save_header_valid` | 存档头校验。 |

## 已接入 3D 正式对局（`multi03_opening.tscn`）的规则

以下规则已从 `client/scripts/sim/` 直接“换芯”接入现有的 3D 阆中正式对局，保留全部 3D 地形、城墙/城门、动画与 HUD：

- `CORE-R102`、`SCENARIO-R302`、`ECON-R001`、`POP-R004`、`PROD-R001..003` → [multi03_opening.gd](../../client/scripts/rts/map/multi03_opening.gd)
- `ECON-R002`、`POP-R003`、`POP-R004` → [rts_match.gd](../../client/scripts/rts/match/rts_match.gd)
- `UNIT-R101`、`UNIT-R102` → [rts_unit.gd](../../client/scripts/rts/units/rts_unit.gd)
- `BUILD-R301` → [rts_structure.gd](../../client/scripts/rts/buildings/rts_structure.gd)
- `COMBAT-R002` → [rts_combat.gd](../../client/scripts/rts/combat/rts_combat.gd)
- `AI-R001..005` → [skirmish_opponents.gd](../../client/scripts/rts/match/skirmish_opponents.gd)，范围及 3D 适配见[电脑决策](../rts-reference/skirmish-ai.md)。

## 未实现 / 待补实机证据的规则

- 交接包其余 29 条尚无验收场景的规则（分布于 FACTION、EQUIP、EFFECT、SUPPLY、MOVE、SIEGE、NAVAL、NETWORK 及部分手动线索），待后续实机测量后进入 P4–P8。
- `SimWorld.FIXED_DT = 0.05` 与 `SimGrid` 的 A* 寻路目前标为 `PLACEHOLDER`（`NEW_DESIGN`），后续以原版实机测得的日历步长与寻路代价替换。
