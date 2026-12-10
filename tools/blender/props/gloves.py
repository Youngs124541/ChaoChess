"""Перчатки противника: одушевлённая пара из старой мультипликации,
найденная в приморском архиве. Состаренная светлая ткань с крупными швами,
три шва на тыльной стороне, пухлые пальцы с подвижными фалангами и полая
манжета из тёмной морской кожи с латунной окантовкой, патиной и
повторяющимся знаком архива (ромб с глазом, как на рубашке карт).

Модель одна — левая перчатка (большой палец к +X, к середине стола).
Правую Godot получает зеркалом всей модели (scale.x = -1), поэтому хваты
обеих рук симметричны.

Оси (Blender): начало — центр ладони, пальцы смотрят в -Y (в игре +Z, к
игроку), тыльная сторона — +Z (в игре +Y), манжета уходит в +Y.

Подвижные части — пустышки-шарниры с осью сгиба X (в игре тоже X):
    Finger<i>_1 / _2 / _3 — фаланги пальцев (0 — у большого пальца),
    Thumb_1 / Thumb_2 — большой палец (Thumb_1 ещё и разворачивается к
    ладони вокруг своей оси Z, в игре — Y).
Сетки фаланг общие для трёх пальцев (Ph1..Ph3), длину среднего задаёт
масштаб корневого шарнира.

Точки для Godot:
    Hold   — центр рукояти в сжатом кулаке (хват предмета),
    Wrist  — центр шейки манжеты, куда защёлкивается дужка «Наручников»,
    Glow   — глубина полой манжеты (источник слабого свечения).
"""

import math

import bmesh
import bpy
from mathutils import Vector

import item_lib as L

NAME = "gloves"

# Ладонь: сечения-суперэллипсы вдоль Y — (y, полуширина, верх, низ, показатель).
PALM = [
    (-0.315, 0.12, 0.035, 0.03, 2.2),
    (-0.30, 0.205, 0.075, 0.06, 2.6),
    (-0.265, 0.258, 0.108, 0.085, 2.9),
    (-0.19, 0.276, 0.126, 0.098, 3.0),
    (-0.05, 0.28, 0.134, 0.102, 3.0),
    (0.09, 0.262, 0.13, 0.1, 2.8),
    (0.2, 0.206, 0.13, 0.116, 2.4),
    (0.29, 0.168, 0.152, 0.152, 2.0),
    (0.345, 0.162, 0.16, 0.16, 2.0),
    (0.37, 0.12, 0.1, 0.1, 2.0),
]
KNUCKLE_Y = -0.245
FINGER_X = (0.168, 0.0, -0.168)     # 0 — указательный (у большого пальца)
FINGER_YAW = (0.1, 0.0, -0.12)      # веер пальцев
FINGER_SCALE = (1.0, 1.07, 0.94)
FINGER_Z = -0.004
PH = [(0.175, 0.082, 0.078), (0.15, 0.078, 0.074), (0.125, 0.074, 0.06)]  # длина, r0, r1
THUMB_ROOT = (0.215, -0.04, -0.045)
THUMB_YAW = 0.95                    # большой палец вперёд и наружу
THUMB_PITCH = 0.32                  # и чуть вниз
TH = [(0.155, 0.088, 0.08), (0.135, 0.08, 0.064)]
CUFF_Y0 = 0.3                       # шейка манжеты
CUFF_Y1 = 0.7                       # раструб
WRIST_Y = CUFF_Y0 + 0.19
HOLD = (0.0, -0.2, -0.205)          # центр рукояти в кулаке (подобран по кадрам)


def materials():
    cloth = L.material("GloveCloth", (0.62, 0.55, 0.42), 0.82, 0.0, noise_amount=0.18, noise_scale=9.0,
                       edge_wear=0.0, bump=0.35, bump_scale=260.0)
    _grime(cloth)
    return {
        "cloth": cloth,
        "thread": L.material("GloveThread", (0.08, 0.05, 0.035), 0.7, 0.0, noise_amount=0.2, bump=0.1,
                             bump_scale=300.0),
        "leather": L.material("GloveCuffLeather", (0.009, 0.03, 0.032), 0.6, 0.0, noise_amount=0.45,
                              noise_scale=22.0, edge_wear=0.55, edge_color=(0.06, 0.16, 0.15), bump=0.3,
                              bump_scale=120.0),
        "inside": L.material("GloveCuffInside", (0.006, 0.01, 0.014), 0.9, 0.0, noise_amount=0.2, bump=0.0),
        "brass": _patina(L.material("GloveBrass", (0.5, 0.33, 0.12), 0.34, 0.75, noise_amount=0.3,
                                    edge_wear=0.7, edge_color=(0.92, 0.74, 0.42), bump=0.1)),
        "glow": L.material("GloveCuffGlow", (0.02, 0.05, 0.07), 0.9, 0.0, noise_amount=0.1, bump=0.0,
                           emission=(0.3, 0.75, 0.9), emission_strength=1.6),
    }


