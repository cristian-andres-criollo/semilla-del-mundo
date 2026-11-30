#!/usr/bin/env bash
# Instala «Semilla del Mundo» para este usuario (sin permisos de administrador):
# el programa en ~/.local/share/semilla-del-mundo y la app en el menú.
# Para quitarla: ./desinstalar.sh
set -euo pipefail

AQUI="$(dirname "$(readlink -f "$0")")"
DATOS="${XDG_DATA_HOME:-$HOME/.local/share}"
DESTINO="$DATOS/semilla-del-mundo"

mkdir -p "$DESTINO" "$DATOS/applications" "$DATOS/icons/hicolor/256x256/apps" "$HOME/.local/bin"
cp "$AQUI/semilla.x86_64" "$AQUI/semilla-cardinal" "$AQUI/semilla-nexus" "$DESTINO/"
cp "$AQUI/README.md" "$DESTINO/" 2>/dev/null || true
cp "$AQUI/desinstalar.sh" "$DESTINO/"
chmod 755 "$DESTINO/"semilla* "$DESTINO/desinstalar.sh"
cp "$AQUI/icono.png" "$DATOS/icons/hicolor/256x256/apps/semilla-del-mundo.png"
ln -sf "$DESTINO/semilla.x86_64" "$HOME/.local/bin/semilla-del-mundo"
sed "s|^Exec=.*|Exec=\"$DESTINO/semilla.x86_64\" %U|" "$AQUI/semilla-del-mundo.desktop" \
	>"$DATOS/applications/semilla-del-mundo.desktop"
# Herramientas para desarrolladores (si vienen en el paquete).
if [ -d "$AQUI/desarrollo" ]; then
	rm -rf "$DESTINO/desarrollo"
	cp -R "$AQUI/desarrollo" "$DESTINO/"
	ln -sf "$DESTINO/desarrollo/semilla-editor" "$HOME/.local/bin/semilla-editor"
	sed "s|^Exec=.*|Exec=\"$DESTINO/desarrollo/semilla-editor\"|" "$AQUI/semilla-editor.desktop" \
		>"$DATOS/applications/semilla-editor.desktop"
	echo "Incluye el «Editor de la Semilla» (desarrolladores): el proyecto se copia a ~/Semilla/Proyecto al abrirlo."
fi
command -v update-desktop-database >/dev/null && update-desktop-database "$DATOS/applications" >/dev/null 2>&1 || true
echo "Semilla del Mundo instalada en $DESTINO."
echo "Ábrela desde el menú de aplicaciones (o con: semilla-del-mundo)."
