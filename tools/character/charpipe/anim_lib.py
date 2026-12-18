"""把与角色无关的姿势描述写成 Blender 动作。

姿势 = {骨骼名: (rx, ry, rz) 角度}，外加可选的 "_hips": (x, y, z) 臀部位移，单位是静止时骨盆离地高度（约等于腿长），
这样蹲、跪、倒地的下沉量对高矮不同的角色都成立。

旋转按骨架坐标轴给出，以骨骼头为轴心，并且随父骨骼一起转（相对父骨骼）。
基准姿势是 rig_humanoid.rest_to_neutral 之后的双臂下垂站姿。坐标轴：
  X 指向角色左侧，Y 指向角色后方（角色面朝 -Y），Z 向上。
常用符号（左侧肢体；右侧用 mirror 自动镜像）：
  rx > 0：下垂的手臂和腿向后摆；躯干和头向前倾；脚尖向下
  rx < 0：手臂和腿向前抬；肘弯曲（前臂向前）用小臂 rx < 0
  小腿 rx > 0：屈膝
  ry < 0：左臂、左腿向外张开；躯干 ry > 0 向角色左侧倾斜
  rz > 0：绕竖直轴转向角色左侧
"""
import math

import bpy
from mathutils import Euler, Quaternion, Vector

HIPS_KEY = "_hips"


def mirror_name(n):
    if n.startswith("Left"):
        return "Right" + n[4:]
    if n.startswith("Right"):
        return "Left" + n[5:]
    return n


def mirror(pose):
    """左右镜像一个姿势。"""
    out = {}
    for k, v in pose.items():
        if k == HIPS_KEY:
            out[k] = (-v[0], v[1], v[2])
        else:
            out[mirror_name(k)] = (v[0], -v[1], -v[2])
    return out


def sym(part, rx=0.0, ry=0.0, rz=0.0):
    """左右对称地设置一对肢体，参数按左侧给。"""
    return {"Left" + part: (rx, ry, rz), "Right" + part: (rx, -ry, -rz)}


def left(part, rx=0.0, ry=0.0, rz=0.0):
    return {"Left" + part: (rx, ry, rz)}


def right(part, rx=0.0, ry=0.0, rz=0.0):
    """参数按左侧的符号约定给，内部自动镜像。"""
    return {"Right" + part: (rx, -ry, -rz)}


def P(*parts, hips=None, **bones):
    """合并多个姿势片段。后面的覆盖前面的。"""
    out = {}
    for p in parts:
        out.update(p)
    out.update(bones)
    if hips is not None:
        out[HIPS_KEY] = hips
    return out


def blend(a, b, t):
    """两个姿势线性混合（逐轴插值角度），用于生成过渡帧。"""
    keys = set(a) | set(b)
    out = {}
    for k in keys:
        va = a.get(k, (0.0, 0.0, 0.0))
        vb = b.get(k, (0.0, 0.0, 0.0))
        out[k] = tuple(x + (y - x) * t for x, y in zip(va, vb))
    return out


def _arm_quat(rot_deg):
    return Euler([math.radians(a) for a in rot_deg], "XYZ").to_quaternion()


def _auto_clavicle(qs, pose):
    """手臂抬过 60° 时锁骨跟着上提一部分（最多 30°），上臂相应少转，手臂最终朝向不变。

    只靠肩关节把手臂举过头顶，肩膀一圈的蒙皮会被拉扯变形。姿势里显式写了 *Shoulder 的不处理。
    """
    for side, sign in (("Left", 1.0), ("Right", -1.0)):
        sh, ua = side + "Shoulder", side + "UpperArm"
        if sh in pose or sh not in qs or ua not in qs:
            continue
        d = qs[ua] @ Vector((0.0, 0.0, -1.0))
        elev = math.degrees(math.acos(max(-1.0, min(1.0, -d.z))))
        if elev <= 60.0:
            continue
        q_sh = Quaternion((0.0, 1.0, 0.0), math.radians(-sign * min((elev - 60.0) * 0.35, 30.0)))
        qs[sh] = q_sh
        qs[ua] = q_sh.inverted() @ qs[ua]


def build_action(arm, spec, clavicle=True):
    """spec: {"name", "fps", "loop", "keys": [(frame, pose), ...]}。返回 Blender Action。"""
    name = spec["name"]
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if arm.animation_data is None:
        arm.animation_data_create()
    arm.animation_data.action = act

    pbs = [pb for pb in arm.pose.bones if pb.bone.use_deform]
    rest_q = {pb.name: pb.bone.matrix_local.to_quaternion() for pb in pbs}
    hips_rest = arm.pose.bones["Hips"].bone.matrix_local.to_quaternion()
    pelvis_h = arm.pose.bones["Hips"].bone.head_local.z
    prev = {}
    for frame, pose in spec["keys"]:
        qs = {pb.name: _arm_quat(pose.get(pb.name, (0.0, 0.0, 0.0))) for pb in pbs}
        if clavicle:
            _auto_clavicle(qs, pose)
        for pb in pbs:
            q_arm = qs[pb.name]
            M = rest_q[pb.name]
            q = M.inverted() @ q_arm @ M
            if pb.name in prev and prev[pb.name].dot(q) < 0:
                q.negate()
            prev[pb.name] = q
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = q
            pb.keyframe_insert("rotation_quaternion", frame=frame, group=pb.name)
        hips = Vector(pose.get(HIPS_KEY, (0.0, 0.0, 0.0))) * pelvis_h
        hb = arm.pose.bones["Hips"]
        hb.location = hips_rest.inverted() @ hips
        hb.keyframe_insert("location", frame=frame, group="Hips")

    act.frame_range = (spec["keys"][0][0], spec["keys"][-1][0])
    act.use_frame_range = True
    act["loop"] = bool(spec.get("loop", False))
    act["fps"] = spec.get("fps", 30)
    return act


def clear_pose(arm):
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
        pb.scale = Vector((1, 1, 1))
