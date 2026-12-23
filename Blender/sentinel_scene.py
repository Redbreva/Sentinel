"""A real landscape from the game with the figures standing on it, lit as the game lights it.

land(file, mood) builds a scene from a landscape saved as JSON (corner heights, and each
object's type, tile, height and heading in 256ths of a turn). Game x, z, height are Blender
X, Y, Z. eye(x, z, height, yaw, pitch) puts the camera in a robot's eyes.
"""

import bpy, json, math
from mathutils import Vector

# By the number of enemies, after the BBC's two land colours: sky overhead, sky at the horizon,
# sun colour, tile, other tile, slope. Linear colours.
MOODS = [
    dict(name="Dawn green",   top=(0.020, 0.075, 0.30), low=(0.50, 0.46, 0.52), sun=(1.0, 0.80, 0.56), a=(0.78, 0.76, 0.66), b=(0.035, 0.36, 0.085), slope=(0.030, 0.150, 0.075)),
    dict(name="Red desert",   top=(0.050, 0.035, 0.20), low=(0.80, 0.34, 0.20), sun=(1.0, 0.72, 0.46), a=(0.88, 0.55, 0.10), b=(0.52, 0.050, 0.028), slope=(0.26, 0.050, 0.045)),
    dict(name="Blue morning", top=(0.025, 0.16, 0.48),  low=(0.55, 0.68, 0.74), sun=(1.0, 0.90, 0.70), a=(0.90, 0.66, 0.12), b=(0.020, 0.36, 0.48), slope=(0.025, 0.14, 0.24)),
    dict(name="Ember night", top=(0.01, 0.018, 0.08), low=(0.09, 0.27, 0.4), sun=(0.78, 0.9, 1), a=(0.06, 0.52, 0.6), b=(0.5, 0.035, 0.045), slope=(0.12, 0.075, 0.18)),
    dict(name="Winter dusk", top=(0.03, 0.055, 0.19), low=(0.66, 0.46, 0.54), sun=(1, 0.8, 0.72), a=(0.8, 0.83, 0.88), b=(0.52, 0.03, 0.055), slope=(0.15, 0.18, 0.25)),
    dict(name="Violet evening", top=(0.095, 0.035, 0.28), low=(0.78, 0.44, 0.56), sun=(1, 0.76, 0.58), a=(0.95, 0.6, 0.08), b=(0.018, 0.42, 0.5), slope=(0.085, 0.06, 0.24)),
    dict(name="Storm", top=(0.045, 0.07, 0.095), low=(0.4, 0.45, 0.46), sun=(1, 0.95, 0.84), a=(0.07, 0.56, 0.62), b=(0.55, 0.05, 0.04), slope=(0.115, 0.11, 0.105)),
    dict(name="Inferno", top=(0.03, 0.006, 0.03), low=(0.76, 0.15, 0.035), sun=(1, 0.62, 0.36), a=(0.92, 0.6, 0.06), b=(0.46, 0.02, 0.02), slope=(0.15, 0.075, 0.08)),
]


def nodes(tree, kind):
    return tree.nodes.new(kind)


def haze_group():
    """Everything fades into the colour of the horizon with distance."""
    g = bpy.data.node_groups.get("Haze")
    if g:
        return g
    g = bpy.data.node_groups.new("Haze", "ShaderNodeTree")
    g.interface.new_socket("Shader", in_out="INPUT", socket_type="NodeSocketShader")
    g.interface.new_socket("Shader", in_out="OUTPUT", socket_type="NodeSocketShader")
    i, o = nodes(g, "NodeGroupInput"), nodes(g, "NodeGroupOutput")
    cam, mul, ex, sub = nodes(g, "ShaderNodeCameraData"), nodes(g, "ShaderNodeMath"), nodes(g, "ShaderNodeMath"), nodes(g, "ShaderNodeMath")
    mul.operation, ex.operation, sub.operation = "MULTIPLY", "EXPONENT", "SUBTRACT"
    mul.name = "Haze amount"
    mul.inputs[1].default_value = 0
    sub.inputs[0].default_value = 1
    em, mix = nodes(g, "ShaderNodeEmission"), nodes(g, "ShaderNodeMixShader")
    em.name = "Haze colour"
    g.links.new(cam.outputs["View Distance"], mul.inputs[0])
    g.links.new(mul.outputs[0], ex.inputs[0])
    g.links.new(ex.outputs[0], sub.inputs[1])
    g.links.new(sub.outputs[0], mix.inputs[0])
    g.links.new(i.outputs[0], mix.inputs[1])
    g.links.new(em.outputs[0], mix.inputs[2])
    g.links.new(mix.outputs[0], o.inputs[0])
    return g


def set_haze(amount, colour):
    g = haze_group()
    g.nodes["Haze amount"].inputs[1].default_value = -amount
    g.nodes["Haze colour"].inputs[0].default_value = (*colour, 1)


