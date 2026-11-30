#!/usr/bin/env bash
# Empaqueta «Semilla del Mundo» para Linux como app de escritorio (sin herramientas
# descargadas: solo dpkg-deb y tar):
#   - semilla-del-mundo_<versión>_amd64.deb (Ubuntu, Debian, Mint...): se instala con
#     doble clic o «sudo apt install ./semilla-del-mundo_*.deb»; aparece en el menú.
#   - semilla-del-mundo-linux.tar.gz: cualquier Linux; dentro, «./instalar.sh» la
#     añade al menú sin permisos de administrador.
# Uso: bash empaquetar/linux/empaquetar.sh <carpeta con semilla.x86_64 y los servidores> <versión> <salida>
# Con EDITOR=<editor del motor> y PROYECTO=<proyecto del juego> incluye las herramientas
# para desarrolladores («Editor de la Semilla» en el menú).
set -euo pipefail

ORIGEN="$(readlink -f "$1")"
VERSION="$2"
SALIDA="$(readlink -f "$3")"
AQUI="$(dirname "$(readlink -f "$0")")"
ICONO="$AQUI/../icono-256.png"
TMP="$(mktemp -d)"
mkdir -p "$SALIDA"
for f in semilla.x86_64 semilla-cardinal semilla-nexus; do
	test -x "$ORIGEN/$f" || { echo "Falta $ORIGEN/$f"; exit 1; }
done

# Herramientas para desarrolladores: el editor del motor, el proyecto y su lanzador.
desarrollo() {  # desarrollo <carpeta destino>
	[ -n "${EDITOR:-}" ] && [ -n "${PROYECTO:-}" ] || return 0
	mkdir -p "$1/proyecto"
	cp "$EDITOR" "$1/semilla-editor.x86_64"
	cp -R "$PROYECTO/." "$1/proyecto/"
	cp "$AQUI/semilla-editor" "$1/"
	chmod 755 "$1/semilla-editor.x86_64" "$1/semilla-editor"
}

# --- .deb ---------------------------------------------------------------------------
raiz="$TMP/deb"
mkdir -p "$raiz/DEBIAN" "$raiz/opt/semilla-del-mundo" "$raiz/usr/bin" "$raiz/usr/share/applications" \
	"$raiz/usr/share/icons/hicolor/256x256/apps"
cp "$ORIGEN/semilla.x86_64" "$ORIGEN/semilla-cardinal" "$ORIGEN/semilla-nexus" "$raiz/opt/semilla-del-mundo/"
cp "$ORIGEN/README.md" "$raiz/opt/semilla-del-mundo/" 2>/dev/null || true
ln -s /opt/semilla-del-mundo/semilla.x86_64 "$raiz/usr/bin/semilla-del-mundo"
cp "$AQUI/semilla-del-mundo.desktop" "$raiz/usr/share/applications/"
if [ -n "${EDITOR:-}" ]; then
	desarrollo "$raiz/opt/semilla-del-mundo/desarrollo"
	ln -s /opt/semilla-del-mundo/desarrollo/semilla-editor "$raiz/usr/bin/semilla-editor"
	cp "$AQUI/semilla-editor.desktop" "$raiz/usr/share/applications/"
fi
cp "$ICONO" "$raiz/usr/share/icons/hicolor/256x256/apps/semilla-del-mundo.png"
tamano=$(du -sk "$raiz/opt" | cut -f1)
cat >"$raiz/DEBIAN/control" <<EOF
Package: semilla-del-mundo
Version: $VERSION
Section: games
Priority: optional
Architecture: amd64
Installed-Size: $tamano
Depends: libc6, libgl1, libx11-6
Maintainer: Semilla del Mundo <semilla@localhost>
Description: Crea tus propios mundos multijugador, juega y publícalos
 Inspirada en «La Semilla» de Sword Art Online: un motor para crear mundos
 multijugador con su servidor autónomo (Cardinal), editor de mundos, avatares
 VRM, realidad virtual y Semillas conectadas entre sí.
EOF
chmod -R u=rwX,go=rX "$raiz"
chmod 755 "$raiz/opt/semilla-del-mundo/"semilla*
dpkg-deb --root-owner-group --build "$raiz" "$SALIDA/semilla-del-mundo_${VERSION}_amd64.deb" >/dev/null
echo "Paquete .deb: $SALIDA/semilla-del-mundo_${VERSION}_amd64.deb"

# --- .tar.gz con instalar.sh ------------------------------------------------------------
dir="$TMP/semilla-del-mundo"
mkdir -p "$dir"
cp "$ORIGEN/semilla.x86_64" "$ORIGEN/semilla-cardinal" "$ORIGEN/semilla-nexus" "$dir/"
cp "$ORIGEN/README.md" "$dir/" 2>/dev/null || true
cp "$ICONO" "$dir/icono.png"
cp "$AQUI/semilla-del-mundo.desktop" "$dir/"
cp "$AQUI/instalar.sh" "$AQUI/desinstalar.sh" "$dir/"
if [ -n "${EDITOR:-}" ]; then
	desarrollo "$dir/desarrollo"
	cp "$AQUI/semilla-editor.desktop" "$dir/"
fi
chmod 755 "$dir/"semilla* "$dir/instalar.sh" "$dir/desinstalar.sh"
tar -C "$TMP" -czf "$SALIDA/semilla-del-mundo-linux.tar.gz" semilla-del-mundo
echo "Paquete .tar.gz: $SALIDA/semilla-del-mundo-linux.tar.gz"
rm -rf "$TMP"
