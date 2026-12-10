"""Доска ChaoChess: старинный ритуальный артефакт из приморского архива.

Набор деталей, из которых BoardView собирает доску любой ширины (6, 8, 10)
и обе половины «Раскола поля». Каждая деталь — отдельный объект, игра
копирует его меши:

  TileBone0..2   светлая клетка: состаренная кость (три варианта рисунка)
  TileStone0..2  тёмная клетка: полированный холодный камень
  RailA, RailB   отрезок планки длиной в одну клетку: тёмное дерево в
                 несколько слоёв, фаски, латунная инкрустация, ромб-гравировка
  Corner         угол корпуса со скосом «в ус» и латунной накладкой
  Emblem         знак архива — ромб с глазом, как на рубашке карт
  RiftFace0..2   открытый торец половины доски на линии раскола: сколотые
                 слои кости, латуни, дерева и трещины с тлеющим светом
                 в глубине (одна клетка, три варианта рисунка)
  RailEnd        торец планки на линии раскола

Оси (Blender): X — вдоль вертикалей (a→h), -Y — к игроку, Z — вверх;
1 м = 1 клетка. Верх клеток — z = 0 у плиток (игра ставит их на TOP_Y),
у остальных деталей высоты абсолютные, как в игре: сукно стола z = -0.06,
верх клеток 0.1. Планка лежит внутренним краем на y = 0 и уходит наружу
в -Y (ближняя планка), игра поворачивает её для остальных сторон.
"""

import math
import random

import bmesh
import bpy
from mathutils import Vector

import item_lib as L

NAME = "board"
RAIL_W = 0.45          # ширина планки от края поля наружу
TOP = 0.135            # верх планки
TILE = 0.982           # плитка со стыком 0.018
TILE_H = 0.05

# Профиль планки (u — наружу от края поля, z — высота), обход по контуру.
PROFILE = [
    (0.0, -0.06), (0.0, 0.122), (0.014, TOP), (0.30, TOP), (0.322, 0.116), (0.342, 0.116),
    (0.352, 0.104), (0.368, 0.084), (0.386, 0.068), (0.404, 0.06), (0.416, 0.05),
    (0.416, -0.012), (0.43, -0.024), (0.444, -0.04), (RAIL_W, -0.06),
]

BAKE = {
    "TileBone0": 256, "TileBone1": 256, "TileBone2": 256,
    "TileStone0": 256, "TileStone1": 256, "TileStone2": 256,
    "RailA": 512, "RailB": 512,
    "Corner": 512, "Emblem": 512, "RiftFace0": 256, "RiftFace1": 256, "RiftFace2": 256, "RailEnd": 256,
}
BAKE_ARGS = {k: {"presence": 0.12, "ao_strength": 0.4} for k in BAKE if k.startswith("Tile")}
BAKE_ARGS.update({k: {"presence": 0.22} for k in ("RailA", "RailB", "Corner", "RiftFace0", "RiftFace1", "RiftFace2", "RailEnd")})
BAKE_ARGS["Emblem"] = {"presence": 0.5, "ao_strength": 0.5}


# ---------------------------------------------------------------- материалы

def _mapping(nt, coord, seed):
    mp = L._node(nt, "ShaderNodeMapping", (-1050, 0))
    mp.inputs["Location"].default_value = (seed * 3.17, seed * 1.91, seed * 0.73)
    nt.links.new(coord.outputs["Object"], mp.inputs["Vector"])
    return mp.outputs["Vector"]


def _clear(name):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = L._node(nt, "ShaderNodeOutputMaterial", (900, 0))
    bsdf = L._node(nt, "ShaderNodeBsdfPrincipled", (600, 0))
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    coord = L._node(nt, "ShaderNodeTexCoord", (-1300, 0))
    return mat, nt, bsdf, coord


