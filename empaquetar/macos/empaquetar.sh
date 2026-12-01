#!/usr/bin/env bash
# Empaqueta «Semilla del Mundo» para macOS (se ejecuta en un Mac):
#   - mete los servidores (semilla-cardinal y semilla-nexus, universales) dentro de
#     la app, junto al juego (Contents/MacOS), para «Publicar mi mundo»;
#   - firma la app «ad hoc» (sin cuenta de desarrollador de Apple: la primera vez,
#     clic derecho → Abrir);
#   - crea «SemillaDelMundo-macOS.dmg» (arrastrar a Aplicaciones) y un .zip.
# Uso: bash empaquetar/macos/empaquetar.sh <Semilla del Mundo.zip exportado> <carpeta con los servidores> <salida>
set -euo pipefail

EXPORTADO="$1"
SERVIDORES="$2"
SALIDA="$3"
TMP="$(mktemp -d)"
mkdir -p "$SALIDA"
SALIDA="$(cd "$SALIDA" && pwd)"  # ruta absoluta: más abajo se cambia de carpeta

ditto -x -k "$EXPORTADO" "$TMP/app"
APP="$(find "$TMP/app" -maxdepth 2 -name '*.app' -type d | head -1)"
test -n "$APP" || { echo "No hay ninguna .app en $EXPORTADO"; exit 1; }
for f in semilla-cardinal semilla-nexus; do
	cp "$SERVIDORES/$f" "$APP/Contents/MacOS/$f"
	chmod 755 "$APP/Contents/MacOS/$f"
	lipo -info "$APP/Contents/MacOS/$f"
done
# Firma ad hoc de cada programa y de la app (después de añadir los servidores).
codesign --force --sign - "$APP/Contents/MacOS/semilla-cardinal" "$APP/Contents/MacOS/semilla-nexus"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "App firmada (ad hoc): $APP"

# .dmg: la app y un acceso a Aplicaciones para arrastrarla.
mkdir -p "$TMP/dmg"
cp -R "$APP" "$TMP/dmg/"
ln -s /Applications "$TMP/dmg/Aplicaciones"
hdiutil create -volname "Semilla del Mundo" -srcfolder "$TMP/dmg" -ov -format UDZO "$SALIDA/SemillaDelMundo-macOS.dmg" >/dev/null
(cd "$(dirname "$APP")" && ditto -c -k --keepParent "$(basename "$APP")" "$SALIDA/SemillaDelMundo-macOS.zip")
test -s "$SALIDA/SemillaDelMundo-macOS.dmg" && test -s "$SALIDA/SemillaDelMundo-macOS.zip"
echo "Paquetes: $SALIDA/SemillaDelMundo-macOS.dmg y $SALIDA/SemillaDelMundo-macOS.zip"
echo "$APP" >"$SALIDA/ruta-app.txt"
