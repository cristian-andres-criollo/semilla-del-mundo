#!/usr/bin/env bash
# Quita «Semilla del Mundo» (la instalada con instalar.sh). Tus mundos, personajes
# y certificados (en ~/.local/share/semilla) no se borran.
set -euo pipefail

DATOS="${XDG_DATA_HOME:-$HOME/.local/share}"
rm -f "$DATOS/applications/semilla-del-mundo.desktop" \
	"$DATOS/icons/hicolor/256x256/apps/semilla-del-mundo.png" \
	"$HOME/.local/bin/semilla-del-mundo" \
	"$DATOS/applications/semilla-editor.desktop" "$HOME/.local/bin/semilla-editor"
rm -rf "$DATOS/semilla-del-mundo"
echo "Semilla del Mundo desinstalada. Tus mundos y personajes siguen en $DATOS/semilla (y tu proyecto, en ~/Semilla/Proyecto)."
