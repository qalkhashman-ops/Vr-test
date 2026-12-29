"""Builds the D3X rooms in Blender and renders them all the way round, once for each eye.
blender -b -P rooms.py -- <bedroom|storm|cabin> <night|day> <mono|left|right> <width> <samples> <out folder>
Furniture, materials and skies come from polyhaven.com (CC0). x is right, y is ahead, z is up, in metres. The viewer's eyes are at EYE."""
import bpy, sys, os, json, math, random, urllib.request, time
import numpy as np
from mathutils import Vector, Matrix, Euler
ROOM, TIME, SIDE, W, SPP, OUT = (sys.argv[sys.argv.index('--') + 1:] + ['bedroom', 'night', 'mono', '1024', '32', '/tmp/out'])[:6]
W, SPP, DAY = int(W), int(SPP), TIME == 'day'; EYE = {'bedroom': 1.24, 'storm': 1.24, 'cabin': 1.22}[ROOM]
os.makedirs(OUT, exist_ok=True); C = '/tmp/ph'; os.makedirs(C, exist_ok=True); random.seed(4); T0 = time.time()
def say(*a): print('R: %5.0f' % (time.time() - T0), *a, flush=True)
def web(u, to=None):
    for n in range(4):
        try:
            d = urllib.request.urlopen(urllib.request.Request(u, headers={'User-Agent': 'D3X-rooms/1.0 (github.com/qalkhashman-ops/Vr-test)'}), timeout=60).read()
            if to: os.makedirs(os.path.dirname(to), exist_ok=True); open(to, 'wb').write(d)
            return d
        except Exception as e: err = e; time.sleep(2)
    say('miss', u, err)
def files(i): return json.loads(web(f'https://api.polyhaven.com/files/{i}'))

bpy.ops.wm.read_factory_settings(use_empty=True); S = bpy.context.scene; COL = S.collection
def link(o): COL.objects.link(o); return o
def mesh(name, v, f, mat=None, smooth=False):
    m = bpy.data.meshes.new(name); m.from_pydata(v, [], f); m.update(); o = link(bpy.data.objects.new(name, m))
    if mat: m.materials.append(mat)
    if smooth: m.shade_smooth()
    return o
def box(x0, x1, y0, y1, z0, z1, mat, bevel=.004, seg=2):
    c = [(x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2]; h = [(x1 - x0) / 2, (y1 - y0) / 2, (z1 - z0) / 2]
    v = [(sx * h[0], sy * h[1], sz * h[2]) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    o = mesh('box', v, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], mat); o.location = c
    if bevel: b = o.modifiers.new('b', 'BEVEL'); b.width = bevel; b.segments = seg; b.harden_normals = False
    if bevel > .02: o.data.shade_smooth()
    return o
def tube(a, b, r, mat, r2=None, n=24, caps=True):
    a, b = Vector(a), Vector(b); d = b - a; q = d.to_track_quat('Z', 'Y'); v = []; r2 = r if r2 is None else r2; L = d.length
    for k, (z, rr) in enumerate(((0, r), (L, r2))):
        for i in range(n): t = 2 * math.pi * i / n; v.append((rr * math.cos(t), rr * math.sin(t), z))
    f = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)] + ([tuple(range(n))[::-1], tuple(range(n, 2 * n))] if caps else [])
    o = mesh('tube', v, f, mat); uv = o.data.uv_layers.new(); 
    for p in o.data.polygons:
        for li in p.loop_indices:
            vi = o.data.loops[li].vertex_index; t = vi % n / n
            if p.index == n - 1 and t == 0 and p.index < n: t = 1.0
            uv.data[li].uv = (t * 2 * math.pi * r, L if vi >= n else 0) if p.index < n else (v[vi][0], v[vi][1])
    for p in o.data.polygons[:n]: p.use_smooth = True
    o.location = a; o.rotation_mode = 'QUATERNION'; o.rotation_quaternion = q; return o
def ball(p, r, mat, s=(1, 1, 1), n=24):
    v = []; f = []; m = n // 2
    for j in range(m + 1):
        for i in range(n): a = math.pi * j / m; b = 2 * math.pi * i / n; v.append((r * s[0] * math.sin(a) * math.cos(b), r * s[1] * math.sin(a) * math.sin(b), r * s[2] * math.cos(a)))
    for j in range(m):
        for i in range(n): f.append((j * n + i, (j + 1) * n + i, (j + 1) * n + (i + 1) % n, j * n + (i + 1) % n))
    o = mesh('ball', v, f, mat, True); o.location = p; return o

# ---------- materials ----------
MAT = {}
def tint(nt, sock, col, sat=1, val=1):
    h = nt.nodes.new('ShaderNodeHueSaturation'); h.inputs['Saturation'].default_value = sat; h.inputs['Value'].default_value = val; nt.links.new(sock, h.inputs['Color'])
    m = nt.nodes.new('ShaderNodeMix'); m.data_type = 'RGBA'; m.blend_type = 'MULTIPLY'; m.inputs['Factor'].default_value = 1; nt.links.new(h.outputs[0], m.inputs[6]); m.inputs[7].default_value = (*col, 1); return m.outputs[2]
