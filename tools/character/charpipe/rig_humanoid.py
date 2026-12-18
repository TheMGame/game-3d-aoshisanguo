"""人形骨架：从 A/T 字姿势网格自动拟合关节位置，建骨、蒙皮，并把站姿改成双臂下垂。

骨骼命名沿用 Godot SkeletonProfileHumanoid，方便以后在 Godot 里做动画重定向。
关节位置可在角色 config 的 rig.overrides 里按「占身高比例」覆盖，键名见 LANDMARK_KEYS。
"""
import math

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

from . import mesh_ops

# 所有人形角色共用的骨骼层级：(名称, 父骨骼, 是否参与蒙皮)
BONES = [
    ("Hips", None, True),
    ("Spine", "Hips", True),
    ("Chest", "Spine", True),
    ("Neck", "Chest", True),
    ("Head", "Neck", True),
    ("LeftShoulder", "Chest", True),
    ("LeftUpperArm", "LeftShoulder", True),
    ("LeftLowerArm", "LeftUpperArm", True),
    ("LeftHand", "LeftLowerArm", True),
    ("RightShoulder", "Chest", True),
    ("RightUpperArm", "RightShoulder", True),
    ("RightLowerArm", "RightUpperArm", True),
    ("RightHand", "RightLowerArm", True),
    ("LeftUpperLeg", "Hips", True),
    ("LeftLowerLeg", "LeftUpperLeg", True),
    ("LeftFoot", "LeftLowerLeg", True),
    ("LeftToes", "LeftFoot", True),
    ("RightUpperLeg", "Hips", True),
    ("RightLowerLeg", "RightUpperLeg", True),
    ("RightFoot", "RightLowerLeg", True),
    ("RightToes", "RightFoot", True),
    # 道具挂点：不参与蒙皮。骨骼 +Y 指向角色前方，+Z 向上（双臂下垂的站姿下）。
    ("RightHandProp", "RightHand", False),
    ("LeftHandProp", "LeftHand", False),
]

LANDMARK_KEYS = ("neck_z", "crotch_z", "shoulder_z", "shoulder_x", "hand_len", "hip_x", "ankle_z")


def _verts(obj):
    return np.array([obj.matrix_world @ v.co for v in obj.data.vertices])


def _slice(V, z, half):
    return V[np.abs(V[:, 2] - z) < half]