def _mix(nt, fac, a, b, loc=(0, 0)):
    m = L._node(nt, "ShaderNodeMix", loc)
    m.data_type = "RGBA"
    if isinstance(fac, float):
        m.inputs["Factor"].default_value = fac
    else:
        nt.links.new(fac, m.inputs["Factor"])
    for sock, v in ((6, a), (7, b)):
        if isinstance(v, tuple):
            m.inputs[sock].default_value = v + (1,) if len(v) == 3 else v
        else:
            nt.links.new(v, m.inputs[sock])
    return m.outputs[2]


def _ramp(nt, fac, stops, loc=(0, 0)):
    r = L._node(nt, "ShaderNodeValToRGB", loc)
    els = r.color_ramp.elements
    while len(els) < len(stops):
        els.new(0.5)
    for e, (p, c) in zip(els, stops):
        e.position = p
        e.color = c + (1,) if len(c) == 3 else c
    nt.links.new(fac, r.inputs["Fac"])
    return r


def _edge_mask(nt, lo=0.5, hi=0.56):
    geo = L._node(nt, "ShaderNodeNewGeometry", (-900, -300))
    r = L._node(nt, "ShaderNodeMapRange", (-700, -300))
    r.inputs["From Min"].default_value = lo
    r.inputs["From Max"].default_value = hi
    nt.links.new(geo.outputs["Pointiness"], r.inputs["Value"])
    return r.outputs["Result"]


