; ============================================================================
; LagSwitchOSD v4.1 [PRO] — Блокировщик интернета для выбранных приложений
; Совместимость: AutoHotkey v1.1 (рекомендуется 1.1.33+ Unicode)
; ВАЖНО: Для работы правил Windows Firewall (netsh) нужны права Администратора.
; ============================================================================

#SingleInstance force
#NoEnv
#InstallKeybdHook
#InstallMouseHook
#UseHook
SetBatchLines, -1
ListLines, Off
Process, Priority,, High
SetWorkingDir, %A_ScriptDir%

; --- Автозапуск от имени Администратора (нужно для netsh advfirewall) ---
if not A_IsAdmin
{
    try {
        if A_IsCompiled
            Run *RunAs "%A_ScriptFullPath%"
        else
            Run *RunAs "%A_AhkPath%" "%A_ScriptFullPath%"
        ExitApp
    } catch {
        MsgBox, 48, Предупреждение, Без прав администратора Windows Firewall может не блокировать трафик.
    }
}

; --- Авто-чистка при закрытии ---
OnExit("ExitCleanup")

; --- Файл настроек ---
global IniFile := A_ScriptDir . "\settings.ini"

; --- Основные переменные (сохранена логика оригинала) ---
global CustomPulseMs := 500
global CurrentMode := 1 ; 1=HOLD, 2=TOGGLE, 3=PULSE 0.1s, 4=PULSE 3.0s, 5=CUSTOM
global SafetyTimeoutSec := 19 ; 0 = без авто-сброса
global OsdTransparency := 220
global IsLagging := false
global StartTime := 0
global CurrentTimerColor := ""
global LastTimerText := ""

; --- Горячие клавиши ---
global KeyTrigger := "XButton2"
global KeyMode := "v"
global KeySettings := "F9"
global KeyExit := "End"

global RegTriggerDown := ""
global RegTriggerUp := ""
global RegMode := ""
global RegSettings := ""
global RegExit := ""

; --- Список приложений и история ---
global AppList := []
global ActiveRuleNames := []
global RecentApps := []

; --- Переменные окна настроек ---
global SettingsOpen := false
global CapturingFor := ""
global TempAppList := []
global AppPickerList := []

; --- Загрузка конфигурации ---
LoadSettings()

; --- Меню в трее ---
Menu, Tray, NoStandard
Menu, Tray, Add, Открыть настройки, OpenSettings
Menu, Tray, Add, Сбросить правила Firewall, ClearAllRulesMenu
Menu, Tray, Add
Menu, Tray, Add, Выход, GuiClose
Menu, Tray, Default, Открыть настройки

; --- Перехват клика мышки для перетаскивания плашки ---
OnMessage(0x0201, "WM_LBUTTONDOWN")

; --- Создание оверлея (GUI 1) ---
Gui, 1:+AlwaysOnTop +ToolWindow -Caption +HwndhOsdWnd
Gui, 1:Color, 0x15171C
Gui, 1:Font, s10 w700, Segoe UI

; Шапка: Версия + Кнопка Настроек [SET] + Кнопка Закрытия [X]
Gui, 1:Add, Text, x10 y10 w140 h18 c0x7DD3FC, VERSION: 4.1 [PRO]
Gui, 1:Add, Text, x150 y10 w38 h18 vBtnSet c0xFBBF24 gOpenSettings Center, [SET]
Gui, 1:Add, Text, x190 y10 w32 h18 vBtnClose c0xF87171 gGuiClose Center, [X]

; Основной интерфейс OSD
Gui, 1:Add, Text, x10 y30 vModeText w215 h18 c0x4ADE80 gClickModeText, MODE: HOLD
Gui, 1:Add, Text, x10 y50 vStatusText w215 h18 c0x4ADE80, STATUS: [ NORMAL ]
Gui, 1:Add, Text, x10 y70 vTimerText w215 h18 c0x4ADE80, TIMER: 0.0s
Gui, 1:Add, Text, x10 y90 vTargetsText w215 h16 c0x9CA3AF gOpenSettings, APPS: 0 armed [F9]

Gui, 1:Show, x20 y20 w232 h114 NoActivate, LagSwitchOSD
WinSet, Transparent, %OsdTransparency%, ahk_id %hOsdWnd%

RegisterHotkeys()
UpdateOSD()
return

