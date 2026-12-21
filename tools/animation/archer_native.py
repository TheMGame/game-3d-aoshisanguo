"""Pose keys for the supplied eight-direction archer sprite sheets.

Targets are measured in metres, +X to the archer's left, +Z forward. The
separate directional drawings describe one 3D performance per family.
"""
import json
import struct
from array import array
from dataclasses import dataclass, replace
from math import cos, pi, sin, sqrt

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

UP = Vector((0, 0, 1))
TO_BLENDER = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
LEFT_GRIP = Vector((.021, .076, 0))
RIGHT_NOCK = Vector((-.027, .090, -.005))
GRIP = Vector((-.080, 0, .650))
STRING_X = .113
STRING_Y = .026
NOCK_Z = .709
DRAW_LENGTH = .37
FPS = 30


@dataclass(frozen=True)
class Pose:
    hips: tuple = (0, .858, -.025)
    lean: float = 4
    turn: float = -9
    grip: tuple = (.105, 1.07, .31)
    heading: float = 62
    bank: float = 62
    pitch: float = -9
    draw: float = 0
    recoil: float = 0
    arrow: bool = True
    left_foot: tuple = (.14, .090, .10)
    right_foot: tuple = (-.14, .090, -.10)
    carry_phase: float | None = None
    fall_angles: tuple | None = None
    free_hand: tuple | None = None
    grounded_hands: bool = False
    riding: bool = False


# Opposite contacts sampled from dg-navigation-walk-calm-f-01 on this archer.
# Upper/lower rotations are in Blender world axes. Wrists are forearm-relative.
CARRY_ARMS = {
    "LeftUpperArm": ((.0349,-.3278,-.8034,.4959), (.0375,-.4277,-.7324,.5285)),
    "LeftLowerArm": ((.1222,-.2375,-.5331,.8028), (.1974,-.3112,-.4063,.8361)),
    "LeftHand": ((.9514,.1153,-.1927,.2107), (.9656,.1068,-.208,.1136)),
    "RightUpperArm": ((.0083,.3679,-.7198,.5886), (-.1128,.2393,-.8502,.4553)),
    "RightLowerArm": ((-.1839,.2488,-.2367,.9210), (-.1215,.1561,-.6961,.6901)),
    "RightHand": ((.9628,.0891,.1453,-.2097), (.9742,.0891,.1732,-.1141)),
}


def _mix(rows, tick, times):
    # Interpolate the hand targets before solving the arms. The archer
    # holds at full draw until the release tick.
    i = next((j for j, end in enumerate(times[1:]) if tick <= end), len(times) - 2)
    t = (tick - times[i]) / (times[i + 1] - times[i])
    return [a + (b - a) * t for a, b in zip(rows[i], rows[i + 1])]


def shooting(mounted, tick, times):
    from troop_steps import stance

    base = mounted_pose() if mounted else stance("archer", "shoot")
    # Left grip, torso yaw, bow bank, elevation and string draw. The bow
    # finishes beside the left shoulder and the nock comes back to the jaw.
    rows = [
        (0.085, 1.012, 0.414, -18, 30, -10, 0.00),
        (0.089, 1.117, 0.446, -27, 22, -5, 0.09),
        (0.056, 1.204, 0.515, -39, 13, -1, 0.29),
        (-0.012, 1.267, 0.579, -52, 8, 1, 0.61),
        (-0.092, 1.302, 0.630, -63, 5, 1, 0.88),
        (-0.124, 1.318, 0.640, -68, 4, 1, 0.99),
        (-0.124, 1.320, 0.642, -68, 4, 1, 1.0),
    ]
    if mounted:
        # Keep the lower limb to the archer's right of the mane. Raise the
        # arrow before it passes the ears, then draw on the same sight line.
        rows = [
            (-0.095, 1.147, 0.387, -24, -22, 3, 0.00),
            (-0.100, 1.233, 0.487, -42, -24, 2, 0.29),
            (-0.118, 1.302, 0.630, -63, -22, 1, 0.88),
            (-0.124, 1.320, 0.642, -68, -22, 1, 1.00),
        ]
    release = times[-2]
    x, y, z, turn, bank, pitch, draw = _mix(rows + [rows[-1]], min(tick, release), times[:-1])
    follow = max(0, (tick - release) / (times[-1] - release))
    return replace(
        base,
        grip=(x + 0.015 * follow, y - 0.078 * follow + (0.146 if mounted else 0), z - 0.042 * follow),
        heading=0,
        bank=bank + (-6 if mounted else 11) * follow,
        pitch=pitch - 7 * follow,
        turn=turn + 6 * follow,
        lean=4 - 5 * draw + 2 * follow,
        draw=draw if tick < release else 0,
        arrow=tick < release,
        recoil=0.4 + 0.6 * follow if tick >= release else 0,
    )