def plain(name, col, rough=.6, metal=0, sheen=0, trans=0, coat=0):
    if name in MAT: return MAT[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (*col, 1); b.inputs['Roughness'].default_value = rough; b.inputs['Metallic'].default_value = metal; b.inputs['Sheen Weight'].default_value = sheen; b.inputs['Transmission Weight'].default_value = trans; b.inputs['Coat Weight'].default_value = coat; MAT[name] = m; return m
def glow(name, col, power):
    if name in MAT: return MAT[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); e = nt.nodes.new('ShaderNodeEmission'); e.inputs[0].default_value = (*col, 1); e.inputs[1].default_value = power; o = nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(e.outputs[0], o.inputs[0]); MAT[name] = m; return m
def tex(i, size=1.5, col=(1, 1, 1), rough=None, bump=.4, uv=False, turn=0, sat=1, val=1, sheen=0, res='2k', name=None, depth=.01, shine=None):
    """A photographed material. size: metres one picture covers."""
    key = name or f'{i}{size}{col}{turn}{sat}{val}{uv}'
    if key in MAT: return MAT[key]
    f = files(i); got = {}
    for k, names in {'c': ('Diffuse', 'diff_png', 'col_01', 'col_1', 'col_02', 'coll1', 'Color'), 'r': ('Rough', 'rough'), 'h': ('Displacement', 'disp', 'Bump')}.items():
        for n in names:
            if n in f:
                q = f[n].get(res) or f[n].get('1k'); q = q.get('jpg') or q.get('png'); p = f'{C}/{i}_{k}.{q["url"].split(".")[-1]}'
                if not os.path.exists(p): web(q['url'], p)
                got[k] = p; break
    m = bpy.data.materials.new(key); m.use_nodes = True; nt = m.node_tree; b = nt.nodes['Principled BSDF']; tc = nt.nodes.new('ShaderNodeTexCoord'); mp = nt.nodes.new('ShaderNodeMapping'); mp.inputs['Scale'].default_value = (1 / size,) * 3; mp.inputs['Rotation'].default_value = (0, 0, turn) if uv or turn else (0, 0, 0)
    if uv: nt.links.new(tc.outputs['UV'], mp.inputs[0])
    else: g = nt.nodes.new('ShaderNodeNewGeometry'); nt.links.new(g.outputs['Position'], mp.inputs[0])
    def img(p, data):
        t = nt.nodes.new('ShaderNodeTexImage'); t.image = bpy.data.images.load(p, check_existing=True); t.image.colorspace_settings.name = 'Non-Color' if data else 'sRGB'; nt.links.new(mp.outputs[0], t.inputs[0])
        if not uv: t.projection = 'BOX'; t.projection_blend = .15
        return t.outputs[0]
    if 'c' in got: nt.links.new(tint(nt, img(got['c'], False), col, sat, val), b.inputs['Base Color'])
    if rough is not None: b.inputs['Roughness'].default_value = rough
    elif 'r' in got:
        r = img(got['r'], True)
        if shine is not None: k = nt.nodes.new('ShaderNodeMath'); k.operation = 'MULTIPLY'; k.inputs[1].default_value = shine; nt.links.new(r, k.inputs[0]); r = k.outputs[0]
        nt.links.new(r, b.inputs['Roughness'])
    if 'h' in got and bump: n = nt.nodes.new('ShaderNodeBump'); n.inputs['Strength'].default_value = bump; n.inputs['Distance'].default_value = depth; nt.links.new(img(got['h'], True), n.inputs['Height']); nt.links.new(n.outputs[0], b.inputs['Normal'])
    b.inputs['Sheen Weight'].default_value = sheen; MAT[key] = m; return m

# ---------- furniture ----------
LIB = {}
def model(i, at, turn=0, size=None, height=None, pick=None, tilt=(0, 0), sit=True, grade=None, shadow=True):
    """Puts a model with the middle of its underside at `at`. turn in degrees. size/height: scale so its width / height is this."""
    if i not in LIB:
        f = files(i)['gltf']; q = (f.get('2k') if i in BIG else None) or f['1k']; q = q['gltf']; d = f'{C}/{i}'; p = f'{d}/{q["url"].split("/")[-1]}'
        if not os.path.exists(p):
            web(q['url'], p)
            for k, v in q['include'].items(): web(v['url'], f'{d}/{k}')
        old = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=p); new = [o for o in bpy.data.objects if o not in old]
        bpy.context.view_layer.update(); LIB[i] = [(o.data, o.matrix_world.copy(), o.name) for o in new if o.type == 'MESH']
        for o in new: bpy.data.objects.remove(o)
        say(i, [n for _, _, n in LIB[i]][:8])
    parts = LIB[i] if pick is None else [LIB[i][k] for k in (pick if isinstance(pick, (list, tuple)) else [pick])]
    pts = np.array([m @ Vector(c) for d, m, _ in parts for c in _corners(d)]); lo, hi = pts.min(0), pts.max(0)
    s = size / (hi - lo)[0] if size else height / (hi - lo)[2] if height else 1; mid = Vector(((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2] if sit else (lo[2] + hi[2]) / 2))
    M = Matrix.Translation(at) @ Euler((math.radians(tilt[0]), math.radians(tilt[1]), math.radians(turn))).to_matrix().to_4x4() @ Matrix.Scale(s, 4) @ Matrix.Translation(-mid); out = []
    for d, m, n in parts:
        o = link(bpy.data.objects.new(n, d)); o.matrix_world = M @ m; out.append(o)
    say('  put', i, 'size %.2f %.2f %.2f' % tuple((hi - lo) * s)); return out
def _corners(d):
    v = np.empty(len(d.vertices) * 3); d.vertices.foreach_get('co', v); v = v.reshape(-1, 3); lo, hi = v.min(0), v.max(0); return [(a, b, c) for a in (lo[0], hi[0]) for b in (lo[1], hi[1]) for c in (lo[2], hi[2])]
BIG = {'fancy_picture_frame_01', 'fancy_picture_frame_02', 'hanging_picture_frame_02', 'sofa_03', 'ArmChair_01'}

# ---------- lights: grouped, so the app can dim lamps, flicker fire and flash lightning ----------
GROUPS = ['sky', 'lamp', 'fire', 'flash']
def lamp(p, watts, col=(1, .62, .32), r=.05, group='lamp'):
    l = bpy.data.lights.new('l', 'POINT'); l.energy = watts; l.color = col; l.shadow_soft_size = r; o = link(bpy.data.objects.new('l', l)); o.location = p; o.lightgroup = group; o.visible_camera = False; return o
def area(p, look, w, h, watts, col, group):
    l = bpy.data.lights.new('a', 'AREA'); l.shape = 'RECTANGLE'; l.size = w; l.size_y = h; l.energy = watts; l.color = col; o = link(bpy.data.objects.new('a', l)); o.location = p; o.rotation_euler = (Vector(look) - Vector(p)).to_track_quat('-Z', 'Y').to_euler(); o.lightgroup = group; o.visible_camera = False; return o
def measured(im, level):
    """The strength that makes the band around the horizon come out at this brightness."""
    w, h = im.size; q = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(q); q = q.reshape(h, w, 4)[int(h * .47):int(h * .70), :, :3].mean(2); m = float(np.median(q)); say('sky median', round(m, 5)); return level / max(m, 1e-6)
def sky(i, power, turn=0, col=(1, 1, 1), sat=1, level=None):
    q = files(i)['hdri']; q = (q.get('4k') or q['2k'])['hdr']; p = f'{C}/{i}.hdr'
    if not os.path.exists(p): web(q['url'], p)
    w = bpy.data.worlds.new('w'); S.world = w; w.use_nodes = True; nt = w.node_tree; bg = nt.nodes['Background']; t = nt.nodes.new('ShaderNodeTexEnvironment'); t.image = bpy.data.images.load(p); power = power if level is None else measured(t.image, level); mp = nt.nodes.new('ShaderNodeMapping'); mp.inputs['Rotation'].default_value = (0, 0, math.radians(turn)); tc = nt.nodes.new('ShaderNodeTexCoord'); nt.links.new(tc.outputs['Generated'], mp.inputs[0]); nt.links.new(mp.outputs[0], t.inputs[0]); nt.links.new(tint(nt, t.outputs[0], col, sat), bg.inputs[0]); bg.inputs[1].default_value = power; w.lightgroup = 'sky'