; ============================================================================
; ЗАГРУЗКА И СОХРАНЕНИЕ НАСТРОЕК (settings.ini)
; ============================================================================
LoadSettings() {
    global
    if (!FileExist(IniFile)) {
        IniWrite, %CurrentMode%, %IniFile%, General, DefaultMode
        IniWrite, %CustomPulseMs%, %IniFile%, General, CustomPulseMs
        IniWrite, %SafetyTimeoutSec%, %IniFile%, General, SafetyTimeoutSec
        IniWrite, %OsdTransparency%, %IniFile%, General, OsdTransparency
        IniWrite, %KeyTrigger%, %IniFile%, Hotkeys, Trigger
        IniWrite, %KeyMode%, %IniFile%, Hotkeys, ModeSwitch
        IniWrite, %KeySettings%, %IniFile%, Hotkeys, Settings
        IniWrite, %KeyExit%, %IniFile%, Hotkeys, Exit
        IniWrite, 1, %IniFile%, Apps, Count
    IniWrite, 1|out|RobloxPlayerBeta.exe, %IniFile%, Apps, App1
    }

    IniRead, CurrentMode, %IniFile%, General, DefaultMode, 1
    IniRead, CustomPulseMs, %IniFile%, General, CustomPulseMs, 500
    IniRead, SafetyTimeoutSec, %IniFile%, General, SafetyTimeoutSec, 19
    IniRead, OsdTransparency, %IniFile%, General, OsdTransparency, 220

    IniRead, KeyTrigger, %IniFile%, Hotkeys, Trigger, XButton2
    IniRead, KeyMode, %IniFile%, Hotkeys, ModeSwitch, v
    IniRead, KeySettings, %IniFile%, Hotkeys, Settings, F9
    IniRead, KeyExit, %IniFile%, Hotkeys, Exit, End

    AppList := []
    IniRead, AppCount, %IniFile%, Apps, Count, 0
    Loop, %AppCount% {
        IniRead, RawLine, %IniFile%, Apps, App%A_Index%, %A_Space%
        if (RawLine != "") {
            Parts := StrSplit(RawLine, "|")
            if (Parts.Length() >= 3) {
                item := {}
                item.Enabled := (Parts[1] = "1")
                item.Dir := Parts[2]
                item.Target := Parts[3]
                AppList.Push(item)
            }
        }
    }
    if (AppList.Length() = 0) {
        AppList.Push({Enabled: true, Dir: "out", Target: "RobloxPlayerBeta.exe"})
    }

    RecentApps := []
    IniRead, RecentCount, %IniFile%, Recent, Count, 0
    Loop, %RecentCount% {
        IniRead, RecTarget, %IniFile%, Recent, Item%A_Index%, %A_Space%
        if (RecTarget != "")
            RecentApps.Push(RecTarget)
    }
}

SaveSettingsToIni() {
    global
    IniWrite, %CurrentMode%, %IniFile%, General, DefaultMode
    IniWrite, %CustomPulseMs%, %IniFile%, General, CustomPulseMs
    IniWrite, %SafetyTimeoutSec%, %IniFile%, General, SafetyTimeoutSec
    IniWrite, %OsdTransparency%, %IniFile%, General, OsdTransparency

    IniWrite, %KeyTrigger%, %IniFile%, Hotkeys, Trigger
    IniWrite, %KeyMode%, %IniFile%, Hotkeys, ModeSwitch
    IniWrite, %KeySettings%, %IniFile%, Hotkeys, Settings
    IniWrite, %KeyExit%, %IniFile%, Hotkeys, Exit

    IniDelete, %IniFile%, Apps
    IniWrite, % AppList.Length(), %IniFile%, Apps, Count
    for idx, app in AppList {
        enStr := app.Enabled ? "1" : "0"
        line := enStr . "|" . app.Dir . "|" . app.Target
        IniWrite, %line%, %IniFile%, Apps, App%idx%
        RememberRecentApp(app.Target)
    }

    IniDelete, %IniFile%, Recent
    IniWrite, % RecentApps.Length(), %IniFile%, Recent, Count
    for idx, rec in RecentApps {
        IniWrite, %rec%, %IniFile%, Recent, Item%idx%
    }
}

RememberRecentApp(target) {
    global RecentApps
    clean := Trim(target)
    if (clean = "")
        return
    StringLower, lowClean, clean
    for idx, item in RecentApps {
        StringLower, lowItem, item
        if (lowItem = lowClean) {
            RecentApps.RemoveAt(idx)
            break
        }
    }
    RecentApps.InsertAt(1, clean)
    while (RecentApps.Length() > 10)
        RecentApps.Pop()
}

; ============================================================================
; ДИНАМИЧЕСКАЯ РЕГИСТРАЦИЯ ГОРЯЧИХ КЛАВИШ
; ============================================================================
UnregisterHotkeys() {
    global
    if (RegTriggerDown != "")
        try Hotkey, %RegTriggerDown%, Off
    if (RegTriggerUp != "")
        try Hotkey, %RegTriggerUp%, Off
    if (RegMode != "")
        try Hotkey, %RegMode%, Off
    if (RegSettings != "")
        try Hotkey, %RegSettings%, Off
    if (RegExit != "")
        try Hotkey, %RegExit%, Off
    RegTriggerDown := ""
    RegTriggerUp := ""
    RegMode := ""
    RegSettings := ""
    RegExit := ""
}

RegisterHotkeys() {
    global
    UnregisterHotkeys()

    if (KeyTrigger != "") {
        RegTriggerDown := "$" . KeyTrigger
        try Hotkey, %RegTriggerDown%, TriggerDown, On

        BaseKey := StripHotkeyModifiers(KeyTrigger)
        if (BaseKey != "") {
            RegTriggerUp := "$*" . BaseKey . " Up"
            try Hotkey, %RegTriggerUp%, TriggerUp, On
        }
    }
    if (KeyMode != "") {
        RegMode := "$" . KeyMode
        try Hotkey, %RegMode%, CycleModeHotkey, On
    }
    if (KeySettings != "") {
        RegSettings := "$" . KeySettings
        try Hotkey, %RegSettings%, OpenSettings, On
    }
    if (KeyExit != "") {
        RegExit := "$" . KeyExit
        try Hotkey, %RegExit%, GuiClose, On
    }
}

