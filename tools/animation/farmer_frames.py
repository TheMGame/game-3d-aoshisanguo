"""In-place pose keys, in meters and degrees, for the supplied farmer rig.

+X is the farmer's left, +Z is forward. Hand and ankle targets are in stage
space. Each row follows one source frame, including repeated anticipation
and contact poses. The sprite index does not specify a wall-clock timebase.
"""

from dataclasses import dataclass, replace

import numpy as np
from scipy.spatial.transform import Rotation


def vec(*values):
    return np.array(values, dtype=float)


def euler(angles):
    return Rotation.from_euler("xyz", angles, degrees=True).as_matrix()


@dataclass
class Pose:
    hips: tuple = (0.0, .875, 0.0)
    pelvis: tuple = (0.0, 0.0, 0.0)
    chest: tuple = (3.0, 0.0, 0.0)
    head: tuple = (-3.0, 0.0, 0.0)
    left_foot: tuple = (.145, .135, -.045)
    right_foot: tuple = (-.145, .135, -.045)
    left_hand: tuple = (.255, .88, .035)
    right_hand: tuple = (-.255, .88, .035)
    feet_pitch: tuple = (0.0, 0.0)
    feet_follow_travel: bool = False
    tool: tuple | None = None  # prop name, grip center, X/Y/Z rotation
    waist_bend: float = 0.0  # extra forward pitch applied with the tool in hand
    tool_roll: float = 0.0  # rotation about the handle after aiming it
    offhand: str = ""
    hat: str = "back"
    falling: bool = False
    hat_drop: float = 0.0
    elbow_settle: float = 0.0
    seed_release: float = 0.0
    seed_closure: float = .2
    hand_support: float = 0.0
    palms_inward: bool = False


@dataclass
class Clip:
    name: str
    step: float
    loop: bool
    poses: list[Pose]
    hold: float = 0.0
    reference_frames: int | None = None

    @property
    def duration(self):
        return len(self.poses)*self.step if self.loop else (len(self.poses)-1)*self.step + self.hold

    def at_phase(self, phase):
        frame = phase * self.duration / self.step
        if not self.loop and frame >= len(self.poses)-1:
            return self.poses[-1]
        i = int(frame) % len(self.poses)
        return interpolate_pose(self.poses[i], self.poses[(i+1) % len(self.poses)], frame % 1)


def interpolate_pose(a, b, fraction):
    def blend(u,v):
        return np.asarray(u)*(1-fraction) + np.asarray(v)*fraction

    fields = ("hips","pelvis","chest","head","left_foot","right_foot",
              "left_hand","right_hand","feet_pitch","waist_bend","tool_roll","hat_drop","elbow_settle","hand_support","seed_release","seed_closure")
    changes = {name:blend(getattr(a,name),getattr(b,name)) for name in fields}
    if a.tool and b.tool:
        changes["tool"] = (a.tool[0],blend(a.tool[1],b.tool[1]),blend(a.tool[2],b.tool[2]))
    return replace(a,**changes)


CHOP_DURATION = 50 / 30
OVERHEAD_CHOP_DURATION = 47 / 30


def work_pose(height, lean, turn, **changes):
    return replace(Pose(hips=(.025, height, -.057), pelvis=(5, turn * .45, -2),
                        chest=(lean, turn, 3), head=(-lean * .58, -turn * .55, 0),
                        left_foot=(.142, .135, .137), right_foot=(-.156, .135, -.192),
                        hat="head"), **changes)


def choreograph(phase, keys):
    for (start, before), (end, after) in zip(keys, keys[1:]):
        if phase <= end:
            t = (phase - start) / (end - start)
            return interpolate_pose(before, after, t * t * (3 - 2 * t))
    return keys[-1][1]


def axe_pose(hips, lean, turn, grip, angle,
             left_foot=(.15, .135, .18), right_foot=(-.19, .135, -.19)):
    return work_pose(hips[1], lean, turn, hips=hips,
                     left_foot=left_foot, right_foot=right_foot,
                     tool=("Axe", grip, angle), offhand="shaft")


