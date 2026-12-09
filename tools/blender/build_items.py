"""Сборка и экспорт моделей предметов ChaoChess.

    # модуль bpy (pip install bpy) или Blender 4.2+:
    python tools/blender/build_items.py [build|export|all] [hammer ashtray cuffs]
    blender -b --python tools/blender/build_items.py -- all hammer

build  — строит модель скриптом и сохраняет редактируемый исходник
         art/items/<имя>/<имя>.blend (процедурные материалы, точки хвата).
export — открывает .blend (в том числе правленный вручную), запекает
         материалы в текстуры art/items/<имя>/textures/ и пишет игровой
         assets/items/<имя>.glb.
all    — build, затем export (по умолчанию).

Новый предмет: модуль tools/blender/items/<имя>.py с функцией build(),
возвращающей объекты для запекания, и словарём BAKE {объект: размер
текстуры}; затем запись в scripts/scene/item_catalog.gd (см. docs/ITEMS.md).
"""

import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "items"))

import bpy  # noqa: E402

import item_lib as L  # noqa: E402

ITEMS = ["hammer", "ashtray", "cuffs"]


def build(name):
    mod = importlib.import_module(name)
    mod.build()
    path = L.save_blend(name)
    print("built", path)


def export(name):
    mod = importlib.import_module(name)
    bpy.ops.wm.open_mainfile(filepath=L.blend_path(name))
    tex_dir = os.path.join(L.ART_DIR, name, "textures")
    baked = {}
    for obj_name, size in mod.BAKE.items():
        obj = bpy.data.objects[obj_name]
        baked[obj_name] = L.bake_object(obj, size, tex_dir)
    # Связанные копии (вторая дужка, звенья) получают тот же материал.
    for obj in bpy.data.objects:
        if obj.type != "MESH":
            continue
        src = obj.get("bake_from", obj.name)
        if src in baked:
            obj.data.materials.clear()
            obj.data.materials.append(baked[src])
    if hasattr(mod, "after_bake"):
        mod.after_bake()
    os.makedirs(L.EXPORT_DIR, exist_ok=True)
    out = os.path.join(L.EXPORT_DIR, name + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=out, export_format="GLB", export_yup=True, export_apply=True,
        export_image_format="JPEG", export_jpeg_quality=90, export_materials="EXPORT",
        export_extras=True, use_selection=False)
    print("exported", out)


def main():
    args = L.cli_args()
    mode = "all"
    if args and args[0] in ("build", "export", "all"):
        mode = args.pop(0)
    names = args or ITEMS
    for n in names:
        if mode in ("build", "all"):
            build(n)
        if mode in ("export", "all"):
            export(n)


if __name__ == "__main__":
    main()
