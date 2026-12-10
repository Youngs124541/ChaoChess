"""Общие помощники для моделей предметов ChaoChess (Blender 4.2+ / 5.x).

Модель строится скриптом в «исходный» .blend с процедурными материалами
(их можно править в Blender). Экспорт запекает процедурные материалы в
текстуры (цвет с затенением, ORM, нормали, свечение) и пишет .glb для Godot.

Единицы: 1 м Blender = 1 клетка доски в игре. Ось Z Blender — вверх
(в Godot это +Y), -Y Blender — к игроку (в Godot это +Z).
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ART_DIR = os.path.join(ROOT, "art", "items")
EXPORT_DIR = os.path.join(ROOT, "assets", "items")


# ---------------------------------------------------------------- сцена

def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    return scene


def collection(name):
    col = bpy.data.collections.get(name)
    if col is None:
        col = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(col)
    return col


def link(obj, col=None):
    (col or bpy.context.scene.collection).objects.link(obj)
    return obj


def activate(obj):
    bpy.context.view_layer.update()
    for o in list(bpy.context.view_layer.objects):
        if o is not None:
            o.select_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def new_object(name, mesh, col=None):
    obj = bpy.data.objects.new(name, mesh)
    return link(obj, col)


def empty(name, loc=(0, 0, 0), col=None, parent=None, size=0.05):
    e = bpy.data.objects.new(name, None)
    e.empty_display_type = "ARROWS"
    e.empty_display_size = size
    e.location = loc
    link(e, col)
    if parent is not None:
        e.parent = parent
    return e


# ---------------------------------------------------------------- геометрия

def bm_to_object(name, bm, col=None, mat=None):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = new_object(name, me, col)
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def lathe(name, profile, segments=48, col=None, mat=None, phase=0.0):
    """Тело вращения вокруг Z. profile — [(r, z), ...] снизу вверх.
    Точки с r=0 на концах закрываются плоскими крышками (без вырожденных
    граней — булевы операции требуют замкнутую сетку)."""
    cap_lo = profile[0][0] < 1e-6
    cap_hi = profile[-1][0] < 1e-6
    prof = [p for p in profile if p[0] >= 1e-6]
    bm = bmesh.new()
    rings = []
    for i in range(segments):
        a = 2 * math.pi * i / segments + phase
        rings.append([bm.verts.new((r * math.cos(a), r * math.sin(a), z)) for r, z in prof])
    for i in range(segments):
        a, b = rings[i], rings[(i + 1) % segments]
        for k in range(len(prof) - 1):
            bm.faces.new((a[k], b[k], b[k + 1], a[k + 1]))
    if cap_lo:
        bm.faces.new([rings[i][0] for i in range(segments)])
    if cap_hi:
        bm.faces.new([rings[i][-1] for i in range(segments)])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm_to_object(name, bm, col, mat)


def prism(name, points2d, depth, col=None, mat=None, axis="Z"):
    """Призма из многоугольника points2d (против часовой) толщиной depth."""
    bm = bmesh.new()
    vs = [bm.verts.new((x, y, -depth / 2)) for x, y in points2d]
    face = bm.faces.new(vs)
    ext = bmesh.ops.extrude_face_region(bm, geom=[face])
    top = [e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=top, vec=(0, 0, depth))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    obj = bm_to_object(name, bm, col, mat)
    if axis == "X":
        obj.rotation_euler = (0, math.pi / 2, 0)
    elif axis == "Y":
        obj.rotation_euler = (math.pi / 2, 0, 0)
    apply_transform(obj)
    return obj


def box(name, size, loc=(0, 0, 0), col=None, mat=None):
    """Брусок с центром в loc; начало координат объекта — в центре, поэтому
    rotation_euler поворачивает брусок на месте."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    obj = bm_to_object(name, bm, col, mat)
    obj.location = loc
    return obj


