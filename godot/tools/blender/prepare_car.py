"""Blender (headless) car preparation: raw Sketchfab .glb -> clean game car .glb for Godot.

Output contract (what scripts/vehicle.gd expects):
  BODY (one mesh, all materials), WHEEL_FL / WHEEL_FR / WHEEL_RL / WHEEL_RR (origin = hub centre),
  front of the car = +Z in Godot (-Y in Blender), left = +X, tyres touching the ground at y=0, real length.
  Materials renamed: PAINT (body colour, recolourable), GLASS, TAIL_LIGHT, HEAD_LIGHT.

Usage (all cars from cars_blender.json):
  blender -b --factory-startup --python tools/blender/prepare_car.py -- <src_dir> <out_dir> [car_id ...]
Per-car options are in tools/blender/cars_blender.json (same ideas as the web version's CARS entries).
"""
import bpy, bmesh, json, math, os, re, sys
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
RX_WHEEL = re.compile(r'wheel|tire|tyre|rim|felge|roue|rueda|rotor|disk|disc|calip', re.I)
RX_NOT_WHEEL = re.compile(r'steer|spare|lenkrad|interior|seat|arch|liner|well|house|fender', re.I)
RX_GLASS = re.compile(r'glass|window|windshield|windscreen|vitre|cristal', re.I)
RX_TAIL = re.compile(r'tail|brake.?glow|rear.?light|stop', re.I)
RX_HEAD = re.compile(r'head.?light|front.?light|headlamp|frontlights', re.I)
RX_TYRE = re.compile(r'tire|tyre|rubber', re.I)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def meshes():
    return [o for o in bpy.context.scene.objects if o.type == 'MESH']


def path_name(o):
    n, p = '', o
    while p:
        n += ' ' + p.name
        p = p.parent
    return n


def world_bbox(objs):
    """Bounds from the real vertex data (Blender's cached bound_box goes stale after mesh.transform)."""
    import numpy as np
    lo, hi = np.full(3, np.inf), np.full(3, -np.inf)
    for o in objs:
        n = len(o.data.vertices)
        if n == 0:
            continue
        co = np.empty(n * 3, dtype=np.float32)
        o.data.vertices.foreach_get('co', co)
        co = co.reshape(-1, 3)
        m = np.array(o.matrix_world)
        co = co @ m[:3, :3].T + m[:3, 3]
        lo = np.minimum(lo, co.min(0)); hi = np.maximum(hi, co.max(0))
    if not np.isfinite(lo).all():
        return Vector((0, 0, 0)), Vector((0, 0, 0))
    return Vector(lo.tolist()), Vector(hi.tolist())


def flatten_hierarchy():
    """Bake every transform into the meshes and remove empties, so everything lives in world space."""
    for o in meshes():
        o.data = o.data.copy()  # break instancing so transform_apply works on shared meshes
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    for o in list(bpy.context.scene.objects):
        if o.type != 'MESH':
            bpy.data.objects.remove(o, do_unlink=True)
    for o in meshes():
        o.data.transform(o.matrix_world)
        o.matrix_world = Matrix.Identity(4)


def gltf_to_blender(v):  # option coordinates are given in glTF/three.js space (x, y up, z forward)
    return Vector((v[0], -v[2], v[1]))


