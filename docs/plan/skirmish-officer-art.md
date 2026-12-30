# 遭遇战人物肖像

使用内置 imagegen 工具，按人物分组编写 8 份画稿提示词。每张原画五列四行，按行优先编号，末张只收前 17 格。根据各张实际边界取中心 208×330 区域，略去格间边缘。原画为本项目新作。服饰、年龄和神情为演绎，组号来自人物表。多名人物可共用同一幅画。

[人物索引](../../client/data/mvp/officer_portraits.json) · [成品](../../client/ui/assets/officers/) · [取图规则](../../client/ui/rts/officer_portraits.gd)

## 画稿 1

- [000](../../client/ui/assets/officers/p000.png)　曹昂
- [001](../../client/ui/assets/officers/p001.png)　张范
- [002](../../client/ui/assets/officers/p002.png)　曹纯、张南
- [003](../../client/ui/assets/officers/p003.png)　曹丕
- [004](../../client/ui/assets/officers/p004.png)　王濬
- [005](../../client/ui/assets/officers/p005.png)　曹睿
- [006](../../client/ui/assets/officers/p006.png)　曹休
- [007](../../client/ui/assets/officers/p007.png)　程普
- [008](../../client/ui/assets/officers/p008.png)　程昱
- [009](../../client/ui/assets/officers/p009.png)　陈纪、张鲁、陈矫、桓阶、陈群
- [010](../../client/ui/assets/officers/p010.png)　邓艾
- [011](../../client/ui/assets/officers/p011.png)　邓忠、赵融
- [012](../../client/ui/assets/officers/p012.png)　典韦
- [013](../../client/ui/assets/officers/p013.png)　丁奉
- [014](../../client/ui/assets/officers/p014.png)　董卓
- [015](../../client/ui/assets/officers/p015.png)　臧霸、樊稠
- [016](../../client/ui/assets/officers/p016.png)　樊稠、成宜、樊建、朱治
- [017](../../client/ui/assets/officers/p017.png)　李堪
- [018](../../client/ui/assets/officers/p018.png)　甘宁
- [019](../../client/ui/assets/officers/p019.png)　高干、高沛

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — young blue cap noble, grey scholar, iron tiger cavalryman, haughty slim royal prince, southern sailor general
Row 2 — jade crown ruler, youthful armoured man, veteran red plume general, long white-bearded black hat sage, mustached minister
Row 3 — shrewd mature blue-caped commander, serious spearman, very burly bald black bearded bodyguard, square-jawed old infantry veteran, obese bearded luxurious tyrant
Row 4 — tanned bandit, red tassel helmet, broad chin officer, flamboyant young pirate with bright scarf, scowling dark bronze helmet
```

## 画稿 2

- [020](../../client/ui/assets/officers/p020.png)　高览、杨秋
- [021](../../client/ui/assets/officers/p021.png)　关兴
- [022](../../client/ui/assets/officers/p022.png)　关羽
- [023](../../client/ui/assets/officers/p023.png)　郭嘉、阎温
- [024](../../client/ui/assets/officers/p024.png)　法正、郭图
- [025](../../client/ui/assets/officers/p025.png)　韩当
- [026](../../client/ui/assets/officers/p026.png)　韩浩
- [027](../../client/ui/assets/officers/p027.png)　淳于丹
- [028](../../client/ui/assets/officers/p028.png)　汉献帝
- [029](../../client/ui/assets/officers/p029.png)　韩玄
- [030](../../client/ui/assets/officers/p030.png)　韩暹、任峻
- [031](../../client/ui/assets/officers/p031.png)　郝昭、吴班
- [032](../../client/ui/assets/officers/p032.png)　黄盖
- [033](../../client/ui/assets/officers/p033.png)　黄忠
- [034](../../client/ui/assets/officers/p034.png)　陈骞、华歆、孙该
- [035](../../client/ui/assets/officers/p035.png)　胡奋、马玩
- [036](../../client/ui/assets/officers/p036.png)　胡才、张横
- [037](../../client/ui/assets/officers/p037.png)　胡烈、梁兴
- [038](../../client/ui/assets/officers/p038.png)　贾逵、王昶、郑浑、温恢
- [039](../../client/ui/assets/officers/p039.png)　张卫

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — red leather helm, young green turban general, red-faced Guan Yu long flowing black beard green cap, youthful pale brilliant scholar grey hat slight moustache, calculating scholar brown hat
Row 2 — weathered navy officer, scarred foot commander, stern small-moustache helmeted soldier, young emperor beaded ceremonial crown, elderly noble purple
Row 3 — yellow head wrap, armoured gate defender, elder bald veteran with white beard, elderly white-bearded archer commander plumed helm, serious court official
Row 4 — tan cheek guards, scarlet head wrap, brigand with braided beard and helmet, scholarly magistrate, grey-armored guardsman
```

