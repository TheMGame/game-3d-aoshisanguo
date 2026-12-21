"""Build the archer in Blender with --python build_archer_motion.py -- [sprite_directory].
For the independent AoE IV library, pass -- <source.glb> --dg <staging folder>.
"""
import argparse
import json
import struct
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "client/assets/characters/archer"
sys.path.insert(0, str(ROOT / "tools/character"))
from charpipe import rig_humanoid

DG_SECTIONS = {
    "navigation": "待机与移动",
    "reaction": "受击与倒地",
    "knockback": "击退",
    "cheering": "欢呼",
    "attack": "近身攻击",
    "torch": "火把",
    "ranged": "举弓、瞄准、放箭与搭箭",
}
BOW_DIRECTIONS = {"center": "中", "left": "左", "right": "右"}
BOW_HEIGHTS = {"middle": "平", "high": "高", "low": "低"}
BOW_ACTIONS = {"aim": "瞄准", "fire": "放箭", "reload": "搭箭", "idle": "举弓"}


def dg_clips(source):
    for folder in DG_SECTIONS:
        keys = sorted(key for key in source.clips if key.startswith(folder + "__"))
        for key in keys:
            leaf = key.split("__", 1)[1]
            parts = leaf.split("_")
            props = ["Bow", "Quiver"]
            info = {"group": "公共", "section": DG_SECTIONS[folder], "props": props}
            if folder == "ranged":
                label = BOW_ACTIONS[parts[0]]
                if parts[0] != "idle":
                    label += " · " + BOW_DIRECTIONS[parts[1]] + BOW_HEIGHTS[parts[2]]
                    if len(parts) > 3:
                        label += " " + parts[-1]
                info["group"] = "弓类"
            else:
                label = leaf.replace("_", " ")
                if folder in {"attack", "torch"} or "knife" in parts:
                    info["props"] = ["Quiver"]
                    info["missing_props"] = ["火把" if folder == "torch" else "近战武器"]
            movement = folder == "navigation" and parts[0] in {"walk", "run", "jog", "sprint"} and "_to_" not in leaf
            loop = movement or (
                folder == "navigation" and leaf.startswith("idle_") and "_to_" not in leaf
                and "cooldown" not in leaf
            ) or (folder == "ranged" and parts[0] == "aim") or (
                folder == "reaction" and leaf == "incap_idle"
            ) or (folder == "torch" and parts[0] == "idle")
            name = "dg-" + folder + "-" + leaf.replace("_", "-")
            yield (name, label, key, loop), info, movement


# The source faces glTF +Z and uses the opposite X-side convention.
SOURCE_TO_BLENDER = Matrix(((-1, 0, 0), (0, 0, -1), (0, 1, 0)))
SPINE = {
    "Hips": ("pelvis", "spine1"),
    "Spine": ("spine1", "ribcage"),
    "Chest": ("ribcage", "neck1"),
    "Neck": ("neck1", "head"),
    "Head": ("head", None),
}
LIMBS = {
    "Shoulder": ("armcollarbone", "armupper1"),
    "UpperArm": ("armupper1", "armlower1"),
    "LowerArm": ("armlower1", "armpalm"),
    "Hand": ("armpalm", "armmiddle1"),
    "UpperLeg": ("leg1", "leg2"),
    "LowerLeg": ("leg2", "legankle"),
    "Foot": ("legankle", "legtoe1"),
    "Toes": ("legtoe1", None),
}
BONE_MAP = SPINE | {
    side + name: (prefix + joint, prefix + end if end else None)
    for side, prefix in (("Left", "l"), ("Right", "r"))
    for name, (joint, end) in LIMBS.items()
}


