"""Blender --background --python tools/building/prepare_farm.py -- <original farm.glb>.

The source has one mesh, baked water and a truncated wheel. Work in Blender
coordinates (Z up) with the original dimensions until the final export.
"""
import sys
from pathlib import Path
import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/character"))
from charpipe import mesh_ops as ops, props

ops.reset_scene()
farm, = ops.import_model(str(Path(sys.argv[sys.argv.index("--") + 1]).resolve()))
farm.name = farm.data.name = "Farmstead"
assert ops.tri_count(farm) == 1968488, "Expected the single-mesh watermill farm"
out_dir = str(ROOT / "temp/farm_bake")
hub = Vector((.316, .010, .064))
# Split above the pond bed, leaving the shoreline and thatch intact.
def rotor(c):
    x, y, z = c.T
    return (x > .244) & (x < .389) & (abs(y - hub.y) < .114) & (z > .0048)

wheel = ops.split_off(farm, rotor)
wheel.name = wheel.data.name = "WaterWheel"
wheel.data.transform(Matrix.Translation(-hub))
wheel.location = hub
bm = bmesh.new()
bm.from_mesh(wheel.data)
bmesh.ops.bisect_plane(bm, geom=list(bm.verts)+list(bm.edges)+list(bm.faces),
                       plane_co=(0,0,0), plane_no=(0,0,1), clear_inner=True)
bm.to_mesh(wheel.data)
bm.free()
# Many thousands of disconnected straw tips prevent straight edge collapse.
# Rebuild the static shell and project the original colors onto a fresh UV map.
ops.cleanup(wheel, .000022)
ops.reset_normals(wheel)
original = wheel.copy()
original.data = wheel.data.copy()
bpy.context.scene.collection.objects.link(original)
ops.decimate(wheel, 1350)
props.unwrap(wheel)
props.bake_basecolor(original, wheel, "rotor", out_dir, 512, extrusion=.003, max_ray=.009)
bpy.data.objects.remove(original, do_unlink=True)
body = props.remesh(farm, .0032, 18500)
body.data.validate()
props.unwrap(body)
props.bake_basecolor(farm, body, "farm", out_dir, 2048, extrusion=.0064, max_ray=.0192)
bpy.data.objects.remove(farm, do_unlink=True)
farm = body
farm.name = farm.data.name = "Farmstead"
# Repeat the upper semicircle around the axle. Weld the two cut edges.
bm = bmesh.new()
bm.from_mesh(wheel.data)
duplicate = bmesh.ops.duplicate(bm, geom=list(bm.verts)+list(bm.edges)+list(bm.faces))
bmesh.ops.rotate(bm, verts=[v for v in duplicate["geom"] if isinstance(v,bmesh.types.BMVert)],
                 cent=(0,0,0), matrix=Matrix.Rotation(np.pi,3,'X'))
bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.00035)
bm.to_mesh(wheel.data)
bm.free()
# Fit a fixed axle and trestle, then complete the paddle boards on the rotor.
timber = bpy.data.materials.new("Oiled oak")
timber.use_nodes = True
wood = next(n for n in timber.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
wood.inputs["Base Color"].default_value = (.23, .085, .023, 1)
wood.inputs["Roughness"].default_value = .82
def beams(obj, pieces):
    obj.data.materials.append(timber)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for center, size, angle in pieces:
        transform = (Matrix.Translation(center) @ Matrix.Rotation(angle, 4, "X")
                     @ Matrix.Diagonal((*size, 1)))
        verts = bmesh.ops.create_cube(bm, size=1, matrix=transform)["verts"]
        for vert in verts:
            for face in vert.link_faces:
                face.material_index = len(obj.data.materials) - 1
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate()

beams(farm, [((.286,.010,.064),(.252,.014,.014),0),
             ((.396,-.011,.032),(.014,.014,.083),-.53),
             ((.396,.031,.032),(.014,.014,.083),.53)])
beams(wheel, [((0, .098*np.cos(a), .098*np.sin(a)), (.063,.006,.022), a)
              for a in np.arange(8)*np.pi/4 + .23])
# Pond polygon follows the inner rock bank. The shader animates this surface.
shore = [(.20,-.193),(.205,-.278),(.22,-.352),(.27,-.36),(.38,-.316),
         (.455,-.26),(.477,-.17),(.492,-.09),(.49,.102),(.46,.18),
         (.397,.24),(.323,.273),(.249,.268),(.203,.18),(.19,.04)]
mesh = bpy.data.meshes.new("Pond")
mesh.from_pydata([(x,-z,.009) for x,z in shore], [], [list(reversed(range(len(shore))))])
pond = bpy.data.objects.new("Pond",mesh)
bpy.context.scene.collection.objects.link(pond)
# Match the building library's 12 m convention, with the bed at ground level.
for obj in (farm, wheel, pond):
    obj.data.transform(Matrix.Scale(12,4))
    obj.location *= 12
    obj.data.update()
    print(obj.name, ops.tri_count(obj), obj.location, flush=True)
bpy.ops.export_scene.gltf(filepath=str(ROOT/"client/assets/buildings/farm/farm.glb"),
    export_format="GLB",export_yup=True,export_animations=False,export_skins=False,
    export_materials="EXPORT",export_image_format="JPEG",export_image_quality=90)