def cylinder(name, r1, r2, depth, segments=32, loc=(0, 0, 0), col=None, mat=None, cap=True):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=cap, cap_tris=False, segments=segments,
                          radius1=r1, radius2=r2, depth=depth)
    obj = bm_to_object(name, bm, col, mat)
    obj.location = loc
    return obj


def torus(name, major, minor, major_seg=32, minor_seg=12, col=None, mat=None,
          sx=1.0, sy=1.0, arc=(0.0, 2 * math.pi)):
    """Тор (или дуга тора) в плоскости XY; sx/sy вытягивают в овал."""
    bm = bmesh.new()
    full = abs(arc[1] - arc[0] - 2 * math.pi) < 1e-6
    count = major_seg if full else major_seg + 1
    rings = []
    for i in range(count):
        a = arc[0] + (arc[1] - arc[0]) * i / major_seg
        c = Vector((major * math.cos(a) * sx, major * math.sin(a) * sy, 0))
        # Нормаль к оси звена в плоскости XY для овала.
        n = Vector((math.cos(a) * sy, math.sin(a) * sx, 0)).normalized()
        ring = []
        for j in range(minor_seg):
            b = 2 * math.pi * j / minor_seg
            p = c + n * (minor * math.cos(b)) + Vector((0, 0, minor * math.sin(b)))
            ring.append(bm.verts.new(p))
        rings.append(ring)
    segs = count if full else count - 1
    for i in range(segs):
        a, b = rings[i], rings[(i + 1) % count]
        for j in range(minor_seg):
            bm.faces.new((a[j], b[j], b[(j + 1) % minor_seg], a[(j + 1) % minor_seg]))
    if not full:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm_to_object(name, bm, col, mat)


def apply_transform(obj):
    activate(obj)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def apply_modifiers(obj):
    activate(obj)
    for m in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def bevel(obj, width, segments=2, angle=50.0, apply=True):
    m = obj.modifiers.new("Bevel", "BEVEL")
    m.width = width
    m.segments = segments
    m.limit_method = "ANGLE"
    m.angle_limit = math.radians(angle)
    m.harden_normals = False
    if apply:
        apply_modifiers(obj)
    return m


def subdivide(obj, levels=1, apply=True):
    m = obj.modifiers.new("Subsurf", "SUBSURF")
    m.levels = levels
    m.render_levels = levels
    if apply:
        apply_modifiers(obj)


def boolean(obj, cutter, op="DIFFERENCE", keep=False):
    m = obj.modifiers.new("Bool_" + cutter.name, "BOOLEAN")
    m.operation = op
    m.object = cutter
    m.solver = "EXACT"
    apply_modifiers(obj)
    if not keep:
        bpy.data.objects.remove(cutter, do_unlink=True)


def join(objs, name):
    activate(objs[0])
    for o in objs:
        o.select_set(True)
    bpy.ops.object.join()
    out = bpy.context.view_layer.objects.active
    bpy.ops.object.material_slot_remove_unused()
    out.name = name
    out.data.name = name
    return out


def smooth(obj, angle=35.0):
    activate(obj)
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(angle))


def displace_noise(obj, strength, scale=0.2, seed=0):
    """Неровность поверхности: камень, кованый металл."""
    tex = bpy.data.textures.new(obj.name + "_dispnoise", "CLOUDS")
    tex.noise_scale = scale
    tex.noise_depth = 2
    m = obj.modifiers.new("Displace", "DISPLACE")
    m.texture = tex
    m.strength = strength
    m.mid_level = 0.5
    m.texture_coords = "OBJECT"
    apply_modifiers(obj)
    bpy.data.textures.remove(tex)


# ---------------------------------------------------------------- материалы

def _node(nt, kind, loc, **inputs):
    n = nt.nodes.new(kind)
    n.location = loc
    for k, v in inputs.items():
        n.inputs[k].default_value = v
    return n