## 画稿 3

- [040](../../client/ui/assets/officers/p040.png)　杨昂
- [041](../../client/ui/assets/officers/p041.png)　姜维
- [042](../../client/ui/assets/officers/p042.png)　简雍、陆绩
- [043](../../client/ui/assets/officers/p043.png)　张绍、赵俨
- [044](../../client/ui/assets/officers/p044.png)　贾诩、杨峻
- [045](../../client/ui/assets/officers/p045.png)　徐弈
- [046](../../client/ui/assets/officers/p046.png)　廖化
- [047](../../client/ui/assets/officers/p047.png)　侯选
- [048](../../client/ui/assets/officers/p048.png)　韩遂、凌统
- [049](../../client/ui/assets/officers/p049.png)　刘禅、刘琮
- [050](../../client/ui/assets/officers/p050.png)　刘封
- [051](../../client/ui/assets/officers/p051.png)　夏侯尚、刘琦
- [052](../../client/ui/assets/officers/p052.png)　刘晔、王甫
- [053](../../client/ui/assets/officers/p053.png)　刘璋
- [054](../../client/ui/assets/officers/p054.png)　吕布
- [055](../../client/ui/assets/officers/p055.png)　马岱、唐彬、蒋钦、吕旷、张济
- [056](../../client/ui/assets/officers/p056.png)　吕蒙
- [057](../../client/ui/assets/officers/p057.png)　吕虔、杨任
- [058](../../client/ui/assets/officers/p058.png)　鲁肃、顾雍、梁习、刘馥
- [059](../../client/ui/assets/officers/p059.png)　吕翔

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — angular helmeted man, talented young heroic lancer, relaxed mature scholar, scholar with light grey headwrap, wily old strategist narrow eyes black cap
Row 2 — thoughtful scribe, veteran green officer, rugged horseman, middle-aged armored commander, round plump young princely man
Row 3 — furious young swordsman, blue silk shoulder guard aristocrat, solemn red-robed adviser, timid wealthy ruler purple robe, superb proud athletic young Lu Bu ornate golden helmet with twin tall thin pheasant feathers
Row 4 — western silver helmet, scholarly warrior red scarf, narrow faced red armour, calm advisor pale robes with beard, dark iron scale captain
```

## 画稿 4

- [060](../../client/ui/assets/officers/p060.png)　陆逊
- [061](../../client/ui/assets/officers/p061.png)　马超
- [062](../../client/ui/assets/officers/p062.png)　满宠
- [063](../../client/ui/assets/officers/p063.png)　糜芳
- [064](../../client/ui/assets/officers/p064.png)　糜竺
- [065](../../client/ui/assets/officers/p065.png)　牛金
- [066](../../client/ui/assets/officers/p066.png)　庞统、薛综
- [067](../../client/ui/assets/officers/p067.png)　潘璋、纪灵
- [068](../../client/ui/assets/officers/p068.png)　傅彤
- [069](../../client/ui/assets/officers/p069.png)　陈式、全琮、陈兰、陈横、张任
- [070](../../client/ui/assets/officers/p070.png)　审配、步骘
- [071](../../client/ui/assets/officers/p071.png)　张英
- [072](../../client/ui/assets/officers/p072.png)　司马懿
- [073](../../client/ui/assets/officers/p073.png)　司马昭、薛礼
- [074](../../client/ui/assets/officers/p074.png)　宋宪、李暹、杜袭
- [075](../../client/ui/assets/officers/p075.png)　孙桓、孙策
- [076](../../client/ui/assets/officers/p076.png)　王朗、钟离牧
- [077](../../client/ui/assets/officers/p077.png)　马良、朱光、尹默
- [078](../../client/ui/assets/officers/p078.png)　刘度
- [079](../../client/ui/assets/officers/p079.png)　伍延

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — young refined red-cloaked commander Lu Xun, young handsome silver-armored horse leader white plume, clever stern middle-aged court advisor, nervous noble, rich velvet-robed court official
Row 2 — bold swarthy man with red helmet, eccentric disheveled sage with thick brows pointed cap, veteran purple cloak in iron scales, loyal spear general, scarred old officer
Row 3 — grim black-robed official, bright plumed captain, aged scheming Sima Yi dark blue silk cap and graying goatee, cool ambitious young royal in blue, bandit armoured warden
Row 4 — young Sun Ce bronze armour vermilion cloak topknot, very old official in black hat, young scholar with white eyebrows, broad courtier in maroon robe, captain with iron spiked helm
```