def walk_phase(tick, duration):
    # In frames 302420 and 302424 the archer leads with the opposite foot
    # to the two melee rigs. Keep the ankle roll and the arm swing in phase.
    return (tick / duration + 0.5) % 1.0


def archer_pose(name, tick, times):
    from troop_steps import stance, walk_pose

    phase = tick / times[-1]
    if name in ("shoot", "mounted_shoot"):
        return shooting(name == "mounted_shoot", tick, times)
    if name in ("walk", "run"):
        phase = walk_phase(tick, times[-1])
        step = sin(2 * pi * phase)
        body = walk_pose("archer", phase, name == "run")
        # In the side view the bow travels low beside the left hip. Its
        # tips follow the stride; the right hand swings in opposition.
        return replace(
            body,
            grip=(0.320, 0.849 + 0.032 * step**2, 0.050 - 0.194 * step),
            turn=-6 - 7 * step,
            heading=-95,
            pitch=-12,
            bank=92 - 11 * step,
            arrow=False,
            free_hand=(-0.268, 0.768 + 0.054 * step**2, 0.083 + 0.213 * step),
            carry_phase=None,
        )
    if name == "hit":
        t = sin(min(1, tick / 3) * pi / 2)
        return replace(
            stance("archer", "hit"),
            arrow=False,
            turn=-8 - 10 * t,
            lean=-9 - 24 * t,
            grip=(0.374, 0.932 - 0.066 * t, 0.086 - 0.097 * t),
            heading=-82,
            pitch=-62,
            bank=90,
            free_hand=(-0.36 - 0.20 * t, 1.07 + 0.18 * t, 0.073),
        )
    if name == "mounted_idle":
        bounce = sin(4 * pi * phase)
        return replace(
            mounted_pose(),
            hips=(0.009 * sin(2 * pi * phase), 0.99 + 0.014 * bounce, -0.025),
            grip=(0.171, 1.183 + 0.016 * bounce, 0.421),
            turn=-12 + 2 * bounce,
            heading=8,
            bank=28 + 3 * bounce,
            pitch=-13,
            arrow=False,
            free_hand=(-0.16, 1.091, 0.285),
        )

    # Group 17 repeats the readiness check. Groups 18–24 do it once.
    def pulse(a, b):
        return sin(pi * min(1, max(0, (tick - a) / (b - a)))) ** 2

    lift = pulse(times[1] - 4, times[4])
    if name == "idle":
        lift += pulse(times[5] - 4, times[-1])
    breath = sin(2 * pi * phase)
    return replace(
        stance("archer", "idle"),
        turn=-15 - 4 * lift,
        lean=3 + 0.9 * breath,
        grip=(0.116 - 0.027 * lift, 1.009 + 0.012 * breath + 0.055 * lift, 0.414 + 0.018 * lift),
        heading=22 + 5 * lift,
        bank=62 - 15 * lift,
        pitch=-17 + 8 * lift,
        arrow=True,
    )


def _bow_rotation(pose):
    heading, pitch = pose.heading * pi / 180, pose.pitch * pi / 180
    fwd = Vector((sin(heading) * cos(pitch), -cos(heading) * cos(pitch), sin(pitch)))
    top = Quaternion(fwd, pose.bank * pi / 180) @ (UP - fwd * UP.dot(fwd)).normalized()
    return Matrix((-fwd, top.cross(-fwd), top)).transposed().to_quaternion()


def archer_world(arm, pose, grip_bind):
    """Solve both contacts against one bow. Right hand follows the actual string."""
    from build_infantry_motion import solve_hand

    # Use shared torso and leg IK, keeping the gaze forward as the shoulders
    # turn side-on. The low carry and release have separate arm poles.
    world = set_pose(arm, replace(pose, heading=0, bank=0, carry_phase=0), grip_bind)
    bones = arm.data.bones
    bind = grip_bind.inverted() @ bones["LeftHand"].matrix_local.to_quaternion()
    bow = _bow_rotation(pose)
    rotation = bow @ bind
    grip = TO_BLENDER @ Vector(pose.grip)
    pole = Vector((0.45, 0.38, -0.67))
    if pose.free_hand:
        pole = Vector((0.22, 0.72, -0.74))
    contact = solve_hand(arm, world, "Left", grip, rotation, LEFT_GRIP, pole=pole)
    wrist = world["LeftHand"]
    forearm = (wrist.translation - world["LeftLowerArm"].translation).normalized()
    delta = (rotation @ Vector((0, 1, 0))).rotation_difference(forearm)
    if delta.angle > 0.58:
        rotation = Quaternion(delta.axis, delta.angle - 0.58) @ rotation
        world["LeftHand"] = Matrix.LocRotScale(wrist.translation, rotation, None)
        bow = rotation @ bind.inverted()
        contact = world["LeftHand"] @ LEFT_GRIP
    if pose.free_hand:
        solve_hand(arm, world, "Right", TO_BLENDER @ Vector(pose.free_hand), tucked=True)
    else:
        string = contact + bow @ (Vector((STRING_X + DRAW_LENGTH * pose.draw, STRING_Y, NOCK_Z)) - GRIP)
        if pose.recoil:
            # Do not drag the drawing hand forward as the string snaps home.
            string = Vector(
                (
                    -0.161,
                    -0.060 + 0.120 * pose.recoil,
                    1.393 + 0.006 * pose.recoil + (0.146 if pose.hips[1] > 0.94 else 0),
                )
            )
        extension = 1 if pose.recoil else pose.draw
        pole = Vector((-1 + 0.47 * extension, 0.48 + 0.55 * extension, -0.85 + 1.31 * extension))
        solve_hand(arm, world, "Right", string, palm=RIGHT_NOCK, pole=pole)
        tip = world["RightHand"].to_3x3().col[1]
        side = tip.cross(UP).normalized()
        twist = Matrix((side, tip, side.cross(tip))).transposed().to_quaternion()
        solve_hand(arm, world, "Right", string, twist, RIGHT_NOCK, pole=pole)
    return world


