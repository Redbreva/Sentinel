"""The Sentinel's Hi-Res figures, built at game size: one tile is one unit.

Run in Blender (Scripting tab, or exec from a session). Every figure stands on z = 0 at the
origin of its own empty, faces -Y and is as tall as the game's rules say: a boulder is 0.5,
the tower 1.0, and every pair of eyes 0.875 above its feet. export_models.py turns them into
the game's mesh file.
"""

import bpy, bmesh, math, random
from mathutils import Vector, Matrix, noise

TAU = math.tau


# --- Materials --------------------------------------------------------------------------

def material(name, colour, rough=0.6, metal=0.0, glow=0.0):
    """Colours are linear. The mesh's 'tint' attribute darkens and lightens them."""
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    b = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(b.outputs[0], out.inputs[0])
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Base Color"].default_value = (*colour, 1)
    if glow:
        b.inputs["Emission Color"].default_value = (*colour, 1)
        b.inputs["Emission Strength"].default_value = glow
    else:
        a = nt.nodes.new("ShaderNodeAttribute")
        a.attribute_name = "tint"
        mix = nt.nodes.new("ShaderNodeVectorMath")
        mix.operation = "MULTIPLY"
        mix.inputs[1].default_value = colour
        nt.links.new(a.outputs["Color"], mix.inputs[0])
        nt.links.new(mix.outputs[0], b.inputs["Base Color"])
    m["rough"], m["metal"], m["glow"], m["colour"] = rough, metal, glow, list(colour)
    m.diffuse_color = (*colour, 1)
    return m


def materials():
    return {
        "robe": material("robe", (0.42, 0.045, 0.05), 0.72),
        "robe_dark": material("robe_dark", (0.035, 0.03, 0.045), 0.8),
        "sentry_robe": material("sentry_robe", (0.30, 0.16, 0.055), 0.78),
        "gold": material("gold", (0.85, 0.52, 0.16), 0.28, 1.0),
        "void": material("void", (0.004, 0.004, 0.006), 1.0),
        "eye": material("eye", (1.0, 0.42, 0.05), 0.4, 0, 4),
        "eye_red": material("eye_red", (1.0, 0.05, 0.02), 0.4, 0, 4),
        "silver": material("silver", (0.25, 0.25, 0.255), 0.40, 0.35),
        "silver_pale": material("silver_pale", (0.35, 0.35, 0.36), 0.34, 0.45),
        "steel": material("steel", (0.58, 0.58, 0.59), 0.24, 0.6),
        "cloth": material("cloth", (0.17, 0.17, 0.18), 0.7),
        "amber": material("amber", (0.55, 0.060, 0.006), 0.4, 0, 0.16),
        "amber_line": material("amber_line", (0.95, 0.33, 0.05), 0.4, 0, 0.45),
        "eye_hot": material("eye_hot", (1.0, 0.42, 0.24), 0.4, 0, 1.6),
        "eye_sad": material("eye_sad", (1.0, 0.045, 0.008), 0.4, 0, 0.9),
        "joint": material("joint", (0.040, 0.040, 0.043), 0.45, 0.6),
        "bone": material("bone", (0.62, 0.52, 0.36), 0.6),
        "rag": material("rag", (0.34, 0.035, 0.02), 0.85),
        "leaf": material("leaf", (0.075, 0.27, 0.075), 0.75),
        "bark": material("bark", (0.11, 0.055, 0.028), 0.9),
        "rock": material("rock", (0.36, 0.29, 0.22), 0.88),
        "stone": material("stone", (0.44, 0.44, 0.47), 0.7),
        "stone_dark": material("stone_dark", (0.085, 0.09, 0.12), 0.55),
    }


# --- Building blocks --------------------------------------------------------------------

def finish(name, bm, mat, parent, smooth=40, subsurf=0, bevel=0.0, solid=0.0, tint=None, segments=2):
    me = bpy.data.meshes.new(name)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.parent = parent
    for m in mat if isinstance(mat, (list, tuple)) else [mat]:
        me.materials.append(m)
    if solid:
        s = ob.modifiers.new("Thick", "SOLIDIFY")
        s.thickness, s.offset = solid, -1
    if bevel:
        b = ob.modifiers.new("Bevel", "BEVEL")
        b.width, b.segments, b.limit_method, b.angle_limit = bevel, segments, "ANGLE", math.radians(25)
    if subsurf:
        s = ob.modifiers.new("Subdivide", "SUBSURF")
        s.levels = s.render_levels = subsurf
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(smooth))
    a = me.color_attributes.new("tint", "FLOAT_COLOR", "POINT")
    for v in me.vertices:
        t = tint(v.co) if tint else 1.0
        a.data[v.index].color = (t, t, t, 1)
    return ob


def surface(rows, closed=True, cap_top=False, cap_bottom=False):
    """A skin over rows of points, each row the same length."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    n = len(rows[0])
    for a, b in zip(vs, vs[1:]):
        for i in range(n if closed else n - 1):
            j = (i + 1) % n
            bm.faces.new((a[i], a[j], b[j], b[i]))
    if cap_bottom:
        bm.faces.new(reversed(vs[0]))
    if cap_top:
        bm.faces.new(vs[-1])
    return bm


def ease(points, h):
    """Smooth interpolation through (height, value) points."""
    if h <= points[0][0]:
        return points[0][1]
    for (h0, a), (h1, b) in zip(points, points[1:]):
        if h <= h1:
            t = (h - h0) / (h1 - h0)
            t = t * t * (3 - 2 * t)
            return a + (b - a) * t
    return points[-1][1]


def around(n, start=0.0, arc=TAU):
    """Angles measured from the front, -Y, going to the figure's left."""
    return [start + arc * i / n for i in range(n)]