def material(name, base, rough, metal=0.0, *, noise_amount=0.25, noise_scale=18.0,
             edge_wear=0.0, edge_color=None, bump=0.15, bump_scale=60.0,
             emission=None, emission_strength=0.0, grain=None, soot=None):
    """Процедурный материал: основной цвет с шумом, износ кромок
    (Pointiness), рельеф шумом, необязательные древесные волокна, копоть
    и свечение. Все параметры видны и правятся в редакторе узлов."""
    mat = bpy.data.materials.get(name)
    if mat is not None:
        return mat
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = _node(nt, "ShaderNodeOutputMaterial", (900, 0))
    bsdf = _node(nt, "ShaderNodeBsdfPrincipled", (600, 0))
    bsdf.inputs["Metallic"].default_value = metal
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    coord = _node(nt, "ShaderNodeTexCoord", (-1200, 0))

    # Цвет: основной тон, слегка пятнистый.
    noise = _node(nt, "ShaderNodeTexNoise", (-900, 200), Scale=noise_scale, Detail=6.0, Roughness=0.6)
    nt.links.new(coord.outputs["Object"], noise.inputs["Vector"])
    dark = [c * (1 - noise_amount) for c in base[:3]] + [1]
    light = [min(1.0, c * (1 + noise_amount)) for c in base[:3]] + [1]
    ramp = _node(nt, "ShaderNodeValToRGB", (-650, 200))
    ramp.color_ramp.elements[0].color = dark
    ramp.color_ramp.elements[1].color = light
    nt.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    color = ramp.outputs["Color"]

    if grain is not None:
        # Древесные волокна вдоль оси grain ("X"/"Y"/"Z").
        wave = _node(nt, "ShaderNodeTexWave", (-900, 450), Scale=grain.get("scale", 6.0),
                     Distortion=grain.get("distortion", 8.0), Detail=4.0)
        wave.wave_type = "RINGS"
        wave.rings_direction = grain.get("axis", "Z")
        nt.links.new(coord.outputs["Object"], wave.inputs["Vector"])
        mix = _node(nt, "ShaderNodeMix", (-400, 300))
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs["Factor"].default_value = grain.get("strength", 0.45)
        nt.links.new(wave.outputs["Fac"], mix.inputs[7])
        nt.links.new(color, mix.inputs[6])
        color = mix.outputs[2]

    if edge_wear > 0.0:
        # Потёртые кромки светлее: Pointiness запекается Cycles.
        geo = _node(nt, "ShaderNodeNewGeometry", (-900, -250))
        er = _node(nt, "ShaderNodeValToRGB", (-650, -250))
        er.color_ramp.elements[0].position = 0.5
        er.color_ramp.elements[1].position = 0.58
        en = _node(nt, "ShaderNodeTexNoise", (-900, -450), Scale=40.0, Detail=3.0)
        nt.links.new(coord.outputs["Object"], en.inputs["Vector"])
        mul = _node(nt, "ShaderNodeMath", (-450, -300))
        mul.operation = "MULTIPLY"
        nt.links.new(geo.outputs["Pointiness"], er.inputs["Fac"])
        nt.links.new(er.outputs["Color"], mul.inputs[0])
        nt.links.new(en.outputs["Fac"], mul.inputs[1])
        mul2 = _node(nt, "ShaderNodeMath", (-300, -300))
        mul2.operation = "MULTIPLY"
        mul2.inputs[1].default_value = edge_wear * 2.0
        mul2.use_clamp = True
        nt.links.new(mul.outputs[0], mul2.inputs[0])
        mix = _node(nt, "ShaderNodeMix", (-150, 150))
        mix.data_type = "RGBA"
        nt.links.new(mul2.outputs[0], mix.inputs["Factor"])
        nt.links.new(color, mix.inputs[6])
        mix.inputs[7].default_value = list(edge_color or [min(1, c * 2.4 + 0.08) for c in base[:3]]) + [1]
        color = mix.outputs[2]
        # Потёртые кромки глаже.
        rmix = _node(nt, "ShaderNodeMapRange", (300, -300))
        rmix.inputs["To Min"].default_value = rough
        rmix.inputs["To Max"].default_value = max(0.15, rough - 0.25)
        nt.links.new(mul2.outputs[0], rmix.inputs["Value"])
        nt.links.new(rmix.outputs["Result"], bsdf.inputs["Roughness"])
    else:
        rr = _node(nt, "ShaderNodeMapRange", (300, -300))
        rr.inputs["To Min"].default_value = rough - 0.08
        rr.inputs["To Max"].default_value = rough + 0.08
        nt.links.new(noise.outputs["Fac"], rr.inputs["Value"])
        nt.links.new(rr.outputs["Result"], bsdf.inputs["Roughness"])

    if soot is not None:
        # Копоть: чем ниже и ближе к центру чаши, тем темнее; пятна шумом.
        sep = _node(nt, "ShaderNodeSeparateXYZ", (-900, 700))
        nt.links.new(coord.outputs["Object"], sep.inputs["Vector"])
        length = _node(nt, "ShaderNodeVectorMath", (-900, 900))
        length.operation = "LENGTH"
        comb = _node(nt, "ShaderNodeCombineXYZ", (-1050, 900))
        nt.links.new(sep.outputs["X"], comb.inputs["X"])
        nt.links.new(sep.outputs["Y"], comb.inputs["Y"])
        nt.links.new(comb.outputs["Vector"], length.inputs[0])
        rmask = _node(nt, "ShaderNodeMapRange", (-650, 900))
        rmask.inputs["From Min"].default_value = soot["radius"]
        rmask.inputs["From Max"].default_value = soot["radius"] * 0.35
        nt.links.new(length.outputs["Value"], rmask.inputs["Value"])
        zmask = _node(nt, "ShaderNodeMapRange", (-650, 700))
        zmask.inputs["From Min"].default_value = soot["top"]
        zmask.inputs["From Max"].default_value = soot["bottom"]
        nt.links.new(sep.outputs["Z"], zmask.inputs["Value"])
        sn = _node(nt, "ShaderNodeTexNoise", (-650, 500), Scale=9.0, Detail=8.0, Roughness=0.7)
        nt.links.new(coord.outputs["Object"], sn.inputs["Vector"])
        m1 = _node(nt, "ShaderNodeMath", (-450, 800))
        m1.operation = "MULTIPLY"
        nt.links.new(rmask.outputs["Result"], m1.inputs[0])
        nt.links.new(zmask.outputs["Result"], m1.inputs[1])
        m2 = _node(nt, "ShaderNodeMath", (-300, 700))
        m2.operation = "MULTIPLY_ADD"
        nt.links.new(m1.outputs[0], m2.inputs[0])
        nt.links.new(sn.outputs["Fac"], m2.inputs[1])
        m2.inputs[2].default_value = 0.0
        m3 = _node(nt, "ShaderNodeMath", (-150, 700))
        m3.operation = "MULTIPLY"
        m3.use_clamp = True
        m3.inputs[1].default_value = soot.get("strength", 3.0)
        nt.links.new(m2.outputs[0], m3.inputs[0])
        mix = _node(nt, "ShaderNodeMix", (100, 400))
        mix.data_type = "RGBA"
        nt.links.new(m3.outputs[0], mix.inputs["Factor"])
        nt.links.new(color, mix.inputs[6])
        mix.inputs[7].default_value = (0.006, 0.005, 0.0045, 1)
        color = mix.outputs[2]

    nt.links.new(color, bsdf.inputs["Base Color"])

    if bump > 0.0:
        bn = _node(nt, "ShaderNodeTexNoise", (-650, -700), Scale=bump_scale, Detail=8.0, Roughness=0.65)
        nt.links.new(coord.outputs["Object"], bn.inputs["Vector"])
        b = _node(nt, "ShaderNodeBump", (300, -600), Strength=bump, Distance=0.002)
        nt.links.new(bn.outputs["Fac"], b.inputs["Height"])
        nt.links.new(b.outputs["Normal"], bsdf.inputs["Normal"])

    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = list(emission) + [1]
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    mat["chaochess_metal"] = metal
    return mat


