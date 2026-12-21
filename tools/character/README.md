# 角色构建管线

把 AI 生成或外包的高模 FBX 处理成游戏可用的角色：减面、压缩贴图、自动绑定人形骨架、蒙皮、生成通用动作、挂道具，导出 glb 给 Godot 用。

每个角色一个配置目录 `configs/<角色名>/`，命令直接写角色名：

| 配置文件 | 命令 | 作用 |
|---|---|---|
| `prepare.json` | `tools/character/prepare.sh <角色名>` | 只减面、拆分配件（之后自己绑骨骼） |
| `rig.json` | `tools/character/rig_import.sh <角色名>` | 导入绑好骨骼的模型，接动作库，导出给 Godot |
| `build.json` | `tools/character/build.sh <角色名>` | 旧流程：减面 + 自动绑骨骼 + 动作 |

```bash
tools/character/prepare.sh farmer                # 一个角色
tools/character/prepare.sh farmer archer         # 多个角色依次处理
tools/character/rig_import.sh --all --no-preview # 所有有 rig.json 的角色，不出检查图
tools/character/prepare.sh                       # 不带参数：列出已有配置的角色
```

也可以直接给配置文件路径（`tools/character/prepare.sh path/to/x.json`）。

需要 Blender 5.x（默认路径 `/Applications/Blender.app`，可用环境变量 `BLENDER` 指定）。

## 产出

| 位置 | 内容 |
|---|---|
| `client/assets/characters/<名称>/<名称>.glb` | 身体 + 骨架 + 全部动作 + 道具（挂在骨骼上） |
| `client/assets/characters/<名称>/<名称>.json` | 面数、骨骼、贴图、动作列表（是否循环、时长、用哪件道具）、关节位置 |
| `temp/character/<名称>/rig_front.png`、`rig_side.png` | 骨架拟合检查图 |
| `temp/character/<名称>/actions.png` | 每个动作 6 帧的拼图 |
| `temp/character/<名称>/<名称>.blend` | 中间文件，可在 Blender 里手动微调 |

在 Godot 里打开 `client/`，运行主场景（模型验证场景）查看效果。

## 只减面、拆分（不绑骨骼）

需要自己在 Blender 里绑骨骼时用这个：

```bash
tools/character/prepare.sh <角色名>   # 读 configs/<角色名>/prepare.json，民夫约 5 秒
```

产出在 config 的 `output` 目录（约定为 `.asset/lowpoly/characters/<角色名>/`）：

| 文件 | 内容 |
|---|---|
| `<名称>.blend` | 身体和所有配件，各自独立物体，贴图已打包 |
| `fbx/<物体>.fbx` | 每个物体单独一份，贴图内嵌 |
| `textures/` | 缩小或烘焙后的贴图 |
| `preview.png` | 身体正背面 + 配件检查图 |
| `<名称>_prepare.json` | 每个物体的面数和贴图尺寸 |

配件的处理方式：
- `orient: "upright"`：长柄工具。原点在握持点（`grip` 是握持点占柄长的比例，从柄尾算起），柄朝 +Z，刃口朝前（-Y）。`rotate_deg` 绕柄再转一下。
- `orient: "keep"`：斗笠、背篓等。保持原朝向，原点放在底部中心，`size_m` 是最大边长。
- `method: "remesh_bake"`：编织类等直接减面会揉烂的配件。体素重建外壳后减面，再从原高模烘焙固有色贴图（`voxel_m`、`bake_size`）。
- `skip: true`：只想从某个文件里拿其中几件时，给不要的占位。

源文件可以是 fbx 或 glb，统一放在 `.asset/source/characters/<角色名>/`（不进 git）。一个文件里多件道具时，按 x 方向的位置分组：同一件道具的碎块（枪头、枪杆、缨子）会合在一起，组数多于配置时丢掉最小的碎屑。没有身体的角色（只处理武器）可以不写 `body`。

