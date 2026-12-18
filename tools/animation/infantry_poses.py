"""Weapon poses for the five infantry sprite sets. Coordinates are left, up, forward in metres.

Each grip key gives a point on the handle, followed by the heading and elevation
of the weapon. Both hands on a long weapon are solved against the same shaft.
"""

from dataclasses import dataclass, replace
from math import cos, pi, sin

from general_poses import IDLES, general_pose
from archer_native import Pose, at_walk, leaning_back, mounted_pose


@dataclass(frozen=True)
class Unit:
    source: str
    corpse: int
    primary: str
    secondary: str
    attack: str
    alternate_idles: tuple = ()
    primary_side: str = "Right"

    @property
    def support_side(self):
        return "Right" if self.primary_side == "Left" else "Left"

    def weapon_side(self, name):
        return self.primary_side if name == self.primary else self.support_side


UNITS = {
    "mystic": Unit("异人武将", 71, "staff", "", "横杖前击", tuple(range(18, 25)), primary_side="Left"),
    "warrior": Unit("攻击武将", 115, "spear", "", "长枪突刺", tuple(range(18, 25))),
    "defender": Unit("防御武将", 28, "guandao", "", "长刀劈斩", tuple(range(18, 25))),
    "strategist": Unit("智力武将", 75, "sword", "", "挥剑进击", tuple(range(18, 25))),
    "crossbowman": Unit("弩兵", 119, "crossbow", "", "举弩射击", (18,)),
    "spearman": Unit("枪兵", 20, "halberd", "", "挺枪突刺"),
    "gold_spearman": Unit("金枪兵", 123, "spear", "shield", "持盾突刺", (18, 22)),
    "swordsman": Unit("刀兵", 8, "saber", "shield", "举盾劈刀", (18,)),
    "axeman": Unit("斧头兵", 111, "axe_1", "axe_2", "双斧连劈", tuple(range(18, 25))),
}

IDLE_LABELS = {
    "crossbow": {18: "托弩待机"},
    "spear": {18: "竖枪待机（长）", 22: "竖枪待机（短）"},
    "saber": {18: "横刀待机"},
    "axe_1": {
        18: "胸前持斧",
        19: "双臂举斧",
        20: "横架双斧",
        21: "肩侧持斧",
        22: "交替扬斧",
        23: "双斧垂持",
        24: "侧展双斧",
    },
}


def axe_idle(group, wave, lift):
    """The eight idle drawings include different gestures as well as different facings."""
    if group == 19:
        return (
            (-0.44, 1.17 + 0.32 * lift, 0.12, -66, 25 + 56 * lift),
            (0.44, 1.17 + 0.32 * lift, 0.12, 66, 25 + 56 * lift),
        )
    if group == 21:
        return ((-0.32, 1.44 + 0.025 * wave, 0.04, -86, 25), (0.31, 0.94 + 0.04 * lift, 0.15, 18, 27))
    if group == 22:
        return (
            (-0.32, 1.17 + 0.25 * lift, 0.15, -64, 35 + 33 * lift),
            (0.32, 1.40 - 0.23 * lift, 0.14, 49, 62 - 35 * lift),
        )
    if group == 23:
        return (
            (-0.32, 0.95 + 0.045 * lift, 0.12, -45, 12 + 22 * lift),
            (0.32, 0.95 + 0.045 * lift, 0.12, 45, 12 + 22 * lift),
        )
    if group == 24:
        return ((-0.36 - 0.09 * lift, 1.27, 0.14, -81, 10 + 13 * wave), (0.32, 0.94, 0.13, 35, 18))
    if group in (18, 20):
        height = 1.15 if group == 18 else 1.04
        return (
            (-0.34, height + 0.05 * lift, 0.23, -42, 22 + 20 * lift),
            (0.34, height + 0.07 * lift, 0.24, 38, 26 + 18 * lift),
        )
    return (
        (-0.31, 1.29 + 0.23 * lift, 0.07, -33 - 28 * lift, 62 + 29 * lift),
        (0.31, 1.02 + 0.11 * lift, 0.17, 58, 55 + 20 * lift),
    )


