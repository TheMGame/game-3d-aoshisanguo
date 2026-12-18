"""Build the farm's open-sided pig shelter and its feeding hog in Blender 5.
Run Blender --background --factory-startup --python tools/building/build_pig_shed.py.
Coordinates in the profiles use the game's +Y up, -X facing the trough.
"""
from pathlib import Path
from math import cos, sin, pi
from random import Random

import bmesh
import bpy
from mathutils import Vector

PLOTS = Path(__file__).resolve().parents[2] / "client/assets/buildings/farm/plots"
RNG = Random(8137)
bpy.ops.wm.read_factory_settings(use_empty=True)


def xyz(p):
    x, y, z = p
    return Vector((x, -z, y))


def linear(hex_color):
    return tuple((n / 255.0) ** 2.2 for n in bytes.fromhex(hex_color))


class Model:
    def __init__(self):
        self.verts, self.faces, self.colors, self.channels = [], [], [], []

    def point(self, p, color, channel=0):
        self.verts.append(xyz(p))
        self.colors.append(linear(color) if isinstance(color, str) else color)
        self.channels.append(channel)
        return len(self.verts) - 1

    def bridge(self, rings, close=True):
        for a, b in zip(rings, rings[1:]):
            for j in range(len(a) if close else len(a) - 1):
                k = (j + 1) % len(a)
                self.faces.append((a[j], a[k], b[k], b[j]))
        if close:
            self.faces.extend([rings[0][::-1], rings[-1]])

    def loft(self, rows, color, axis=0, n=12, channel=0):
        rings = []
        for x, y, z, r, s in rows:
            ring = []
            for j in range(n):
                a = 2 * pi * j / n
                point = [x, y, z]
                point[(axis + 1) % 3] += r * cos(a)
                point[(axis + 2) % 3] += s * sin(a)
                ring.append(self.point(point, color, channel))
            rings.append(ring)
        self.bridge(rings)

    def ovoid(self, center, size, color, channel=0, n=8, rings=6):
        x, y, z = center
        dx, dy, dz = size
        self.loft([(x + dx * cos(a), y, z, dy * sin(a), dz * sin(a))
                   for a in [pi * (j + .1) / (rings + .2) for j in range(rings + 1)]],
                  color, n=n, channel=channel)

    def strand(self, points, radii, color, channel=0, sides=6):
        pts = [Vector(p) for p in points]
        axis = Vector((0, 1, 0))
        rings = []
        for i, (p, radius) in enumerate(zip(pts, radii)):
            along = (pts[min(i + 1, len(pts)-1)] - pts[max(0, i-1)]).normalized()
            if abs(axis.dot(along)) > .995:
                axis = Vector((0, 0, 1))
            side = along.cross(axis).normalized()
            axis = side.cross(along).normalized()
            rings.append([self.point(p + radius * (axis * cos(a) + side * sin(a)), color, channel)
                          for a in [2 * pi * j / sides for j in range(sides)]])
        self.bridge(rings)

    def make(self, name):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.verts, [], self.faces)
        mesh.validate()
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj

    def paint(self, mesh):
        tint = mesh.color_attributes.new(name="Pigment", type="FLOAT_COLOR", domain="POINT")
        for i, c in enumerate(self.colors):
            tint.data[i].color = (*c, 1.0)
        # Red/green values remain albedo. UV.x marks the anatomical parts.
        uv = mesh.uv_layers.new(name="Motion")
        for l in mesh.loops:
            uv.data[l.index].uv = self.channels[l.vertex_index], .5


def modifier(obj, kind, **kwargs):
    bpy.context.view_layer.objects.active = obj
    body = obj.modifiers.new(name=kind, type=kind)
    for k, v in kwargs.items():
        setattr(body, k, v)
    bpy.ops.object.modifier_apply(modifier=body.name)