def bone(seed):
    """Состаренная кость: тёплый пожелтевший тон, волосяные трещины,
    поры и темнее у стыков (грязь в фасках)."""
    mat, nt, bsdf, coord = _clear("Bone%d" % seed)
    v = _mapping(nt, coord, seed)
    n = L._node(nt, "ShaderNodeTexNoise", (-850, 250), Scale=4.5, Detail=8.0, Roughness=0.62)
    nt.links.new(v, n.inputs["Vector"])
    base = _ramp(nt, n.outputs["Fac"], [(0.3, (0.54, 0.4, 0.2)), (0.7, (0.76, 0.6, 0.34))], (-650, 250))
    # Слои кости — вытянутые полосы.
    w = L._node(nt, "ShaderNodeTexWave", (-850, 500), Scale=2.4, Distortion=5.0, Detail=3.0)
    w.bands_direction = "X"
    nt.links.new(v, w.inputs["Vector"])
    color = _mix(nt, 0.05, base.outputs["Color"], w.outputs["Color"], (-450, 300))
    # Волосяные трещины: границы ячеек Вороного.
    vor = L._node(nt, "ShaderNodeTexVoronoi", (-850, 750), Scale=4.0)
    vor.feature = "DISTANCE_TO_EDGE"
    nt.links.new(v, vor.inputs["Vector"])
    cr = L._node(nt, "ShaderNodeMapRange", (-650, 750))
    cr.inputs["From Min"].default_value = 0.009
    cr.inputs["From Max"].default_value = 0.0
    nt.links.new(vor.outputs["Distance"], cr.inputs["Value"])
    cn = L._node(nt, "ShaderNodeTexNoise", (-850, 950), Scale=6.0)
    nt.links.new(v, cn.inputs["Vector"])
    cmask = L._node(nt, "ShaderNodeMapRange", (-650, 950))
    cmask.inputs["From Min"].default_value = 0.5
    cmask.inputs["From Max"].default_value = 0.65
    nt.links.new(cn.outputs["Fac"], cmask.inputs["Value"])
    cm = L._node(nt, "ShaderNodeMath", (-450, 800))
    cm.operation = "MULTIPLY"
    nt.links.new(cr.outputs["Result"], cm.inputs[0])
    nt.links.new(cmask.outputs["Result"], cm.inputs[1])
    color = _mix(nt, cm.outputs[0], color, (0.2, 0.13, 0.07), (-250, 400))
    # Грязь в фасках.
    color = _mix(nt, _edge_mask(nt, 0.5, 0.6), color, (0.28, 0.19, 0.1), (-50, 300))
    nt.links.new(color, bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.55
    pores = L._node(nt, "ShaderNodeTexNoise", (-650, -600), Scale=180.0, Detail=4.0)
    nt.links.new(v, pores.inputs["Vector"])
    b = L._node(nt, "ShaderNodeBump", (300, -500), Strength=0.12, Distance=0.002)
    nt.links.new(pores.outputs["Fac"], b.inputs["Height"])
    nt.links.new(b.outputs["Normal"], bsdf.inputs["Normal"])
    mat["chaochess_metal"] = 0.0
    return mat


def stone(seed):
    """Полированный камень глубокой воды: холодный сине-зелёный тон,
    светлые прожилки, сколы светлее на кромках."""
    mat, nt, bsdf, coord = _clear("Stone%d" % seed)
    v = _mapping(nt, coord, seed + 7)
    n = L._node(nt, "ShaderNodeTexNoise", (-850, 250), Scale=2.6, Detail=8.0, Roughness=0.6)
    nt.links.new(v, n.inputs["Vector"])
    base = _ramp(nt, n.outputs["Fac"], [(0.3, (0.012, 0.022, 0.025)), (0.72, (0.034, 0.056, 0.058))], (-650, 250))
    # Прожилки: тонкие светлые линии искажённой волны.
    w = L._node(nt, "ShaderNodeTexWave", (-850, 550), Scale=1.6, Distortion=9.0, Detail=6.0)
    w.bands_direction = "DIAGONAL"
    nt.links.new(v, w.inputs["Vector"])
    vr = L._node(nt, "ShaderNodeMapRange", (-650, 550))
    vr.inputs["From Min"].default_value = 0.975
    vr.inputs["From Max"].default_value = 1.0
    nt.links.new(w.outputs["Fac"], vr.inputs["Value"])
    color = _mix(nt, vr.outputs["Result"], base.outputs["Color"], (0.075, 0.1, 0.1), (-400, 350))
    color = _mix(nt, _edge_mask(nt, 0.53, 0.6), color, (0.1, 0.13, 0.13), (-100, 300))
    nt.links.new(color, bsdf.inputs["Base Color"])
    rr = L._node(nt, "ShaderNodeMapRange", (300, -300))
    rr.inputs["To Min"].default_value = 0.22
    rr.inputs["To Max"].default_value = 0.36
    nt.links.new(n.outputs["Fac"], rr.inputs["Value"])
    nt.links.new(rr.outputs["Result"], bsdf.inputs["Roughness"])
    mat["chaochess_metal"] = 0.0
    return mat


def patina(mat):
    """Морская патина: зеленоватые пятна в углублениях и по шуму."""
    nt = mat.node_tree
    ramp = next(n for n in nt.nodes if n.type == "VALTORGB")
    ramp.color_ramp.elements[0].color = (0.05, 0.17, 0.13, 1)
    ramp.color_ramp.elements[0].position = 0.3
    ramp.color_ramp.elements[1].color = (0.52, 0.34, 0.12, 1)
    ramp.color_ramp.elements[1].position = 0.54
    return mat


def materials():
    return {
        "wood": L.material("ArchiveWood", (0.07, 0.034, 0.017), 0.48, 0.0, noise_amount=0.3, noise_scale=6.0,
                           grain={"axis": "Y", "scale": 3.5, "distortion": 7.0, "strength": 0.55},
                           edge_wear=0.7, edge_color=(0.16, 0.085, 0.04), bump=0.1),
        "wood2": L.material("ArchiveWood2", (0.07, 0.034, 0.017), 0.48, 0.0, noise_amount=0.3, noise_scale=6.5,
                            grain={"axis": "Y", "scale": 3.8, "distortion": 8.0, "strength": 0.55},
                            edge_wear=0.7, edge_color=(0.16, 0.085, 0.04), bump=0.1),
        "wood_dark": L.material("ArchiveWoodDark", (0.022, 0.012, 0.008), 0.6, 0.0, noise_amount=0.3,
                                grain={"axis": "Y", "scale": 3.0, "distortion": 6.0, "strength": 0.4},
                                edge_wear=0.4, edge_color=(0.09, 0.05, 0.03), bump=0.12),
        "brass": patina(L.material("ArchiveBrass", (0.5, 0.33, 0.12), 0.34, 0.75, noise_amount=0.3,
                                   edge_wear=0.75, edge_color=(0.95, 0.76, 0.42), bump=0.1)),
        "brass_clean": L.material("ArchiveBrassBright", (0.56, 0.38, 0.14), 0.3, 0.8, noise_amount=0.2,
                                  edge_wear=0.8, edge_color=(0.98, 0.8, 0.45), bump=0.05),
        "enamel": L.material("ArchiveEnamel", (0.012, 0.04, 0.045), 0.35, 0.0, noise_amount=0.4, bump=0.05),
        "core": L.material("RiftCore", (0.03, 0.03, 0.035), 0.8, 0.0, noise_amount=0.4, bump=0.3),
        "glow": L.material("RiftGlow", (0.03, 0.14, 0.16), 0.5, 0.0, noise_amount=0.3, bump=0.0,
                           emission=(0.22, 0.72, 0.8), emission_strength=0.9),
        "slit": L.material("RiftSlit", (0.008, 0.01, 0.012), 0.9, 0.0, noise_amount=0.2, bump=0.0),
        "cut_bone": L.material("RiftBone", (0.7, 0.58, 0.38), 0.6, 0.0, noise_amount=0.15, bump=0.2),
    }


# ---------------------------------------------------------------- детали

def tile(name, mat):
    t = L.box(name, (TILE, TILE, TILE_H), (0, 0, -TILE_H / 2), mat=mat)
    L.apply_transform(t)
    L.bevel(t, 0.016, 3, 40)
    L.smooth(t, 40)
    return t


def _profile_points():
    # prism(axis="X"): точка (px, py) -> Blender (d, py, -px). Нужно y = -u, z = h.
    return [(-h, -u) for u, h in PROFILE]


def rail_body(name, length, mat, x0=0.0):
    body = L.prism(name, _profile_points(), length, mat=mat, axis="X")
    body.location = (x0, 0, 0)
    L.apply_transform(body)
    return body


def diamond(name, w, h, depth, mat, inner=0.0):
    pts = [(0, h / 2), (w / 2, 0), (0, -h / 2), (-w / 2, 0)]
    d = L.prism(name, pts, depth, mat=mat)
    if inner > 0:
        cut = L.prism(name + "Cut", [(x * inner, y * inner) for x, y in pts], depth * 3, mat=mat)
        L.boolean(d, cut)
    return d


def rail(name, m, wood):
    parts = [rail_body(name, 1.0, m[wood])]
    L.bevel(parts[0], 0.006, 2, 30)
    # Узкая латунная инкрустация у края поля и бусина по ступени.
    parts.append(L.box("Inlay", (1.0, 0.022, 0.006), (0, -0.036, TOP + 0.001), mat=m["brass_clean"]))
    parts.append(L.box("PlinthBand", (1.0, 0.008, 0.014), (0, -0.418, -0.006), mat=m["brass"]))
    parts.append(L.box("InlayOuter", (1.0, 0.012, 0.006), (0, -0.282, TOP + 0.001), mat=m["brass"]))
    bead = L.cylinder("Bead", 0.008, 0.008, 1.0, 10, mat=m["brass"])
    bead.rotation_euler = (0, math.pi / 2, 0)
    bead.location = (0, -0.336, 0.118)
    L.apply_transform(bead)
    parts.append(bead)
    # Повторяющаяся гравировка на фартуке: латунный ромб с насечками.
    dm = diamond("ApronDiamond", 0.1, 0.05, 0.008, m["brass"], inner=0.55)
    dm.rotation_euler = (math.pi / 2, 0, 0)
    dm.location = (0, -0.418, 0.02)
    L.apply_transform(dm)
    parts.append(dm)
    for s in (-1, 1):
        tick = L.box("Tick", (0.06, 0.006, 0.004), (s * 0.11, -0.418, 0.02), mat=m["brass"])
        parts.append(tick)
    out = L.join(parts, name)
    L.smooth(out, 35)
    return out


def corner(m):
    """Угол: две планки, пересечённые «в ус», и латунная накладка."""
    # Планка вдоль X (x от -RAIL_W до 0), наружу -Y.
    a = rail_body("CornerA", RAIL_W + 0.02, m["wood"], x0=-RAIL_W / 2 - 0.01)
    # Планка вдоль Y: профиль наружу в -X; берём копию вдоль X и поворачиваем.
    b = rail_body("CornerB", RAIL_W + 0.02, m["wood"], x0=RAIL_W / 2 + 0.01)
    b.rotation_euler = (0, 0, -math.pi / 2)
    L.apply_transform(b)
    L.boolean(a, b, op="INTERSECT")
    L.bevel(a, 0.006, 2, 30)
    parts = [a]
    # Накладка: латунная крышка угла с фаской и выступом-«носиком» к полю.
    s = RAIL_W
    cap_pts = [(-s, -s), (0.0, -s), (0.0, -0.06), (-0.06, 0.0), (-s, 0.0)]
    cap = L.prism("CornerCap", cap_pts, 0.016, mat=m["brass"])
    cap.location = (0, 0, TOP + 0.008)
    L.apply_transform(cap)
    L.bevel(cap, 0.006, 2, 30)
    parts.append(cap)
    # Знак: ромб с глазом на эмали, по диагонали угла.
    field = diamond("CornerField", 0.24, 0.15, 0.006, m["enamel"])
    field.location = (-0.24, -0.24, TOP + 0.017)
    L.apply_transform(field)
    parts.append(field)
    rim = diamond("CornerRim", 0.26, 0.17, 0.008, m["brass_clean"], inner=0.82)
    rim.location = (-0.24, -0.24, TOP + 0.019)
    L.apply_transform(rim)
    parts.append(rim)
    eye = L.torus("CornerEye", 0.028, 0.006, 20, 6, mat=m["brass_clean"], sx=1.0, sy=0.5)
    eye.location = (-0.24, -0.24, TOP + 0.02)
    L.apply_transform(eye)
    parts.append(eye)
    parts.append(L.cylinder("CornerPupil", 0.009, 0.009, 0.01, 10, (-0.24, -0.24, TOP + 0.02), mat=m["glow"]))
    # Заклёпки по краям крышки.
    for (x, y) in [(-0.05, -0.4), (-0.4, -0.05), (-0.4, -0.4), (-0.06, -0.2), (-0.2, -0.06)]:
        parts.append(L.cylinder("Rivet", 0.013, 0.007, 0.012, 10, (x, y, TOP + 0.02), mat=m["brass_clean"]))
    # Уголки-обкладки на внешнем ребре: латунь по обоим фартукам.
    for size, loc in (((0.16, 0.012, 0.07), (-s + 0.08, -0.422, 0.02)),
                      ((0.012, 0.16, 0.07), (-0.422, -s + 0.08, 0.02))):
        g = L.box("Guard", size, loc, mat=m["brass"])
        L.bevel(g, 0.003, 1, 30)
        parts.append(g)
    out = L.join(parts, "Corner")
    L.smooth(out, 35)
    return out


def emblem(m):
    """Знак архива: латунный ромб с глазом и насечками-лучами, как на
    рубашке карт. Лежит на верхней грани планки, центр в начале координат
    на высоте TOP; длинная ось ромба — X."""
    w, h = 0.62, 0.3
    parts = []
    base = diamond("EmblemBase", w, h, 0.012, m["brass"])
    base.location = (0, 0, TOP + 0.006)
    L.apply_transform(base)
    L.bevel(base, 0.004, 2, 30)
    parts.append(base)
    field = diamond("EmblemField", w * 0.84, h * 0.8, 0.006, m["enamel"])
    field.location = (0, 0, TOP + 0.014)
    L.apply_transform(field)
    parts.append(field)
    rim = diamond("EmblemRim", w * 0.9, h * 0.86, 0.008, m["brass_clean"], inner=0.9)
    rim.location = (0, 0, TOP + 0.016)
    L.apply_transform(rim)
    parts.append(rim)
    # Глаз: миндалина из двух дуг, радужка и вертикальный зрачок.
    for s in (1, -1):
        arc = L.torus("Lid", 0.16, 0.007, 32, 6, mat=m["brass_clean"], sx=1.0, sy=0.42,
                      arc=(0.1, math.pi - 0.1) if s > 0 else (math.pi + 0.1, 2 * math.pi - 0.1))
        arc.location = (0, 0, TOP + 0.02)
        L.apply_transform(arc)
        parts.append(arc)
    iris = L.torus("Iris", 0.045, 0.008, 24, 6, mat=m["brass_clean"], sx=0.85, sy=1.0)
    iris.location = (0, 0, TOP + 0.021)
    L.apply_transform(iris)
    parts.append(iris)
    pupil = L.cylinder("Pupil", 0.016, 0.016, 0.012, 16, (0, 0, TOP + 0.021), mat=m["glow"])
    pupil.scale = (0.7, 1.4, 1)
    L.apply_transform(pupil)
    parts.append(pupil)
    # Лучи-насечки по сторонам глаза.
    for i in range(10):
        a = math.pi * (i + 0.5) / 10
        for s in (1, -1):
            x, y = 0.205 * math.cos(a), s * 0.1 * math.sin(a)
            tick = L.box("Ray", (0.006, 0.024, 0.006), (x, y, TOP + 0.019), mat=m["brass"])
            tick.rotation_euler = (0, 0, math.atan2(y, x * 0.4) - math.pi / 2)
            L.apply_transform(tick)
            parts.append(tick)
    for x, y in [(w / 2 - 0.035, 0), (-w / 2 + 0.035, 0), (0, h / 2 - 0.03), (0, -h / 2 + 0.03)]:
        parts.append(L.cylinder("Rivet", 0.011, 0.006, 0.01, 10, (x, y, TOP + 0.016), mat=m["brass_clean"]))
    out = L.join(parts, "Emblem")
    L.smooth(out, 35)
    return out


def _rough_sheet(name, x0, x1, z0, z1, mat, seed, amp, nx=36, nz=8, lip=0.0):
    """Сколотая поверхность излома: сетка в плоскости XZ, лицо к -Y.
    Вершины уходят вглубь (+Y) на шум до amp; lip — сколы по верхней кромке
    (верх ряда опускается неровно)."""
    from mathutils import noise
    bm = bmesh.new()
    rows = []
    for j in range(nz + 1):
        row = []
        for i in range(nx + 1):
            x = x0 + (x1 - x0) * i / nx
            z = z0 + (z1 - z0) * j / nz
            if j == nz and lip > 0.0:
                z -= lip * max(0.0, noise.noise(Vector((x * 9.0 + seed * 7.1, 3.3, seed))) + 0.35)
            d = noise.noise(Vector((x * 7.0 + seed * 13.7, z * 9.0, seed * 3.1)))
            d += 0.5 * noise.noise(Vector((x * 23.0 + seed, z * 31.0, 1.7 + seed)))
            y = amp * (0.5 + 0.5 * d)
            # Кромки по X ровные, чтобы соседние торцы сходились без щелей.
            if i in (0, nx):
                y = amp * 0.5
            row.append(bm.verts.new((x, y, z)))
        rows.append(row)
    for j in range(nz):
        for i in range(nx):
            bm.faces.new((rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]))
    bm.normal_update()
    for f in bm.faces:
        f.smooth = True
    return L.bm_to_object(name, bm, mat=mat)


