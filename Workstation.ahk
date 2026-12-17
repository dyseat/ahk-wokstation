#SingleInstance Force

SetWorkingDir(A_ScriptDir)

; ============================================================
; 统一工作站 - 快捷键 & 热键管理器
; AutoHotkey v2   (Windows 10 / 11)
; ------------------------------------------------------------
; 主文件: 入口 / 主界面(标签页) / 托盘菜单 / 设置
; 模块:
;   Lib_Public.ahk    公共辅助函数 (显示/规范化/扫描码/路径/参数等)
;   WS_Shortcut.ahk   快捷键标签页
;   WS_Remap.ahk      热键映射标签页
;   Lib_Drag.ahk      ListView 拖拽排序 (插入高亮 / 光标)
; 本文件结构:
;   1. 全局变量与初始化
;   2. 配置加载 / 保存
;   3. 托盘菜单
;   4. 主界面(标签页)与事件
;   5. 设置窗口
; ============================================================

#Include Lib_Public.ahk
#Include WS_Shortcut.ahk
#Include WS_Remap.ahk
#Include Lib_Drag.ahk

; ---- 配置文件路径 ----
global ConfigFile := A_ScriptDir . "\Workstation.ini"

; ---- 主界面全局变量 ----
global MainGuiCreated := false
global MainGui        := 0
global MainTab        := 0

; ---- 设置 ----
global StartupHide   := true
global ToggleHotkey  := "^!l"
global SettingsGui   := 0

; ---- 初始化 ----
LoadConfig()
RegisterAllHotkeys()
RegisterAllRemaps()
SetupTray()