def prepare(src, dst, cid, opt):
    reset()
    bpy.ops.import_scene.gltf(filepath=src)
    # names before flattening (wheel detection uses the full hierarchy path)
    for o in meshes():
        o['path'] = path_name(o)
    # 1. per-car cleanup
    hide = re.compile(opt['hide']) if opt.get('hide') else None
    for o in meshes():
        if hide and hide.search(o['path']):
            bpy.data.objects.remove(o, do_unlink=True)
    tmpl = opt.get('wheelTemplate')
    if tmpl:
        rx = re.compile(tmpl['match'])
        for o in [m for m in meshes() if rx.search(m['path'])]:
            for p in tmpl['pos']:
                c = o.copy(); c.data = o.data.copy(); bpy.context.scene.collection.objects.link(c)
                m = Matrix.Translation(gltf_to_blender(p))
                if p[0] < 0:
                    m = m @ Matrix.Rotation(math.pi, 4, 'Z')
                c.matrix_world = m @ o.matrix_world
                c['path'] = 'wheel_copy'
            bpy.data.objects.remove(o, do_unlink=True)
    flatten_hierarchy()
    # 2. automatic cleanup: flat ground planes, showcase parts far from the car
    objs = meshes()
    lo, hi = world_bbox(objs)
    big = max(hi.x - lo.x, hi.y - lo.y)
    for o in objs:
        l, h = world_bbox([o])
        if (h.z - l.z) < big * 0.01 and max(h.x - l.x, h.y - l.y) > big * 0.5:
            bpy.data.objects.remove(o, do_unlink=True)
    objs = meshes()
    lo, hi = world_bbox(objs)
    axis = 0 if (hi.x - lo.x) > (hi.y - lo.y) else 1
    cs = sorted(((world_bbox([o])[0] + world_bbox([o])[1]) / 2)[axis] for o in objs)
    q = lambda f: cs[int(f * (len(cs) - 1))]
    a, b = q(0.1), q(0.9)
    margin = (b - a) * 0.45 + 1e-6
    for o in objs:
        c = ((world_bbox([o])[0] + world_bbox([o])[1]) / 2)[axis]
        if c < a - margin or c > b + margin:
            bpy.data.objects.remove(o, do_unlink=True)
    objs = meshes()
    # 3. orientation: length along Blender Y, front towards -Y (= +Z in Godot), real size
    lo, hi = world_bbox(objs)
    rot = 0.0
    if (hi.x - lo.x) > (hi.y - lo.y) * 1.15:
        rot += math.pi / 2
    rot += math.radians(opt.get('modelRotY', 0))
    R = Matrix.Rotation(rot, 4, 'Z')
    for o in objs:
        o.data.transform(R)
    lo, hi = world_bbox(objs)
    s = opt['L'] / (hi.y - lo.y)
    centre = (lo + hi) / 2
    T = Matrix.Scale(s, 4) @ Matrix.Translation(Vector((-centre.x, -centre.y, -lo.z)))
    for o in objs:
        o.data.transform(T)
    lo, hi = world_bbox(objs)
    size = hi - lo
    # 4. materials: paint / glass / lights / untextured tyres / per-model colour fixes
    paint_rx = re.compile(opt['paint']) if opt.get('paint') else None
    for mat in {m for o in objs for m in o.data.materials if m}:
        n = mat.name
        bsdf = mat.node_tree.nodes.get('Principled BSDF') if mat.use_nodes else None
        fix = opt.get('matColors', {}).get(n)
        if fix and bsdf:
            bsdf.inputs['Base Color'].default_value = hex_rgba(fix[0])
            bsdf.inputs['Metallic'].default_value = fix[1]
            bsdf.inputs['Roughness'].default_value = fix[2]
        elif paint_rx and paint_rx.search(n):
            mat.name = 'PAINT'
            if bsdf:
                bsdf.inputs['Roughness'].default_value = 0.3
                set_input(bsdf, ['Coat Weight', 'Clearcoat'], 1.0)
                set_input(bsdf, ['Coat Roughness', 'Clearcoat Roughness'], 0.03)
        elif RX_GLASS.search(n):
            mat.name = 'GLASS'
            if bsdf:
                bsdf.inputs['Base Color'].default_value = (0.02, 0.025, 0.03, 1)
                bsdf.inputs['Roughness'].default_value = 0.02
                bsdf.inputs['Alpha'].default_value = 0.55
                if hasattr(mat, 'surface_render_method'):
                    mat.surface_render_method = 'BLENDED'
                elif hasattr(mat, 'blend_method'):
                    mat.blend_method = 'BLEND'
        elif RX_TAIL.search(n):
            mat.name = 'TAIL_LIGHT'
        elif RX_HEAD.search(n):
            mat.name = 'HEAD_LIGHT'
        elif RX_TYRE.search(n) and bsdf and not bsdf.inputs['Base Color'].is_linked:
            col = bsdf.inputs['Base Color'].default_value
            if col[0] + col[1] + col[2] > 0.6:
                bsdf.inputs['Base Color'].default_value = (0.012, 0.012, 0.012, 1)
                bsdf.inputs['Roughness'].default_value = 0.9
    if opt.get('autoColor'):
        auto_color(objs, size, opt)
    # 4b. right-hand-drive models are mirrored into left-hand drive (Lebanon drives on the right)
    if opt.get('mirrorX'):
        for o in objs:
            o.data.transform(Matrix.Scale(-1, 4, (1, 0, 0)))
            o.data.flip_normals()
    # 5. wheels: faces of wheel-named parts that are low and near the outer corners -> 4 corner objects
    zone_top, zone_x, zone_y = size.z * 0.5, size.x * 0.18, size.y * 0.15
    bpy.ops.object.select_all(action='DESELECT')
    corners = {'FL': [], 'FR': [], 'RL': [], 'RR': []}
    body_parts = []
    for o in objs:
        by_name = bool(RX_WHEEL.search(o['path'])) and not RX_NOT_WHEEL.search(o['path'])
        mat_ok = [bool(m and RX_WHEEL.search(m.name)) for m in o.data.materials]
        if not by_name and not any(mat_ok):
            body_parts.append(o)
            continue
        # named wheel parts: every face in the zone; otherwise only faces with a wheel/tyre material
        in_zone = lambda c, mi: c.z < zone_top and abs(c.x) > zone_x and abs(c.y) > zone_y and (by_name or (mi < len(mat_ok) and mat_ok[mi]))
        for key in corners:
            part = split_faces(o, lambda c, mi, key=key: in_zone(c, mi) and corner_of(c) == key)
            if part:
                corners[key].append(part)
        rest = split_faces(o, lambda c, mi: not in_zone(c, mi))
        if rest:
            body_parts.append(rest)
        bpy.data.objects.remove(o, do_unlink=True)
    wheels = {}
    for key, parts in corners.items():
        if not parts:
            continue
        w = join(parts, 'WHEEL_' + key)
        w, extra = refine_wheel(w, opt['wheelR'])
        if extra:
            body_parts.append(extra)
        if w is None:
            continue
        l, h = world_bbox([w])
        if (h.z - l.z) < size.z * 0.15:  # too small to be a road wheel
            body_parts.append(w)
            continue
        wheels[key] = w
    body = join(body_parts, 'BODY')
    # stand on the tyres; models without wheels can be lifted onto the game's built-in wheels
    if len(wheels) >= 2:
        bottom = min(world_bbox([w])[0].z for w in wheels.values())
        for o in [body] + list(wheels.values()):
            o.data.transform(Matrix.Translation(Vector((0, 0, -bottom))))
    if opt.get('lift'):
        body.data.transform(Matrix.Translation(Vector((0, 0, opt['lift']))))
    for w in wheels.values():  # pivot at hub centre
        l, h = world_bbox([w])
        c = (l + h) / 2
        w.data.transform(Matrix.Translation(-c))
        w.location = c
    info = {k: [round(v, 3) for v in (w.location.x, w.location.z, -w.location.y)] for k, w in wheels.items()}
    print('PREPARED', cid, 'size', [round(v, 2) for v in size], 'wheels', info)
    bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', export_yup=True, export_apply=True)
    return info