def at(theta, r, z, depth=1.0):
    return Vector((math.sin(theta) * r, -math.cos(theta) * r * depth, z))


def tube(path, radii, sides=12, squash=1.0):
    rows, side = [], None
    for i, p in enumerate(path):
        a, b = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        d = (b - a).normalized()
        # Carried along the path, so the skin never twists.
        side = d.cross(Vector((0, 1, 0)) if abs(d.y) < 0.9 else Vector((1, 0, 0))) if side is None else side - d * side.dot(d)
        side.normalize()
        up = side.cross(d)
        rows.append([p + (side * math.cos(t) + up * math.sin(t) * squash) * radii[i] for t in around(sides)])
    return surface(rows, cap_top=True, cap_bottom=True)


def curve(points, n):
    """Points along a smooth line through the given ones."""
    pts = [Vector(p) for p in points]
    pts = [pts[0] * 2 - pts[1]] + pts + [pts[-1] * 2 - pts[-2]]
    out = []
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1:i + 3]
        for k in range(n):
            t = k / n
            out.append(0.5 * ((2 * p1) + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
    return out + [pts[-2]]


def box(size, centre, taper=(1, 1)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts:
        k = taper if v.co.z > 0 else (1, 1)
        v.co = Vector((v.co.x * size[0] * k[0], v.co.y * size[1] * k[1], v.co.z * size[2])) + Vector(centre)
    return bm


def ball(r, centre, scale=(1, 1, 1), detail=3):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=detail, radius=r)
    for v in bm.verts:
        v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2])) + Vector(centre)
    return bm


# --- Robed figures ----------------------------------------------------------------------

def robe(parent, m, name, profile, depth, folds, deep, top, bottom, cloth):
    """Cloth hanging in folds, deepest at the hem."""
    def radius(theta, h):
        t = min(1, (h - bottom) / (top - bottom))
        sway = 0.35 * math.sin(3 * theta + 1.3) + 0.5 * math.sin(5 * theta + 4 * t)
        fold = 1 - abs(math.sin(folds / 2 * theta + sway)) ** 0.7 * 2
        front = min(1, abs(math.remainder(theta, TAU)) / 0.55)
        return ease(profile, h) * (1 + deep * (1 - t) ** 1.1 * fold * front)

    rows = []
    for k in range(31):
        h = bottom + (top - bottom) * k / 30
        rows.append([at(t, radius(t, h), h, depth) for t in around(96)])
    low = [r[0].z for r in rows]

    def shade(co):
        theta = math.atan2(co.x, -co.y / depth)
        r = math.hypot(co.x, co.y / depth) / max(ease(profile, co.z), 1e-3)
        t = (co.z - bottom) / (top - bottom)
        return max(0.35, min(1.25, 0.72 + 3.2 * (r - 1) + 0.28 * t))

    finish(name, surface(rows, cap_bottom=True), cloth, parent, smooth=75, tint=shade)
    return radius


def tabard(parent, name, radius, depth, half, top, bottom, mat, out, thick):
    rows = []
    for k in range(25):
        h = bottom + (top - bottom) * k / 24
        w = half * (1.15 - 0.3 * (h - bottom) / (top - bottom))
        rows.append([at(-w + 2 * w * i / 10, radius(-w + 2 * w * i / 10, h) + out, h, depth) for i in range(11)])
    finish(name, surface(rows, closed=False), mat, parent, smooth=75, solid=thick)


def hood(parent, m, z, size, peak, cloth, eye, eye_gap=0.034, trim=None):
    """A deep cowl with nothing in it but eyes."""
    rows, n = [], 40
    for k in range(21):
        phi = math.pi * (0.01 + 0.87 * k / 20)
        row = []
        for t in around(n):
            d = Vector((math.sin(t) * math.sin(phi), -math.cos(t) * math.sin(phi), math.cos(phi)))
            up = max(d.z, 0)
            p = Vector((d.x * size * 1.06, d.y * size * 1.16, d.z * size * 1.02))
            # Heavy cloth: it falls in a soft ridge to a low point behind, spreads on to the
            # shoulders, and its brow hangs forward over the face.
            p += Vector((0, 1.5 * peak, 0.45 * peak)) * max(0, d.z + 0.15) ** 2 * max(0, 0.35 + d.y)
            p.z += size * 0.10 * max(0, 1 - abs(d.x) * 2.6) * up
            p.x *= 1 + 0.30 * max(0, -d.z) ** 1.5
            if d.y < 0:
                p.y -= size * 0.42 * (1 - abs(d.x)) * max(0, 1 - abs(d.z - 0.45) * 1.3)
            row.append(p + Vector((0, 0, z)))
        rows.append(row)
    bm = surface(rows, cap_bottom=True)
    bm.faces.ensure_lookup_table()
    c = Vector((0, 0, z))
    gone = []
    for f in bm.faces:
        p = f.calc_center_median() - c
        if p.y < 0 and (p.x / (size * 0.72)) ** 2 + ((p.z + size * 0.16) / (size * 0.80)) ** 2 < 1:
            gone.append(f)
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    # Tidy the mouth of the cowl into a smooth oval.
    rim = [v for v in bm.verts if v.is_boundary and v.co.y < -size * 0.2 and v.co.z > z - size * 1.0]
    for v in rim:
        a = math.atan2((v.co.z - z + size * 0.16) / 0.80, v.co.x / 0.72)
        v.co.x, v.co.z = math.cos(a) * size * 0.72, z - size * 0.16 + math.sin(a) * size * 0.80
        v.co.y = -size * (1.12 + 0.34 * max(0, math.sin(a)) ** 1.5 - 0.10 * abs(math.cos(a)))
    rim.sort(key=lambda v: math.atan2(v.co.z - z + size * 0.16, v.co.x))
    edge = [v.co.copy() for v in rim]
    shade = lambda co: 0.75 + 0.35 * max(0, min(1, (co.z - z + size) / (2 * size)))
    finish("Cowl", bm, cloth, parent, smooth=80, solid=size * 0.09, subsurf=1, tint=shade)
    if trim and len(edge) > 6:
        rows = []
        for i, p in enumerate(edge):
            d = (edge[(i + 1) % len(edge)] - edge[i - 1]).normalized()
            side = d.cross(Vector((0, -1, 0))).normalized()
            rows.append([p + (side * math.cos(t) + Vector((0, -1, 0)) * math.sin(t)) * size * 0.07 for t in around(8)])
        finish("Cowl trim", surface(rows + rows[:1]), trim, parent, smooth=80)
    finish("Dark", ball(size * 0.93, (0, size * 0.04, z - size * 0.06), (0.98, 1.04, 0.98)), m["void"], parent)
    for s in (-1, 1):
        e = ball(size * 0.125, (s * eye_gap, -size * 0.90, z - size * 0.02), (1.45, 0.5, 0.58), 2)
        bmesh.ops.rotate(e, verts=e.verts, cent=(s * eye_gap, -size * 0.90, z), matrix=Matrix.Rotation(s * -0.30, 3, "Y"))
        finish("Eye", e, eye, parent)


