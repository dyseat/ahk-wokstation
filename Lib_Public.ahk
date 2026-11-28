; ============================================================
; Lib_Public.ahk - 公共辅助函数
; 供主文件与两个标签页模块共用 (由 Workstation.ahk #Include)
; 均为无副作用/纯工具函数, 不依赖 GUI 控件
; ============================================================

; ---- 提示清理 ----
RemoveToolTip() {
    ToolTip()
}

RemoveTrayTip() {
    TrayTip()
}

; ---- 快捷键显示 / 规范化 ----
; 快捷键符号 → 可读文字
GetHotkeyDisplay(hk) {
    d := ""
    if (InStr(hk, "^"))
        d .= "Ctrl+"
    if (InStr(hk, "!"))
        d .= "Alt+"
    if (InStr(hk, "+"))
        d .= "Shift+"
    if (InStr(hk, "#"))
        d .= "Win+"
    keyOnly := RegExReplace(hk, "^[\^!+#]*")
    ; vkXX 虚拟键码友好化 (如 vkC1 → 可识别键名, 否则显示 VK:0xC1)
    if RegExMatch(keyOnly, "^[Vv][Kk]([0-9A-Fa-f]+)$", &m) {
        name := ""
        try name := GetKeyName(keyOnly)
        if (name = "" || name = keyOnly)
            name := "VK:0x" . m[1]
        keyOnly := name
    }
    d .= keyOnly
    return d
}

; 规范化快捷键字符串, 用于去重 (修饰键固定顺序 + 主键小写)
NormalizeHotkey(hk) {
    mods := ""
    if (InStr(hk, "^"))
        mods .= "^"
    if (InStr(hk, "!"))
        mods .= "!"
    if (InStr(hk, "+"))
        mods .= "+"
    if (InStr(hk, "#"))
        mods .= "#"
    key := RegExReplace(hk, "[\^!+#]")
    return mods . StrLower(key)
}

; ---- 物理键 / 扫描码换算 ----
; 将单个键名或 SC 码统一换算为扫描码 (扫描码用于比较"是否为同一物理键")
KeyToScan(k) {
    k := Trim(k)
    if (k = "")
        return ""
    try {
        if RegExMatch(k, "^[Ss][Cc]([0-9A-Fa-f]+)$", &m)
            sc := GetKeySC("sc" . m[1])
        else
            sc := GetKeySC(k)
        return sc ? sc : ""
    } catch {
        return ""
    }
}

; 取出快捷键的"主键"(去掉修饰键)的扫描码
ShortcutBaseScan(hk) {
    key := RegExReplace(hk, "[\^!+#]")
    if (key = "")
        return ""
    return KeyToScan(key)
}

; ---- 运行模式 / 路径 / 参数 ----
; 模式代码 → 显示文字
GetModeDisplay(mode) {
    if (mode = "cmd")
        return "CMD"
    else if (mode = "hide")
        return "隐藏"
    else
        return "正常"
}

; 路径含空格时自动加引号
QuotePath(path) {
    path := Trim(path)
    if (SubStr(path, 1, 1) = "`"")
        return path
    if (InStr(path, " "))
        return "`"" . path . "`""
    return path
}

; 转义参数中的 cmd 元字符
; 注意: 必须先转义 ^ (翻倍), 再用 ^ 前缀转义其他元字符, 顺序不可调换
EscapeArgs(args) {
    args := StrReplace(args, "^", "^^")
    args := StrReplace(args, "&", "^&")
    args := StrReplace(args, "|", "^|")
    args := StrReplace(args, "<", "^<")
    args := StrReplace(args, ">", "^>")
    return args
}

; ---- 退出保护 ----
; 退出/重载时释放所有修饰键, 避免映射键卡在按下状态
ReleaseHeldModifiers(reason, code) {
    try Send("{Blind}{LShift up}{RShift up}{LCtrl up}{RCtrl up}{LAlt up}{RAlt up}{LWin up}{RWin up}")
    return 0
}