def mounted_pose():
    return Pose(hips=(0,.99,-.025), grip=(.105,1.20,.31), turn=-14, bank=68,
                left_foot=(.344,.39,.016), right_foot=(-.344,.39,.016), riding=True)


def leaning_back():
    return replace(Pose(), hips=(0,.79,-.08), lean=-33, grip=(.26,1.09,.23), bank=33, arrow=False)


def falling_keys():
    # Sprite 302595 supplies anticipation, 025612 the settled supine silhouette.
    # Intermediate contacts and their timing are authored for the 3D model.
    keys = [(0, replace(Pose(), arrow=False)), (4, leaning_back())]
    # tick, hips (height/depth), backwards pitch, body roll, ankle positions,
    # bow grip and loose right hand (the arms are posed in upright body space).
    for tick, height, depth, pitch, roll, left, right, grip, hand in [
        (8,.65,-.17,24,3,(.16,.115,.10),(-.19,.12,-.04),(.30,1.15,.19),(-.26,1.14,.10)),
        (12,.40,-.28,47,8,(.19,.125,.16),(-.22,.16,.13),(.38,1.17,.12),(-.35,1.27,.11)),
        (15,.23,-.39,62,13,(.20,.14,.24),(-.24,.22,.20),(.39,1.19,.07),(-.40,1.35,.09)),
        (18,.227,-.43,78,19,(.22,.22,.31),(-.25,.25,.21),(.43,1.14,.00),(-.42,1.45,.10)),
        (21,.242,-.44,74,18,(.24,.15,.32),(-.26,.17,.22),(.44,1.12,-.03),(-.43,1.42,.04)),
        (27,.221,-.45,79,17,(.25,.094,.34),(-.28,.100,.28),(.45,1.09,-.07),(-.43,1.44,-.045)),
    ]:
        keys.append((tick, Pose(hips=(0,height,depth), fall_angles=(pitch,roll), lean=-5,
                                turn=0, heading=90-roll, bank=0, grip=grip, free_hand=hand,
                                arrow=False, left_foot=left, right_foot=right)))
    # After the bow slips free the arms settle beside the head and ribs.
    for index, (tick, key) in enumerate(keys):
        if tick >= 15:
            left, right = {
                15: ((.43,.22,-.60),(-.43,.44,-.71)),
                18: ((.48,.077,-.71),(-.40,.14,-.93)),
                21: ((.49,.11,-.72),(-.39,.17,-.99)),
                27: ((.49,.075,-.74),(-.38,.085,-1.03)),
            }[tick]
            keys[index] = (tick, replace(key, grip=left, free_hand=right, grounded_hands=True))
    keys.append((39, keys[-1][1]))
    return keys


def direction_pose(bone, parent_delta, direction):
    rest = bone.matrix_local.to_quaternion()
    axis = parent_delta @ (bone.tail_local - bone.head_local)
    return axis.rotation_difference(direction) @ parent_delta @ rest


# Chest-relative upper/lower arm roll and forearm-relative wrist orientation,
# sampled on this rig from dg-ranged-idle-to-aim and dg-ranged-aim-center-middle.
DG_ARM = {
    "RightUpperArm": ((.1029,.5652,.1396,.8065), (.6712,.3255,.327,.5801)),
    "RightLowerArm": ((-.3681,.4275,.6676,.4859), (.0027,.7358,.6767,.0246)),
    "RightHand": ((.7316,-.2501,.4853,-.4083), (.8731,.0472,.4702,-.1199)),
    "LeftUpperArm": ((-.2099,-.1642,.151,.9519), (-.6507,.070,.1379,.7434)),
    "LeftHand": ((.9177,-.137,.3012,.2198), (.7883,-.0178,-.5713,.2279)),
}


