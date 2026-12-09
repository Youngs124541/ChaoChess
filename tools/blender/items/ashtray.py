"""«Пепельница»: низкая тяжёлая чаша из тёмного базальта с латунным
пояском, тремя выемками на ободе, копотью внутри и обожжённым знаком на
дне. В одной выемке — окурок с тлеющим концом (отдельный объект Ember).

Оси (Blender): чаша стоит на плоскости XY, ось Z — вверх. Точка Bowl —
центр дна чаши: здесь сгорает карта.
"""

import math

import item_lib as L

NAME = "ashtray"
FLOOR_Z = 0.062
BOWL = (0.0, 0.0, FLOOR_Z)
RIM_Z = 0.205
NOTCHES = (math.radians(35), math.radians(155), math.radians(275))


def materials():
    return {
        "stone": L.material("AshStone", (0.032, 0.032, 0.036), 0.74, 0.0, noise_amount=0.45,
                            noise_scale=7.0, edge_wear=0.35, edge_color=(0.2, 0.19, 0.18),
                            bump=0.45, bump_scale=22.0,
                            soot={"radius": 0.42, "top": RIM_Z + 0.01, "bottom": FLOOR_Z + 0.04}),
        "brass": L.material("AshBrass", (0.5, 0.33, 0.12), 0.36, 0.75, noise_amount=0.35,
                            edge_wear=0.6, edge_color=(0.9, 0.72, 0.4), bump=0.1),
        "scorch": L.material("AshScorch", (0.012, 0.006, 0.004), 0.95, 0.0, noise_amount=0.4, bump=0.0,
                             emission=(1.0, 0.28, 0.04), emission_strength=0.22),
        "paper": L.material("AshPaper", (0.5, 0.47, 0.4), 0.85, 0.0, noise_amount=0.15,
                            soot={"radius": 0.5, "top": 0.0, "bottom": -1.0}, bump=0.05),
        "ash": L.material("AshGrey", (0.09, 0.088, 0.085), 0.95, 0.0, noise_amount=0.5, bump=0.3),
    }


def _bowl(m):
    prof = [(0.0, 0.0), (0.34, 0.0), (0.385, 0.012), (0.42, 0.045), (0.445, 0.1),
            (0.448, 0.16), (0.438, 0.193), (0.415, RIM_Z + 0.004), (0.37, RIM_Z + 0.006),
            (0.335, 0.192), (0.315, 0.15), (0.285, 0.09), (0.22, FLOOR_Z + 0.006),
            (0.1, FLOOR_Z), (0.0, FLOOR_Z)]
    bowl = L.lathe("Bowl", prof, segments=56, mat=m["stone"])
    L.displace_noise(bowl, 0.006, 0.08)
    # Выемки под сигарету: поперечные цилиндры через обод.
    for i, a in enumerate(NOTCHES):
        c = L.cylinder("Notch%d" % i, 0.034, 0.034, 0.24, 20, mat=m["stone"])
        c.rotation_euler = (0, math.pi / 2, a)
        c.location = (0.39 * math.cos(a), 0.39 * math.sin(a), RIM_Z + 0.012)
        L.apply_transform(c)
        L.boolean(bowl, c)
    # Обожжённый знак на дне: кольцо, треугольник, точка — неглубоко.
    ring = L.torus("SigilRing", 0.15, 0.009, 48, 6, mat=m["scorch"])
    ring.scale = (1, 1, 1.4)
    ring.location = (0, 0, FLOOR_Z)
    L.apply_transform(ring)
    L.boolean(bowl, ring)
    for k in range(3):
        a = math.pi / 2 + k * 2 * math.pi / 3
        b = a + 2 * math.pi / 3
        p = (0.11 * math.cos(a), 0.11 * math.sin(a))
        q = (0.11 * math.cos(b), 0.11 * math.sin(b))
        mid = ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)
        ln = math.hypot(q[0] - p[0], q[1] - p[1])
        bar = L.box("SigilBar%d" % k, (ln + 0.012, 0.014, 0.012), (mid[0], mid[1], FLOOR_Z), mat=m["scorch"])
        bar.rotation_euler = (0, 0, math.atan2(q[1] - p[1], q[0] - p[0]))
        L.apply_transform(bar)
        L.boolean(bowl, bar)
    eye = L.cylinder("SigilEye", 0.026, 0.026, 0.012, 20, (0, 0, FLOOR_Z), mat=m["scorch"])
    L.apply_transform(eye)
    L.boolean(bowl, eye)
    return bowl


def _band(m):
    band = L.torus("Band", 0.448, 0.016, 64, 8, mat=m["brass"])
    band.scale = (1, 1, 1.5)
    band.location = (0, 0, 0.115)
    L.apply_transform(band)
    studs = []
    for k in range(6):
        a = k * math.pi / 3 + math.pi / 6
        s = L.cylinder("Stud%d" % k, 0.022, 0.016, 0.02, 12, mat=m["brass"])
        s.rotation_euler = (0, math.pi / 2, a)
        s.location = (0.466 * math.cos(a), 0.466 * math.sin(a), 0.115)
        L.apply_transform(s)
        studs.append(s)
    return [band] + studs


def _stub(m):
    # Окурок лежит в первой выемке: фильтр снаружи, пепел над чашей.
    a = NOTCHES[0]
    tilt = -0.12  # внутренний конец чуть ниже
    stub = L.cylinder("Stub", 0.024, 0.024, 0.15, 14, mat=m["paper"])
    ash = L.cylinder("StubAsh", 0.022, 0.02, 0.035, 14, (0, 0, -0.092), mat=m["ash"])
    stub = L.join([stub, ash], "Stub")
    stub.rotation_euler = (0, math.pi / 2 + tilt, a)
    center = (0.37 * math.cos(a), 0.37 * math.sin(a), RIM_Z + 0.006)
    stub.location = center
    L.apply_transform(stub)
    d = 0.075 + 0.035 + 0.004
    out = (math.cos(tilt) * math.cos(a), math.cos(tilt) * math.sin(a), -math.sin(tilt))
    tip = tuple(center[i] - out[i] * d for i in range(3))
    return stub, tip, tilt


def build():
    L.reset_scene()
    col = L.collection("Ashtray")
    m = materials()
    bowl = _bowl(m)
    band = _band(m)
    stub, tip, tilt = _stub(m)
    obj = L.join([bowl, stub] + band, "Ashtray")
    L.smooth(obj, 40)
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    col.objects.link(obj)
    ember_mat = L.material("AshEmber", (1.0, 0.3, 0.05), 0.6, 0.0, noise_amount=0.0, bump=0.0,
                           emission=(1.0, 0.35, 0.05), emission_strength=4.0)
    ember = L.cylinder("Ember", 0.021, 0.018, 0.012, 14, tip, col=col, mat=ember_mat)
    ember.rotation_euler = (0, math.pi / 2 + tilt, NOTCHES[0])
    L.empty("Bowl", BOWL, col)
    return [obj]


BAKE = {"Ashtray": 1024}
