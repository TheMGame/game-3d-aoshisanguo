"""Run inside Blender to solve and save the farmer's editable walk rig."""

import json
import math
from pathlib import Path
import sys

import bpy
from mathutils import Matrix, Vector, Quaternion


TO_BLENDER = Matrix(((1,0,0),(0,0,-1),(0,1,0)))
TO_GLTF = TO_BLENDER.transposed()
FPS = 60
SIDES = ("Left","Right")
FK_LEGS = tuple(side+joint for side in SIDES for joint in ("UpLeg","Leg","Foot"))


def align(rig, manifest):
    return {
        bone: (TO_GLTF @ rig.data.bones[bone].matrix_local.to_3x3()).inverted()
        @ Matrix(basis)
        for bone,basis in manifest["rest"].items()
    }


def set_active(scene, obj):
    bpy.context.window.scene = scene
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


def set_time(scene, t):
    frame = t*FPS
    scene.frame_set(math.floor(frame),subframe=frame%1)


def choose_action(obj, action, reference):
    data = obj.animation_data
    data.use_nla = False
    data.action = action
    data.action_slot = next(slot for slot in action.slots if slot.identifier == reference)


def action_curves(action, obj):
    for layer in action.layers:
        for strip in layer.strips:
            bag = strip.channelbag(obj.animation_data.action_slot)
            if bag:
                yield bag.fcurves


def make_controllers(scene, rig):
    set_active(scene,rig)
    bpy.ops.object.mode_set(mode="EDIT")
    edit = rig.data.edit_bones
    created = []
    for side in SIDES:
        thigh, shin, foot = (edit[side+joint] for joint in ("UpLeg","Leg","Foot"))
        # The imported deform bones use their original axis conventions. The
        # helper chain puts Blender's IK tails exactly on the actual joints.
        upper = edit.new("IK thigh "+side)
        upper.head,upper.tail,upper.parent = thigh.head,shin.head,thigh.parent
        upper.align_roll(Vector((1,0,0)))
        lower = edit.new("IK shin "+side)
        lower.head,lower.tail,lower.parent = shin.head,foot.head,upper
        lower.use_connect = True
        lower.align_roll(Vector((1,0,0)))
        for source,parent in ((thigh,upper),(shin,lower),(foot,None)):
            adapter = edit.new(("Foot target " if parent is None else "IK axis ")+source.name)
            adapter.head,adapter.tail,adapter.roll = source.head,source.tail,source.roll
            adapter.parent = parent
            adapter.use_deform = False
            created.append(adapter.name)
        pole = edit.new("Knee pole "+side)
        pole.head,pole.tail = shin.head,shin.head+Vector((0,0,.12))
        pole.use_deform = False
        upper.use_deform = lower.use_deform = False
        created.extend((upper.name,lower.name,pole.name))
    bpy.ops.object.mode_set(mode="OBJECT")
    rig.show_in_front = True
    rig.data.display_type = "OCTAHEDRAL"
    controls = rig.data.collections.new("Walk controls")
    helpers = rig.data.collections.new("IK implementation")
    helpers.is_visible = False
    for name in created:
        bone = rig.data.bones[name]
        for collection in list(bone.collections):
            collection.unassign(bone)
        collection = controls if name.startswith(("Foot target","Knee pole")) else helpers
        collection.assign(bone)
        bone.color.palette = "THEME04" if "Left" in name else "THEME03"
    for collection in rig.data.collections:
        if collection not in (controls,helpers):
            collection.is_visible = False
    controls.assign(rig.data.bones["Hips"])

    constraints = {}
    for side in SIDES:
        lower = rig.pose.bones["IK shin "+side]
        ik = lower.constraints.new("IK")
        ik.name = "Two-bone leg IK"
        ik.target,ik.subtarget = rig,"Foot target "+side+"Foot"
        ik.pole_target,ik.pole_subtarget = rig,"Knee pole "+side
        ik.chain_count = 2
        ik.use_stretch = False
        ik.iterations = 96
        constraints[side] = ik
        for joint in ("UpLeg","Leg","Foot"):
            bone = rig.pose.bones[side+joint]
            constraint = bone.constraints.new("COPY_ROTATION" if joint=="Foot" else "COPY_TRANSFORMS")
            constraint.target = rig
            constraint.subtarget = ("Foot target " if joint=="Foot" else "IK axis ")+bone.name
            constraint.target_space = constraint.owner_space = "POSE"
    return constraints


