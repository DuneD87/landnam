#!/usr/bin/env bash
# Del .blend de una mascota (AnimalCompanion) al juego, de una vez: GLB y texturas (export_pet_blend.py),
# importación de Godot y modelo + clips (import_pack_model.gd), con los clips en el sitio (--in_place).
#   tools/fauna/import_pet.sh <mascota.blend> <rig> <prefix>
#   tools/fauna/import_pet.sh "/home/drive/Documents/Codex/2026-11-29/be/outputs/Perro - Rig y doce animaciones.blend" "Perro · rig" nuca
# Deja models/_pack/<prefix>/<prefix>.glb (fuera de git), models/animals/<prefix>/<prefix>.scn,
# <prefix>_anims.res y las texturas. Los clips en bucle: LOOPS (comodines sobre el nombre del clip).
set -euo pipefail
BLEND="$1"
RIG="$2"
PREFIX="$3"
ROOT_BONE="${ROOT_BONE:-Raíz}"
LOOPS="${LOOPS:-sit*,idle*,walk*,trot*,gallop*,run*,swim*,eat*,sniff*,pant*,lie*,sleep*,down_idle*,carry*,growl*,bark_idle*}"
BLENDER="${BLENDER:-$HOME/tools/blender-5.2.3-linux-x64/blender}"
GODOT="${GODOT:-/home/drive/godot-build/godot/bin/godot.linuxbsd.editor.x86_64}"
cd "$(dirname "$0")/../.."
timeout 900 "$BLENDER" -b "$BLEND" --factory-startup -P tools/fauna/export_pet_blend.py -- \
	--rig="$RIG" --out="models/_pack/$PREFIX/$PREFIX.glb" --textures="models/animals/$PREFIX" --prefix="$PREFIX" \
	| grep -E "^(CLIP|COLOR|BAKED|IMAGE|EXPORTED)|Error|Traceback"
timeout 600 "$GODOT" --headless --editor --quit --path . >/dev/null 2>&1 || true
timeout 300 "$GODOT" --headless --path . --script res://tools/fauna/import_pack_model.gd -- \
	--source="res://models/_pack/$PREFIX/$PREFIX.glb" --out="res://models/animals/$PREFIX/$PREFIX.scn" \
	--anims="res://models/animals/$PREFIX/${PREFIX}_anims.res" --loop="$LOOPS" --in_place="$ROOT_BONE" \
	2>&1 | grep -E "clips|modelo|ERROR|SCRIPT"