## 画稿 5

- [080](../../client/ui/assets/officers/p080.png)　孟达、王方
- [081](../../client/ui/assets/officers/p081.png)　王浑、陈孙、胡车儿、马忠
- [082](../../client/ui/assets/officers/p082.png)　王平、雷薄、桥蕤、蔡瑁
- [083](../../client/ui/assets/officers/p083.png)　蒋琬、刘繇、赵达
- [084](../../client/ui/assets/officers/p084.png)　王戎、韩忠、冯习
- [085](../../client/ui/assets/officers/p085.png)　王双、傅佥、吕常
- [086](../../client/ui/assets/officers/p086.png)　金旋
- [087](../../client/ui/assets/officers/p087.png)　曹彰、王植、卫瓘、张勋
- [088](../../client/ui/assets/officers/p088.png)　张允、吕建
- [089](../../client/ui/assets/officers/p089.png)　王基、魏延
- [090](../../client/ui/assets/officers/p090.png)　文丑
- [091](../../client/ui/assets/officers/p091.png)　诸葛诞、文聘
- [092](../../client/ui/assets/officers/p092.png)　文钦
- [093](../../client/ui/assets/officers/p093.png)　张先、太史慈、吴兰
- [094](../../client/ui/assets/officers/p094.png)　吴懿
- [095](../../client/ui/assets/officers/p095.png)　夏侯恩
- [096](../../client/ui/assets/officers/p096.png)　刘勋、臧洪、苏林
- [097](../../client/ui/assets/officers/p097.png)　许褚
- [098](../../client/ui/assets/officers/p098.png)　徐晃
- [099](../../client/ui/assets/officers/p099.png)　荀攸、徐宣、张温

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — bearded green scale officer, narrow eyes head guard, sturdy blue helmet general, bespectacled-free learned governor, broad golden shoulder guards
Row 2 — giant iron helm rugged warrior, suspicious tall civil noble, golden-bearded young warrior, thin southern captain, angry red-caped warlord
Row 3 — crescent helm strongman, cautious officer beard, ambitious dark eyebrows veteran, decorated marksman, blue-plumed soldier
Row 4 — youthful topknot sword guard, long-faced high minister, powerful thick-set intimidating Xu Chu, white headcloth wrapped general, quiet deep-blue scholar
```

## 画稿 6

- [100](../../client/ui/assets/officers/p100.png)　梁刚、徐盛、高顺
- [101](../../client/ui/assets/officers/p101.png)　吕凯
- [102](../../client/ui/assets/officers/p102.png)　许攸、李恢
- [103](../../client/ui/assets/officers/p103.png)　杨奉、韩福、于诠、陈应
- [104](../../client/ui/assets/officers/p104.png)　颜良
- [105](../../client/ui/assets/officers/p105.png)　刘桢、孟光
- [106](../../client/ui/assets/officers/p106.png)　严颜、全端
- [107](../../client/ui/assets/officers/p107.png)　严政、周昕、黄权、费诗
- [108](../../client/ui/assets/officers/p108.png)　伊籍、骆统
- [109](../../client/ui/assets/officers/p109.png)　袁尚
- [110](../../client/ui/assets/officers/p110.png)　袁术、徐商
- [111](../../client/ui/assets/officers/p111.png)　李丰、史涣、袁谭
- [112](../../client/ui/assets/officers/p112.png)　袁熙、鲍隆
- [113](../../client/ui/assets/officers/p113.png)　乐琳
- [114](../../client/ui/assets/officers/p114.png)　邓飏、虞翻、谯周
- [115](../../client/ui/assets/officers/p115.png)　田续
- [116](../../client/ui/assets/officers/p116.png)　赵弘
- [117](../../client/ui/assets/officers/p117.png)　张苞
- [118](../../client/ui/assets/officers/p118.png)　张飞
- [119](../../client/ui/assets/officers/p119.png)　张郃、冷苞

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — stoic lamellar officer, young court clerk, sly unkempt scholar, rough yellow scarf, bearded northern general in gold helmet
Row 2 — tall black scholar hat, white moustached veteran warrior, bespectacled-free elderly magistrate, young court scholar, elegant armored prince
Row 3 — pompous noble gold scale shoulders and mustache, midlife impassive helmeted captain, blue cheekguards cavalryman, wavy beard helmet, dignified grey official with scroll cap
Row 4 — steel commander, gold headscarf rebel, wild-haired young warrior, thunderous Zhang Fei black bushy beard dark face fierce eyebrows black iron headband, agile purple armored lancer
```

