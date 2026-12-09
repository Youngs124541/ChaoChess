"""«Наручники»: две отдельные дужки из тёмного железа, у каждой —
неподвижная скоба с замком и шарниром и поворотная челюсть с храповыми
зубьями; между дужками — вертлюги и четыре крупных звена.

Оси (Blender): наручники лежат на столе, оси колец вдоль Z.
Иерархия (её видит Godot):
  CuffL (empty, центр кольца) ─ CuffL_Body (скоба, замок, шарнир)
                              └ CuffL_Hinge (empty на оси шарнира) ─ CuffL_Jaw
  CuffR — то же, повёрнуто на 180° (связанные копии сеток)
  Link0..Link3, SwivelL/SwivelR — цепь.
Закрытие — поворот CuffX_Hinge вокруг оси кольца (в Godot — локальная Y).
"""

import math

import item_lib as L

NAME = "cuffs"
R_IN = 0.2          # внутренний радиус кольца
BAND = 0.036        # толщина ленты (радиально)
WIDTH = 0.07        # ширина ленты (вдоль оси кольца)
R_MID = R_IN + BAND / 2
CENTER_X = 0.6      # центры колец: ±CENTER_X
HINGE_A = math.pi   # шарнир на дальней от цепи стороне
LINKS = 4


def materials():
    return {
        "iron": L.material("CuffIron", (0.1, 0.1, 0.11), 0.38, 0.7, noise_amount=0.3,
                           noise_scale=16.0, edge_wear=0.85, edge_color=(0.66, 0.64, 0.6),
                           bump=0.2, bump_scale=50.0),
        "brass": L.material("CuffBrass", (0.5, 0.33, 0.12), 0.34, 0.75, noise_amount=0.3,
                            edge_wear=0.6, edge_color=(0.9, 0.72, 0.4), bump=0.08),
        "rune": L.material("CuffRune", (0.03, 0.02, 0.05), 0.8, 0.0, noise_amount=0.1, bump=0.0,
                           emission=(0.42, 0.2, 1.0), emission_strength=0.9),
        "dark": L.material("CuffKeyhole", (0.005, 0.005, 0.006), 0.9, 0.0, noise_amount=0.0, bump=0.0),
    }


