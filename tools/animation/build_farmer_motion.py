"""Bake the pixel-reference poses into farmer_skt60.glb without changing its skin.

Run from any directory with Python, NumPy and SciPy:
    python build_farmer_motion.py /path/to/farmer_skt60.glb
Add --blender /path/to/blender to bake the two walking cycles using native IK
and write a .blend with the editable walking controllers.
"""

import argparse
import json
from pathlib import Path
import struct
import subprocess
import tempfile

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

from farmer_frames import chopping_clips, clips, euler, interpolate_pose, vec
from farmer_walk_controls import walk_controls


OUTPUT = (Path(__file__).resolve().parents[2]
          / "client/assets/characters/farmer_skt60/farmer_animated.glb")
BLEND_OUTPUT = (Path(__file__).resolve().parents[2]
                / ".asset/lowpoly/characters/farmer/farmer_skt60_walk_ik.blend")
UP = vec(0, 1, 0)
HIDDEN = vec(.0001, .0001, .0001)
VISIBLE = vec(1, 1, 1)
# Palm-to-palm spacing, and the center/axis/radius of each source handle in meters.
AXE_GRIP_SPACING = .18
FARM_TOOLS = {
    "Hoe": ("hoe", vec(-.0004,.18,.0096), vec(-.02,1,-.036), .031),
    "Shovel": ("shovel", vec(.0012,.18,.0048), vec(-.003,1,-.015), .027),
    "Sickle": ("sickle", vec(.0005,0,.0312), vec(.012,1,-.192), .024),
    "Axe": ("axe", vec(.002, .14, -.003), vec(0, 1, -.025), .015),
    "Hammer": ("hammer", vec(0, .055, 0), vec(0, 1, 0), .015),
}
PROP_NAMES = {name: data[0] for name,data in FARM_TOOLS.items()} | {
    "Hat": "hat", "CarryBasket": "basket", "SeedBasket": "basket",
}
EXTERNAL_PROPS = {name: f"../farmer/{slug}.glb" for name, slug in PROP_NAMES.items()}
EXTERNAL_PROPS.update({name: f"../farmer/{scene}.tscn" for name, scene in (
    ("Cup", "drinking_bowl"), ("Stone", "throwing_stone"), ("Seeds", "seed_grains"))})
PROP_SCALE = {"Hat": .90, "SeedBasket": .52}
SEED_BASKET_BASIS = euler((7, 0, 8))
BASKET_OFFSET = vec(0, -.3594, -.1956)
BASKET_ROTATION = euler((-20, 0, 0))
# The supplied basket's loops end behind the shoulders. Continue them
# around the chest so that both hands have visible straps to grasp.
BASKET_STRAP = np.array([
    BASKET_OFFSET + BASKET_ROTATION @ vec(.220, .47347, .05846),
    (.153,.145,-.126), (.133,.163,-.024), (.129,.145,.055),
    (.129,.060,.113), (.134,-.046,.143), (.147,-.154,.144), (.161,-.233,.111),
    (.190,-.277,.049), (.191,-.292,-.040),
    BASKET_OFFSET + BASKET_ROTATION @ vec(.180, .04130, .06538),
])
STRAP_GRIP = 5
FINGERS = ("Index", "Middle", "Ring", "Pinky")
MOTION_DISPLAY = {
    "idle": ("站立", "民夫 · 第 9–11、13–14 组", 6),
    "idle_rest": ("歇脚", "民夫 · 第 12 组", 3),
    "idle_gesture": ("擦汗", "民夫 · 第 15 组", 6),
    "drink": ("端碗喝水", "民夫 · 第 16 组", 7),
    "walk": ("行走", "民夫 · 第 0–7 组", 5),
    "carry_walk": ("负重行走", "民夫 · 第 19–26 组", 1),
    "hoe_lift": ("抬锄", "民夫 · 第 17 组", 1),
    "hoe_till": ("俯身锄地", "民夫 · 第 18 组", 5),
    "kneel_hammer": ("跪姿锤击", "民夫 · 第 27–34 组", 4),
    "shovel_swing": ("腾身挥长铲", "民夫 · 第 35–42 组", 5),
    "sow": ("撒种", "民夫 · 第 43–44 组", 5),
    "harvest": ("镰刀收割", "补充动作 · 镰刀", 5),
    "chop_tree": ("砍树", "短挥斧", 0),
    "chop_tree_2": ("砍树2", "补充伐木 · 参考第 35–42 组", 0),
    "pick_throw": ("拾石抛出", "民夫 · 第 45–52 组", 5),
    "fall_back_a": ("后倒 · 左转", "人物尸体 · 第 4 组", 1),
    "fall_back_b": ("后倒 · 右转", "人物尸体 · 第 5 组", 3),
    "fall_forward_a": ("前倒 · 左转", "人物尸体 · 第 6 组", 7),
    "fall_forward_b": ("前倒 · 右转", "人物尸体 · 第 7 组", 5),
}


def unit(v):
    return v / np.linalg.norm(v)


def project_plane(v, normal):
    return v - normal * np.dot(v, normal)


def frame(direction, normal):
    along = unit(direction)
    cross = unit(project_plane(normal, along))
    return np.column_stack((along, cross, np.cross(along, cross)))


def transform(position, rotation):
    m = np.eye(4)
    m[:3, :3] = rotation
    m[:3, 3] = position
    return m


HAT_FIT = transform(vec(0, .026, -.050), euler((-4, 0, -1)))
HANGING_HAT = "../farmer/hanging_hat.tscn"


def prop_mount(path, bone, matrix, scale=1.0):
    return {"file": path, "bone": bone, "rest": {
        "basis": (matrix[:3, :3] * scale).T.tolist(),
        "origin": matrix[:3, 3].tolist(),
    }}


def static_hat_mounts(rig):
    return {
        "HatHead": prop_mount(EXTERNAL_PROPS["Hat"], "Head",
                              rig.rest[rig.by_name["Head"]] @ HAT_FIT, PROP_SCALE["Hat"]),
        "HatBack": prop_mount(HANGING_HAT, "Spine2", rig.rest[rig.by_name["Spine2"]]),
    }