def _crack_path(rnd, x0, z0, heading, length, step=0.035, wobble=0.55):
    """Ломаная трещины: случайное блуждание с инерцией направления."""
    pts = [(x0, z0)]
    ang = heading
    n = max(3, int(length / step))
    for _ in range(n):
        ang += rnd.uniform(-wobble, wobble)
        ang = heading + max(-1.0, min(1.0, ang - heading))
        x, z = pts[-1]
        st = step * rnd.uniform(0.6, 1.3)
        pts.append((x + math.cos(ang) * st, z + math.sin(ang) * st))
    return pts


def _ribbon(name, pts, w0, w1, y, mat, zmin, zmax):
    """Сужающаяся лента вдоль ломаной в плоскости XZ на глубине y."""
    bm = bmesh.new()
    left, right = [], []
    n = len(pts)
    for i, (x, z) in enumerate(pts):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, n - 1)]
        dx, dz = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(dx, dz) or 1.0
        nx_, nz_ = -dz / ln, dx / ln
        t = i / (n - 1)
        w = (w0 + (w1 - w0) * t) * (0.6 + 0.4 * math.sin(t * math.pi + 0.3))
        zc = lambda v: max(zmin, min(zmax, v))
        left.append(bm.verts.new((max(-0.5, min(0.5, x + nx_ * w)), y, zc(z + nz_ * w))))
        right.append(bm.verts.new((max(-0.5, min(0.5, x - nx_ * w)), y, zc(z - nz_ * w))))
    for i in range(n - 1):
        bm.faces.new((left[i], left[i + 1], right[i + 1], right[i]))
    bm.normal_update()
    obj = L.bm_to_object(name, bm, mat=mat)
    # Лицо ленты — к -Y.
    me = obj.data
    if me.polygons and me.polygons[0].normal.y > 0:
        bm2 = bmesh.new()
        bm2.from_mesh(me)
        bmesh.ops.reverse_faces(bm2, faces=bm2.faces)
        bm2.to_mesh(me)
        bm2.free()
    return obj