; 显示/隐藏主界面的快捷键 (配置非法时不要让整个脚本崩溃)
try Hotkey(ToggleHotkey, ToggleMainGui, "On")
catch {
    ToolTip("显示/隐藏主界面快捷键 `"" . ToggleHotkey . "`" 注册失败, 请在设置中修改")
    SetTimer(RemoveToolTip, -5000)
}

; 退出/重载前释放可能仍处于按下状态的修饰键, 防止"卡键"
OnExit(ReleaseHeldModifiers)

; 启动行为: 隐藏到托盘或显示主界面
if (StartupHide) {
    TrayTip("按 " . GetHotkeyDisplay(ToggleHotkey) . " 显示主界面", "统一工作站已启动", 1)
    SetTimer(RemoveTrayTip, -2000)
} else {
    ShowMainGui()
}


; ============================================================
;  配置加载 / 保存 (协调两个模块)
; ============================================================
LoadConfig() {
    global ConfigFile
    if (!FileExist(ConfigFile)) {
        CreateDefaultConfig()
    } else {
        LoadShortcuts()
        LoadRemaps()
    }
    LoadSettings()
}

CreateDefaultConfig() {
    CreateDefaultShortcuts()
    SaveConfig()
}

SaveConfig() {
    global ConfigFile
    tempFile := ConfigFile . ".tmp"
    if (FileExist(tempFile))
        FileDelete(tempFile)
    SaveShortcuts(tempFile)
    SaveRemaps(tempFile)
    SaveSettings(tempFile)
    ; 保存前备份旧配置, 防止误操作丢失
    if (FileExist(ConfigFile))
        FileCopy(ConfigFile, ConfigFile . ".bak", 1)
    FileMove(tempFile, ConfigFile, 1)
}

LoadSettings() {
    global ConfigFile, StartupHide, ToggleHotkey
    StartupHide  := IniRead(ConfigFile, "Settings", "startup_hide", "1") = "1"
    ToggleHotkey := IniRead(ConfigFile, "Settings", "toggle_hotkey", "^!l")
}

SaveSettings(tempFile) {
    global StartupHide, ToggleHotkey
    IniWrite(StartupHide ? "1" : "0", tempFile, "Settings", "startup_hide")
    IniWrite(ToggleHotkey, tempFile, "Settings", "toggle_hotkey")
}


; ============================================================
;  托盘菜单
; ============================================================
SetupTray() {
    A_TrayMenu.Delete()
    TraySetIcon(A_WinDir . "\System32\imageres.dll", 109)
    A_TrayMenu.Add("打开工作站(&O)", ShowMainGui)
    A_TrayMenu.Add()
    A_TrayMenu.Add("窗口信息 (Window Spy)", OpenWindowSpy)
    A_TrayMenu.Add("脚本主窗口 (调试)", ShowScriptMainWindow)
    A_TrayMenu.Add()
    A_TrayMenu.Add("重新加载(&R)", ReloadScript)
    A_TrayMenu.Add()
    A_TrayMenu.Add("退出(&X)", (*) => ExitApp())
    A_TrayMenu.Default := "打开工作站(&O)"
    A_IconTip := "统一工作站 (" . GetHotkeyDisplay(ToggleHotkey) . " 显示/隐藏)"
}


; ============================================================
;  显示/隐藏主界面 (Ctrl+Alt+L)
; ============================================================
ToggleMainGui(*) {
    global MainGui, MainGuiCreated
    if (!MainGuiCreated) {
        ShowMainGui()
        return
    }
    if (DllCall("IsWindowVisible", "ptr", MainGui.Hwnd))
        MainGui.Hide()
    else
        MainGui.Show()
}


; ============================================================
;  主界面 (标签页)
; ============================================================
ShowMainGui(*) {
    global MainGui, MainGuiCreated, MainTab

    if (MainGuiCreated) {
        MainGui.Show()
        return
    }

    MainGui := Gui("+Resize", "统一工作站")
    MainGui.SetFont("s10", "Microsoft YaHei")
    MainGui.OnEvent("Close", MainGuiClose)
    MainGui.OnEvent("Escape", MainGuiEscape)
    MainGui.OnEvent("Size", MainGuiSize)

    ; 标签页控件
    MainTab := MainGui.Add("Tab3", "w800 h430 vMainTab", ["快捷键", "热键"])
    MainTab.OnEvent("Change", OnTabChange)

    ; Tab 1: 快捷键
    MainTab.UseTab(1)
    ShowShortcutTab(MainGui)

    ; Tab 2: 热键
    MainTab.UseTab(2)
    ShowRemapTab(MainGui)

    ; 状态栏 + 通用按钮 (标签页之外)
    MainTab.UseTab(0)
    MainGui.Add("Text", "xm vStatusText w400 h20 cGray", "就绪")
    MainGui.Add("Button", "x+10 w90 h20 vBtnConfig", "设置").OnEvent("Click", OpenSettings)
    MainGui.Add("Button", "x+10 w90 h20 vBtnReload", "重载").OnEvent("Click", ReloadScript)

    MainGui.Show("w820 h500")
    MainGuiCreated := true

    RefreshShortcutList()
}

OnTabChange(*) {
    global MainTab, MainGui
    if (MainTab.Value = 1)
        RefreshShortcutList()
    else if (MainTab.Value = 2)
        RefreshRemapList()
    ; 强制重绘窗口及所有子控件, 解决 Tab3 切换后内容不显示的问题
    ; RDW_INVALIDATE(0x01) | RDW_UPDATENOW(0x04) | RDW_ALLCHILDREN(0x80)
    DllCall("RedrawWindow", "ptr", MainGui.Hwnd, "ptr", 0, "ptr", 0, "uint", 0x85)
}


; ============================================================
;  主界面事件
; ============================================================
MainGuiClose(*) {
    global MainGui
    MainGui.Hide()
}

MainGuiEscape(*) {
    global MainGui
    MainGui.Hide()
}

MainGuiSize(guiObj, minMax, width, height) {
    if (minMax = 1)  ; 最小化
        return
    newW := Max(320, width - 20)
    newH := Max(200, height - 80)
    try guiObj["MainTab"].Move(, , newW, newH)
    lvH := Max(60, newH - 90)
    try guiObj["ItemList"].Move(, , Max(60, newW - 30), lvH)
    try guiObj["RemapList"].Move(, , Max(60, newW - 30), lvH)
    ; 标签页内操作按钮紧跟 ListView 下方
    btnY := newH - 40
    try guiObj["BtnAdd1"].Move(, btnY)
    try guiObj["BtnEdit1"].Move(, btnY)
    try guiObj["BtnDel1"].Move(, btnY)
    try guiObj["BtnTest1"].Move(, btnY)
    try guiObj["BtnUp1"].Move(, btnY)
    try guiObj["BtnDown1"].Move(, btnY)
    try guiObj["BtnAdd2"].Move(, btnY)
    try guiObj["BtnEdit2"].Move(, btnY)
    try guiObj["BtnDel2"].Move(, btnY)
    try guiObj["BtnUp2"].Move(, btnY)
    try guiObj["BtnDown2"].Move(, btnY)
    ; 底部按钮右对齐, 防止状态文字重叠
    btnW := 90, btnGap := 10, margin := 10
    reloadX  := width - margin - btnW
    configX  := reloadX - btnGap - btnW
    try guiObj["BtnReload"].Move(reloadX, , btnW)
    try guiObj["BtnConfig"].Move(configX, , btnW)
    try guiObj["StatusText"].Move(, , Max(60, configX - btnGap - margin))
}


; ============================================================
;  其他操作
; ============================================================
OpenSettings(*) {
    global MainGui, SettingsGui, StartupHide, ToggleHotkey

    SettingsGui := Gui("+ToolWindow", "设置")
    SettingsGui.SetFont("s10", "Microsoft YaHei")
    SettingsGui.OnEvent("Close", SettingsGuiClose)
    SettingsGui.OnEvent("Escape", SettingsCancel)

    SettingsGui.Add("CheckBox", "vStartupHideCheck w300", "启动时隐藏到托盘").Value := StartupHide
    SettingsGui.Add("Text", "xm y+20", "显示/隐藏主界面快捷键:")
    SettingsGui.Add("Hotkey", "w200 vhkToggle", ToggleHotkey)

    SettingsGui.Add("Button", "xm y+20 w80 default", "确定").OnEvent("Click", SettingsOk)
    SettingsGui.Add("Button", "x+10 w80", "取消").OnEvent("Click", SettingsCancel)

    SettingsGui.Show("w360 h180")
    MainGui.Opt("+Disabled")
}

SettingsOk(*) {
    global MainGui, SettingsGui, StartupHide, ToggleHotkey

    StartupHide := SettingsGui["StartupHideCheck"].Value
    newHk := SettingsGui["hkToggle"].Value
    if (newHk != "" && newHk != ToggleHotkey) {
        try Hotkey(ToggleHotkey, ToggleMainGui, "Off")
        ToggleHotkey := newHk
        try Hotkey(ToggleHotkey, ToggleMainGui, "On")
    }

    MainGui.Opt("-Disabled")
    SettingsGui.Destroy()

    SaveConfig()
}

SettingsCancel(*) {
    global MainGui, SettingsGui
    MainGui.Opt("-Disabled")
    SettingsGui.Destroy()
}

SettingsGuiClose(*) {
    global MainGui, SettingsGui
    MainGui.Opt("-Disabled")
    SettingsGui.Destroy()
}

ReloadScript(*) {
    Reload()
}




; ============================================================
;  托盘右键菜单扩展: Window Spy / 脚本主窗口
; ============================================================

; 打开 AutoHotkey 自带的 Window Spy (随 AHK 附带的 WindowSpy.ahk)
OpenWindowSpy(*) {
    SplitPath(A_AhkPath, , &ahkDir)
    candidates := [ahkDir . "\WindowSpy.ahk", ahkDir . "\..\WindowSpy.ahk", A_ProgramFiles . "\AutoHotkey\WindowSpy.ahk"]
    winSpy := ""
    for i, p in candidates {
        if FileExist(p) {
            winSpy := p
            break
        }
    }
    if (winSpy = "") {
        MsgBox("未找到 WindowSpy.ahk。`n已尝试在 AutoHotkey 安装目录中查找。`n`n也可从「开始菜单 → AutoHotkey → Window Spy」直接打开。", "Window Spy", 48)
        return
    }
    try {
        Run('"' . A_AhkPath . '" "' . winSpy . '"')
    } catch as e {
        MsgBox("启动 Window Spy 失败:`n" . e.Message, "Window Spy", 48)
    }
}

; 打开脚本主窗口 (即双击托盘图标弹出的那个调试窗口)
ShowScriptMainWindow(*) {
    try {
        WinShow("ahk_id " . A_ScriptHwnd)
        WinActivate("ahk_id " . A_ScriptHwnd)
    } catch as e {
        MsgBox("无法打开脚本主窗口:`n" . e.Message, "脚本主窗口", 48)
    }
}