def fit_back_hats(actions, authored):
    back_names = {clip.name for clip in authored if all(pose.hat == "back" for pose in clip.poses)}
    for action in actions:
        if action["name"] in back_names:
            action["props"] = ["HatBack" if prop == "Hat" else prop for prop in action["props"]]


def two_joint_positions(origin, target, pole, a, b, margin):
    aim = unit(target-origin)
    reach = np.clip(np.linalg.norm(target-origin), abs(a-b)+.003, a+b-margin)
    bend = unit(project_plane(pole, aim))
    along = (a*a + reach*reach - b*b) / (2*reach)
    return origin + aim*along + bend*np.sqrt(max(0, a*a-along*along)), origin + aim*reach


def shaft_elbow_pole(shoulder, wrist, preferred, axis, lengths):
    elbow, hand = two_joint_positions(shoulder,wrist,preferred,*lengths,.008)
    aim = unit(hand-shoulder)
    circle = shoulder + aim*np.dot(elbow-shoulder,aim)
    radius = np.linalg.norm(elbow-circle)
    across = project_plane(axis,aim)
    distance = np.linalg.norm(across)*radius
    if distance < .003:
        return preferred
    across = unit(across)
    perpendicular = np.cross(aim,across)
    axial = np.clip(np.dot(hand-circle,axis)/distance,-.93,.93)
    side = np.clip(np.dot(unit(elbow-circle),perpendicular)*4,-1,1)
    wanted = across*axial + perpendicular*np.sqrt(1-axial*axial)*side
    return preferred*.36 + wanted*.64


class Glb:
    def __init__(self, source):
        data = source.read_bytes()
        size, = struct.unpack_from("<I", data, 12)
        self.doc = json.loads(data[20:20+size])
        self.data = bytearray(data[28+size:])
        self.nodes = self.doc["nodes"]

    def read(self, index, dtype, width):
        accessor = self.doc["accessors"][index]
        view = self.doc["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        return np.ndarray((accessor["count"], width), dtype, buffer=self.data, offset=offset,
                          strides=(view.get("byteStride", width*np.dtype(dtype).itemsize),
                                   np.dtype(dtype).itemsize)).copy()

    def accessor(self, values, kind, bounds=False):
        a = np.asarray(values, dtype="<f4").reshape(len(values), -1)
        views, accessors = self.doc["bufferViews"], self.doc["accessors"]
        views.append(dict(buffer=0, byteOffset=len(self.data), byteLength=a.nbytes))
        self.data.extend(a.tobytes())
        result = dict(bufferView=len(views)-1, componentType=5126, count=len(a), type=kind)
        if bounds:
            result.update(min=a.min(axis=0).tolist(), max=a.max(axis=0).tolist())
        accessors.append(result)
        return len(accessors)-1

    def write(self, output):
        self.doc["buffers"][0]["byteLength"] = len(self.data)
        header = json.dumps(self.doc, ensure_ascii=True, separators=(",", ":")).encode()
        header += b" " * (-len(header) % 4)
        size = 28 + len(header) + len(self.data)
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(struct.pack("<4sIIII", b"glTF", 2, size, len(header), 0x4E4F534A)
                           + header + struct.pack("<II", len(self.data), 0x004E4942) + self.data)


