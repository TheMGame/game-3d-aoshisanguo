"""Retarget the installed AoE IV villager clips onto the 70-bone farmer.

Pass the cardinal/archives directory, the directory containing havok_tag.py and
havok_anim.py from ThisGod02/AOE4StarWars (sw_galactic_empire/tools), and Godot 4.7.
Decoder revision: 9f21a3158ecdbf907bba453bc9c66252bc2f4c0d.
The decoder reads predictive RHKA keys. The Chinese villager RGM supplies the
shared rig's bind frame, since each clip's compression reference is pose-specific.
"""

import argparse
import json
import re
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation

from build_farmer_motion import FARM_TOOLS, Glb, Rig


ROOT = Path(__file__).resolve().parents[2]
TARGET = ROOT / "client/assets/characters/farmer_work_rig"
MIRROR = np.diag([-1.0, 1.0, 1.0])
PUBLIC_SECTIONS = {
    "navigation": "待机与移动",
    "reaction": "受击与倒地",
    "knockback": "击退",
    "cheering": "欢呼",
    "attack": "近身攻击",
    "torch": "火把",
}
GROUPS = dict(
    logger="伐木",
    farmer="农田",
    miner="采矿",
    forager="采果",
    butcher="牧羊取肉",
    fisherman="捕鱼",
    civilian="村民",
)
FEATURED = {
    "logger": "chopping\\logger_axe_chop_tree_01",
    "farmer": "seeding\\seed_r_hand_1",
    "miner": "mining\\miner_hammer_ground_01",
    "forager": "foraging\\forager_berries_kneeling_01",
    "butcher": "killing\\gathering_meat_01",
    "fisherman": "fishing\\casting_01",
    "civilian": "builder\\builder_hammer_kneeling_01",
}
CIVILIAN = {
    "navigation",
    "builder",
    "pitchfork",
    "torch",
    "townbell",
    "cheering",
    "attack",
    "knockback",
    "reaction",
    "shared",
    "dropoff",
}


class Archive:
    def __init__(self, path):
        self.path = path
        with path.open("rb") as f:
            header = f.read(170)
            if header[:8] != b"_ARCHIVE":
                raise ValueError(path)
            start, size, self.data = struct.unpack_from("<QIQ", header, 140)
            f.seek(start)
            toc = f.read(size)
        _, _, folders, nf, files, _, strings, _ = struct.unpack_from("<8I", toc)

        def name(i):
            pos = strings + i
            return toc[pos : toc.index(0, pos)].decode().replace("\\", "/")

        self.entries = {}
        for folder, _, _, first, last in struct.iter_unpack("<5I", toc[folders : folders + 20 * nf]):
            prefix = name(folder)
            for i in range(first, last):
                fn, _, off, length, size, _, storage, _ = struct.unpack_from("<IIQIIBBI", toc, files + 30 * i)
                self.entries[prefix + "/" + name(fn)] = (off, length, size, storage)

    def read(self, suffix):
        (key,) = [k for k in self.entries if k.endswith("/" + suffix)]
        off, length, size, storage = self.entries[key]
        with self.path.open("rb") as f:
            f.seek(self.data + off)
            data = f.read(length)
        if storage in (1, 2):
            data = zlib.decompress(data)
        elif storage in (3, 4):
            import brotli

            data = brotli.decompress(data)
        if len(data) != size or storage not in range(5):
            raise ValueError(key)
        return data


def source_bind(data):
    def chunks(start, end):
        while start < end:
            kind, tag, _, size, name_size = struct.unpack_from("<4s4sIII", data, start)
            p = start + 20 + name_size
            if p + size > end:
                raise ValueError("Invalid RGM chunk")
            if kind == b"FOLD":
                yield from chunks(p, p + size)
            elif tag == b"SKLN":
                yield data[p : p + size]
            start = p + size

    (section,) = chunks(24, len(data))
    (count,) = struct.unpack_from("<I", section, 4)
    names, parents, offset = [], [], 8
    for _ in range(count):
        (length,) = struct.unpack_from("<I", section, offset)
        offset += 4
        names.append(section[offset : offset + length].decode().removeprefix("metarig_"))
        parents.append(struct.unpack_from("<h", section, offset + length)[0])
        offset += length + 2
    values = np.frombuffer(section[-count * 40 :], "<f4").reshape(1, count, 10)
    rot, pos = global_pose(values[:, :, :4], values[:, :, 4:7], parents)
    return {name: (rot[0, i], pos[0, i]) for i, name in enumerate(names)}