class SourceMotion:
    def __init__(self, path):
        raw = path.read_bytes()
        size, = struct.unpack_from("<I", raw, 12)
        self.data = raw[size + 28:]
        self.document = json.loads(raw[20:size + 20])
        self.nodes = self.document["nodes"]
        self.joints = self.document["skins"][0]["joints"]
        names = {self.nodes[i]["name"].removeprefix("metarig_"): i for i in self.joints}
        self.mapping = {
            name: (names[joint], names[end] if end else None)
            for name, (joint, end) in BONE_MAP.items()
        }
        self.parents = {
            child: i for i in self.joints for child in self.nodes[i].get("children", [])
        }
        self.clips = {clip["name"]: clip for clip in self.document["animations"]}

    def read(self, index, width):
        accessor = self.document["accessors"][index]
        view = self.document["bufferViews"][accessor["bufferView"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        return np.ndarray((accessor["count"], width), dtype="<f4", buffer=self.data, offset=offset)

    def pose(self, tracks=None, frame=0):
        positions, rotations = {}, {}
        for i in self.joints:
            node = self.nodes[i]
            t = node["translation"]
            q = node["rotation"]
            if tracks is not None:
                t, q = tracks[i, "translation"][frame], tracks[i, "rotation"][frame]
            matrix = Quaternion((q[3], q[0], q[1], q[2])).to_matrix()
            rotation = SOURCE_TO_BLENDER @ matrix @ SOURCE_TO_BLENDER.transposed()
            point = SOURCE_TO_BLENDER @ Vector(t)
            parent = self.parents.get(i)
            if parent is not None:
                point = positions[parent] + rotations[parent] @ point
                rotation = rotations[parent] @ rotation
            positions[i], rotations[i] = point, rotation
        return positions, rotations

    def tracks(self, clip):
        widths = {"translation": 3, "rotation": 4}
        times = np.linspace(0.0, clip["extras"]["duration"], clip["extras"]["frames"])
        tracks = {}
        for channel in clip["channels"]:
            path = channel["target"]["path"]
            if path in widths:
                sampler = clip["samplers"][channel["sampler"]]
                keys = self.read(sampler["input"], 1).ravel()
                values = self.read(sampler["output"], widths[path])
                if len(keys) != len(times) or not np.allclose(keys, times):
                    if len(keys) == 1:
                        values = np.repeat(values, len(times), axis=0)
                    elif path == "rotation":
                        sampled = []
                        for time in times:
                            right = int(np.clip(np.searchsorted(keys, time), 1, len(keys) - 1))
                            left = right - 1
                            a, b = (Quaternion((q[3], q[0], q[1], q[2])) for q in values[[left, right]])
                            fraction = np.clip((time - keys[left]) / (keys[right] - keys[left]), 0, 1)
                            q = a.slerp(b, float(fraction))
                            sampled.append((q.x, q.y, q.z, q.w))
                        values = sampled
                    else:
                        values = np.array([np.interp(times, keys, axis) for axis in values.T]).T
                tracks[channel["target"]["node"], path] = values
        return tracks


def create_archer():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ASSETS / "archer.glb"))
    body = next(obj for obj in bpy.context.scene.objects if obj.type == "MESH")
    rig_humanoid.mesh_ops.select_only(body)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # A UV seam can split coincident vertices in glTF. Weld positions for heat weighting.
    mesh = bmesh.new()
    mesh.from_mesh(body.data)
    bmesh.ops.remove_doubles(mesh, verts=list(mesh.verts), dist=0.00001)
    mesh.to_mesh(body.data)
    mesh.free()
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from build_infantry_motion import archer_spearman_landmarks, fit_weights

    arm = rig_humanoid.build_armature(archer_spearman_landmarks(body), "ArcherRig")
    fit_weights(body, arm)
    rig_humanoid.stabilize_head_weights(body, arm)
    if any(not vertex.groups for vertex in body.data.vertices):
        raise RuntimeError("The archer has unweighted vertices")
    print(f"Skin: {len(arm.data.bones)} bones, surface-propagated weights")
    return arm


def animation_corrections(arm, source):
    source_points, source_rotations = source.pose()
    corrections = {}
    for bone in arm.data.bones:
        joint, end = source.mapping[bone.name]
        fit = Matrix.Identity(3)
        if end is not None:
            direction = source_points[end] - source_points[joint]
            fit = (bone.tail_local - bone.head_local).rotation_difference(direction).to_matrix()
        corrections[bone.name] = source_rotations[joint].transposed() @ fit @ bone.matrix_local.to_3x3()
    return corrections