def _cracks(prefix, m, rnd, x_range, z_range, count, depth_y):
    """Трещины излома: тёмная щель и узкая жилка слабого свечения в
    глубине, с ответвлениями."""
    parts = []
    zmin, zmax = z_range
    for k in range(count):
        x0 = rnd.uniform(*x_range)
        z0 = rnd.uniform(zmin + 0.02, zmax - 0.02)
        heading = rnd.choice([0.0, math.pi]) + rnd.uniform(-0.5, 0.5)
        main = _crack_path(rnd, x0, z0, heading, rnd.uniform(0.35, 0.7))
        branches = [main]
        for _ in range(rnd.randint(1, 3)):
            bx, bz = main[rnd.randint(1, len(main) - 2)]
            branches.append(_crack_path(rnd, bx, bz, rnd.uniform(-math.pi, math.pi), rnd.uniform(0.06, 0.18)))
        for bi, pts in enumerate(branches):
            w = 0.007 if bi == 0 else 0.0045
            parts.append(_ribbon("%sSlit%d_%d" % (prefix, k, bi), pts, w, w * 0.25, depth_y - 0.0008,
                                 m["slit"], zmin, zmax))
            parts.append(_ribbon("%sVein%d_%d" % (prefix, k, bi), pts, w * 0.38, w * 0.08, depth_y - 0.0016,
                                 m["glow"], zmin, zmax))
    return parts


