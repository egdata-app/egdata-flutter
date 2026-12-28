; egdata.app GPUI Desktop NSIS Installer
; Performs seamless in-place upgrades over Electron egdata.app (1.3.x - 1.4.x)
; and legacy Flutter Inno installations while preserving userData (%APPDATA%\egdata.app).

Unicode true
SetCompressor /SOLID lzma

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!include "x64.nsh"

!ifndef VERSION
  !define VERSION "1.5.0"
!endif
!ifndef BINARY_PATH
  !define BINARY_PATH "..\..\target\release\egdata_desktop.exe"
!endif
!ifndef ICON_PATH
  !define ICON_PATH "..\..\assets\icon.ico"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "..\..\dist\egdata-app-${VERSION}-setup.exe"
!endif

!define PRODUCT_NAME "egdata.app"
!define PRODUCT_PUBLISHER "egdata.app"
!define PRODUCT_EXE "egdata.app.exe"
!define UNINSTALL_EXE "Uninstall egdata.app.exe"
; Exact uninstall GUID used by electron-builder for appId=app.egdata.desktop
!define UNINSTALL_GUID "66272391-23f3-5f42-a6a6-2b8cf8b1f708"
!define UNINSTALL_REG_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${UNINSTALL_GUID}"

; Legacy Flutter Inno uninstall key
!define LEGACY_UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\ab497711-5d34-47ed-8d75-b0b70e1c7cd6_is1"

Name "${PRODUCT_NAME} ${VERSION}"
OutFile "${OUT_FILE}"
InstallDir "$PROGRAMFILES64\${PRODUCT_NAME}"
InstallDirRegKey HKLM "${UNINSTALL_REG_KEY}" "InstallLocation"
RequestExecutionLevel admin

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${PRODUCT_NAME}"
VIAddVersionKey "CompanyName" "${PRODUCT_PUBLISHER}"
VIAddVersionKey "FileDescription" "${PRODUCT_NAME} Setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"

