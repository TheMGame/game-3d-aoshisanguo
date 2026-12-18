# RTS 数据与玩法参考

本目录包含从本机 Steam 安装验证的文件结构，以及供「三分天下」Godot 项目使用的一组独立玩法设计。

| 文件 | 用途 |
| --- | --- |
| [installation-audit.json](installation-audit.json) | EXE 指纹、数据文件清单、模型记录布局和证据范围 |
| [original-model-fields.json](original-model-fields.json) | 原版 273 条模型记录的原始数值，以及能与现有项目对应的 15 项生命值和费用 |
| [original-logic-notes.md](original-logic-notes.md) | 原版已定位的运行流程、交叉引用地址和伪代码 |
| [building-interactions.md](building-interactions.md) | 手册全部 24 类建筑的触发、效果及代码定位，另含安装包中的设施与组件 |
| [opening-economy.md](opening-economy.md) | 阆中开局的牌楼、木铁采集、农场与作坊操作，录像对照和测试 |
| [building-geometry.json](building-geometry.json) | 79 条原版建筑与构件的占地、精灵元数据以及当前 Godot 场景的占地和朝向 |
| [catalog.example.json](catalog.example.json) | 物品、人物和建筑的原创示例、数值及行为引用 |
| [catalog.schema.json](catalog.schema.json) | 校验目录字段、类型和数值边界 |
| [behavior-spec.md](behavior-spec.md) | 用于实现经济、生产、战斗和物品系统的规则及验收用例 |

## 本机安装检查

`dragonthrone.exe` 是 32 位 x86 Windows PE。文件清单记录其 SHA-256，反汇编地址使用该文件的首选映像基址。EXE 模型读取函数先读 4 字节计数，再按每条记录自带的长度读取剩余字节。独立遍历 `DATA/MODEL.MDL` 验证了 273 条记录恰好覆盖文件，分别为 26 条 × 324 字节、37 条 × 364 字节、210 条 × 1,780 字节。

273 是模型记录数。文件走读无法确认全部记录与可玩人物、物品或建筑之间的对应关系，也无法确认 `skilltable.tbl` 等其他数据文件的字段语义。本目录的检查范围为静态文件与局部加载代码，原版部分招募、扣费与建设规则的分析见仓库已有的 [开局分析](../plan/original-opening-audit.md)。

[Microsoft PE 格式规范](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format)

## 原版数值导出

`original-model-fields.json` 的 `records` 按原文件顺序记录零起始的 `record_index`、十进制 `file_offset`、`record_bytes` 和 9 个原始数值。`raw_u32_le` 中的键是相对该条记录起点的十六进制偏移，值是按小端无符号 32 位整数读出的字节。这里的偏移值不代表字段含义已确认。不同类别还可能用同一槽位表示不同资源。

`verified_project_matches.entries` 记录 4 个单位和 11 个建筑。每项以现有项目的 ID 为键，带有原文件记录索引、生命值与非零成本。提取时按名称唯一匹配，并分别对照项目场景中的生命值和各项成本。在已有 [校验脚本](../../tools/map/import_skirmish.py) 覆盖的 13 项基础上，另按同一条件核对了 `camp` 和 `gate`。物品分类、攻击、射程、训练时间及运行时修正需要其他证据，本次导出只解释已核对的字段。

## 接入 Godot

项目当前从 [mission.json](../../client/data/mvp/mission.json) 读取 `units` 和 `buildings` 字典。示例目录可以校验并供 AI 继续补充，接入时需由加载器做字段映射，并给新单位、建筑补齐 `model`、`asset` 等项目资源字段。

| 示例目录 | 现有接口 |
| --- | --- |
| 单位 `hp`、`speed`、`cost` | `RtsUnit.configure()` 所接收的定义中的同名字段 |
| 单位 `attack.damage`、`attack.range`、`attack.period_s` | 单位定义的 `damage`、`range`、`period`。无攻击项可把 `damage` 设为 0，并禁止主动攻击命令 |
| 单位 `train_seconds` | 单位定义的 `seconds` |
| 建筑 `build_seconds`、`footprint`、`hp`、`cost` | 建筑定义的 `seconds`、`footprint`、`hp`、`cost` |
| 建筑 `train_queue.unit_ids` | 当前建筑定义的 `trains` 只存一个单位 ID。支持多兵种前需扩展训练入口 |
| 物品 `stock`、`equipment`、`consumable` | 库存型物品 ID 可作为成本键。装备、消耗品和配方需要运行时实现 |

对局把这类静态定义与实时生命、队列、工位和指令分开维护。按 [规则规格](behavior-spec.md) 实现时，可复用 [RtsMatch](../../client/scripts/rts/match/rts_match.gd)、[RtsEconomy](../../client/scripts/rts/economy/rts_economy.gd)、[RtsCombat](../../client/scripts/rts/combat/rts_combat.gd) 的现有入口。示例未接入场景。全部示例数值都是独立设计的起始参数。

目录采用 [JSON Schema Draft 2020-12](https://json-schema.org/draft/2020-12)。加载时还需检查跨记录引用，确保资源、训练单位、生产产出、装备类别和行为 ID 都能解析到对应类型。
