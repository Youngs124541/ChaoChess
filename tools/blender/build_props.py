"""Сборка и экспорт крупных моделей сцены ChaoChess: доска и перчатки.

    # модуль bpy (pip install bpy) или Blender 4.2+:
    python tools/blender/build_props.py [build|export|all] [board gloves]
    blender -b --python tools/blender/build_props.py -- all board

Тот же порядок, что у предметов (build_items.py): build строит модель
скриптом в редактируемый исходник art/<имя>/<имя>.blend, export запекает
процедурные материалы в текстуры art/<имя>/textures/ и пишет игровой
assets/<имя>/<имя>.glb. Модуль модели — tools/blender/props/<имя>.py
с функцией build() и словарём BAKE {объект: размер текстуры}.
"""

import importlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "props"))

import bpy  # noqa: E402

import item_lib as L  # noqa: E402

PROPS = ["board", "gloves"]


def _paths(name):
    L.ART_DIR = os.path.join(L.ROOT, "art")
    L.EXPORT_DIR = os.path.join(L.ROOT, "assets", name)


def build(name):
    _paths(name)
    mod = importlib.import_module(name)
    mod.build()
    path = L.save_blend(name)
    print("built", path)


def export(name):
    _paths(name)
    mod = importlib.import_module(name)
    bpy.ops.wm.open_mainfile(filepath=L.blend_path(name))
    tex_dir = os.path.join(L.ART_DIR, name, "textures")
    baked = {}
    for obj_name, size in mod.BAKE.items():
        obj = bpy.data.objects[obj_name]
        baked[obj_name] = L.bake_object(obj, size, tex_dir, **getattr(mod, "BAKE_ARGS", {}).get(obj_name, {}))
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
    # Godot извлекает текстуры glb рядом и не перезаписывает их при
    # повторном импорте: старые копии удаляем, иначе новые запечки не дойдут.
    import glob
    for stale in glob.glob(os.path.join(L.EXPORT_DIR, name + "_*.jpg*")):
        os.remove(stale)
    bpy.ops.export_scene.gltf(
        filepath=out, export_format="GLB", export_yup=True, export_apply=True,
        export_image_format="JPEG", export_jpeg_quality=90, export_materials="EXPORT",
        export_extras=True, use_selection=False, **getattr(mod, "EXPORT_ARGS", {}))
    print("exported", out)


def main():
    args = L.cli_args()
    mode = "all"
    if args and args[0] in ("build", "export", "all"):
        mode = args.pop(0)
    names = args or PROPS
    for n in names:
        if mode in ("build", "all"):
            build(n)
        if mode in ("export", "all"):
            export(n)


if __name__ == "__main__":
    main()