!define MUI_ICON "${ICON_PATH}"
!define MUI_UNICON "${ICON_PATH}"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\${PRODUCT_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "Launch ${PRODUCT_NAME}"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

Var legacyDisplayName
Var legacyPublisher
Var legacyInstallLocation
Var legacyExpectedUninstaller
Var legacyExitCode
Var existingUninstallStr

Function .onInit
  ${If} ${RunningX64}
    SetRegView 64
  ${EndIf}

  ; If upgrading an existing Electron install that didn't write InstallLocation,
  ; derive $INSTDIR from UninstallString if present.
  ReadRegStr $existingUninstallStr HKLM "${UNINSTALL_REG_KEY}" "UninstallString"
  ${If} $existingUninstallStr != ""
    ; Default to $PROGRAMFILES64\egdata.app unless InstallLocation was explicitly set
    ReadRegStr $0 HKLM "${UNINSTALL_REG_KEY}" "InstallLocation"
    ${If} $0 != ""
      StrCpy $INSTDIR $0
    ${EndIf}
  ${EndIf}

  ; Close any running egdata.app.exe gracefully, then force-close if still running.
  nsExec::ExecToLog 'taskkill /IM "${PRODUCT_EXE}" /T'
  Sleep 800
  nsExec::ExecToLog 'taskkill /F /IM "${PRODUCT_EXE}" /T'
  Sleep 400

  ; Migrate legacy Flutter Inno installation if present.
  Call MigrateLegacyFlutter
FunctionEnd

Function MigrateLegacyFlutter
  SetRegView 64
  ClearErrors
  ReadRegStr $legacyDisplayName HKLM "${LEGACY_UNINSTALL_KEY}" "DisplayName"
  ${If} ${Errors}
    SetRegView 32
    ClearErrors
    ReadRegStr $legacyDisplayName HKLM "${LEGACY_UNINSTALL_KEY}" "DisplayName"
    ${If} ${Errors}
      SetRegView 64
      Return
    ${EndIf}
  ${EndIf}

  ReadRegStr $legacyPublisher HKLM "${LEGACY_UNINSTALL_KEY}" "Publisher"
  ReadRegStr $legacyInstallLocation HKLM "${LEGACY_UNINSTALL_KEY}" "InstallLocation"

  ${If} $legacyDisplayName == "egdata.app"
  ${AndIf} $legacyPublisher == "Ignacio Aldama Vicente"
  ${AndIf} $legacyInstallLocation != ""
    StrCpy $legacyExpectedUninstaller "$legacyInstallLocation\unins000.exe"
    ${If} ${FileExists} "$legacyExpectedUninstaller"
      nsExec::ExecToLog 'taskkill /F /IM "egdata_flutter.exe" /T'
      Sleep 400
      ExecWait '"$legacyExpectedUninstaller" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART' $legacyExitCode
    ${Else}
      DeleteRegKey HKLM "${LEGACY_UNINSTALL_KEY}"
    ${EndIf}
  ${EndIf}
  SetRegView 64
FunctionEnd

Section "Install" SecInstall
  SetShellVarContext all
  SetOutPath "$INSTDIR"

  ; Remove leftover Electron runtime files from previous v1.3.x / v1.4.x installs
  ; so the in-place upgrade reclaims ~400 MB cleanly without touching userData.
  RMDir /r "$INSTDIR\locales"
  RMDir /r "$INSTDIR\resources"
  Delete "$INSTDIR\chrome_100_percent.pak"
  Delete "$INSTDIR\chrome_200_percent.pak"
  Delete "$INSTDIR\resources.pak"
  Delete "$INSTDIR\icudtl.dat"
  Delete "$INSTDIR\v8_context_snapshot.bin"
  Delete "$INSTDIR\snapshot_blob.bin"
  Delete "$INSTDIR\d3dcompiler_47.dll"
  Delete "$INSTDIR\ffmpeg.dll"
  Delete "$INSTDIR\libEGL.dll"
  Delete "$INSTDIR\libGLESv2.dll"
  Delete "$INSTDIR\vk_swiftshader.dll"
  Delete "$INSTDIR\vk_swiftshader_icd.json"
  Delete "$INSTDIR\vulkan-1.dll"
  Delete "$INSTDIR\LICENSE.electron.txt"
  Delete "$INSTDIR\LICENSES.chromium.html"
  Delete "$INSTDIR\version"

  ; Install the single native GPUI executable as egdata.app.exe
  File "/oname=${PRODUCT_EXE}" "${BINARY_PATH}"

  ; Write uninstaller
  WriteUninstaller "$INSTDIR\${UNINSTALL_EXE}"

  ; Start Menu & Desktop shortcuts
  CreateShortCut "$SMPROGRAMS\${PRODUCT_NAME}.lnk" "$INSTDIR\${PRODUCT_EXE}" "" "$INSTDIR\${PRODUCT_EXE}" 0
  CreateShortCut "$DESKTOP\${PRODUCT_NAME}.lnk" "$INSTDIR\${PRODUCT_EXE}" "" "$INSTDIR\${PRODUCT_EXE}" 0

  ; Compute installed size in KB
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0

  ; Write exact Electron-compatible Uninstall registry entry (in-place version bump)
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "DisplayName" "${PRODUCT_NAME} ${VERSION}"
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "Publisher" "${PRODUCT_PUBLISHER}"
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "DisplayIcon" "$INSTDIR\${PRODUCT_EXE},0"
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "UninstallString" '"$INSTDIR\${UNINSTALL_EXE}" /allusers'
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "QuietUninstallString" '"$INSTDIR\${UNINSTALL_EXE}" /allusers /S'
  WriteRegStr HKLM "${UNINSTALL_REG_KEY}" "Comments" "High-performance native desktop client for egdata.app"
  WriteRegDWORD HKLM "${UNINSTALL_REG_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINSTALL_REG_KEY}" "NoRepair" 1
  WriteRegDWORD HKLM "${UNINSTALL_REG_KEY}" "EstimatedSize" "$0"
SectionEnd

Section "Uninstall"
  SetShellVarContext all
  ${If} ${RunningX64}
    SetRegView 64
  ${EndIf}

  nsExec::ExecToLog 'taskkill /IM "${PRODUCT_EXE}" /T'
  Sleep 500
  nsExec::ExecToLog 'taskkill /F /IM "${PRODUCT_EXE}" /T'
  Sleep 300

  Delete "$SMPROGRAMS\${PRODUCT_NAME}.lnk"
  Delete "$DESKTOP\${PRODUCT_NAME}.lnk"
  Delete "$INSTDIR\${PRODUCT_EXE}"
  Delete "$INSTDIR\${UNINSTALL_EXE}"
  RMDir "$INSTDIR"

  DeleteRegKey HKLM "${UNINSTALL_REG_KEY}"
  ; Note: %APPDATA%\egdata.app is intentionally preserved (deleteAppDataOnUninstall = false)
SectionEnd