def pig():
    form = Model()
    # One surface from the jowls through the chine to a wide rump. The voxel
    # pass joins shoulders, hams and legs before the portrait details are added.
    form.loft([
        (-.513, .232, 0, .044, .056), (-.462, .242, 0, .057, .066),
        (-.410, .263, 0, .088, .096), (-.362, .278, 0, .127, .126),
        (-.313, .291, 0, .135, .133), (-.235, .289, 0, .139, .141),
        (-.151, .287, 0, .161, .163), (-.020, .285, 0, .175, .177),
        ( .112, .291, 0, .173, .179), ( .238, .302, 0, .160, .177),
        ( .321, .298, 0, .145, .146), ( .373, .306, 0, .091, .082),
        ( .391, .305, 0, .042, .036)], "ffdad0", n=26)
    for s in (-1, 1):
        form.ovoid((-.33, .235, s * .063), (.105, .083, .066), "ffffff")
        form.ovoid((-.167, .29, s * .102), (.127, .141, .078), "ffffff")
        form.ovoid(( .239, .283, s * .102), (.14, .155, .084), "ffffff")
        stride = .024 * s
        for x, hind in [(-.18 + stride, False), (.245 - stride, True)]:
            # Knee and fetlock on the foreleg, reverse hock on the hind leg.
            bend = .048 if hind else -.021
            form.loft([(x, .278, s*.10, .077, .086), (x, .187, s*.109, .055, .063),
                       (x+bend, .112, s*.107, .037, .033),
                       (x+bend*.78, .076, s*.108, .029, .025),
                       (x-.009, .032, s*.11, .027, .029)], "ffffff", axis=1)
    body = form.make("Body")
    modifier(body, "REMESH", mode="VOXEL", voxel_size=.008, use_smooth_shade=True)
    modifier(body, "SMOOTH", factor=.58, iterations=4)
    modifier(body, "DECIMATE", ratio=2200 / (2 * len(body.data.polygons)))
    m = Model()
    for v in body.data.vertices:
        x, y, z = v.co.x, v.co.z, -v.co.y
        # Cooler skin on the chine, flushed cheeks and dark, dusted fetlocks.
        amount = min(1, max(0, (y - .028) / .32))
        light = (.38 + .62 * amount**.65) * RNG.uniform(.94, 1.05)
        c = linear("cc8270" if x < -.28 else "d19281")
        m.point((x, y, z), tuple(v*light for v in c))
    m.faces.extend([tuple(poly.vertices) for poly in body.data.polygons])
    bpy.data.objects.remove(body, do_unlink=True)
    # Flattened snout pad and chin.
    m.loft([(-.538,.233,0,.036,.052), (-.533,.232,0,.045,.060),
            (-.515,.232,0,.045,.061), (-.492,.236,0,.040,.054)], "c57669", channel=.5)
    m.ovoid((-.438,.196,0),(.076,.019,.061),"b87269",.5)
    for s in (-1, 1):
        m.ovoid((-.538,.235,s*.023),(.004,.013,.008),"41281f",.5)
        m.strand([(-.51,.202,.044*s),(-.47,.207,.063*s),(-.44,.206,.076*s),
                  (-.403,.209,.091*s)], [.002,.004,.003,.001], "6b392c", .5)
        # Orbital rim, almond-shaped eye, and tiny catchlight.
        m.ovoid((-.389,.303,s*.111),(.030,.020,.015),"8b5146",.5)
        m.ovoid((-.396,.302,s*.118),(.018,.012,.010),"211810",.5)
        m.ovoid((-.402,.306,s*.126),(.004,.0035,.0035),"f8e6cc",.5,5,3)
        m.strand([(-.424,.313,s*.087),(-.399,.327,s*.107),(-.365,.332,s*.114)],
                 [.004,.011,.004],"cd8a74")
        # A broad, folded leaf of cartilage, with a raised rim and warm inner ear.
        rows = [(-.291,.36,.079,.033),(-.286,.405,.115,.068),
                (-.305,.432,.161,.071),(-.332,.438,.195,.058),
                (-.363,.412,.216,.040),(-.397,.367,.213,.004)]
        rings = []
        for i, (x,y,z,width) in enumerate(rows):
            rim = []
            for j in range(10):
                a = j * pi / 5
                rim.append(m.point((x + width*cos(a), y + width*.52*cos(a) + .014*sin(a),
                                    s*(z - .012*sin(a) - .009*cos(a))),
                                   "dd9883" if j < 6 else "a9554e", .25))
            rings.append(rim)
        m.bridge(rings)
        for x in (-.18+.024*s, .245-.024*s):
            for toe in [-1,1]:
                m.loft([(x-.016,.044,.11*s+.011*toe,.014,.024),
                        (x-.023,.012,.11*s+.013*toe,.016,.032),
                        (x-.024,.000,.11*s+.014*toe,.015,.033)], "44332a", 1, 7, .5)
    # Corkscrew tail anchored above the rump.
    curl = [(.328, .370, 0), (.394, .397, .006)]
    for i in range(23):
        a = i*.36
        radius = .048 - i*.00133
        curl.append((.423+i*.0027, .412 + radius*sin(a), radius*cos(a)))
    m.strand(curl, [.011]*(len(curl)-4)+[.009,.007,.005,.002],"b17062",.75)
    obj = m.make("Hog")
    for f in obj.data.polygons:
        f.use_smooth = True
    m.paint(obj.data)
    return obj