def bow_bind(assets):
    rest = json.loads((assets / "archer.json").read_text(encoding="utf-8"))["props"]["Bow"]["rest"]
    basis = Matrix(rest["basis"]).transposed()
    return (TO_BLENDER @ basis @ TO_BLENDER.transposed()).to_quaternion()


def set_pose(arm, pose, grip_bind):
    if pose.fall_angles is not None:
        pitch, roll = pose.fall_angles
        rotation = Quaternion((1,0,0), -pitch*pi/180) @ Quaternion(UP, roll*pi/180)
        pivot = TO_BLENDER @ Vector((0,.858,-.025))
        tumble = Matrix.Translation(TO_BLENDER @ Vector(pose.hips)) @ rotation.to_matrix().to_4x4() @ Matrix.Translation(-pivot)
        inverse = tumble.inverted()
        def upright(target):
            return tuple(TO_BLENDER.transposed() @ (inverse @ (TO_BLENDER @ Vector(target))))
        local = replace(pose, hips=(0,.858,-.025), fall_angles=None,
                        left_foot=upright(pose.left_foot), right_foot=upright(pose.right_foot))
        if pose.grounded_hands:
            local = replace(local, grip=upright(pose.grip), free_hand=upright(pose.free_hand))
        return {name: tumble @ matrix for name,matrix in set_pose(arm,local,grip_bind).items()}
    bones = arm.data.bones
    world = {}
    def put(name, rotation, position=None):
        bone = bones[name]
        if position is None:
            offset = bone.parent.matrix_local.inverted() @ bone.head_local
            position = world[bone.parent.name] @ offset
        matrix = rotation.to_matrix().to_4x4()
        matrix.translation = position
        world[name] = matrix

    def body_orientation(yaw, lean):
        return Quaternion(UP, yaw*pi/180) @ Quaternion((1,0,0), lean*pi/180)

    for name, yaw, lean in [
        ("Hips", pose.turn*.30, pose.lean*.25), ("Spine", pose.turn*.70, pose.lean*.72),
        ("Chest", pose.turn, pose.lean), ("Neck", pose.turn*.30, pose.lean*.55),
        ("Head", pose.heading*.90 if pose.bank < 35 else 6, pose.lean*.35),
    ]:
        delta = body_orientation(yaw, lean)
        put(name, delta @ bones[name].matrix_local.to_quaternion(),
            TO_BLENDER @ Vector(pose.hips) if name == "Hips" else None)
    heading = pose.heading*pi/180
    pitch = pose.pitch*pi/180
    forward = Vector((sin(heading)*cos(pitch), -cos(heading)*cos(pitch), sin(pitch)))
    bx = -forward
    bz = (UP - bx * UP.dot(bx)).normalized()
    bz = Quaternion(forward, pose.bank*pi/180) @ bz
    bow_rotation = Matrix((bx, bz.cross(bx), bz)).transposed().to_quaternion()
    grip = TO_BLENDER @ Vector(pose.grip)
    string = grip + bx * (STRING_X - GRIP.x + DRAW_LENGTH*pose.draw)
    if pose.recoil:
        # The hand continues back past the cheek while the string springs forward.
        string += bx * (DRAW_LENGTH + pose.recoil*.16)
        string.z += .045
    extension = max(pose.draw, .95 if pose.recoil else 0)
    chest = world["Chest"].to_quaternion()
    guide = {name: Quaternion(low).slerp(Quaternion(high), extension)
             for name, (low, high) in DG_ARM.items()}
    for side, sign in (("Left", 1), ("Right", -1)):
        shoulder = bones[side+"Shoulder"]
        torso = world["Chest"].to_quaternion() @ bones["Chest"].matrix_local.to_quaternion().inverted()
        put(shoulder.name, torso @ shoulder.matrix_local.to_quaternion())
        if pose.carry_phase is not None:
            # Let the bow follow the hand. The wrist and shaft keep their
            # relaxed relationship while the arm swings from the shoulder.
            for part in ("UpperArm", "LowerArm", "Hand"):
                name = side + part
                low, high = CARRY_ARMS[name]
                rotation = Quaternion(low).slerp(Quaternion(high), pose.carry_phase)
                if part == "Hand":
                    rotation = world[side+"LowerArm"].to_quaternion() @ rotation
                put(name, rotation)
        for leg in ((True,) if pose.carry_phase is not None else (False, True)):
            upper, lower, tip = [bones[side + suffix] for suffix in
                                 (("UpperLeg","LowerLeg","Foot") if leg else ("UpperArm","LowerArm","Hand"))]
            parent = upper.parent
            origin = world[parent.name] @ (parent.matrix_local.inverted() @ upper.head_local)
            if leg:
                target = TO_BLENDER @ Vector(pose.left_foot if sign == 1 else pose.right_foot)
                pole = Vector((sign * (0.52 if pose.riding else 0.25), -1, .03))
                end_rotation = tip.matrix_local.to_quaternion()
            else:
                if sign == 1:
                    end_rotation = bow_rotation @ grip_bind.inverted() @ tip.matrix_local.to_quaternion()
                    target = grip - end_rotation @ LEFT_GRIP
                else:
                    target = string
                    if pose.free_hand is not None:
                        target = TO_BLENDER @ Vector(pose.free_hand)
                    elif not pose.arrow and not pose.recoil:
                        # A relaxed arm swings beside the belt, clear of the cuirass.
                        target = origin + Vector((-.065, -.13 - .18*pose.left_foot[2], -.37))
                pole = Vector((sign, -.50 + .65*extension, -.65 + .90*extension))
            axis = (target-origin).normalized()
            a = (lower.head_local-upper.head_local).length
            distal = lower.matrix_local.inverted() @ tip.head_local
            if not leg and sign < 0:
                # Solve to the fingers with the wrist held at the reference bend.
                distal += guide["RightHand"] @ RIGHT_NOCK
            b = distal.length
            distance = max(abs(a-b)+.001, min((target-origin).length, a+b-.0001))
            reach = (a*a-b*b+distance*distance)/(2*distance)
            outward = (pole - axis*pole.dot(axis)).normalized()
            joint = origin + axis*reach + outward*sqrt(max(0,a*a-reach*reach))
            parent_delta = world[parent.name].to_quaternion() @ parent.matrix_local.to_quaternion().inverted()
            distal_direction = origin + axis*distance - joint
            if leg:
                upper_rot = direction_pose(upper, parent_delta, joint-origin)
                lower_rot = direction_pose(lower, upper_rot @ upper.matrix_local.to_quaternion().inverted(),
                                           distal_direction)
            else:
                upper_ref = chest @ guide[upper.name]
                upper_rot = (upper_ref @ Vector((0,1,0))).rotation_difference(joint-origin) @ upper_ref
                lower_ref = (end_rotation @ guide["LeftHand"].inverted() if sign == 1
                             else chest @ guide["RightLowerArm"])
                lower_rot = (lower_ref @ distal).rotation_difference(distal_direction) @ lower_ref
                if sign < 0:
                    end_rotation = lower_rot @ guide["RightHand"]
            put(upper.name, upper_rot)
            put(lower.name, lower_rot)
            put(tip.name, end_rotation)
            if not leg and sign == 1:
                # Use the solved grip when the left arm reaches its extension limit.
                string += (world[tip.name] @ LEFT_GRIP) - grip
            if leg:
                toes = bones[side+"Toes"]
                put(toes.name, toes.matrix_local.to_quaternion())
    return world


