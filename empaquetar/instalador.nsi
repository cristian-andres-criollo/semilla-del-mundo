; Instalador de Windows de «Semilla del Mundo» (NSIS, se crea desde Linux):
;   makensis -DORIGEN=../build/windows -DVERSION=0.1.0 -DSALIDA=../SemillaDelMundo-Instalador.exe instalador.nsi
;   (con -DCON_DESARROLLO, y ORIGEN\desarrollo\{SemillaEditor.exe, proyecto\}, incluye
;   las herramientas para desarrolladores como parte opcional)
; Instala para el usuario (sin permisos de administrador) en
; %LOCALAPPDATA%\Programs\Semilla del Mundo, con accesos directos en el menú
; Inicio y en el escritorio, y se desinstala desde «Agregar o quitar programas».

Unicode true
!include "MUI2.nsh"

!ifndef VERSION
  !define VERSION "0.1.0"
!endif
!ifndef ORIGEN
  !define ORIGEN "../build/windows"
!endif
!ifndef SALIDA
  !define SALIDA "../SemillaDelMundo-Instalador.exe"
!endif
!define NOMBRE "Semilla del Mundo"
!define CLAVE "Software\Microsoft\Windows\CurrentVersion\Uninstall\SemillaDelMundo"

Name "${NOMBRE}"
OutFile "${SALIDA}"
InstallDir "$LOCALAPPDATA\Programs\${NOMBRE}"
InstallDirRegKey HKCU "Software\SemillaDelMundo" "Carpeta"
RequestExecutionLevel user
SetCompressor /SOLID lzma
BrandingText "${NOMBRE} ${VERSION}"

!define MUI_ICON "icono.ico"
!define MUI_UNICON "icono.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\Semilla.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Abrir ${NOMBRE}"

!insertmacro MUI_PAGE_WELCOME
!ifdef CON_DESARROLLO
  !insertmacro MUI_PAGE_COMPONENTS
!endif
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Spanish"

VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=${LANG_SPANISH} "ProductName" "${NOMBRE}"
VIAddVersionKey /LANG=${LANG_SPANISH} "FileDescription" "Instalador de ${NOMBRE}"
VIAddVersionKey /LANG=${LANG_SPANISH} "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=${LANG_SPANISH} "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=${LANG_SPANISH} "LegalCopyright" "${NOMBRE}"

Section "Semilla del Mundo" SeccionPrincipal
  SectionIn RO
  SetOutPath "$INSTDIR"
  File "${ORIGEN}\Semilla.exe"
  File /nonfatal "${ORIGEN}\Semilla.console.exe"
  File "${ORIGEN}\semilla-cardinal.exe"
  File "${ORIGEN}\semilla-nexus.exe"
  File /nonfatal "${ORIGEN}\README.md"
  File "icono.ico"
  WriteUninstaller "$INSTDIR\Desinstalar.exe"

  CreateDirectory "$SMPROGRAMS\${NOMBRE}"
  CreateShortcut "$SMPROGRAMS\${NOMBRE}\${NOMBRE}.lnk" "$INSTDIR\Semilla.exe" "" "$INSTDIR\icono.ico"
  CreateShortcut "$SMPROGRAMS\${NOMBRE}\Desinstalar.lnk" "$INSTDIR\Desinstalar.exe"
  CreateShortcut "$DESKTOP\${NOMBRE}.lnk" "$INSTDIR\Semilla.exe" "" "$INSTDIR\icono.ico"

  WriteRegStr HKCU "Software\SemillaDelMundo" "Carpeta" "$INSTDIR"
  WriteRegStr HKCU "${CLAVE}" "DisplayName" "${NOMBRE}"
  WriteRegStr HKCU "${CLAVE}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${CLAVE}" "Publisher" "${NOMBRE}"
  WriteRegStr HKCU "${CLAVE}" "DisplayIcon" "$INSTDIR\icono.ico"
  WriteRegStr HKCU "${CLAVE}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${CLAVE}" "UninstallString" '"$INSTDIR\Desinstalar.exe"'
  WriteRegDWORD HKCU "${CLAVE}" "NoModify" 1
  WriteRegDWORD HKCU "${CLAVE}" "NoRepair" 1
SectionEnd

;-- Herramientas para desarrolladores: el editor del motor «Semilla» y el proyecto
;   del juego (en Documentos\Semilla\Proyecto, para modificarlo; no se borra al
;   desinstalar ni se pisa si ya existe).
!ifdef CON_DESARROLLO
Section "Herramientas para desarrolladores" SeccionDesarrollo
  SetOutPath "$INSTDIR\Desarrollo"
  File "${ORIGEN}\desarrollo\SemillaEditor.exe"
  File /nonfatal "${ORIGEN}\desarrollo\SemillaEditor.console.exe"
  SetOverwrite off
  SetOutPath "$DOCUMENTS\Semilla\Proyecto"
  File /r "${ORIGEN}\desarrollo\proyecto\*.*"
  SetOverwrite on
  CreateDirectory "$SMPROGRAMS\${NOMBRE}"
  CreateShortcut "$SMPROGRAMS\${NOMBRE}\Editor de la Semilla (desarrolladores).lnk" "$INSTDIR\Desarrollo\SemillaEditor.exe" '--path "$DOCUMENTS\Semilla\Proyecto" --editor' "$INSTDIR\icono.ico"
SectionEnd

LangString DESC_PRINCIPAL ${LANG_SPANISH} "El juego, el editor de mundos y los servidores (para publicar tu mundo)."
LangString DESC_DESARROLLO ${LANG_SPANISH} "El editor del motor «Semilla» y el proyecto del juego en Documentos\Semilla\Proyecto, para modificar cómo funciona por dentro."
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SeccionPrincipal} $(DESC_PRINCIPAL)
  !insertmacro MUI_DESCRIPTION_TEXT ${SeccionDesarrollo} $(DESC_DESARROLLO)
!insertmacro MUI_FUNCTION_DESCRIPTION_END
!endif

; Los mundos, personajes y certificados del jugador (en %APPDATA%) no se borran.
Section "Uninstall"
  Delete "$INSTDIR\Semilla.exe"
  Delete "$INSTDIR\Semilla.console.exe"
  Delete "$INSTDIR\semilla-cardinal.exe"
  Delete "$INSTDIR\semilla-nexus.exe"
  Delete "$INSTDIR\README.md"
  Delete "$INSTDIR\icono.ico"
  Delete "$INSTDIR\Desinstalar.exe"
  Delete "$INSTDIR\Desarrollo\SemillaEditor.exe"
  Delete "$INSTDIR\Desarrollo\SemillaEditor.console.exe"
  RMDir "$INSTDIR\Desarrollo"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${NOMBRE}\Editor de la Semilla (desarrolladores).lnk"
  Delete "$SMPROGRAMS\${NOMBRE}\${NOMBRE}.lnk"
  Delete "$SMPROGRAMS\${NOMBRE}\Desinstalar.lnk"
  RMDir "$SMPROGRAMS\${NOMBRE}"
  Delete "$DESKTOP\${NOMBRE}.lnk"
  DeleteRegKey HKCU "${CLAVE}"
  DeleteRegKey HKCU "Software\SemillaDelMundo"
SectionEnd
