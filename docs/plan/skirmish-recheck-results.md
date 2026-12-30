# 遭遇战第二轮复查

本次以工作区中原有的遭遇战代码为起点，核对本机研究库 `dt-5f31d5ac6080a546` 的程序、人物表、地图和用户给出的张昭截图。下列地址均指向 `angr_result/dragonthrone-text.asm`。验收运行使用 Godot 4.7，存档使用独立测试目录。

## 16 项核查结果

| 编号 | 已调整的行为 | 程序依据与测试 |
| --- | --- | --- |
| 1 | 修复后经过 30 至 39 个日界恢复残像。保存剩余天数，旧档已有修复按 30 天迁移 | `479DD9`、`47B740`。[计时边界和旧档](../../client/test/statue_repair_test.gd) |
| 2 | 拾取与修复分开下令，最多携带三个，修复一座消耗一个，城内外可分开指定目标 | `442100`、`442290`、`4423EF`。[实际右键、跨图与读档](../../client/test/statue_trip_test.gd) |
| 3 | 重复右键同一残像保留负载和当前路线，步行、等候保留负载，撤出、阵亡或转工时就地掉落 | `444060`。[指令与归属](../../client/scripts/rts/economy/statue_repair.gd) |
| 4 | 民夫走近后下蹲、双手托起、负重走、举起交付，备用佛头由肩侧收入背篓。负重任务减一档步速 | `444420`。[手臂、手掌和背篓](../../client/scripts/rts/units/stone_porter.gd)。动作姿势按三维模型制作 |
| 5 | Shift 可排入移动、多个拾取和多座修复，排队时也检查数量上限 | [右键入口](../../client/ui/rts/multi03_ui.gd)与[队列测试](../../client/test/statue_repair_test.gd) |
| 6 | 缺武将候选补 666 金，另一个独立档位仍发 888 金 | `47B3FB`、`47B684`。[逐档奖励](../../client/test/statue_rewards_test.gd) |
| 7 | 战斗面板与详情页按状态修正攻击上下限，悬停可看基础值。勇武等增减益在状态消失后恢复 | `5E9170`、`5E9180`。[战斗读数](../../client/test/skirmish_orders_test.gd) |
| 8 | 修正刀兵、枪兵对骑手和马的分摊。甲后 20 点伤害时普通刀兵对马 20、对人 1，普通枪兵各 10 | `5ED75C`、`61BD70`。[马棚和骑乘](../../client/test/stable_test.gd) |
| 9 | 斧头兵对弓兵和弩兵跳过护甲，仍结算坐骑和护盾 | `5EC7C5`。[精锐战斗](../../client/test/elite_combat_test.gd) |
| 10 | 反目等原因导致非敌对击杀时，军士杀兵得 3 经验，军士杀将、武将杀将士得 1 经验 | `5ED16A`、`60298A`。[战斗成长](../../client/test/combat_progress_test.gd) |
| 11 | 武将、军士支持巡逻、Shift 追加路点、接敌后继续和存读档 | `5C9420`、`5BFB4B`、`5C8611`。[巡逻与器械姿态](../../client/test/skirmish_patrol_test.gd) |
| 12 | 弩车、投石车和霹雳车支持单选或多选切换四种姿态，驻地与姿态随存档保留 | `49CE84`、`49CF80`。[操作与边界](skirmish-patrol.md) |
| 13 | 电脑失去出生城后，剩余城市和村庄的税收仍进入当前主城 | `4607A0`、`45C390`。[经济专项](../../client/test/skirmish_economy_test.gd) |
| 14 | 电脑城税保留双倍，村税按普通倍率发放 | `429FB0`。[城市和村庄](skirmish-factions.md) |
| 15 | 高禖恢复本城己方民夫，以及本势力军士和武将的生命 | `424685`。[祭祀](../rts-reference/temple.md) |
| 16 | 商队可访问电脑市场。市场易主保留访问状态，原主订单不会随建筑转交。旧档保留既有目标编号 | `471BA0`、`4775C0`。[商队](../rts-reference/market.md) |

## 复查时另查明的规则

- [佛像与佛头](../rts-reference/statue-repair.md)按分区在野外散落，保留地图原有物件。每月第二周检查补充。修复接触当步结算，无额外两秒工期。电脑主动搜索岗位上限默认为零。三维拾取动画占用约 1.06 秒。
- [奖励与运输](../rts-reference/statue-pack-horses.md)校正了载货马、军士和马匹数量。货马跟随民夫返回牌楼交货。辎重车按科技上限装满粮酒。第 14 档领到武将后重抽客栈，不缩短其他人的等待周数。
- [武将技能](skirmish-skills.md)补齐骑乘与步行的施法动作、法杖三种起手和读档。动作时点采用项目四类骨架。单选、客栈、封赏和太庙使用[321 名人物的 157 组原创肖像](skirmish-officer-art.md)。多选仍用职业图。点头像或「查看」可见七行详情，悬停最后一行可看所有已解锁技能。
- [电脑编队](skirmish-military-extensions.md)按周选将、凑齐至少五名候编军士，优先投石车再选弩车。归队按兵种、日周时段和跨图或格距超过 12 判定。玩家队伍仍采用项目原有的 3 个世界单位近距跟随。
- [电脑生产](skirmish-factions.md)从当地库存、科技、劳力和岸线条件开始排产，远程器械可随军。双份费用预检、每城保有一台远攻器械和一艘船属于项目策略。尚未实现电脑自主组织渡河或买卖商品。
- [外交](skirmish-diplomacy.md)按程序每周重置出使资格，普通使者延时到达，保存在途记录。补齐好感、离间、进贡、派出编队援军和全员互盟共胜。手册写每月一次，与程序冲突。议和、索贡、求援和兼并的电脑阈值及出使偏好仍采用项目规则。
- [通航](skirmish-patrol.md)在全部 15 张战区逐格核对。393216 格中 46409 个水格同时带有两种水域标记，单独带一种的格数为零。未人为划出浅水区。草船、楼船载员上限维持 10、23。

## 实机与回归范围

- 佛像专项 60/60，城内外往返 9/9，两者在普通地表和立体地表各通过一次。奖励 40/40，货马 23/23。测试用例包括起身时存档、满载读档、到期再修、双马过门、途中更换领队和到库只入账一次。
- [全图校验](../../client/test/statue_maps_test.gd)固定种子 794，按地图开满城和电脑。每图分别打开与关闭佛像，共 30 次加载。72 个新增野外佛头，392 条城口至佛头的路径均可达。跨图实走使用争雄岁月，其他地图以可达性校验为准。
- 在 1440×900 和 800×600 检查张昭详情，1440×810 录制连续拾取两个佛头再交付一个的操作。为显示手部动作，录制时将地面佛头定点放到民夫附近。正常开局由地图和分区决定位置。
- 双城固定外交测试在第 64 日结算。八城测试到第 32 日，通过第 16、28、32 日的存读档。尚未对每张地图跑到终局，也没有原版全程逐步的随机数和动作对照。

在项目根目录以 Godot 4.7 运行专项检查。

```powershell
foreach ($suite in 'statue_repair','statue_trip','statue_rewards','pack_horses','statue_maps','relic_regions',
        'skirmish_orders','combat_progress','stable','elite_combat','skirmish_patrol','skirmish_economy',
        'skirmish_industry','military_ai','skirmish_titles','skill_control','skirmish_diplomacy',
        'skirmish_endgame','skirmish_long') {
    godot --headless --path client --script "res://test/${suite}_test.gd"
    if ($LASTEXITCODE -ne 0) { throw $suite }
}
```
