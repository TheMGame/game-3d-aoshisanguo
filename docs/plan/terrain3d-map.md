# Terrain3D 地形与素材

## 遭遇战的两种地形

按 F5 打开「单人游戏 → 模拟联机游戏」。在「谁与争锋」和「争雄岁月」中，玩家姓名下方的选择同时适用于本局所有城池和城外战场。其余 13 张地图使用原版地形。

- [地图加载](../../client/scripts/rts/map/skirmish_maps.gd) 共用同一份遭遇战记录。地形选择不会改变任务编号、开局摆位、树矿坐标、储量抽取、建筑占地、城门连接或寻路格。
- [新版地形](../../client/scripts/rts/map/relief_landscape.gd) 根据水域、不可通行区和地块编号重建河床、崖壁、土路及林缘。原地图没有可用的三维高程，坡形由地块边界距离和固定噪声生成。可通行格保留在水面以上，矿口、城防和开局建筑周边留平。镜头保持原来的正交俯角，点击沿视线检测前方坡面和水面。
- [地表材质](../../client/scenes/maps/relief_ground.gdshaderinc) 使用下列草地、土壤、林地、碎石四套 1024 × 1024 PBR 材质，以世界坐标混合。小地图同样从地形权重生成。原版地表图集仅用于原版模式。
- [水面](../../client/scripts/rts/map/relief_water.gd) 只在有水的区域生成，按河床深度混合水色、波纹和浅滩。[草石与灌木](../../client/scripts/rts/map/relief_props.gd) 使用独立随机种子分区绘制，建造时隐藏占地内的装饰，拆除或退田时恢复。

用 `godot --headless --path client -s res://test/relief_map_test.gd` 对照两种地形的四城及城外战场。阆中的采集、生产和对局测试可加参数 `-- --terrain-3d` 切换到新版，省略参数时测试原版。实机检查可暂时关闭「黑雾」，查看潼关北侧矿口、首关城外湖泊和江陵水岸。

```powershell
godot --headless --path client -s res://test/worker_harvest_test.gd -- --terrain-3d
godot --headless --path client -s res://test/facility_play_test.gd -- --terrain-3d
godot --headless --path client -s res://test/skirmish_play_test.gd -- --terrain-3d
```

### 城内建筑占地

建造预览用绿色网格标出地基，红色斜线标出冲突格。资源不足时网格变黄，旁边显示还缺多少材料。点击落地时再检查民夫能否走到施工位置。

己方民夫、士兵和武将可以站在预览范围内。确认建造后，他们会各自走到附近的空位。负责施工的民夫随后开工，其他人继续原来的命令。敌方单位会阻挡建造。如果四周封闭，没有足够的落脚点，预览会提示无法让位，点击也不会扣除资源。

两种地形共用[地基数据](../../client/data/mvp/building_footprints.json)。模型的定位、缩放和施工阶段仍使用原来的外框。建造和寻路使用模型下部一格高度内的顶点在地面的凸包，按格心是否落在轮廓内取格。牌楼按门柱、墙体、铺砖和通行面取格，县衙也保留台阶和内院。入口允许行走，禁止叠建。

调整城内模型、朝向、缩放或入口后，可从仓库根目录[重新生成地基](../../tools/map/bake_building_footprints.gd)。只校验时在第一条命令末尾加 `-- --check`。第二条命令复测潼关牌楼西侧的贴边建造、提示和施工。

```powershell
godot --headless --path client -s ../tools/map/bake_building_footprints.gd
godot --headless --path client -s res://test/building_placement_test.gd
```

## 岚溪谷独立地形示例

在 Godot 4.7 打开 `client/project.godot`，用下方的独立场景预览岚溪谷。该示例使用 Terrain3D 高度、材质和地表控制图。地面有草场、土路、林下落叶、河滩碎石四层，植被和岩石按林缘、坡面与河岸分布。军士从出城口进入战区，深水阻断通行，两处过河口可通过。

## 编辑地图

- 打开 [石桥镇地形场景](../../client/scenes/maps/skirmish_region.tscn)，在编辑器选择 `Terrain`，用 Terrain3D 的雕刻和刷地工具画地形，保存后按 F6 单独查看石桥镇地表、树丛和河岸。
- [战区地形场景](../../client/scenes/maps/lanxi/field_edit.tscn) 连接同一套材质，专门编辑战区的 `region_1`。其余城内地图在 `region_2` 到 `region_4`。
- 河道可见宽度、渡口位置、树林和土路走向来自 [岚溪谷地图定义](../../client/data/mvp/lanxi.json)。挪动河道时一起调整河道参数和地形高度。出征目的地、初始建筑与村落在 [对局配置](../../client/data/mvp/mission.json)。
- 运行时从实际保存的 Terrain3D 取高度。深水和陡坡写入通行网格，树与建筑单独登记占地。地图材质共用 [Terrain3D 资产表](../../client/scenes/maps/lanxi/surfaces.tres)。