def key_location(pose, position, frame):
    rest = pose.bone.matrix_local
    pose.location = rest.to_3x3().inverted() @ (TO_BLENDER @ Vector(position)-rest.translation)
    pose.keyframe_insert(data_path="location",frame=frame,group=pose.name)


def key_walk(scene, rig, action, calibration, keys):
    for curves in action_curves(action,rig):
        for curve in list(curves):
            if curve.data_path == 'pose.bones["Hips"].location' or any(
                    curve.data_path.startswith(f'pose.bones["{bone}"].') for bone in FK_LEGS):
                curves.remove(curve)
    for key in keys:
        frame = key["time"]*FPS
        key_location(rig.pose.bones["Hips"],key["hips"],frame)
        for side in SIDES:
            target = key["feet"][side]
            foot = rig.pose.bones["Foot target "+side+"Foot"]
            pole = rig.pose.bones["Knee pole "+side]
            key_location(pole,target["pole"],frame)
            key_location(foot,target["location"],frame)
            rest = foot.bone.matrix_local.to_3x3()
            foot.rotation_mode = "QUATERNION"
            rotation = TO_BLENDER @ Matrix(target["rotation"]) @ calibration[side+"Foot"].inverted()
            foot.rotation_quaternion = (rest.inverted() @ rotation).to_quaternion()
            foot.keyframe_insert(data_path="rotation_quaternion",frame=frame,group=foot.name)
    for curves in action_curves(action,rig):
        for curve in curves:
            if any(name in curve.data_path for name in ('Foot target ','Knee pole ','"Hips"].location')):
                for point in curve.keyframe_points:
                    point.interpolation = "LINEAR"


def calibrate_poles(scene, rig, constraints):
    set_time(scene,0)
    for side,ik in constraints.items():
        def vectors(angle):
            ik.pole_angle = angle
            bpy.context.view_layer.update()
            pose = rig.evaluated_get(bpy.context.evaluated_depsgraph_get()).pose.bones
            hip = pose["IK thigh "+side].head
            axis = (pose["Foot target "+side+"Foot"].head-hip).normalized()
            elbow = pose["IK shin "+side].head-hip
            pole = pose["Knee pole "+side].head-hip
            return ((elbow-axis*elbow.dot(axis)).normalized(),
                    (pole-axis*pole.dot(axis)).normalized())

        # Varying the Blender pole angle sweeps the knee circle. Calibrate
        # against the imported helper axes rather than assuming their roll.
        a,wanted = vectors(0)
        b,_ = vectors(math.pi*.5)
        angle = math.atan2(b.dot(wanted),a.dot(wanted))
        actual,wanted = vectors(angle)
        if actual.dot(wanted)<.99:
            raise ValueError(f"Could not align Blender knee pole for {side}")


def read_solution(scene, rig, calibration, keys):
    rotations = {bone:[] for bone in FK_LEGS}
    max_error = 0
    for key in keys:
        set_time(scene,key["time"])
        pose = rig.evaluated_get(bpy.context.evaluated_depsgraph_get()).pose.bones
        world = {name:TO_GLTF @ pose[name].matrix.to_3x3().normalized() @ offset
                 for name,offset in calibration.items()}
        for side in SIDES:
            desired = TO_BLENDER @ Vector(key["feet"][side]["location"])
            max_error = max(max_error,(desired-pose[side+"Foot"].head).length)
        for name,values in rotations.items():
            local = world[pose[name].parent.name].inverted() @ world[name]
            q = local.to_quaternion()
            if values:
                ref = Quaternion((values[-1][3],*values[-1][:3]))
                if q.dot(ref)<0:
                    q.negate()
            values.append([q.x,q.y,q.z,q.w])
    if max_error > .003:
        raise ValueError(f"Blender IK missed the ankle target by {max_error:.4f} m")
    print(f"Blender IK maximum ankle error {max_error*1000:.2f} mm")
    return rotations


