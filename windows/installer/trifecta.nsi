; TriFecta for Windows NSIS Installer Script
; Lightweight, Explorer-safe TSF installer with clean in-place upgrade & uninstall

!include "FileFunc.nsh"
!include "LogicLib.nsh"
!include "MUI2.nsh"
!include "x64.nsh"
!include "WinVer.nsh"

Unicode true

!ifndef TRIFECTA_VERSION
  !define TRIFECTA_VERSION "1.1.7"
!endif

!ifndef TRIFECTA_OUTFILE
  !define TRIFECTA_OUTFILE "..\..\build\TriFecta-v${TRIFECTA_VERSION}-Windows-Setup.exe"
!endif

!define REG_APP_KEY    "Software\TriFecta"
!define REG_UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\TriFecta"
!define WEASEL_OUT     "..\weasel\output"

Name "TriFecta ${TRIFECTA_VERSION}"
OutFile "${TRIFECTA_OUTFILE}"

VIProductVersion "${TRIFECTA_VERSION}.0"
VIAddVersionKey /LANG=2052 "ProductName" "TriFecta"
VIAddVersionKey /LANG=2052 "Comments" "TriFecta 三色分组中文输入法 (Powered by RIME)"
VIAddVersionKey /LANG=2052 "CompanyName" "TriFecta"
VIAddVersionKey /LANG=2052 "LegalCopyright" "GPL-3.0 TriFecta & RIME Developers"
VIAddVersionKey /LANG=2052 "FileDescription" "TriFecta Windows 安装程序"
VIAddVersionKey /LANG=2052 "FileVersion" "${TRIFECTA_VERSION}"

!define MUI_ICON "..\assets\trifecta.ico"
!define MUI_UNICON "..\assets\trifecta.ico"
!define MUI_ABORTWARNING

!define MUI_FINISHPAGE_RUN "$INSTDIR\TriFectaSettings.exe"
!define MUI_FINISHPAGE_RUN_TEXT "$(RUNSETTINGS)"

SetCompressor /SOLID lzma
RequestExecutionLevel admin

;--------------------------------
; Pages
!insertmacro MUI_PAGE_LICENSE "..\..\LICENSE.txt"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_UNPAGE_FINISH

;--------------------------------
; Languages
!insertmacro MUI_LANGUAGE "SimpChinese"
LangString DISPLAYNAME     ${LANG_SIMPCHINESE} "TriFecta 输入法"
LangString LNKSETTINGS     ${LANG_SIMPCHINESE} "TriFecta 设置"
LangString LNKDEPLOY       ${LANG_SIMPCHINESE} "重新部署 TriFecta"
LangString LNKUNINSTALL    ${LANG_SIMPCHINESE} "卸载 TriFecta"
LangString RUNSETTINGS     ${LANG_SIMPCHINESE} "立即打开 TriFecta 设置"
LangString SYSNOTOK        ${LANG_SIMPCHINESE} "TriFecta 需要 Windows 10 或更高版本系统。"
LangString UPGRADECONFIRM  ${LANG_SIMPCHINESE} "检测到已安装旧版本 TriFecta，是否直接覆盖升级？（您的个人词库与配置将被保留）"
LangString ASKREMOVEUSER   ${LANG_SIMPCHINESE} "是否同时删除您的个人词库与配置文件（%AppData%\TriFecta）？$\n$\n建议选择「否」以便日后重装时保留词库。"

!insertmacro MUI_LANGUAGE "TradChinese"
LangString DISPLAYNAME     ${LANG_TRADCHINESE} "TriFecta 輸入法"
LangString LNKSETTINGS     ${LANG_TRADCHINESE} "TriFecta 設定"
LangString LNKDEPLOY       ${LANG_TRADCHINESE} "重新部署 TriFecta"
LangString LNKUNINSTALL    ${LANG_TRADCHINESE} "卸載 TriFecta"
LangString RUNSETTINGS     ${LANG_TRADCHINESE} "立即開啟 TriFecta 設定"
LangString SYSNOTOK        ${LANG_TRADCHINESE} "TriFecta 需要 Windows 10 或更高版本系統。"
LangString UPGRADECONFIRM  ${LANG_TRADCHINESE} "偵測到已安裝舊版本 TriFecta，是否直接覆蓋升級？（您的個人詞庫與設定將會保留）"
LangString ASKREMOVEUSER   ${LANG_TRADCHINESE} "是否同時刪除您的個人詞庫與設定檔（%AppData%\TriFecta）？$\n$\n建議選擇「否」以便日後重裝保留詞庫。"