def add_arrow():
    # Axial coordinates run from the nock toward the point along local -X.
    mesh = bpy.data.meshes.new("ArrowMesh")
    verts, faces, materials = [], [], []
    for center, radius in [(0,.008), (-.63,.008), (-.64,.020), (-.71,.001)]:
        for j in range(6):
            verts.append((center, radius*cos(j*pi/3), radius*sin(j*pi/3)))
    for ring in range(3):
        for j in range(6):
            k = (j+1)%6
            faces.append((6*ring+j,6*ring+k,6*ring+k+6,6*ring+j+6))
            materials.append(int(ring > 0))
    for j in range(3):
        y, z = cos(j*2*pi/3), sin(j*2*pi/3)
        v = len(verts)
        verts.extend([(-.018,0,0),(-.025,.027*y,.027*z),(-.115,0,0)])
        faces.append((v,v+1,v+2))
        materials.append(2)
    mesh.from_pydata(verts, [], faces)
    for name, color in [("Shaft",(.27,.13,.047,1)),("Point",(.17,.19,.20,1)),("Fletching",(.46,.06,.035,1))]:
        mat = bpy.data.materials.new(name)
        mat.diffuse_color = color
        mat.use_nodes = True
        mat.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value = color
        mesh.materials.append(mat)
    for polygon, index in zip(mesh.polygons, materials):
        polygon.material_index = index
    obj = bpy.data.objects.new("NockedArrow", mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def add_hand_shapes(arm):
    # The low-poly hands share a single bone each. Curl the distal fingers
    # around the grip/string in hand-local space while keeping the wrist fixed.
    body = next(obj for obj in arm.children if obj.type == "MESH")
    body.shape_key_add(name="Basis")
    for side, sign in (("Left", 1), ("Right", -1)):
        name = side + "Hand"
        shape = body.shape_key_add(name=side + "Grip", from_mix=False)
        group = body.vertex_groups[name].index
        bone_to_mesh = body.matrix_world.inverted() @ arm.matrix_world @ arm.data.bones[name].matrix_local
        mesh_to_bone = bone_to_mesh.inverted()
        radius = .024 if side == "Left" else .020
        for vertex in body.data.vertices:
            if not any(g.group == group and g.weight > .25 for g in vertex.groups):
                continue
            point = mesh_to_bone @ vertex.co
            travel = point.y - .076
            if travel <= 0:
                continue
            angle = min(travel / radius, 2.85)
            offset = point.x * sign
            point.x = sign * (radius + (offset - radius) * cos(angle))
            point.y = .076 + (radius - offset) * sin(angle)
            shape.data[vertex.index].co = bone_to_mesh @ point
    return body.name


def native_bow(arm, path, grip_bind):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(path))
    bow = next(o for o in set(bpy.data.objects) - before if o.type == "MESH")
    bow.name = "NativeBow"
    # Split the existing string at its nock and retain UVs on both halves.
    bm = bmesh.new()
    bm.from_mesh(bow.data)
    bmesh.ops.bisect_plane(
        bm,
        geom=list(bm.verts) + list(bm.edges) + list(bm.faces),
        plane_co=(0, 0, NOCK_Z),
        plane_no=(0, 0, 1),
        dist=0.00001,
    )
    bm.to_mesh(bow.data)
    bm.free()
    bow.shape_key_add(name="Basis")
    drawn = bow.shape_key_add(name="Draw")
    # The arrow rests just above the fist, to one side of the riser.
    # Keep each string segment straight all the way to the moving limb tip.
    for i, v in enumerate(drawn.data):
        x, _, z = v.co
        h = min(1.0, abs(z - 0.65) / 0.557)
        end = 1.207 if z > NOCK_Z else 0.093
        f = min(1.0, abs(z - NOCK_Z) / abs(end - NOCK_Z))
        string = max(0.0, min(1.0, (x - 0.070) / 0.037))
        v.co.y += string * (1 - f) * STRING_Y
        bow.data.vertices[i].co.y = v.co.y
        bow.data.shape_keys.key_blocks["Basis"].data[i].co.y = v.co.y
        v.co.x += 0.11 * h * h * (1 - string) + string * (0.11 * f + (1 - f) * DRAW_LENGTH)
        v.co.z -= 0.096 * ((z - 0.65) * h * (1 - string) + (end - 0.65) * f * string)
    bone = arm.data.bones["LeftHand"]
    rest = grip_bind.to_matrix().to_4x4()
    rest.translation = bone.matrix_local @ LEFT_GRIP - grip_bind @ GRIP
    bow.parent = arm
    bow.parent_type = "BONE"
    bow.parent_bone = bone.name
    bpy.context.view_layer.update()
    bow.matrix_world = rest
    arrow = add_arrow()
    arrow.parent = bow
    arrow.location = (STRING_X,STRING_Y,NOCK_Z)