def open_shelter():
    bpy.ops.import_scene.gltf(filepath=str(PLOTS / "pigpen.glb"))
    roof, = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    roof.name = "Thatch"
    # The source is a single closed photomesh. Keep the thatch, outer ends
    # and rear. Leave a continuous floor-to-eave opening for the three stalls.
    mesh = roof.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    remove = []
    for f in bm.faces:
        x, z, y = f.calc_center_median()
        if y < .525 and x < .36:
            remove.append(f)
    bmesh.ops.delete(bm, geom=remove, context="FACES")
    # The embedded jars, pitchforks and fence posts originally reached
    # above the cut. Remove these disconnected islands, preserving UV seams.
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.00001)
    unseen = set(bm.verts)
    main = set()
    while unseen:
        todo = [unseen.pop()]
        island = set(todo)
        while todo:
            v = todo.pop()
            for edge in v.link_edges:
                nxt = edge.other_vert(v)
                if nxt in unseen:
                    unseen.remove(nxt)
                    todo.append(nxt)
                    island.add(nxt)
        if len(island) > len(main):
            main = island
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v not in main], context="VERTS")
    for v in bm.verts:
        x, z, y = v.co
        v.co = (min(x, x*1.5), z, y*1.45)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    # Hide the broken cut edges behind real rafters, posts and plank walls.
    m = Model()

    def board(a, b, radii, color, channel=.25):
        # Four-sided beam with a cut bevel and lengthwise pigment variation.
        direction = (Vector(b) - Vector(a)).normalized()
        width = Vector((0, 1, 0)) if abs(direction.y) < .9 else Vector((0, 0, 1))
        depth = direction.cross(width).normalized()
        width = depth.cross(direction).normalized()
        rings = []
        for center in (Vector(a), Vector(b)):
            ring = []
            for dx,dy in [(-1,-.84),(-.84,-1),(.84,-1),(1,-.84),
                          (1,.84),(.84,1),(-.84,1),(-1,.84)]:
                col = tuple(v*RNG.uniform(.76,1.16) for v in linear(color))
                p = center + width*(radii[0]*dx) + depth*(radii[1]*dy)
                ring.append(m.point(p,col,channel))
            rings.append(ring)
        m.bridge(rings)

    def timber():
        return RNG.choice(["553822","65432a","604127","724b2c","68462c"])

    board((-.29,.019,-1.19),(-.29,.019,1.19),(.038,.69),"493324")
    board((-.27,.812,-1.17),(-.27,.812,1.17),(.082,.515),"3b2416")
    for i in range(20):
        z = -1.14 + i*.120
        board((.269,0,z),(.269,.94,z),(.061,.056),RNG.choice(["382416","46301f","493522"]))
    for s in [-1,1]:
        board((-.769,0,1.155*s),(-.773,.993,1.15*s),(.059,.060),"553627")
        board((-.753,.413,s*1.145),(-.771,.729,s*.926),(.037,.035),"6f492d")
        board((-.742,.174,s*1.154),(.32,.744,s*1.153),(.048,.053),"795137")
        for h in (.58,.609,.64):
            board((-.768,h,s*1.152),(-.768,h+.021,s*1.152),(.067,.074),"a67b4e")
        for i in range(6):
            y = .079 + i*.144
            board((-.727,y,1.112*s),(.51,y,1.112*s),(.071,.042),timber())
        board((.128,.011,1.169*s),(.128,.964,1.169*s),(.040,.053),"5b3b29")
        board((-.746,.829,1.174*s),(.295,.829,1.174*s),(.053,.037),"65432f")
        for i in range(2):
            z = s*(.368 + i*.738)
            board((-.688,.015,z),(-.70,.904,z),(.038,.041),timber())
            for h in (.14,.36,.60):
                board((-.704,h,z),(.25,h,z),(.031,.024),timber())
            for h in (.56,.579):
                board((-.69,h,z),(-.69,h+.012,z),(.046,.048),"bf915a")
    board((-.747,.73,-1.212),(-.747,.73,1.212),(.056,.062),"694427")
    # Individual sections of the long feed trough and the faction ribbon.
    for z in [-.737,0,.737]:
        board((-.837,.078,z-.349),(-.837,.078,z+.349),(.026,.168),"583d26")
        board((-.837,.119,z-.33),(-.837,.119,z+.33),(.012,.119),"b68a4a")
        for side in (-1,1):
            board((-.837+side*.15,.114,z-.355),(-.837+side*.15,.114,z+.355),(.063,.021),timber())
            board((-.99,.119,z+.323*side),(-.67,.119,z+.323*side),(.062,.018),timber())
            board((-.958,0,z+.273*side),(-.958,.111,z+.273*side),(.031,.032),"453022")
        board((-1.009,.135,z-.348),(-1.009,.135,z+.348),(.020,.006),"a01e14",1.0)
        for i in range(20):
            m.ovoid((-.849+RNG.uniform(-.097,.097),.131,z+RNG.uniform(-.32,.32)),(.013,.010,.022),
                    RNG.choice(["c9a761","9a6f33","dbb75a"]),.5,5,2)
    for i in range(78):
        z = RNG.uniform(-1.145,1.145)
        x = RNG.uniform(-.94, .16)
        m.strand([(x,.059,z),(x+RNG.uniform(-.09,.09),.065,z+RNG.uniform(-.10,.10))],
                 [.006,.003],RNG.choice(["7e6035","aa844b","b08b45"]),.5,3)
    # A bound sheaf against each gable joins the remaining rear hayricks
    # to the new timber siding. Grain crocks are outside the feeding aisle.
    for s in [-1,1]:
        z = s * 1.23
        m.loft([(.29,0,z,.18,.22),(.295,.24,z,.166,.196),(.30,.54,z,.109,.16),
                (.335,.76,z,.14,.184),(.35,.80,z,.067,.14)],"a77c44",axis=1,channel=.75)
        for y in [.41,.426,.444]:
            m.loft([(.30,y,z,.146,.19),(.30,y+.015,z,.146,.19)],"745132",axis=1)
        for x,scale in [(-.47,.72),(-.22,1.0)]:
            z=s*1.355
            m.loft([(x,y*scale,z,r*scale,r*scale) for y,r in
                    [(0,.108),(.045,.12),(.202,.145),(.28,.115),(.299,.098)]],
                   "895230",axis=1,channel=.5)
            m.loft([(x,y*scale,z,r*scale,r*scale) for y,r in
                    [(.255,.136),(.30,.12),(.316,.089),(.322,.064)]],
                   "9f1c14",axis=1,channel=.5)
            m.loft([(x,y*scale,z,r*scale,r*scale) for y,r in [(.275,.134),(.29,.129)]],
                   "d3a467",axis=1,channel=.5)
    interior = m.make("Stalls")
    m.paint(interior.data)
    return roof, interior


# The original thatch UVs survive surgery. Its project material is reattached
# in Godot so the adapted GLB doesn't embed a second set of large textures.
roof, interior = open_shelter()
hog = pig()
for obj in (roof, interior, hog):
    obj.data.materials.clear()
    obj.data.calc_loop_triangles()
    print(obj.name, len(obj.data.loop_triangles), "triangles", flush=True)
bpy.ops.export_scene.gltf(filepath=str(PLOTS / "pig_stalls.glb"), export_format="GLB",
                          export_yup=True, export_materials="NONE", export_animations=False,
                          export_skins=False, export_vertex_color="ACTIVE",
                          export_texcoords=True, export_normals=True)