身体分头部和身体两块处理，最后合成一个网格：
- 头部（脖子以上，往下多切 3% 身高，和领口重叠）单独直接减面，先分 `head_share`（默认 0.3）的面数。形状偏差超过头部尺寸的 0.8% 时逐步加面，最多加到总数的一半。有的 AI 模型头部小孔洞多，减到 1500 面五官就塌了，比如枪兵要 2250 面、弓兵要 3000 面。
- 双手同样单独直接减面，先分 `hand_share`（默认 0.1），偏差大时最多加到 0.2。手跟着身体做体素重建的话，手指会被削成尖三角。手的范围是手腕外侧、往下 15% 身高，往上带 8% 的小臂；身体切到手腕往上 6%，两者重叠一截。重建后的面很大，切得太近，大三角会伸进手里，在手背上露出破面。
- 身体分剩下的面数。薄披风在重建时丢失细节，可以在 `body.voxel_frac` 调小体素相对尺寸（默认 0.004）。减小体素会增加重建时间和内存占用。
- 密集高模切块减面后出现接缝或贴图错位时，可以在 `body.whole_mesh_remesh` 里指定细节区。整身一次重建并从高模投射贴图。`head_min_z` 为头部下限，`hand_min_x` 为双手内侧边界与中线的距离，`hand_z_range` 为双手保护区高度范围。三个值均按身高比例填写，`protect_share` 设置细节区的面数预算。
- 脖子高度取「上半身最窄处」，但最多到身高的 82%。头盔护颊垂到肩上时，最窄处会落在脸中间。
- 贴图默认重新展 UV 后烘焙（`"texture": "bake"`），头部的 UV 放大 `head_uv_scale` 倍（默认 3），让脸在 512 贴图上也能看清五官。直接减面的部分用原 UV 把原贴图换到新 UV 上；体素重建的部分从原模型投射取色。设成 `"resample"` 则沿用原 UV、只缩小原贴图，但减面会把原 UV 拉歪，眼睛眉毛会被扯掉，不推荐。

减面后会检查两件事：面数是否达到目标（容差 15%），以及形状偏差（原模型顶点到低模表面距离的 95 分位，占最大边长的比例）是否在 1% 以内。任何一项不达标，就自动改用体素重建 + 烘焙固有色；重建结果如果不如直接减面，就保留直接减面的结果。
- AI 生成的模型（混元等）常带上千个贯穿的小孔洞，塌陷减面减不下去，比如枪兵会卡在 1.6 万面。
- 有的模型直接减面会把形状拉坏，比如斧头兵。
- 身体的体素重建是对整个模型做的，做完再切掉头部。直接重建切开的网格（脖子有大开口）会退化成双层薄壳，导出时四肢的面会被当成重复面删掉。

日志里的 `HEAD` / `DECIMATE` / `REBAKE` / `BODY` 几行会打出面数和偏差。检查脸的时候要拉近看，`preview.png` 全身图里看不出五官的问题。

### 建筑

```bash
tools/building/prepare.sh <建筑名>    # 读 tools/building/configs/<建筑名>/prepare.json
tools/building/prepare.sh --all
```

和角色共用 `prepare_model.py`，配置里写 `models` 列表：`size_m`（最大水平边长，米）、`target_tris`、`texture_size`。源文件放 `.asset/source/buildings/<建筑名>/`，产出 `client/assets/buildings/<建筑名>/<建筑名>.glb`。
建筑默认不走体素重建（`rebake: false`）：薄墙、薄片、栅栏重建后会碎掉。面数按每个建筑实际能减到的程度定，偏差都在 1% 以内：小建筑 6000 面，复杂的 1.2–2 万面。

## 导入外部绑定好的角色（UniRig 等）

骨骼和蒙皮在别处做好（glb / fbx），这里只接动作库：

```bash
tools/character/rig_import.sh <角色名>   # 读 configs/<角色名>/rig.json，民夫约 6 秒
```

