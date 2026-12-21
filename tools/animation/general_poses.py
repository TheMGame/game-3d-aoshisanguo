"""Directional idle labels and paired foot/mounted actions for the general rigs."""

# Eight directional idle drawings include different gestures and hold lengths.
IDLES = {
    "异人武将": [
        ("执杖示意", "upright"),
        ("举手招引", "tilt"),
        ("展臂待机", "wide"),
        ("抬杖示意", "high"),
        ("持杖静候", "upright"),
        ("扬手待机", "tilt"),
        ("向侧展杖", "wide"),
        ("收杖待机", "upright"),
    ],
    "攻击武将": [
        ("竖枪示意", "upright"),
        ("横枪戒备", "guard"),
        ("收枪待机", "tilt"),
        ("提枪待机", "high"),
        ("竖枪收势", "upright"),
        ("斜持长枪", "carry"),
        ("侧身持枪", "tilt"),
        ("低架长枪", "level"),
    ],
    "防御武将": [
        ("横刀待机", "guard"),
        ("竖刀长待机", "upright"),
        ("提刀长待机", "tilt"),
        ("架刀长待机", "high"),
        ("竖刀待机", "upright"),
        ("斜刀待机", "carry"),
        ("侧身持刀", "tilt"),
        ("平举收刀", "level"),
    ],
    # His sword is sheathed at rest. The free sleeve is keyed in strategist_motion.
    "智力武将": [
        ("佩剑待机", None),
        ("扶鞘静立", None),
        ("背身静立", None),
        ("侧身静立", None),
        ("提袖示意", None),
        ("扬袖起势", None),
        ("收袖于胸", None),
        ("侧身收袖", None),
    ],
}
SPECIALS = {
    "异人武将": [
        ("staff_invoke", "横杖上举"),
        ("mounted_staff_invoke", "骑姿横杖上举"),
        ("staff_sweep", "挥杖引势"),
        ("mounted_staff_sweep", "骑姿挥杖引势"),
        ("staff_salute", "俯身举杖"),
        ("mounted_staff_salute", "骑姿俯身举杖"),
    ],
    "攻击武将": [
        ("spear_lift", "俯身挑枪"),
        ("mounted_spear_lift", "骑姿挑枪"),
        ("spear_raise", "举枪收势"),
        ("mounted_spear_raise", "骑姿举枪收势"),
    ],
    "防御武将": [("blade_raise", "高举长刀"), ("mounted_blade_raise", "骑姿举刀")],
    "智力武将": [("sword_raise", "举剑过顶"), ("mounted_sword_raise", "骑姿举剑")],
}
