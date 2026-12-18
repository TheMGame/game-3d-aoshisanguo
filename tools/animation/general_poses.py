"""Native general poses, keyed in the order of the original directional sprite sheets."""

from dataclasses import replace
from math import cos, pi, sin

from archer_native import Pose, at_walk, leaning_back, mounted_pose

# Each key specifies right-palm position (left, up, forward), yaw and elevation.
GRIPS = {
    "upright": (-0.26, 1.03, 0.22, 18, 84),
    "tilt": (-0.27, 1.10, 0.25, 34, 53),
    "guard": (-0.24, 1.14, 0.26, 64, 16),
    "carry": (-0.26, 1.04, 0.22, 41, 32),
    "coil": (-0.38, 1.19, 0.10, 74, 2),
    "level": (-0.18, 1.21, 0.34, 42, 3),
    "extend": (-0.11, 1.17, 0.42, 25, -4),
    "low": (-0.12, 0.98, 0.37, 38, -23),
    "high": (-0.32, 1.46, 0.24, 52, 71),
    "wide": (-0.23, 1.37, 0.37, 66, 52),
    "over": (-0.30, 1.51, 0.22, -28, 110),
    "lift": (-0.22, 1.55, 0.24, 21, 84),
    "rest_sword": (-0.29, 0.94, 0.18, 23, 18),
    "sword_guard": (-0.22, 1.16, 0.26, 48, 54),
    "sword_side": (-0.37, 1.28, 0.16, -71, 27),
    "sword_point": (-0.24, 1.26, 0.42, 9, 9),
}
# Entry for each unique PNG. Source repeats and delays are applied by the baker.
SEQUENCES = {
    "异人武将": {
        "attack": "upright over extend low tilt",
        "mounted_attack": "upright over coil extend tilt",
        "staff_invoke": "tilt guard low wide high lift",
        "mounted_staff_invoke": "upright high lift over wide tilt",
        "staff_sweep": "upright tilt high wide low lift",
        "mounted_staff_sweep": "tilt guard wide over high lift",
        "staff_salute": "lift high guard low upright lift",
        "mounted_staff_salute": "lift high guard low upright lift",
    },
    "攻击武将": {
        "attack": "coil upright extend level low",
        "mounted_attack": "guard coil extend low level guard",
        "spear_lift": "upright tilt low wide",
        "mounted_spear_lift": "upright tilt level wide",
        "spear_raise": "upright high lift over upright upright",
        "mounted_spear_raise": "upright high lift over upright upright",
    },
    "防御武将": {
        "attack": "upright coil guard wide level low low",
        "mounted_attack": "tilt wide high level low",
        "blade_raise": "upright high lift",
        "mounted_blade_raise": "upright high lift",
    },
    "智力武将": {
        "attack": "sword_guard high sword_side over sword_guard sword_point low",
        "mounted_attack": "sword_guard upright over low sword_point sword_guard",
        "sword_raise": "rest_sword sword_guard lift",
        "mounted_sword_raise": "rest_sword sword_guard lift",
    },
}
# Eight directional idle drawings include different gestures and hold lengths.
IDLES = {
    "异人武将": [
        ("执杖示意", "upright"), ("举手招引", "tilt"), ("展臂待机", "wide"), ("抬杖示意", "high"),
        ("持杖静候", "upright"), ("扬手待机", "tilt"), ("向侧展杖", "wide"), ("收杖待机", "upright"),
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
    "智力武将": [
        ("执剑待机", "rest_sword"),
        ("垂剑静立", "rest_sword"),
        ("侧持静立", "sword_side"),
        ("持剑静立", "sword_guard"),
        ("抬剑待机", "sword_guard"),
        ("拱手起势", "upright"),
        ("胸前收势", "sword_guard"),
        ("侧身收势", "tilt"),
    ],
}
SPECIALS = {
    "异人武将": [
        ("staff_invoke", "横杖上举"), ("mounted_staff_invoke", "骑姿横杖上举"),
        ("staff_sweep", "挥杖引势"), ("mounted_staff_sweep", "骑姿挥杖引势"),
        ("staff_salute", "俯身举杖"), ("mounted_staff_salute", "骑姿俯身举杖"),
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


def general_pose(unit, action, i, count):
    source = unit.source
    mounted = action.startswith("mounted")
    body = mounted_pose() if mounted else Pose()
    phase = i / max(1, count - 1)
    pulse = sin(pi * phase)
    loose = (0.31, 0.96, 0.16)
    relaxation = 0.0
    turn, lean = -6, 3
    if action in SEQUENCES[source]:
        keys = SEQUENCES[source][action].split()
        if len(keys) != count:
            raise ValueError(f"{source} {action}: {len(keys)} poses for {count} drawings")
        key = GRIPS[keys[i]]
        thrust = keys[i] in ("extend", "level", "sword_point", "low")
        turn = -18 + 34 * phase if action.endswith("attack") else -8 + 13 * pulse
        lean = (7 if mounted else 13) if thrust else 2 - 4 * pulse
        if not mounted:
            body = replace(
                body,
                hips=(0.02 * pulse, 0.848 - 0.065 * pulse, 0.052 * pulse),
                left_foot=(0.19, 0.09, 0.21),
                right_foot=(-0.19, 0.09, -0.16),
            )
        loose = (0.36, 1.10 + 0.16 * pulse, 0.16 - 0.19 * pulse)
        if unit.primary == "sword" and action.endswith("attack") and not mounted:
            relaxation = 0.75
        if action.endswith("spear_raise"):
            loose = (0.36 + 0.05 * pulse, 1.04, 0.24)
    elif action == "hit":
        body = leaning_back()
        key = GRIPS["over" if unit.primary == "sword" else "high"]
        loose = (0.39, 1.36, 0.08)
        turn, lean = -15, -33
    elif action == "walk":
        body = at_walk(i)
        swing = cos((i - 2) * pi / 4)
        x, y, z, h, e = GRIPS[{"spear": "tilt", "guandao": "guard", "sword": "rest_sword", "staff": "upright"}[unit.primary]]
        key = (x, y + 0.018 * cos(i * pi / 2), z + 0.06 * swing, h + 4 * swing, e + 4 * swing)
        loose = (0.32, 0.93, 0.09 - 0.12 * swing)
        relaxation = 1.0
        turn, lean = body.turn, body.lean
    elif mounted:
        key = GRIPS[{"spear": "tilt", "guandao": "guard", "sword": "rest_sword", "staff": "upright"}[unit.primary]]
        loose = (0.20, 1.12, 0.28)
    else:
        group = 17 if action == "idle" else int(action.removeprefix("idle_alt"))
        _, grip = IDLES[source][group - 17]
        x, y, z, h, e = GRIPS[grip]
        wave = (1 - cos(2 * pi * i / count)) * 0.5
        key = (x, y + 0.065 * wave, z + 0.035 * wave, h + 8 * wave, e + 8 * wave)
        if source == "智力武将" and group >= 22:
            loose = (0.22, 1.28 + 0.08 * wave, 0.29)
            relaxation = 1 - wave
        elif source == "异人武将" or (source == "攻击武将" and group in (17, 21)):
            loose = (0.31, 1.11 + 0.27 * wave, 0.16 + 0.13 * wave)
            relaxation = 1 - wave
        else:
            relaxation = 1.0
        turn += 7 * wave
    if unit.primary == "staff":
        # The mystic holds the staff on his left and gestures with his right.
        x, y, z, yaw, elevation = key
        key = (-x, y, z, -yaw, elevation)
        loose = (-loose[0], loose[1], loose[2])
        if action.endswith("staff_salute"):
            lean += 32 * pulse
        if action.endswith(("staff_invoke", "staff_sweep")):
            loose = (-0.33 - 0.10 * pulse, 1.13 + 0.29 * pulse, 0.25)
    if mounted:
        x, y, z, h, e = key
        key = (x, min(1.61, y + 0.09), z, h, e)
    if not mounted and action != "hit":
        # The general meshes have a higher pelvis than the infantry skeleton used for the step cycle.
        body = replace(body, hips=(body.hips[0], body.hips[1] + 0.060, body.hips[2]))
        key = (key[0], key[1] + 0.045, *key[2:])
        loose = (loose[0], loose[1] + 0.045, loose[2])
    return (
        replace(body, turn=turn, lean=lean, arrow=False, heading=0, bank=40, carry_phase=None),
        key,
        (*loose, 0, 0),
        relaxation,
    )