!insertmacro MUI_LANGUAGE "English"
LangString DISPLAYNAME     ${LANG_ENGLISH} "TriFecta IME"
LangString LNKSETTINGS     ${LANG_ENGLISH} "TriFecta Settings"
LangString LNKDEPLOY       ${LANG_ENGLISH} "Deploy TriFecta"
LangString LNKUNINSTALL    ${LANG_ENGLISH} "Uninstall TriFecta"
LangString RUNSETTINGS     ${LANG_ENGLISH} "Open TriFecta Settings now"
LangString SYSNOTOK        ${LANG_ENGLISH} "TriFecta requires Windows 10 or later."
LangString UPGRADECONFIRM  ${LANG_ENGLISH} "An existing TriFecta installation was detected. Upgrade in-place? (Your user dictionaries and settings will be preserved.)"
LangString ASKREMOVEUSER   ${LANG_ENGLISH} "Also remove your personal dictionaries and config files (%AppData%\TriFecta)?$\n$\nChoose 'No' to keep your user data."

InstallDirRegKey HKLM "${REG_APP_KEY}" "InstallDir"

;--------------------------------
Function .onInit
  ${IfNot} ${AtLeastWin10}
    IfSilent +2
    MessageBox MB_OK|MB_ICONSTOP "$(SYSNOTOK)"
    Quit
  ${EndIf}

  ReadRegStr $R0 HKLM "${REG_APP_KEY}" "InstallDir"
  ${If} $R0 == ""
    ${If} ${RunningX64}
      StrCpy $INSTDIR "$PROGRAMFILES64\TriFecta"
    ${Else}
      StrCpy $INSTDIR "$PROGRAMFILES\TriFecta"
    ${EndIf}
  ${Else}
    StrCpy $INSTDIR $R0
  ${EndIf}

  ReadRegStr $R1 HKLM "${REG_UNINST_KEY}" "UninstallString"
  ${If} $R1 != ""
    IfSilent do_upgrade 0
    MessageBox MB_OKCANCEL|MB_ICONINFORMATION "$(UPGRADECONFIRM)" IDOK do_upgrade
    Abort
do_upgrade:
    ReadRegStr $R2 HKLM "${REG_APP_KEY}" "WeaselRoot"
    ${If} $R2 != ""
      IfFileExists "$R2\WeaselServer.exe" 0 +2
        ExecWait '"$R2\WeaselServer.exe" /quit'
      nsExec::Exec 'taskkill /IM TriFectaSettings.exe /F'
      Sleep 300
      IfFileExists "$R2\WeaselSetup.exe" 0 +2
        ExecWait '"$R2\WeaselSetup.exe" /u'
      Sleep 400
    ${EndIf}
  ${EndIf}
FunctionEnd