def chopping(phase):
    ready = axe_pose((-.014, .805, -.048), 13, -12, (-.08, .987, .305), (64, -32, 0))
    # The reference's short swing has its chopping event at about 1.026 s.
    impact = 1.03 / CHOP_DURATION
    pose = choreograph(phase, [
        (0, ready),
        (.27, axe_pose((-.050, .847, -.075), 5, -24, (-.20, 1.10, .20), (56, -59, 12))),
        (.43, axe_pose((-.072, .855, -.070), 2, -37, (-.285, 1.14, .13), (51, -77, 19))),
        (.53, axe_pose((-.032, .834, -.025), 9, -19, (-.19, 1.09, .24), (65, -43, 5))),
        (impact, axe_pose((.040, .766, -.034), 22, 22, (-.083, .977, .345), (79, -6, -28))),
        (.68, axe_pose((.051, .772, -.025), 22, 27, (-.076, .969, .344), (80, -6, -28))),
        (.84, axe_pose((.010, .790, -.041), 17, 3, (-.09, .961, .28), (71, -22, -11))),
        (1, ready),
    ])
    # Lead the lateral stroke with the edge. The overhead stroke cuts downwards.
    return replace(pose, tool_roll=82)


def overhead_chopping(phase):
    def pose(hips, lean, turn, grip, angle):
        return axe_pose(hips, lean, turn, grip, angle,
                        left_foot=(.15, .135, .245), right_foot=(-.18, .135, -.25))

    # Group 029 suggests a high wind-up and a low, forward finish.
    ready = pose((-.023, .808, -.045), 13, -7, (-.10, .990, .293), (63, -4, -14))
    return choreograph(phase, [
        (0, ready),
        (.17, pose((-.040, .842, -.077), 6, -15, (-.13, 1.224, .259), (26, -7, 14))),
        (.37, pose((-.047, .862, -.092), 0, -21, (-.335, 1.425, .165), (-24, -7, 33))),
        (.49, pose((-.027, .840, -.068), 11, -12, (-.192, 1.349, .283), (25, -8, 18))),
        (.63, pose((.035, .733, -.040), 34, 9, (.105, .769, .247), (80, -5, -11))),
        (.72, pose((.041, .728, -.112), 32, 9, (.095, .725, .270), (96, -4, -8))),
        (.85, pose((.017, .761, -.139), 22, 1, (.020, .824, .278), (94, -4, -9))),
        (1, ready),
    ])


CHOP_MOTIONS = (
    ("chop_tree", CHOP_DURATION, chopping),
    ("chop_tree_2", OVERHEAD_CHOP_DURATION, overhead_chopping),
)


def chopping_clips():
    result = []
    for name, duration, make_pose in CHOP_MOTIONS:
        frames = round(duration * 30)
        poses = [replace(make_pose(frame / frames), hat="back") for frame in range(frames)]
        result.append(Clip(name, duration / frames, True, poses))
    return result


def idles():
    breath = [
        Pose(hips=(x, y, 0), chest=(3, yaw, roll), head=(-3, -yaw, 0),
             left_hand=(.255 + x, .88 + rise, .035),
             right_hand=(-.255 + x, .88 + rise, .035), palms_inward=True)
        for x, y, yaw, roll, rise in [(0,.875,0,0,0), (.012,.881,2,1,.005),
                                      (.017,.885,3,1,.012), (.006,.878,1,0,.004)]
    ]
    # Group 12 holds its fourth silhouette for 100 ticks versus 8 on the way in.
    relaxed = Pose(palms_inward=True)
    resting = Pose(hips=(.045,.863,-.018), pelvis=(0,4,-6), chest=(-5,9,4),
                   head=(-4,-16,4), right_hand=(-.055,1.025,.16),
                   left_hand=(.075,1.07,.17), palms_inward=True)
    rest = [(0, relaxed), (.15, resting), (.82, resting), (1, relaxed)]

    # Draw the back of the right hand across the brow, then let the arm fall.
    def wipe(wrist, nod, yaw, tilt):
        return Pose(chest=(5,-3,tilt), head=(nod,yaw,3), right_hand=wrist,
                    left_hand=(.308,.89,.085), offhand="wipe")

    lowered = wipe((-.314,.89,.103), -4, 0, 0)
    wiping = [(0, lowered), (.15, lowered),
              (.32, wipe((-.29,1.30,.24), 5, -6, 2)),
              (.43, wipe((-.19,1.52,.135), 12, -8, 4)),
              (.60, wipe((-.070,1.535,.14), 14, 4, 4)),
              (.68, wipe((-.070,1.535,.14), 14, 4, 4)),
              (.82, wipe((-.275,1.18,.245), 3, 3, 2)), (.94, lowered), (1, lowered)]

    def sip(center, tilt, head, support):
        return Pose(chest=(2,0,0), head=(head,0,0), left_hand=(.25,.88,.055),
                    tool=("Cup", center, (tilt,0,0)), offhand="cup", hand_support=support)

    waist = sip((-.18,.93,.14), 0, -3, 0)
    rim = sip((-.02,1.485,.18), -38, -13, 1)
    drinking = [(0,waist), (.12,waist), (.29,sip((-.07,1.25,.27),-4,3,.82)),
                (.40,rim), (.75,rim), (.87,sip((-.09,1.22,.26),-5,1,.85)),
                (.97,waist), (1,waist)]
    return [Clip("idle", .75, True, breath), timed_cycle("idle_rest", 5.6, rest),
            timed_cycle("idle_gesture", 4.2, wiping), timed_cycle("drink", 4.6, drinking)]


