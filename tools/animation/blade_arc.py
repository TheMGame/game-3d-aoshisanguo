"""Bake the defender's short, gold cutting arc into the foot attack."""

import bpy
from mathutils import Vector

from archer_native import stash


def blade_arc(path, actions):
    # The point and the cutting edge of guandao.glb in Blender coordinates.
    tip = Vector((-.008, -.141, 1.679))
    edge = Vector((0, -.087, 1.405))
    start, stop, span = 9, 20, 6
    steps = 3 * span
    # A bright rim and a finer second streak, transparent on both edges.
    bands = [(0, 0), (.08, .98), (.24, .57), (.66, .03), (.79, .74), (1, 0)]
    cols = len(bands)
    faces = []
    for i in range(steps):
        for j in range(cols - 1):
            k = i * cols + j
            faces.append((k, k + 1, k + 1 + cols, k + cols))

    def ribbon(tick):
        for i in range(steps + 1):
            age = i / steps
            t = max(start, tick - span * age)
            k = int(t)
            blade = path[k].lerp(path[k + 1], t - k)
            taper = min(1, (tick - start) / 2, (stop + span - tick) / span)
            for width, _ in bands:
                yield blade @ tip.lerp(edge, width * taper * (1 - .98 * age))

    mesh = bpy.data.meshes.new("BladeArc")
    mesh.from_pydata(list(ribbon(start)), [], faces)
    uv = mesh.uv_layers.new()
    for loop in mesh.loops:
        row, col = divmod(loop.vertex_index, cols)
        uv.data[loop.index].uv = (row / steps, bands[col][0])
    colour = mesh.color_attributes.new(name="Colour", type="FLOAT_COLOR", domain="POINT")
    for i, point in enumerate(colour.data):
        alpha = bands[i % cols][1] * (1 - i // cols / steps)
        point.color = (1, .68, .20, alpha)
    mat = bpy.data.materials.new("Blade light")
    mat.use_nodes = True
    mat.surface_render_method = "BLENDED"
    bsdf = mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Emission Color"].default_value = (1, .36, .021, 1)
    bsdf.inputs["Emission Strength"].default_value = .72
    vertex = mat.node_tree.nodes.new("ShaderNodeVertexColor")
    vertex.layer_name = colour.name
    for output, socket in [("Color", "Base Color"), ("Alpha", "Alpha")]:
        mat.node_tree.links.new(vertex.outputs[output], bsdf.inputs[socket])
    mesh.materials.append(mat)
    obj = bpy.data.objects.new("BladeArc", mesh)
    bpy.context.collection.objects.link(obj)
    obj.shape_key_add(name="Basis")
    keys = {}
    for tick in range(start + 1, stop + span + 1):
        key = obj.shape_key_add(name=f"Sweep{tick}", from_mix=False)
        for point, position in zip(key.data, ribbon(tick)):
            point.co = position
        keys[tick] = key

    # Each clip resets the arc, including when an attack is interrupted.
    # Inactive samples collapse to a line along the blade.
    shapes = mesh.shape_keys
    for clip in actions:
        name = clip["name"]
        shapes.animation_data_create().action = bpy.data.actions.new(name + "_BladeArc")
        for tick, key in keys.items():
            key.value = 0
            key.keyframe_insert(data_path="value", frame=0)
            if name == "attack":
                for t in (tick - 1, tick, tick + 1):
                    key.value = float(t == tick)
                    key.keyframe_insert(data_path="value", frame=t)
        stash(shapes, name)
