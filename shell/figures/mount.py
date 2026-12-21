# mount.py -- OUT.glb: builds the hanger a core of Aperture's staff hangs in (ApCore3D.qml), as
# glTF. It is the management rail of Portal 2 as we draw it: a rod comes down from the rail
# above the picture, a swivel turns under it, and a jointed arm reaches back from the swivel and
# down behind the core to a ball that sits in the socket on the back of the shell. From the
# front the core is free all round; the arm is seen above and behind it. Everything here is
# drawn from boxes, cylinders, spheres and swept profiles, so it belongs to StrixOS.
#
#   head      the rod from the rail and the housing of the swivel it ends in; goes up and down
#   sleeve    the tube the rod slides out of, up to the rail; stays where it is when the rest
#             bobs (the shell moves it 34 down, so it is drawn 34 higher than it is seen)
#   swivel    turns about the upright axis through the middle of the core: the core turns on
#             its own axis and the arm goes round with it. Its shoulder carries the arm
#   upperArm  the link from the shoulder back to the elbow
#   lowerArm  the link from the elbow down to the ball, and the ball
#   fork      leans to the side about the axis from the front of the core through its socket
#   cradle    nods about the axis across the middle of the core; the core hangs in it
#   socket    the cup on the back of the core the ball sits in; belongs to the cradle
#   cord      where the cable leaves the ball: an empty node now, which keeps the swing the
#             shell gives it. The cable runs from the back of the ball up along both links,
#             held by clips, into the swivel
#   strand    a short piece of that cable, which Mount.qml lays along the slack at the elbow
#             and the shoulder
#
# The two links are placed by Mount.qml (mount.sh writes the lines that do it): wherever the
# core leans and nods, they bend at the elbow so that the ball stays in the socket. Every part
# has its origin where it turns. Axes while building (Blender): x to the front, y to the side,
# z up; the middle of the core is the origin, and one unit is the unit of the core's model (its
# radius is about 15.5, and up to 16.8 over its panels).
import bpy, bmesh, math, sys
from mathutils import Vector, Matrix

out = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)

# The arm (mount.sh writes the same numbers into Mount.qml)
SHOULDER = Vector((-6.0, 0.0, 29.0))
LINK = 26.0
PORT = 25.0
BALL = 6.8
# The cable runs this far to the side of the arm, clear of the cheeks of its joints; it leaves
# the swivel at GLAND. Its slack at the shoulder and the elbow is drawn by Mount.qml
CABLE = 3.1
GLAND = Vector((-1.0, CABLE, 30.6))
RUN_UPPER = (3.6, LINK - 2.2)
RUN_LOWER = (3.6, LINK - BALL - 2.5)
# Where the arm stands when the core looks straight ahead: the elbow above and behind the ball
_d = Vector((-PORT, 0, 0)) - SHOULDER
_n = _d.normalized()
_up = Vector((-0.8, 0, 0.6))
_b = (_up - _n * _up.dot(_n)).normalized()
ELBOW = SHOULDER + _n * (_d.length / 2) + _b * math.sqrt(LINK ** 2 - (_d.length / 2) ** 2)