WARM = (1, .64, .35)
def table_lamp(at, watts=9, h=.46, shade=(.16, .11, .19)):
    x, y, z = at; b = plain('lampfoot', (.30, .16, .09), .35, coat=.3); ball((x, y, z + .10), .085, b, (1, 1, 1.15)); tube((x, y, z), (x, y, z + .02), .07, b); tube((x, y, z + .18), (x, y, z + h - shade[2]), .01, plain('brass', (.7, .45, .18), .3, 1))
    m = bpy.data.materials.get('shade')
    if not m:
        m = bpy.data.materials.new('shade'); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); d = nt.nodes.new('ShaderNodeBsdfDiffuse'); d.inputs[0].default_value = (.86, .74, .58, 1); t = nt.nodes.new('ShaderNodeBsdfTranslucent'); t.inputs[0].default_value = (.95, .80, .60, 1); x_ = nt.nodes.new('ShaderNodeMixShader'); x_.inputs[0].default_value = .55; o = nt.nodes.new('ShaderNodeOutputMaterial'); nt.links.new(d.outputs[0], x_.inputs[1]); nt.links.new(t.outputs[0], x_.inputs[2]); nt.links.new(x_.outputs[0], o.inputs[0])
    tube((x, y, z + h - shade[2]), (x, y, z + h), shade[0], m, shade[1], 40, False); lamp((x, y, z + h - shade[2] * .55), watts, WARM, .035)
