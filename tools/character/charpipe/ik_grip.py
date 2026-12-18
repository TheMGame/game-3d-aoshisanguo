"""双手握持：工具由右手 FK 动作决定位置和朝向，再用 IK 让双手都握到柄上，烘焙成关键帧。

工具柄沿右手道具挂点（RightHandProp）的 +Y 方向，右手握在挂点处，左手握在柄上距右手 offset 米处。
动作是按「双臂下垂站姿」手写的，右手常常在胯外侧、柄沿身体右侧伸出去，左手根本够不着。
所以逐帧以工具头为支点转动工具柄（工具头落点不变，锄地时锄头照样砸到地上），
直到双手都够得着，再分别对两只手做 IK。
锁骨不参与 IK，否则 IK 会把锁骨大幅转向胸口，肩膀被拉进身体里。
烘焙后删除约束，导出的动作只含普通关键帧，游戏端不需要 IK。
"""
import bpy
from mathutils import Matrix, Vector

from . import mesh_ops

ARM_BONES = ("UpperArm", "LowerArm", "Hand")


def _reach(arm, side):
    """肩关节到拳心的最大距离（手臂伸直）。"""
    b = arm.data.bones
    return ((b[side + "LowerArm"].head_local - b[side + "UpperArm"].head_local).length
            + (b[side + "Hand"].head_local - b[side + "LowerArm"].head_local).length
            + (b[side + "HandProp"].head_local - b[side + "Hand"].head_local).length)


def _project_ball(p, c, r):
    d = p - c
    return p if d.length <= r else c + d.normalized() * r


def _tool_shift(R, y, pref, sl, sr, rl, rr):
    """最小平移 δ，使右手握点 R+δ、左手握点 R+δ+y·pref 都在各自肩膀的可达范围内。"""
    c1, c2 = sl - R - y * pref, sr - R
    d = Vector()
    for _ in range(80):
        d = _project_ball(_project_ball(d, c1, rl), c2, rr)
    return d


def _pivot_handle(R, y, pref, head, sl, sr, rl, rr):
    """工具头 B = R + y·head 不动，调整柄方向 y，使右手握点在右肩可达范围内、
    左手握点（距右手 pref）在左肩可达范围内。返回新的 (右手握点, 柄方向)。"""
    B = R + y * head
    for _ in range(80):
        r = _project_ball(B - y * head, sr, rr)
        y = (B - r).normalized()
        lp = _project_ball(B - y * (head - pref), sl, rl)
        y = (B - lp).normalized()
    return B - y * head, y


def _world_empty(name):
    e = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(e)
    e.rotation_mode = "QUATERNION"
    e.animation_data_create()
    return e


def _pole(arm, side, sign, height):
    """肘部朝外、朝后、略向下。挂在 Chest 上随上身移动。"""
    elbow = arm.data.bones[side + "LowerArm"].head_local
    e = bpy.data.objects.new(side + "ElbowPole", None)
    bpy.context.scene.collection.objects.link(e)
    e.parent = arm
    e.parent_type = "BONE"
    e.parent_bone = "Chest"
    e.matrix_parent_inverse = Matrix.Translation((0, -arm.data.bones["Chest"].length, 0))
    e.matrix_basis = (arm.data.bones["Chest"].matrix_local.inverted()
                      @ Matrix.Translation(elbow + Vector((sign * 0.25 * height, 0.15 * height, -0.1 * height))))
    return e


def _hand_from_prop(arm, side):
    """静止姿势下，手骨尾部坐标系相对挂点坐标系的变换。"""
    b = arm.data.bones
    hand = b[side + "Hand"]
    return (b[side + "HandProp"].matrix_local.inverted() @ hand.matrix_local
            @ Matrix.Translation((0, hand.length, 0)))