- `bone_map`：原骨骼名 → Godot 人形骨骼名（`Hips`、`Spine`、`Chest`、`UpperChest`、`Neck`、`Head`、`LeftUpperArm`、`LeftIndexProximal`……）。换了绑定工具或骨架结构，就改这张表。
- 骨骼朝向会自动整理，站姿改成双臂下垂；`rig.leg_out_deg` 把 A 字站姿的两腿收拢，不然走路时腿是撇开的。道具挂点会放到握拳时的拳心。
- `rig.reweight`：重算肩膀一圈的权重（躯干 → 锁骨 → 上臂平滑过渡），值是 `[内半径, 外半径]`（占身高比例）。UniRig 给锁骨的权重几乎为零，不重算的话手臂一举高肩膀就会被扯烂。手臂抬过 60° 时，锁骨会自动跟着上提一部分（`anim_lib._auto_clavicle`）。
- `props`：配件仍用 prepare 产出的单独 glb。`place` 可选 `in_hand`、`on_head`（自动放到头顶）、`on_back`（贴住后背）。Godot 按 json 里的骨骼名和静止姿势位置把它们挂上去。配件可以引用别的角色目录里的 glb（json 里写相对路径，如 `../farmer/hat.glb`），不用复制。
- `action_props`：每个动作显示哪些配件（列表）。`drop_props`：动作开始多少秒后配件脱手掉到地上（死亡时斗笠掉落）。
- `grip`：哪些动作要握拳（握工具、握背带）。`two_hand_grip`：双手工具的动作，值是两手在柄上的间距（米）。构建时以工具头为支点转动工具柄，让双手都够得着，再对双臂做 IK 并烘焙。锁骨不参与 IK，否则肩膀会被拉进胸口。
- 产出：`<model_file>`（身体、骨架和动作，不含配件）和 `<名称>.json`。检查图在 `temp/character/<名称>/`。

## 新增角色

1. 源文件放到 `.asset/source/characters/<名称>/`。身体模型要求 A 字或 T 字站姿、面朝前、单个网格。
2. 复制 `configs/farmer/` 为 `configs/<名称>/`，改里面的 `name`、路径、预算和配件。现在的流程是：`prepare.json` 减面拆分 → 自己绑骨骼 → `rig.json` 接动作。
   以下说明针对旧流程 `build.json`。普通兵种 `target_tris` 4000–6000、`texture_size` 512；武将 8000–12000、1024。
   这是最高精度那一档（LOD0）。Godot 导入时会自动生成低精度 LOD，镜头拉远自动切换，所以不需要手工把面数压得很低。
   从 AI 生成的 5 万面模型直接减到 2500 面会把腿压成一根，实测 4000 是下限。
   `protect_share`（默认 0.3）是头和手分到的面数比例，脸和手是辨识度的关键。
3. 运行构建，先看 `rig_front.png` / `rig_side.png`。关节偏了就在 `rig.overrides` 里按「占身高比例」覆盖，可用键：`neck_z`、`crotch_z`、`shoulder_z`、`shoulder_x`、`hand_len`、`hip_x`、`ankle_z`。生成后的实际值写在产出 json 的 `landmarks` 里，可以参考。

## 新增动作

动作写在 `charpipe/anims_humanoid.py`，用「相对双臂下垂站姿的旋转角度」描述，和具体角色无关，所有人形角色共用。写一个返回关键帧的函数，登记到 `ACTIONS`，再加到角色 config 的 `animations` 里。坐标轴和正负号约定见 `charpipe/anim_lib.py` 开头。

### 兵种、武将和坐骑

在 Godot 的 `res://scenes/farmer_showcase/farmer_showcase.tscn` 中选角色，切到「骑姿」分组可查看骑马待机、行进和攻击。武将还有各自的马上招式。角色的 `mount` 字段指向共用的 `warhorse.glb`。首次播放骑姿时才会加载坐骑，普通步兵无需额外的马匹骨架。网页预览也使用同一套资源。

`build_warhorse.py` 以现有的商马裸模为基础单独生成战马，保留商队模型和行李。战马沿用 `march` 动作名，按原版第 0–7 组的七幅图飞驰。每轮 28 个时间点，四蹄错时着地，在第 17–21 个时间点同时腾空。骑手的 `mounted_walk` 对应原版人物第 9–16 组。马背和骑手共用 `riding.py` 的起伏和俯仰曲线，骑手上身随落地动作缓冲。其余骑姿配合 `stand`。手动拖动时间轴时由骑手的播放时间更新马匹。长袍和甲裙使用 `Riding` 形态键，双手持械时缰绳搭在鞍前。