def timed_cycle(name, seconds, keys):
    count = round(seconds * 30)
    return Clip(name, seconds / count, True, [choreograph(i / count, keys) for i in range(count)])


def walk(carry):
    # Passing, rising, contact, loading, then the opposite half-stride.
    foot_z = [-.015, .195, .335, .175, -.02, -.206, -.36, -.21]
    foot_y = [.245, .245, .16, .135, .135, .139, .16, .185]
    pitch = [-20, -9, 13, 2, 0, -5, -24, -32]
    body_y = [.913, .916, .875, .862]
    swing = [.01, -.158, -.266, -.15, .02, .17, .275, .15]
    ankle_lane = .136 if carry else .130
    poses = []
    for i in range(8):
        j = (i + 4) % 8
        sway = .023 * np.sin(i * np.pi / 4)
        poses.append(Pose(
            hips=(sway, body_y[i % 4] - (.017 if carry else 0), 0),
            pelvis=(4 if carry else 1, 11*np.sin(i*np.pi/4), -sway*100),
            chest=(17 if carry else 5, -15*np.sin(i*np.pi/4), sway*75),
            head=(-12 if carry else -4, 4*np.sin(i*np.pi/4), 0),
            left_foot=(ankle_lane,foot_y[i],foot_z[i]),
            right_foot=(-ankle_lane,foot_y[j],foot_z[j]),
            feet_pitch=(pitch[i],pitch[j]), feet_follow_travel=True,
            left_hand=(.21,1.11,.16+swing[i]*.13) if carry else (.258,.883+.06*abs(swing[i]),swing[i]),
            right_hand=(-.21,1.11,.16+swing[j]*.13) if carry else (-.258,.883+.06*abs(swing[j]),swing[j]),
            hat="load" if carry else "back", palms_inward=not carry))
    return Clip("carry_walk" if carry else "walk", .108 if carry else .097, True, poses)


def field_tool_pose(tool, chop_phase, bend):
    # Keep the overhead chop's grip and put the near knee clear of the longer shaft.
    pose = overhead_chopping(chop_phase)
    _, grip, angles = pose.tool
    clearance = .035 * np.clip((1.05 - grip[1]) / .25, 0, 1)
    return replace(pose, tool=(tool, grip + vec(0, 0, clearance), angles), waist_bend=bend,
                   hat="back" if tool == "Shovel" else "head",
                   left_foot=(.15, .135, -.20), right_foot=(-.18, .135, .19))


def tilling(phase):
    def hoe_pose(chop_phase, bend):
        return field_tool_pose("Hoe", chop_phase, bend)

    ready = hoe_pose(.63, 13)
    return choreograph(phase, [
        (0, ready), (.29, hoe_pose(.11, 10)), (.46, hoe_pose(.63, 24)),
        (.55, hoe_pose(.72, 22)), (.70, hoe_pose(.76, 22)),
        (.82, hoe_pose(.85, 24)), (1, ready),
    ])


def hoe(raise_only):
    if not raise_only:
        frames = 48
        return Clip("hoe_till", 1 / 30, True, [tilling(i / frames) for i in range(frames)])

    poses = [field_tool_pose("Hoe", phase, bend) for phase, bend in [
        (.63, 10), (.10, 7), (.17, 4), (.63, 18), (.72, 22.4), (.85, 18),
    ]]
    return Clip("hoe_lift", .22, True, poses)