# Primary-hand contact, arranged in source frame order. Mounted attacks have
# their own shorter swings and retain a seated pelvis throughout.
ATTACK = {
    "crossbow": [
        (-0.15, 1.04, 0.14, 32, -20),
        (-0.15, 1.22, 0.19, 27, 1),
        (-0.13, 1.37, 0.24, 24, 5),
        (-0.15, 1.39, 0.18, 23, 8),
        (-0.16, 1.16, 0.14, 31, -17),
    ],
    "halberd": [
        (-0.25, 1.10, 0.06, 33, 9),
        (-0.27, 1.14, -0.02, 34, 12),
        (-0.29, 1.14, -0.09, 37, 12),
        (-0.25, 1.14, 0.04, 32, 7),
        (-0.16, 1.18, 0.25, 27, 3),
        (-0.08, 1.21, 0.38, 22, 1),
    ],
    "spear": [
        (-0.25, 1.08, 0.01, 18, 8),
        (-0.30, 1.12, -0.06, 21, 8),
        (-0.15, 1.17, 0.32, 11, 2),
        (-0.08, 1.18, 0.40, 8, 1),
        (-0.22, 1.10, 0.10, 17, 5),
    ],
    "saber": [
        (-0.30, 1.48, 0.08, -66, 34),
        (-0.38, 1.53, 0.04, -84, 31),
        (-0.43, 1.48, 0.11, -58, 37),
        (-0.38, 1.42, 0.23, -25, 66),
        (-0.21, 1.08, 0.40, 18, 16),
        (-0.12, 0.94, 0.42, 36, -7),
    ],
    "axe_1": [
        (-0.37, 1.46, 0.03, -85, 35),
        (-0.36, 1.52, 0.08, -44, 69),
        (-0.32, 1.57, 0.14, 5, 82),
        (-0.30, 1.25, 0.31, 8, 36),
        (-0.24, 0.99, 0.35, 25, -5),
        (-0.31, 1.03, 0.18, -20, 28),
        (-0.39, 1.28, 0.11, -70, 54),
        (-0.35, 1.43, 0.06, -87, 40),
    ],
}
MOUNT_ATTACK = {
    "crossbow": [
        (-0.17, 1.16, 0.13, 23, -18),
        (-0.16, 1.30, 0.20, 22, 1),
        (-0.12, 1.45, 0.24, 20, 5),
        (-0.16, 1.47, 0.18, 20, 9),
        (-0.17, 1.23, 0.13, 26, -20),
    ],
    "halberd": [
        (-0.24, 1.19, -0.02, 28, -4),
        (-0.26, 1.21, -0.08, 30, -5),
        (-0.19, 1.24, 0.13, 20, -9),
        (-0.10, 1.25, 0.32, 16, -14),
    ],
    "spear": [
        (-0.26, 1.20, 0.03, 15, 3),
        (-0.28, 1.23, -0.07, 22, 8),
        (-0.17, 1.28, 0.21, 15, -4),
        (-0.11, 1.27, 0.32, 12, -9),
        (-0.22, 1.19, 0.12, 18, -6),
    ],
    "saber": [
        (-0.27, 1.52, 0.03, -54, 54),
        (-0.35, 1.59, 0.12, -41, 76),
        (-0.30, 1.44, 0.29, -9, 64),
        (-0.20, 1.22, 0.35, 22, 9),
        (-0.12, 1.10, 0.31, 35, -31),
    ],
    "axe_1": [
        (-0.33, 1.53, 0.04, -66, 64),
        (-0.34, 1.59, 0.13, -39, 74),
        (-0.32, 1.42, 0.27, -8, 46),
        (-0.23, 1.19, 0.35, 23, -9),
        (-0.31, 1.28, 0.18, -21, 28),
        (-0.34, 1.49, 0.07, -64, 60),
    ],
}
AXE_LEFT = [
    (0.34, 1.40, 0.12, 70, 31),
    (0.37, 1.27, 0.19, 52, 28),
    (0.37, 1.08, 0.22, 34, 19),
    (0.37, 1.07, 0.28, 32, 4),
    (0.42, 1.29, 0.19, 63, 48),
    (0.36, 1.52, 0.14, 32, 72),
    (0.24, 1.25, 0.34, -7, 21),
    (0.31, 1.07, 0.29, 15, 7),
]
MOUNT_AXE_LEFT = [
    (0.32, 1.27, 0.18, 45, 35),
    (0.36, 1.19, 0.24, 31, 17),
    (0.36, 1.24, 0.23, 51, 32),
    (0.37, 1.47, 0.17, 42, 64),
    (0.27, 1.31, 0.31, 12, 29),
    (0.32, 1.18, 0.27, 24, 5),
]
CARRY = {
    "crossbow": (-0.15, 1.22, 0.16, 34, 21),
    "halberd": (-0.26, 0.98, 0.12, 17, 40),
    "spear": (-0.27, 1.06, 0.14, 12, 66),
    "saber": (-0.29, 0.87, 0.11, -8, 22),
    "axe_1": (-0.32, 1.35, 0.08, -23, 60),
}
READY = {
    "crossbow": (-0.17, 1.01, 0.17, 34, -32),
    "halberd": (-0.29, 0.98, 0.13, 10, 79),
    "spear": (-0.27, 1.05, 0.13, 12, 82),
    "saber": (-0.29, 0.91, 0.18, 6, 16),
    "axe_1": (-0.31, 1.29, 0.07, -33, 62),
}
SEATED = {
    "crossbow": (-0.16, 1.18, 0.19, 30, -19),
    "halberd": (-0.26, 1.16, 0.09, 29, 8),
    "spear": (-0.27, 1.19, 0.12, 18, 47),
    "saber": (-0.29, 1.13, 0.15, -6, 36),
    "axe_1": (-0.31, 1.40, 0.07, -37, 67),
}


def offset(key, dx=0, dy=0, dz=0, yaw=0, pitch=0):
    return tuple(a + b for a, b in zip(key, (dx, dy, dz, yaw, pitch)))


