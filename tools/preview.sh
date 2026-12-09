#!/bin/sh
# Крупный план модели вне игры (Xvfb):
#   tools/preview.sh out.png --scene=res://assets/items/hammer.glb --yaw=30 --pitch=-25 [--dist=2]
#   tools/preview.sh out.png --glove=left --kind=0 --roll=0.3     # перчатка с предметом
cd "$(dirname "$0")/.." && out="$1" && shift && xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --resolution 900x700 \
  -s res://tools/godot/item_preview.gd -- --out="$out" "$@" 2>&1 | grep -E "saved|SCRIPT ERROR|ERROR: .*res://"