def sleeves(parent, m, shoulder, reach, hand, wide, cloth, trim=None):
    for s in (-1, 1):
        path = curve([(s * shoulder[0], 0.012, shoulder[1]), (s * reach[0], -reach[1] * 0.45, reach[2]), (s * hand[0], -hand[1], hand[2])], 9)
        n = len(path)
        radii = [wide * (0.62 + 0.75 * (i / (n - 1)) ** 2) for i in range(n)]
        finish("Sleeve", tube(path, radii, 20, 1.15), cloth, parent, smooth=70,
               tint=lambda co: 0.72 + 0.35 * max(0, min(1, (co.z - hand[2]) / (shoulder[1] - hand[2]))))
        d = (path[-1] - path[-3]).normalized()
        if trim:
            finish("Cuff", tube([path[-1] - d * 0.010, path[-1] + d * 0.006], [radii[-1] * 1.05] * 2, 20, 1.15), trim, parent, smooth=50)
        finish("Cuff dark", tube([path[-1], path[-1] + d * 0.007], [radii[-1] * 0.86] * 2, 20, 1.15), m["void"], parent, smooth=50)


def collar(parent, name, mat, z0, z1, r0, r1, depth, wave=0.0, thick=0.012):
    """A mantle over the shoulders."""
    rows = []
    for k in range(13):
        t = k / 12
        r = r0 + (r1 - r0) * math.sin(t * math.pi / 2) ** 1.5
        rows.append([at(a, r * (1 + wave * (1 - t) * math.cos(8 * a)), z0 + (z1 - z0) * (1 - (1 - t) ** 1.6), depth) for a in around(72)])
    finish(name, surface(rows), mat, parent, smooth=75, solid=thick, tint=lambda co: 0.7 + 0.4 * (co.z - z0) / (z1 - z0))


def sentinel(p, m):
    finish("Plinth", box((0.44, 0.40, 0.055), (0, 0, 0.0275)), m["stone_dark"], p, bevel=0.008)
    finish("Plinth step", box((0.38, 0.34, 0.035), (0, 0, 0.0725)), m["gold"], p, bevel=0.006)
    prof = [(0.09, 0.185), (0.22, 0.165), (0.45, 0.145), (0.66, 0.158), (0.76, 0.165), (0.83, 0.12), (0.88, 0.07)]
    r = robe(p, m, "Robe", prof, 0.86, 13, 0.15, 0.88, 0.09, m["robe"])
    tabard(p, "Tabard edge", r, 0.86, 0.46, 0.63, 0.115, m["gold"], 0.006, 0.006)
    tabard(p, "Tabard", r, 0.86, 0.39, 0.63, 0.130, m["robe_dark"], 0.011, 0.006)
    collar(p, "Mantle", m["robe"], 0.655, 0.875, 0.205, 0.075, 0.88, 0.035)
    collar(p, "Mantle edge", m["gold"], 0.645, 0.668, 0.209, 0.203, 0.88, 0.035, 0.006)
    sleeves(p, m, (0.15, 0.72), (0.185, 0.10, 0.56), (0.036, 0.185, 0.50), 0.050, m["robe"], m["gold"])
    hood(p, m, 0.980, 0.128, 0.110, m["robe"], m["eye"], 0.044, trim=m["gold"])


def sentry(p, m):
    prof = [(0.0, 0.180), (0.14, 0.158), (0.38, 0.135), (0.60, 0.150), (0.68, 0.155), (0.75, 0.11), (0.80, 0.065)]
    r = robe(p, m, "Robe", prof, 0.86, 11, 0.14, 0.80, 0.0, m["sentry_robe"])
    tabard(p, "Tabard", r, 0.86, 0.36, 0.58, 0.03, m["robe_dark"], 0.007, 0.006)
    collar(p, "Mantle", m["sentry_robe"], 0.60, 0.80, 0.185, 0.070, 0.88, 0.03)
    sleeves(p, m, (0.135, 0.65), (0.170, 0.09, 0.50), (0.034, 0.170, 0.445), 0.044, m["sentry_robe"])
    hood(p, m, 0.868, 0.104, 0.070, m["sentry_robe"], m["eye"], 0.036)