def mapped_pose(arm, source, corrections, points, rotations, start, locomotion, scale):
    world = {}
    for bone in arm.data.bones:
        joint, _ = source.mapping[bone.name]
        rotation = rotations[joint] @ corrections[bone.name]
        if bone.parent is None:
            position = points[joint] * scale
            position.x -= start.x * scale
            position.y -= start.y * scale
            position -= locomotion * scale
        else:
            rest_offset = bone.parent.matrix_local.inverted() @ bone.head_local
            position = world[bone.parent.name] @ rest_offset
        matrix = rotation.to_4x4()
        matrix.translation = position
        world[bone.name] = matrix
    return world


def bake_dg(arm, source):
    corrections = animation_corrections(arm, source)
    arm.animation_data_create()
    bpy.context.scene.render.fps = 30
    actions, animations = [], []
    pelvis = source.mapping["Hips"][0]
    scale = arm.data.bones["Hips"].head_local.z / source.pose()[0][pelvis].z
    for (name, label, key, loop), metadata, movement in dg_clips(source):
        clip = source.clips[key]
        info = clip["extras"]
        count = info["frames"]
        tracks = source.tracks(clip)
        start = source.pose(tracks)[0][pelvis]
        drift = Vector()
        if movement:
            drift = source.pose(tracks, count - 1)[0][pelvis] - start
            drift.z = 0.0
        action = bpy.data.actions.new(name)
        arm.animation_data.action = action
        previous = {}
        for frame in range(count):
            points, rotations = source.pose(tracks, frame)
            world = mapped_pose(arm, source, corrections, points, rotations, start, drift * (frame / (count - 1)), scale)
            for bone in arm.pose.bones:
                rest = bone.bone.matrix_local
                pose = world[bone.name]
                if bone.parent:
                    local_rest = bone.parent.bone.matrix_local.inverted() @ rest
                    local_pose = world[bone.parent.name].inverted() @ pose
                    delta = local_rest.inverted() @ local_pose
                else:
                    delta = rest.inverted() @ pose
                    bone.location = delta.translation
                    bone.keyframe_insert(data_path="location", frame=frame, group=bone.name)
                rotation = delta.to_quaternion()
                if bone.name in previous:
                    rotation.make_compatible(previous[bone.name])
                previous[bone.name] = rotation.copy()
                bone.rotation_mode = "QUATERNION"
                bone.rotation_quaternion = rotation
                bone.keyframe_insert(data_path="rotation_quaternion", frame=frame, group=bone.name)
        action.use_fake_user = True
        animations.append(action)
        actions.append({
            "name": name, "label": label, "reference": info["sourceClip"].replace("\\", "/"),
            "duration": (count - 1) / 30, "frames": count, "frame_step": 1 / 30,
            "loop": loop, "direction": 7, "props": ["Bow", "Quiver"], **metadata,
        })
    arm.animation_data.action = None
    for action in animations:
        track = arm.animation_data.nla_tracks.new()
        track.name = action.name
        track.strips.new(action.name, 0, action)
        track.mute = True
    return actions


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path, nargs="?",
                        default=ROOT / ".asset/素材参考/原版图片导出/角色动画/弓兵")
    parser.add_argument("--dg", type=Path, help="Stage the independent animation library in this folder")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    arm = create_archer()
    if args.dg:
        actions = bake_dg(arm, SourceMotion(args.source))
    else:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from archer_native import bake_equipment, bake_native
        actions, equipment = bake_native(arm, ASSETS, args.source)
    output = args.dg / "archer_dg.glb" if args.dg else ASSETS / "archer_rigged.glb"
    if args.dg:
        if len(actions) != 221:
            raise ValueError(f"Expected 221 shared and bow clips, got {len(actions)}")
        args.dg.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(output), export_format="GLB",
        export_animation_mode="ACTIONS" if args.dg else "NLA_TRACKS", export_frame_range=False,
        export_negative_frame="SLIDE", export_all_influences=False,
    )
    if args.dg:
        metadata = actions
        catalog = args.dg / "actions.json"
    else:
        bake_equipment(output, equipment)
        catalog = ASSETS / "archer.json"
        metadata = json.loads(catalog.read_text(encoding="utf-8"))
        from riding import MOUNT
        metadata["mount"] = MOUNT
        metadata["actions"] = actions
        metadata["props"]["NativeBow"] = {}
    catalog.write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