def global_pose(quats, trans, parents):
    n, b = quats.shape[:2]
    r = Rotation.from_quat(quats.reshape(-1, 4)).as_matrix().reshape(n, b, 3, 3)
    t = trans.copy()
    for i, j in enumerate(parents):
        if j >= 0:
            if j >= i:
                raise ValueError("Unordered source skeleton")
            t[:, i] = t[:, j] + (r[:, j] @ t[:, i, :, None]).squeeze(-1)
            r[:, i] = r[:, j] @ r[:, i]
    return r, t


def norm(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)


def orient(original, new):
    a, b = norm(original), norm(new)
    axis = np.cross(a, b)
    return Rotation.from_rotvec(norm(axis) * np.arctan2(np.linalg.norm(axis), a @ b)).as_matrix()


def bones():
    mapping = dict(
        Hips="Pelvis",
        Spine="Spine1",
        Spine1="Spine2",
        Spine2="RibCage",
        Neck="Neck1",
        UpperNeck="Neck2",
        Head="Head",
    )
    for side, s in (("Left", "L"), ("Right", "R")):
        for dst, src in dict(
            Shoulder="ArmCollarbone",
            Arm="ArmUpper1",
            ArmTwist="ArmUpper2",
            ForeArm="ArmLower1",
            ForeArmTwist="ArmLower2",
            Hand="ArmPalm",
            UpLeg="Leg1",
            Leg="Leg2",
            Foot="LegAnkle",
            ToeBase="LegToe1",
        ).items():
            mapping[side + dst] = s + src
        for digit in ("Thumb", "Index", "Middle", "Ring", "Pinky"):
            orig = "Middle" if digit in ("Ring", "Pinky") else digit
            for j in range(1, 4):
                mapping[f"{side}Hand{digit}{j}"] = f"{s}Arm{orig}{j}"
        for which in ("Front", "Back"):
            mapping["Tunic" + side + which] = f"Cloth_{s}_{which[0]}_01"
    return {d: s.lower() for d, s in mapping.items()}


def segment_end(name):
    for suffix, end in (
        ("Shoulder", "Arm"),
        ("ForeArm", "Hand"),
        ("Arm", "ForeArm"),
        ("UpLeg", "Leg"),
        ("Leg", "Foot"),
        ("Foot", "ToeBase"),
        ("Hand", "HandMiddle1"),
    ):
        if name.endswith(suffix):
            return name[: -len(suffix)] + end
    if "Hand" in name and name[-1] in "12":
        return name[:-1] + str(int(name[-1]) + 1)
    return None


def transpose(r):
    return np.swapaxes(r, -1, -2)


def quat_track(m):
    q = Rotation.from_matrix(m).as_quat()
    q[1:] *= np.cumprod(np.where(np.sum(q[:-1] * q[1:], axis=1) < 0, -1, 1))[:, None]
    return q


