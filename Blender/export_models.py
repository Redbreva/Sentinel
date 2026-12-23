"""Writes the figures as the game's mesh file, Sources/SentinelApp/Resources/Figures.mesh.

    Blender -b Blender/Sentinel_Models.blend --python Blender/export_models.py

builds them afresh from sentinel_models.py and writes, little-endian: "SNT1"; the number of
materials, then each one's colour, roughness, metal and glow as 6 floats; the number of
figures, then each one's vertex and index counts, in the order of the game's ObjectType; all
the vertices; all the indices. A vertex is 20 bytes: position (3 floats), normal (3 signed
bytes and a spare), material, tint x 160, light from the sky x 255, and a spare.
Game axes: x right, y up, z ahead, and every figure faces along z.
"""

import bpy, math, os, random, struct, sys
from mathutils import Vector
from mathutils.bvhtree import BVHTree

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
sys.dont_write_bytecode = True
import sentinel_models as sm

ORDER = ["tree", "boulder", "robot", "meanie", "sentry", "sentinel", "tower"]
RAYS, REACH = 40, 0.7

rnd = random.Random(1986)
SPHERE = []
for i in range(RAYS):
    z = 1 - (2 * i + 1) / RAYS
    r, a = math.sqrt(1 - z * z), i * math.pi * (3 - math.sqrt(5))
    SPHERE.append(Vector((r * math.cos(a), r * math.sin(a), z)))


def sky_seen(tree, p, n):
    """How open the point is to the light around it, 0 to 1."""
    start, seen = p + n * 0.0015, 0.0
    for s in SPHERE:
        d = (n + s * 0.999).normalized()
        hit = tree.ray_cast(start, d, REACH)
        seen += 1 if hit[0] is None else (hit[3] / REACH) ** 0.8 * 0.6
    return seen / RAYS


bpy.context.window.scene = bpy.data.scenes["Figures"] if "Figures" in bpy.data.scenes else bpy.context.scene
sm.build()
bpy.context.view_layer.update()
deps = bpy.context.evaluated_depsgraph_get()
mats, vertices, indices, counts = {}, [], [], []

for name in ORDER:
    root = bpy.data.objects[name]
    back = root.matrix_world.inverted()
    parts, points, tris = [], [], []
    for part in sorted(root.children, key=lambda o: o.name):
        ev = part.evaluated_get(deps)
        me = ev.to_mesh()
        me.calc_loop_triangles()
        m = back @ part.matrix_world
        base = len(points)
        points += [m @ v.co for v in me.vertices]
        tris += [tuple(base + i for i in t.vertices) for t in me.loop_triangles]
        tint = me.color_attributes.get("tint")
        slots = [s.material.name for s in part.material_slots]
        for t in me.loop_triangles:
            for l in t.loops:
                v = me.loops[l].vertex_index
                parts.append((base + v, (m.to_3x3() @ Vector(me.corner_normals[l].vector)).normalized(), slots[min(t.material_index, len(slots) - 1)], tint.data[v].color[0] if tint else 1.0))
        ev.to_mesh_clear()
    k = len(points)
    ground = [Vector(p) for p in ((-3, -3, -0.001), (3, -3, -0.001), (3, 3, -0.001), (-3, 3, -0.001))]
    tree = BVHTree.FromPolygons(points + ground, tris + [(k, k + 1, k + 2), (k, k + 2, k + 3)])
    known, figure = {}, []
    for v, n, mat, tint in parts:
        key = (v, round(n.x, 2), round(n.y, 2), round(n.z, 2), mat)
        if key not in known:
            known[key] = len(known)
            mi = mats.setdefault(mat, len(mats))
            glow = bpy.data.materials[mat]["glow"] > 0
            p = points[v]
            light = 1.0 if glow else sky_seen(tree, p, n)
            vertices.append(struct.pack("<3f4b4B", -p.x, p.z, -p.y, *(round(c * 127) for c in (-n.x, n.z, -n.y)), 0, mi, max(0, min(255, round(tint * 160))), max(0, min(255, round(light * 255))), 0))
        figure.append(known[key])
    indices += figure
    counts.append((len(known), len(figure)))
    print(name, len(root.children), "parts,", len(known), "vertices,", len(figure) // 3, "triangles")

out = os.path.join(here, "..", "Sources", "SentinelApp", "Resources", "Figures.mesh")
os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out, "wb") as f:
    f.write(b"SNT1" + struct.pack("<I", len(mats)))
    for name in mats:
        m = bpy.data.materials[name]
        f.write(struct.pack("<6f", *m["colour"], m["rough"], m["metal"], m["glow"]))
    f.write(struct.pack("<I", len(counts)) + b"".join(struct.pack("<2I", *c) for c in counts))
    f.write(b"".join(vertices) + struct.pack("<%dI" % len(indices), *indices))
print("wrote", os.path.normpath(out), os.path.getsize(out), "bytes; materials:", ", ".join(mats))
