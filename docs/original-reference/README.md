# 《傲世三国之三分天下》原始游戏信息总参考（供多 AI 分布开发）

> 适用原版快照：`dt-5f31d5ac6080a546`（`dragonthrone.exe` SHA-256: `5f31d5ac6080a54649580ef6ce30cdb748e72919a54475a0342b8c3f8bf58444`）

本目录汇总从原版安装包与逆向交接包提取出来的**结构化事实、数值、地图/任务索引与已验证公式**，方便不同模块的开发 Agent 直接查表并独立验收。

---

## 1. 数据文件与生成命令

| 资料 | 路径 | 说明 |
|---|---|---|
| 273 条模型总表（Markdown） | [models-summary.md](models-summary.md) | 所有单位、建筑、器械、船只、树木、矿点的 HP、费用、占地掩模、像素尺寸、木材储量 |
| 91 张地图 + 37 任务索引 | [maps-and-missions.md](maps-and-missions.md) | 全部战役/遭遇战任务关联的场景槽与地图规模 |
| 29 条已验收规则追踪表 | [../plan/rule-traceability.md](../plan/rule-traceability.md) | 每条规则对应的纯逻辑实现文件与状态 |
| 本地全量 JSON（不入库） | `client/data/original/` | `catalog.json`、`scenes/*.json`（91）、`missions/*.json`（37）、`ground_atlas.png`（8704 块地表图块）、`handoff/`（人物/技能/科技） |
| 逆向交接包（原始规范与测试） | `sanguo-three-kingdoms-research/handoff/` | `rules/*.json`（58 条）、`scenarios/*.json`（89 个场景、739 观察点）、`data/*.json` |
| 纯逻辑核心代码（GDScript） | `client/scripts/sim/` | `sim_math.gd`、`sim_grid.gd`、`sim_city.gd`、`sim_rules.gd`、`sim_economy.gd`、`sim_world.gd` |

**本机重建与校验命令**（仓库根目录执行）：

```powershell
# 1. 从本地原版目录重建全部 91 场景 / 37 任务 / 273 模型 / 地表图集
python tools/original/import_all.py "sanguo-three-kingdoms-research/original/Dragon Throne - Battle of Red Cliffs"
python tools/original/import_all.py "sanguo-three-kingdoms-research/original/Dragon Throne - Battle of Red Cliffs" --verify

# 2. 刷新本目录的 Markdown 汇总表
python tools/original/export_reference_docs.py

# 3. 用 89 个原版交接场景验证 Godot 纯逻辑核心（739 观察点）
python sanguo-three-kingdoms-research/handoff/tests/run.py --adapter tools/original/godot_sim_adapter.py
```

---

## 2. 空间、坐标与比例约定

- **1 原版格 = 1 Godot 世界单位**；原版画面为 **32 像素 / 格**。
- 原版格 `(x, y)` 对应 3D `(x, 0, y)`；地面对象锚点在格中心 `(x + 0.5, y + 0.5)`；类别 `200`（鹰）原始坐标单位为 `1/32 格`，直接映射为 `(x / 32, y / 32)`。
- **占地掩模**：`geometry.mask_rows[j][i]` 位于 `anchor + origin_offset + (i, j)`；`M` 为标记格，`J` 为连接格，`.` 为空。
- **初始可走性**：`.map` 每格 8 字节（`u16 base_tile, u16 cover_tile, u16 flags, u16 reserved`）；当 `(flags & 0x8000) == 0 && (flags & 0x000F) != 0` 时为初始可走格。
- **3D 模型与像素高度校准**：见 `tools/map/multi03_display_calibration.json` 与 `sanguo-three-kingdoms-research/research/formats/projected-sizes.md`（例如县衙/民夫亮色画面高度比约 `14.30`，牌楼/民夫约 `9.01`）。

---

## 3. 已验证的原版核心公式速查（29 条全绿）

所有以下公式均已封装在 `client/scripts/sim/` 中，并通过 `handoff/tests/run.py` 89/89 验证，其他 Agent 可直接调用，不要重复手写：

