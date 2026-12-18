"""人形通用动作库。所有使用 rig_humanoid 骨架的角色都可以直接用。

每个动作是一个函数，返回 anim_lib.build_action 需要的 spec。
动作原地播放（不带位移），移动由游戏逻辑驱动。
新增动作：写一个函数并登记到 ACTIONS。
"""
from .anim_lib import P, blend, left, mirror, right, sym

FPS = 30

# 自然站立：手肘微屈
STAND = P(sym("UpperArm", 2, 3), sym("LowerArm", -10))


def idle():
    a = STAND
    b = P(STAND, sym("UpperArm", 4, 3), sym("LowerArm", -13),
          Spine=(1, 0, 0), Chest=(-2, 0, 0), Head=(1, 0, 0), hips=(0, 0, -0.008))
    return {"loop": True, "keys": [(0, a), (30, b), (60, a)]}


def _walk_legs(stride=1.0):
    # 左脚着地（左腿在前）
    contact = P(
        left("UpperLeg", -24 * stride), left("LowerLeg", 6), left("Foot", -12),
        right("UpperLeg", 18 * stride), right("LowerLeg", 18), right("Foot", 8),
        Hips=(0, 0, 4), Spine=(3, 0, -2), Chest=(0, 0, -3),
        hips=(0, 0, -0.03),
    )
    # 左腿支撑，右腿抬起经过身体下方
    passing = P(
        left("UpperLeg", -2), left("LowerLeg", 4), left("Foot", 0),
        right("UpperLeg", -22 * stride), right("LowerLeg", 62), right("Foot", 15),
        Hips=(0, 0, 1), Spine=(3, 0, 0), Chest=(0, 0, -1),
        hips=(0, 0, 0.03),
    )
    return contact, passing


def _cycle4(a, b, length):
    q = length // 4
    return [(0, a), (q, b), (2 * q, mirror(a)), (3 * q, mirror(b)), (length, a)]


def walk():
    contact, passing = _walk_legs()
    arms_c = P(left("UpperArm", 18, 3), left("LowerArm", -12),
               right("UpperArm", -20, 3), right("LowerArm", -28))
    arms_p = P(sym("UpperArm", 0, 3), sym("LowerArm", -16))
    return {"loop": True, "keys": _cycle4(P(contact, arms_c), P(passing, arms_p), 32)}


# 背篓：上身前倾，双手在胸前握住背带
CARRY_ARMS = P(
    sym("UpperArm", -12, 12, 0), sym("LowerArm", -105), sym("Hand", 0, 0, 0),
    Spine=(16, 0, 0), Chest=(8, 0, 0), Neck=(-8, 0, 0), Head=(-10, 0, 0),
)


def carry_idle():
    a = CARRY_ARMS
    b = P(CARRY_ARMS, Spine=(18, 0, 0), hips=(0, 0, -0.01))
    return {"loop": True, "keys": [(0, a), (30, b), (60, a)]}


def carry_walk():
    contact, passing = _walk_legs(stride=0.85)
    a = P(contact, CARRY_ARMS)
    b = P(passing, CARRY_ARMS)
    keys = _cycle4(a, b, 36)
    # 镜像会把扛物的手也镜像，扛物手臂保持在右边
    keys = [(f, P(p, CARRY_ARMS)) for f, p in keys]
    return {"loop": True, "keys": keys}


# 两脚前后分开的工作站姿
WORK_STANCE = P(
    left("UpperLeg", -18, -4), left("LowerLeg", 22), left("Foot", -6),
    right("UpperLeg", 10, 4), right("LowerLeg", 16), right("Foot", -4),
    Hips=(0, 0, 10),
)


def _two_hand_swing(raise_arm, strike_arm, lean_raise, lean_strike, drop, length):
    raise_ = P(
        WORK_STANCE,
        right("UpperArm", raise_arm, -8), right("LowerArm", -45), right("Hand", 20),
        left("UpperArm", raise_arm + 12, 14), left("LowerArm", -55),
        Spine=(lean_raise, 0, 0), Chest=(lean_raise * 0.6, 0, 6), Head=(-6, 0, 0),
        hips=(0, 0, -0.04),
    )
    strike = P(
        WORK_STANCE,
        left("UpperLeg", -26, -4), left("LowerLeg", 38), left("Foot", -10),
        right("UpperLeg", 4, 4), right("LowerLeg", 30), right("Foot", -6),
        right("UpperArm", strike_arm, -10), right("LowerArm", -12), right("Hand", 45),
        left("UpperArm", strike_arm + 5, 22), left("LowerArm", -20),
        Spine=(lean_strike, 0, 0), Chest=(lean_strike * 0.4, 0, 2), Head=(10, 0, 0),
        hips=(0, 0.025, -drop),
    )
    hold = blend(strike, raise_, 0.15)
    return {"loop": True, "keys": [
        (0, raise_), (int(length * 0.42), strike), (int(length * 0.58), hold), (length, raise_)]}