def hex_rgba(h):
    h = h.lstrip('#')
    srgb = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(((c / 12.92) if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4) for c in srgb) + (1.0,)


def set_input(bsdf, names, v):
    for n in names:
        if n in bsdf.inputs:
            bsdf.inputs[n].default_value = v
            return


def corner_of(c):  # Blender: front = -Y, left = +X
    return ('F' if c.y < 0 else 'R') + ('L' if c.x > 0 else 'R')


def split_faces(o, keep):
    """Copy of object o containing only the faces whose centre passes keep(centre); None if empty."""
    bm = bmesh.new()
    bm.from_mesh(o.data)
    drop = [f for f in bm.faces if not keep(f.calc_center_median(), f.material_index)]
    if len(drop) == len(bm.faces):
        bm.free()
        return None
    bmesh.ops.delete(bm, geom=drop, context='FACES')
    me = bpy.data.meshes.new(o.name + '_part')
    bm.to_mesh(me)
    bm.free()
    for m in o.data.materials:
        me.materials.append(m)
    c = bpy.data.objects.new(o.name + '_part', me)
    bpy.context.scene.collection.objects.link(c)
    c['path'] = o['path']
    return c


def refine_wheel(w, R):
    """Keep only the faces of a real wheel: inside a cylinder of radius ~R around the hub and within the
    outer 32 cm. Arch liners, mud flaps, drive shafts and body bits go back to the body (else the wheel
    pivot ends up off-centre and the wheel wobbles / clips when it spins or steers)."""
    vs = [v.co.copy() for v in w.data.vertices]
    if not vs:
        return None, None
    zmin = min(v.z for v in vs)
    low = [v for v in vs if v.z < zmin + R * 0.08]
    cy = sum(v.y for v in low) / len(low)
    cz = zmin + R
    near = [v for v in vs if math.hypot(v.y - cy, v.z - cz) < R * 1.06]
    if not near:
        return w, None
    outer = max(abs(v.x) for v in near)
    keep = lambda c, mi: math.hypot(c.y - cy, c.z - cz) < R * 1.06 and abs(c.x) > outer - 0.32
    inner = split_faces(w, keep)
    rest = split_faces(w, lambda c, mi: not keep(c, mi))
    name = w.name
    bpy.data.objects.remove(w, do_unlink=True)
    if inner:
        inner.name = name
    return inner, rest