def rift_face(m, seed):
    """Открытый торец половины доски: слои артефакта на линии раскола,
    сколотые и неровные, с трещинами, в глубине которых тлеет свет.
    Плита толщиной ~0.03 вдоль X (одна клетка), лицо — к -Y (к игроку),
    центр по толщине — y = 0. Три варианта рисунка (seed)."""
    rnd = random.Random(101 + seed * 17)
    parts = []
    # Задник: сплошной блок, чтобы между сколами не просвечивало.
    parts.append(L.box("Back", (1.0, 0.018, 0.14), (0, 0.021, 0.01), mat=m["core"]))
    layers = [  # (z0, z1, материал, глубина неровности, сколы кромки)
        (-0.06, -0.035, "wood_dark", 0.004, 0.0),
        (-0.035, -0.03, "brass", 0.001, 0.0),
        (-0.03, 0.04, "core", 0.009, 0.0),
        (0.04, 0.046, "brass_clean", 0.001, 0.0),
        (0.046, 0.08, "cut_bone", 0.006, 0.012),
    ]
    for i, (z0, z1, mk, amp, lip) in enumerate(layers):
        sheet = _rough_sheet("Layer%d" % i, -0.5, 0.5, z0, z1, m[mk], seed * 5 + i, amp,
                             nz=max(2, int((z1 - z0) / 0.008)), lip=lip)
        sheet.location.y = -0.003 * (i % 2)
        L.apply_transform(sheet)
        parts.append(sheet)
    parts += _cracks("C", m, rnd, (-0.45, 0.45), (-0.055, 0.075), 2, -0.004)
    out = L.join(parts, "RiftFace%d" % seed)
    L.smooth(out, 40)
    return out