def chop():
    """伐木：双手过头的大幅劈砍。"""
    return _two_hand_swing(-165, -55, -10, 26, 0.13, 36)


def mine():
    """采矿：更靠下、更用力的刨击。"""
    return _two_hand_swing(-155, -30, -6, 38, 0.18, 32)


def farm():
    """锄地：举到胸口高度，锄下后向后拖。"""
    raise_ = P(
        WORK_STANCE,
        right("UpperArm", -100, -6), right("LowerArm", -40), right("Hand", 30),
        left("UpperArm", -85, 18), left("LowerArm", -50),
        Spine=(12, 0, 0), Chest=(4, 0, 4), hips=(0, 0, -0.05),
    )
    strike = P(
        WORK_STANCE,
        left("UpperLeg", -24, -4), left("LowerLeg", 34), left("Foot", -10),
        right("UpperArm", -35, -8), right("LowerArm", -15), right("Hand", 55),
        left("UpperArm", -30, 20), left("LowerArm", -22),
        Spine=(32, 0, 0), Chest=(8, 0, 2), Head=(8, 0, 0), hips=(0, 0.04, -0.13),
    )
    drag = P(strike,
             right("UpperArm", -18, -8), right("LowerArm", -35), right("Hand", 60),
             left("UpperArm", -15, 20), left("LowerArm", -40),
             Spine=(26, 0, 0), hips=(0, 0.08, -0.12))
    return {"loop": True, "keys": [(0, raise_), (11, strike), (18, drag), (34, raise_)]}


# 蹲下：大腿前抬、屈膝、脚放平
CROUCH = P(
    left("UpperLeg", -75, -10), left("LowerLeg", 115), left("Foot", -38),
    right("UpperLeg", -60, 10), right("LowerLeg", 120), right("Foot", -55),
    Spine=(38, 0, 0), Chest=(10, 0, 0), Head=(-12, 0, 0),
    hips=(0, 0.16, -0.5),
)


def harvest():
    """割草：蹲着，左手向前拢，右手持镰刀横扫。"""
    a = P(CROUCH,
          right("UpperArm", -55, -35, 25), right("LowerArm", -40), right("Hand", 0, 0, 30),
          left("UpperArm", -60, 10), left("LowerArm", -25))
    b = P(CROUCH,
          right("UpperArm", -60, 10, -35), right("LowerArm", -25), right("Hand", 0, 0, -20),
          left("UpperArm", -45, 15), left("LowerArm", -45),
          Chest=(10, 0, 12))
    return {"loop": True, "keys": [(0, a), (12, b), (16, b), (30, a)]}


# 单膝跪地：左腿在前，右膝着地
KNEEL = P(
    left("UpperLeg", -85, -6), left("LowerLeg", 88), left("Foot", -3),
    right("UpperLeg", -8, 6), right("LowerLeg", 98), right("Foot", 35),
    Spine=(22, 0, 0), Chest=(6, 0, 0),
    hips=(0, 0.1, -0.38),
)


def dig():
    """挖土：铲子斜插进土里、往下压，撬起一铲土，转身往右侧甩出去。

    右手握柄尾，左手在柄中段（两手握持由 IK 完成）。
    """
    stance = P(
        left("UpperLeg", -22, -4), left("LowerLeg", 26), left("Foot", -4),
        right("UpperLeg", 12, 6), right("LowerLeg", 14), right("Foot", -6),
        Hips=(0, 0, 8),
    )
    ready = P(stance,
              right("UpperArm", 8, -6), right("LowerArm", -55), right("Hand", 60),
              left("UpperArm", -35, 12), left("LowerArm", -30),
              Spine=(30, 0, 0), Chest=(10, 0, 4), Head=(-8, 0, 0), hips=(0, 0.02, -0.06))
    push = P(ready,
             right("UpperArm", 14, -6), right("LowerArm", -38), right("Hand", 70),
             Spine=(30, 0, 0), Chest=(10, 0, 4), Head=(2, 0, 0), hips=(0, 0.02, -0.08))
    lever = P(stance,
              right("UpperArm", 28, -8), right("LowerArm", -60), right("Hand", 45),
              left("UpperArm", -30, 12), left("LowerArm", -45),
              Spine=(24, 0, 0), Chest=(6, 0, 0), Head=(-8, 0, 0), hips=(0, 0.02, -0.06))
    toss = P(stance,
             right("UpperArm", 5, -25), right("LowerArm", -45), right("Hand", 45),
             left("UpperArm", -45, 5), left("LowerArm", -25),
             Spine=(10, 0, 0), Chest=(2, 0, -28), Head=(-4, 0, -12), hips=(0, 0, -0.03))
    return {"loop": True, "keys": [
        (0, ready), (8, push), (13, push), (22, lever), (30, toss), (34, toss), (44, ready)]}


