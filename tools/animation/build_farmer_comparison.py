"""Build the independent comparison farmer from the project's own body mesh."""

import json
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation, Slerp

from build_farmer_motion import (BASKET_OFFSET, BASKET_ROTATION, BASKET_STRAP, EXTERNAL_PROPS, FARM_TOOLS, Glb,
                                HAT_FIT, HIDDEN, MOTION_DISPLAY, PROP_SCALE, Rig, add_clip, add_prop_tracks, fit_back_hats, fit_released_props,
                                prop_mount, static_hat_mounts, strap_geometry, transform)
from farmer_frames import (CHOP_MOTIONS, Pose, chopping_clips, choreograph, clips, euler,
                           sowing, tilling, vec, work_pose)
from farmer_walk_controls import ease, foot_target, shoe_contacts


CHARACTERS = Path(__file__).resolve().parents[2] / "client/assets/characters"
SOURCE = CHARACTERS / "farmer_skt60/farmer_animated.glb"
OUTPUT = CHARACTERS / "farmer_work_rig"
FPS = 30
HAT_FILE = "../farmer/hat.glb"
PROPS = {
    "Hat": ("Head", "HeadwearSocket", HAT_FILE),
    "CarryBasket": ("Spine2", "BackLoadSocket", "../farmer/basket.glb"),
    "SeedBasket": ("LeftHand", "LeftCarrySocket", "../farmer/basket.glb"),
    "Hoe": ("RightHand", "RightToolSocket", "../farmer/hoe.glb"),
    "Sickle": ("RightHand", "RightToolSocket", "../farmer/sickle.glb"),
    "Cup": ("RightHand", "RightToolSocket", EXTERNAL_PROPS["Cup"]),
    "Hammer": ("RightHand", "RightToolSocket", EXTERNAL_PROPS["Hammer"]),
    "Shovel": ("RightHand", "RightToolSocket", EXTERNAL_PROPS["Shovel"]),
    "Axe": ("RightHand", "RightToolSocket", EXTERNAL_PROPS["Axe"]),
}
# Push the front of the straps away from the coat while keeping their ends on the basket.
WORK_STRAP = BASKET_STRAP + np.array([0, .05, .25, .65, 1, 1, 1, .7, .22, .05, 0])[:, None] * vec(.012, 0, .037)


def standing(phase):
    shift = np.sin(phase * np.pi * 2)
    breath = 1 - np.cos(phase * np.pi * 2)
    return Pose(hips=(shift * .018, .872 + .004 * breath, 0),
                pelvis=(1, shift * 4, -shift * 2),
                chest=(4 + breath, -shift * 5, shift * 3),
                head=(-4, 8 * np.sin(phase * np.pi * 4), -shift * 2),
                left_hand=(.254, .885 + breath * .013, .066 + shift * .028),
                right_hand=(-.252, .881 + breath * .008, .045 - shift * .024),
                palms_inward=True, hat="head")