[地形初始化脚本](../../tools/map/bake_lanxi.gd) 只生成缺少的区域资源，便于首次初始化。美术修改通过 Terrain3D 保存。

## 城内与战区的出入口

[对局配置](../../client/data/mvp/mission.json) 为每座城市配置战区位置及北、东、南、西四个方向的地形。每个方向同时生成城内侧和战区侧。道路生成成对的城门通路，陆军沿路走到入口后从同方向的另一侧出现。河道和山地同时修改两侧地形，陆军无法跨图。大地图上的城市使用提供的「城市.glb」减面资源，每座城市共用约 16.9 万三角面的模型。

| 城市 | 北 | 东 | 南 | 西 |
| --- | --- | --- | --- | --- |
| 石桥镇 | 山地 | 城门 | 城门 | 河道 |
| 北坪 | 城门 | 山地 | 河道 | 城门 |
| 东渡 | 城门 | 山地 | 城门 | 河道 |
| 松坳 | 城门 | 河道 | 城门 | 山地 |

右键道路上的门会指定对应方向。选中单位后也可以在战区主画面或小地图右键城市，单位会通过该城可通行的城门进入。战区开局可见己方城市，其余城市随探索显示。

## 开局选址

每局在四张城市地图上分别抽取县衙和牌楼的位置。两处中心相隔 39 至 72 格，候选地块留出矿点、出城口和河道。基础地面和周边树丛在载入时随选址调整。开局镜头、军士和民夫分别跟随各自的起点。城市地图为 128 × 128 格，按目前县衙 26 × 26 格的地块换算，全图面积约为 24.2 座县衙。原版测量见[城市地图与县衙占地](original-opening-audit.md#城市地图与县衙占地)。

## 县衙

县衙使用项目提供的高清底模重新减面。近景资源约 16.5 万三角面，保留原基础色、法线和金属度／粗糙度贴图。县衙地块为 26 × 26 格。开局镜头以县衙为中心，俯角 31°，相机方位 17°，县衙旋转 61°，主门朝画面左下。开局向外拉远可以查看整栋建筑和周边。

大门与门楼后口都是有实际开口的网格。行走面沿前阶、门楼和内阶连接内院，围墙与主厅仍会阻挡单位。院内通道保留县衙的建筑占地。可选一名军士右键内院，再右键前门外验证往返。[县衙模型](../../client/assets/buildings/county_office/county_office.glb) · [门洞与台阶配置](../../client/scripts/rts/map/rts_building_access.gd)

## 牌楼与人物遮挡

牌楼使用提供的高清 GLB，近景资源 87,000 三角面。主门朝画面左下，与县衙共用约 31° 的俯角，建筑占地 19 × 18 格。单位可从正门进入，墙与门柱阻挡通行。招募完成后民夫从室内出现，经过门洞走向集结点。选中牌楼后右键可设置集结点，地面显示金色标记。[牌楼模型](../../client/assets/buildings/recruitment_arch/recruitment_arch.glb)

建筑在 Forward+ 渲染路径为可见遮挡写入模板值。人物被建筑遮住的像素会以半透明方式再画一遍，露在外面的身体按原材质绘制。县衙、牌楼及可建造建筑共用这套逻辑，视野和战争迷雾仍控制人物是否可见。[遮挡材质](../../client/scenes/maps/character_behind_structure.gdshader)

## 当前素材来源

地面 PBR 贴图取自 Poly Haven，已打包为 Terrain3D 需要的贴图通道。草与石头使用简化模型，阔叶树临时用简化树干配叶片卡。文件在 `client/assets/environment/terrain/`。均来自 CC0 资产。[Grass Ground](https://polyhaven.com/a/grass_ground) · [Dirt](https://polyhaven.com/a/dirt) · [Forest Floor](https://polyhaven.com/a/forest_floor) · [Coast Sand Rocks 02](https://polyhaven.com/a/coast_sand_rocks_02) · [Island Tree 01](https://polyhaven.com/a/island_tree_01) · [Grass Medium 01](https://polyhaven.com/a/grass_medium_01) · [Rock Moss Set 02](https://polyhaven.com/a/rock_moss_set_02) · [许可](https://polyhaven.com/license)

[地图素材生成提示词](lanxi-map-prompts.md) 附文件命名、比例和接入位置。