| 模块 | 规则 ID | 核心公式 / 行为 |
|---|---|---|
| **随机源** | `CORE-R102` | MSVC LCG：`seed = (seed * 214013 + 2531011) & 0xFFFFFFFF`，输出 `(seed >> 16) & 0x7FFF` |
| **开局参数** | `SCENARIO-R302` | 城市等级 `0/1/2` → 人口基数 `5/8/10` 千（`1000 * (base + roll % base)`）；资源等级 `0/1/2` → 金 `150/300/600`、各库存 `100/200/300`；初始民心 `85`、税率 `10` |
| **开局民夫** | `SCENARIO-R001`、`WORLD-R001` | 搜格中心：优先 `牌楼 + (-8, +4)`，其次 `县衙 + (-9, +6)`，否则 `(1, 1)`；循环 5 次，按右/上/左/下边界夹紧环搜首个合格格 |
| **人口更新** | `POP-R001/002/004` | **A 级就绪**：`delta = trunc_div((morale - 50) * 240, 100)`，新人口夹紧在 `[floor, ceiling]`；分档 `<30000` 为 0，`<50000` 为 1，否则 2 |
| **劳力上限** | `POP-R003` | `min(70, ((hasBase ? baseWeight : 0) + max(0, contributor) * perWeight) & 0xFFFF)` |
| **税率与税收** | `ECON-R001/002/003` | 税率 `0..100`；`raw = trunc_div(trunc_div(signed32(pop * rate), 100), 25 + taxBase)`；`ownerKind == 3` 时双倍，结果 `& 0xFFFF` |
| **牌楼招募** | `PROD-R001/002/003` | 队列上限 `10`；进度阈值默认 `250`（`ownerKind == 3 && speedParam >= 1` 时 `250 // (speedParam + 1)`）；步进 `+1`（快速 `+10`）；取消最后 1 个激活项时归零进度 |
| **民夫经验与负重** | `UNIT-R101/102` | 1..4 级当 `xp > 100 * level` 时升 1 级并清零 `xp`；单趟负重 `480 * (level + 4) // 100 + faction_carry_bonus`（1 级基础 24） |
| **建筑耐久与施工** | `BUILD-R101/301` | 耐久上限刷新按模板基值 + 势力加成（排除类别 `21/22/43`），当前生命等比缩放；施工三阶段由 `3 * cur >= max` 与 `3 * cur >= 2 * max` 决定 `0/1/2` |
| **战斗修正与商人** | `COMBAT-R001/002` | 出伤标志位：`&8192` 归零，否则 `&64` 双倍，否则 `&131072` 按槽位暴击概率 `[5,10,11,12,13,14,15,16,17]%` 触发双倍；商人受击全城民心 `m - m//3` |
| **武将技能** | `GENERAL-R001/002` | 个人槽遇到首个空槽前为可见前缀；刷新先扫通用技能（`source=0`）再扫个人槽（`source=1`），按 `(source, threshold)` 升序插入，上限 14 |
| **科技** | `TECH-R101/102/103` | 分阶 `1..4`（按序号 `>10, >15, >22`）；按势力选择器对组 `1/3` 应用 `2/3` 或 `4/5` 折扣报价；加成 u32 累加 |
| **电脑招募** | `AI-R001` | 难度 `0/1/2` 除数 `32/24/16`，`draw % divisor == 0` 且 `funds > 2 * fee` 且对象可用时选中 |
| **迷雾与存档** | `VISION-R001`、`SAVE-R101` | 优先目标（类别 210，曼哈顿距离 ≤ 40）先于迷雾拦截；存档头主版本 `== 1` 且标签精确匹配 |

---

## 4. 尚未查清的缺口（开发时标注 `PLACEHOLDER`，勿静默编造）

以下项目原版实机数据尚不完整，各模块实现时需保留配置入口并打上来源标签：
- 全局游戏时钟每次放行对应的游戏秒/日历换算；
- 单位移动速度、采集/施工/训练的精确秒数、寻路斜向代价；
- 完整战斗攻防公式、兵种相克、训练度/体力/缺粮衰减；
- 市场动态价格波动、外交、海战、攻城器械展开、联机同步与完整 `.tsk` 剧本指令表。