def walking(phase, legs, loaded):
    stride, stance = (.70, .67) if loaded else (.86, .61)
    travel = phase * stride
    swing = np.sin(phase * np.pi * 2)
    balance = np.sin((phase - .19) * np.pi * 2)
    # Lowest just after heel strike, highest when the other foot passes.
    rise = (1 - np.cos((phase - .31) * np.pi * 4)) * .5
    hip_x = balance * (.023 if loaded else .035)
    hip_y = (.824 if loaded else .846) + rise * (.018 if loaded else .026)
    hip_z = -.012
    pelvis = (4 if loaded else 1, -swing * (5 if loaded else 7), balance * 2)
    pelvis_basis = euler(pelvis)
    feet = []
    for sign, heel_strike, contacts, hip_offset, leg_reach in legs:
        foot, pitch = foot_target(phase - heel_strike, stride, stance, .127, sign,
                                  *contacts, .047 if loaded else .063)
        foot[2] += stride * heel_strike - travel
        joint = pelvis_basis @ hip_offset
        dx = foot[0] - hip_x - joint[0]
        dz = foot[2] - hip_z - joint[2]
        # Keep both ankle targets inside IK reach before solving either leg.
        hip_y = min(hip_y, foot[1] + np.sqrt(max(0, leg_reach**2 - dx**2 - dz**2)) - joint[1])
        feet.append((tuple(foot), pitch))
    arm_swing = np.sin((phase - .025) * np.pi * 2)
    wrist_x = hip_x * .72
    wrist_y = .882 + (hip_y - .846) * .8
    # The fingers pass closest to the folded tunic beside the hip and on the backswing.
    left_lane = .271 + .035 * ease(np.clip((arm_swing + .62) / 1.1, 0, 1))
    right_lane = .271 + .035 * ease(np.clip((-arm_swing + .62) / 1.1, 0, 1))
    return Pose(
        hips=(hip_x, hip_y, hip_z), pelvis=pelvis,
        chest=(15 if loaded else 5, swing * (4 if loaded else 7), -balance * 2),
        head=(-11 if loaded else -4, -swing * 1.5, balance),
        left_foot=feet[0][0], right_foot=feet[1][0],
        feet_pitch=(feet[0][1], feet[1][1]), feet_follow_travel=True,
        left_hand=(left_lane + wrist_x, wrist_y + .016 * (1 - arm_swing), .050 - .138 * arm_swing),
        right_hand=(-right_lane + wrist_x, wrist_y + .016 * (1 + arm_swing), .050 + .138 * arm_swing),
        hat="load" if loaded else "head", palms_inward=not loaded,
    )


def reaping(phase):
    def pose(height, lean, turn, left, grip, angle):
        return work_pose(height, lean, turn, left_hand=left,
                         tool=("Sickle", grip, angle), offhand="harvest")

    ready = pose(.739, 29, 8, (.231, .723, .33), (-.242, .757, .259), (77, -23, -56))
    return choreograph(phase, [
        (0, ready),
        (.23, pose(.676, 43, 18, (.225, .600, .425), (-.342, .650, .359), (91, -16, -54))),
        (.45, pose(.645, 47, -4, (.141, .612, .429), (-.100, .584, .466), (104, -17, 49))),
        (.67, pose(.707, 32, -10, (.169, .735, .304), (-.058, .650, .309), (104, 3, 72))),
        (1, ready),
    ])