def detect_landmarks(obj, overrides=None):
    """返回关节位置（世界坐标，单位米）。overrides 里的值是占身高的比例。"""
    ov = overrides or {}
    V = _verts(obj)
    H = V[:, 2].max()
    band = 0.006 * H

    def ratio(key, default):
        return ov[key] * H if key in ov else default

    # 脖子：上半身最窄处
    zs = np.arange(0.78 * H, 0.92 * H, 0.004 * H)
    widths = []
    for z in zs:
        s = _slice(V, z, band)
        widths.append(s[:, 0].max() - s[:, 0].min() if len(s) else 1e9)
    neck_z = ratio("neck_z", zs[int(np.argmin(widths))])

    # 裆部：从下往上，第一个在中线附近出现顶点的高度
    crotch_z = None
    for z in np.arange(0.30 * H, 0.70 * H, 0.004 * H):
        s = _slice(V, z, band)
        if len(s) and (np.abs(s[:, 0]) < 0.012 * H).sum() > 0:
            crotch_z = z
            break
    crotch_z = ratio("crotch_z", crotch_z if crotch_z is not None else 0.47 * H)

    torso = V[np.abs(V[:, 0]) < 0.08 * H]

    def torso_y(z):
        s = _slice(torso, z, 0.02 * H)
        return float(np.median(s[:, 1])) if len(s) else 0.0

    shoulder_z = ratio("shoulder_z", neck_z - 0.075 * H)
    s = _slice(V, shoulder_z + 0.02 * H, band * 2)
    half_w = np.abs(s[:, 0]).max() if len(s) else 0.13 * H
    shoulder_x = ratio("shoulder_x", 0.78 * half_w)
    hand_len = ratio("hand_len", 0.065 * H)
    ankle_z = ratio("ankle_z", 0.055 * H)

    lm = {"H": H, "neck_z": neck_z, "crotch_z": crotch_z}
    for side, sign in (("Left", 1.0), ("Right", -1.0)):
        sideV = V[V[:, 0] * sign > 0]
        tip = sideV[np.argmax(sideV[:, 0] * sign)]
        sh = np.array([sign * shoulder_x, torso_y(shoulder_z), shoulder_z])
        d = tip - sh
        L = np.linalg.norm(d)
        u = d / L
        wrist = sh + u * (L - hand_len)
        elbow = (sh + wrist) / 2

        def arm_center(p):
            # 取垂直于手臂方向的薄片里、靠近轴线的顶点求质心
            rel = sideV - p
            along = rel @ u
            perp = rel - np.outer(along, u)
            m = (np.abs(along) < 0.015 * H) & (np.linalg.norm(perp, axis=1) < 0.06 * H)
            return sideV[m].mean(axis=0) if m.sum() > 5 else p

        elbow = arm_center(elbow)
        wrist = arm_center(wrist)
        lm[side + "Shoulder"] = sh
        lm[side + "Elbow"] = elbow
        lm[side + "Wrist"] = wrist
        lm[side + "HandTip"] = tip

        # 腿
        legV = V[(V[:, 0] * sign > 0) & (V[:, 2] < crotch_z)]

        def leg_center(z):
            s2 = _slice(legV, z, 0.01 * H)
            return s2.mean(axis=0) if len(s2) else np.array([sign * 0.06 * H, 0, z])

        hip_x = ov["hip_x"] * H * sign if "hip_x" in ov else leg_center(crotch_z - 0.05 * H)[0]
        hip = np.array([hip_x, torso_y(crotch_z + 0.05 * H), crotch_z + 0.01 * H])
        ankle = leg_center(ankle_z)
        ankle[2] = ankle_z
        knee = leg_center(ankle_z + 0.52 * (hip[2] - ankle_z))
        knee[2] = ankle_z + 0.52 * (hip[2] - ankle_z)
        footV = legV[legV[:, 2] < 0.05 * H]
        toe_tip = footV[np.argmin(footV[:, 1])].copy()
        toe_tip[0] = ankle[0]
        toe_tip[2] = 0.015 * H
        ball = ankle + (toe_tip - ankle) * 0.65
        ball[2] = 0.02 * H
        lm[side + "Hip"] = hip
        lm[side + "Knee"] = knee
        lm[side + "Ankle"] = ankle
        lm[side + "Ball"] = ball
        lm[side + "ToeTip"] = toe_tip

    pelvis_z = crotch_z + 0.04 * H
    lm["Pelvis"] = np.array([0, torso_y(pelvis_z), pelvis_z])
    spine_z = crotch_z + 0.12 * H
    lm["SpineBase"] = np.array([0, torso_y(spine_z), spine_z])
    chest_z = spine_z + 0.55 * (neck_z - spine_z)
    lm["ChestBase"] = np.array([0, torso_y(chest_z), chest_z])
    lm["NeckBase"] = np.array([0, torso_y(neck_z - 0.025 * H), neck_z - 0.025 * H])
    lm["HeadBase"] = np.array([0, torso_y(neck_z + 0.015 * H), neck_z + 0.015 * H])
    lm["HeadTop"] = np.array([0, lm["HeadBase"][1], H])
    return lm


def make_protect_group(obj, lm, name="decimate_protect"):
    """减面保护区：头部和双手（含手指）。辨识度主要靠这两处。"""
    V = _verts(obj)
    H = lm["H"]
    w = np.zeros(len(V))
    w[V[:, 2] > lm["neck_z"] - 0.01 * H] = 1.0
    for side in ("Left", "Right"):
        a, b = lm[side + "Wrist"], lm[side + "HandTip"]
        ab = b - a
        t = np.clip(((V - a) @ ab) / max(ab @ ab, 1e-9), -0.3, 1.0)
        d = np.linalg.norm(V - (a + np.outer(t, ab)), axis=1)
        w[d < 0.05 * H] = 1.0
    g = obj.vertex_groups.new(name=name)
    for val in (0.0, 1.0):
        ids = np.where(w == val)[0].tolist()
        if ids:
            g.add(ids, val, "REPLACE")
    return name


