"""«Молоток»: кованый боёк со сколами и ритуальным знаком, рукоять из
потёртого дерева с кожаной обмоткой и латунными кольцами.

Оси (Blender): рукоять вдоль +Z от торца (z=0), боёк вдоль X, ударная
грань смотрит в +X. Плоские боковины бойка (±Y) несут знак.
Точки для Godot: Grip — середина обмотки, Strike — центр ударной грани.
"""

import math
import random

import bmesh
from mathutils import Vector

import item_lib as L

NAME = "hammer"
HEAD_Z = 1.0
GRIP = (0.0, 0.0, 0.23)
STRIKE = (0.31, 0.0, HEAD_Z)


def materials():
    # Цвета линейные (как в Blender). Металличность ниже 1: в архиве нет
    # неба для отражений, и полностью металлическое железо стало бы чёрным.
    return {
        "iron": L.material("HammerIron", (0.1, 0.1, 0.11), 0.42, 0.7, noise_amount=0.35,
                           noise_scale=12.0, edge_wear=0.8, edge_color=(0.62, 0.6, 0.56),
                           bump=0.25, bump_scale=45.0),
        "wood": L.material("HammerWood", (0.15, 0.075, 0.035), 0.6, 0.0, noise_amount=0.25,
                           grain={"axis": "Z", "scale": 9.0, "distortion": 6.0, "strength": 0.5},
                           edge_wear=0.45, edge_color=(0.34, 0.2, 0.1), bump=0.12),
        "leather": L.material("HammerLeather", (0.13, 0.045, 0.028), 0.7, 0.0, noise_amount=0.3,
                              noise_scale=30.0, edge_wear=0.4, edge_color=(0.3, 0.14, 0.08), bump=0.3,
                              bump_scale=90.0),
        "brass": L.material("HammerBrass", (0.5, 0.33, 0.12), 0.34, 0.75, noise_amount=0.3,
                            edge_wear=0.6, edge_color=(0.9, 0.72, 0.4), bump=0.08),
        "rune": L.material("HammerRune", (0.03, 0.02, 0.05), 0.8, 0.0, noise_amount=0.1, bump=0.0,
                           emission=(0.42, 0.2, 1.0), emission_strength=0.9),
    }


def _head(m):
    # Восьмигранный боёк вдоль X: узкий обух (-X), талия, широкая ударная часть (+X).
    prof = [(0.0, -0.272), (0.075, -0.272), (0.092, -0.262), (0.104, -0.236), (0.1, -0.16),
            (0.096, -0.06), (0.1, 0.06), (0.112, 0.16), (0.134, 0.235), (0.14, 0.282),
            (0.128, 0.302), (0.104, 0.312), (0.0, 0.312)]
    head = L.lathe("Head", prof, segments=8, mat=m["iron"], phase=math.pi / 8)
    head.rotation_euler = (0, math.pi / 2, 0)
    head.location = (0, 0, HEAD_Z)
    L.apply_transform(head)
    L.bevel(head, 0.008, 2, 40)

    # Сколы на кромках обеих граней.
    rnd = random.Random(7)
    for i, (x, a) in enumerate([(0.30, 0.3), (0.29, 2.1), (0.305, 3.9), (0.3, 5.2),
                                (-0.262, 1.0), (-0.258, 4.3), (0.12, 2.8)]):
        r = rnd.uniform(0.018, 0.03)
        rad = 0.135 if x > 0.2 else (0.1 if x < 0 else 0.11)
        cut = L.box("Chip%d" % i, (r * 1.6, r * 1.2, r * 1.1),
                    (x + (0.012 if x > 0 else -0.012), rad * math.cos(a), HEAD_Z + rad * math.sin(a)), mat=m["iron"])
        cut.rotation_euler = (rnd.uniform(0, 3), rnd.uniform(0, 3), rnd.uniform(0, 3))
        L.apply_transform(cut)
        L.boolean(head, cut)

    # Ритуальный знак на обеих боковинах: круг, ствол и два «крыла».
    for side in (1, -1):
        parts = []
        ring = L.torus("RuneRing", 0.04, 0.0065, 32, 6, mat=m["rune"])
        ring.scale = (1, 1, 2.2)
        ring.rotation_euler = (math.pi / 2, 0, 0)
        ring.location = (0.02, side * 0.095, HEAD_Z)
        L.apply_transform(ring)
        parts.append(ring)
        stem = L.box("RuneStem", (0.011, 0.03, 0.12), (0.02, side * 0.095, HEAD_Z), mat=m["rune"])
        parts.append(stem)
        for k in (-1, 1):
            wing = L.box("RuneWing", (0.01, 0.03, 0.06), (0.02 + k * 0.022, side * 0.095, HEAD_Z + 0.02), mat=m["rune"])
            wing.rotation_euler = (0, k * 0.75, 0)
            L.apply_transform(wing)
            parts.append(wing)
        dot = L.box("RuneDot", (0.016, 0.03, 0.016), (-0.05, side * 0.095, HEAD_Z), mat=m["rune"])
        dot.rotation_euler = (0, math.pi / 4, 0)
        L.apply_transform(dot)
        parts.append(dot)
        dot2 = L.box("RuneDot2", (0.016, 0.03, 0.016), (0.09, side * 0.095, HEAD_Z), mat=m["rune"])
        dot2.rotation_euler = (0, math.pi / 4, 0)
        L.apply_transform(dot2)
        parts.append(dot2)
        # Каждый штрих врезается отдельно (~1 см вглубь боковины).
        for part in parts:
            L.boolean(head, part)
    return head