class Rig:
    def __init__(self, glb, tools=None, basket_strap=BASKET_STRAP):
        self.glb = glb
        self.tools = FARM_TOOLS if tools is None else tools
        self.basket_strap = basket_strap
        self.by_name = {node["name"]: i for i, node in enumerate(glb.nodes)}
        self.children = {i: node.get("children", []) for i, node in enumerate(glb.nodes)}
        self.parents = {c: p for p, children in self.children.items() for c in children}
        self.hips = self.by_name["Hips"]
        self.rest_local = np.array([
            transform(n.get("translation", (0,0,0)),
                      Rotation.from_quat(n.get("rotation", (0,0,0,1))).as_matrix())
            for n in glb.nodes
        ])
        self.order = []

        def visit(i):
            self.order.append(i)
            for child in self.children[i]:
                visit(child)

        visit(self.hips)
        self.rest = self.forward(self.rest_local)
        self.forward_foot = {}
        for side in ("Left","Right"):
            foot = self.rest[self.by_name[side+"Foot"]]
            toe = self.rest[self.by_name[side+"ToeBase"],:3,3]
            axis = toe - foot[:3,3]
            heading = np.arctan2(axis[0],axis[2])
            self.forward_foot[side] = Rotation.from_rotvec(-heading*UP).as_matrix() @ foot[:3,:3]
        skin = glb.doc["skins"][0]
        self.joints = skin["joints"]
        self.inverse_bind = glb.read(skin["inverseBindMatrices"], "<f4", 16).reshape(-1,4,4).transpose(0,2,1)
        attrib = glb.doc["meshes"][0]["primitives"][0]["attributes"]
        joint_kind = glb.doc["accessors"][attrib["JOINTS_0"]]["componentType"]
        self.influences = glb.read(attrib["JOINTS_0"], {5121:"u1",5123:"<u2"}[joint_kind], 4)
        self.weights = glb.read(attrib["WEIGHTS_0"], "<f4", 4)
        self.vertices = glb.read(attrib["POSITION"], "<f4", 3)
        self.vertices = np.column_stack((self.vertices, np.ones(len(self.vertices))))
        self.palm_basis = {}
        self.finger_axes = {}
        self.arm_lengths = {}
        for side, sign in (("Left", 1), ("Right", -1)):
            hand = self.rest[self.by_name[side+"Hand"]]
            knuckles = {
                digit: hand[:3,:3].T @ (self.rest[self.by_name[f"{side}Hand{digit}1"],:3,3]-hand[:3,3])
                for digit in FINGERS
            }
            forward = unit((knuckles["Middle"] + knuckles["Ring"])*.5)
            towards_index = unit(project_plane(knuckles["Index"]-knuckles["Pinky"], forward))
            palmar = -sign*np.cross(towards_index, forward)
            across = np.cross(forward, palmar)
            self.palm_basis[side] = np.column_stack((across, forward, palmar))
            for digit in FINGERS:
                for segment in (1,2,3):
                    i = self.by_name[f"{side}Hand{digit}{segment}"]
                    self.finger_axes[i] = self.rest[i,:3,:3].T @ hand[:3,:3] @ across
            self.arm_lengths[side] = tuple(
                np.linalg.norm(self.rest_local[self.by_name[side+joint],:3,3])
                for joint in ("ForeArm", "Hand")
            )

    def forward(self, local):
        world = np.array(local)
        for i in self.order[1:]:
            world[i] = world[self.parents[i]] @ local[i]
        return world

    def skin_floor(self, world):
        skin_y = (world[self.joints] @ self.inverse_bind)[:, 1, :]
        values = np.einsum("vij,vj->vi", skin_y[self.influences], self.vertices)
        return float(np.min(np.sum(values * self.weights, axis=1)))

    def solve_chain(self, local, world, names, target, pole, tip_rotation=None, margin=.008):
        upper, lower, tip = [self.by_name[n] for n in names]
        origin = world[upper, :3, 3]
        rest_upper = self.rest[lower,:3,3] - self.rest[upper,:3,3]
        rest_lower = self.rest[tip,:3,3] - self.rest[lower,:3,3]
        a, b = np.linalg.norm(rest_upper), np.linalg.norm(rest_lower)
        elbow, tip_position = two_joint_positions(origin,target,pole,a,b,margin)
        upper_axis, lower_axis = elbow-origin, tip_position-elbow
        rest_normal = np.cross(rest_upper, rest_lower)
        normal = np.cross(upper_axis, lower_axis)

        for joint, old_axis, axis in [(upper, rest_upper, upper_axis), (lower, rest_lower, lower_axis)]:
            turn = frame(axis, normal) @ frame(old_axis, rest_normal).T
            basis = turn @ self.rest[joint,:3,:3]
            local[joint,:3,:3] = world[self.parents[joint],:3,:3].T @ basis
            world[joint] = world[self.parents[joint]] @ local[joint]
        if tip_rotation is not None:
            local[tip,:3,:3] = world[lower,:3,:3].T @ tip_rotation

    def shaft_hand(self, side, sign, shoulder, grip, axis, pole, radius,
                   thumb_toward_head=True, diagonal_grip=False, follow_shaft=True):
        across = (-sign if thumb_toward_head else sign)*axis
        # The wrist follows the forearm projected across the handle. This leaves
        # the index-to-pinky line parallel to the handle at every sample.
        preferred = unit(project_plane(vec(-sign*.82,-.15,.72),axis))
        along = unit(project_plane(grip-shoulder-.18*pole, axis)+.16*preferred)
        offset = vec(0,.078,radius+.012)
        slant = np.eye(3)
        # Keep a fixed elbow pole when following the shaft would swing the elbow through the chest.
        guide_elbow = sign > 0 and follow_shaft
        for _ in range(6):
            basis = np.column_stack((across,along,np.cross(across,along))) @ slant
            wrist = grip - basis @ offset
            bend = shaft_elbow_pole(shoulder,wrist,pole,axis,self.arm_lengths[side]) if guide_elbow else pole
            elbow, limit = two_joint_positions(shoulder,wrist,bend,*self.arm_lengths[side],.008)
            forearm = limit-elbow
            if diagonal_grip:
                # The guiding hand can wrap the hoe diagonally across the palm,
                # following the forearm without forcing a square bend at the wrist.
                twist = np.clip(-np.dot(unit(forearm),across)*.42, -.32, .32)
                slant = Rotation.from_rotvec(vec(0,0,twist)).as_matrix()
            forward = project_plane(forearm,axis)
            facing = np.dot(forward,preferred)
            forward += preferred*(max(0,-facing)+.048)
            along = unit(along*.45 + unit(forward)*.55)
        basis = np.column_stack((across,along,np.cross(across,along))) @ slant
        wrist = grip - basis @ offset
        bend = shaft_elbow_pole(shoulder,wrist,pole,axis,self.arm_lengths[side]) if guide_elbow else pole
        return wrist, basis, bend

    def one_hand_tool(self, shoulder, grip, rotation, pole, radius):
        """Let the tool follow the hand when the authored angle overbends the wrist."""
        axis = rotation[:,1]
        offset = vec(0,.078,radius+.012)
        wrist = grip - unit(grip-shoulder)*offset[1]
        for _ in range(12):
            elbow, tip = two_joint_positions(shoulder,wrist,pole,*self.arm_lengths["Right"],.008)
            forearm = unit(tip-elbow)
            axial = np.dot(axis,forearm)
            allowed = np.clip(axial,-.42,.42)
            # The bend plane fixes the hand's roll when the authored shaft
            # is nearly parallel to the forearm.
            natural = unit(np.cross(elbow-shoulder,forearm))
            lateral = project_plane(axis,forearm) + natural*.72
            across = unit(lateral)*np.sqrt(1-allowed*allowed) + forearm*allowed
            along = unit(project_plane(forearm,across))
            basis = np.column_stack((across,along,np.cross(across,along)))
            target = grip-basis @ offset
            wrist = wrist*.30 + target*.70
        correction, _ = Rotation.align_vectors([across],[axis])
        return target, basis, correction.as_matrix()@rotation

    def support_hand(self, shoulder, contact, normal, pole, reach=.078):
        along = unit(project_plane(contact-shoulder-.18*pole,normal))
        basis = np.column_stack((np.cross(along,normal),along,normal))
        return contact - basis @ vec(0,reach,.010), basis

    def cradle_stone(self, shoulder, contact, preferred, pole):
        offset = vec(-.003,.092,.040)
        wrist = contact - unit(contact-shoulder)*offset[1]
        for _ in range(8):
            elbow, tip = two_joint_positions(shoulder,wrist,pole,*self.arm_lengths["Right"],.008)
            along = unit(tip-elbow)
            normal = unit(project_plane(preferred,along))
            basis = np.column_stack((np.cross(along,normal),along,normal))
            target = contact-basis @ offset
            wrist = wrist*.35 + target*.65
        return target,basis

    def curl(self, local, world, side, sign, closure, radius=None):
        thick = radius is not None and radius >= .024
        angles = [(24,62,49),(25,60,51),(28,61,50),(31,58,48)] if thick else [
            (33,64,48),(34,67,48),(38,65,50),(43,62,45)]
        for digit, joint_angles in zip(FINGERS, angles):
            for i, degrees in enumerate(joint_angles, 1):
                bone = self.by_name[f"{side}Hand{digit}{i}"]
                rot = Rotation.from_rotvec(self.finger_axes[bone]*np.deg2rad(degrees*closure))
                local[bone,:3,:3] @= rot.as_matrix()
        if radius is not None:
            hand = world[self.by_name[side+"Hand"]]
            basis = hand[:3,:3] @ self.palm_basis[side]
            target = hand[:3,3] + basis @ vec(-sign*.048,.078-(radius+.005)*.74,
                                              radius+.012+(radius+.004)*.67)
            self.solve_chain(local, world, [f"{side}HandThumb{i}" for i in (1,2,3)],
                             target,basis @ vec(-sign,.1,1),margin=.002)

    def twist_forearm(self, local, side):
        hand = self.by_name[side+"Hand"]
        twist = self.by_name[side+"ForeArmTwist"]
        axis = unit(self.rest_local[hand,:3,3])
        delta = local[hand,:3,:3] @ self.rest_local[hand,:3,:3].T
        q = Rotation.from_matrix(delta).as_quat(canonical=True)
        angle = np.arctan2(np.dot(q[:3],axis),q[3])
        local[twist,:3,:3] = Rotation.from_rotvec(axis*angle).as_matrix() @ local[twist,:3,:3]

    def pose(self, pose):
        l = self.rest_local.copy()
        idx = self.by_name
        l[self.hips] = transform(pose.hips, euler(pose.pelvis))
        for name, weight in [("Spine", .25), ("Spine1", .41), ("Spine2", .34)]:
            l[idx[name],:3,:3] @= euler(np.array(pose.chest)*weight)
        l[idx["Head"],:3,:3] @= euler(pose.head)
        w = self.forward(l)
        body = w[self.hips,:3,:3]
        pelvis = w[self.hips,:3,3]
        spine = w[idx["Spine2"]]
        targets = {"Left": vec(*pose.left_hand), "Right": vec(*pose.right_hand)}
        shoulders = {side: w[idx[side+"Arm"],:3,3] for side in targets}
        grip_poles = {side: body @ vec(sign*.78,-.28,-.48)
                      for side, sign in (("Left",1),("Right",-1))}
        hands = {}
        hand_poles = dict(grip_poles)
        closures = {}
        grip_radii = {}
        prop_rotation = None
        tool_center = None
        tool_name = pose.tool[0] if pose.tool else ""
        if tool_name and tool_name != "Cup":
            _, center, angles = pose.tool
            prop_rotation = euler(angles)
            tool_center = vec(*center)
            axis = prop_rotation[:,1]
            two_hands = pose.offhand == "shaft"
            radius = self.tools[tool_name][3] if tool_name in self.tools else .018
            if two_hands:
                spacing = AXE_GRIP_SPACING
                grip_poles = {side: spine[:3,:3] @ vec(sign * .90, -.68, .12)
                              for side, sign in (("Left", 1), ("Right", -1))}
                half_spacing = spacing * .5
                grips = (("Right", -1, half_spacing), ("Left", 1, -half_spacing))

                def hand_at(side, sign, along):
                    contact = tool_center + along*axis
                    return self.shaft_hand(side,sign,shoulders[side],contact,axis,
                                           grip_poles[side],radius,follow_shaft=False)

                for _ in range(12):
                    reachable = True
                    for side, sign, along in grips:
                        target, _, _ = hand_at(side, sign, along)
                        delta = target-shoulders[side]
                        reach = sum(self.arm_lengths[side])-.012
                        if np.linalg.norm(delta)>reach + 1e-8:
                            reachable = False
                            tool_center -= delta-unit(delta)*reach
                    if reachable:
                        break
                for side, sign, along in grips:
                    wrist, basis, hand_poles[side] = hand_at(side, sign, along)
                    hands[side] = (wrist,basis)
                    closures[side], grip_radii[side] = 1.0,radius
            elif tool_name == "Hammer":
                wrist, basis, hand_poles["Right"] = self.shaft_hand(
                    "Right", -1, shoulders["Right"], tool_center, axis, grip_poles["Right"], radius)
                hands["Right"] = (wrist, basis)
                closures["Right"], grip_radii["Right"] = 1.0, radius
            else:
                wrist, basis, prop_rotation = self.one_hand_tool(
                    shoulders["Right"],tool_center,prop_rotation,grip_poles["Right"],radius)
                hands["Right"] = (wrist,basis)
                closures["Right"], grip_radii["Right"] = 1.0,radius
        elif tool_name == "Cup":
            _, center, angles = pose.tool
            tool_center = vec(*center)
            prop_rotation = euler(angles)
            # Lay the bowl across the fingers, with the thumb outside the foot.
            cup_contact = vec(-.058, -.077, .008)
            along = prop_rotation @ unit(vec(.88, .02, .47))
            normal = unit(project_plane(prop_rotation @ UP, along))
            basis = np.column_stack((np.cross(along, normal), along, normal))
            grip_offset = vec(0, .085, .010)
            hands["Right"] = tool_center + prop_rotation @ cup_contact - basis @ grip_offset, basis
            closures["Right"] = .12
            if pose.hand_support > 0:
                left_contact = tool_center + prop_rotation @ vec(.098, -.034, -.013)
                along = prop_rotation @ unit(vec(.12, .32, .94))
                normal = unit(project_plane(prop_rotation @ vec(-1, .45, 0), along))
                left_basis = np.column_stack((np.cross(along, normal), along, normal))
                target = left_contact - left_basis @ vec(0, .080, .018)
                hands["Left"] = (targets["Left"]*(1-pose.hand_support)+target*pose.hand_support,left_basis)
                closures["Left"] = .18*pose.hand_support
        elif pose.offhand == "wipe":
            lift = np.clip((targets["Right"][1] - .95) / .53, 0, 1)
            # As the elbow rises, present the back of the hand to the forehead.
            along = unit(vec(.18 + .82*lift, -.95 + 1.30*lift, .10))
            normal = unit(project_plane(vec(.60*(1-lift), 0, 1), along))
            basis = np.column_stack((np.cross(along, normal), along, normal))
            hands["Right"] = targets["Right"], basis
            hand_poles["Right"] = body @ vec(-.92, -.14, -.25)
            closures["Right"] = .28
        elif pose.hat == "load":
            line = self.basket_strap[STRAP_GRIP-1] - self.basket_strap[STRAP_GRIP+1]
            for side, sign in (("Left",1),("Right",-1)):
                mirror = vec(sign,1,1)
                contact = spine[:3,3] + spine[:3,:3] @ (self.basket_strap[STRAP_GRIP]*mirror)
                axis = spine[:3,:3] @ unit(line*mirror)
                wrist, basis, hand_poles[side] = self.shaft_hand(
                    side,sign,shoulders[side],contact,axis,grip_poles[side],.019)
                hands[side] = (wrist,basis)
                closures[side], grip_radii[side] = .92, .019
        elif pose.offhand == "basket":
            # Grip the crown of the outer loop, leaving the mouth clear for the other hand.
            handle = SEED_BASKET_BASIS @ vec(.081, .279, -.032)
            axis = SEED_BASKET_BASIS @ unit(vec(.67, -.06, .74))
            radius = .009
            grip_offset = vec(0, .078, radius + .012)
            pole = body @ vec(.72, -.85, -.36)
            target, left_basis, hand_poles["Left"] = self.shaft_hand(
                "Left", 1, shoulders["Left"], targets["Left"] + handle, axis, pole,
                radius, diagonal_grip=True, follow_shaft=False)
            _, left_wrist = two_joint_positions(
                shoulders["Left"], target, pole, *self.arm_lengths["Left"], .008)
            hands["Left"] = left_wrist, left_basis
            closures["Left"], grip_radii["Left"] = 1.0, radius
            basket_base = left_wrist + left_basis @ grip_offset - handle
            right_wrist = basket_base + SEED_BASKET_BASIS @ targets["Right"]
            release = pose.seed_release
            hand_poles["Right"] = body @ vec(-.76, .02 - .56 * release, -.52)
            elbow, right_wrist = two_joint_positions(
                shoulders["Right"], right_wrist, hand_poles["Right"], *self.arm_lengths["Right"], .008)
            forearm = unit(right_wrist - elbow)
            # Dip into the mouth with the fingers. Keep the palm following the
            # forearm through the outward sweep, including the return to the basket.
            along = unit(forearm - UP * (.36 - .28 * release))
            normal = unit(project_plane(vec(.30 + .42 * release, -1, .10), along))
            right_basis = np.column_stack((np.cross(along, normal), along, normal))
            hands["Right"] = (right_wrist, right_basis)
            closures["Right"] = pose.seed_closure
        elif pose.offhand == "throw" and pose.hand_support > 0:
            height = np.clip((targets["Right"][1]-.65)/.65,0,1)
            normal = vec(.45,-.65+.99*height,.69)
            target, basis = self.cradle_stone(shoulders["Right"],targets["Right"],normal,grip_poles["Right"])
            hands["Right"] = (targets["Right"]*(1-pose.hand_support)+target*pose.hand_support,basis)
            closures["Right"] = .70*pose.hand_support

        for side, sign in (("Left",1),("Right",-1)):
            hand = targets[side]
            hand_pose = None
            if side in hands:
                hand, basis = hands[side]
                hand_pose = basis @ self.palm_basis[side].T
            elif pose.hat == "drop":
                direction = np.sign(pose.pelvis[0])
                palm = unit(vec(.83*sign,0,.55*direction))
                normal = -UP*direction
                hand_pose = np.column_stack((np.cross(palm,normal),palm,normal)) @ self.palm_basis[side].T
            pole = hand_poles[side] if side in hands else body @ vec(.70*sign,.15,-.82)
            if pose.elbow_settle > 0:
                # Let the elbows spread beside the torso as its weight settles on the floor.
                pole = (1-pose.elbow_settle)*pole + pose.elbow_settle*vec(.92*sign,.32,.08)
            self.solve_chain(l,w,[side+n for n in ("Arm","ForeArm","Hand")],hand,pole,hand_pose)
            if pose.palms_inward:
                bone = idx[side+"Hand"]
                forearm = w[idx[side+"ForeArm"],:3,:3]
                along = unit(forearm @ l[bone,:3,3])
                palmar = unit(project_plane(spine[:3,:3] @ vec(-sign,0,.10),along))
                basis = np.column_stack((np.cross(along,palmar),along,palmar))
                l[bone,:3,:3] = forearm.T @ basis @ self.palm_basis[side].T
                self.twist_forearm(l,side)
            if hand_pose is not None:
                blended = (side == "Left" and tool_name == "Cup") or (side == "Right" and pose.offhand == "throw")
                if blended and pose.hand_support < 1:
                    bone = idx[side+"Hand"]
                    q = Rotation.from_matrix([self.rest_local[bone,:3,:3],l[bone,:3,:3]])
                    l[bone,:3,:3] = Slerp([0,1],q)(pose.hand_support).as_matrix()
                self.twist_forearm(l,side)

        if tool_name in ("Hoe", "Shovel") and two_hands:
            # Lower the already-gripped tool by hinging the hips and lower spine.
            # Aim its cutting edge down one lane without turning either wrist.
            lower_spine = idx["Spine"]
            waist = w[lower_spine,:3,3]
            parent = w[self.parents[lower_spine],:3,:3]
            spine_bend = euler((pose.waist_bend * .35, 0, 0))
            hip_bend = euler((pose.waist_bend * .65, 0, 0))
            edge_offset = vec(0, .965, .30) if tool_name == "Hoe" else vec(0, 1.11, .08)
            edge = tool_center + prop_rotation @ edge_offset
            reach = hip_bend @ (waist - pelvis + spine_bend @ (edge - waist))
            # Keep the over-the-shoulder wind-up free until the blade comes forward.
            aim = np.clip((reach[2] - .27) / .40, 0, 1)
            aim *= aim * (3 - 2*aim)
            lane = np.arcsin(np.clip(-pelvis[0] / max(.27, np.hypot(reach[0], reach[2])), -1, 1))
            yaw = lane - np.arctan2(reach[0], reach[2])
            turn = euler((0, aim*np.degrees(yaw), 0))
            l[lower_spine,:3,:3] = parent.T @ spine_bend @ parent @ l[lower_spine,:3,:3]
            l[self.hips,:3,:3] = turn @ hip_bend @ l[self.hips,:3,:3]
            prop_rotation = turn @ hip_bend @ spine_bend @ prop_rotation
            w = self.forward(l)

        for side, sign, ankle, pitch in [
            ("Left", 1, pose.left_foot, pose.feet_pitch[0]),
            ("Right", -1, pose.right_foot, pose.feet_pitch[1]),
        ]:
            if pose.feet_follow_travel:
                # Remove the bind pose's toe-out before applying heel-to-toe pitch.
                foot = euler((pitch,sign*2.0,0)) @ self.forward_foot[side]
                pole = vec(.035*sign,0,1)
            else:
                foot = euler((pitch,sign*3.5,0)) @ self.rest[idx[side+"Foot"],:3,:3]
                pole = body @ vec(.24*sign,0,1)
                if pose.offhand == "hammer":
                    # Keep the planted left knee forward and the kneeling right knee down
                    # as the pelvis pitches through the strike.
                    knee = vec(.18,.465,.31) if side == "Left" else vec(-.185,.050,-.062)
                    pole = knee - w[idx[side+"UpLeg"],:3,3]
            self.solve_chain(l, w, [side+n for n in ("UpLeg","Leg","Foot")],
                             vec(*ankle), pole, foot)

        w = self.forward(l)
        for side, sign in (("Left",1),("Right",-1)):
            relaxed = .42 if pose.offhand == "harvest" and sign>0 else .12
            self.curl(l,w,side,sign,closures.get(side,relaxed),grip_radii.get(side))
        w = self.forward(l)
        if pose.offhand == "basket":
            # Oppose the thumb to the curling index finger as the seeds are gathered.
            thumb = idx["RightHandThumb1"]
            pivot = w[thumb, :3, 3]
            tip = unit(w[idx["RightHandThumb3"], :3, 3] - pivot)
            towards_index = unit(w[idx["RightHandIndex3"], :3, 3] - pivot)
            axis = np.cross(tip, towards_index)
            angle = np.arctan2(np.linalg.norm(axis), np.dot(tip, towards_index))
            local_axis = w[thumb, :3, :3].T @ unit(axis)
            l[thumb, :3, :3] @= Rotation.from_rotvec(local_axis * angle * pose.seed_closure).as_matrix()
            w = self.forward(l)
        correction = .005 - self.skin_floor(w)
        l[self.hips,1,3] += correction if pose.falling else max(-.016, correction)
        w = self.forward(l)
        props = {}
        spine = w[idx["Spine2"]]
        head = w[idx["Head"]]
        if pose.hat_drop > 0:
            follow = spine[:3,3] + spine[:3,:3] @ vec(.01,-.054,-.157)
            side = np.sign(pose.hips[0])
            drop = pose.hat_drop
            if pose.pelvis[0] < 0:
                # Slip backwards off the shoulder before the arms spread; settle beside the hip.
                landing = vec(-.65*side, -.002, -.48)
                arc = 4*drop*(1-drop)*vec(0,.22,-.25)
                landed_rotation = euler((0,8*side,0))
            else:
                landing = vec(.35*side, .025, .99)
                arc = vec(0,0,0)
                landed_rotation = euler((4,8,2))
            rotations = Rotation.from_matrix([spine[:3,:3] @ euler((-84,0,9)), landed_rotation])
            props["Hat"] = (follow*(1-drop) + landing*drop + arc,
                            Slerp([0,1], rotations)(drop).as_matrix())
        elif pose.hat == "back":
            props["Hat"] = (spine[:3,3] + spine[:3,:3] @ vec(.01,-.054,-.157),
                            spine[:3,:3] @ euler((-84,0,9)))
        elif pose.hat == "head":
            props["Hat"] = (head[:3,3] + head[:3,:3] @ vec(0,.133,0),
                            head[:3,:3] @ euler((-6,0,-5)))
        else:
            props["CarryBasket"] = (spine[:3,3] + spine[:3,:3] @ BASKET_OFFSET,
                                    spine[:3,:3] @ BASKET_ROTATION)
            props["CarryStraps"] = (spine[:3,3], spine[:3,:3])
        if tool_name == "Cup":
            hand = w[idx["RightHand"]]
            basis = hand[:3,:3] @ self.palm_basis["Right"]
            contact = hand[:3,3] + basis @ grip_offset
            props["Cup"] = (contact - prop_rotation @ cup_contact, prop_rotation)
        if pose.offhand in ("throw", "basket"):
            hand = w[idx["RightHand"]]
            basis = hand[:3,:3] @ self.palm_basis["Right"]
            prop = "Stone" if pose.offhand == "throw" else "Seeds"
            offset = vec(-.003,.092,.040) if prop == "Stone" else vec(0,.105,.018)
            props[prop] = (hand[:3,3] + basis @ offset, basis)
        if tool_name in self.tools:
            hand = w[idx["RightHand"]]
            right = hand[:3,:3] @ self.palm_basis["Right"]
            radius = grip_radii["Right"]
            center = hand[:3,3] + right @ vec(0,.078,radius+.012)
            if two_hands:
                left_hand = w[idx["LeftHand"]]
                left = left_hand[:3,:3] @ self.palm_basis["Left"]
                center = (center + left_hand[:3,3] + left @ vec(0,.078,radius+.012))*.5
            _, handle_center, handle_axis, _ = self.tools[tool_name]
            along = unit(handle_axis)
            if two_hands and tool_name in ("Hoe", "Shovel"):
                # Rear palm stays at the same station on the modeled handle.
                handle_center = handle_center + (.5*spacing - .285)*along
            # The supplied axe has its cutting edge on the negative Z side.
            front = unit(project_plane(vec(0, 0, -1 if tool_name == "Axe" else 1), along))
            local = np.column_stack((np.cross(along,front),along,front))
            if pose.tool_roll:
                prop_rotation = prop_rotation @ euler((0, pose.tool_roll, 0))
            prop_rotation = prop_rotation @ local.T
            center -= prop_rotation @ handle_center
            props[tool_name] = (center, prop_rotation)
        if pose.offhand == "basket":
            left = w[idx["LeftHand"]]
            basket_base = left[:3,3] + left[:3,:3] @ self.palm_basis["Left"] @ grip_offset - handle
            props["SeedBasket"] = (basket_base, SEED_BASKET_BASIS)
        return l, props