def stash(owner, name):
    data = owner.animation_data
    action = data.action
    slot = getattr(data, "action_slot", None)
    data.action = None
    track = data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 0, action)
    if slot is not None:
        strip.action_slot = slot
    track.mute = True


def _fall_world(arm, pose, grip_bind, tick):
    # Keep the bow beside the left hip as the knees buckle. Release at tick 12.
    if tick <= 4:
        from troop_steps import ground_pose

        reaction = archer_pose("hit", tick, [0, 4])
        return archer_world(arm, ground_pose(arm, reaction), grip_bind)
    pitch, roll = pose.fall_angles
    settle = min(1.0, max(0.0, (tick - 12) / 6))
    pose = replace(pose, fall_angles=(pitch + 14.5 * settle, roll))
    if tick in (8, 12):
        grip = (0.41, 0.73, 0.02) if tick == 8 else (0.48, 0.50, -0.19)
        hand = (-0.51, 1.04, -0.12) if tick == 8 else (-0.44, 0.83, -0.40)
        return archer_world(
            arm, replace(pose, grip=grip, free_hand=hand, heading=-83, pitch=-72, bank=86), grip_bind
        )
    from build_infantry_motion import solve_hand

    world = set_pose(arm, pose, grip_bind)
    for side, target in (("Left", pose.grip), ("Right", pose.free_hand)):
        solve_hand(
            arm,
            world,
            side,
            TO_BLENDER @ Vector(target),
            pole=Vector((1 if side == "Left" else -1, -0.4, 0.2)),
        )
    return world