def _bone_segments(lm):
    """每根骨骼的 (head, tail)。"""
    seg = {
        "Hips": (lm["Pelvis"], lm["SpineBase"]),
        "Spine": (lm["SpineBase"], lm["ChestBase"]),
        "Chest": (lm["ChestBase"], lm["NeckBase"]),
        "Neck": (lm["NeckBase"], lm["HeadBase"]),
        "Head": (lm["HeadBase"], lm["HeadTop"]),
    }
    for side, sign in (("Left", 1.0), ("Right", -1.0)):
        sh = lm[side + "Shoulder"]
        clav = np.array([sign * 0.02 * lm["H"], lm["NeckBase"][1], sh[2] + 0.005 * lm["H"]])
        seg[side + "Shoulder"] = (clav, sh)
        seg[side + "UpperArm"] = (sh, lm[side + "Elbow"])
        seg[side + "LowerArm"] = (lm[side + "Elbow"], lm[side + "Wrist"])
        seg[side + "Hand"] = (lm[side + "Wrist"], lm[side + "HandTip"])
        seg[side + "UpperLeg"] = (lm[side + "Hip"], lm[side + "Knee"])
        seg[side + "LowerLeg"] = (lm[side + "Knee"], lm[side + "Ankle"])
        seg[side + "Foot"] = (lm[side + "Ankle"], lm[side + "Ball"])
        seg[side + "Toes"] = (lm[side + "Ball"], lm[side + "ToeTip"])
    return seg


def build_armature(lm, name="Armature"):
    arm_data = bpy.data.armatures.new(name)
    arm = bpy.data.objects.new(name, arm_data)
    bpy.context.scene.collection.objects.link(arm)
    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    seg = _bone_segments(lm)
    eb = arm_data.edit_bones
    fwd = Vector((0, -1, 0))
    for bname, parent, deform in BONES:
        if bname not in seg:
            continue
        b = eb.new(bname)
        h, t = seg[bname]
        b.head = Vector(h)
        b.tail = Vector(t)
        b.use_deform = deform
        if parent:
            b.parent = eb[parent]
            b.use_connect = False
        # Z 轴尽量朝角色前方，脊柱和四肢的轴向一致，方便调试
        b.align_roll(fwd if abs(b.vector.normalized().dot(fwd)) < 0.9 else Vector((0, 0, 1)))
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def skin(mesh_obj, arm):
    """自动权重（热扩散）。失败的顶点用最近骨段距离补权重。每顶点最多 4 根骨骼。"""
    bpy.ops.object.select_all(action="DESELECT")
    mesh_obj.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")

    deform = [b for b in arm.data.bones if b.use_deform]
    groups = {g.index: g.name for g in mesh_obj.vertex_groups}
    unweighted = [v.index for v in mesh_obj.data.vertices
                  if sum(g.weight for g in v.groups if groups.get(g.group) in arm.data.bones) < 1e-4]
    if unweighted:
        _distance_weights(mesh_obj, arm, unweighted, deform)

    mesh_ops.select_only(mesh_obj)
    bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
    return len(unweighted)


def stabilize_head_weights(mesh_obj, arm):
    """Keep the face and helmet rigid while blending skinning across the neck."""
    head = arm.data.bones["Head"]
    neck = arm.data.bones["Neck"]
    jaw = head.head_local.z - 0.05
    bottom = min(neck.head_local.z, jaw - 0.035)
    group = mesh_obj.vertex_groups["Head"]
    neck_group = mesh_obj.vertex_groups["Neck"]
    for vertex in mesh_obj.data.vertices:
        height = (mesh_obj.matrix_world @ vertex.co).z
        blend = min(1.0, max(0.0, (height - bottom) / (jaw - bottom)))
        if height <= bottom:
            continue
        for index in [g.group for g in vertex.groups]:
            mesh_obj.vertex_groups[index].remove([vertex.index])
        if blend < 1.0:
            neck_group.add([vertex.index], 1.0 - blend, "REPLACE")
        group.add([vertex.index], blend, "REPLACE")