def add_haze(mat):
    t = mat.node_tree
    if any(n.type == "GROUP" for n in t.nodes):
        return
    out = next(n for n in t.nodes if n.type == "OUTPUT_MATERIAL")
    src = out.inputs[0].links[0].from_socket
    g = nodes(t, "ShaderNodeGroup")
    g.node_tree = haze_group()
    t.links.new(src, g.inputs[0])
    t.links.new(g.outputs[0], out.inputs[0])


def land_material():
    """Tiles coloured by the mesh, with a dark joint along every grid line."""
    m = bpy.data.materials.get("Land")
    if m:
        return m
    m = bpy.data.materials.new("Land")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    out, b, at = nodes(t, "ShaderNodeOutputMaterial"), nodes(t, "ShaderNodeBsdfPrincipled"), nodes(t, "ShaderNodeAttribute")
    at.attribute_name = "tile"
    geo, sep = nodes(t, "ShaderNodeNewGeometry"), nodes(t, "ShaderNodeSeparateXYZ")
    t.links.new(geo.outputs["Position"], sep.inputs[0])
    ds = []
    for k in (0, 1):
        ping = nodes(t, "ShaderNodeMath")
        ping.operation = "PINGPONG"
        ping.inputs[1].default_value = 0.5
        t.links.new(sep.outputs[k], ping.inputs[0])
        ds.append(ping)
    low = nodes(t, "ShaderNodeMath")
    low.operation = "MINIMUM"
    t.links.new(ds[0].outputs[0], low.inputs[0])
    t.links.new(ds[1].outputs[0], low.inputs[1])
    ramp = nodes(t, "ShaderNodeMapRange")
    ramp.inputs["From Min"].default_value, ramp.inputs["From Max"].default_value = 0.012, 0.030
    ramp.inputs["To Min"].default_value = 0.22
    t.links.new(low.outputs[0], ramp.inputs[0])
    noise, nr = nodes(t, "ShaderNodeTexNoise"), nodes(t, "ShaderNodeMapRange")
    noise.inputs["Scale"].default_value, noise.inputs["Detail"].default_value = 2.2, 6
    t.links.new(geo.outputs["Position"], noise.inputs["Vector"])
    nr.inputs["From Min"].default_value, nr.inputs["From Max"].default_value = 0.3, 0.7
    nr.inputs["To Min"].default_value, nr.inputs["To Max"].default_value = 0.78, 1.18
    t.links.new(noise.outputs[0], nr.inputs[0])
    mul, scale = nodes(t, "ShaderNodeMath"), nodes(t, "ShaderNodeVectorMath")
    mul.operation, scale.operation = "MULTIPLY", "SCALE"
    t.links.new(ramp.outputs[0], mul.inputs[0])
    t.links.new(nr.outputs[0], mul.inputs[1])
    t.links.new(at.outputs["Color"], scale.inputs[0])
    t.links.new(mul.outputs[0], scale.inputs["Scale"])
    t.links.new(scale.outputs[0], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.55
    t.links.new(b.outputs[0], out.inputs[0])
    return m


def sky(scene, mood, dip=0.0):
    """dip lowers the horizon, for the view from far above."""
    w = bpy.data.worlds.get("Sky") or bpy.data.worlds.new("Sky")
    scene.world = w
    w.use_nodes = True
    t = w.node_tree
    t.nodes.clear()
    out, bg, tc, sep, ramp = (nodes(t, k) for k in ("ShaderNodeOutputWorld", "ShaderNodeBackground", "ShaderNodeTexCoord", "ShaderNodeSeparateXYZ", "ShaderNodeValToRGB"))
    t.links.new(tc.outputs["Generated"], sep.inputs[0])
    lower = nodes(t, "ShaderNodeMath")
    lower.inputs[1].default_value = dip
    t.links.new(sep.outputs[2], lower.inputs[0])
    t.links.new(lower.outputs[0], ramp.inputs[0])
    # Long thin cloud, lit by the horizon, thinning out overhead.
    stretch, cloud, thin, tint = nodes(t, "ShaderNodeMapping"), nodes(t, "ShaderNodeTexNoise"), nodes(t, "ShaderNodeMapRange"), nodes(t, "ShaderNodeMix")
    stretch.inputs["Scale"].default_value = (1.6, 1.6, 11)
    cloud.inputs["Scale"].default_value, cloud.inputs["Detail"].default_value = 2.4, 7
    thin.inputs["From Min"].default_value, thin.inputs["From Max"].default_value = 0.50, 0.78
    thin.inputs["To Max"].default_value = 0.62
    tint.data_type = "RGBA"
    colour = [s for s in tint.inputs if s.type == "RGBA"]
    colour[1].default_value = (*[min(1, 0.55 * l + 0.45 * s) for l, s in zip(mood["low"], mood["sun"])], 1)
    t.links.new(tc.outputs["Generated"], stretch.inputs[0])
    t.links.new(stretch.outputs[0], cloud.inputs["Vector"])
    t.links.new(cloud.outputs[0], thin.inputs[0])
    t.links.new(thin.outputs[0], tint.inputs[0])
    t.links.new(ramp.outputs[0], colour[0])
    t.links.new(next(s for s in tint.outputs if s.type == "RGBA"), bg.inputs[0])
    t.links.new(bg.outputs[0], out.inputs[0])
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = 0.0, (*mood["low"], 1)
    e[1].position, e[1].color = 0.42, (*mood["top"], 1)
    mid = e.new(0.13)
    mid.color = (*[0.45 * l + 0.55 * h for l, h in zip(mood["low"], mood["top"])], 1)


def stand(scene, name, x, y, z, yaw):
    """A copy of a figure, sharing its meshes."""
    e = bpy.data.objects.new("on land: " + name, None)
    e.empty_display_size = 0.1
    scene.collection.objects.link(e)
    for c in bpy.data.objects[name].children:
        k = c.copy()
        k.parent = e
        scene.collection.objects.link(k)
        for s in k.material_slots:
            add_haze(s.material)
    e.location = (x + 0.5, y + 0.5, z)
    e.rotation_euler = (0, 0, math.pi - yaw / 128 * math.pi)
    return e


def land(path, mood=None, overview=False):
    d = json.load(open(path))
    mood = MOODS[(d["palette"] if mood is None else mood) % len(MOODS)]
    old = bpy.data.scenes.get("Landscape")
    if old:
        for o in list(old.objects):
            bpy.data.objects.remove(o, do_unlink=True)
    scene = old or bpy.data.scenes.new("Landscape")
    h = d["corners"]
    verts, faces, cols = [], [], []

    def quad(pts, col):
        k = len(verts)
        verts.extend(pts)
        if len(pts) == 4 and abs(pts[0][2] + pts[2][2] - pts[1][2] - pts[3][2]) > 1e-6:
            # Folded along whichever diagonal keeps the higher ground.
            order = ((0, 1, 2), (0, 2, 3)) if pts[0][2] + pts[2][2] > pts[1][2] + pts[3][2] else ((0, 1, 3), (1, 2, 3))
            faces.extend([tuple(k + i for i in f) for f in order])
            cols.extend([col, col])
        else:
            faces.append(tuple(range(k, k + len(pts))))
            cols.append(col)

    flat = []
    for z in range(31):
        for x in range(31):
            p = [(x, z, h[z][x]), (x + 1, z, h[z][x + 1]), (x + 1, z + 1, h[z + 1][x + 1]), (x, z + 1, h[z + 1][x])]
            level = len({q[2] for q in p}) == 1
            if level:
                flat.append((x, z, p[0][2]))
            c = mood["a" if (x + z) & 1 else "b"] if level else tuple(v * (1.15 if (x + z) & 1 else 0.70) for v in mood["slope"])
            quad(p, c)
    side = tuple(v * 0.55 for v in mood["slope"])
    for i in range(31):
        for a, b in (((i, 0), (i + 1, 0)), ((31, i), (31, i + 1)), ((i + 1, 31), (i, 31)), ((0, i + 1), (0, i))):
            quad([(*a, 0), (*b, 0), (*b, h[b[1]][b[0]]), (*a, h[a[1]][a[0]])], side)
    me = bpy.data.meshes.new("Land")
    me.from_pydata(verts, [], faces)
    at = me.color_attributes.new("tile", "FLOAT_COLOR", "CORNER")
    for f, c in zip(me.polygons, cols):
        for i in f.loop_indices:
            at.data[i].color = (*c, 1)
    ob = bpy.data.objects.new("Land", me)
    me.materials.append(land_material())
    add_haze(me.materials[0])
    scene.collection.objects.link(ob)
    for o in d["objects"]:
        name = {"pedestal": "tower"}.get(o["type"], o["type"])
        if name != "robot":
            stand(scene, name, o["x"], o["z"], o["y"], o["yaw"])
    sky(scene, mood, 0.33 if overview else 0.0)
    set_haze(0.0012 if overview else 0.0065, mood["low"])
    s = bpy.data.lights.new("Sun", "SUN")
    s.energy, s.color, s.angle = 5.0, mood["sun"], math.radians(1.2)
    so = bpy.data.objects.new("Sun", s)
    scene.collection.objects.link(so)
    so.rotation_euler = Vector((0.80, 0.42, -0.50)).to_track_quat("-Z", "Y").to_euler()
    c = bpy.data.cameras.new("Eyes")
    co = bpy.data.objects.new("Eyes", c)
    scene.collection.objects.link(co)
    c.sensor_fit, c.angle = "HORIZONTAL", math.radians(28.125)
    c.clip_start = 0.05
    scene.camera = co
    scene.render.resolution_x, scene.render.resolution_y = 1024, 600
    return d, flat, scene


def eye(scene, x, z, height, yaw, pitch):
    """Yaw in 256ths of a turn from +Y, pitch in degrees above level."""
    a, p = yaw / 128 * math.pi, math.radians(pitch)
    o = scene.camera
    o.location = (x + 0.5, z + 0.5, height + 0.875)
    o.rotation_euler = Vector((math.sin(a) * math.cos(p), math.cos(a) * math.cos(p), math.sin(p))).to_track_quat("-Z", "Y").to_euler()