def _drop_bow(arm, grip_bind, count):
    bone = arm.data.bones["LeftHand"]
    bind = grip_bind.to_matrix().to_4x4()
    bind.translation = bone.matrix_local @ LEFT_GRIP - grip_bind @ GRIP
    long_axis = Vector((-0.20, 0.98, 0)).normalized()
    side_axis = long_axis.cross(UP)
    flat = Matrix((side_axis, -side_axis.cross(long_axis), long_axis)).transposed()
    rest = flat.to_4x4()
    rest.translation = Vector((0.72, 0.48, 0.031)) - flat @ GRIP
    # During release the wrist is rotating. Sample its actual interpolated
    # transform each tick so the bow follows an independent arc to the ground.
    transforms = []
    for tick in range(count + 1):
        bpy.context.scene.frame_set(tick)
        hand = arm.pose.bones[bone.name].matrix
        if tick <= 12:
            release = hand @ bone.matrix_local.inverted() @ bind
        fraction = min(1.0, max(0.0, (tick - 12) / 9))
        held = release.lerp(rest, fraction)
        held.translation.z += 0.11 * sin(pi * fraction)
        held.translation.x += 0.105 * sin(pi * fraction) + 0.085 * sin(pi * fraction) ** 0.45
        relative = hand.inverted() @ held @ TO_BLENDER.to_4x4()
        transforms.append((tuple(relative.translation), relative.to_quaternion()))
    return transforms


def bake_native(arm, assets, folder):
    import riding
    groups = json.loads((folder / "帧组索引.json").read_text(encoding="utf-8"))["groups"]
    body_name = add_hand_shapes(arm)
    body = bpy.data.objects[body_name]
    seated = body.shape_key_add(name="Riding", from_mix=False)
    grip_bind = bow_bind(assets)
    native_bow(arm, assets / "bow.glb", grip_bind)
    bpy.context.scene.render.fps = FPS
    # Linear interpolation preserves the two-frame release and the indexed holds.
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
    actions, equipment, dropped_bow = [], {}, []
    from troop_steps import gait_properties, ground_fall, ground_pose, roll_feet

    clips = [
        ("idle", "持弓待机", 17, 8, True),
        ("idle_alt18", "持弓待机 · 单次提弓", 18, 4, True),
        ("walk", "持弓步行", 0, 8, True),
        ("run", "持弓跑步", 0, 8, True),
        ("shoot", "步射", 25, 8, False),
        ("mounted_idle", "骑姿持弓", 9, 7, True),
        ("mounted_walk", "策马飞驰", 9, 7, True),
        ("mounted_shoot", "骑射", 33, 5, False),
        ("hit", "后仰姿势", 41, 1, False),
        ("death", "倒地", 41, 0, False),
    ]
    for name, label, group, count, loop in clips:
        arm.animation_data_create().action = bpy.data.actions.new(name)
        reference = f"弓兵 · 第 {group}–{group + 7} 组"
        if name == "idle":
            reference = "弓兵 · 第 17 组"
        elif name == "idle_alt18":
            reference = "弓兵 · 第 18–24 组"
        elif name == "run":
            reference += " · 跑步变体"
        if name == "death":
            corpse = folder.parents[1] / "其他对象与特效/战斗特效与其他对象/地面尸体"
            first_ground = json.loads((corpse / "帧组索引.json").read_text(encoding="utf-8"))["groups"][32][
                "frames"
            ][0]["file"]
            if first_ground != "025612.png" or not (corpse / first_ground).is_file():
                raise ValueError("Expected the first archer ground pose in group 32")
            key_poses = falling_keys()
            ticks = key_poses[-1][0]
            frame_times = [i / FPS for i in range(ticks + 1)]
            reference = "弓兵 302595 · 地面尸体第 32 组 025612"
        else:
            frames = groups[group]["frames"]
            if len(frames) != count or any(not (folder / f["file"]).is_file() for f in frames):
                raise ValueError(f"Unexpected sprite sequence in group {group}")
            times = [0]
            for frame in frames:
                times.append(times[-1] + frame["raw_fields"][1])
            ticks = times[-1]
            frame_times = [t / FPS for t in times[:-1]]
            posture = "mounted_idle" if name == "mounted_walk" else name
            key_poses = [(t, archer_pose(posture, 0 if name == "mounted_walk" else t, times)) for t in range(ticks + 1)]
        previous = {}
        for time, pose in key_poses:
            if name == "death":
                world = _fall_world(arm, pose, grip_bind, time)
            else:
                if not name.startswith("mounted"):
                    pose = ground_pose(arm, pose)
                world = archer_world(arm, pose, grip_bind)
                if name.startswith("mounted"):
                    riding.seat(world, name, time)
                    if name == "mounted_idle" and time == 0:
                        riding.fit_seated_cloth(arm, body, world, seated)
                if name in ("walk", "run"):
                    roll_feet(world, walk_phase(time, ticks), name == "run")
            for bone in arm.pose.bones:
                rest = bone.bone.matrix_local
                matrix = world[bone.name]
                if bone.parent:
                    rest = bone.parent.bone.matrix_local.inverted() @ rest
                    matrix = world[bone.parent.name].inverted() @ matrix
                local = rest.inverted() @ matrix
                if not bone.parent:
                    bone.location = local.translation
                    bone.keyframe_insert(data_path="location", frame=time, group=bone.name)
                q = local.to_quaternion()
                if bone.name in previous:
                    q.make_compatible(previous[bone.name])
                previous[bone.name] = q.copy()
                bone.rotation_quaternion = q
                bone.keyframe_insert(data_path="rotation_quaternion", frame=time, group=bone.name)
        if name == "death":
            ground_fall(arm, body_name, key_poses[-2][0], ticks)
            dropped_bow = _drop_bow(arm, grip_bind, ticks)
            key_poses = [(t, key_poses[0][1]) for t in range(ticks + 1)]
            bpy.context.scene.frame_set(0)
        stash(arm, name)
        equipment[name] = key_poses
        actions.append(dict(name=name, label=label, reference=reference,
                            **gait_properties("archer", name),
                            duration=ticks/FPS, frames=len(frame_times), frame_times=frame_times, frame_step=1/FPS,
                            section="骑姿" if name.startswith("mounted") else "受击与倒地" if name in {"hit", "death"} else "步战",
                            loop=loop, direction=7, props=["NativeBow","Quiver"]))
    return actions, (equipment, body_name, dropped_bow)