防御武将步战的金色刀光由 `blade_arc.py` 沿长刀刀尖的真实轨迹生成，随形态键一同导出。更改长刀模型或劈砍时机时，需核对刀尖坐标及刀光起止时间。

六种新增调整分别由 `guard_motion.py`（双斧、金枪盾）、`crossbow_motion.py`（弩兵）和 `commander_motion.py`（防御、异人、攻击武将）解算。弩兵使用模型自带的白羽箭筒。步射和骑射分别在第 15、27 个时间点放箭。原版各方向中姿势相同而停顿略有不同的画面共用一条三维动作，具体参考组见每条动作的 `reference`。

在仓库根目录用 Blender 5.2 和 Godot 4.7 重建全部十种角色及战马。修改共用骑姿或马背起伏时，骑手和马都需要重新导出。刀兵和金枪兵的盾牌分别带独立的握柄场景。

```bash
blender -b --factory-startup --python-exit-code 1 --python tools/animation/build_warhorse.py
blender -b --factory-startup --python-exit-code 1 --python tools/animation/build_infantry_motion.py
blender -b --factory-startup --python-exit-code 1 --python tools/animation/build_archer_motion.py
godot --headless --path client --import
godot --headless --path client --script ../tools/animation/save_infantry_common.gd
godot --headless --path client --fixed-fps 30 --script res://test/mounted_motion_test.gd
godot --headless --path client --fixed-fps 30 --script res://test/infantry_motion_test.gd
godot --headless --path client --fixed-fps 30 --script res://test/strategist_motion_test.gd
node website/build.mjs
```

### 刀兵、枪兵和弓兵

`tools/animation/troop_steps.py` 负责脚跟着地、蹬地、腾空及骨盆高度。`swordsman_motion.py` 和 `spearman_motion.py` 分别解算刀盾和长戟的握点，`archer_native.py` 同步弓身、弦、箭和双手。步射在第 14 个时间点离弦，骑射在第 28 个时间点离弦，以每秒 30 次、从 0 起算。弓兵的第 17 组待机提弓两次，18–24 组只提一次。

原版第 0–7 组提供步行动作的节奏。快速行军另用带腾空阶段的 `run` 变体。角色配置里的 `stride` 表示模型原始尺寸下完整一轮左右脚走过的米数。实战按移速和模型缩放换算播放速度，命令与战斗逻辑仍按 `walk` 处理。倒地动画从受击接到对应的地面尸体姿态，中间的松手、武器落地与反弹由脚本补出。

在仓库根目录使用 Blender 5.2 和 Godot 4.7 重建。弓兵需要本地原版帧组和地面尸体索引。刀兵和枪兵可在 `--` 后加 `--native-timing` 使用保存的帧延时。保留三个模型导入设置中关闭动画优化的选项，避免简化掉落脚和握持关键帧。

```bash
blender -b --factory-startup --python-exit-code 1 --python tools/animation/build_infantry_motion.py -- swordsman spearman
blender -b --factory-startup --python-exit-code 1 --python tools/animation/build_archer_motion.py
godot --headless --path client --import
godot --headless --path client --script ../tools/animation/save_infantry_common.gd -- swordsman spearman
godot --headless --path client --fixed-fps 30 --script res://test/infantry_motion_test.gd
```

### 智力武将

`tools/animation/strategist_motion.py` 定义手腕、剑势、步态和衣袍权重。原版帧组 17–24 对应八个待机方向，22–24 组在停顿后连续收袖两次。行步与待机共用左腰的剑鞘，战斗时改用右手挂点。两处都用同一把 `sword.glb`。切换动作时只显示一把剑。

在仓库根目录用 Blender 5.2 和 Godot 4.7 重建与验收。默认读取本地智力武将和地面尸体帧组索引。没有原版参考目录时，可在 Blender 命令的 `--` 后加 `--native-timing`，使用脚本内保存的时长。