def material(name, colour, metallic, roughness):
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    tree = m.node_tree
    shader = next((n for n in tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if shader is None:
        shader = tree.nodes.new("ShaderNodeBsdfPrincipled")
        end = next((n for n in tree.nodes if n.type == "OUTPUT_MATERIAL"), None) or tree.nodes.new("ShaderNodeOutputMaterial")
        tree.links.new(shader.outputs["BSDF"], end.inputs["Surface"])
    shader.inputs["Base Color"].default_value = (*colour, 1)
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    return m


# Grey worn metal for the links as on the rail of the game, darker steel for the joints and the
# ball, pale caps on the pins, a polished rod, black cable
MATERIALS = {
    "steel": material("steel", (0.17, 0.175, 0.185), 0.6, 0.5),
    "dark": material("dark", (0.045, 0.047, 0.052), 0.65, 0.45),
    "pale": material("pale", (0.6, 0.61, 0.62), 0.0, 0.45),
    "chrome": material("chrome", (0.72, 0.74, 0.76), 1.0, 0.16),
    "rubber": material("rubber", (0.014, 0.014, 0.016), 0.0, 0.8),
}
ORDER = list(MATERIALS)
AXIS = {
    "x": Matrix.Rotation(math.radians(90), 4, "Y"),
    "y": Matrix.Rotation(math.radians(-90), 4, "X"),
    "z": Matrix.Identity(4),
}


class Part:
    """One part that moves as a whole: its pieces are added in the axes of the room."""

    def __init__(self, name, origin=(0, 0, 0), parent=None):
        self.name, self.origin, self.parent = name, Vector(origin), parent
        self.bm = bmesh.new()

    def paint(self, verts, mat):
        faces = {f for v in verts for f in v.link_faces}
        for f in faces:
            f.material_index = ORDER.index(mat)
        return faces

    def box(self, size, at, mat, bevel=0.25, turn=None):
        m = Matrix.Translation(Vector(at)) @ (turn or Matrix.Identity(4)) @ Matrix.Diagonal((*size, 1))
        verts = bmesh.ops.create_cube(self.bm, size=1, matrix=m)["verts"]
        self.paint(verts, mat)
        if bevel > 0:
            edges = list({e for v in verts for e in v.link_edges})
            bmesh.ops.bevel(self.bm, geom=edges, offset=bevel, offset_type="OFFSET", segments=2, profile=0.6, affect="EDGES", clamp_overlap=True)

    def rod(self, radius, start, end, mat, axis="z", at=(0, 0), bevel=0.0, segments=24):
        """A cylinder along an axis from `start` to `end`; `at` are its two other coordinates."""
        mid, depth = (start + end) / 2, abs(end - start)
        place = {"x": (mid, at[0], at[1]), "y": (at[0], mid, at[1]), "z": (at[0], at[1], mid)}[axis]
        m = Matrix.Translation(Vector(place)) @ AXIS[axis]
        verts = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segments, radius1=radius, radius2=radius, depth=depth, matrix=m)["verts"]
        faces = self.paint(verts, mat)
        if bevel > 0:
            rims = list({e for f in faces if len(f.verts) > 4 for e in f.edges})
            bmesh.ops.bevel(self.bm, geom=rims, offset=bevel, offset_type="OFFSET", segments=2, profile=0.6, affect="EDGES", clamp_overlap=True)

    def ball(self, radius, at, mat, segments=24, rings=14):
        m = Matrix.Translation(Vector(at)) @ Matrix.Rotation(math.radians(90), 4, "Y")
        verts = bmesh.ops.create_uvsphere(self.bm, u_segments=segments, v_segments=rings, radius=radius, matrix=m)["verts"]
        self.paint(verts, mat)

    def sweep(self, path, profile, mat, normal=None):
        """A profile (points across and outward) drawn along a path, closed at both ends."""
        path = [Vector(p) for p in path]
        n = Vector(normal) if normal else None
        rings = []
        for i, p in enumerate(path):
            t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            if n is None:
                ref = Vector((1, 0, 0)) if abs(t.x) < 0.9 else Vector((0, 1, 0))
                n = t.cross(ref).normalized()
            n = (n - t * n.dot(t)).normalized()
            b = t.cross(n)
            rings.append([self.bm.verts.new(p + n * u + b * v) for u, v in profile])
        faces = []
        count = len(profile)
        for a, b in zip(rings, rings[1:]):
            for j in range(count):
                faces.append(self.bm.faces.new((a[j], a[(j + 1) % count], b[(j + 1) % count], b[j])))
        faces.append(self.bm.faces.new(list(reversed(rings[0]))))
        faces.append(self.bm.faces.new(rings[-1]))
        for f in faces:
            f.material_index = ORDER.index(mat)

    def build(self):
        bm = self.bm
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
        # Round where the surface bends gently, an edge where it turns
        for f in bm.faces:
            f.smooth = True
        for e in bm.edges:
            e.smooth = len(e.link_faces) == 2 and e.calc_face_angle(0) < math.radians(38)
        mesh = bpy.data.meshes.new(self.name)
        bmesh.ops.translate(bm, verts=bm.verts[:], vec=-self.origin)
        bm.to_mesh(mesh)
        bm.free()
        for name in ORDER:
            mesh.materials.append(MATERIALS[name])
        self.object = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(self.object)
        return self.place()

    def place(self):
        if self.parent is not None:
            self.object.parent = self.parent.object
            self.object.location = self.origin - self.parent.origin
        else:
            self.object.location = self.origin
        return self


def empty(name, origin, parent):
    p = Part(name, origin, parent)
    p.object = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(p.object)
    return p.place()


def rounded(width, height, radius, steps=2):
    """The outline of a rectangle with round corners, anticlockwise"""
    pts = []
    for cx, cy, a0 in ((width / 2 - radius, height / 2 - radius, 0), (-width / 2 + radius, height / 2 - radius, 90),
                       (-width / 2 + radius, -height / 2 + radius, 180), (width / 2 - radius, -height / 2 + radius, 270)):
        for k in range(steps + 1):
            a = math.radians(a0 + 90 * k / steps)
            pts.append((cx + radius * math.cos(a), cy + radius * math.sin(a)))
    return pts


def circle(radius, steps=8):
    return [(radius * math.cos(2 * math.pi * k / steps), radius * math.sin(2 * math.pi * k / steps)) for k in range(steps)]


def bolt(part, at, axis="z", size=0.36, height=0.3, sign=1):
    a, b, c = at
    if axis == "z":
        part.rod(size, c, c + sign * height, "dark", "z", (a, b), segments=6)
    elif axis == "y":
        part.rod(size, b, b + sign * height, "dark", "y", (a, c), segments=6)
    else:
        part.rod(size, a, a + sign * height, "dark", "x", (b, c), segments=6)


def knuckle(part, at, radius, width, mat="dark"):
    """A round joint across the arm (along y) with a pale cap on each end of its pin"""
    x, _, z = at
    part.rod(radius, -width / 2, width / 2, mat, "y", (x, z), bevel=0.2, segments=24)
    for s in (-1, 1):
        part.rod(radius * 0.55, s * width / 2, s * (width / 2 + 0.35), "pale", "y", (x, z), bevel=0.08, segments=16)


def link(part, o, start, end, run, depth=3.6, wide=2.8):
    """A link of the arm along x from the joint at `o`, from `start` to `end` past it: a box
    section with a rib on top, and the cable along its side over `run`, held by three clips"""
    x0, x1, z = o.x + start, o.x + end, o.z
    part.sweep([(x0, 0, z), (x1, 0, z)], rounded(wide, depth, 0.7), "steel", normal=(0, 1, 0))
    part.box((x1 - x0 - 2.0, 0.9, 0.7), ((x0 + x1) / 2, 0, z + depth / 2 + 0.2), "dark", bevel=0.15)
    c0, c1 = o.x + run[0], o.x + run[1]
    part.rod(0.5, c0, c1, "rubber", "x", (-CABLE, z), segments=8)
    for k in range(3):
        x = c0 + (c1 - c0) * (0.2 + 0.3 * k)
        part.box((0.6, CABLE - wide / 2 + 0.2, 0.7), (x, -(CABLE + wide / 2) / 2, z), "dark", bevel=0.1)
        part.box((0.8, 1.3, 1.3), (x, -CABLE, z), "dark", bevel=0.2)


# ---------------------------------------------------------------- head: the rod and the housing
head = Part("head")
head.rod(1.9, 34.0, 140.0, "chrome", "z", segments=24)
head.rod(4.6, 32.0, 34.6, "dark", "z", bevel=0.3, segments=40)
head.rod(2.8, 34.6, 36.2, "steel", "z", bevel=0.2, segments=24)
for k in range(6):
    a = math.radians(30 + 60 * k)
    bolt(head, (3.7 * math.cos(a), 3.7 * math.sin(a), 34.6))
head.build()

# ---------------------------------------------------------------- sleeve: the tube to the rail
sleeve = Part("sleeve", parent=head)
lift = 34.0
sleeve.rod(2.9, 48.5 + lift, 300 + lift, "steel", "z", segments=28)
sleeve.rod(3.5, 46.6 + lift, 49.4 + lift, "dark", "z", bevel=0.3, segments=6)
sleeve.rod(3.25, 63.0 + lift, 65.0 + lift, "dark", "z", bevel=0.2, segments=28)
for y in (-1, 1):
    sleeve.box((1.6, 1.2, 2.0), (0, y * 3.6, 64.0 + lift), "dark", bevel=0.15)
sleeve.build()

# ---------------------------------------------------------------- swivel and shoulder
swivel = Part("swivel", parent=head)
swivel.rod(4.3, 30.4, 32.0, "chrome", "z", bevel=0.15, segments=40)
swivel.rod(3.9, 28.4, 30.4, "dark", "z", bevel=0.3, segments=40)
for k in range(8):
    a = math.radians(22.5 + 45 * k)
    bolt(swivel, (3.3 * math.cos(a), 3.3 * math.sin(a), 28.4), "z", 0.28, 0.28, -1)
# A mark on the turning ring, so that a turn is seen
swivel.box((0.5, 1.0, 1.0), (4.25, 0, 31.2), "pale", bevel=0)
# The block that carries the shoulder back from the axis, and its two cheeks
swivel.box((7.0, 3.6, 3.2), (-3.0, 0, 29.6), "dark", bevel=0.4)
for s in (-1, 1):
    swivel.box((5.2, 0.7, 5.4), (SHOULDER.x, s * 2.15, SHOULDER.z), "dark", bevel=0.2)
swivel.rod(0.75, -2.9, 2.9, "chrome", "y", (SHOULDER.x, SHOULDER.z), segments=12)
for s in (-1, 1):
    swivel.rod(1.1, s * 2.5, s * 2.95, "pale", "y", (SHOULDER.x, SHOULDER.z), segments=16)
# Where the cable goes into the swivel
swivel.box((1.6, CABLE - 1.4, 1.5), (GLAND.x, (CABLE + 1.8) / 2, GLAND.z), "dark", bevel=0.2)
swivel.box((1.0, 0.8, 1.6), (GLAND.x - 0.9, CABLE, GLAND.z), "dark", bevel=0.15)
swivel.build()

# ---------------------------------------------------------------- the arm
# Each link is drawn along x from its own joint; Mount.qml turns it to where it belongs
upper = Part("upperArm", SHOULDER, swivel)
o = SHOULDER
knuckle(upper, (o.x, 0, o.z), 1.9, 3.5, "steel")
link(upper, o, 1.2, LINK - 1.6, RUN_UPPER, depth=4.0, wide=3.0)
knuckle(upper, (o.x + LINK, 0, o.z), 2.6, 2.4)
upper.build()

lower = Part("lowerArm", ELBOW, swivel)
o = ELBOW
for s in (-1, 1):
    lower.box((5.2, 0.7, 5.0), (o.x + 0.9, s * 1.6, o.z), "dark", bevel=0.2)
lower.rod(0.6, -2.4, 2.4, "chrome", "y", (o.x, o.z), segments=12)
link(lower, o, 2.6, LINK - BALL - 0.8, RUN_LOWER, depth=3.6, wide=2.9)
# The collar the link ends in, and the ball that sits in the socket of the core
lower.rod(2.5, o.x + LINK - BALL - 1.8, o.x + LINK - BALL + 1.2, "dark", "x", (0, o.z), bevel=0.2, segments=6)
lower.ball(BALL, (o.x + LINK, 0, o.z), "steel", segments=28, rings=16)
ring = [(o.x + LINK + 0.0, (BALL + 0.25) * math.cos(a), o.z + (BALL + 0.25) * math.sin(a)) for a in [2 * math.pi * k / 40 for k in range(41)]]
lower.sweep(ring, rounded(1.4, 0.7, 0.2, 1), "steel", normal=(1, 0, 0))
# The frame the ball turns in, as on the rail of the game: a plate at each side, bolted together
for s in (-1, 1):
    lower.box((8.6, 0.6, 8.0), (o.x + LINK, s * (BALL + 0.3), o.z), "steel", bevel=0.25)
    lower.rod(1.0, s * (BALL + 0.6), s * (BALL + 1.0), "pale", "y", (o.x + LINK, o.z), bevel=0.1, segments=16)
for dx in (-3.6, 3.6):
    for dz in (-3.3, 3.3):
        lower.rod(0.35, -BALL - 0.1, BALL + 0.1, "dark", "y", (o.x + LINK + dx, o.z + dz), segments=8)
# The cable comes out of the back of the ball and bends round it into the run along the link
bend = [(-9.3, 0), (-7.2, 0.9), (-6.0, 2.9), (-4.6, 4.8), (-3.0, 6.1), (-1.5, 6.75)]
lower.sweep([(o.x + LINK + a, -CABLE, o.z + b) for a, b in bend], circle(0.5, 8), "rubber")
lower.box((1.2, 1.4, 1.0), (o.x + LINK - 1.3, -CABLE, o.z + 6.9), "dark", bevel=0.2,
          turn=Matrix.Rotation(math.radians(-12), 4, "Y"))
for a in (45, 135, 225, 315):
    r = math.radians(a)
    lower.box((1.6, 0.9, 0.9), (o.x + LINK, (BALL + 0.5) * math.cos(r), o.z + (BALL + 0.5) * math.sin(r)), "pale", bevel=0.15,
              turn=Matrix.Rotation(r, 4, "X"))
lower.build()

# ---------------------------------------------------------------- the core's side of the joint
fork = empty("fork", (0, 0, 0), swivel)
cradle = empty("cradle", (0, 0, 0), fork)
socket = Part("socket", (0, 0, 0), cradle)
# A plate on the hub of the port, a collar out of it, and a ring the ball turns in. The port's
# hub reaches 15.4 back from the middle, its rim 12.6 at a radius of 10
socket.rod(5.4, -17.0, -15.7, "dark", "x", (0, 0), bevel=0.3, segments=32)
for k in range(6):
    a = math.radians(30 + 60 * k)
    bolt(socket, (-17.0, 4.4 * math.cos(a), 4.4 * math.sin(a)), "x", 0.3, 0.3, -1)
socket.rod(3.6, -18.6, -17.0, "steel", "x", (0, 0), bevel=0.2, segments=28)
ring = [(-19.3, 4.6 * math.cos(a), 4.6 * math.sin(a)) for a in [2 * math.pi * k / 32 for k in range(33)]]
socket.sweep(ring, rounded(1.4, 1.2, 0.4, 1), "steel", normal=(1, 0, 0))
socket.build()

# ---------------------------------------------------------------- cord and the slack of the cable
# The cord is where the cable leaves the ball; nothing of it hangs free, so it is an empty node
# that takes the swing the shell gives it. The slack of the cable at the shoulder and at the
# elbow is drawn by Mount.qml from this one piece: a stretch of cable one unit long along x,
# laid end to end along a curve that opens and closes as the arm bends
cord = empty("cord", (-PORT, 0, 0), fork)
strand = Part("strand", (0, 0, 0), swivel)
strand.rod(0.5, -0.05, 1.05, "rubber", "x", (0, 0), segments=8)
strand.build()

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_animations=False, export_yup=True)
print("MOUNT", {o.name: len(o.data.vertices) if o.data else 0 for o in bpy.data.objects})
print("MOUNT elbow", tuple(round(c, 3) for c in ELBOW))