def add_material(obj, mat):
    obj.data.materials.append(mat)
    return len(obj.data.materials) - 1


def set_material(obj, mat):
    obj.data.materials.clear()
    obj.data.materials.append(mat)


# ---------------------------------------------------------------- UV и запекание

def unwrap(obj, margin=0.015):
    activate(obj)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=margin,
                             area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=margin, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")


def _image(name, size, non_color=False):
    img = bpy.data.images.get(name)
    if img is not None:
        bpy.data.images.remove(img)
    img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=False)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    return img


def _set_bake_target(obj, img):
    for slot in obj.material_slots:
        nt = slot.material.node_tree
        n = nt.nodes.get("__bake__") or nt.nodes.new("ShaderNodeTexImage")
        n.name = "__bake__"
        n.image = img
        n.location = (900, 400)
        for o in nt.nodes:
            o.select = False
        n.select = True
        nt.nodes.active = n


def _clear_bake_target(obj):
    for slot in obj.material_slots:
        nt = slot.material.node_tree
        n = nt.nodes.get("__bake__")
        if n is not None:
            nt.nodes.remove(n)


def _swap_to_value_emission(obj, key, default):
    """Временно выводит из каждого материала константу key (metal) как
    излучение — так запекается карта металличности."""
    saved = []
    for slot in obj.material_slots:
        mat = slot.material
        nt = mat.node_tree
        out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
        old = out.inputs["Surface"].links[0].from_socket if out.inputs["Surface"].links else None
        em = nt.nodes.new("ShaderNodeEmission")
        em.name = "__val__"
        v = float(mat.get(key, default))
        em.inputs["Color"].default_value = (v, v, v, 1)
        em.inputs["Strength"].default_value = 1.0
        nt.links.new(em.outputs["Emission"], out.inputs["Surface"])
        saved.append((nt, out, old, em))
    return saved