def bake_equipment(path, baked):
    equipment, body_name, dropped_bow = baked
    # The bow belongs to the hand bone. Store its morph and arrow tracks directly
    # in the same clip so timeline seeks and changing actions restore exact poses.
    data = path.read_bytes()
    size, = struct.unpack_from("<I", data, 12)
    doc = json.loads(data[20:20+size])
    binary = bytearray(data[28+size:])
    ids = {node["name"]: i for i, node in enumerate(doc["nodes"])}
    def accessor(rows, kind, bounds=False):
        values = array("f", (component for row in rows for component in row))
        view = len(doc["bufferViews"])
        doc["bufferViews"].append(dict(buffer=0, byteOffset=len(binary), byteLength=len(values)*4))
        binary.extend(values.tobytes())
        entry = dict(bufferView=view, componentType=5126, type=kind, count=len(rows))
        if bounds:
            entry.update(min=[min(values)], max=[max(values)])
        doc["accessors"].append(entry)
        return len(doc["accessors"])-1

    for clip in doc["animations"]:
        keys = equipment[clip["name"]]
        time = accessor([(tick/FPS,) for tick, _ in keys], "SCALAR", True)
        # Some exporter versions emit a default zero shape-key track.
        clip["channels"] = [c for c in clip["channels"] if c["target"]["node"] not in
                            (ids["NativeBow"], ids["NockedArrow"], ids[body_name])]
        # glTF stores morph target weights interleaved in a SCALAR accessor.
        fingers = []
        for tick, pose in keys:
            grip = max(.08, .98-(tick-12)*.14) if clip["name"] == "death" and tick>12 else .98
            right = .67 if clip["name"] in ("mounted_idle", "mounted_walk") else .92 if pose.arrow else .18
            fingers.extend([(grip,), (right,), (float(clip["name"].startswith("mounted")),)])
        weights = accessor(fingers, "SCALAR")
        clip["channels"].append(dict(sampler=len(clip["samplers"]), target=dict(node=ids[body_name], path="weights")))
        clip["samplers"].append(dict(input=time, output=weights, interpolation="LINEAR"))
        channels = [
            ("NativeBow", "weights", "SCALAR", [(p.draw,) for _,p in keys], "LINEAR"),
            ("NockedArrow", "translation", "VEC3", [(STRING_X+DRAW_LENGTH*p.draw,NOCK_Z,-STRING_Y) for _,p in keys], "LINEAR"),
            ("NockedArrow", "scale", "VEC3", [(1.,)*3 if p.arrow else (.0001,)*3 for _,p in keys], "STEP"),
        ]
        bow = doc["nodes"][ids["NativeBow"]]
        if clip["name"] == "death":
            origins = [row[0] for row in dropped_bow]
            rotations = []
            previous = None
            for _, q in dropped_bow:
                if previous is not None:
                    q.make_compatible(previous)
                rotations.append((q.x,q.y,q.z,q.w))
                previous = q
        else:
            origins = [bow["translation"]] * len(keys)
            rotations = [bow["rotation"]] * len(keys)
        channels.extend([("NativeBow","translation","VEC3",origins,"LINEAR"),
                         ("NativeBow","rotation","VEC4",rotations,"LINEAR")])
        for node, prop, kind, rows, interp in channels:
            clip["channels"].append(dict(sampler=len(clip["samplers"]), target=dict(node=ids[node],path=prop)))
            clip["samplers"].append(dict(input=time, output=accessor(rows, kind), interpolation=interp))
    doc["buffers"][0]["byteLength"] = len(binary)
    header = json.dumps(doc, separators=(",", ":")).encode()
    header += b" " * (-len(header)%4)
    length = 28+len(header)+len(binary)
    path.write_bytes(struct.pack("<4sIIII", b"glTF", 2, length, len(header), 0x4E4F534A)
                     +header+struct.pack("<II", len(binary), 0x004E4942)+binary)