def armed_pose(unit, action, i, count):
    if unit.source in IDLES:
        return general_pose(unit, action, i, count)
    weapon = unit.primary
    mounted = action.startswith("mounted")
    body = mounted_pose() if mounted else Pose()
    spare = (0.31, 1.02, 0.17, 58, 55)
    if action in ("attack", "mounted_attack"):
        keys = (MOUNT_ATTACK if mounted else ATTACK)[weapon]
        assert len(keys) == count
        grip = keys[i]
        power = sin(pi * i / (count - 1))
        thrust = weapon in ("halberd", "spear")
        turn = (-19 if thrust or weapon == "crossbow" else 8) + (i / (count - 1) - 0.5) * (
            32 if weapon != "crossbow" else -12
        )
        lean = (2 if mounted else 6) + 8 * power
        if not mounted:
            body = replace(
                body,
                hips=(0.018 * power, 0.83 - 0.055 * power, 0.025 + 0.08 * power),
                left_foot=(0.16, 0.09, 0.18 + 0.05 * power),
                right_foot=(-0.19, 0.095, -0.18),
            )
        if weapon == "axe_1":
            spare = (MOUNT_AXE_LEFT if mounted else AXE_LEFT)[i]
        else:
            spare = (0.32, 1.18 + 0.17 * power, 0.23 + 0.05 * power, 48 + 20 * power, 78)
    elif action == "walk":
        body = at_walk(i)
        wave = cos((i - 2) * pi / 4)
        grip = offset(
            CARRY[weapon], dy=0.023 * cos((i - 2) * pi / 2), dz=0.064 * wave, yaw=4 * wave, pitch=4 * wave
        )
        spare = (0.32, 1.01 + 0.02 * wave, 0.14 - 0.09 * wave, 51, 39 - 10 * wave)
        turn, lean = -6 + 6 * wave, 6
    elif action == "mounted_idle":
        wave = sin(2 * pi * i / count)
        body = replace(body, hips=(0.012 * wave, 0.99 + 0.018 * wave, -0.025))
        grip = offset(SEATED[weapon], dy=0.018 * wave, pitch=3 * wave)
        spare = (0.32, 1.18 + 0.018 * wave, 0.18, 53, 49)
        turn, lean = -8 + 2 * wave, 4
    elif action == "hit":
        body = leaning_back()
        grip = offset(READY[weapon], dx=-0.04, dy=0.14, dz=-0.13, yaw=-23, pitch=21)
        spare = (0.37, 1.38, 0.05, 72, 72)
        turn, lean = -13, -33
    else:
        wave = sin(2 * pi * i / count)
        lifting = (1 - cos(2 * pi * i / count)) * 0.5
        grip = offset(READY[weapon], dy=0.04 * lifting, dz=0.03 * wave, yaw=7 * wave, pitch=6 * wave)
        turn, lean = -7 + 8 * wave, 3
        if weapon == "crossbow":
            grip = offset(grip, dy=0.16 * lifting, pitch=(64 if action == "idle_alt18" else -36) * lifting)
        if weapon == "axe_1":
            group = int(action.removeprefix("idle_alt")) if action != "idle" else 17
            grip, spare = axe_idle(group, wave, lifting)
        if weapon == "saber" and action == "idle_alt18":
            grip = (-0.25, 1.10 + 0.045 * lifting, 0.24, 54 + 9 * wave, 16 + 9 * lifting)
            spare = (0.32, 1.16 + 0.045 * lifting, 0.20, 58, 78)
        if weapon == "spear" and action.startswith("idle_alt"):
            spare = offset(spare, dy=0.14 * lifting, dz=0.12 * lifting)
            turn += 9 * lifting
    # The models have deeper cuirasses than the sprite silhouettes. Keep the
    # ready/cocked grips ahead of the breastplate throughout the transition.
    if weapon == "crossbow":
        grip = offset(grip, dx=0.055, dz=0.085, yaw=24)
        if action in ("attack", "mounted_attack"):
            grip = offset(grip, dx=-0.04, dz=0.075)
        turn -= 12
    elif weapon == "halberd" and action in ("attack", "mounted_attack"):
        grip = offset(grip, dx=0.035, dz=max(0.025, 0.27 - grip[2] * 0.75), yaw=18)
        turn -= 8
    elif weapon == "spear" and action == "attack":
        grip = offset(grip, dx=-0.04, dz=0.105)
        spare = offset(spare, dx=0.04, dz=0.04)
    elif weapon == "axe_1" and action == "attack":
        grip = offset(grip, dx=-0.05, dz=0.045)
    if weapon == "spear" and action == "mounted_attack":
        spare = (0.36, 1.36 + 0.14 * power, 0.07, 75, 105 + 31 * power)
    body = replace(body, turn=turn, heading=0, bank=40, lean=lean, carry_phase=None, arrow=False)
    relaxation = 1.0 if weapon == "halberd" and action in ("idle", "walk") else 0.0
    return body, grip, spare, relaxation