# --- Robot, meanie ----------------------------------------------------------------------

def prism(profile, half):
    """A side view, (depth, height) points, drawn out sideways to half(height)."""
    bm = bmesh.new()
    sides = [[bm.verts.new((s * half(z), y, z)) for y, z in profile] for s in (-1, 1)]
    for i in range(len(profile)):
        j = (i + 1) % len(profile)
        bm.faces.new((sides[0][i], sides[0][j], sides[1][j], sides[1][i]))
    for s in sides:
        bm.faces.new(s)
    return bm


def drum(x0, x1, r, y, z, sides=28):
    """A cylinder lying across the figure."""
    return tube([Vector((x0, y, z)), Vector((x1, y, z))], [r, r], sides)


def robot(p, m):
    """After Marvin, the Paranoid Android, as he appears on screen in the BBC's 1981 series."""
    silver, pale, dark, black = m["silver"], m["silver_pale"], m["joint"], m["void"]

    def block(name, size, centre, mat=silver, taper=(1, 1), bevel=0.005, segments=2):
        return finish(name, box(size, centre, taper), mat, p, bevel=bevel, segments=segments)

    def shape(name, profile, half, mat=silver, x=0.0, bevel=0.004, segments=2, smooth=30):
        ob = finish(name, prism(profile, half if callable(half) else lambda z: half), mat, p, smooth=smooth, bevel=bevel, segments=segments)
        ob.data.transform(Matrix.Translation((x, 0, 0)))
        return ob

    def turned(since, matrix):
        for c in p.children:
            if c not in since:
                c.data.transform(matrix)

    def about(pivot, degrees, axis):
        pivot = Vector(pivot)
        return Matrix.Translation(pivot) @ Matrix.Rotation(math.radians(degrees), 4, axis) @ Matrix.Translation(-pivot)

    for s in (-1, 1):
        x = s * 0.057
        # Boots: a splayed sole, a wedge with a black instep, and a cuff.
        shape("Sole", [(0.070, 0), (-0.118, 0), (-0.118, 0.009), (0.070, 0.009)], 0.052, x=x, bevel=0.003)
        shape("Boot", [(0.062, 0.009), (-0.108, 0.009), (-0.104, 0.024), (-0.046, 0.054), (0.050, 0.060)], lambda z: 0.0495 - 0.26 * z, x=x)
        shape("Instep", [(-0.040, 0.0560), (-0.092, 0.0300), (-0.090, 0.0335), (-0.038, 0.0610)], 0.024, black, x=x, bevel=0)
        block("Boot cuff", (0.080, 0.092, 0.018), (x, 0.004, 0.063), taper=(0.84, 0.84), bevel=0.003)
        # A plain shin, a ribbed knee pad sunk in black, and a banded thigh.
        block("Shin", (0.062, 0.070, 0.058), (x, 0.004, 0.094), bevel=0.006)
        block("Knee", (0.074, 0.082, 0.092), (x, 0.002, 0.163), bevel=0.007)
        block("Knee well", (0.052, 0.008, 0.078), (x, -0.0395, 0.165), black, bevel=0.003)
        for k in range(4):
            block("Knee rib", (0.042, 0.014, 0.0135), (x, -0.0420, 0.1385 + 0.0177 * k), bevel=0.0035)
        block("Thigh core", (0.080, 0.092, 0.100), (x, 0.002, 0.256), black, bevel=0)
        for k in range(4):
            wide = 0.086 + 0.0014 * k
            block("Thigh band", (wide, 0.100 + 0.0014 * k, 0.0235), (x, 0.002, 0.2175 + 0.0252 * k), taper=(0.98, 0.98), bevel=0.0035)

    # Black between thighs and hips; a ridged box with a pale tray; the flared apron.
    block("Pelvis", (0.200, 0.118, 0.056), (0, 0, 0.325), black, bevel=0.004)
    block("Hip box", (0.232, 0.150, 0.068), (0, 0, 0.383), bevel=0.005)
    for z in (0.386, 0.400):
        block("Hip ridge", (0.236, 0.156, 0.0050), (0, 0, z), bevel=0.002)
    block("Hip tray", (0.150, 0.034, 0.024), (0, -0.070, 0.360), pale, bevel=0.004)
    rows = [[Vector((x * a, y * b, z)) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for z, a, b in ((0.417, 0.132, 0.099), (0.424, 0.132, 0.099), (0.474, 0.106, 0.077))]
    finish("Apron", surface(rows, cap_top=True, cap_bottom=True), pale, p, bevel=0.005)
    for z in (0.432, 0.446):
        finish("Apron bolt", ball(0.0045, (0, -0.0970 + 0.44 * (z - 0.424), z), (1, 0.6, 1), 2), dark, p)

    # Four broad ribs at the waist, and a square chest.
    block("Waist core", (0.194, 0.136, 0.118), (0, 0, 0.530), black, bevel=0)
    for k in range(4):
        block("Waist rib", (0.204, 0.146, 0.0268), (0, 0, 0.4875 + 0.0292 * k), taper=(0.985, 0.975), bevel=0.0050, segments=3)
    block("Chest", (0.208, 0.150, 0.142), (0, 0, 0.657), bevel=0.009, segments=3)
    block("Shoulder yoke", (0.196, 0.130, 0.010), (0, 0, 0.731), dark, bevel=0.003)

    # The chest unit: a plain plate, a slot, and an amber panel alight at the bottom,
    # between two metal strips with holes in them.
    block("Chest unit", (0.088, 0.026, 0.142), (0, -0.080, 0.655), bevel=0.006)
    front = -0.0935
    block("Unit plate", (0.074, 0.006, 0.050), (0, front, 0.693), pale, taper=(0.94, 1), bevel=0.003)
    block("Unit slot", (0.066, 0.004, 0.026), (0, front, 0.649), black, bevel=0.0015)
    block("Slot screen", (0.042, 0.004, 0.016), (0, front - 0.0012, 0.649), m["cloth"], bevel=0.002)
    block("Amber frame", (0.076, 0.010, 0.050), (0, front + 0.002, 0.609), pale, bevel=0.0025)
    block("Amber panel", (0.066, 0.004, 0.041), (0, front - 0.0030, 0.609), m["amber"], bevel=0.0012)
    for z in (0.5945, 0.6040, 0.6235):
        block("Amber line", (0.054, 0.002, 0.0011), (0, front - 0.0052, z), m["amber_line"], bevel=0)
    for x in (-0.027, 0.004, 0.027):
        block("Amber line", (0.0011, 0.002, 0.029), (x, front - 0.0052, 0.609), m["amber_line"], bevel=0)
    for s in (-1, 1):
        block("Fins backing", (0.040, 0.010, 0.128), (s * 0.078, -0.076, 0.655), black, bevel=0)
        for k in range(12):
            block("Fin", (0.038, 0.010, 0.0050), (s * 0.078, -0.0790, 0.599 + 0.0102 * k), bevel=0.0012)
        block("Port strip", (0.021, 0.012, 0.130), (s * 0.0735, -0.0865, 0.655), m["steel"], bevel=0.0030)
        for z in (0.601, 0.617, 0.633, 0.663, 0.678, 0.693, 0.708):
            finish("Port", tube([Vector((s * 0.0735, -0.090, z)), Vector((s * 0.0735, -0.0933, z))], [0.0048, 0.0048], 12), black, p)

    for s in (-1, 1):
        # Shoulder: a polished hoop, a black gap, and a drum lying across. Its end and the
        # elbow's are black discs, joined by a black strip down the outside of the arm.
        finish("Hoop", drum(s * 0.098, s * 0.113, 0.064, 0, 0.674, 40), m["steel"], p, bevel=0.005, segments=3)
        finish("Shoulder gap", drum(s * 0.112, s * 0.126, 0.055, 0, 0.674, 32), black, p)
        a, face = s * 0.156, s * 0.188
        finish("Shoulder", drum(s * 0.122, face, 0.045, 0, 0.684, 36), silver, p, bevel=0.004)
        finish("Drum face", drum(face - s * 0.002, face + s * 0.0015, 0.0385, 0, 0.684, 32), black, p)
        for k in (-1, 1):
            finish("Face plate", box((0.005, 0.024, 0.026), (face + s * 0.002, 0, 0.684 + 0.0165 * k)), m["steel"], p, bevel=0.003)
            finish("Face bolt", drum(face + s * 0.003, face + s * 0.0075, 0.0052, 0, 0.684 + 0.0165 * k, 12), pale, p, bevel=0.001)
            finish("Face stud", ball(0.0034, (face + s * 0.001, -0.0255, 0.684 + 0.010 * k), detail=2), pale, p)
        block("Upper arm", (0.060, 0.072, 0.040), (a, 0, 0.626), pale)
        block("Arm boss", (0.024, 0.008, 0.020), (a, -0.037, 0.630), bevel=0.0035)
        block("Arm strip", (0.004, 0.020, 0.090), (face, 0, 0.622), black, bevel=0)
        block("Arm joint", (0.050, 0.060, 0.026), (a, 0, 0.597), black, bevel=0.003)
        for t in (-1, 0, 1):
            finish("Joint knob", drum(a + t * 0.0165 - 0.006, a + t * 0.0165 + 0.006, 0.0085, -0.031, 0.598, 16), m["steel"], p, bevel=0.002)
        finish("Elbow", drum(s * 0.126, face, 0.037, 0, 0.560, 36), silver, p, bevel=0.004)
        finish("Elbow band", drum(a - 0.010, a + 0.010, 0.0385, 0, 0.560, 36), pale, p, bevel=0.002)
        finish("Elbow face", drum(face - s * 0.002, face + s * 0.0015, 0.0335, 0, 0.560, 32), black, p)

        # Everything below the elbow swings forward, and the hands turn in.
        since = set(p.children)
        block("Forearm", (0.068, 0.080, 0.092), (a, 0, 0.492), pale, taper=(0.86, 0.90), bevel=0.007, segments=3)
        block("Forearm plate", (0.050, 0.005, 0.050), (a, -0.0375, 0.492), silver, taper=(0.9, 1), bevel=0.0015)
        shape("Lever", [(0.012, 0.572), (-0.010, 0.572), (-0.014, 0.500), (0.006, 0.462), (0.022, 0.470), (0.014, 0.520)], 0.004, m["steel"], x=face + s * 0.004, bevel=0.0025)
        block("Cuff", (0.060, 0.070, 0.024), (a, 0, 0.436), black, bevel=0.005)
        wrist = set(p.children)
        # A big mitten: polished shells over a black palm, a row of rivets at the knuckles.
        block("Palm", (0.046, 0.044, 0.100), (a, 0.004, 0.376), black, bevel=0.007)
        for t in (-1, 1):
            shape("Hand shell", [(t * 0.018, 0.424), (t * 0.033, 0.418), (t * 0.040, 0.372), (t * 0.028, 0.316), (t * 0.016, 0.322), (t * 0.022, 0.372)], lambda z: 0.034 - 0.10 * (0.424 - z), pale, x=a, bevel=0.0045, segments=3)
        block("Knuckle", (0.064, 0.066, 0.022), (a, 0, 0.418), pale, bevel=0.008, segments=3)
        for k in range(4):
            finish("Rivet", ball(0.0032, (a + (k - 1.5) * 0.0125, -0.0385, 0.392), detail=2), dark, p)
        turned(wrist, about((a, 0, 0.432), -10, "X") @ about((a, 0, 0.432), s * 34, "Z") @ about((a, 0, 0.432), s * 6, "Y"))
        turned(since, about((a, 0, 0.560), -24, "X"))

    # A thick polished neck, with a pair of bolts.
    finish("Neck ring", tube([Vector((0, 0, 0.734)), Vector((0, 0, 0.741))], [0.075, 0.073], 32), black, p, bevel=0.002)
    finish("Neck", tube([Vector((0, 0, 0.738)), Vector((0, 0, 0.768))], [0.064, 0.064], 40), m["steel"], p)
    for t in (-1, 1):
        finish("Neck bolt", ball(0.0075, (t * 0.026, -0.0585, 0.752), detail=2), dark, p)

    # The head is one sheet of metal: over the brow, scooped back beneath it, then sloping
    # out down the face to a rounded jaw.
    since = set(p.children)
    front = [(-0.030, 0.955), (-0.058, 0.9545), (-0.074, 0.9490), (-0.083, 0.9390), (-0.0880, 0.9250), (-0.0880, 0.9080), (-0.0850, 0.9045),
             (-0.0700, 0.9055), (-0.0605, 0.9020), (-0.0565, 0.8950), (-0.0560, 0.8860), (-0.0590, 0.8620), (-0.0665, 0.8340),
             (-0.0755, 0.8080), (-0.0800, 0.7920), (-0.0790, 0.7790), (-0.0700, 0.7690)]
    back = [(0.046, 0.769), (0.072, 0.786), (0.088, 0.820), (0.094, 0.860), (0.089, 0.900), (0.072, 0.930), (0.046, 0.948), (0.015, 0.955)]
    wide = lambda z: 0.0860 - 0.050 * (z - 0.765)
    # Cut the corners of the back twice over, to round it.
    for _ in range(2):
        back = back[:1] + [tuple(a * u + b * (1 - u) for a, b in zip(q, r)) for q, r in zip(back, back[1:]) for u in (0.75, 0.25)] + back[-1:]
    shape("Head", front + back, wide, bevel=0.0060, segments=4, smooth=50)
    block("Under jaw", (0.136, 0.120, 0.014), (0, 0, 0.764), dark, bevel=0.003)

    def face(x, z, lift=0.0):
        """On the sloping sheet, lift in front of it."""
        for (y0, z0), (y1, z1) in zip(front[9:], front[10:]):
            if z >= z1:
                break
        t = (z0 - z) / (z0 - z1)
        n = Vector((0, -(z0 - z1), y1 - y0)).normalized()
        n = -n if n.y > 0 else n
        return Vector((x, y0 + (y1 - y0) * t, z)) + n * lift

    def on_face(points, mat, name, lift, thick=0.005):
        rows = [[face(x, z, lift - thick) for x, z in points], [face(x, z, lift) for x, z in points]]
        finish(name, surface(rows, cap_top=True, cap_bottom=True), mat, p, smooth=20)

    # The nose hangs from the brow, a thin tall wedge.
    shape("Nose", [(-0.045, 0.930), (-0.0855, 0.926), (-0.0860, 0.848), (-0.0800, 0.836), (-0.056, 0.838)], lambda z: 0.0060 + 0.03 * (0.93 - z), bevel=0.0028, segments=3)

    for s in (-1, 1):
        # Small drooping triangles, burning brightest beside the nose.
        on_face([(s * 0.0235, 0.8850), (s * 0.0225, 0.8590), (s * 0.0650, 0.8480)], black, "Eye rim", 0.0012)
        on_face([(s * 0.0253, 0.8810), (s * 0.0245, 0.8610), (s * 0.0585, 0.8520)], m["eye_sad"], "Eye", 0.0026)
        on_face([(s * 0.0275, 0.8755), (s * 0.0268, 0.8635), (s * 0.0420, 0.8590)], m["eye_hot"], "Eye heart", 0.0032)
        for k in range(1, 5):
            z = 0.8535 + 0.0050 * k
            far = lambda z: 0.0585 - (z - 0.8520) * 1.145
            on_face([(s * 0.0245, z), (s * 0.0245, z + 0.0008), (s * far(z + 0.0008), z + 0.0008), (s * far(z), z)], black, "Eye bar", 0.0038, 0.001)
        for x, z in ((0.0640, 0.874), (0.0300, 0.847)):
            finish("Face bolt", ball(0.0030, face(s * x, z, 0.0006), detail=2), pale, p)

        # Two tall plates for an ear, and ribs at the corner of the jaw.
        shape("Ear", [(-0.012, 0.918), (-0.006, 0.822), (0.062, 0.826), (0.070, 0.880), (0.050, 0.918)], 0.0050, pale, x=s * 0.0825, bevel=0.003)
        shape("Ear groove", [(-0.002, 0.908), (0.003, 0.832), (0.056, 0.835), (0.062, 0.878), (0.046, 0.908)], 0.0010, black, x=s * 0.0878, bevel=0)
        shape("Ear plate", [(0.004, 0.906), (0.009, 0.838), (0.052, 0.840), (0.058, 0.876), (0.043, 0.906)], 0.0045, m["steel"], x=s * 0.0900, bevel=0.003)
        for k in range(3):
            block("Jaw rib", (0.008, 0.034, 0.0060), (s * 0.0840, 0.006, 0.787 + 0.0100 * k), pale, bevel=0.002)
        for k in range(2):
            finish("Brow stud", drum(s * 0.076, s * 0.0800, 0.0042, -0.050 + 0.013 * k, 0.938 - 0.004 * k, 12), dark, p)

    # The mouth: a raised rim, wider below than above, round a dark ribbed grille.
    corners = [(-0.046, 0.8260), (0.046, 0.8260), (0.0590, 0.8110), (0.0570, 0.8075), (-0.0570, 0.8075), (-0.0590, 0.8110)]
    on_face(corners, black, "Mouth", 0.0008)
    ring = []
    for (x0, z0), (x1, z1) in zip(corners, corners[1:] + corners[:1]):
        ring += [face(x0 + (x1 - x0) * k / 6, z0 + (z1 - z0) * k / 6, 0.0010) for k in range(6)]
    rows = []
    for i, q in enumerate(ring):
        d = (ring[(i + 1) % len(ring)] - ring[i - 1]).normalized()
        across = d.cross(Vector((0, -1, 0))).normalized()
        rows.append([q + (across * math.cos(t) + Vector((0, -1, 0)) * math.sin(t)) * 0.0026 for t in around(8)])
    finish("Lip", surface(rows + rows[:1]), pale, p, smooth=80)
    for k in range(17):
        x = (k - 8) * 0.0062
        top = min(0.8235, 0.8235 - max(0, abs(x) - 0.044) * 1.15)
        finish("Mouth rib", tube([face(x, 0.8095, 0.0010), face(x, top, 0.0010)], [0.0012, 0.0012], 6), m["cloth"], p)

    # He looks at the floor.
    turned(since, about((0, 0.01, 0.77), 4, "X"))


def meanie(p, m):
    prof = [(0.0, 0.185), (0.12, 0.125), (0.26, 0.075), (0.40, 0.050)]
    rows = []
    for k in range(21):
        h = 0.40 * k / 20
        # Rags: the hem hangs in points.
        rows.append([at(t, ease(prof, h) * (1 + 0.16 * (1 - h / 0.4) * math.cos(9 * t)), h + (0.045 * (1 - math.cos(9 * t)) * 0.5 if k == 0 else 0)) for t in around(72)])
    finish("Skirt", surface(rows), m["rag"], p, smooth=60, solid=0.006, tint=lambda co: 0.55 + 1.3 * co.z)
    spine = curve([(0, 0.0, 0.30), (0, 0.035, 0.50), (0, 0.030, 0.68), (0, -0.030, 0.82), (0, -0.075, 0.875)], 7)
    finish("Body", tube(spine, [0.050 - 0.026 * i / (len(spine) - 1) for i in range(len(spine))], 14), m["joint"], p, smooth=70)
    for i in range(3, len(spine) - 2, 2):
        d = (spine[i + 1] - spine[i - 1]).normalized()
        finish("Rib", tube([spine[i] - d * 0.006, spine[i] + d * 0.006], [0.064 - 0.030 * i / len(spine)] * 2, 18), m["bone"], p, bevel=0.003)
    for s in (-1, 1):
        arm = curve([(s * 0.045, 0.030, 0.64), (s * 0.135, 0.020, 0.55), (s * 0.120, -0.120, 0.475), (s * 0.075, -0.205, 0.53)], 7)
        finish("Arm", tube(arm, [0.018 - 0.007 * i / (len(arm) - 1) for i in range(len(arm))], 10), m["joint"], p, smooth=70)
        for k in (-1, 0, 1):
            tip = arm[-1] + Vector((k * 0.026 - s * 0.012, -0.055, 0.012 - 0.030 * abs(k)))
            finish("Claw", tube([arm[-1], (arm[-1] + tip) / 2 + Vector((0, 0, 0.012)), tip], [0.009, 0.007, 0.001], 8), m["bone"], p, smooth=70)
    # A wide, flat skull with a beak, on the end of its neck.
    skull = ball(0.085, (0, -0.095, 0.900), (1.45, 1.05, 0.72), 4)
    for v in skull.verts:
        d = v.co - Vector((0, -0.095, 0.900))
        if d.y < 0:
            pull = max(0, 1 - abs(d.x) / 0.045) * (-d.y / 0.09)
            v.co += Vector((0, -0.060, -0.030)) * pull
    finish("Skull", skull, m["bone"], p, smooth=70, tint=lambda co: 0.65 + 2.6 * (co.z - 0.84))
    for s in (-1, 1):
        finish("Socket", ball(0.034, (s * 0.060, -0.158, 0.903), (1, 0.55, 0.85)), m["void"], p)
        finish("Eye", ball(0.020, (s * 0.060, -0.172, 0.903), (1, 0.55, 1)), m["eye_red"], p)


# --- Tree, boulder, tower ---------------------------------------------------------------

def tree(p, m):
    rnd = random.Random(4)
    trunk = [Vector((0, 0, z)) for z in (0, 0.03, 0.12, 0.30, 0.60)]
    finish("Trunk", tube(trunk, [0.062, 0.046, 0.036, 0.030, 0.015], 12), m["bark"], p, smooth=60)
    tiers = 7
    for k in range(tiers):
        u = k / (tiers - 1)
        base, top = 0.17 + 0.61 * u, 0.40 + 0.60 * u
        wide = 0.265 * (1 - u) ** 0.85 + 0.052
        points, turn = 13 - k, rnd.random() * TAU
        rows, n = [], points * 6
        for j in range(8):
            t = j / 7
            row = []
            for a in around(n):
                tip = max(0, 0.5 + 0.5 * math.cos(points * a)) ** 0.8
                r = wide * (1 - t) ** 0.85 * (0.80 + 0.20 * tip) + 0.004
                droop = -0.050 * (1 - t) ** 3 * tip * (1.2 - 0.5 * u)
                row.append(at(a + turn, r, base + (top - base) * t ** 0.9 + droop))
            rows.append(row)
        under = [[at(a + turn, 0.02, base + 0.03) for a in around(n)]]
        lift = 0.75 + 0.45 * u
        def shade(co, base=base, top=top, wide=wide, lift=lift):
            out = min(1, math.hypot(co.x, co.y) / wide)
            return lift * (0.42 + 0.85 * out ** 1.6) if co.z < base + 0.02 or out > 0.1 else lift * 0.5
        finish("Branches", surface(under + rows, cap_top=True), m["leaf"], p, smooth=35, tint=shade)


def boulder(p, m, seed=3):
    rnd = random.Random(seed)
    bm = bmesh.new()
    for ring, z, r in ((9, 0.0, 0.340), (11, 0.09, 0.425), (11, 0.25, 0.455), (10, 0.41, 0.405), (9, 0.50, 0.310)):
        turn = rnd.random() * TAU
        for i in range(ring):
            a = turn + TAU * (i + rnd.uniform(-0.28, 0.28)) / ring
            k = r * rnd.uniform(0.91, 1.05)
            flat = z in (0.0, 0.5)
            bm.verts.new(at(a, k, z if flat else z + rnd.uniform(-0.03, 0.03)))
    hull = bmesh.ops.convex_hull(bm, input=bm.verts)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(9), verts=bm.verts, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 8 and 0.02 < f.calc_center_median().z < 0.48])
    finish("Boulder", bm, m["rock"], p, smooth=22, bevel=0.014, segments=2,
           tint=lambda co: 0.70 + 0.55 * co.z / 0.5 + 0.28 * noise.noise(co * 7))