def feed():
    """喂猪：左手把食盆端在腰侧，右手抓食向前撒出。"""
    hold = P(left("UpperArm", -12, -14), left("LowerArm", -88), left("Hand", 0, 0, -10))
    scoop = P(STAND, hold,
              right("UpperArm", -35, 30, -20), right("LowerArm", -85), right("Hand", 15),
              Spine=(8, 0, 0), Chest=(4, 0, 10), Head=(6, 0, 6))
    throw = P(STAND, hold,
              right("UpperArm", -80, -25, 10), right("LowerArm", -12), right("Hand", -25),
              Spine=(4, 0, 0), Chest=(0, 0, -14), Head=(-2, 0, -10))
    follow = blend(throw, scoop, 0.3)
    return {"loop": True, "keys": [(0, scoop), (10, scoop), (17, throw), (22, follow), (36, scoop)]}


FINGERS = ("Index", "Middle", "Ring", "Little")


def fist(side, curl=(70, 85, 55), thumb=(0, 25, 30)):
    """握拳：四指逐节弯曲，拇指收拢。side 为 "Left" 或 "Right"。"""
    pick = left if side == "Left" else right
    out = {}
    for f in FINGERS:
        for seg, a in zip(("Proximal", "Intermediate", "Distal"), curl):
            out.update(pick(f + seg, 0, a))
    for seg, a in zip(("Metacarpal", "Proximal", "Distal"), thumb):
        out.update(pick("Thumb" + seg, 0, a))
    return out


def with_grip(spec, sides):
    """给动作的每一帧加上握拳（握工具、背带）。"""
    g = {}
    for s in sides:
        g.update(fist(s))
    spec["keys"] = [(f, P(pose, g)) for f, pose in spec["keys"]]
    return spec


def build():
    """建造：单膝跪地，右手抡锤敲打。"""
    up = P(KNEEL,
           right("UpperArm", -115, -12), right("LowerArm", -75), right("Hand", 25),
           left("UpperArm", -50, 15), left("LowerArm", -35), Head=(5, 0, 0))
    hit = P(KNEEL,
            right("UpperArm", -45, -10), right("LowerArm", -15), right("Hand", -15),
            left("UpperArm", -50, 15), left("LowerArm", -35),
            Spine=(28, 0, 0), Head=(12, 0, 0))
    return {"loop": True, "keys": [(0, up), (8, hit), (11, hit), (24, up)]}


def death():
    """中招后仰面倒地，最后一帧即尸体姿势。"""
    hit = P(sym("UpperArm", 25, -35), sym("LowerArm", -30),
            Spine=(-14, 0, 0), Chest=(-10, 0, 0), Head=(-18, 0, 0),
            hips=(0, 0.08, -0.03))
    buckle = P(sym("UpperArm", -10, -70), sym("LowerArm", -40),
               sym("UpperLeg", -25, -4), sym("LowerLeg", 45), sym("Foot", -10),
               Hips=(-28, 0, 0), Spine=(-8, 0, 0), Head=(-10, 0, 0),
               hips=(0, 0.2, -0.34))
    falling = P(sym("UpperArm", -20, -80), sym("LowerArm", -25),
                sym("UpperLeg", -18, -6), sym("LowerLeg", 30), sym("Foot", 10),
                Hips=(-72, 0, 0), Spine=(-6, 0, 0), Head=(-5, 0, 0),
                hips=(0, 0.55, -0.7))
    impact = P(sym("UpperArm", 0, -75), sym("LowerArm", -15),
               sym("UpperLeg", -8, -8), sym("LowerLeg", 14), sym("Foot", 25),
               Hips=(-90, 0, 0), Spine=(0, 0, 0), Head=(4, 0, 6),
               hips=(0, 0.7, -0.83))
    bounce = P(impact, sym("UpperArm", -8, -78), Head=(-4, 0, 8), Hips=(-87, 0, 0),
               hips=(0, 0.7, -0.79))
    rest = P(sym("UpperArm", 2, -72), sym("LowerArm", -22),
             sym("UpperLeg", -10, -9), sym("LowerLeg", 18), sym("Foot", 28),
             Hips=(-90, 0, 0), Head=(0, 0, 14), hips=(0, 0.7, -0.83))
    return {"loop": False, "keys": [
        (0, STAND), (5, hit), (13, buckle), (23, falling), (29, impact), (33, bounce), (42, rest)]}


ACTIONS = {
    "idle": idle,
    "walk": walk,
    "carry_idle": carry_idle,
    "carry_walk": carry_walk,
    "chop": chop,
    "mine": mine,
    "farm": farm,
    "harvest": harvest,
    "build": build,
    "dig": dig,
    "feed": feed,
    "death": death,
}


def get(name):
    spec = ACTIONS[name]()
    spec["name"] = name
    spec.setdefault("fps", FPS)
    return spec