def _band_arc(name, a0, a1, mat, r_in=R_IN, band=BAND, width=WIDTH, seg=28):
    """Лента-дуга прямоугольного сечения от угла a0 до a1 (центр в 0)."""
    import bmesh
    bm = bmesh.new()
    rings = []
    for i in range(seg + 1):
        a = a0 + (a1 - a0) * i / seg
        c, s = math.cos(a), math.sin(a)
        ring = []
        for r, z in ((r_in, -width / 2), (r_in + band, -width / 2), (r_in + band, width / 2), (r_in, width / 2)):
            ring.append(bm.verts.new((r * c, r * s, z)))
        rings.append(ring)
    for i in range(seg):
        a, b = rings[i], rings[i + 1]
        for k in range(4):
            bm.faces.new((a[k], b[k], b[(k + 1) % 4], a[(k + 1) % 4]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = L.bm_to_object(name, bm, mat=mat)
    return obj


def _body(m):
    # Скоба: верхняя половина кольца от замка (угол 0) до шарнира (180°),
    # двойная — две щёки по краям, между ними проходит челюсть.
    parts = []
    for z in (-1, 1):
        cheek = _band_arc("Cheek", math.radians(8), math.radians(172), m["iron"],
                          r_in=R_IN - 0.004, band=BAND + 0.008, width=WIDTH * 0.34)
        cheek.location.z = z * WIDTH * 0.36
        L.apply_transform(cheek)
        L.bevel(cheek, 0.004, 1, 50)
        parts.append(cheek)
    # Перемычки между щеками.
    for a in (math.radians(60), math.radians(120)):
        br = L.box("Bridge", (0.03, BAND + 0.012, WIDTH * 1.05), (R_MID * math.cos(a), R_MID * math.sin(a), 0), mat=m["iron"])
        br.rotation_euler = (0, 0, a - math.pi / 2)
        L.apply_transform(br)
        parts.append(br)
    # Замок на стороне цепи (+X): брусок с латунной накладкой и скважиной.
    lock = L.box("Lock", (0.1, 0.15, WIDTH * 1.25), (R_IN + 0.05, 0.0, 0), mat=m["iron"])
    L.bevel(lock, 0.012, 2, 40)
    parts.append(lock)
    plate = L.box("LockPlate", (0.075, 0.11, 0.01), (R_IN + 0.05, 0.0, WIDTH * 0.63), mat=m["brass"])
    L.bevel(plate, 0.003, 1)
    parts.append(plate)
    # Скважина и знак — врезаны в накладку.
    hole = L.cylinder("Keyhole", 0.011, 0.011, 0.03, 12, (R_IN + 0.05, 0.02, WIDTH * 0.66), mat=m["dark"])
    L.apply_transform(hole)
    slot = L.box("KeySlot", (0.008, 0.026, 0.03), (R_IN + 0.05, 0.005, WIDTH * 0.66), mat=m["dark"])
    L.apply_transform(slot)
    L.boolean(plate, hole)
    L.boolean(plate, slot)
    for k in (-1, 1):
        stroke = L.box("Rune", (0.006, 0.04, 0.02), (R_IN + 0.05 + k * 0.016, -0.03, WIDTH * 0.66), mat=m["rune"])
        stroke.rotation_euler = (0, 0, k * 0.5)
        L.apply_transform(stroke)
        L.boolean(plate, stroke)
    # Шарнир на противоположной стороне: втулка вдоль оси кольца.
    hx, hy = R_MID * math.cos(HINGE_A), R_MID * math.sin(HINGE_A)
    knuckle = L.cylinder("Knuckle", 0.034, 0.034, WIDTH * 1.12, 20, (hx, hy, 0), mat=m["iron"])
    L.apply_transform(knuckle)
    L.bevel(knuckle, 0.005, 1)
    parts.append(knuckle)
    for z in (-1, 1):
        pin = L.cylinder("Pin", 0.016, 0.016, 0.012, 12, (hx, hy, z * WIDTH * 0.6), mat=m["brass"])
        L.apply_transform(pin)
        parts.append(pin)
    # Ушко вертлюга на замке, обращённое к цепи.
    eye = L.torus("Eye", 0.03, 0.009, 20, 8, mat=m["iron"])
    eye.rotation_euler = (math.pi / 2, 0, 0)
    eye.location = (R_IN + 0.13, 0.0, 0)
    L.apply_transform(eye)
    parts.append(eye)
    return L.join(parts, "Body")


def _jaw(m):
    # Челюсть: нижняя половина кольца от шарнира (180°) через 270° до замка,
    # с храповыми зубьями снаружи. Начало координат объекта — ось шарнира.
    jaw = _band_arc("Jaw", math.radians(180), math.radians(356), m["iron"],
                    r_in=R_IN, band=BAND - 0.006, width=WIDTH * 0.34)
    L.bevel(jaw, 0.003, 1, 50)
    parts = [jaw]
    for k in range(7):
        a = math.radians(285 + k * 10)
        t = L.box("Tooth", (0.014, 0.018, WIDTH * 0.3), ((R_IN + BAND - 0.002) * math.cos(a), (R_IN + BAND - 0.002) * math.sin(a), 0), mat=m["iron"])
        t.rotation_euler = (0, 0, a + 0.5)
        L.apply_transform(t)
        parts.append(t)
    obj = L.join(parts, "Jaw")
    return obj


def _link(m):
    link = L.torus("Link", 0.05, 0.016, 28, 10, mat=m["iron"], sx=1.45, sy=1.0)
    return link


def build():
    import bpy
    L.reset_scene()
    col = L.collection("Cuffs")
    m = materials()
    body = _body(m)
    jaw = _jaw(m)
    link = _link(m)
    for o in (body, jaw, link):
        L.smooth(o, 40)
    for o in (body, jaw, link):
        for c in list(o.users_collection):
            c.objects.unlink(o)
    hx, hy = R_MID * math.cos(HINGE_A), R_MID * math.sin(HINGE_A)
    # Начало координат челюсти — ось шарнира.
    for v in jaw.data.vertices:
        v.co.x -= hx
        v.co.y -= hy
    for side, name in ((1, "L"), (-1, "R")):
        root = L.empty("Cuff" + name, (-side * CENTER_X, 0, 0), col, size=0.1)
        # Правую дужку разворачиваем: её замок тоже смотрит к цепи.
        root.rotation_euler = (0, 0, 0 if side == 1 else math.pi)
        b = bpy.data.objects.new("Cuff%s_Body" % name, body.data)
        col.objects.link(b)
        b.parent = root
        hinge = L.empty("Cuff%s_Hinge" % name, (hx, hy, 0), col, parent=root, size=0.05)
        j = bpy.data.objects.new("Cuff%s_Jaw" % name, jaw.data)
        col.objects.link(j)
        j.parent = hinge
        L.empty("Wrist" + name, (0, 0, 0), col, parent=root, size=0.08)
    # Цепь: вертлюги у замков и четыре звена между ними, звенья чередуют плоскость.
    x0 = -CENTER_X + R_IN + 0.13
    x1 = -x0
    pitch = (x1 - x0) / (LINKS + 1)
    for i in range(LINKS):
        lk = bpy.data.objects.new("Link%d" % i, link.data)
        col.objects.link(lk)
        lk.location = (x0 + pitch * (i + 1), 0.0, 0)
        lk.rotation_euler = (0 if i % 2 == 0 else math.pi / 2, 0, 0)
    # Исходные объекты (сетки остаются у копий). Body/Jaw/Link — для запекания.
    body.name, jaw.name, link.name = "Body", "Jaw", "Link"
    protos = L.collection("BakePrototypes")
    for i, o in enumerate((body, jaw, link)):
        protos.objects.link(o)
        o.location = (i * 0.6 - 0.6, -1.5, 0)
    return [body, jaw, link]


BAKE = {"Body": 1024, "Jaw": 512, "Link": 256}


def after_bake():
    """Прототипы для запекания в игру не попадают."""
    import bpy
    for name in ("Body", "Jaw", "Link"):
        o = bpy.data.objects.get(name)
        if o is not None:
            bpy.data.objects.remove(o, do_unlink=True)
