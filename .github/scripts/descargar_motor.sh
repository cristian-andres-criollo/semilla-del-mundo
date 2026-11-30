#!/usr/bin/env bash
# Descarga el motor propio «Semilla» (Godot-semilla, basado en Godot 4.7.2) de su
# versión publicada y deja su ruta en $GODOT (en GitHub Actions, en $GITHUB_ENV).
#   bash .github/scripts/descargar_motor.sh              # solo el motor (editor de Linux)
#   bash .github/scripts/descargar_motor.sh plantillas   # y sus plantillas de exportación
#   bash .github/scripts/descargar_motor.sh plantillas editor-windows   # y el editor de Windows ($EDITOR_WINDOWS)
set -euo pipefail

VERSION="${SEMILLA_VERSION:-v4.7.2-semilla.3}"
BASE="https://github.com/cristian-andres-criollo/Godot-semilla/releases/download/$VERSION"
DESTINO="${RUNNER_TEMP:-/tmp}/motor-semilla"

mkdir -p "$DESTINO"
curl -fsSL --retry 3 -o "$DESTINO/editor.zip" "$BASE/semilla-linuxbsd-editor.zip"
unzip -q -o "$DESTINO/editor.zip" -d "$DESTINO"
chmod +x "$DESTINO/semilla.linuxbsd.editor.x86_64"
GODOT="$DESTINO/semilla.linuxbsd.editor.x86_64"
"$GODOT" --headless --version

if [[ " $* " == *" plantillas "* ]]; then
	# El motor busca sus plantillas en su carpeta de datos (semilla, no godot).
	curl -fsSL --retry 3 -o "$DESTINO/plantillas.tpz" "$BASE/semilla-plantillas.tpz"
	unzip -q -o "$DESTINO/plantillas.tpz" -d "$DESTINO/plantillas"
	PLANTILLAS="$HOME/.local/share/semilla/export_templates/$(cat "$DESTINO/plantillas/templates/version.txt")"
	mkdir -p "$PLANTILLAS"
	cp "$DESTINO"/plantillas/templates/* "$PLANTILLAS/"
	ls -la "$PLANTILLAS"
fi

if [[ " $* " == *" editor-windows "* ]]; then
	# El editor del motor para Windows: va en las herramientas para desarrolladores de la app.
	curl -fsSL --retry 3 -o "$DESTINO/editor-windows.zip" "$BASE/semilla-windows-editor.zip"
	unzip -q -o "$DESTINO/editor-windows.zip" -d "$DESTINO/windows"
	EDITOR_WINDOWS="$(ls "$DESTINO"/windows/semilla.windows.editor.*.exe | grep -v console | head -1)"
	echo "Editor de Windows: $EDITOR_WINDOWS"
	[ -n "${GITHUB_ENV:-}" ] && echo "EDITOR_WINDOWS=$EDITOR_WINDOWS" >> "$GITHUB_ENV"
fi

if [ -n "${GITHUB_ENV:-}" ]; then
	echo "GODOT=$GODOT" >> "$GITHUB_ENV"
fi
echo "Motor Semilla $VERSION listo: $GODOT"
