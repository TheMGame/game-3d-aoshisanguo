"""Original unit identities, equipment and clip timing for the infantry baker."""

from dataclasses import dataclass
from itertools import accumulate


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

    def motion(self):
        if self.primary == "crossbow":
            import crossbow_motion

            return crossbow_motion
        if self.primary == "axe_1" or (self.primary == "spear" and self.secondary == "shield"):
            import guard_motion

            return guard_motion
        if self.primary in ("staff", "guandao", "spear"):
            import commander_motion

            return commander_motion
        return None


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


def source_ticks(unit, action):
    """Indexed frame holds for building the six rigs without the local PNG archive."""
    if action in ("walk", "run"):
        holds = [2] * 8
    elif action == "mounted_idle":
        holds = [4] * 7
    elif action == "hit":
        holds = [4]
    elif action.startswith("idle"):
        group = 17 if action == "idle" else int(action.removeprefix("idle_alt"))
        if unit.source == "斧头兵":
            holds = {
                18: [80, 4, 10, 4, 4, 10],
                20: [80, 8, 8, 4, 3, 2],
                21: [80, 4, 10, 4, 4, 8],
                23: [80, 4, 10, 4, 4, 10],
                24: [80, 8, 7, 4, 3, 2],
            }.get(group, [80, 3, 4, 5, 5, 5])
        elif unit.source == "金枪兵":
            holds = {17: [80, 4, 30, 5], 18: [60] + [4] * 5 + [5] + [4] * 5 + [80] + [4] * 5, 22: [80] + [5] * 5}[
                group
            ]
        elif unit.source == "弩兵":
            holds = [80, 4, 50, 70, 6, 7] if group == 17 else [80, 4, 20, 5, 4]
        elif unit.source == "攻击武将":
            holds = {21: [100, 4, 4, 25, 6, 4], 23: [80, 4, 4, 25, 6, 4]}.get(
                group, [80, 4, 4, 20, 5, 4] if group % 2 else [80] + [5] * 5
            )
        elif unit.source == "防御武将":
            holds = [80] + [4] * (12 if 18 <= group <= 20 else 10 if group == 24 else 5)
        else:
            holds = [80] + [4] * 5
    elif action in ("attack", "mounted_attack"):
        pairs = {
            "金枪兵": ([6] * 5, [3] * 4 + [4]),
            "斧头兵": ([3, 2, 3, 3, 2, 3, 2, 2], [5] * 6),
            "弩兵": ([5, 5, 5, 9, 5], [9, 9, 9, 13, 9]),
            "防御武将": ([4] * 7, [4] * 5),
            "攻击武将": ([4] * 5, [4] * 6),
            "异人武将": ([4] * 5, [4] * 5),
        }
        holds = pairs[unit.source][int(action == "mounted_attack")]
    elif action.endswith("blade_raise"):
        holds = [6, 6, 20]
    elif action.endswith("spear_lift"):
        holds = [6, 6, 6, 15]
    else:
        holds = [6] * 5 + [12]
    return [0, *accumulate(holds)]