class Retarget:
    def __init__(self, rig, bind):
        self.rig, self.bind = rig, bind
        self.mapping = {dst: src for dst, src in bones().items() if src in bind}
        self.corrections = {}
        for dst, src in self.mapping.items():
            i = rig.by_name[dst]
            end = segment_end(dst)
            correction = np.eye(3)
            if end in self.mapping and not any(d in dst for d in ("Ring", "Pinky")):
                target = rig.rest[rig.by_name[end], :3, 3] - rig.rest[i, :3, 3]
                source = MIRROR @ (bind[self.mapping[end]][1] - bind[src][1])
                correction = orient(target, source)
            self.corrections[dst] = transpose(bind[src][0]) @ MIRROR @ correction @ rig.rest[i, :3, :3]

    def sample(self, t, a, sk, decoder, tool, group, name):
        packed = decoder.unpack(t, a)
        frames = decoder.decode(packed, decoder.ref_pose(t, sk))
        names = {
            t.string(value["name"]["stringAndFlag"]).lower().removeprefix("metarig_"): i
            for i, value in enumerate(t.array(sk["bones"]))
        }
        q = np.array([[v[1] for v in row] for row in frames])
        tr = np.array([[v[0] for v in row] for row in frames])
        sr, sp = global_pose(q, tr, t.array(sk["parentIndices"]))
        rig = self.rig
        n = len(frames)
        wr, wp, tracks = {}, {}, {}
        for i in rig.order:
            dst = rig.glb.nodes[i]["name"]
            par = rig.parents.get(i)
            parent_r = wr.get(par, np.broadcast_to(np.eye(3), (n, 3, 3)))
            parent_p = wp.get(par, np.zeros((n, 3)))
            if dst in self.mapping:
                wr[i] = MIRROR @ sr[:, names[self.mapping[dst]]] @ self.corrections[dst]
                tracks[dst, "rotation"] = quat_track(transpose(parent_r) @ wr[i])
            else:
                wr[i] = parent_r @ rig.rest_local[i, :3, :3]
            wp[i] = parent_p + parent_r @ rig.rest_local[i, :3, 3]
            if dst == "Hips":
                p = sp[:, names["pelvis"]] @ MIRROR
                ratio = rig.rest[i, 1, 3] / self.bind["pelvis"][1][1]
                p *= ratio
                # Stage previews retain shifts and jumps, with locomotion played in place.
                p[:, [0, 2]] -= p[0, [0, 2]]
                if re.search("walk|jog|run|sprint|strafe", name):
                    p[:, [0, 2]] -= np.linspace(0, 1, n)[:, None] * p[-1, [0, 2]]
                wp[i] = p
                tracks[dst, "position"] = p
        # Ground the whole clip once so the airborne and kneeling phases keep their height.
        soles = []
        for side in ("Left", "Right"):
            for part, depth in (("Foot", 0.08), ("ToeBase", 0.035)):
                i = rig.by_name[side + part]
                soles.append(wp[i][:, 1] - depth)
        floor = np.minimum.reduce(soles)
        tracks["Hips", "position"][:, 1] -= np.quantile(floor, 0.10)
        if tool:
            side = "Right"
            i = rig.by_name["RightHand"]
            contact = wp[i] + (wr[i] @ rig.palm_basis[side]) @ np.array(
                [0, 0.078, FARM_TOOLS[tool][3] + 0.012]
            )
            if "rarmpalmsocket" in names:
                socket = MIRROR @ sr[:, names["rarmpalmsocket"]]
            else:
                palm_to_socket = self.bind["rarmpalm"][0].T @ self.bind["rarmpalmsocket"][0]
                socket = MIRROR @ sr[:, names["rarmpalm"]] @ palm_to_socket
            axis = norm(socket[:, :, 1])
            two_handed = name.startswith("chopping") or name.startswith("mining") and "ground" in name
            if two_handed:
                j = rig.by_name["LeftHand"]
                left = wp[j] + (wr[j] @ rig.palm_basis["Left"]) @ np.array([0, 0.078, 0.027])
                axis = norm(contact - left)
            front = socket[:, :, 0]
            front = norm(front - axis * (front * axis).sum(1)[:, None])
            tool_basis = np.stack((np.cross(axis, front), axis, front), axis=-1)
            _, center, local_axis, _ = FARM_TOOLS[tool]
            along = norm(local_axis)
            if two_handed:
                # The front (right) hand stays on the head side while the rear hand slides.
                station = 0.46 if tool == "Axe" else 0.19
                center = center + (station - center[1]) * along
            forward = np.array([0.0, 0.0, -1 if tool == "Axe" else 1])
            forward = norm(forward - along * (along @ forward))
            basis = tool_basis @ np.stack((np.cross(along, forward), along, forward))
            origin = contact - basis @ center
            tracks["RightToolSocket", "position"] = (transpose(wr[i]) @ (origin - wp[i])[:, :, None]).squeeze(
                -1
            )
            tracks["RightToolSocket", "rotation"] = quat_track(transpose(wr[i]) @ basis)
        if any(not np.isfinite(x).all() for x in tracks.values()):
            raise ValueError(name)
        return packed["duration"], n, tracks


