"""Author world-space walking targets for the farmer's Blender leg IK."""

import numpy as np

from farmer_frames import euler, interpolate_pose, vec


def ease(t):
    return t*t*(3-2*t)


def shoe_contacts(rig, side, sign):
    ankle = rig.rest[rig.by_name[side+"Foot"],:3,3]
    aligned = rig.forward_foot[side] @ rig.rest[rig.by_name[side+"Foot"],:3,:3].T
    shoe = rig.vertices[(rig.vertices[:,0]*sign > .095) & (rig.vertices[:,1] < .058),:3]
    points = (shoe-ankle) @ aligned.T @ euler((0,sign*2,0)).T
    low, high = np.quantile(points[:,2],[.13,.81])
    heel = points[points[:,2] <= low].mean(axis=0)
    ball = points[np.abs(points[:,2]-high) < .018].mean(axis=0)
    return points, heel, ball


def foot_target(g, stride, stance, lane, sign, shoe, heel, ball, clearance):
    start = np.floor(g)
    phase = g-start
    heel_pitch = -13 if stance < .60 else -10
    toe_pitch = 23 if stance < .60 else 18
    entry = .28 if stance < .60 else .24
    support_z = start*stride+entry+heel[2]
    side = sign*lane

    def planted(pivot, pitch):
        # World-space pivots stay fixed while the heel or forefoot is loaded.
        pitch_delta = euler((pitch,sign*2,0)) @ euler((0,-sign*2,0))
        roll = pitch_delta @ pivot
        return vec(side+pivot[0]-roll[0], .006-np.min((shoe @ pitch_delta.T)[:,1]),
                   support_z+pivot[2]-heel[2]-roll[2])

    if phase <= stance:
        loading = stance*.20
        release = stance*.69
        if phase <= loading:
            pitch = heel_pitch*(1-ease(phase/loading))
            return planted(heel,pitch), pitch
        if phase <= release:
            return planted(heel,0), 0
        pitch = toe_pitch*ease((phase-release)/(stance-release))
        return planted(ball,pitch), pitch

    flight = (phase-stance)/(1-stance)
    weight = ease(flight)
    pitch = toe_pitch*(1-weight)+heel_pitch*weight
    launch = planted(ball,toe_pitch)
    landing = planted(heel,heel_pitch)+vec(0,0,stride)
    position = launch*(1-weight)+landing*weight
    pitch_delta = euler((pitch,sign*2,0)) @ euler((0,-sign*2,0))
    position[1] = .006-np.min((shoe @ pitch_delta.T)[:,1])+clearance*np.sin(np.pi*flight)**2
    return position,pitch


def walk_controls(rig, clip):
    loaded = clip.name == "carry_walk"
    duration = len(clip.poses)*clip.step
    stride = .82 if loaded else .98
    stance = .63 if loaded else .58
    amplitude = .028 if loaded else .023
    lane = .136 if loaded else .130
    sides = (("Left",1,.25),("Right",-1,.75))
    contacts = {side:shoe_contacts(rig,side,sign) for side,sign,_ in sides}
    keys = []
    for time in np.linspace(0,duration,int(np.ceil(duration*90))+1):
        progress = time/duration
        travel = progress*stride
        frame = progress*len(clip.poses)
        start = int(frame)%len(clip.poses)
        pose = interpolate_pose(clip.poses[start],clip.poses[(start+1)%len(clip.poses)],frame-int(frame))
        root_x = amplitude*np.cos(2*np.pi*(progress-.46))
        root_y = (.823 if loaded else .850) + (.024 if loaded else .029)*(1+np.cos(4*np.pi*progress))*.5
        pelvis = euler(pose.pelvis)
        feet = {}
        for side,sign,heel_time in sides:
            pos,pitch = foot_target(progress-heel_time,stride,stance,lane,sign,*contacts[side],
                                    .061 if loaded else .077)
            pos[2] += heel_time*stride
            offset = pelvis @ rig.rest_local[rig.by_name[side+"UpLeg"],:3,3]
            length = sum(np.linalg.norm(rig.rest_local[rig.by_name[side+joint],:3,3])
                         for joint in ("Leg","Foot"))-.012
            dx = pos[0]-(root_x+offset[0])
            dz = pos[2]-(travel+offset[2])
            root_y = min(root_y,pos[1]+np.sqrt(max(0,length**2-dx**2-dz**2))-offset[1])
            feet[side] = {
                "location": pos.tolist(),
                "rotation": (euler((pitch,sign*2,0)) @ rig.forward_foot[side]).tolist(),
                "pole": [sign*(lane+.03),.49,travel+.58],
            }
        keys.append({"time": time, "travel": travel, "hips": [root_x,root_y,travel], "feet": feet})
    return {"name":clip.name, "duration":duration, "keys":keys}