def _handle(m):
    prof = [(0.0, 0.0), (0.05, 0.0), (0.064, 0.02), (0.066, 0.06), (0.06, 0.2), (0.054, 0.45),
            (0.05, 0.7), (0.054, 0.86), (0.058, 0.93), (0.056, 1.06), (0.0, 1.075)]
    h = L.lathe("Handle", prof, segments=20, mat=m["wood"])
    h.scale = (1.0, 0.8, 1.0)
    L.apply_transform(h)
    return h


def _wrap(m):
    bands = []
    z0, z1, n = 0.075, 0.4, 10
    for i in range(n):
        z = z0 + (z1 - z0) * (i + 0.5) / n
        r = 0.0645 - 0.012 * (z - z0) / (z1 - z0) * 0.5
        b = L.torus("Wrap%d" % i, r, 0.0135, 24, 8, mat=m["leather"], sx=1.0, sy=0.82)
        b.scale = (1, 1, 1.35)
        b.rotation_euler = (0.16 if i % 2 == 0 else 0.12, 0.05, 0)
        b.location = (0, 0, z)
        L.apply_transform(b)
        bands.append(b)
    # Хвост обмотки, свисающий из-под верхнего кольца.
    tail = L.box("WrapTail", (0.032, 0.008, 0.075), (0.05, -0.034, 0.36), mat=m["leather"])
    tail.rotation_euler = (0.15, 0, 0.55)
    L.apply_transform(tail)
    bands.append(tail)
    return bands


def _fittings(m):
    parts = []
    cap = L.lathe("ButtCap", [(0.0, -0.022), (0.05, -0.022), (0.068, -0.012), (0.072, 0.012),
                              (0.068, 0.05), (0.0, 0.05)], segments=24, mat=m["brass"])
    cap.scale = (1, 0.82, 1)
    L.apply_transform(cap)
    parts.append(cap)
    for z, r in ((0.425, 0.064), (0.065, 0.069)):
        ring = L.torus("Ring", r, 0.011, 24, 8, mat=m["brass"], sx=1.0, sy=0.82)
        ring.location = (0, 0, z)
        L.apply_transform(ring)
        parts.append(ring)
    # Железные щёчки от бойка вниз по рукояти и заклёпки.
    for side in (1, -1):
        strap = L.box("Langet", (0.012, 0.05, 0.2), (side * 0.054, 0, HEAD_Z - 0.17), mat=m["iron"])
        L.bevel(strap, 0.004, 1)
        parts.append(strap)
        for z in (HEAD_Z - 0.12, HEAD_Z - 0.23):
            rv = L.cylinder("Rivet", 0.012, 0.012, 0.012, 10, mat=m["brass"])
            rv.rotation_euler = (0, math.pi / 2, 0)
            rv.location = (side * 0.061, 0, z)
            L.apply_transform(rv)
            parts.append(rv)
    # Латунный клин в проухе сверху бойка.
    wedge = L.box("Wedge", (0.085, 0.026, 0.03), (0.0, 0, HEAD_Z + 0.098), mat=m["brass"])
    L.bevel(wedge, 0.004, 1)
    parts.append(wedge)
    return parts


def build():
    L.reset_scene()
    col = L.collection("Hammer")
    m = materials()
    head = _head(m)
    handle = _handle(m)
    wrap = _wrap(m)
    fit = _fittings(m)
    # Все материалы в один объект: так он запекается в один набор текстур.
    obj = L.join([head, handle] + wrap + fit, "Hammer")
    L.smooth(obj, 38)
    for o in list(obj.users_collection):
        o.objects.unlink(obj)
    col.objects.link(obj)
    L.empty("Grip", GRIP, col)
    L.empty("Strike", STRIKE, col)
    return [obj]


BAKE = {"Hammer": 1024}