def leather_strap(points):
    rings = []
    for i, point in enumerate(points):
        direction = unit(points[min(i+1,len(points)-1)]-points[max(0,i-1)])
        wide = unit(project_plane(vec(1,0,0),direction))*.021
        thick = np.cross(direction,wide)*(.006/.021)
        rings.append([point-wide-thick,point+wide-thick,point+wide+thick,point-wide+thick])
    faces = []
    for a,b in zip(rings,rings[1:]):
        for i in range(4):
            j = (i+1)%4
            faces.extend(((a[i],a[j],b[i]),(a[j],b[j],b[i])))
    return np.asarray(faces)


def strap_geometry(points):
    triangles = np.concatenate([leather_strap(points * vec(sign, 1, 1)) for sign in (-1, 1)])
    normals = np.cross(triangles[:, 1] - triangles[:, 0], triangles[:, 2] - triangles[:, 0])
    normals /= np.linalg.norm(normals, axis=1)[:, None]
    return {"POSITION": triangles.reshape(-1, 3), "NORMAL": np.repeat(normals, 3, axis=0)}


def props(glb):
    material = len(glb.doc["materials"])
    glb.doc["materials"].append(dict(name="Basket straps", doubleSided=True,
        pbrMetallicRoughness=dict(baseColorFactor=[.168,.082,.031,1], metallicFactor=0, roughnessFactor=.83)))
    mesh = len(glb.doc["meshes"])
    glb.doc["meshes"].append(dict(name="CarryStraps", primitives=[
        dict(material=material, mode=4, attributes={
            key: glb.accessor(values, "VEC3", key == "POSITION")
            for key, values in strap_geometry(BASKET_STRAP).items()})
    ]))
    root = glb.doc["scenes"][0]["nodes"][0]
    indices = {"CarryStraps":len(glb.nodes)}
    glb.nodes[root]["children"].append(len(glb.nodes))
    glb.nodes.append(dict(name="CarryStraps",mesh=mesh,scale=HIDDEN.tolist()))
    for name in EXTERNAL_PROPS:
        indices[name] = len(glb.nodes)
        glb.nodes[root]["children"].append(len(glb.nodes))
        glb.nodes.append(dict(name=name+"Mount",scale=HIDDEN.tolist()))
    return indices