def hammer():
    keys = [
        (-.26,.27,.43,131,47,-10), (-.33,.93,.30,67,29,-21),
        (-.31,1.20,.02,1,15,-30), (-.28,1.19,-.12,-28,12,-26),
        (-.31,.97,.33,85,27,-14), (-.225,.18,.52,138,55,6),
        (-.225,.19,.51,137,54,4), (-.235,.24,.47,133,50,-2),
    ]
    poses = []
    for x,y,z,tilt,lean,yaw in keys:
        down = np.clip((.93-y)/.75, 0, 1)
        poses.append(Pose(hips=(.03,.45,-.12), pelvis=(12 + 27*down,-10,-4),
                          chest=(lean,yaw,-5), head=(-12,9,8),
                          left_foot=(.19,.135,.26), right_foot=(-.24,.246,-.34),
                          feet_pitch=(0,67), left_hand=(.15,.50-.21*down,.43),
                          tool=("Hammer",(x,y,z),(tilt,-12,-24)), offhand="hammer"))
    return Clip("kneel_hammer", .17, True, poses)


def shovel():
    poses = [field_tool_pose("Shovel", phase, bend) for phase, bend in [
        (0, 7), (.17, 4), (.31, 0), (.37, 0), (.49, 9), (.63, 24),
        (.72, 27.6), (.85, 25),
    ]]
    # Lift both feet and the held tool together during the jumping stroke.
    jump = vec(0, .12, 0)
    takeoff = poses[4]
    tool, grip, angles = takeoff.tool
    poses[4] = replace(takeoff, hips=takeoff.hips+jump, tool=(tool, grip+jump, angles),
                       left_foot=takeoff.left_foot+jump, right_foot=takeoff.right_foot+jump,
                       feet_pitch=(-8,22))
    return timed_cycle("shovel_swing", 1.70, list(zip(
        (0,.10,.20,.31,.46,.59,.69,.83,1), poses + [poses[0]])))


def sowing(phase):
    def pose(turn, wrist, release, closure):
        # The left target carries the basket. The right wrist stays relative to its opening.
        return work_pose(.804, 17, turn, left_hand=(.115, .814, .306), right_hand=wrist,
                         offhand="basket", seed_release=release, seed_closure=closure)

    ready = pose(2, (-.270, .297, .115), .76, .13)
    return choreograph(phase, [
        (0, ready),
        (.085, pose(11, (-.190, .377, .035), .53, .22)),
        (.17, pose(18, (-.073, .395, .016), .04, .28)),
        (.29, pose(21, (-.073, .334, .016), 0.0, .38)),
        (.38, pose(21, (-.073, .334, .016), 0.0, .60)),
        (.52, pose(17, (-.073, .391, .016), .04, .58)),
        (.64, pose(4, (-.190, .360, .058), .58, .54)),
        (.76, pose(-16, (-.56, .28, .080), 1.0, .04)),
        (.89, pose(-9, (-.337, .273, .185), .98, .11)),
        (1, ready),
    ])


def sow():
    duration = 2.7
    frames = round(duration * 30)
    return Clip("sow", duration / frames, True,
                [replace(sowing(frame / frames), hat="back") for frame in range(frames)])


def harvest():
    # Present the sickle outside the crop hand, then draw the blade across the body.
    keys = [
        ((-.28,.86,.19), (102,-16,-19), 22, -8),
        ((-.43,.91,.27), (103,16,-32), 26, -20),
        ((-.51,.88,.42), (107,28,-34), 32, -24),
        ((-.32,.79,.50), (107,-13,-8), 43, -4),
        ((-.09,.76,.49), (105,-43,16), 42, 20),
        ((.06,.80,.40), (102,-51,26), 29, 24),
        ((-.10,.87,.31), (95,-34,17), 24, 11),
        ((-.24,.87,.22), (98,-21,-7), 22, -4),
    ]
    poses = [
        Pose(hips=(.02,.79,-.085), pelvis=(6,turn*.6,2), chest=(lean,turn*.55,-3),
             head=(-10,-turn*.58,0), left_foot=(.18,.135,.24), right_foot=(-.17,.135,-.29),
             left_hand=(.23,.80,.39), offhand="harvest", tool=("Sickle",grip,angles))
        for grip, angles, lean, turn in keys
    ]
    return Clip("harvest", .119, True, poses)