def octagon(half, z, cut):
    k = 1 - cut
    pts = [(-k, -1), (k, -1), (1, -k), (1, k), (k, 1), (-k, 1), (-1, k), (-1, -k)]
    return [Vector((x * half, y * half, z)) for x, y in pts]


def tower(p, m):
    def slab(name, mat, rows, cut=0.25, **kw):
        finish(name, surface([octagon(h, z, cut) for z, h in rows], cap_top=True, cap_bottom=True), mat, p, smooth=20, **kw)
    slab("Foot", m["stone_dark"], [(0, 0.490), (0.07, 0.490), (0.10, 0.462)], bevel=0.008)
    slab("Shaft", m["stone"], [(0.10, 0.446), (0.84, 0.392)], bevel=0.010, tint=lambda co: 0.72 + 0.4 * co.z)
    slab("Band", m["gold"], [(0.84, 0.402), (0.865, 0.402)], bevel=0.004)
    slab("Cap", m["stone_dark"], [(0.865, 0.402), (0.905, 0.436), (1.0, 0.436)], bevel=0.010)
    # Tall sunken panels on the four faces, each with a gold line.
    for q in range(4):
        turn = Matrix.Rotation(q * TAU / 4, 3, "Z")
        for name, mat, half, z0, z1, out in (("Panel edge", "gold", 0.215, 0.185, 0.765, 0.001), ("Panel", "stone_dark", 0.200, 0.200, 0.750, 0.004)):
            face = lambda z: -(0.446 + (0.392 - 0.446) * (z - 0.10) / 0.74) - out
            bm = bmesh.new()
            pts = [(-half, z0), (half, z0), (half * 0.90, z1), (-half * 0.90, z1)]
            bm.faces.new([bm.verts.new(turn @ Vector((x, face(z), z))) for x, z in pts])
            back = [bm.verts.new(turn @ Vector((x, face(z) + 0.02, z))) for x, z in pts]
            bm.verts.ensure_lookup_table()
            f = list(bm.verts)[:4]
            for i in range(4):
                bm.faces.new((f[i], back[i], back[(i + 1) % 4], f[(i + 1) % 4]))
            finish(name, bm, m[mat], p)
    ring = [[at(t, r, 1.0015) for t in around(64)] for r in (0.270, 0.290)]
    finish("Ring", surface(ring), m["gold"], p)


FIGURES = {"sentinel": sentinel, "sentry": sentry, "robot": robot, "meanie": meanie, "tree": tree, "boulder": boulder, "tower": tower}


def clear():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    for d in (bpy.data.meshes, bpy.data.materials, bpy.data.lights, bpy.data.cameras):
        for x in list(d):
            if not x.users:
                d.remove(x)


def build(names=None):
    m = materials()
    row = {"tree": -3.0, "boulder": -2.0, "robot": -1.0, "sentinel": 0.0, "sentry": 1.0, "meanie": 2.0, "tower": 3.0}
    for name in names or FIGURES:
        old = bpy.data.objects.get(name)
        if old:
            for c in list(old.children):
                bpy.data.objects.remove(c, do_unlink=True)
            bpy.data.objects.remove(old, do_unlink=True)
        e = bpy.data.objects.new(name, None)
        e.empty_display_size = 0.1
        bpy.context.scene.collection.objects.link(e)
        FIGURES[name](e, m)
        e.location = (row[name], 0, 0)