def _distance_weights(mesh_obj, arm, vids, bones):
    mw = arm.matrix_world
    segs = [(b.name, np.array(mw @ b.head_local), np.array(mw @ b.tail_local)) for b in bones]
    for name, _, _ in segs:
        if name not in mesh_obj.vertex_groups:
            mesh_obj.vertex_groups.new(name=name)
    for vi in vids:
        p = np.array(mesh_obj.matrix_world @ mesh_obj.data.vertices[vi].co)
        ds = []
        for name, a, b in segs:
            ab = b - a
            t = np.clip(np.dot(p - a, ab) / max(np.dot(ab, ab), 1e-9), 0, 1)
            ds.append((np.linalg.norm(p - (a + t * ab)), name))
        ds.sort()
        best = ds[:2]
        w = [1.0 / max(d, 1e-4) ** 2 for d, _ in best]
        s = sum(w)
        for (d, name), wi in zip(best, w):
            mesh_obj.vertex_groups[name].add([vi], wi / s, "REPLACE")


def rest_to_neutral(mesh_obj, arm, arm_down_deg=8.0, leg_out_deg=None):
    """把 A/T 字站姿改成双臂自然下垂，并设为新的静止姿势。

    动作库的所有姿势都以这个站姿为基准，各角色原始站姿的差异在这里消掉。
    leg_out_deg 不为 None 时，两腿也收拢到外张 leg_out_deg 度，脚掌保持水平
    （A 字站姿两脚分得很开，不收拢的话走路时腿是撇开的）。
    """
    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="POSE")
    for side, sign in (("Left", 1.0), ("Right", -1.0)):
        pb = arm.pose.bones[side + "UpperArm"]
        cur = (pb.bone.tail_local - pb.bone.head_local).normalized()
        a = math.radians(arm_down_deg)
        target = Vector((sign * math.sin(a), 0.0, -math.cos(a)))
        q_arm = cur.rotation_difference(target)
        set_armature_space_rotation(pb, q_arm)
        if leg_out_deg is None:
            continue
        leg = arm.pose.bones[side + "UpperLeg"]
        foot = arm.pose.bones[side + "Foot"]
        cur = (foot.bone.head_local - leg.bone.head_local).normalized()
        a = math.radians(leg_out_deg)
        target = Vector((sign * math.sin(a), cur.y, -math.cos(a))).normalized()
        q_leg = cur.rotation_difference(target)
        set_armature_space_rotation(leg, q_leg)
        set_armature_space_rotation(foot, q_leg.inverted())
    bpy.context.view_layer.update()
    bpy.ops.object.mode_set(mode="OBJECT")

    # 把姿势烘进网格
    mesh_ops.select_only(mesh_obj)
    mod = next(m for m in mesh_obj.modifiers if m.type == "ARMATURE")
    bpy.ops.object.modifier_apply(modifier=mod.name)
    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm


def add_prop_bones(arm, lm):
    """在双手掌心加道具挂点。必须在 rest_to_neutral 之后调用。"""
    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones
    for side in ("Left", "Right"):
        hand = eb[side + "Hand"]
        center = hand.head + (hand.tail - hand.head) * 0.45
        b = eb.new(side + "HandProp")
        b.head = center
        b.tail = center + Vector((0, -0.06 * lm["H"], 0))
        b.parent = hand
        b.use_deform = False
        b.align_roll(Vector((0, 0, 1)))
    bpy.ops.object.mode_set(mode="OBJECT")


def set_armature_space_rotation(pb, q_arm):
    """以骨骼头为轴心，按骨架坐标系的旋转 q_arm 设置姿势（相对父骨骼随动）。"""
    M = pb.bone.matrix_local.to_quaternion()
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = M.inverted() @ q_arm @ M