## 画稿 7

- [120](../../client/ui/assets/officers/p120.png)　张虎、全怿
- [121](../../client/ui/assets/officers/p121.png)　张济、严白虎
- [122](../../client/ui/assets/officers/p122.png)　杜预、张辽
- [123](../../client/ui/assets/officers/p123.png)　张翼、傅士仁、邓龙
- [124](../../client/ui/assets/officers/p124.png)　张嶷、袁绍、陈就
- [125](../../client/ui/assets/officers/p125.png)　张昭
- [126](../../client/ui/assets/officers/p126.png)　赵累、陶濬、何夔、向朗
- [127](../../client/ui/assets/officers/p127.png)　赵云
- [128](../../client/ui/assets/officers/p128.png)　钟会
- [129](../../client/ui/assets/officers/p129.png)　程银、周仓、郝萌
- [130](../../client/ui/assets/officers/p130.png)　周泰
- [131](../../client/ui/assets/officers/p131.png)　州泰、黄祖、朱然
- [132](../../client/ui/assets/officers/p132.png)　周瑜
- [133](../../client/ui/assets/officers/p133.png)　诸葛亮
- [134](../../client/ui/assets/officers/p134.png)　诸葛尚、关平
- [135](../../client/ui/assets/officers/p135.png)　诸葛瞻
- [136](../../client/ui/assets/officers/p136.png)　朱桓、张闿、朱绩
- [137](../../client/ui/assets/officers/p137.png)　乐就、朱灵、宗预
- [138](../../client/ui/assets/officers/p138.png)　雷叙、朱异、董袭、魏续
- [139](../../client/ui/assets/officers/p139.png)　孙乾、周鲂、费观、龚景、陈宫、寥立、滕胤

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — green-scarfed warrior, rugged small-bearded captain, handsome veteran with tall winged helm and red cloak, angular red metal cheekguards, regal northern golden general
Row 2 — elder statesman Zhang Zhao dark tall square court hat rust-red silk robes long thin grey goatee, modest grey haired minister, heroic clean-shaven young Zhao Yun white silver dragon helm blue accents, cool young silver blue scholar, dark bushy-bearded warrior
Row 3 — scarred red-helmet bodyguard, narrow-eyed elder captain, refined youthful Zhou Yu red silk armour handsome topknot, wise Zhuge Liang white scholar headwrap thin long dark beard and white feather fan edge, youthful green-armour soldier
Row 4 — heroic blue breastplate commander, guard with tied crimson bandanna, scarred dark iron chin guard, yellow-plumed fighter, bearded calm scholar in dark silk
```

## 画稿 8

- [140](../../client/ui/assets/officers/p140.png)　皇甫嵩、逄纪、霍峻、何晏、令狐愚
- [141](../../client/ui/assets/officers/p141.png)　辛毗、陈登、向宠、李严
- [142](../../client/ui/assets/officers/p142.png)　张绣、张悌、赵范、王象、刘琰、裴玄
- [143](../../client/ui/assets/officers/p143.png)　杨柏、辛评
- [144](../../client/ui/assets/officers/p144.png)　诸葛靓、朱儁、阎圃、蒋济、杜微、杨洪
- [145](../../client/ui/assets/officers/p145.png)　陶谦、程畿、周群、朱据
- [146](../../client/ui/assets/officers/p146.png)　沈莹、吕乂、裴潜、刘惇
- [147](../../client/ui/assets/officers/p147.png)　孙仲、孔融、陈震、陆凯
- [148](../../client/ui/assets/officers/p148.png)　刘贤、巩志
- [149](../../client/ui/assets/officers/p149.png)　文鸯、诸葛恪
- [150](../../client/ui/assets/officers/p150.png)　刘璝
- [151](../../client/ui/assets/officers/p151.png)　郭汜、侯成、邢道荣
- [152](../../client/ui/assets/officers/p152.png)　陆景
- [153](../../client/ui/assets/officers/p153.png)　淳于琼、陈容、雷铜
- [154](../../client/ui/assets/officers/p154.png)　庞得、曹真、庞德
- [155](../../client/ui/assets/officers/p155.png)　李乐、卢植、公孙瓒
- [156](../../client/ui/assets/officers/p156.png)　郭淮、王琰、杨怀

```text
Use case: stylized-concept. Deliver ONE tightly tiled RPG character portrait atlas for an original historical Chinese strategy game. Portrait oriented 4:5 canvas, exact grid 5 equal columns across and 4 equal rows down = TWENTY different individual rectangular portraits. NO gutters margins frames dividers lines labels letters text numbers logos. Every portrait tile taller than wide, full bleed. Align edges precisely on 20% x and 25% y grid. Consistent medium-close bust, centered one male Chinese adult in each tile, all faces equally large, from upper chest to just above headdress, keep eye line at about 42% of each tile, no clipped foreheads, same simple dark warm umber parchment backdrop everywhere. Authentic Eastern Han dynasty. Original hand painted period historical illustration, slightly angular naturalistic faces, confident textured gouache, bold light and shade, strong silhouettes, warm golden key light from upper left. Rich restrained deep vermilion, indigo, malachite, aged bronze. Faces should read at tiny UI scale. Unique expressions, facial structures, facial hair, headdresses, varied 3/4 angles. No modern or western things. No fantastical ornaments. Each row follows the list, five individuals left to right, no text.
Row 1 — elder bronze ceremonial warrior-statesman, blue turban minister, long-haired young scholarly adviser, high-ranking official with beard, square jawed scholar in tan headcloth
Row 2 — aging white-bearded governor, loyal mature scribe, cultured black hat court dignitary, red light mail officer, young fearless white tassel helmet
Row 3 — mustached armour commander, weathered brutal bodyguard with topknot, lean bronze general, dark graying beard archer, distinguished white helmet officer
Row 4 — pale-cloaked cavalry general, old regal bronze helmet commander, noble warrior in red and black, scholar in cream hat, sunburnt warrior in bronze
```