def fit_released_props(action, times, states):
    # Sample the actual palm at release so seeking and pausing give the same throw.
    if action not in ("pick_throw", "sow"):
        return
    stone = action == "pick_throw"
    prop = "Stone" if stone else "Seeds"
    release_phase = .62 if stone else .72
    release = int(np.searchsorted(times, times[-1] * release_phase))
    start, basis = states[release][prop]
    velocity = vec(.35, 1.15, 4.2) if stone else vec(-.56, .42, .69)
    for i, (t, state) in enumerate(zip(times, states)):
        if not stone and t < times[-1] * .38:
            state.pop(prop, None)
        if i > release:
            dt = t - times[release]
            pos = start + velocity*dt - UP*(4.9*dt*dt)
            if pos[1] > .025:
                state[prop] = pos, euler((dt*200,0,dt*80)) @ basis
            else:
                state.pop(prop, None)


def add_prop_tracks(prop_nodes, prop_keys, key_times, track):
    animated_props = []
    for name, node in prop_nodes.items():
        active = [i for i, state in enumerate(prop_keys) if name in state]
        scale = VISIBLE*PROP_SCALE.get(name,1.0)
        track(node,"scale",[scale if name in state else HIDDEN for state in prop_keys],
              key_times,"STEP")
        if not active:
            continue
        animated_props.append(name)
        nearest = [min(active,key=lambda j:abs(i-j)) for i in range(len(prop_keys))]
        translations, matrices = zip(*(prop_keys[i][name] for i in nearest))
        q = Rotation.from_matrix(matrices).as_quat()
        for i in range(1,len(q)):
            if np.dot(q[i-1],q[i]) < 0:
                q[i] *= -1
        track(node,"translation",translations,key_times)
        track(node,"rotation",q,key_times)
    return animated_props