def throw():
    keys = [
        (.53,71,-8, (-.16,.083,.405), (.12,.68,.36)),
        (.735,43,-5, (-.23,.52,.44), (.22,.76,.25)),
        (.815,21,-11, (-.32,.82,.38), (.27,.84,.15)),
        (.875,1,-22, (-.38,1.23,.26), (.26,1.00,.21)),
        (.884,-11,-31, (-.38,1.55,-.01), (.27,1.05,.29)),
        (.888,-9,-32, (-.36,1.68,-.17), (.26,1.04,.36)),
        (.825,36,23, (-.03,1.18,.60), (.38,1.01,-.07)),
        (.857,14,14, (.01,.90,.33), (.34,.89,-.15)),
    ]
    poses = []
    for i, (y, lean, turn, hand, counter) in enumerate(keys):
        poses.append(Pose(hips=(0,y,(-.07 if i<6 else .12)), pelvis=(5,turn*.65,2),
                          chest=(lean,turn*.66,4), head=(-lean*.53,-turn*.56,0),
                          left_foot=(.17,.135,.30), right_foot=(-.19,.135,-.31),
                          right_hand=hand, left_hand=counter, offhand="throw",
                          hand_support=1.0 if i<=5 else 0.0))
    poses[0] = replace(poses[0], hips=(0,.54,-.04), pelvis=(71,-4,22), chest=(42,-4,4),
                       head=(-25,0,0), right_hand=(-.19,.038,.54))
    poses[1] = replace(poses[1], hips=(0,.65,-.05), pelvis=(39,-5,12), chest=(38,-7,2))
    poses.append(Pose(offhand="throw"))
    return Clip("pick_throw", .18, False, poses, .30)


def fall(forward, side):
    if forward:
        keys = [
            (.874,0,0,0,0), (.66,.05,19,8,.47), (.43,.20,33,18,.81),
            (.28,.45,69,13,.69), (.17,.61,86,4,.38), (.08,.66,96,0,.12),
        ]
    else:
        keys = [
            (.874,0,0,0,0), (.65,-.05,-11,15,.45), (.42,-.21,-29,18,.72),
            (.31,-.44,-57,12,.52), (.18,-.62,-80,6,.30), (.14,-.67,-91,0,.12),
        ]
    poses = []
    settle = (0, 0, 0, .05, .82, 1)
    release = settle if forward else (0, .04, .40, .80, .98, 1)
    for i, (y,z,pitch,roll,bend) in enumerate(keys):
        hip = vec(side*.025*i,y,z)
        angles = (pitch,side*roll*.42,side*roll*.70)
        body = euler(angles)
        if i < 2:
            feet = (vec(.15,.135,.05), vec(-.16,.135,-.095))
        else:
            feet = [
                hip + body @ vec(.17, -.70+.36*bend, -.05-.25*bend),
                hip + body @ vec(-.20, -.716+.28*bend, -.05-.23*bend),
            ]
        lift = [0,.20,.22,.19,.12,.055][i]
        arm = (side*1 if forward else -side*1)
        hands = [
            hip + body @ vec(.25+.064*i, .02+lift*(2 if arm>0 else .6), .035+.06*i),
            hip + body @ vec(-.25-.061*i, .01+lift*(2 if arm<0 else .6), .035+.045*i),
        ]
        foot_pitch = (3,-4) if i<2 else (pitch-8*bend,pitch+13*bend)
        if i >= 4:
            direction = 1 if forward else -1
            if i == 4:
                feet = [vec(hip[0]+.17,.22,z-.68*direction),
                        vec(hip[0]-.23,.23,z-.63*direction)]
            else:
                feet = [vec(hip[0]+.16,.18 if forward else .10,z-.745*direction),
                        vec(hip[0]-.23,.19 if forward else .11,z-.693*direction)]
            foot_pitch = (72,76) if forward else (-65,-60)
            hands = [vec(hip[0]+.43,.034,z+.71*direction),
                     vec(hip[0]-.47,.031,z+(.57 if side<0 else .66)*direction)]
            if i == 4:
                hands[0 if side<0 else 1][1] += .13
        poses.append(Pose(hips=hip, pelvis=angles, chest=(5 if i==0 else (11-2*i)*(1 if not forward else -1),0,side*3),
                          head=(4,side*40,side*8) if forward and i==5 else (-5-4*bend,side*12*bend,side*3), left_foot=feet[0], right_foot=feet[1],
                          feet_pitch=foot_pitch,
                          left_hand=hands[0], right_hand=hands[1], falling=i>=2,
                          hat="drop" if i>=4 else "back", hat_drop=release[i], elbow_settle=settle[i]))
    return poses


def clips():
    falls = [
        Clip("fall_back_a", .116, False, fall(False, -1), .48),
        Clip("fall_back_b", .116, False, fall(False, 1), .48),
        Clip("fall_forward_a", .116, False, fall(True, -1), .48),
        Clip("fall_forward_b", .116, False, fall(True, 1), .48),
    ]
    return [*idles(), walk(False), walk(True), hoe(True), hoe(False), hammer(),
            shovel(), sow(), harvest(), throw(), *falls]