def bake_two_hand_grip(arm, offsets, height):
    """offsets: {动作名: (左手距右手的柄上距离, 右手到工具头的距离)}，单位米。"""
    sc = bpy.context.scene
    reach = {s: _reach(arm, s) * 0.97 for s in ("Left", "Right")}
    tgt = {s: _world_empty(s + "GripTarget") for s in ("Left", "Right")}
    poles = {"Left": _pole(arm, "Left", 1.0, height), "Right": _pole(arm, "Right", -1.0, height)}
    iks = {}
    hand_off = {s: _hand_from_prop(arm, s) for s in ("Left", "Right")}
    for side in ("Left", "Right"):
        # 末端是手骨（含尾部）：手、前臂、上臂；锁骨不在链里
        pb = arm.pose.bones[side + "Hand"]
        ik = pb.constraints.new("IK")
        ik.target = tgt[side]
        ik.pole_target = poles[side]
        ik.pole_angle = 0.0
        ik.use_tail = True
        ik.chain_count = 3
        ik.iterations = 300
        ik.use_rotation = True  # 拳心朝向跟工具柄一致
        ik.mute = True
        iks[side] = ik

    mesh_ops.select_only(arm)
    bpy.ops.object.mode_set(mode="POSE")
    for b in arm.pose.bones:
        b.select = any(b.name == s + n for s in ("Left", "Right") for n in ARM_BONES)
    for act_name, (pref, head) in offsets.items():
        act = bpy.data.actions.get(act_name)
        if act is None:
            continue
        arm.animation_data.action = act
        s, e = (int(x) for x in act.frame_range)
        for side in tgt:
            tgt[side].animation_data.action = bpy.data.actions.new(f"{act_name}_{side}_grip_target")
        moved = 0.0
        # 先按 FK 求每帧工具位置（IK 静音），写到目标空物体上
        for f in range(s, e + 1):
            sc.frame_set(f)
            m = arm.matrix_world @ arm.pose.bones["RightHandProp"].matrix
            R = m.translation.copy()
            y = m.col[1].xyz.normalized()
            sl = arm.matrix_world @ arm.pose.bones["LeftUpperArm"].head
            sr = arm.matrix_world @ arm.pose.bones["RightUpperArm"].head
            r, y2 = _pivot_handle(R, y, pref, head, sl, sr, reach["Left"], reach["Right"])
            # 只转柄还够不着（工具头太远）：再整体平移最小距离
            r = r + _tool_shift(r, y2, pref, sl, sr, reach["Left"], reach["Right"])
            moved = max(moved, (r + y2 * head - (R + y * head)).length)
            # 柄方向从 y 转到 y2：整个工具坐标系跟着转
            rot = y.rotation_difference(y2).to_matrix().to_4x4()
            tool = Matrix.Translation(r) @ rot @ Matrix(m.to_3x3()).to_4x4()
            for side, along in (("Right", 0.0), ("Left", pref)):
                mt = Matrix.Translation(y2 * along) @ tool @ hand_off[side]
                tgt[side].location = mt.translation
                tgt[side].rotation_quaternion = mt.to_quaternion()
            for side in tgt:
                tgt[side].keyframe_insert("location", frame=f)
                tgt[side].keyframe_insert("rotation_quaternion", frame=f)
        print(f"GRIP {act_name}: 工具头最大偏移 {moved:.3f} m")
        for ik in iks.values():
            ik.mute = False
        bpy.ops.nla.bake(
            frame_start=s, frame_end=e, step=1,
            only_selected=True, visual_keying=True,
            clear_constraints=False, clear_parents=False,
            use_current_action=True, clean_curves=False,
            bake_types={"POSE"},
        )
        for ik in iks.values():
            ik.mute = True
    bpy.ops.object.mode_set(mode="OBJECT")
    for side in ("Left", "Right"):
        arm.pose.bones[side + "Hand"].constraints.remove(iks[side])
        bpy.data.objects.remove(tgt[side], do_unlink=True)
        bpy.data.objects.remove(poles[side], do_unlink=True)
    for a in list(bpy.data.actions):
        if a.name.endswith("_grip_target"):
            bpy.data.actions.remove(a)


# 旧名字，build_character.py 还在用
bake_left_hand_grip = bake_two_hand_grip