def rail_end(m):
    """Торец планки на линии раскола: контур профиля, лицо к -X... в игре
    поворачивается к щели. Плита толщиной 0.02 вдоль X, профиль в плоскости YZ."""
    pts = _profile_points()
    plate = L.prism("RailEndPlate", pts, 0.02, mat=m["core"], axis="X")
    L.bevel(plate, 0.003, 1, 30)
    parts = [plate]
    # Латунная окантовка торца и светящаяся трещина.
    ring = L.prism("RailEndRim", pts, 0.006, mat=m["brass"], axis="X")
    inner = [(px * 0.8 + (-0.035) * 0.2, py * 0.8 + (-0.22) * 0.2) for px, py in pts]
    cut = L.prism("RailEndCut", inner, 0.03, mat=m["brass"], axis="X")
    L.boolean(ring, cut)
    ring.location = (-0.011, 0, 0)
    L.apply_transform(ring)
    parts.append(ring)
    # Трещина по излому планки: щель и тлеющая жилка (в плоскости YZ).
    rnd = random.Random(5)
    # Лента строится лицом к -Y; поворот на -90° вокруг Z даёт лицо к -X,
    # а x ленты становится -y планки (наружу).
    for c in _cracks("R", m, rnd, (0.1, 0.28), (-0.03, 0.1), 1, 0.0):
        c.rotation_euler = (0, 0, -math.pi / 2)
        c.location = (-0.0135, 0, 0)
        L.apply_transform(c)
        parts.append(c)
    out = L.join(parts, "RailEnd")
    return out


def build():
    L.reset_scene()
    m = materials()
    col = L.collection("Board")
    objs = []
    for i in range(3):
        objs.append(tile("TileBone%d" % i, bone(i)))
        objs.append(tile("TileStone%d" % i, stone(i)))
    objs.append(rail("RailA", m, "wood"))
    objs.append(rail("RailB", m, "wood2"))
    objs.append(corner(m))
    objs.append(emblem(m))
    for i in range(3):
        objs.append(rift_face(m, i))
    objs.append(rail_end(m))
    # Раскладка для осмотра в Blender (в игре важны только меши).
    for i, o in enumerate(objs):
        o.location = ((i % 6) * 1.3, -(i // 6) * 1.3, 0)
        for c in list(o.users_collection):
            c.objects.unlink(o)
        col.objects.link(o)


def after_bake():
    # В игре детали ставятся по своим началам координат.
    for o in bpy.data.objects:
        if o.type == "MESH":
            o.location = (0, 0, 0)