def prop(group, name):
    folder = name.split("\\")[0]
    if group == "logger" and folder in ("chopping", "navigation"):
        return "Axe"
    if (group == "miner" and folder == "mining") or folder == "builder":
        return "Hammer"
    if folder == "sickle":
        return "Sickle"
    return None


def title(name):
    terms = [
        ("logger_axe_chop_tree", "砍树"),
        ("logger_axe_chop_wood", "劈木"),
        ("seed_r_hand", "右手撒种"),
        ("harvesting", "收割"),
        ("miner_hammer_ground", "挥锤采矿"),
        ("builder_hammer_kneeling", "跪姿施工"),
        ("forager_berries_kneeling", "跪姿摘果"),
        ("gathering_meat", "采肉"),
        ("killing_sheep", "宰羊"),
        ("casting", "撒网"),
    ]
    leaf = name.split("\\")[-1]
    for prefix, label in terms:
        if leaf.startswith(prefix + "_"):
            return (
                {"scythe": "长镰", "sickle": "短镰"}.get(name.split("\\")[0], "")
                + label
                + " "
                + leaf[len(prefix) + 1 :]
            )
    # Keep the original ID in the reference field. Localize the controls used to browse variants.
    words = {
        "walk": "行走",
        "jog": "小跑",
        "run": "奔跑",
        "sprint": "冲刺",
        "stop": "停步",
        "idle": "待机",
        "wood": "木料",
        "wheat": "麦束",
        "seed": "种袋",
        "berry": "浆果",
        "meat": "肉",
        "fish": "鱼",
        "miner": "矿工",
        "builder": "建造",
        "logger": "伐木",
        "hammer": "锤",
        "axe": "斧",
        "carry": "搬运",
        "gather": "采集",
        "dropoff": "交货",
        "inplace": "原地",
        "turn": "转身",
        "work": "劳作",
        "kneeling": "跪姿",
        "construct": "施工",
        "calm": "平静",
        "tense": "警戒",
        "short": "短",
        "scythe": "长镰",
        "sickle": "短镰",
        "shepherd": "牧羊",
        "pitchfork": "草叉",
        "torch": "火把",
        "chop": "砍",
        "townbell": "警钟",
        "cheer": "欢呼",
        "from": "从",
        "to": "转",
        "f": "前",
        "l": "左",
        "r": "右",
        "fl": "左前",
        "fr": "右前",
        "b": "后",
        "bl": "左后",
        "br": "右后",
        "strafe": "侧移",
        "left": "左",
        "right": "右",
        "fast": "快",
        "upgraded": "变体",
        "slide": "",
        "death": "倒地",
        "slash": "劈砍",
        "stab": "刺击",
        "kick": "踢",
        "front": "前",
        "back": "后",
        "attack": "攻击",
        "rec": "受击",
        "knockback": "击退",
        "down": "向下",
        "up": "向上",
        "r2l": "右至左",
        "l2r": "左至右",
        "look": "看",
        "around": "四周",
        "yawn": "打哈欠",
        "scratch": "挠",
        "head": "头",
        "headscratch": "挠头",
        "stretch": "伸懒腰",
        "wipe": "擦",
        "nose": "鼻",
        "adjust": "整理",
        "clothing": "衣服",
        "spear": "长矛",
    }
    family = {"scythe": "长镰", "sickle": "短镰", "walkingstick": "手杖"}.get(name.split("\\")[-2], "")
    return family + "".join(words.get(word, word) for word in leaf.split("_"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archives", type=Path)
    parser.add_argument("decoder", type=Path)
    parser.add_argument("godot", type=Path)
    parser.add_argument("--public", action="store_true", help="Build the separate shared archer motion library for the farmer")
    args = parser.parse_args()
    sys.path.insert(0, str(args.decoder.resolve()))
    import havok_anim
    import havok_tag

    src = Archive(args.archives / "ArtCivilizations.sga")
    source_rig = "chi_ranged_bow_age02.rgm" if args.public else "chi_villager_male_age01.rgm"
    bind = source_bind(Archive(args.archives / "ArtHigh.sga").read(source_rig))
    groups = {"archer": "公共"} if args.public else GROUPS
    public_order = {folder: i for i, folder in enumerate(PUBLIC_SECTIONS)}
    rig = Retarget(Rig(Glb(TARGET / "farmer_work_rig.glb")), bind)
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        catalog = []
        with (tmp / "tracks.bin").open("wb") as binary:
            for group, label in groups.items():
                tag = havok_tag.read(src.read("base_" + group + ".rhka"))
                for name, kind, animation, binding, skel in sorted(
                    tag.animations(),
                    key=lambda row: (
                        public_order.get(row[0].split("\\", 1)[0], len(public_order))
                        if args.public else row[0] != FEATURED[group],
                        row[0],
                    ),
                ):
                    folder = name.split("\\")[0]
                    if args.public and folder not in PUBLIC_SECTIONS:
                        continue
                    if group == "civilian" and (folder not in CIVILIAN or "shinobi" in name):
                        continue
                    indices = tag.array(binding["transformTrackToBoneIndices"])
                    if kind != "hkaPredictiveCompressedAnimation" or list(indices) != list(
                        range(len(indices))
                    ):
                        raise ValueError((name, kind))
                    tool = prop(group, name)
                    duration, n, tracks = rig.sample(tag, animation, skel, havok_anim, tool, group, name)
                    leaf = name.split("\\")[-1]
                    qualified = leaf if leaf.startswith(group + "_") else group + "-" + name
                    if args.public:
                        qualified = name
                    key = "dg-" + re.sub(r"[^a-z0-9]+", "-", qualified.lower()).strip("-")
                    loop = all(
                        abs(values[0] @ values[-1]) > 0.997
                        for (bone, path), values in tracks.items()
                        if path == "rotation" and "Socket" not in bone
                    )
                    info = dict(
                        name=key,
                        label="dg-" + label + " · " + title(name),
                        loop=bool(loop),
                        seconds=duration,
                        props=["HatBack"] + ([tool] if tool else []),
                        reference="帝国时代 IV · " + group + " / " + name,
                        direction=6,
                        frames=n,
                        frame_step=duration / (n - 1),
                        group=label,
                    )
                    if (
                        folder
                        in (
                            "scythe",
                            "wood",
                            "wheat",
                            "berry",
                            "meat",
                            "fishing",
                            "seeding",
                            "pitchfork",
                            "torch",
                        )
                        or group == "fisherman"
                    ):
                        info["missing_props"] = [
                            {
                                "scythe": "长柄镰",
                                "wood": "木材",
                                "wheat": "麦束",
                                "berry": "浆果",
                                "meat": "肉",
                                "fishing": "渔网",
                                "seeding": "种袋",
                                "pitchfork": "草叉",
                                "torch": "火把",
                            }.get(folder, "鱼获")
                        ]
                    if args.public:
                        info["section"] = PUBLIC_SECTIONS[folder]
                        info["direction"] = 7
                        if folder == "attack" or "knife" in leaf.split("_"):
                            info["missing_props"] = ["近战武器"]
                    layout = []
                    for (bone, path), values in tracks.items():
                        if np.max(np.abs(values - values[0])) < 1e-6:
                            values = values[:1]
                        layout.append([bone, path, len(values)])
                        binary.write(values.astype("<f4").tobytes())
                    catalog.append(dict(action=info, layout=layout))
                print(group, len(catalog), flush=True)
        if args.public and len(catalog) != 166:
            raise ValueError(f"Expected 166 shared clips, got {len(catalog)}")
        if len({v["action"]["name"] for v in catalog}) != len(catalog):
            raise ValueError("Duplicate clip identifiers")
        (tmp / "catalog.json").write_text(json.dumps(catalog, ensure_ascii=False), encoding="utf8")
        subprocess.run(
            [
                str(args.godot.resolve()),
                "--headless",
                "--path",
                str(ROOT / "client"),
                "--script",
                str(Path(__file__).with_name("save_dg_library.gd").resolve()),
                "--",
                str(tmp),
                *(["dg_public_animations.res"] if args.public else []),
            ],
            check=True,
        )


if __name__ == "__main__":
    main()