def retain_clips(glb, clips):
    """Retain the model buffers and any clips before the appended animation buffers."""
    primitive_accessors = set()
    for mesh in glb.doc["meshes"]:
        for primitive in mesh["primitives"]:
            primitive_accessors.update(primitive["attributes"].values())
            if "indices" in primitive:
                primitive_accessors.add(primitive["indices"])
    primitive_accessors.add(glb.doc["skins"][0]["inverseBindMatrices"])
    for clip in clips:
        for sampler in clip["samplers"]:
            primitive_accessors.update((sampler["input"], sampler["output"]))
    del glb.doc["accessors"][max(primitive_accessors) + 1:]
    views = [a["bufferView"] for a in glb.doc["accessors"]]
    views.extend(image["bufferView"] for image in glb.doc["images"])
    del glb.doc["bufferViews"][max(views) + 1:]
    end = max(v.get("byteOffset", 0) + v["byteLength"] for v in glb.doc["bufferViews"])
    del glb.data[(end + 3) // 4 * 4:]
    glb.doc["animations"] = clips


def replace_float_values(glb, index, values):
    accessor = glb.doc["accessors"][index]
    view = glb.doc["bufferViews"][accessor["bufferView"]]
    data = np.asarray(values, dtype="<f4")
    assert accessor["count"] == len(data) and view["byteLength"] == data.nbytes
    offset = view.get("byteOffset", 0)
    glb.data[offset:offset + data.nbytes] = data.tobytes()
    if "min" in accessor:
        accessor.update(min=data.min(axis=0).tolist(), max=data.max(axis=0).tolist())


def refit_straps(glb, node, points):
    primitive = glb.doc["meshes"][glb.nodes[node]["mesh"]]["primitives"][0]
    for key, values in strap_geometry(points).items():
        replace_float_values(glb, primitive["attributes"][key], values)


def refit_original_basket(glb, nodes):
    # The original Blender walk has separate translation and rotation sample times.
    walk = next(a for a in glb.doc["animations"] if a["name"] == "carry_walk-loop")
    tracks = {(c["target"]["node"], c["target"]["path"]): walk["samplers"][c["sampler"]]
              for c in walk["channels"]}
    harness = nodes["CarryStraps"]
    basket = nodes["CarryBasketMount"]
    pos = tracks[harness, "translation"]
    rot = tracks[harness, "rotation"]
    positions = glb.read(pos["output"], "<f4", 3)
    rotations = Rotation.from_quat(glb.read(rot["output"], "<f4", 4))
    pos_times = glb.read(pos["input"], "<f4", 1).ravel()
    rot_times = glb.read(rot["input"], "<f4", 1).ravel()
    frame = Slerp(rot_times, rotations)(pos_times)
    replace_float_values(glb, tracks[basket, "translation"]["output"], positions + frame.apply(BASKET_OFFSET))
    replace_float_values(glb, tracks[basket, "rotation"]["output"],
                         (rotations * Rotation.from_matrix(BASKET_ROTATION)).as_quat())


def prepare_model(glb, rig):
    skin = glb.doc["skins"][0]
    root = glb.doc["scenes"][0]["nodes"][0]
    straps = rig.by_name["CarryStraps"]
    glb.nodes[root]["children"] = [rig.by_name["farmer"], straps]
    for name in ("Stone", "Seeds", "Hat"):
        glb.nodes[root]["children"].append(rig.by_name[name + "Mount"])
    retain_clips(glb, [])
    refit_straps(glb, straps, WORK_STRAP)
    joints = list(rig.joints)
    rest = {i: rig.rest[i] for i in rig.joints}

    def add_bone(name, parent, global_rest):
        i = len(glb.nodes)
        glb.nodes.append({"name": name})
        glb.nodes[parent].setdefault("children", []).append(i)
        joints.append(i)
        rest[i] = global_rest
        return i

    worker = add_bone("WorkerRoot", root, np.eye(4))
    glb.nodes[worker]["children"] = [rig.hips]
    skin["skeleton"] = worker
    neck, head = (rig.by_name[name] for name in ("Neck", "Head"))
    neck_upper = rig.rest[head].copy()
    neck_upper[:3, 3] = (rig.rest[neck, :3, 3] + rig.rest[head, :3, 3]) * .5
    glb.nodes[neck]["children"].remove(head)
    upper_neck = add_bone("UpperNeck", neck, neck_upper)
    glb.nodes[upper_neck]["children"] = [head]
    cloth = []
    for side, sign in (("Left", 1), ("Right", -1)):
        for end, z in (("Front", .064), ("Back", -.073)):
            i = add_bone("Tunic" + side + end, rig.hips, transform(vec(sign * .112, .835, z), np.eye(3)))
            cloth.append((i, side, z))
    sockets = {}
    for parent, name, _ in PROPS.values():
        if name not in sockets:
            i = rig.by_name[parent]
            mount = rig.rest[i] @ HAT_FIT if name == "HeadwearSocket" else rig.rest[i].copy()
            sockets[name] = add_bone(name, i, mount)
    parents = {c: i for i, n in enumerate(glb.nodes) for c in n.get("children", [])}
    new_locals = {i: np.linalg.inv(rest.get(parents[i], np.eye(4))) @ rest[i] for i in joints}
    for i, matrix in new_locals.items():
        glb.nodes[i].update(translation=matrix[:3, 3].tolist(),
                            rotation=Rotation.from_matrix(matrix[:3, :3]).as_quat().tolist())

    # Keep the original body topology and redistribute suitable neck and tunic weights.
    influence = np.zeros((len(rig.vertices), len(joints)), dtype=np.float32)
    rows = np.arange(len(influence))
    for index, weight in zip(rig.influences.T, rig.weights.T):
        np.add.at(influence, (rows, index), weight)
    columns = {i: k for k, i in enumerate(joints)}
    x, y, z = rig.vertices[:, :3].T
    neck_blend = ease(np.clip((y - 1.397) / .073, 0, 1)) * .65
    transfer(influence, columns, neck, upper_neck, neck_blend)
    for i, side, depth in cloth:
        sign = 1 if side == "Left" else -1
        section = (x * sign > 0) & (z * depth >= 0)
        hem = ease(np.clip((y - .665) / .075, 0, 1)) * ease(np.clip((.875 - y) / .070, 0, 1))
        strength = section * hem * ease(np.clip(np.abs(z) / .10, 0, 1))
        transfer(influence, columns, rig.hips, i, .48 * strength)
        transfer(influence, columns, rig.by_name[side + "UpLeg"], i, .32 * strength)
        transfer(influence, columns, rig.by_name[side + "UpLegTwist"], i, .32 * strength)
    ids = np.argsort(-influence, axis=1, kind="stable")[:, :4]
    weights = influence[rows[:, None], ids]
    weights /= weights.sum(axis=1, keepdims=True)
    attributes = glb.doc["meshes"][0]["primitives"][0]["attributes"]
    write_joints(glb, attributes["JOINTS_0"], ids)
    attributes["WEIGHTS_0"] = glb.accessor(weights, "VEC4")
    skin["joints"] = joints
    skin["inverseBindMatrices"] = glb.accessor(np.linalg.inv([rest[i] for i in joints]).transpose(0, 2, 1), "MAT4")
    for i, _, _ in cloth:
        assert np.any(ids[weights > 0] == columns[i]), glb.nodes[i]["name"]
    return new_locals, upper_neck, cloth, sockets, straps


def transfer(influence, columns, source, target, fraction):
    amount = influence[:, columns[source]] * fraction
    influence[:, columns[source]] -= amount
    influence[:, columns[target]] += amount


def write_joints(glb, index, ids):
    accessor = glb.doc["accessors"][index]
    view = glb.doc["bufferViews"][accessor["bufferView"]]
    dtype = np.dtype({5121: "u1", 5123: "<u2"}[accessor["componentType"]])
    size = dtype.itemsize
    offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
    destination = np.ndarray(ids.shape, dtype, buffer=glb.data, offset=offset,
                             strides=(view.get("byteStride", 4 * size), size))
    destination[:] = ids


def add_motion(glb, rig, geometry, name, duration, make_pose, loop=True):
    rests, upper_neck, cloth, sockets, straps = geometry
    times = np.linspace(0, duration, round(duration * FPS) + 1)
    rotations = {i: [] for i in rests}
    translations = {i: [] for i in (rig.hips, straps, *sockets.values())}
    rotations[straps] = []
    visible = set()
    prop_keys = []
    for time in times:
        phase = time / duration
        pose = make_pose(0.0 if loop and time == duration else phase)
        local, props = rig.pose(pose)
        world = rig.forward(local)
        prop_keys.append(props)
        visible.update(props)
        for i in rig.joints:
            rotations[i].append(local[i, :3, :3])
        neck_follow = Rotation.from_euler("xyz", np.array(pose.head) * .21, degrees=True).as_matrix()
        rotations[upper_neck].append(rests[upper_neck][:3, :3] @ neck_follow)
        # Keep the authored gaze when distributing the motion over the two neck joints.
        head = rig.by_name["Head"]
        rotations[head][-1] = neck_follow.T @ rests[head][:3, :3] @ rig.rest_local[head, :3, :3].T @ local[head, :3, :3]
        for i, side, depth in cloth:
            thigh = rig.by_name[side + "UpLeg"]
            thigh_delta = local[thigh, :3, :3] @ rig.rest_local[thigh, :3, :3].T
            follow = Rotation.from_matrix(thigh_delta).as_rotvec() * (.28 if depth > 0 else .21)
            rotations[i].append(Rotation.from_rotvec(follow).as_matrix() @ rests[i][:3, :3])
        translations[rig.hips].append(local[rig.hips, :3, 3])
        for prop, (parent, socket, _) in PROPS.items():
            # The fitted hat moves with its socket without a separate animation track.
            if prop in props and prop != "Hat":
                i = sockets[socket]
                matrix = np.linalg.inv(world[rig.by_name[parent]]) @ transform(*props[prop])
                rotations[i].append(matrix[:3, :3])
                translations[i].append(matrix[:3, 3])
        if "CarryStraps" in props:
            position, basis = props["CarryStraps"]
            rotations[straps].append(basis)
            translations[straps].append(position)

    time_accessor = glb.accessor(times, "SCALAR", bounds=True)
    animation = {"name": name + ("-loop" if loop else ""), "channels": [], "samplers": []}

    def track(i, path, values, time=time_accessor, interpolation="LINEAR"):
        kind = "VEC4" if path == "rotation" else "VEC3"
        animation["channels"].append({"sampler": len(animation["samplers"]),
                                      "target": {"node": i, "path": path}})
        animation["samplers"].append({"input": time,
                                      "output": glb.accessor(values, kind),
                                      "interpolation": interpolation})

    for i, matrices in rotations.items():
        if matrices:
            assert len(matrices) == len(times)
            quats = Rotation.from_matrix(matrices).as_quat()
            for k in range(1, len(quats)):
                if quats[k - 1] @ quats[k] < 0:
                    quats[k] *= -1
            track(i, "rotation", quats)
    for i, points in translations.items():
        if points:
            assert len(points) == len(times)
            track(i, "translation", points)
    stage = {prop: rig.by_name[prop + "Mount"] for prop in ("Stone", "Seeds") if prop in visible}
    if name.startswith("fall_"):
        stage["Hat"] = rig.by_name["HatMount"]
        visible.remove("Hat")
        visible.add("FallHat")
    elif make_pose(0).hat == "back":
        visible.discard("Hat")
        visible.add("HatBack")
    fit_released_props(name, times, prop_keys)
    add_prop_tracks(stage, prop_keys, time_accessor, track)
    glb.doc["animations"].append(animation)
    label, reference, direction = MOTION_DISPLAY[name]
    # The final sample repeats the first pose only for looping clips.
    return {"name": name, "loop": loop, "seconds": duration, "props": sorted(visible),
            "label": label, "reference": reference, "direction": direction,
            "frames": len(times) - int(loop), "frame_step": duration / (len(times) - 1)}


def bake_original_work():
    glb = Glb(SOURCE)
    work_clips = [c for c in clips() if c.name not in ("walk", "carry_walk")] + chopping_clips()
    names = {clip.name for clip in work_clips}
    animation_order = [clip["name"] for clip in glb.doc["animations"]]
    retained = [clip for clip in glb.doc["animations"] if clip["name"].removesuffix("-loop") not in names]
    retain_clips(glb, retained)
    nodes = {node["name"]: i for i, node in enumerate(glb.nodes)}
    refit_straps(glb, nodes["CarryStraps"], BASKET_STRAP)
    refit_original_basket(glb, nodes)
    for prop in EXTERNAL_PROPS:
        mount = prop + "Mount"
        if mount in nodes:
            continue
        root = glb.doc["scenes"][0]["nodes"][0]
        nodes[mount] = len(glb.nodes)
        glb.nodes[root]["children"].append(len(glb.nodes))
        glb.nodes.append({"name": mount, "scale": HIDDEN.tolist()})

    rig = Rig(glb)
    additions = []
    for clip in work_clips:
        mounts = {prop: nodes[prop + "Mount"] for prop in EXTERNAL_PROPS
                  if prop == "Hat" or any(p.tool and p.tool[0] == prop for p in clip.poses)}
        if clip.name == "sow":
            mounts.update({p: nodes[p + "Mount"] for p in ("SeedBasket","Seeds")})
        if clip.name == "pick_throw":
            mounts["Stone"] = nodes["StoneMount"]
        additions.append(add_clip(glb, rig, mounts, clip))
    by_animation = {clip["name"]: clip for clip in glb.doc["animations"]}
    ordered = dict.fromkeys(animation_order + list(by_animation))
    glb.doc["animations"] = [by_animation[name] for name in ordered]
    metadata = SOURCE.with_name("farmer_skt60.json")
    info = json.loads(metadata.read_text(encoding="utf-8"))
    by_action = {action["name"]: action for action in info["actions"]}
    by_action.update({action["name"]: action for action in additions})
    info["actions"] = [by_action[c.name] for c in clips() + chopping_clips()]
    fit_back_hats(info["actions"], clips() + work_clips)
    for prop in EXTERNAL_PROPS:
        info["props"][prop] = {"file": EXTERNAL_PROPS[prop], "anchor": prop + "Mount"}
    info["props"].update(static_hat_mounts(rig))
    glb.write(SOURCE)
    info["glb_bytes"] = SOURCE.stat().st_size
    metadata.write_text(json.dumps(info, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def main():
    bake_original_work()
    glb = Glb(SOURCE)
    rig = Rig(glb, FARM_TOOLS, WORK_STRAP)
    legs = []
    for side, sign, heel_strike in (("Left", 1, .25), ("Right", -1, .75)):
        thigh, knee, ankle = (rig.by_name[side + joint] for joint in ("UpLeg", "Leg", "Foot"))
        reach = np.linalg.norm(rig.rest_local[[knee, ankle], :3, 3], axis=1).sum() - .018
        legs.append((sign, heel_strike, shoe_contacts(rig, side, sign),
                     rig.rest_local[thigh, :3, 3], reach))
    geometry = prepare_model(glb, rig)
    actions = [
        add_motion(glb, rig, geometry, name, duration, pose)
        for name, duration, pose in (
            ("idle", 3.4, standing),
            ("walk", 1.1, lambda phase: walking(phase, legs, False)),
            ("carry_walk", 1.46, lambda phase: walking(phase, legs, True)),
            ("hoe_till", 2.13, tilling),
            ("sow", 2.7, sowing),
            ("harvest", 2.2, reaping),
        ) + CHOP_MOTIONS
    ]
    existing = {action["name"] for action in actions}
    for clip in clips():
        if clip.name not in existing:
            actions.append(add_motion(glb, rig, geometry, clip.name, clip.duration, clip.at_phase, clip.loop))
    showcase_order = clips() + chopping_clips()
    fit_back_hats(actions, showcase_order)
    by_name = {action["name"]: action for action in actions}
    actions = [by_name[clip.name] for clip in showcase_order]
    rests, _, _, sockets, straps = geometry
    props = {"CarryStraps": "CarryStraps"}
    for prop, (parent, socket, path) in PROPS.items():
        scale = PROP_SCALE.get(prop, 1.0)
        mount = rig.rest[rig.by_name[parent]] @ rests[sockets[socket]]
        props[prop] = prop_mount(path, socket, mount, scale)
    for prop in ("Stone", "Seeds"):
        props[prop] = {"file": EXTERNAL_PROPS[prop], "anchor": prop + "Mount"}
    props["FallHat"] = {"file": HAT_FILE, "anchor": "HatMount"}
    props["HatBack"] = static_hat_mounts(rig)["HatBack"]
    glb.nodes[straps]["scale"] = [1, 1, 1]
    filename = "farmer_work_rig.glb"
    glb.write(OUTPUT / filename)
    meta = {"name": "民夫（新骨架）", "model": filename, "extra_animation_library": "dg_animations.res",
            "bones": len(glb.doc["skins"][0]["joints"]), "actions": actions, "props": props}
    (OUTPUT / "farmer_work_rig.json").write_text(
        json.dumps(meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