def _grime(mat):
    """Старая ткань: пожелтевшие пятна и потемнение в складках (по шуму)."""
    nt = mat.node_tree
    ramp = next(n for n in nt.nodes if n.type == "VALTORGB")
    ramp.color_ramp.elements[0].color = (0.42, 0.34, 0.22, 1)
    ramp.color_ramp.elements[0].position = 0.28
    ramp.color_ramp.elements[1].color = (0.74, 0.68, 0.55, 1)
    ramp.color_ramp.elements[1].position = 0.62


def _patina(mat):
    """Морская патина на латуни: зеленоватые пятна в глубине рельефа."""
    nt = mat.node_tree
    ramp = next(n for n in nt.nodes if n.type == "VALTORGB")
    ramp.color_ramp.elements[0].color = (0.06, 0.2, 0.15, 1)
    ramp.color_ramp.elements[0].position = 0.38
    ramp.color_ramp.elements[1].color = (0.56, 0.37, 0.13, 1)
    ramp.color_ramp.elements[1].position = 0.55
    return mat


# ---------------------------------------------------------------- геометрия

def _superellipse(rx, top, bottom, n, a):
    c, s = math.cos(a), math.sin(a)
    x = rx * math.copysign(abs(c) ** (2.0 / n), c)
    rz = top if s >= 0 else bottom
    z = rz * math.copysign(abs(s) ** (2.0 / n), s)
    return x, z