def _restore(saved):
    for nt, out, old, em in saved:
        nt.nodes.remove(em)
        if old is not None:
            nt.links.new(old, out.inputs["Surface"])


def _bake(obj, kind, img, samples=8, pass_filter=None):
    _set_bake_target(obj, img)
    scene = bpy.context.scene
    scene.cycles.samples = samples
    activate(obj)
    kwargs = dict(type=kind, margin=6, use_clear=True)
    if pass_filter:
        kwargs["pass_filter"] = pass_filter
    bpy.ops.object.bake(**kwargs)
    _clear_bake_target(obj)


def _pixels(img):
    import numpy as np
    a = np.empty(len(img.pixels), dtype=np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(img.size[1], img.size[0], 4)


def _put(img, arr):
    img.pixels.foreach_set(arr.astype("float32").ravel())
    img.update()


def _dilate(arrays, mask, steps=16):
    """Растягивает края UV-островов в пустой фон, чтобы фильтрация и
    мип-уровни не подмешивали чёрный на швах (тёмные полосы на пальцах)."""
    import numpy as np
    mask = mask.copy()
    for _ in range(steps):
        if mask.all():
            break
        acc = [np.zeros_like(a) for a in arrays]
        cnt = np.zeros(mask.shape, dtype=np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
            m = np.roll(np.roll(mask, dy, 0), dx, 1).astype(np.float32)
            cnt += m
            for i, a in enumerate(arrays):
                acc[i] += np.roll(np.roll(a, dy, 0), dx, 1) * m[..., None]
        grow = (~mask) & (cnt > 0)
        for i, a in enumerate(arrays):
            a[grow] = acc[i][grow] / cnt[grow][:, None]
        mask |= grow
    return arrays


def bake_object(obj, size, out_dir, ao_strength=0.55, presence=0.42):
    """Запекает материалы объекта в albedo (с AO), ORM, нормали и, если
    есть, свечение. Возвращает новый материал для glTF."""
    import numpy as np
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.bake.use_selected_to_active = False
    unwrap(obj)
    base = obj.name
    albedo = _image(base + "_albedo", size)
    ao = _image(base + "_ao", size, True)
    rough = _image(base + "_rough", size, True)
    metal = _image(base + "_metal", size, True)
    normal = _image(base + "_normal", size, True)
    _bake(obj, "DIFFUSE", albedo, 4, {"COLOR"})
    _bake(obj, "AO", ao, 48)
    _bake(obj, "ROUGHNESS", rough, 4)
    _bake(obj, "NORMAL", normal, 4)
    saved = _swap_to_value_emission(obj, "chaochess_metal", 0.0)
    _bake(obj, "EMIT", metal, 1)
    _restore(saved)
    emit = _image(base + "_emit", size)
    has_emission = any(
        n.type == "BSDF_PRINCIPLED" and n.inputs["Emission Strength"].default_value > 0.0
        for s in obj.material_slots for n in s.material.node_tree.nodes)
    if has_emission:
        _bake(obj, "EMIT", emit, 1)
    a = _pixels(albedo)
    o = _pixels(ao)
    # Покрытие островов: и цвет, и AO запеклись (фон остаётся нулём).
    covered = (a[..., :3].max(axis=2) > 0.0) & (o[..., 0] > 0.0)
    occl = 1.0 - ao_strength * (1.0 - o[..., :1])
    a[..., :3] = a[..., :3] * occl
    _put(albedo, a)
    r = _pixels(rough)
    m = _pixels(metal)
    orm = _image(base + "_orm", size, True)
    arr = np.ones_like(r)
    arr[..., 0] = o[..., 0]
    arr[..., 1] = r[..., 0]
    arr[..., 2] = m[..., 0]
    _put(orm, arr)
    # «Присутствие»: слабое собственное свечение цветом поверхности, чтобы
    # тёмный предмет не терялся на тёмном столе; плюс свечение знаков.
    e = _pixels(emit) if has_emission else np.zeros_like(a)
    e[..., :3] = np.clip(e[..., :3] + a[..., :3] * presence, 0.0, 1.0)
    e[..., 3] = 1.0
    nrm = _pixels(normal)
    alb, orm_a = _pixels(albedo), _pixels(orm)
    alb, orm_a, nrm, e = _dilate([alb, orm_a, nrm, e], covered)
    for img, arr2 in ((albedo, alb), (orm, orm_a), (normal, nrm), (emit, e)):
        arr2[..., 3] = 1.0
        _put(img, arr2)

    os.makedirs(out_dir, exist_ok=True)
    images = {"albedo": albedo, "orm": orm, "normal": normal, "emit": emit}
    for key, img in images.items():
        img.filepath_raw = os.path.join(out_dir, "%s_%s.png" % (base, key))
        img.file_format = "PNG"
        img.save()

    mat = bpy.data.materials.new(base + "_baked")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    t_alb = nt.nodes.new("ShaderNodeTexImage")
    t_alb.image = albedo
    nt.links.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])
    t_orm = nt.nodes.new("ShaderNodeTexImage")
    t_orm.image = orm
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(t_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    t_n = nt.nodes.new("ShaderNodeTexImage")
    t_n.image = normal
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(t_n.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    t_e = nt.nodes.new("ShaderNodeTexImage")
    t_e.image = emit
    nt.links.new(t_e.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 1.0
    return mat


# ---------------------------------------------------------------- запуск

def cli_args():
    argv = sys.argv
    return argv[argv.index("--") + 1:] if "--" in argv else argv[1:]


def blend_path(name):
    return os.path.join(ART_DIR, name, name + ".blend")


def save_blend(name):
    path = blend_path(name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=path, compress=True)
    return path