def attach(scene, rig, obj, matrix):
    if obj.animation_data:
        obj.animation_data_clear()
    obj.parent, obj.parent_type, obj.parent_bone = rig,"BONE","Spine2"
    bpy.context.view_layer.update()
    obj.matrix_world = matrix


def make_scene(source, props, manifest, clip):
    loaded = clip["name"] == "carry_walk"
    scene = bpy.data.scenes.new("Carry walk - IK" if loaded else "Walk - IK")
    bpy.context.window.scene = scene
    scene.render.fps = FPS
    bpy.ops.import_scene.gltf(filepath=str(source))
    rig = next(obj for obj in scene.objects if obj.type=="ARMATURE")
    calibration = align(rig,manifest)
    track = rig.animation_data.nla_tracks[clip["name"]+"-loop"]
    source_action = track.strips[0].action
    action = source_action.copy()
    action.name = "Carry walk | IK controls" if loaded else "Walk | IK controls"
    action.use_fake_user = True
    for obj in list(scene.objects):
        if not obj.animation_data:
            continue
        strips = [strip for track in obj.animation_data.nla_tracks for strip in track.strips
                  if strip.action == source_action]
        if strips:
            choose_action(obj,action,strips[0].action_slot.identifier)
            for track in list(obj.animation_data.nla_tracks):
                obj.animation_data.nla_tracks.remove(track)
    set_time(scene,0)
    before = list(scene.objects)
    accessories = (("CarryStraps",None),("CarryBasketMount","basket.glb")) if loaded else (
        ("HatMount","hat.glb"),
    )
    for prop_name, filename in accessories:
        obj = next(o for o in before if o.name.split(".")[0]==prop_name)
        matrix = obj.matrix_world.copy()
        if filename:
            existing = set(scene.objects)
            bpy.ops.import_scene.gltf(filepath=str(props/filename))
            obj = next(o for o in scene.objects if o not in existing and o.type=="MESH")
        attach(scene,rig,obj,matrix)
        if obj in before:
            before.remove(obj)
    for obj in before:
        original = obj.name.split(".")[0]
        if obj != rig and original.lower() != "farmer":
            bpy.data.objects.remove(obj,do_unlink=True)
    constraints = make_controllers(scene,rig)
    key_walk(scene,rig,action,calibration,clip["keys"])
    calibrate_poles(scene,rig,constraints)
    result = read_solution(scene,rig,calibration,clip["keys"])
    scene["Editing"] = "Pose Mode: Foot target and Knee pole. The Hips control adjusts weight transfer."
    scene["Playback"] = "One travelling stride. Godot receives the same pose baked in place."
    scene.frame_start,scene.frame_end = 0,math.floor(clip["duration"]*FPS)
    for fraction,label in ((0,"Passing"),(.25,"Left heel contact"),(.75,"Right heel contact")):
        scene.timeline_markers.new(label,frame=round(clip["duration"]*FPS*fraction))
    set_time(scene,0)
    set_active(scene,rig)
    return scene,result,rig


def main():
    source,props,inputs,outputs,blend = map(Path,sys.argv[sys.argv.index("--")+1:])
    manifest = json.loads(inputs.read_text(encoding="utf-8"))
    default = bpy.context.scene
    scenes = [make_scene(source,props,manifest,clip) for clip in manifest["clips"]]
    outputs.write_text(json.dumps({clip["name"]:data[1] for clip,data in zip(manifest["clips"],scenes)}),
                       encoding="utf-8")
    scene,_,rig = scenes[0]
    set_active(scene,rig)
    bpy.data.scenes.remove(default)
    bpy.data.orphans_purge(do_recursive=True)
    bpy.ops.object.mode_set(mode="POSE")
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=="VIEW_3D":
                space = area.spaces.active
                region = space.region_3d
                region.view_location = Vector((0,-.42,.88))
                region.view_rotation = Vector((-2,4,-1.55)).to_track_quat("-Z","Y")
                region.view_distance = 3.5
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(blend),compress=True)


if __name__ == "__main__":
    main()