def loft(name, stations, seg=40, mat=None, axis_y=True):
    """Тело по сечениям вдоль Y с закрытыми концами."""
    bm = bmesh.new()
    rings = []
    for y, rx, top, bottom, n in stations:
        ring = []
        for i in range(seg):
            a = 2 * math.pi * i / seg
            x, z = _superellipse(rx, top, bottom, n, a)
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        a, b = rings[k], rings[k + 1]
        for i in range(seg):
            bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
    for ring, rev in ((rings[0], True), (rings[-1], False)):
        c = sum((v.co for v in ring), Vector()) / len(ring)
        cv = bm.verts.new(c)
        for i in range(seg):
            f = (ring[i], ring[(i + 1) % seg], cv)
            bm.faces.new(tuple(reversed(f)) if rev else f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return L.bm_to_object(name, bm, mat=mat)


def tube(name, pts, r, seg=8, mat=None, cap=True):
    """Трубка вдоль ломаной pts (шов, кант)."""
    bm = bmesh.new()
    rings = []
    for i, p in enumerate(pts):
        p = Vector(p)
        d = (Vector(pts[min(i + 1, len(pts) - 1)]) - Vector(pts[max(i - 1, 0)])).normalized()
        up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
        u = d.cross(up).normalized()
        v = d.cross(u).normalized()
        rings.append([bm.verts.new(p + (u * math.cos(2 * math.pi * j / seg) + v * math.sin(2 * math.pi * j / seg)) * r)
                      for j in range(seg)])
    for k in range(len(rings) - 1):
        a, b = rings[k], rings[k + 1]
        for j in range(seg):
            bm.faces.new((a[j], a[(j + 1) % seg], b[(j + 1) % seg], b[j]))
    if cap:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return L.bm_to_object(name, bm, mat=mat)


def _surface_point(obj, x, y, up=True, lift=0.0):
    """Точка на поверхности obj над/под (x, y)."""
    o = Vector((x, y, 1.0 if up else -1.0))
    d = Vector((0, 0, -1.0 if up else 1.0))
    ok, loc, nrm, _ = obj.ray_cast(o, d)
    if not ok:
        return None
    return loc + nrm * lift


def _stitches(obj, pts, mat, every=0.045, size=(0.012, 0.03, 0.01), lift=0.004):
    """Крупные стежки поперёк линии шва."""
    out = []
    total = 0.0
    for i in range(len(pts) - 1):
        a, b = Vector(pts[i]), Vector(pts[i + 1])
        seg = (b - a).length
        t = 0.0
        while t < seg:
            p = a.lerp(b, t / seg)
            d = (b - a).normalized()
            s = L.box("Stitch", (size[1], size[0], size[2]), mat=mat)
            s.location = p
            ang = math.atan2(d.y, d.x) + math.pi / 2
            s.rotation_euler = (0, 0, ang)
            L.apply_transform(s)
            out.append(s)
            t += every
        total += seg
    return out


def _palm(m):
    palm = loft("Palm", PALM, 40, m["cloth"])
    L.subdivide(palm, 1)
    # Бугор большого пальца на стороне +X.
    mound = loft("ThumbMound", [(-0.14, 0.03, 0.03, 0.03, 2.0), (-0.1, 0.085, 0.09, 0.09, 2.0),
                                (0.02, 0.1, 0.1, 0.095, 2.0), (0.12, 0.06, 0.07, 0.07, 2.0),
                                (0.16, 0.02, 0.02, 0.02, 2.0)], 20, m["cloth"])
    mound.location = (0.2, 0.0, -0.035)
    mound.rotation_euler = (0, 0, -0.25)
    L.apply_transform(mound)
    L.subdivide(mound, 1)
    palm = L.join([palm, mound], "Palm")
    activate_remesh(palm)
    L.smooth(palm, 180)
    parts = [palm]
    # Три шва на тыльной стороне и стежки вдоль них.
    for x in (-0.095, 0.0, 0.095):
        pts = []
        for k in range(9):
            y = 0.16 - k * 0.04
            p = _surface_point(palm, x * (1.0 - 0.15 * k / 8), y, True, 0.002)
            if p is not None:
                pts.append(p)
        parts.append(tube("BackSeam", pts, 0.011, 8, m["cloth"]))
        parts.extend(_stitches(palm, [p + Vector((0, 0, 0.008)) for p in pts], m["thread"], 0.05,
                               (0.008, 0.034, 0.008)))
    # Кант по боковому шву между ладонью и тыльной стороной.
    for side in (1, -1):
        pts = []
        for k in range(15):
            y = -0.27 + k * 0.04
            rx = _rx_at(y)
            pts.append((side * (rx + 0.004), y, 0.0))
        parts.append(tube("SidePiping", pts, 0.014, 8, m["cloth"]))
    obj = L.join(parts, "Palm")
    L.smooth(obj, 50)
    return obj


def activate_remesh(obj):
    """Слить бугор с ладонью: вокселный ремеш + сглаживание."""
    mod = obj.modifiers.new("Remesh", "REMESH")
    mod.mode = "VOXEL"
    mod.voxel_size = 0.012
    sm = obj.modifiers.new("Smooth", "SMOOTH")
    sm.factor = 0.8
    sm.iterations = 6
    L.apply_modifiers(obj)
    dec = obj.modifiers.new("Decimate", "DECIMATE")
    dec.ratio = 0.35
    L.apply_modifiers(obj)


def _rx_at(y):
    for (y0, r0, *_), (y1, r1, *_) in zip(PALM, PALM[1:]):
        if y0 <= y <= y1:
            return r0 + (r1 - r0) * (y - y0) / (y1 - y0)
    return PALM[-1][1]


def _phalanx(name, length, r0, r1, m, tip=False, crease=True):
    """Фаланга вдоль -Y от сустава (начало координат). Оба конца — полусферы
    с центрами ровно в суставах и тем же сечением, что у соседней фаланги,
    поэтому при любом сгибе ткань остаётся цельной: без щелей и «шарниров».
    Кончик пальца — чуть пухлый округлый."""
    def sec(y, r):
        # Складки ткани на сгибе: две мягкие ложбинки на тыльной стороне
        # перед следующим суставом (только у фаланг, которые сгибаются).
        top = 0.97
        if crease:
            for yc, depth in ((-length + 0.02, 0.07), (-length + 0.05, 0.05)):
                top -= depth * math.exp(-((y - yc) / 0.008) ** 2)
        return (y, r, r * top, r * 0.9, 2.15)
    st = []
    for k in range(7, 0, -1):            # полусфера назад, в предыдущий сустав
        a = math.pi / 2 * k / 7
        # Чуть меньше соседней полусферы: она прячется внутри, без мерцания
        # совпадающих поверхностей.
        rb = r0 * 0.95
        st.append(sec(rb * math.sin(a), max(rb * math.cos(a), r0 * 0.04)))
    n = 28
    for k in range(n + 1):
        t = k / n
        r = (r0 + (r1 - r0) * t) * (1.0 + 0.02 * math.sin(math.pi * t))
        if k == 0:
            r *= 0.95
        st.append(sec(-t * length, r))
    rt = r1 * (1.08 if tip else 1.0)
    for k in range(1, 8):                # полусфера вперёд (кончик или сустав)
        a = math.pi / 2 * k / 7
        st.append(sec(-length - rt * math.sin(a) * (0.92 if tip else 1.0), max(rt * math.cos(a), rt * 0.04)))
    obj = loft(name, st, 24, m["cloth"])
    L.subdivide(obj, 1)
    parts = [obj]
    out = L.join(parts, name)
    L.smooth(out, 60)
    return out


def _diamond_eye(m, size=0.05):
    """Знак архива: латунный ромб с глазом (как на рубашке карт). Лежит в
    плоскости XY, лицом к +Z, длинная ось ромба — Y."""
    parts = []
    d = L.prism("Diamond", [(0, size), (size * 0.62, 0), (0, -size), (-size * 0.62, 0)], 0.012, mat=m["brass"])
    inner = L.prism("DiamondIn", [(0, size * 0.72), (size * 0.45, 0), (0, -size * 0.72), (-size * 0.45, 0)], 0.03,
                    mat=m["brass"])
    L.boolean(d, inner)
    parts.append(d)
    eye = L.torus("Eye", size * 0.3, 0.0055, 20, 6, mat=m["brass"], sx=0.55, sy=1.0)
    parts.append(eye)
    pupil = L.cylinder("Pupil", size * 0.11, size * 0.11, 0.012, 12, mat=m["brass"])
    parts.append(pupil)
    return L.join(parts, "Sigil")


def _cuff(m):
    """Полая манжета: снаружи кожа, внутри тёмная пустота, латунный кант."""
    # Профиль (r, вдоль оси) от шейки к раструбу снаружи, затем внутрь.
    out = [(0.172, 0.0), (0.18, 0.06), (0.196, 0.14), (0.222, 0.22), (0.258, 0.3), (0.3, 0.37), (0.318, 0.4)]
    inner = [(0.3, 0.4), (0.282, 0.37), (0.242, 0.3), (0.206, 0.22), (0.18, 0.14), (0.164, 0.06), (0.156, 0.0)]
    shell = L.lathe("CuffShell", out, 48, mat=m["leather"])
    shell_in = L.lathe("CuffInner", inner, 48, mat=m["inside"])
    for v in shell_in.data.polygons:
        v.flip()
    shell_in.data.update()
    # Кольцо-торец у шейки, чтобы стенка была замкнутой.
    ring = L.torus("NeckRoll", 0.166, 0.012, 48, 8, mat=m["leather"])
    rim = L.torus("RimBrass", 0.312, 0.016, 56, 10, mat=m["brass"])
    rim.location = (0, 0, 0.4)
    L.apply_transform(rim)
    band = L.torus("BandBrass", 0.198, 0.008, 48, 8, mat=m["brass"])
    band.location = (0, 0, 0.14)
    L.apply_transform(band)
    parts = [shell, shell_in, ring, rim, band]
    # Повторяющийся знак архива по кругу раструба.
    for k in range(6):
        a = 2 * math.pi * k / 6 + math.pi / 2
        sig = _diamond_eye(m, 0.05)
        # Длинная ось — вдоль оси манжеты, лицо — наружу, с наклоном раструба.
        for rot in ((math.pi / 2, 0, 0), (0, 0, math.pi / 2), (0, 0.42, 0)):
            sig.rotation_euler = rot
            L.apply_transform(sig)
        sig.location = (0.249, 0, 0.27)
        L.apply_transform(sig)
        sig.rotation_euler = (0, 0, a)
        L.apply_transform(sig)
        parts.append(sig)
    obj = L.join(parts, "Cuff")
    # Ось манжеты — вдоль +Y.
    obj.rotation_euler = (-math.pi / 2, 0, 0)
    obj.location = (0, CUFF_Y0, 0)
    L.apply_transform(obj)
    L.smooth(obj, 45)
    return obj


def _glow(m):
    disc = L.cylinder("CuffGlow", 0.15, 0.15, 0.01, 32, mat=m["glow"])
    disc.rotation_euler = (math.pi / 2, 0, 0)
    disc.location = (0, CUFF_Y0 + 0.085, 0)
    L.apply_transform(disc)
    return disc


def build():
    L.reset_scene()
    col = L.collection("Gloves")
    m = materials()
    palm = _palm(m)
    cuff = _cuff(m)
    glow = _glow(m)
    ph = [_phalanx("Ph%d" % (i + 1), l, r0, r1, m, tip=(i == 2), crease=(i < 2)) for i, (l, r0, r1) in enumerate(PH)]
    th = [_phalanx("Th%d" % (i + 1), l, r0, r1, m, tip=(i == 1), crease=(i == 0)) for i, (l, r0, r1) in enumerate(TH)]
    for o in [palm, cuff, glow] + ph + th:
        for c in list(o.users_collection):
            c.objects.unlink(o)

    root = L.empty("Hand", (0, 0, 0), col, size=0.2)
    for o in (palm, cuff, glow):
        col.objects.link(o)
        o.parent = root
    # Пальцы: шарнир в суставе, сетка фаланги — общая копия прототипа.
    for i, x in enumerate(FINGER_X):
        parent = root
        y = 0.0
        for k, (length, r0, r1) in enumerate(PH):
            j = L.empty("Finger%d_%d" % (i, k + 1), (x, KNUCKLE_Y, FINGER_Z) if k == 0 else (0, -PH[k - 1][0], 0),
                        col, parent=parent, size=0.04)
            if k == 0:
                j.rotation_euler = (0, 0, FINGER_YAW[i])
                j.scale = (FINGER_SCALE[i],) * 3
            seg = bpy.data.objects.new("Finger%d_%dM" % (i, k + 1), ph[k].data)
            seg["bake_from"] = ph[k].name
            col.objects.link(seg)
            seg.parent = j
            parent = j
    parent = root
    for k, (length, r0, r1) in enumerate(TH):
        j = L.empty("Thumb_%d" % (k + 1), THUMB_ROOT if k == 0 else (0, -TH[k - 1][0], 0), col, parent=parent,
                    size=0.04)
        if k == 0:
            j.rotation_euler = (THUMB_PITCH, 0, THUMB_YAW)
        seg = bpy.data.objects.new("Thumb_%dM" % (k + 1), th[k].data)
        seg["bake_from"] = th[k].name
        col.objects.link(seg)
        seg.parent = j
        parent = j
    L.empty("Hold", HOLD, col, parent=root, size=0.06)
    L.empty("Wrist", (0, WRIST_Y, 0), col, parent=root, size=0.08)
    L.empty("Glow", (0, CUFF_Y0 + 0.1, 0), col, parent=root, size=0.04)

    protos = L.collection("BakePrototypes")
    for i, o in enumerate(ph + th):
        protos.objects.link(o)
        # Далеко друг от друга и от руки: иначе AO запекает тени соседей
        # тёмными полосами на общих мешах фаланг.
        o.location = (40.0 + i * 40.0, 0, 0)
    return [palm, cuff] + ph + th


BAKE = {"Palm": 1024, "Cuff": 1024, "Ph1": 256, "Ph2": 256, "Ph3": 256, "Th1": 256, "Th2": 256}
# Светлая ткань и так хорошо видна: слабое «присутствие» вместо 0,42.
BAKE_ARGS = {k: {"presence": 0.12, "ao_strength": 0.6} for k in ("Palm", "Ph1", "Ph2", "Ph3", "Th1", "Th2")}
BAKE_ARGS["Cuff"] = {"presence": 0.2, "ao_strength": 0.75}


def after_bake():
    for name in ("Ph1", "Ph2", "Ph3", "Th1", "Th2"):
        o = bpy.data.objects.get(name)
        if o is not None:
            bpy.data.objects.remove(o, do_unlink=True)