```bash
godot --headless --path client --script ../tools/animation/build_strategist_scabbard.gd
blender -b --factory-startup --python-exit-code 1 --python tools/animation/build_infantry_motion.py -- strategist
godot --headless --path client --import
godot --headless --path client --script ../tools/animation/save_infantry_common.gd -- strategist
godot --headless --path client --script res://test/strategist_motion_test.gd
```

保留 `strategist_rigged.glb.import` 中关闭动画优化的设置。默认优化会删除步行第 4、8、12 个时间点的骨盆关键帧，导致支撑脚上下浮动。改动挂点后要同步重建公共动作库，否则从倒地切换到公共动作时，剑柄可能偏离掌心。

### 商人和挑夫

把 `商人.glb` 和 `商人的挑夫.glb` 分别存为 `.asset/source/characters/merchant/` 下的 `merchant.glb` 和 `porter.glb`。商马、斗笠、手杖、布包和货担使用项目中已从 `城墙和商人道具.glb` 拆出的模型。构建时会在内存里减面、重烘贴图，保留已有道具文件。

在仓库根目录运行以下命令。需要 Blender 5.2 和本地的原版帧组索引。

```bash
blender -b --factory-startup --python-exit-code 1 --python tools/character/prepare_model.py -- tools/character/configs/merchant/prepare.json --no-preview
blender -b --factory-startup --python-exit-code 1 --python tools/character/prepare_model.py -- tools/character/configs/merchant_porter/prepare.json --no-preview
blender -b --factory-startup --python-exit-code 1 --python tools/animation/build_merchant_motion.py
godot --headless --path client --import
godot --headless --path client --script res://test/merchant_visit_test.gd
```

帧组索引位于 `.asset/素材参考/原版图片导出/其他对象与特效/马匹动物与路人/`。商人（19，精灵 2003）的 0–7 组是八方向持杖行走，8 组引用选中圈 6000。挑担的（178，精灵 2034）用 0–7 组行走、8–15 组停步。构建时按项目既有的 30 Hz 约定换算两人的帧时长。商马（26，精灵 7）的 0–7 组是快速移动，8–15 组可见待机动作。牵马时改用与人步幅匹配的四拍慢步。

在 Godot 运行 `client/scenes/farmer_showcase/farmer_showcase.tscn` 可逐帧查看动作。牵绳、招呼、展示货样、付款、卸担和起担均为三维补作。Multi03 的市场完工触发来访，出售成功触发付款。商队进场期间成交会立即结算，停步后播放反馈。商队只做表现，不占人口和阻挡格。受惊与倒地供展示和后续交互使用。

## 道具

- `props.sources`：从模型文件拆分道具。一个文件里多件道具时按 x 坐标从小到大对应 `parts_by_x`。道具会自动摆正：握持点为原点，柄沿 +Y 指向工具头。
- `props.placeholders`：还没有模型的道具生成简易几何体占位（`axe`、`hammer`、`pickaxe`、`sack`）。有了正式模型后，移到 `sources` 即可。
- `action_props`：动作和道具的对应关系，Godot 端据此自动显示或隐藏道具。
- `two_hand_grip`：双手工具的动作，值是两手在柄上的间距（米）。构建时用 IK 让双手握到柄上再烘焙成关键帧（见上文）。

## 模块

| 文件 | 作用 |
|---|---|
| `charpipe/mesh_ops.py` | 导入、归一化身高、清理、减面、贴图缩小 |
| `charpipe/rig_humanoid.py` | 关节检测、建骨（Godot SkeletonProfileHumanoid 命名）、自动权重、改为双臂下垂站姿、道具挂点 |
| `charpipe/anim_lib.py` | 姿势描述 → Blender 动作 |
| `charpipe/anims_humanoid.py` | 通用人形动作库 |
| `charpipe/ik_grip.py` | 双手握持：左手 IK 吸附到工具柄并烘焙 |
| `charpipe/props.py` | 道具拆分、摆正、重建烘焙、占位模型、挂骨骼 |
| `charpipe/preview.py` | 检查图渲染 |
| `build_character.py` | 完整流程：减面 + 自动绑骨骼 + 动作 + 导出 glb |
| `prepare_model.py` | 只减面、拆分配件，导出 blend / fbx 给人工绑定 |