def join(objs, name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name
    o.data.name = name
    return o


def auto_color(objs, size, opt):
    """Untextured single-material models: assign window band / tyre faces to dark materials by position."""
    A = opt['autoColor']
    mats = {}
    for key, col, rough in [('body', A.get('body', '#ffffff'), 0.35), ('glass', A.get('glass', '#0d1117'), 0.05), ('tyre', A.get('tyre', '#141414'), 0.9)]:
        m = bpy.data.materials.new('PAINT' if key == 'body' else ('GLASS' if key == 'glass' else 'TYRE'))
        m.use_nodes = True
        b = m.node_tree.nodes['Principled BSDF']
        b.inputs['Base Color'].default_value = hex_rgba(col)
        b.inputs['Roughness'].default_value = rough
        mats[key] = m
    low, cabin = [[], []], []
    for o in objs:
        for v in o.data.vertices:
            p = v.co
            if p.z < size.z * 0.05 and abs(p.x) > size.x * 0.25:
                low[0 if p.y < 0 else 1].append(p.y)
            if abs(p.y) < size.y * 0.12:
                cabin.append(p.z)
    mean = lambda a: sum(a) / max(1, len(a))
    wf, wr_ = mean(low[0]), mean(low[1])
    r = opt['wheelR']
    cabin.sort()
    roof = cabin[int(len(cabin) * 0.97)] if cabin else size.z
    belt = roof * A.get('belt', 0.62)
    for o in objs:
        o.data.materials.clear()
        for k in ('body', 'glass', 'tyre'):
            o.data.materials.append(mats[k])
        for f in o.data.polygons:
            c = f.center
            wheel = abs(c.x) > size.x * 0.22 and any(math.hypot(c.y - y, c.z - r) < r * 1.12 for y in (wf, wr_))
            f.material_index = 2 if wheel else (1 if belt < c.z < roof * 0.96 and abs(c.y) < size.y * 0.33 else 0)


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:]
    src_dir, out_dir, only = args[0], args[1], args[2:]
    cfg = json.load(open(os.path.join(HERE, 'cars_blender.json')))
    os.makedirs(out_dir, exist_ok=True)
    for cid, opt in cfg.items():
        if cid.startswith('_') or (only and cid not in only):
            continue
        prepare(os.path.join(src_dir, opt['src']), os.path.join(out_dir, cid + '.glb'), cid, opt)