StripHotkeyModifiers(hk) {
    return RegExReplace(Trim(hk), "^[\^!+#*$~]+")
}

FormatHotkeyDisplay(hk) {
    if (hk = "")
        return "НЕТ"
    out := ""
    rest := Trim(hk)
    while (StrLen(rest) > 1) {
        c := SubStr(rest, 1, 1)
        if (c = "^") {
            out .= "Ctrl+"
            rest := SubStr(rest, 2)
        } else if (c = "!") {
            out .= "Alt+"
            rest := SubStr(rest, 2)
        } else if (c = "+") {
            out .= "Shift+"
            rest := SubStr(rest, 2)
        } else if (c = "#") {
            out .= "Win+"
            rest := SubStr(rest, 2)
        } else if (c = "*" || c = "$" || c = "~") {
            rest := SubStr(rest, 2)
        } else {
            break
        }
    }
    StringUpper, upperRest, rest
    if (upperRest = "XBUTTON2")
        upperRest := "MOUSE 5"
    else if (upperRest = "XBUTTON1")
        upperRest := "MOUSE 4"
    else if (upperRest = "MBUTTON")
        upperRest := "MOUSE 3"
    else if (upperRest = "RBUTTON")
        upperRest := "RMB"
    return out . upperRest
}

; ============================================================================
; ФИЛЬТРАЦИЯ СИСТЕМНЫХ ПРОЦЕССОВ И УМНЫЙ СПИСОК ПРИЛОЖЕНИЙ
; 1. Открытые окна -> 2. Браузеры и недавние
; ============================================================================
IsSystemProcess(exeName, exePath) {
    StringLower, lowName, exeName
    StringLower, lowPath, exePath

    if (lowName = "" || lowName = "system" || lowName = "idle" || lowName = "registry")
        return true

    ; Системные процессы Windows и фоновые службы
    static SysNames := "svchost.exe|csrss.exe|wininit.exe|services.exe|lsass.exe|smss.exe|winlogon.exe|dwm.exe|conhost.exe|explorer.exe|taskhostw.exe|sihost.exe|fontdrvhost.exe|runtimebroker.exe|searchhost.exe|searchapp.exe|shellexperiencehost.exe|startmenuexperiencehost.exe|textinputhost.exe|ctfmon.exe|wmiprvse.exe|dllhost.exe|spoolsv.exe|audiodg.exe|dashost.exe|applicationframehost.exe|systemsettings.exe|lockapp.exe|smartscreen.exe|securityhealthsystray.exe|msmpeng.exe|nissrv.exe|searchindexer.exe|spoolsv.exe|fontdrvhost.exe|lsaiso.exe|memory compression|autohotkey.exe|autohotkeyu64.exe|autohotkeyu32.exe|autohotkeya32.exe"
    if (InStr("|" . SysNames . "|", "|" . lowName . "|"))
        return true

    ; Исключаем системные каталоги Windows
    if (lowPath != "") {
        if (InStr(lowPath, "\windows\system32\") || InStr(lowPath, "\windows\syswow64\") || InStr(lowPath, "\windows\winsxs\") || InStr(lowPath, "\windows\systemapps\") || InStr(lowPath, "\windows\servicing\"))
            return true
    }
    return false
}

IsBrowserExe(exeName) {
    StringLower, lowName, exeName
    static Browsers := "chrome.exe|msedge.exe|firefox.exe|opera.exe|opera_gx.exe|brave.exe|browser.exe|vivaldi.exe|arc.exe|waterfox.exe|librewolf.exe|tor.exe"
    return InStr("|" . Browsers . "|", "|" . lowName . "|") > 0
}

GetExeBaseName(pathOrName) {
    SplitPath, pathOrName, outFileName
    return (outFileName != "") ? outFileName : pathOrName
}

BuildSmartAppPickerList() {
    global AppPickerList, RecentApps
    AppPickerList := []
    SeenExe := {}

    OpenWinItems := []
    BrowserItems := []
    RecentItems := []

    ; --- 1. ОТКРЫТЫЕ ОКНА ---
    WinGet, idList, List
    Loop, %idList% {
        thisId := idList%A_Index%
        WinGetTitle, wTitle, ahk_id %thisId%
        if (wTitle = "" || wTitle = "Program Manager" || InStr(wTitle, "LagSwitchOSD"))
            continue

        WinGet, style, Style, ahk_id %thisId%
        if !(style & 0x10000000) ; WS_VISIBLE
            continue

        WinGet, pName, ProcessName, ahk_id %thisId%
        WinGet, pPath, ProcessPath, ahk_id %thisId%
        if (pName = "" || IsSystemProcess(pName, pPath))
            continue

        StringLower, lowExe, pName
        if (SeenExe.HasKey(lowExe))
            continue
        SeenExe[lowExe] := true

        shortTitle := (StrLen(wTitle) > 32) ? SubStr(wTitle, 1, 32) . "..." : wTitle
        targetVal := (pPath != "") ? pPath : pName
        OpenWinItems.Push({Label: "[Окно] " . shortTitle . " (" . pName . ")", Target: targetVal})
    }

    ; --- 2. БРАУЗЕРЫ И ОСТАЛЬНЫЕ ПОЛЬЗОВАТЕЛЬСКИЕ ПРОЦЕССЫ ---
    try {
        for proc in ComObjGet("winmgmts:").ExecQuery("Select Name, ExecutablePath from Win32_Process") {
            pName := proc.Name
            pPath := proc.ExecutablePath
            if (pName = "" || IsSystemProcess(pName, pPath))
                continue

            StringLower, lowExe, pName
            if (SeenExe.HasKey(lowExe))
                continue
            SeenExe[lowExe] := true

            targetVal := (pPath != "") ? pPath : pName
            if (IsBrowserExe(pName))
                BrowserItems.Push({Label: "[Браузер] " . pName, Target: targetVal})
            else
                RecentItems.Push({Label: "[Запущено] " . pName, Target: targetVal})
        }
    }

    ; --- 2b. ИСТОРИЯ ИЗ settings.ini И НЕДАВНИЕ ЯРЛЫКИ WINDOWS ---
    for idx, recTarget in RecentApps {
        baseExe := GetExeBaseName(recTarget)
        StringLower, lowExe, baseExe
        if (baseExe = "" || IsSystemProcess(baseExe, recTarget) || SeenExe.HasKey(lowExe))
            continue
        SeenExe[lowExe] := true
        tag := IsBrowserExe(baseExe) ? "[Браузер] " : "[Недавнее] "
        if (IsBrowserExe(baseExe))
            BrowserItems.Push({Label: tag . baseExe, Target: recTarget})
        else
            RecentItems.Push({Label: tag . baseExe, Target: recTarget})
    }

    Loop, %A_AppData%\Microsoft\Windows\Recent\*.lnk
    {
        if (RecentItems.Length() >= 12)
            break
        FileGetShortcut, %A_LoopFileFullPath%, lnkTarget
        if (lnkTarget = "")
            continue
        SplitPath, lnkTarget, lnkFile,, lnkExt
        if (lnkExt != "exe" || IsSystemProcess(lnkFile, lnkTarget))
            continue
        StringLower, lowExe, lnkFile
        if (SeenExe.HasKey(lowExe))
            continue
        SeenExe[lowExe] := true
        if (IsBrowserExe(lnkFile))
            BrowserItems.Push({Label: "[Браузер] " . lnkFile, Target: lnkTarget})
        else
            RecentItems.Push({Label: "[Недавнее] " . lnkFile, Target: lnkTarget})
    }

    ; --- СБОРКА ИТОГОВОГО СПИСКА ---
    if (OpenWinItems.Length() > 0) {
        AppPickerList.Push({Label: "── 1. Открытые окна ──", Target: ""})
        for idx, it in OpenWinItems
            AppPickerList.Push(it)
    }

    if (BrowserItems.Length() > 0 || RecentItems.Length() > 0) {
        AppPickerList.Push({Label: "── 2. Браузеры и недавние ──", Target: ""})
        for idx, it in BrowserItems
            AppPickerList.Push(it)
        for idx, it in RecentItems
            AppPickerList.Push(it)
    }

    if (AppPickerList.Length() = 0) {
        AppPickerList.Push({Label: "Нет открытых программ (используйте Обзор .exe)", Target: ""})
    }
}

; ============================================================================
; ОКНО НАСТРОЕК (GUI 2) — СПОКОЙНЫЙ И ПРОСТОЙ ИНТЕРФЕЙС
; ============================================================================
OpenSettings:
    if (IsLagging)
        LagOff()
    if (SettingsOpen) {
        Gui, 2:Show
        return
    }
    SettingsOpen := true
    CapturingFor := ""
    TempAppList := []
    for idx, app in AppList {
        TempAppList.Push({Enabled: app.Enabled, Dir: app.Dir, Target: app.Target})
    }

    UnregisterHotkeys()

    Gui, 2:Destroy
    Gui, 2:Default
    Gui, 2:+AlwaysOnTop -MinimizeBox
    Gui, 2:Color, 0xF4F5F7, 0xFFFFFF
    Gui, 2:Font, s9 c1F2937, Segoe UI

    ; --- Раздел 1: Кого блокировать ---
    Gui, 2:Font, s10 Bold c111827
    Gui, 2:Add, Text, x16 y14 w540 h20, 1. Приложения для блокировки
    Gui, 2:Font, s9 Norm c4B5563
    Gui, 2:Add, Text, x16 y35 w540 h18, Выберите открытое окно или недавнюю программу, либо укажите .exe файл.

    Gui, 2:Font, s9 Norm c1F2937
    Gui, 2:Add, DropDownList, x16 y58 w350 vRunningProcIdx AltSubmit
    Gui, 2:Add, Button, x372 y57 w92 h24 gBtnAddFromPicker, + Добавить
    Gui, 2:Add, Button, x470 y57 w86 h24 gBtnRefreshProcs, Обновить

    Gui, 2:Add, Edit, x16 y89 w270 h23 vNewAppEdit, RobloxPlayerBeta.exe
    Gui, 2:Add, DropDownList, x292 y89 w74 vNewAppDir Choose1, out|in|both
    Gui, 2:Add, Button, x372 y88 w92 h25 gBtnAddApp, Добавить
    Gui, 2:Add, Button, x470 y88 w86 h25 gBtnBrowseExe, Обзор .exe

    Gui, 2:Add, ListView, x16 y122 w540 h132 vAppListView Checked Grid -Multi BackgroundFFFFFF c1F2937, Приложение|Трафик|Статус
    LV_ModifyCol(1, 350)
    LV_ModifyCol(2, 90)
    LV_ModifyCol(3, 80)
    RefreshSettingsListView()

    Gui, 2:Add, Button, x16 y260 w130 h24 gBtnToggleDir, Сменить трафик
    Gui, 2:Add, Button, x152 y260 w130 h24 gBtnRemoveApp, Удалить строку

    ; --- Раздел 2: Горячие клавиши ---
    Gui, 2:Font, s10 Bold c111827
    Gui, 2:Add, Text, x16 y298 w540 h20, 2. Горячие клавиши (клавиатура и кнопки мыши)
    Gui, 2:Font, s9 Norm c1F2937

    Gui, 2:Add, Text, x16 y326 w155 h20, Активация блокировки:
    Gui, 2:Add, Edit, x176 y323 w135 h23 vEditKeyTrigger, %KeyTrigger%
    Gui, 2:Add, Button, x318 y322 w130 h24 gCapTrigger, Поймать клавишу
    Gui, 2:Add, Button, x454 y322 w102 h24 gPresetTriggerM5, Mouse 5

    Gui, 2:Add, Text, x16 y355 w155 h20, Смена режима (1-5):
    Gui, 2:Add, Edit, x176 y352 w135 h23 vEditKeyMode, %KeyMode%
    Gui, 2:Add, Button, x318 y351 w130 h24 gCapMode, Поймать клавишу
    Gui, 2:Add, Button, x454 y351 w102 h24 gPresetModeV, Клавиша V

    Gui, 2:Add, Text, x16 y384 w155 h20, Открыть настройки:
    Gui, 2:Add, Edit, x176 y381 w135 h23 vEditKeySettings, %KeySettings%
    Gui, 2:Add, Button, x318 y380 w130 h24 gCapSettings, Поймать клавишу
    Gui, 2:Add, Button, x454 y380 w102 h24 gPresetSettingsF9, Клавиша F9

    Gui, 2:Add, Text, x16 y413 w155 h20, Быстрый выход:
    Gui, 2:Add, Edit, x176 y410 w135 h23 vEditKeyExit, %KeyExit%
    Gui, 2:Add, Button, x318 y409 w130 h24 gCapExit, Поймать клавишу
    Gui, 2:Add, Button, x454 y409 w102 h24 gPresetExitEnd, Клавиша End

    Gui, 2:Font, s8 Norm c2563EB
    Gui, 2:Add, Text, x16 y440 w540 h18 vCaptureStatusText, Нажмите «Поймать клавишу», затем любую клавишу, сочетание (Ctrl/Alt/Shift) или кнопку мыши.

    ; --- Раздел 3: Таймер и сохранение ---
    Gui, 2:Font, s9 Norm c1F2937
    Gui, 2:Add, Text, x16 y470 w115 h20, Свой импульс (мс):
    Gui, 2:Add, Edit, x134 y467 w68 h23 vEditCustomMs Number, %CustomPulseMs%
    Gui, 2:Add, Text, x214 y470 w128 h20, Авто-сброс (сек):
    Gui, 2:Add, Edit, x344 y467 w56 h23 vEditSafetySec Number, %SafetyTimeoutSec%
    Gui, 2:Add, Text, x412 y470 w80 h20, Прозр. OSD:
    Gui, 2:Add, Edit, x494 y467 w62 h23 vEditOpacity Number, %OsdTransparency%

    Gui, 2:Add, Button, x310 y508 w120 h30 gBtnSaveSettings Default, Сохранить
    Gui, 2:Add, Button, x436 y508 w120 h30 g2GuiClose, Отмена

    Gui, 2:Show, w572 h552, Настройки LagSwitchOSD
    Gosub, BtnRefreshProcs
return

RefreshSettingsListView() {
    global TempAppList
    Gui, 2:Default
    Gui, 2:ListView, AppListView
    LV_Delete()
    for idx, app in TempAppList {
        dirText := (app.Dir = "both") ? "IN + OUT" : (app.Dir = "in" ? "IN" : "OUT")
        stText := app.Enabled ? "Активно" : "Выкл."
        opt := app.Enabled ? "Check" : ""
        LV_Add(opt, app.Target, dirText, stText)
    }
}

SyncCheckboxesFromListView() {
    global TempAppList
    Gui, 2:Default
    Gui, 2:ListView, AppListView
    Loop, % TempAppList.Length() {
        TempAppList[A_Index].Enabled := (LV_GetNext(A_Index - 1, "Checked") = A_Index)
    }
}

BtnRefreshProcs:
    BuildSmartAppPickerList()
    ComboItems := ""
    FirstRealIdx := 1
    for idx, item in AppPickerList {
        ComboItems .= item.Label . "|"
        if (FirstRealIdx = 1 && item.Target != "")
            FirstRealIdx := idx
    }
    GuiControl, 2:, RunningProcIdx, |%ComboItems%
    GuiControl, 2:Choose, RunningProcIdx, %FirstRealIdx%
return

BtnAddFromPicker:
    Gui, 2:Submit, NoHide
    SyncCheckboxesFromListView()
    if (RunningProcIdx >= 1 && RunningProcIdx <= AppPickerList.Length()) {
        picked := AppPickerList[RunningProcIdx]
        if (picked.Target = "") {
            GuiControl, 2:, CaptureStatusText, Выберите приложение из списка (строки с ── это заголовки групп).
            return
        }
        TempAppList.Push({Enabled: true, Dir: NewAppDir, Target: picked.Target})
        RefreshSettingsListView()
    }
return

BtnAddApp:
    Gui, 2:Submit, NoHide
    SyncCheckboxesFromListView()
    NewTarget := Trim(NewAppEdit, " `t`r`n" . Chr(34))
    if (NewTarget = "")
        return
    TempAppList.Push({Enabled: true, Dir: NewAppDir, Target: NewTarget})
    RefreshSettingsListView()
return

BtnBrowseExe:
    Gui, 2:+OwnDialogs
    FileSelectFile, SelectedExe, 3,, Выберите .exe файл приложения, Программы (*.exe)
    if (SelectedExe != "") {
        GuiControl, 2:, NewAppEdit, %SelectedExe%
    }
return

BtnToggleDir:
    SyncCheckboxesFromListView()
    Gui, 2:Default
    Gui, 2:ListView, AppListView
    Row := LV_GetNext(0, "Focused")
    if (Row > 0 && Row <= TempAppList.Length()) {
        cur := TempAppList[Row].Dir
        TempAppList[Row].Dir := (cur = "out") ? "in" : ((cur = "in") ? "both" : "out")
        RefreshSettingsListView()
    }
return

BtnRemoveApp:
    SyncCheckboxesFromListView()
    Gui, 2:Default
    Gui, 2:ListView, AppListView
    Row := LV_GetNext(0, "Focused")
    if (Row > 0 && Row <= TempAppList.Length()) {
        TempAppList.RemoveAt(Row)
        RefreshSettingsListView()
    }
return

; --- Захват клавиши или кнопки мыши ---
CapTrigger:
    StartKeyCapture("EditKeyTrigger")
return
CapMode:
    StartKeyCapture("EditKeyMode")
return
CapSettings:
    StartKeyCapture("EditKeySettings")
return
CapExit:
    StartKeyCapture("EditKeyExit")
return

PresetTriggerM5:
    GuiControl, 2:, EditKeyTrigger, XButton2
return
PresetModeV:
    GuiControl, 2:, EditKeyMode, v
return
PresetSettingsF9:
    GuiControl, 2:, EditKeySettings, F9
return
PresetExitEnd:
    GuiControl, 2:, EditKeyExit, End
return

StartKeyCapture(targetCtrl) {
    global CapturingFor
    CapturingFor := targetCtrl
    GuiControl, 2:, CaptureStatusText, Ожидание: нажмите любую клавишу (можно с Ctrl/Alt/Shift) или кнопку мыши (ESC — отмена)...
    SetTimer, PollKeyCapture, 15
}

PollKeyCapture:
    DoKeyCaptureTick()
return

DoKeyCaptureTick() {
    global CapturingFor, SettingsOpen
    if (CapturingFor = "" || !SettingsOpen) {
        SetTimer, PollKeyCapture, Off
        return
    }
    if (GetKeyState("Escape", "P")) {
        SetTimer, PollKeyCapture, Off
        CapturingFor := ""
        GuiControl, 2:, CaptureStatusText, Захват отменён.
        return
    }

    mods := ""
    if (GetKeyState("Ctrl", "P"))
        mods .= "^"
    if (GetKeyState("Alt", "P"))
        mods .= "!"
    if (GetKeyState("Shift", "P"))
        mods .= "+"

    static MouseButtons := ["XButton2", "XButton1", "MButton", "RButton"]
    for idx, btn in MouseButtons {
        if (GetKeyState(btn, "P")) {
            FinishKeyCapture(mods . btn)
            return
        }
    }

    static KeysToCheck := ["a","b","c","d","e","f","g","h","i","j","k","l","m","n","o","p","q","r","s","t","u","v","w","x","y","z"
        ,"0","1","2","3","4","5","6","7","8","9"
        ,"F1","F2","F3","F4","F5","F6","F7","F8","F9","F10","F11","F12"
        ,"Space","Tab","CapsLock","Enter","Backspace","Insert","Delete","Home","End","PgUp","PgDn"
        ,"Up","Down","Left","Right"
        ,"Numpad0","Numpad1","Numpad2","Numpad3","Numpad4","Numpad5","Numpad6","Numpad7","Numpad8","Numpad9"
        ,"[","]",";","'",",",".","/","\","-","="]

    for idx, k in KeysToCheck {
        if (GetKeyState(k, "P")) {
            FinishKeyCapture(mods . k)
            return
        }
    }
}

FinishKeyCapture(capturedKey) {
    global CapturingFor
    SetTimer, PollKeyCapture, Off
    target := CapturingFor
    CapturingFor := ""
    GuiControl, 2:, %target%, %capturedKey%
    GuiControl, 2:, CaptureStatusText, % "Назначена клавиша: " . FormatHotkeyDisplay(capturedKey) . " (" . capturedKey . ")"
}

BtnSaveSettings:
    Gui, 2:Submit, NoHide
    SyncCheckboxesFromListView()

    KeyTrigger := Trim(EditKeyTrigger)
    KeyMode := Trim(EditKeyMode)
    KeySettings := Trim(EditKeySettings)
    KeyExit := Trim(EditKeyExit)

    if (EditCustomMs >= 10)
        CustomPulseMs := Floor(EditCustomMs)
    if (EditSafetySec >= 0)
        SafetyTimeoutSec := Floor(EditSafetySec)
    if (EditOpacity >= 80 && EditOpacity <= 255)
        OsdTransparency := Floor(EditOpacity)

    AppList := []
    for idx, app in TempAppList {
        AppList.Push({Enabled: app.Enabled, Dir: app.Dir, Target: app.Target})
    }

    SaveSettingsToIni()
    WinSet, Transparent, %OsdTransparency%, ahk_id %hOsdWnd%
    Gui, 2:Destroy
    SettingsOpen := false
    CapturingFor := ""
    SetTimer, PollKeyCapture, Off
    RegisterHotkeys()
    UpdateOSD()
return

2GuiClose:
2GuiEscape:
    SetTimer, PollKeyCapture, Off
    CapturingFor := ""
    SettingsOpen := false
    Gui, 2:Destroy
    RegisterHotkeys()
return

; ============================================================================
; ОСНОВНАЯ ЛОГИКА ОВЕРЛЕЯ И ЛАГ-СВИТЧА (СОХРАНЕНА ОСНОВА ОРИГИНАЛА)
; ============================================================================
ClearAllRulesMenu:
    LagOff()
return

GuiClose:
    ExitApp
return

ExitCleanup(ExitReason, ExitCode) {
    ClearFirewallRules()
}

ClickModeText:
    if (CurrentMode = 5) {
        CurrentSec := CustomPulseMs / 1000
        InputBox, UserInput, Настройка импульса, Введи время задержки в секундах:`n(Например: 0.5 или 1.2 или 0.8),, 260, 140,,,,, %CurrentSec%
        if (!ErrorLevel && UserInput != "") {
            StringReplace, UserInput, UserInput, `,, ., All
            if UserInput is number
            {
                CustomPulseMs := Floor(UserInput * 1000)
                if (CustomPulseMs < 10)
                    CustomPulseMs := 10
                SaveSettingsToIni()
                UpdateOSD()
            }
        }
    }
return

WM_LBUTTONDOWN() {
    global SettingsOpen, hOsdWnd
    if (!SettingsOpen && A_Gui = 1 && A_GuiControl != "BtnSet" && A_GuiControl != "BtnClose" && A_GuiControl != "ModeText" && A_GuiControl != "TargetsText") {
        PostMessage, 0xA1, 2,,, ahk_id %hOsdWnd%
    }
}

CycleModeHotkey:
    Critical
    CurrentMode++
    if (CurrentMode > 5)
        CurrentMode := 1
    UpdateOSD()
return

TriggerDown:
    Critical
    if (CurrentMode = 1) {
        if (!IsLagging) {
            LagOn()
        }
    } else if (CurrentMode = 2) {
        if (IsLagging) {
            LagOff()
        } else {
            LagOn()
        }
    } else if (CurrentMode = 3) {
        if (!IsLagging) {
            LagOn()
            SetTimer, AutoLagOff, -100
        }
    } else if (CurrentMode = 4) {
        if (!IsLagging) {
            LagOn()
            SetTimer, AutoLagOff, -3000
        }
    } else if (CurrentMode = 5) {
        if (!IsLagging) {
            LagOn()
            SetTimer, AutoLagOff, -%CustomPulseMs%
        }
    }
return

TriggerUp:
    Critical
    if (CurrentMode = 1 && IsLagging) {
        LagOff()
    }
return

AutoLagOff:
    LagOff()
return

ResolveAppPath(target) {
    if (InStr(target, "\") || InStr(target, "/")) {
        return target
    }
    WinGet, ProcPath, ProcessPath, ahk_exe %target%
    if (ProcPath != "")
        return ProcPath
    try {
        for proc in ComObjGet("winmgmts:").ExecQuery("Select ExecutablePath from Win32_Process where Name='" . target . "'") {
            if (proc.ExecutablePath != "")
                return proc.ExecutablePath
        }
    }
    return ""
}

ClearFirewallRules() {
    global ActiveRuleNames
    Run, netsh advfirewall firewall delete rule name="RobloxLagSwitch",, Hide
    for idx, ruleName in ActiveRuleNames {
        Run, netsh advfirewall firewall delete rule name="%ruleName%",, Hide
    }
    ActiveRuleNames := []
}

LagOn() {
    global IsLagging, StartTime, CurrentTimerColor, LastTimerText, AppList, ActiveRuleNames
    IsLagging := true
    StartTime := A_TickCount
    CurrentTimerColor := ""
    LastTimerText := ""
    SetTimer, UpdateTimer, 50
    UpdateOSD()

    ClearFirewallRules()
    for idx, app in AppList {
        if (!app.Enabled)
            continue
        AppPath := ResolveAppPath(app.Target)
        if (AppPath != "") {
            if (app.Dir = "both") {
                rOut := "AHKLagSwitch_" . idx . "_OUT"
                rIn := "AHKLagSwitch_" . idx . "_IN"
                ActiveRuleNames.Push(rOut)
                ActiveRuleNames.Push(rIn)
                Run, netsh advfirewall firewall add rule name="%rOut%" dir=out action=block program="%AppPath%",, Hide
                Run, netsh advfirewall firewall add rule name="%rIn%" dir=in action=block program="%AppPath%",, Hide
            } else {
                rName := "AHKLagSwitch_" . idx
                ActiveRuleNames.Push(rName)
                dirVal := (app.Dir = "in") ? "in" : "out"
                Run, netsh advfirewall firewall add rule name="%rName%" dir=%dirVal% action=block program="%AppPath%",, Hide
            }
        }
    }
}

LagOff() {
    global IsLagging, CurrentTimerColor, LastTimerText
    IsLagging := false
    SetTimer, UpdateTimer, Off
    SetTimer, AutoLagOff, Off
    CurrentTimerColor := ""
    LastTimerText := ""
    UpdateOSD()
    ClearFirewallRules()
}

; --- Динамическое обновление секундомера и цвета ---
UpdateTimer:
    if (!IsLagging)
        return

    Elapsed := (A_TickCount - StartTime) / 1000

    if (SafetyTimeoutSec > 0 && Elapsed >= SafetyTimeoutSec) {
        LagOff()
        return
    }

    ScaleMax := (SafetyTimeoutSec > 0) ? SafetyTimeoutSec : 19.0
    Ratio := Elapsed / ScaleMax
    rVal := Floor(255 * Ratio)
    gVal := Floor(255 * (1 - Ratio))

    if (rVal > 255)
        rVal := 255
    if (gVal < 0)
        gVal := 0

    ColorHex := Format("0x{:02X}{:02X}00", rVal, gVal)
    NewText := "TIMER: " . Format("{:.1f}", Elapsed) . "s"

    if (ColorHex != CurrentTimerColor) {
        CurrentTimerColor := ColorHex
        Gui, 1:Font, c%ColorHex%
        GuiControl, 1:Font, TimerText
    }

    if (NewText != LastTimerText) {
        LastTimerText := NewText
        GuiControl, 1:Text, TimerText, %NewText%
    }
return

UpdateOSD() {
    global CurrentMode, IsLagging, CustomPulseMs, KeyTrigger, KeyMode, KeySettings, AppList

    TrigLabel := FormatHotkeyDisplay(KeyTrigger)
    ModeLabel := FormatHotkeyDisplay(KeyMode)
    SetLabel := FormatHotkeyDisplay(KeySettings)

    if (CurrentMode = 1) {
        GuiControl, 1:Text, ModeText, % "MODE: HOLD (" . TrigLabel . ") [" . ModeLabel . "]"
    } else if (CurrentMode = 2) {
        GuiControl, 1:Text, ModeText, % "MODE: TOGGLE (" . TrigLabel . ") [" . ModeLabel . "]"
    } else if (CurrentMode = 3) {
        GuiControl, 1:Text, ModeText, % "MODE: PULSE 0.1s [" . ModeLabel . "]"
    } else if (CurrentMode = 4) {
        GuiControl, 1:Text, ModeText, % "MODE: PULSE 3.0s [" . ModeLabel . "]"
    } else if (CurrentMode = 5) {
        CustomSec := CustomPulseMs / 1000
        GuiControl, 1:Text, ModeText, % "MODE: PULSE " . Format("{:.1f}", CustomSec) . "s [CLICK]"
    }

    ArmedCount := 0
    for idx, app in AppList {
        if (app.Enabled)
            ArmedCount++
    }
    GuiControl, 1:Text, TargetsText, % "APPS: " . ArmedCount . " armed [" . SetLabel . "]"

    if (IsLagging) {
        GuiControl, 1:Text, StatusText, STATUS: [ FROZEN ]
        Gui, 1:Font, c0xF87171
        GuiControl, 1:Font, StatusText
    } else {
        GuiControl, 1:Text, StatusText, STATUS: [ NORMAL ]
        Gui, 1:Font, c0x4ADE80
        GuiControl, 1:Font, StatusText
        Gui, 1:Font, c0x4ADE80
        GuiControl, 1:Font, TimerText
        GuiControl, 1:Text, TimerText, TIMER: 0.0s
    }
}