def fairy(points, n, watts=.35, sag=.10):
    """A string of small warm bulbs hanging between points."""
    P = [Vector(p) for p in points]; path = []
    for a, b in zip(P, P[1:]):
        for k in range(24): t = k / 24; q = a.lerp(b, t); q.z -= sag * 4 * t * (1 - t); path.append(q)
    path.append(P[-1]); w = plain('wire', (.02, .02, .02), .6)
    for a, b in zip(path, path[1:]): tube(a, b, .0022, w, n=6, caps=False)
    g = glow('bulb', (1, .60, .26), 34)
    for k in range(n):
        t = (k + .5) / n * (len(path) - 1); q = path[int(t)].lerp(path[min(int(t) + 1, len(path) - 1)], t % 1); o = ball(q - Vector((0, 0, .022)), .011, g, (1, 1, 1.5), 12); o.lightgroup = 'lamp'
    for k in range(max(2, n // 6)): t = (k + .5) / max(2, n // 6) * (len(path) - 1); lamp(path[int(t)] - Vector((0, 0, .06)), watts * 6, WARM, .06)

# ---------- cloth ----------
def solid(o, thick=.012, rub=8): c = o.modifiers.new('c', 'COLLISION'); o.collision.thickness_outer = thick; o.collision.cloth_friction = rub
def grid(w, h, nx, ny, at, mat, name='cloth'):
    v = [(w * (i / nx - .5), h * (j / ny - .5), 0) for j in range(ny + 1) for i in range(nx + 1)]; f = [(j * (nx + 1) + i, j * (nx + 1) + i + 1, (j + 1) * (nx + 1) + i + 1, (j + 1) * (nx + 1) + i) for j in range(ny) for i in range(nx)]
    o = mesh(name, v, f, mat, True); u = o.data.uv_layers.new()
    for l in o.data.loops: u.data[l.index].uv = (v[l.vertex_index][0], v[l.vertex_index][1])
    o.location = at; return o
def settle(o, frames, bend=.6, mass=.35, tens=18, gap=.012, pressure=None, gravity=1, shrink=0):
    m = o.modifiers.new('cloth', 'CLOTH'); s = m.settings; s.quality = 7; s.mass = mass; s.tension_stiffness = s.compression_stiffness = tens; s.shear_stiffness = tens / 2; s.bending_stiffness = bend; s.bending_damping = 1; s.air_damping = 1.5; s.effector_weights.gravity = gravity; s.shrink_min = shrink
    m.collision_settings.distance_min = gap; m.collision_settings.collision_quality = 3
    if pressure: s.use_pressure = True; s.uniform_pressure_force = pressure
    m.point_cache.frame_end = frames + 2; S.frame_end = frames + 2
    for f in range(1, frames + 1): S.frame_set(f)
    dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); o.modifiers.clear(); o.data = me; S.frame_set(1); me.shade_smooth(); return o
def soft(o, thick=.03, wrinkle=.010, size=.16, sub=1):
    if wrinkle: t = bpy.data.textures.new('n', 'CLOUDS'); t.noise_scale = size; t.noise_depth = 2; d = o.modifiers.new('d', 'DISPLACE'); d.texture = t; d.strength = wrinkle; d.mid_level = .5; d.texture_coords = 'GLOBAL'
    if thick: s = o.modifiers.new('s', 'SOLIDIFY'); s.thickness = thick; s.offset = 1; s.use_rim = True
    if sub: u = o.modifiers.new('u', 'SUBSURF'); u.levels = u.render_levels = sub
    return o
def pillow(at, w=.66, h=.44, mat=None, rot=(0, 0, 0), fat=1.0):
    n = 26; v = []; f = []
    for s in (-1, 1):
        for j in range(n + 1):
            for i in range(n + 1):
                a, b = 2 * i / n - 1, 2 * j / n - 1; e = max(0, 1 - abs(a) ** 3.2) ** .5 * max(0, 1 - abs(b) ** 3.2) ** .5; pinch = 1 - .06 * abs(a * b) ** 5
                r = .012 * math.sin(7 * a + 3 * b) * e + .010 * math.sin(11 * b - 5 * a) * e; v.append((a * w / 2 * pinch, b * h / 2 * pinch, s * (.095 * fat * e + (r if s > 0 else 0))))
    N = n + 1
    for s in (0, 1):
        for j in range(n):
            for i in range(n): q = [s * N * N + j * N + i, s * N * N + j * N + i + 1, s * N * N + (j + 1) * N + i + 1, s * N * N + (j + 1) * N + i]; f.append(tuple(q if s else q[::-1]))
    o = mesh('pillow', v, f, mat, True); u = o.data.uv_layers.new()
    for l in o.data.loops: c = v[l.vertex_index]; u.data[l.index].uv = (c[0], c[1])
    o.location = at; o.rotation_euler = [math.radians(a) for a in rot]; return soft(o, 0, .012, .09)
def curtain(x, y0, y1, z0, z1, mat, waves=7, deep=.05, open_=1):
    n = 160; k = 14; v = []; f = []; ph = random.random() * 6
    for j in range(k + 1):
        for i in range(n + 1):
            t = i / n; q = j / k; a = deep * (.55 + .45 * q) * (1 + .25 * math.sin(3 * t * 6 + ph)); v.append((x + a * math.sin(2 * math.pi * waves * t + ph + .35 * math.sin(5 * t + 2 * q)), y0 + (y1 - y0) * (t + .010 * math.sin(4 * math.pi * waves * t)), z1 + (z0 - z1) * q))
    for j in range(k):
        for i in range(n): f.append((j * (n + 1) + i, j * (n + 1) + i + 1, (j + 1) * (n + 1) + i + 1, (j + 1) * (n + 1) + i))
    return mesh('curtain', v, f, mat, True)

# ---------- the bed you lie in ----------
def bed(frame, linen, throw, cushion, legs=True):
    box(-.98, .98, -.52, 1.72, .10, .34, frame, .02, 3); [box(x - .04, x + .04, y - .04, y + .04, 0, .11, plain('leg', (.10, .06, .03), .5), .005) for x in (-.86, .86) for y in (-.4, 1.6)]
    white = tex('rough_linen', .5, (1, .97, .92), bump=.25, val=1.5, sat=.35, sheen=.3, name='sheet'); m = box(-.92, .92, -.46, 1.66, .30, .62, white, .07, 6)
    head = box(-1.06, 1.06, -.68, -.54, .10, 1.32, tex('velour_velvet', .6, (.52, .42, .36), bump=.2, sheen=.6, name='head'), .05, 5)
    solids = [m]; low = box(-.985, .985, -.52, 1.725, .02, .34, frame, .02); solids.append(low)
    if legs:                                                                    # your legs under the duvet
        for s in (-1, 1): solids += [tube((s * .13, -.05, .69), (s * .17, .62, .70), .088, white, .070), tube((s * .17, .62, .70), (s * .19, 1.20, .68), .070, white, .050), ball((s * .20, 1.26, .72), .062, white, (.9, 1.0, 1.75)), ball((s * .17, .62, .705), .074, white)]
    fl = box(-3, 3, -2, 4, -.2, 0, white, 0); solids.append(fl)
    for o in solids: solid(o)
    d = grid(2.70, 2.24, 170, 140, (0, .93, 1.0), linen, 'duvet'); settle(d, 70, bend=.35, mass=.30, tens=16, gap=.014, shrink=-.055); soft(d, .034, .012, .11)
    solid(d, .03)
    k = grid(2.35, .72, 130, 40, (0, 1.24, 1.16), throw, 'throw'); k.rotation_euler.z = math.radians(-4); settle(k, 55, bend=.25, mass=.4, tens=15, gap=.010, shrink=-.03); soft(k, .012, .005, .04)
    for o in solids[1:]: bpy.data.objects.remove(o)
    d.modifiers.remove(d.modifiers['c'])
    p1 = tex('rough_linen', .5, (1, .96, .9), bump=.25, val=1.5, sat=.3, uv=True, name='pillowcase')
    pillow((-.52, -.30, .74), .72, .50, p1, (30, 3, 4), 1.15); pillow((.52, -.30, .74), .72, .50, p1, (30, -3, -4), 1.15); pillow((-.64, .02, .72), .42, .42, cushion, (22, 6, 24), 1.0); pillow((.66, .03, .72), .42, .42, tex('wool_boucle', .3, (.80, .72, .60), bump=.6, uv=True, name='boucle'), (22, -6, -22), 1.0); say('bed done')

def books(x0, x1, y, z, turn=0, h=.2, deep=.15):
    x = x0; cols = [(.35, .09, .07), (.08, .16, .20), (.48, .36, .20), (.12, .20, .12), (.60, .54, .44), (.22, .12, .10), (.10, .10, .13), (.55, .24, .10)]
    while x < x1 - .02:
        w = random.uniform(.018, .042); hh = h * random.uniform(.72, 1.0); c = random.choice(cols); M = box(-w / 2, w / 2, -deep / 2, deep / 2 * random.uniform(.7, 1), 0, hh, plain('book%.2f' % c[0], c, .55), .003, 1); lean = random.uniform(-.02, .02)
        M.matrix_world = Matrix.Translation((0, 0, 0)) @ M.matrix_world; R = Matrix.Rotation(math.radians(turn), 4, 'Z'); M.matrix_world = Matrix.Translation(PIV) @ R @ Matrix.Translation((x + w / 2, y, z)) @ Matrix.Rotation(lean, 4, 'Y') @ M.matrix_world; x += w + .001
PIV = Vector((0, 0, 0))

# ==================== rooms ====================
def bedroom():
    X0, X1, Y0, Y1, H = -2.45, 2.75, -.72, 4.0, 2.72
    wall = tex('beige_wall_001', 2.2, (.92, .80, .68), bump=.25, val=1.0, name='wall'); wood = tex('oak_veneer_01', 1.2, (.72, .50, .34), bump=.1, name='oak'); white = plain('paint', (.80, .76, .70), .45)
    box(X0 - .1, X1 + .1, Y0 - .1, Y1 + .1, -.1, 0, tex('herringbone_parquet', 1.8, (.85, .66, .50), bump=.3, shine=.75), 0); box(X0 - .1, X1 + .1, Y0 - .1, Y1 + .1, H, H + .1, plain('ceiling', (.82, .77, .70), .9), 0)
    box(X0 - .1, X1 + .1, Y0 - .1, Y0, 0, H, wall, 0); box(X1, X1 + .1, Y0, Y1, 0, H, wall, 0)
    # front wall: slim wooden slats behind the sideboard
    box(X0 - .1, X1 + .1, Y1, Y1 + .1, 0, H, tex('beige_wall_001', 2.2, (.50, .40, .33), bump=.25, name='walldark'), 0)
    n = 66
    for i in range(n): x = X0 + .02 + (X1 - X0 - .04) * i / (n - 1); box(x - .017, x + .017, Y1 - .035, Y1, .08, H - .05, wood, .004, 1)
    # left wall with a wide window
    WY0, WY1, WZ0, WZ1 = .55, 3.05, .62, 2.28
    box(X0 - .1, X0, Y0, WY0, 0, H, wall, 0); box(X0 - .1, X0, WY1, Y1, 0, H, wall, 0); box(X0 - .1, X0, WY0, WY1, 0, WZ0, wall, 0); box(X0 - .1, X0, WY0, WY1, WZ1, H, wall, 0)
    for y in (WY0 + .03, WY0 + (WY1 - WY0) / 3, WY0 + 2 * (WY1 - WY0) / 3, WY1 - .03): box(X0 - .075, X0 - .025, y - .03, y + .03, WZ0, WZ1, white, .006)
    for z in (WZ0 + .03, WZ1 - .03): box(X0 - .075, X0 - .025, WY0, WY1, z - .03, z + .03, white, .006)
    box(X0 - .02, X0 + .20, WY0 - .06, WY1 + .06, WZ0 - .05, WZ0, wood, .008); tube((X0 + .12, WY0 - .5, WZ1 + .16), (X0 + .12, WY1 + .5, WZ1 + .16), .013, plain('brass', (.7, .45, .18), .3, 1))
    cu = tex('rough_linen', .5, (.78, .58, .44), bump=.2, val=1.1, sat=.7, name='curtain'); curtain(X0 + .12, WY0 - .45, WY0 + .22, .02, WZ1 + .15, cu, 6); curtain(X0 + .12, WY1 - .18, WY1 + .48, .02, WZ1 + .15, cu, 6)
    for x0, x1, y0, y1 in ((X0, X1, Y1 - .055, Y1 - .035), (X1 - .02, X1, Y0, Y1), (X0, X0 + .02, Y0, Y1)): box(x0, x1, y0, y1, 0, .09, white, .004)
    bed(tex('oak_veneer_01', 1.2, (.55, .36, .23), bump=.1, name='bedwood'), tex('waffle_pique_cotton', .30, (1, .94, .85), bump=.7, val=1.5, sat=.3, sheen=.2, uv=True, name='duvet'), tex('knitted_fleece', .35, (1, .44, .24), bump=1, val=5, sat=.4, sheen=.3, uv=True, name='throw'), tex('ribbed_corduroy', .3, (.30, .42, .34), bump=.6, uv=True, name='cord'))
    r = grid(2.9, 1.9, 60, 40, (.15, 2.55, .012), tex('fabric_pattern_07', .9, (.95, .85, .75), bump=.5, uv=True, val=1.1, sheen=.3, name='rug')); soft(r, .014, .006, .3, 0)
    for s in (-1, 1): model('painted_wooden_nightstand' if 0 else 'side_table_01', (s * 1.36, -.30, 0), 90 * s, height=.56)
    table_lamp((-1.36, -.30, .56), 11); table_lamp((1.36, -.30, .56), 11); model('alarm_clock_01', (-1.24, -.08, .56), 200, height=.11); model('tea_set_01', (1.30, -.02, .56), 30, size=.30)
    # ahead: sideboard with plants, candles and pictures
    model('modern_wooden_cabinet', (.15, Y1 - .28, 0), 0, size=1.9); top = SIZE('modern_wooden_cabinet', 1.9)
    model('potted_plant_02', (-.58, Y1 - .30, top), 40, height=.42); model('brass_candleholders', (.92, Y1 - .28, top), 0, height=.40, pick=[0]); model('ceramic_vase_02', (.62, Y1 - .26, top), 0, height=.22)
    model('fancy_picture_frame_02', (.15, Y1 - .07, 1.42), 0, height=.62); model('standing_picture_frame_02', (-.10, Y1 - .20, top), -12, height=.24)
    lamp((.92, Y1 - .28, top + .43), 1.6, WARM, .012)
    # right: shelves, reading chair
    shelf = model('wooden_display_shelves_01', (X1 - .25, 1.55, 0), 180, height=1.95); global PIV
    PIV = Vector((X1 - .26, 1.55, 0))
    for z, a, b in ((1.375, -.62, -.26), (1.375, .24, .44), (.93, -.18, .16), (.93, .26, .60), (.49, -.60, -.30)): books(a, b, 0, z, -90, .25, .2)
    model('potted_plant_04', (X1 - .22, 1.20, 1.95), 0, height=.26); model('potted_plant_01', (X1 - .24, 1.98, 1.95), 0, height=.36); model('ceramic_vase_04', (X1 - .24, 1.55, 1.38), 0, height=.24); model('mantel_clock_01', (X1 - .24, 1.10, .935), -90, height=.17)
    model('mid_century_lounge_chair', (1.85, 3.00, 0), 142, height=.86); model('potted_plant_01', (X1 - .35, Y1 - .42, 0), 20, height=1.15); model('potted_plant_02', (X0 + .42, Y1 - .45, 0), 80, height=.75)
    table_lamp((X0 + .95, Y1 - .32, .55), 7, .50) if 0 else None
    model('fancy_picture_frame_01', (X1 - .03, 2.95, 1.45), -90, size=.72); model('Ukulele_01', (1.32, Y1 - .16, 0), 8, height=.62, tilt=(-9, 0))
    fairy([(X0 + .05, Y1 - .06, 2.50), (-.75, Y1 - .06, 2.52), (.95, Y1 - .06, 2.52), (X1 - .05, Y1 - .06, 2.50), (X1 - .05, 2.3, 2.52), (X1 - .05, .7, 2.50)], 64, .30, .14)
    model('modern_ceiling_lamp_01', (.15, 2.35, H - .95), 0, height=.95); lamp((.15, 2.35, H - 1.05), 10, (1, .66, .38), .12)
    if DAY: sky('snowy_park_01', .82, -90); area((X0 - .3, 1.8, 1.6), (1, 1.6, .6), 2.4, 1.6, 200, (1, .93, .82), 'sky')
    else: sky('qwantani_night', 1.6, 300, (.66, .78, 1.0), level=.018); area((X0 - .5, 1.8, 2.0), (.6, 1.2, .5), 2.6, 1.8, 6, (.45, .62, 1), 'sky')
def SIZE(i, width):
    pts = np.array([m @ Vector(c) for d, m, _ in LIB[i] for c in _corners(d)]); lo, hi = pts.min(0), pts.max(0); return (hi - lo)[2] * width / (hi - lo)[0]

def storm():
    deck = tex('wood_floor_deck', 1.6, (.62, .48, .38), bump=.6, shine=.55, name='deck'); n = 24
    for i in range(n): x = -2.3 + 4.6 * i / (n - 1); y = random.uniform(-.05, .05); box(x - .096, x + .096, -1.6 + y, 3.2 + y, -.045, 0 - random.uniform(0, .004), deck, .006)
    for y in (-1.3, .8, 2.9): box(-2.3, 2.3, y - .06, y + .06, -.20, -.045, deck, .008)
    for x in (-2.2, 2.2):
        for y in (-1.4, 3.0): tube((x, y, -2.2), (x, y, -.1), .10, deck)
    bed(tex('dark_wooden_planks', 1.4, (.8, .62, .48), bump=.3, name='bedwood'), tex('waffle_pique_cotton', .30, (.93, .93, .98), bump=.7, val=1.45, sat=.2, sheen=.2, uv=True, name='duvet'), tex('knitted_fleece', .35, (1, .40, .20), bump=1, val=4.4, sat=.4, sheen=.3, uv=True, name='throw'), tex('ribbed_corduroy', .3, (.72, .46, .18), bump=.6, uv=True, name='cord'))
    r = grid(3.0, 1.5, 60, 30, (0, 2.28, .012), tex('quatrefoil_jacquard_fabric', .8, (.75, .42, .30), bump=.5, uv=True, name='rug')); soft(r, .014, .008, .3, 0)
    for s in (-1, 1): model('side_table_01', (s * 1.36, -.28, 0), 90 * s, height=.56)
    table_lamp((-1.36, -.28, .56), 26); model('vintage_oil_lamp', (1.40, -.30, .56), 0, height=.42); lamp((1.40, -.30, .80), 16, WARM, .03); model('book_encyclopedia_set_01', (1.24, -.05, .56), 20, size=.20) if 0 else None; model('tea_set_01', (1.26, -.02, .56), 30, size=.28)
    for x, y, h in ((-1.95, 2.75, .36), (1.95, 2.75, .36), (-1.98, .9, .30)): model('Lantern_01', (x, y, 0), random.uniform(0, 360), height=h); lamp((x, y, h * .42), 18, WARM, .02)
    model('wooden_lantern_01', (1.98, 1.15, 0), 20, height=.38); lamp((1.98, 1.15, .16), 12, WARM, .02)
    sky('kloofendal_overcast_puresky', .055, 0, (.42, .58, 1.0), .5)
    area((-6, 9, 8), (0, 1, .4), 7, 7, 5200, (.62, .74, 1), 'flash'); area((7, 3, 9), (0, 1, .4), 8, 8, 2300, (.62, .74, 1), 'flash')

def cabin():
    X, Y0, Y1, H, R = 3.3, -2.3, 4.75, 2.35, 4.15
    logm = [tex('oak_veneer_01', 1.1, c, rough=.62, bump=.5, uv=True, turn=math.pi / 2, val=1.1, name=f'log{i}') for i, c in enumerate(((.90, .62, .40), (.78, .52, .33), (1, .72, .48)))]; dark = tex('dark_wooden_planks', 1.6, (.95, .66, .45), bump=.5, name='beam'); plank = tex('brown_planks_03', 1.8, (.85, .60, .42), bump=.5, name='roof'); stone = tex('castle_brick_07', 1.5, (.95, .86, .76), bump=1.0, depth=.05, name='stone'); frame = tex('oak_veneer_01', 1.2, (.42, .26, .15), bump=.2, name='winwood'); r = .118
    box(-X - .2, X + .2, Y0 - .2, Y1 + .2, -.1, 0, tex('wood_floor_worn' if 0 else 'plank_flooring_02', 2.0, (.80, .58, .42), bump=.5, shine=.8, name='floor'), 0)
    def logs(a, b, z0, z1, hole=None):
        """A log wall from a to b (2D points). hole: list of (from, to, z0, z1) along the wall."""
        a, b = Vector((*a, 0)), Vector((*b, 0)); L = (b - a).length; d = (b - a) / L; k = 0; z = z0 + r
        while z < z1 + r * .5:
            cuts = [(0, L)]
            for h in hole or []:
                if h[2] - r * .2 < z < h[3] + r * .2: cuts = [q for c in cuts for q in ((c[0], min(c[1], h[0])), (max(c[0], h[1]), c[1])) if q[1] - q[0] > .02]
            for c in cuts: tube(a + d * (c[0] - (.12 if c[0] == 0 else 0)) + Vector((0, 0, z)), a + d * (c[1] + (.12 if c[1] == L else 0)) + Vector((0, 0, z)), r * random.uniform(.97, 1.03), random.choice(logm), n=28)
            z += r * 1.9; k += 1
    def window(p, d, w, z0, z1, nx=2, nz=2):
        """Frame and bars. p: corner on the wall, d: direction along the wall."""
        p = Vector((*p, 0)); d = Vector((*d, 0)); t = .05; nrm = Vector((-d.y, d.x, 0))
        def bar(u0, u1, a, b, deep=.13):
            c = p + d * (u0 + u1) / 2 + Vector((0, 0, (a + b) / 2)); o = box(-(u1 - u0) / 2, (u1 - u0) / 2, -deep / 2, deep / 2, -(b - a) / 2, (b - a) / 2, frame, .007); o.matrix_world = Matrix.Translation(c) @ Matrix(((d.x, nrm.x, 0, 0), (d.y, nrm.y, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)))
        bar(-.09, .02, z0 - .10, z1 + .10, .30); bar(w - .02, w + .09, z0 - .10, z1 + .10, .30); bar(-.09, w + .09, z1 - .02, z1 + .10, .30); bar(-.14, w + .14, z0 - .10, z0 + .02, .38)
        for i in range(1, nx): u = w * i / nx; bar(u - .016, u + .016, z0, z1, .05)
        for i in range(1, nz): z = z0 + (z1 - z0) * i / nz; bar(0, w, z - .016, z + .016, .05)
    # walls: front with fireplace and two windows, left with a wide window, right and back closed
    logs((-X, Y1), (X, Y1), 0, H, [(.55, 1.85, .85, 2.05), (2 * X - 1.85, 2 * X - .55, .85, 2.05)]); window((-X + .55, Y1), (1, 0), 1.3, .85, 2.05); window((X - 1.85, Y1), (1, 0), 1.3, .85, 2.05)
    logs((-X, Y0), (-X, Y1), 0, H, [(2.9, 5.5, .80, 2.10)]); window((-X, Y0 + 2.9), (0, 1), 2.6, .80, 2.10, 4, 2); logs((X, Y0), (X, Y1), 0, H); logs((-X, Y0), (X, Y0), 0, H)
    for y, s in ((Y1, 1), (Y0, -1)):                                            # gables: upright boards, with a tall pair of windows at the front
        n = 34
        for i in range(n):
            x = -X + 2 * X * (i + .5) / n; top = R - (R - H) * abs(x) / X
            if s > 0 and 1.15 < abs(x) < 2.05: box(x - X / n, x + X / n, y - .03, y + .03, H, H + .12, plank, .004); box(x - X / n, x + X / n, y - .03, y + .03, top - .22, top, plank, .004)
            else: box(x - X / n, x + X / n, y - .03, y + .03, H - .02, top, plank, .004)
    for sx in (-1, 1):
        zz = lambda x: R - (R - H) * abs(x) / X - .22
        for x in (1.13, 1.6, 2.07): box(sx * x - .035, sx * x + .035, Y1 - .07, Y1 + .05, H + .1, zz(x) + .03, frame, .006)
        tube((sx * 1.1, Y1 - .01, zz(1.1)), (sx * 2.1, Y1 - .01, zz(2.1)), .045, frame, n=4); box(min(sx * 1.1, sx * 2.1), max(sx * 1.1, sx * 2.1), Y1 - .08, Y1 + .05, H + .08, H + .15, frame, .006)
    # roof, rafters and trusses
    ang = math.atan2(R - H, X); L = math.hypot(R - H, X) + .3
    for s in (-1, 1):
        o = box(-L / 2, L / 2, Y0 - .2, Y1 + .2, 0, .06, plank, 0); o.matrix_world = Matrix.Translation((s * X / 2, (Y0 + Y1) / 2, (R + H) / 2 + .02)) @ Matrix.Rotation(s * ang, 4, 'Y')
        for y in np.arange(Y0 + .2, Y1, .62): o = box(-L / 2, L / 2, -.045, .045, -.13, 0, dark, .008); o.matrix_world = Matrix.Translation((s * X / 2, y, (R + H) / 2 + .02)) @ Matrix.Rotation(s * ang, 4, 'Y')
    box(-.08, .08, Y0, Y1, R - .24, R - .02, dark, .01)
    for y in (-.9, 1.35):
        box(-X, X, y - .09, y + .09, H - .02, H + .19, dark, .014); box(-.075, .075, y - .075, y + .075, H + .15, R - .1, dark, .012)
        for s in (-1, 1): tube((s * .1, y, H + .25), (s * 1.35, y, H + 1.05), .062, dark, n=4)
    # stone fireplace
    F = Y1 - .62; box(-1.05, -.52, F, Y1, 0, 1.28, stone, .03, 3); box(.52, 1.05, F, Y1, 0, 1.28, stone, .03, 3); box(-.60, .60, F, Y1, .88, 1.28, stone, .03, 3); box(-.80, .80, F + .10, Y1, 1.28, R - .1, stone, .03, 3); box(-.6, .6, Y1 - .10, Y1, 0, .95, tex('dark_brick_wall', 1.2, (.30, .24, .20), bump=.8, name='soot'), 0); box(-1.35, 1.35, F - .52, F + .06, 0, .10, tex('slate_floor_02', 1.4, (.8, .74, .68), bump=.8, name='hearth'), .02, 3)
    box(-1.22, 1.22, F - .14, F + .20, 1.26, 1.38, tex('medieval_wood', 1.4, (.85, .60, .42), bump=.8, name='mantel'), .018, 3)
    bark = tex('pine_bark', .6, (.75, .55, .42), bump=1, uv=True, depth=.02, name='bark'); cut = plain('cut', (.55, .36, .20), .8); ember = glow('ember', (1, .22, .03), 14)
    for a, b, q in (((-.34, F + .20, .16), (.30, F + .28, .17), .062), ((-.28, F + .38, .16), (.36, F + .32, .16), .058), ((-.22, F + .22, .27), (.24, F + .40, .30), .055), ((.12, F + .16, .22), (-.20, F + .40, .33), .042)): tube(a, b, q, bark, n=18)
    for i in range(70): o = ball((random.uniform(-.36, .36), F + random.uniform(.16, .44), .10 + random.uniform(0, .05)), random.uniform(.012, .034), ember if i % 2 else plain('coal', (.02, .015, .013), .9), (1.2, 1, .7), 8); o.lightgroup = 'fire'
    for x in (-.36, .36): tube((x, F + .10, .10), (x, F + .10, .36), .013, plain('iron', (.03, .03, .03), .5, 1)); tube((x, F + .10, .16), (x, F + .5, .16), .012, plain('iron', (.03, .03, .03), .5, 1))
    lamp((0, F + .22, .50), 16, (1, .42, .12), .16, 'fire'); lamp((0, F - .10, .42), 140, (1, .46, .16), .16, 'fire')
    model('mantel_clock_01', (0, F + .05, 1.38), 0, height=.22); model('brass_candleholders', (-.78, F + .04, 1.38), 10, height=.36, pick=[1]); model('brass_candleholders', (.70, F + .04, 1.38), 0, height=.26, pick=[0]); model('antique_ceramic_vase_01', (.96, F + .04, 1.38), 0, height=.26); model('fancy_picture_frame_01', (0, F + .085, 1.82), 0, size=.92)
    lamp((-.78, F + .02, 1.78), 3.5, WARM, .03); lamp((.70, F + .02, 1.67), 2, WARM, .012)
    # around the fire
    g = grid(3.3, 2.3, 60, 44, (0, 2.45, .012), tex('floral_jacquard', 1.1, (.95, .42, .30), bump=.5, uv=True, val=2.0, sheen=.3, name='rug')); soft(g, .016, .008, .3, 0)
    model('ArmChair_01', (1.85, 2.75, 0), -128 + 180, height=1.0); model('Rockingchair_01', (-1.95, 2.95, 0), 125 + 180, height=1.05); model('sofa_03', (2.62, .55, 0), -90, size=2.1); model('gothic_coffee_table', (0, 1.72, 0), 0, size=1.05); tz = SIZE('gothic_coffee_table', 1.05)
    model('tea_set_01', (-.20, 1.72, tz), 20, size=.44); model('wooden_candlestick', (.32, 1.80, tz), 0, height=.20); lamp((.32, 1.80, tz + .235), 1.6, WARM, .01); ball((.32, 1.80, tz + .222), .008, glow('flame', (1, .62, .22), 60), (1, 1, 2.2), 10).lightgroup = 'lamp'; model('book_encyclopedia_set_01', (.30, 1.55, tz), 100, size=.26) if 0 else None
    # window bench on the left with cushions
    be = tex('oak_veneer_01', 1.2, (.55, .36, .22), bump=.2, name='bench'); box(-X + .1, -X + .62, .75, 3.15, 0, .42, be, .01); box(-X + .12, -X + .60, .78, 3.12, .42, .53, tex('ribbed_corduroy', .3, (.42, .20, .13), bump=.6, name='benchpad'), .035, 4); co = tex('ribbed_corduroy', .3, (.70, .44, .17), bump=.6, uv=True, name='cord'); model('throw_pillows_01', (-X + .34, 2.75, .53), 90, height=.36)
    pillow((-X + .36, 1.08, .71), .44, .42, co, (72, 0, 60), 1.1)
    # right wall: bookcase, clock, chest; corners: plants, wood, ladder
    model('wooden_bookshelf_worn', (X - .34, 2.40, 0), -90, height=2.0); global PIV; PIV = Vector((X - .34, 2.40, 0)); 
    for z in (.10, .47, .84, 1.21, 1.56): books(-.36, random.uniform(.05, .34), 0, z, -90, .25, .2)
    model('vintage_grandfather_clock_01', (X - .36, 3.55, 0), -90, height=2.05); model('treasure_chest', (-2.55, -.35, 0), 60, size=.85); model('potted_plant_01', (-X + .42, 4.25, 0), 0, height=1.05); model('potted_plant_02', (X - .5, 4.28, 0), 50, height=.62)
    model('wicker_basket_01', (-1.55, F - .15, 0), 8, size=.56)
    for i in range(9): a = random.uniform(-.1, .1); y = F - .15 + random.uniform(-.13, .13); z = .16 + .075 * (i // 3); tube((-1.80 + a, y, z), (-1.30 + a, y + random.uniform(-.05, .05), z + .02), .042, bark, n=12)
    for i in range(18): y = F + .12 + .115 * (i % 4); z = .06 + .10 * (i // 4); tube((1.18, y, z), (1.62, y + random.uniform(-.02, .02), z), .052, bark, n=14); 
    model('wooden_ladder', (-2.75, -1.35, 0), 40, height=2.1); model('Ukulele_01', (2.35, 4.35, 0), -20, height=.62, tilt=(-12, 0)); model('wooden_axe_02', (1.75, F + .25, 0), 90, height=.75, tilt=(0, 9))
    # light: lanterns from the beams, fairy lights
    for x, y, h in ((-1.35, 1.35, .36), (1.45, 1.35, .36), (-1.75, 3.2, .32), (1.75, 3.2, .32)): model('Lantern_01', (x, y, 1.98 - (.12 if y < 2 else 0)), random.uniform(0, 360), height=h); tube((x, y, 2.0 + h - .1), (x, y, H + (1.0 if y > 2 else 0)), .004, plain('iron', (.03, .03, .03), .5, 1), n=6); lamp((x, y, 1.98 + h * .42 - (.12 if y < 2 else 0)), 15, WARM, .025)
    for s in (-1, 1): fairy([(s * (X - .14), -1.2, 2.26), (s * (X - .14), .9, 2.28), (s * (X - .14), 2.9, 2.28), (s * (X - .14), Y1 - .15, 2.26)], 46, .40, .10)
    table = model('round_wooden_table_01', (1.72, 1.62, 0), 0, height=.52); table_lamp((1.72, 1.62, .52), 15, .42) 
    if DAY: sky('misty_pines', 1.0, 40); area((-X - .3, 1.9, 1.7), (0, 2, .6), 2.6, 1.4, 300, (.92, .96, 1), 'sky'); [area((s * 2.1, Y1 + .3, 1.6), (0, 1, .6), 1.4, 1.2, 110, (.92, .96, 1), 'sky') for s in (-1, 1)]
    else: sky('misty_pines', .16, 40, (.42, .60, 1.0), .7); area((-X - .3, 1.9, 1.7), (0, 2, .6), 2.6, 1.4, 10, (.42, .60, 1), 'sky'); [area((s * 2.1, Y1 + .3, 1.6), (0, 1, .6), 1.4, 1.2, 4, (.42, .6, 1), 'sky') for s in (-1, 1)]

# ==================== picture ====================
VL = bpy.context.view_layer
for g in GROUPS: VL.lightgroups.add(name=g)
{'bedroom': bedroom, 'storm': storm, 'cabin': cabin}[ROOM](); say('built', len(bpy.data.objects), 'things')
cam = bpy.data.cameras.new('cam'); co = link(bpy.data.objects.new('cam', cam)); co.location = (0, 0, EYE); co.rotation_euler = (math.pi / 2, 0, 0); S.camera = co; S.render.engine = 'CYCLES'
cam.type = 'PANO'; cam.panorama_type = 'EQUIRECTANGULAR'; cam.clip_start = .02
R = S.render; R.resolution_x = W; R.resolution_y = W // 2; R.resolution_percentage = 100; R.film_transparent = True; cy = S.cycles; cy.device = 'CPU'; cy.samples = SPP; cy.use_adaptive_sampling = True; cy.adaptive_threshold = .02; cy.use_denoising = False; cy.max_bounces = 7; cy.diffuse_bounces = 4; cy.glossy_bounces = 3; cy.transmission_bounces = 4; cy.transparent_max_bounces = 16; cy.sample_clamp_indirect = 4; cy.sample_clamp_direct = 0; cy.caustics_reflective = cy.caustics_refractive = False; cy.use_light_tree = True; cy.film_transparent_glass = False; R.use_persistent_data = False; S.view_settings.view_transform = 'Raw'
if SIDE != 'mono':
    R.use_multiview = True; R.views_format = 'STEREO_3D'; st = cam.stereo; st.use_spherical_stereo = True; st.convergence_mode = 'PARALLEL'; st.interocular_distance = .060; st.pivot = 'CENTER'; st.use_pole_merge = True; st.pole_merge_angle_from = math.radians(55); st.pole_merge_angle_to = math.radians(82)
    for v in R.views: v.use = v.name == SIDE
VL.use_pass_environment = True; VL.cycles.denoising_store_passes = True
S.use_nodes = True; nt = S.node_tree; nt.nodes.clear(); rl = nt.nodes.new('CompositorNodeRLayers'); fo = nt.nodes.new('CompositorNodeOutputFile'); fo.base_path = OUT; fo.format.file_format = 'OPEN_EXR_MULTILAYER' if 0 else 'OPEN_EXR'; fo.format.color_depth = '16'; fo.format.exr_codec = 'ZIP'; fo.file_slots.clear(); R.image_settings.file_format = 'OPEN_EXR'
def out(n, s): fo.file_slots.new(n); nt.links.new(s, fo.inputs[n])
def clean(s): d = nt.nodes.new('CompositorNodeDenoise'); d.use_hdr = True; nt.links.new(s, d.inputs['Image']); nt.links.new(rl.outputs['Denoising Normal'], d.inputs['Normal']); nt.links.new(rl.outputs['Denoising Albedo'], d.inputs['Albedo']); return d.outputs[0]
for g in GROUPS: out(g, clean(rl.outputs['Combined_' + g]))
out('env', rl.outputs['Env']); al = nt.nodes.new('CompositorNodeCombineColor'); [nt.links.new(rl.outputs['Alpha'], al.inputs[k]) for k in range(3)]; out('alpha', al.outputs[0])
S.frame_set(1); say('render', W, SPP, SIDE); bpy.ops.render.render(); say('rendered', sorted(os.listdir(OUT)))

# ---------- mix the light groups into one picture and one small map ----------
def load(n):
    f = [x for x in sorted(os.listdir(OUT)) if x.startswith(n) and x.endswith('.exr')][0]; i = bpy.data.images.load(f'{OUT}/{f}'); a = np.empty(i.size[0] * i.size[1] * 4, np.float32); i.pixels.foreach_get(a); a = a.reshape(i.size[1], i.size[0], 4)[::-1, :, :3].copy(); bpy.data.images.remove(i); os.remove(f'{OUT}/{f}'); return np.nan_to_num(a)
L = {g: load(g) for g in GROUPS}; envp = load('env'); al = load('alpha')[..., :1]
back = envp * (1 - al); base = L['sky'] + L['lamp'] + L['fire'] + (0 if ROOM == 'storm' else back)
say('mean', {g: round(float(L[g].mean()), 4) for g in GROUPS}, 'all', round(float(base.mean()), 4), 'median', round(float(np.median(base.max(2))), 4))
EXP = {('bedroom', 'night'): 1.5, ('bedroom', 'day'): .80, ('storm', 'night'): 2.2, ('cabin', 'night'): 2.9, ('cabin', 'day'): 1.15}.get((ROOM, TIME), 1)
def film(c):                                                                    # soft shoulder, keeps bright lamps from clipping hard
    c = c * EXP; a, b, k, d, e = 2.51, .03, 2.43, .59, .14; c = c * .75; return np.clip((c * (a * c + b)) / (c * (k * c + d) + e), 0, 1)
def srgb(c): return np.where(c < .0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 1e-8), 1 / 2.4) - .055)
def save(n, a, q):
    h, w = a.shape[:2]; i = bpy.data.images.new(n, w, h, alpha=False); i.colorspace_settings.name = 'Non-Color'; b = np.ones((h, w, 4), np.float32); b[..., :3] = a[::-1]; i.pixels.foreach_set(b.ravel()); S.render.image_settings.file_format = 'JPEG'; S.render.image_settings.quality = q; i.file_format = 'JPEG'; i.filepath_raw = f'{OUT}/{n}.jpg'; i.save(quality=q); bpy.data.images.remove(i); say(n, os.path.getsize(f'{OUT}/{n}.jpg') // 1024, 'KB')
rng = np.random.default_rng(1); pic = srgb(film(base)); pic += rng.uniform(-.5, .5, pic.shape[:2])[..., None] / 255; save(f'{ROOM}_{TIME}_{SIDE}', np.clip(pic, 0, 1), 90)
k = max(1, W // 2048)
def small(a): h, w = a.shape[:2]; return a[:h // k * k, :w // k * k].reshape(h // k, k, w // k, k, -1).mean((1, 3))
lum = lambda a: a @ np.array([.3, .6, .1], np.float32); tot = small(lum(base)[..., None])[..., 0] + 1e-5
m = np.stack([small(lum(L['lamp'])[..., None])[..., 0] / tot, small(1 - al)[..., 0], (small(lum(L['flash'])[..., None])[..., 0] * .5 if ROOM == 'storm' else small(lum(L['fire'])[..., None])[..., 0] / tot)], 2); save(f'{ROOM}_{TIME}_{SIDE}_map', np.clip(m, 0, 1), 92)