def add_clip(glb, rig, prop_nodes, clip):
    poses = clip.poses + ([clip.poses[0]] if clip.loop else [clip.poses[-1]])
    keys = np.arange(len(poses))*clip.step
    if not clip.loop:
        keys[-1] = keys[-2] + clip.hold
    if any(pose.tool or pose.hat=="load" or pose.hat_drop or pose.offhand in ("throw","basket") for pose in poses):
        # Solve grip IK on intermediate samples too. Interpolating independently
        # between the sparse wrist and tool keys lets the tool slide through fingers.
        sampled = []
        times = []
        for i, (a,b) in enumerate(zip(poses,poses[1:])):
            dt = keys[i+1]-keys[i]
            intervals = int(np.ceil(dt*120))
            for j in range(intervals):
                fraction = j/intervals
                times.append(keys[i]+dt*fraction)
                sampled.append(a if j==0 else interpolate_pose(a,b,fraction))
        times.append(keys[-1])
        sampled.append(poses[-1])
        locals_, prop_keys = zip(*(rig.pose(pose) for pose in sampled))
        l = np.array(locals_)
        rotations = {i:Rotation.from_matrix(l[:,i,:3,:3]).as_quat() for i in rig.order}
        hips = l[:,rig.hips,:3,3]
        prop_times = times
    else:
        # Check ground contact between the indexed pixel poses.
        times = np.sort(np.concatenate((keys,(keys[:-1]+keys[1:])*.5)))
        locals_, prop_keys = zip(*(rig.pose(pose) for pose in poses))
        l = np.array(locals_)
        rotations = {i:Slerp(keys,Rotation.from_matrix(l[:,i,:3,:3]))(times).as_quat() for i in rig.order}
        hips = np.column_stack([np.interp(times,keys,l[:,rig.hips,axis,3]) for axis in range(3)])
        for sample in range(1,len(times),2):
            local = l[sample//2].copy()
            for i,q in rotations.items():
                local[i,:3,:3] = Rotation.from_quat(q[sample]).as_matrix()
            local[rig.hips,:3,3] = hips[sample]
            floor = rig.skin_floor(rig.forward(local))
            if not clip.name.startswith("fall") or times[sample] >= keys[3]:
                hips[sample,1] += max(0,.004-floor)
        prop_times = keys

    name = clip.name + "-loop" if clip.loop else clip.name
    animation = dict(name=name, channels=[], samplers=[])
    samples = glb.accessor(times,"SCALAR",True)

    def track(node, target, values, time=samples, interpolation="LINEAR"):
        channels, samplers = animation["channels"], animation["samplers"]
        kind = "VEC4" if target == "rotation" else "VEC3"
        channels.append(dict(sampler=len(samplers),target=dict(node=node,path=target)))
        samplers.append(dict(input=time,output=glb.accessor(values,kind),interpolation=interpolation))

    track(rig.hips,"translation",hips)
    for node, q in rotations.items():
        if np.max(np.abs(q - q[0])) < .00001 and np.allclose(
                Rotation.from_quat(q[0]).as_matrix(),rig.rest_local[node,:3,:3]):
            continue
        for i in range(1,len(q)):
            if np.dot(q[i-1],q[i]) < 0:
                q[i] *= -1
        track(node,"rotation",q)

    key_times = glb.accessor(prop_times,"SCALAR",True)
    fit_released_props(clip.name, prop_times, prop_keys)
    animated_props = add_prop_tracks(prop_nodes, prop_keys, key_times, track)
    glb.doc.setdefault("animations",[]).append(animation)
    label, reference, direction = MOTION_DISPLAY[clip.name]
    info = dict(name=clip.name, loop=clip.loop, seconds=round(float(keys[-1]), 3),
                frames=clip.reference_frames or len(clip.poses),
                props=animated_props, label=label, reference=reference,
                direction=direction, frame_step=clip.step)
    return info


def apply_blender_walks(glb, rig, authored, prop_nodes, blender, blend_output):
    bones = ["Hips",*(side+bone for side in ("Left","Right") for bone in ("UpLeg","Leg","Foot"))]
    rest = {name:rig.rest[rig.by_name[name],:3,:3].tolist() for name in bones}
    walking = [walk_controls(rig,clip) for clip in authored if clip.name in ("walk","carry_walk")]
    with tempfile.TemporaryDirectory(prefix="farmer-walk-") as tmp:
        tmp = Path(tmp)
        source, inputs, result = (tmp/name for name in ("source.glb","targets.json","baked.json"))
        glb.write(source)
        inputs.write_text(json.dumps({"rest":rest,"clips":walking}),encoding="utf-8")
        blend_output = blend_output.resolve()
        blend_output.parent.mkdir(parents=True,exist_ok=True)
        script = Path(__file__).with_name("blender_farmer_walk.py")
        prop_dir = OUTPUT.parent.parent/"farmer"
        subprocess.run([str(blender),"--background","--factory-startup","--python-exit-code","1",
                        "--python",str(script),"--",str(source),str(prop_dir),str(inputs),
                        str(result),str(blend_output)],check=True)
        solved = json.loads(result.read_text(encoding="utf-8"))

    for walk in walking:
        animation = next(a for a in glb.doc["animations"] if a["name"]==walk["name"]+"-loop")
        tracks = {(c["target"]["node"],c["target"]["path"]):animation["samplers"][c["sampler"]]
                  for c in animation["channels"]}
        times = np.array([key["time"] for key in walk["keys"]])
        sample_input = glb.accessor(times,"SCALAR",True)
        hips = np.array([key["hips"] for key in walk["keys"]])
        hips[:,2] -= [key["travel"] for key in walk["keys"]]

        def translation_at(track):
            keys = glb.read(track["input"],"<f4",1)[:,0]
            values = glb.read(track["output"],"<f4",3)
            return np.column_stack([np.interp(times,keys,column) for column in values.T])

        def replace_track(node, path, values, kind):
            track = tracks.get((node,path))
            if track is None:
                track = {"interpolation":"LINEAR"}
                animation["channels"].append(dict(sampler=len(animation["samplers"]),
                                                  target=dict(node=node,path=path)))
                animation["samplers"].append(track)
            track.update(input=sample_input,output=glb.accessor(values,kind))

        offset = hips-translation_at(tracks[rig.hips,"translation"])
        replace_track(rig.hips,"translation",hips,"VEC3")
        for name,rotations in solved[walk["name"]].items():
            replace_track(rig.by_name[name],"rotation",rotations,"VEC4")
        for node in prop_nodes.values():
            if (node,"translation") in tracks:
                replace_track(node,"translation",translation_at(tracks[node,"translation"])+offset,"VEC3")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--metadata", type=Path, help="Write a Godot character metadata JSON")
    parser.add_argument("--blender", type=Path, help="Blender executable for walking IK")
    parser.add_argument("--blend-output", type=Path, default=BLEND_OUTPUT)
    args = parser.parse_args()
    glb = Glb(args.source)
    rig = Rig(glb)
    if len(rig.joints) != 60:
        raise ValueError("Expected the supplied farmer_skt60 rig")
    prop_nodes = props(glb)
    authored = clips() + chopping_clips()
    actions = [add_clip(glb, rig, prop_nodes, clip) for clip in authored]
    fit_back_hats(actions, authored)
    if args.blender:
        apply_blender_walks(glb,rig,authored,prop_nodes,args.blender,args.blend_output)
    glb.write(args.output)
    metadata = args.metadata
    if metadata is None and args.output.resolve() == OUTPUT:
        metadata = OUTPUT.with_name("farmer_skt60.json")
    if metadata is not None:
        body = glb.doc["meshes"][0]["primitives"][0]
        accessors = glb.doc["accessors"]
        info = dict(
            name="民夫（像素参考动作）", model=args.output.name, height_m=1.7,
            tris=accessors[body["indices"]]["count"] // 3, texture_size=1024,
            bones=len(rig.joints), deform_bones=len(rig.joints),
            budget=dict(max_tris=6000, max_texture=1024, max_deform_bones=60),
            glb_bytes=args.output.stat().st_size,
            actions=actions, props={
                name: {"file": EXTERNAL_PROPS[name], "anchor": name+"Mount"}
                if name in EXTERNAL_PROPS else {} for name in prop_nodes
            } | static_hat_mounts(rig),
        )
        metadata.parent.mkdir(parents=True, exist_ok=True)
        metadata.write_text(json.dumps(info, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Baked {len(glb.doc['animations'])} clips to {args.output}")


if __name__ == "__main__":
    main()