;--------------------------------
Section "TriFecta" SecMain
  SectionIn RO

  WriteRegStr HKLM "${REG_APP_KEY}" "InstallDir" "$INSTDIR"

  IfFileExists "$INSTDIR\WeaselServer.exe" 0 +2
    ExecWait '"$INSTDIR\WeaselServer.exe" /quit'
  nsExec::Exec 'taskkill /IM TriFectaSettings.exe /F'
  Sleep 250

  SetOverwrite try
  SetOutPath "$INSTDIR"

  ; Core license & TSF DLLs (both 32-bit and 64-bit on x64 Windows)
  File "/oname=LICENSE.txt" "..\..\LICENSE.txt"
  File "${WEASEL_OUT}\weasel.dll"
  ${If} ${RunningX64}
    File "${WEASEL_OUT}\weaselx64.dll"
    File "${WEASEL_OUT}\WeaselServer.exe"
    File "${WEASEL_OUT}\WeaselDeployer.exe"
    File "${WEASEL_OUT}\rime.dll"
    File "${WEASEL_OUT}\TriFectaSettings.exe"
  ${Else}
    File "${WEASEL_OUT}\Win32\WeaselServer.exe"
    File "${WEASEL_OUT}\Win32\WeaselDeployer.exe"
    File "${WEASEL_OUT}\Win32\rime.dll"
  ${EndIf}
  File "${WEASEL_OUT}\WeaselSetup.exe"

  ; Shared Rime schemas, dictionaries, and TriFecta defaults
  SetOutPath "$INSTDIR\data"
  File "${WEASEL_OUT}\data\*.yaml"
  File /nonfatal "${WEASEL_OUT}\data\*.txt"
  File /nonfatal "${WEASEL_OUT}\data\*.gram"

  ; TriFecta Lua scripts (emoji, english, symbol, quote, rare_char, hyphen_priority)
  SetOutPath "$INSTDIR\data\lua"
  File "${WEASEL_OUT}\data\lua\*.*"

  ; OpenCC conversion tables
  SetOutPath "$INSTDIR\data\opencc"
  File "${WEASEL_OUT}\data\opencc\*.*"

  SetOutPath "$INSTDIR"

  ; Register TSF input method silently (/s for Simplified Chinese, /t if /T flag passed)
  StrCpy $R2 "/s"
  ${GetParameters} $R0
  ClearErrors
  ${GetOptions} $R0 "/T" $R1
  IfErrors +2 0
    StrCpy $R2 "/t"
  ExecWait '"$INSTDIR\WeaselSetup.exe" $R2'

  ; Register Add/Remove Programs entry
  WriteRegStr HKLM "${REG_UNINST_KEY}" "DisplayName" "$(DISPLAYNAME)"
  WriteRegStr HKLM "${REG_UNINST_KEY}" "DisplayIcon" "$INSTDIR\WeaselServer.exe,0"
  WriteRegStr HKLM "${REG_UNINST_KEY}" "DisplayVersion" "${TRIFECTA_VERSION}"
  WriteRegStr HKLM "${REG_UNINST_KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKLM "${REG_UNINST_KEY}" "Publisher" "TriFecta"
  WriteRegStr HKLM "${REG_UNINST_KEY}" "URLInfoAbout" "https://github.com/thesadbee/TriFecta"
  WriteRegDWORD HKLM "${REG_UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${REG_UNINST_KEY}" "NoRepair" 1
  WriteUninstaller "$INSTDIR\uninstall.exe"

  ; Initial Rime deploy (builds compiled tables cleanly into %AppData%\TriFecta\build)
  ExecWait '"$INSTDIR\WeaselDeployer.exe" /deploy'

  ; Configure auto-start in native 64-bit HKLM Run key
  ${If} ${RunningX64}
    SetRegView 64
  ${EndIf}
  WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Run" "TriFectaServer" '"$INSTDIR\WeaselServer.exe"'
  SetRegView 32

  ; Start TriFecta server
  Exec '"$INSTDIR\WeaselServer.exe"'

  ; Create clean Start Menu shortcuts
  SetShellVarContext all
  CreateDirectory "$SMPROGRAMS\TriFecta"
  ${If} ${RunningX64}
    CreateShortCut "$SMPROGRAMS\TriFecta\$(LNKSETTINGS).lnk" "$INSTDIR\TriFectaSettings.exe" "" "$INSTDIR\TriFectaSettings.exe" 0
  ${EndIf}
  CreateShortCut "$SMPROGRAMS\TriFecta\$(LNKDEPLOY).lnk" "$INSTDIR\WeaselDeployer.exe" "/deploy" "$INSTDIR\WeaselServer.exe" 0
  CreateShortCut "$SMPROGRAMS\TriFecta\$(LNKUNINSTALL).lnk" "$INSTDIR\uninstall.exe" "" "$INSTDIR\uninstall.exe" 0
SectionEnd

;--------------------------------
Section "Uninstall"
  ; 1. Stop running processes gracefully
  IfFileExists "$INSTDIR\WeaselServer.exe" 0 +2
    ExecWait '"$INSTDIR\WeaselServer.exe" /quit'
  nsExec::Exec 'taskkill /IM TriFectaSettings.exe /F'
  Sleep 350

  ; 2. Unregister TSF profile & mark System32\trifecta.dll for clean removal
  IfFileExists "$INSTDIR\WeaselSetup.exe" 0 +2
    ExecWait '"$INSTDIR\WeaselSetup.exe" /u'
  Sleep 350

  ; 3. Remove registry keys
  DeleteRegKey HKLM "${REG_APP_KEY}"
  DeleteRegKey HKLM "${REG_UNINST_KEY}"
  ${If} ${RunningX64}
    SetRegView 64
  ${EndIf}
  DeleteRegValue HKLM "Software\Microsoft\Windows\CurrentVersion\Run" "TriFectaServer"
  SetRegView 32

  ; 4. Remove Start Menu shortcuts
  SetShellVarContext all
  RMDir /r "$SMPROGRAMS\TriFecta"

  ; 5. Remove installed program files
  RMDir /r "$INSTDIR\data"
  Delete "$INSTDIR\LICENSE.txt"
  Delete "$INSTDIR\weasel.dll"
  Delete "$INSTDIR\weaselx64.dll"
  Delete "$INSTDIR\WeaselServer.exe"
  Delete "$INSTDIR\WeaselDeployer.exe"
  Delete "$INSTDIR\WeaselSetup.exe"
  Delete "$INSTDIR\TriFectaSettings.exe"
  Delete "$INSTDIR\rime.dll"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"

  ; 6. Optionally remove user data (default: keep!)
  IfSilent skip_user_prompt
  SetShellVarContext current
  IfFileExists "$APPDATA\TriFecta\*.*" 0 skip_user_prompt
  MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "$(ASKREMOVEUSER)" IDNO skip_user_prompt
    RMDir /r "$APPDATA\TriFecta"
    DeleteRegKey HKCU "${REG_APP_KEY}"
skip_user_prompt:
SectionEnd
