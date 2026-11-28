; ============================================================
; WS_Remap.ahk - 热键标签页 (按键重映射)
; 支持非标准按键 (SC 扫描码)、多键映射 (最多 3+3, 用 + 连接)
; 例如: SC7B→LShift   SC7B+SC29→LShift+Tab
; 结构: 全局变量 → 配置读写 → 注册/注销 → 回调
;       → 标签页UI → 列表刷新 → 增删改/排序 → 编辑对话框 → 按键捕获
; ============================================================

; ---- 热键映射模块全局变量 ----
global Remaps           := []      ; 映射数组 {source, target}
global RemapLV          := 0       ; 热键 ListView
global EditingRemapIndex := 0      ; 0 = 添加, >0 = 编辑第 N 行
global RemapEditGui     := 0       ; 编辑对话框
global RemapTargets     := Map()   ; 运行时映射表 (热键串 → 目标键数组)
global RegisteredRemaps := Map()   ; 实际已成功注册的映射热键 (热键串 → 回调), 注销时以此为准

; ---- 按键捕获全局变量 ----
global KeyCapturing    := false
global CapturedSCCode  := ""
global KeyHookHandle   := 0
global KeyHookCallback := 0
global CaptureMode     := "source"  ; "source" 或 "target"


; ============================================================
;  配置加载 / 保存 (热键映射部分)
; ============================================================
LoadRemaps() {
    global ConfigFile, Remaps
    Remaps := []
    count := Integer(IniRead(ConfigFile, "Settings", "remap_count", "0"))
    if (count = 0)
        count := 9999  ; 兼容旧配置: 无计数变量时用哨兵值检测
    Loop count {
        idx := A_Index
        source := IniRead(ConfigFile, "Remap" . idx, "source", "__END__")
        if (source = "__END__")
            break
        target := IniRead(ConfigFile, "Remap" . idx, "target", "")
        note   := IniRead(ConfigFile, "Remap" . idx, "note", "")
        Remaps.Push({source:source, target:target, note:note})
    }
}

SaveRemaps(tempFile) {
    global Remaps
    IniWrite(Remaps.Length, tempFile, "Settings", "remap_count")
    for i, remap in Remaps {
        IniWrite(remap.source, tempFile, "Remap" . i, "source")
        IniWrite(remap.target, tempFile, "Remap" . i, "target")
        if (remap.note != "")
            IniWrite(remap.note, tempFile, "Remap" . i, "note")
    }
}


; ============================================================
;  热键映射注册 / 注销
; ============================================================
RegisterAllRemaps() {
    global Remaps, RemapTargets, RegisteredRemaps
    RemapTargets := Map()
    RegisteredRemaps := Map()
    failed := ""
    for i, remap in Remaps {
        source := remap.source
        target := remap.target
        if (source = "" || target = "")
            continue
        ; 解析多键 (用 + 分隔)
        srcKeys := StrSplit(source, "+")
        tgtKeys := StrSplit(target, "+")
        cleanSrc := [], cleanTgt := []
        for j, k in srcKeys {
            if (k != "")
                cleanSrc.Push(k)
        }
        for j, k in tgtKeys {
            if (k != "")
                cleanTgt.Push(k)
        }
        if (cleanSrc.Length = 0 || cleanTgt.Length = 0)
            continue
        if (cleanSrc.Length = 1) {
            ; 单源键: 注册按下 + 弹起
            hkDown := "*" . cleanSrc[1]
            hkUp := "*" . cleanSrc[1] . " up"
            RemapTargets[hkDown] := cleanTgt
            RemapTargets[hkUp] := cleanTgt
            try {
                Hotkey(hkDown, RemapKeyDown, "On")
                RegisteredRemaps[hkDown] := RemapKeyDown
            } catch {
                failed .= source . "→" . target . "  "
            }
            try {
                Hotkey(hkUp, RemapKeyUp, "On")
                RegisteredRemaps[hkUp] := RemapKeyUp
            } catch {
                failed .= source . "→" . target . "  "
            }
        } else {
            ; 多源键: 注册组合键 (AHK & 语法, 无弹起事件)
            ; 注意: 自定义组合键 (key1 & key2) 不支持 * 通配前缀, 加上会导致注册失败
            hkStr := cleanSrc[1]
            Loop cleanSrc.Length - 1 {
                hkStr .= " & " . cleanSrc[A_Index + 1]
            }
            RemapTargets[hkStr] := cleanTgt
            try {
                Hotkey(hkStr, RemapKeyDown, "On")
                RegisteredRemaps[hkStr] := RemapKeyDown
            } catch {
                failed .= source . "→" . target . "  "
            }
        }
    }
    if (failed != "") {
        ToolTip("以下热键映射注册失败, 请检查或删除:`n" . failed)
        SetTimer(RemoveToolTip, -5000)
    }
}

UnregisterAllRemaps() {
    global RegisteredRemaps
    ; 以"实际注册过的映射键"为准注销, 避免先删除数据项导致旧映射残留在系统中
    for hk, fn in RegisteredRemaps {
        try Hotkey(hk, fn, "Off")
    }
    RegisteredRemaps := Map()
}


; ============================================================
;  热键映射回调 (按下 / 弹起)
; ============================================================
; 按顺序发送目标键"按下"
SendTargetsDown(targets) {
    for j, t in targets
        Send("{" . t . " down}")
}

; 反序发送目标键"弹起" (与按下顺序相反, 保证组合键正确释放)
SendTargetsUp(targets) {
    i := targets.Length
    while (i > 0) {
        Send("{" . targets[i] . " up}")
        i -= 1
    }
}

RemapKeyDown(*) {
    global RemapTargets
    hk := A_ThisHotkey
    if (RemapTargets.Has(hk)) {
        targets := RemapTargets[hk]
        if (InStr(hk, " & ")) {
            ; 组合键: AHK 自定义组合键只有"按下"事件, 故在此一次性完成按下+弹起
            SendTargetsDown(targets)
            SendTargetsUp(targets)
        } else {
            ; 单键: 仅按下, 弹起由对应的 RemapKeyUp 处理, 以支持按住来源键
            SendTargetsDown(targets)
        }
    }
}

RemapKeyUp(*) {
    global RemapTargets
    hk := A_ThisHotkey
    if (RemapTargets.Has(hk)) {
        SendTargetsUp(RemapTargets[hk])
    }
}


; ============================================================
;  热键标签页 UI
; ============================================================
ShowRemapTab(MainGui) {
    global RemapLV

    RemapLV := MainGui.Add("ListView", "w770 h340 vRemapList -Multi", ["#", "源键 (SC码)", "目标键", "描述"])
    RemapLV.OnEvent("DoubleClick", RemapDoubleClick)

    MainGui.Add("Button", "x25 y390 w90 h30 vBtnAdd2", "添加").OnEvent("Click", AddRemap)
    MainGui.Add("Button", "x+10 w90 h30 vBtnEdit2", "编辑").OnEvent("Click", EditRemap)
    MainGui.Add("Button", "x+10 w90 h30 vBtnDel2", "删除").OnEvent("Click", DeleteRemap)
    MainGui.Add("Button", "x+10 w90 h30 vBtnUp2", "上移").OnEvent("Click", MoveRemapUp)
    MainGui.Add("Button", "x+10 w90 h30 vBtnDown2", "下移").OnEvent("Click", MoveRemapDown)
}

RemapDoubleClick(lv, row) {
    if (row = 0)  ; 空白处双击
        return
    EditRemap()
}

RefreshRemapList() {
    global RemapLV, Remaps, MainGui
    RemapLV.Delete()
    for i, remap in Remaps {
        RemapLV.Add("", i, remap.source, remap.target, remap.note)
    }
    RemapLV.ModifyCol(1, 40)
    RemapLV.ModifyCol(2, 180)
    RemapLV.ModifyCol(3, 180)
    RemapLV.ModifyCol(4, 250)

    MainGui["StatusText"].Value := "共 " . Remaps.Length . " 个热键映射  |  双击列表项可编辑"
}


; ============================================================
;  增删改 / 排序
; ============================================================
AddRemap(*) {
    global EditingRemapIndex
    EditingRemapIndex := 0
    ShowRemapEditGui()
}

EditRemap(*) {
    global RemapLV, EditingRemapIndex
    selRow := RemapLV.GetNext(0, "F")
    if (selRow = 0) {
        MsgBox("请先选择一个映射", "提示", 48)
        return
    }
    EditingRemapIndex := selRow
    ShowRemapEditGui()
}

DeleteRemap(*) {
    global RemapLV, Remaps
    selRow := RemapLV.GetNext(0, "F")
    if (selRow = 0) {
        MsgBox("请先选择一个映射", "提示", 48)
        return
    }
    source := Remaps[selRow].source
    target := Remaps[selRow].target
    result := MsgBox("确定要删除 " . source . " → " . target . " ?", "确认删除", 36)
    if (result = "No")
        return

    Remaps.RemoveAt(selRow)

    UnregisterAllRemaps()
    SaveConfig()
    RegisterAllRemaps()
    RefreshRemapList()
}


; ---- 上移 / 下移 (调整顺序, 纯展示/保存顺序, 不影响功能) ----
MoveRemapUp(*) {
    MoveRemapBy(-1)
}

MoveRemapDown(*) {
    MoveRemapBy(1)
}

MoveRemapBy(delta) {
    global RemapLV, Remaps
    sel := RemapLV.GetNext(0, "F")
    if (sel = 0) {
        MsgBox("请先选择一个映射", "提示", 48)
        return
    }
    tgt := sel + delta
    if (tgt < 1 || tgt > Remaps.Length)
        return   ; 已在首/尾
    item := Remaps.RemoveAt(sel)
    Remaps.InsertAt(tgt, item)
    SaveConfig()
    RefreshRemapList()
    try RemapLV.Modify(tgt, "Select Focus Vis")
}


; ============================================================
;  编辑 / 添加 对话框 (含按键捕获)
; ============================================================
ShowRemapEditGui() {
    global RemapEditGui, MainGui, Remaps, EditingRemapIndex

    try RemapEditGui.Destroy()

    RemapEditGui := Gui("+Owner" . MainGui.Hwnd)
    RemapEditGui.SetFont("s10", "Microsoft YaHei")
    RemapEditGui.OnEvent("Close", RemapEditGuiClose)
    RemapEditGui.OnEvent("Escape", RemapEditGuiClose)

    ; 源键 (SC码)
    RemapEditGui.Add("Text", "w120 Right", "源键 (SC码):")
    RemapEditGui.Add("ComboBox", "x+5 w200 vRemapSource", [
        "LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin",
        "Tab", "Enter", "Space", "Esc", "Backspace",
        "Up", "Down", "Left", "Right",
        "Home", "End", "PgUp", "PgDn",
        "Insert", "Delete",
        "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"
    ])
    RemapEditGui.Add("Button", "x+5 w75 vCaptureBtn", "捕获").OnEvent("Click", CaptureBtnClick)

    RemapEditGui.SetFont("s9 cGray", "Microsoft YaHei")
    RemapEditGui.Add("Text", "xm w420", "(多个键用 + 连接, 如 SC7B+SC29, 点击`"捕获`"追加)")
    RemapEditGui.SetFont("s10 cDefault", "Microsoft YaHei")

    ; 目标键
    RemapEditGui.Add("Text", "xm w120 Right", "目标键:")
    RemapEditGui.Add("ComboBox", "x+5 w200 vRemapTarget", [
        "LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin",
        "Tab", "Enter", "Space", "Esc", "Backspace",
        "Up", "Down", "Left", "Right",
        "Home", "End", "PgUp", "PgDn",
        "Insert", "Delete",
        "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"
    ])
    RemapEditGui.Add("Button", "x+5 w75 vCaptureTargetBtn", "捕获").OnEvent("Click", CaptureTargetBtnClick)

    RemapEditGui.SetFont("s9 cGray", "Microsoft YaHei")
    RemapEditGui.Add("Text", "xm w420", "(多个键用 + 连接, 如 LShift+Tab, 点击`"捕获`"追加)")
    RemapEditGui.SetFont("s10 cDefault", "Microsoft YaHei")

    ; 描述
    RemapEditGui.Add("Text", "xm w120 Right", "描述:")
    RemapEditGui.Add("Edit", "x+5 w280 vRemapNote")

    ; 按钮
    RemapEditGui.Add("Button", "xm w90 h30 default", "确定").OnEvent("Click", RemapEditOk)
    RemapEditGui.Add("Button", "x+10 w90 h30", "取消").OnEvent("Click", RemapEditCancel)

    ; 编辑模式: 填入现有值
    if (EditingRemapIndex > 0) {
        remap := Remaps[EditingRemapIndex]
        RemapEditGui["RemapSource"].Text := remap.source
        RemapEditGui["RemapTarget"].Text := remap.target
        RemapEditGui["RemapNote"].Value := remap.note
        RemapEditGui.Title := "编辑热键映射"
    } else {
        RemapEditGui.Title := "添加热键映射"
    }

    RemapEditGui.Show("w460 h300")
    MainGui.Opt("+Disabled")
}


; ============================================================
;  按键捕获 (低级键盘钩子)
; ============================================================
CaptureBtnClick(*) {
    global RemapEditGui
    RemapEditGui["CaptureBtn"].Text := "请按键..."
    StartKeyCapture("source")
}

CaptureTargetBtnClick(*) {
    global RemapEditGui
    RemapEditGui["CaptureTargetBtn"].Text := "请按键..."
    StartKeyCapture("target")
}

StartKeyCapture(mode := "source") {
    global KeyCapturing, KeyHookHandle, KeyHookCallback, CaptureMode, CapturedSCCode
    ; 若已有未释放的钩子, 先清理, 防止句柄泄漏 / 重复捕获
    StopKeyCapture()
    KeyCapturing := true
    CaptureMode := mode
    CapturedSCCode := ""
    KeyHookCallback := CallbackCreate(KeyHookProc)
    KeyHookHandle := DllCall("SetWindowsHookEx", "int", 13, "ptr", KeyHookCallback, "ptr", DllCall("GetModuleHandle", "ptr", 0, "ptr"), "uint", 0, "ptr")
}

SCToKeyName(sc, extended) {
    static m := Map(
        0x01, "Esc",       0x0E, "Backspace",
        0x0F, "Tab",       0x1C, "Enter",
        0x1D, "LCtrl",     0x38, "LAlt",
        0x39, "Space",     0x2A, "LShift",
        0x36, "RShift",
        0x3B, "F1",  0x3C, "F2",  0x3D, "F3",  0x3E, "F4",
        0x3F, "F5",  0x40, "F6",  0x41, "F7",  0x42, "F8",
        0x43, "F9",  0x44, "F10", 0x57, "F11", 0x58, "F12"
    )
    static mExt := Map(
        0x1D, "RCtrl",     0x38, "RAlt",
        0x5B, "LWin",      0x5C, "RWin",
        0x47, "Home",      0x48, "Up",    0x49, "PgUp",
        0x4B, "Left",      0x4D, "Right",
        0x4F, "End",       0x50, "Down",  0x51, "PgDn",
        0x52, "Insert",    0x53, "Delete"
    )
    if (extended && mExt.Has(sc))
        return mExt[sc]
    if (m.Has(sc))
        return m[sc]
    return ""
}

StopKeyCapture() {
    global KeyCapturing, KeyHookHandle, KeyHookCallback
    if (KeyHookHandle) {
        DllCall("UnhookWindowsHookEx", "ptr", KeyHookHandle)
        KeyHookHandle := 0
    }
    if (KeyHookCallback) {
        CallbackFree(KeyHookCallback)
        KeyHookCallback := 0
    }
    KeyCapturing := false
}

KeyHookProc(nCode, wParam, lParam) {
    global KeyCapturing, CapturedSCCode, CaptureMode
    if (nCode >= 0 && KeyCapturing && (wParam = 0x100 || wParam = 0x104)) {
        sc := NumGet(lParam, 4, "uint")   ; 扫描码 (vk 码此处不再需要)

        if (CaptureMode = "source") {
            ; 源键: 使用 SC 扫描码, 允许捕获修饰键 (Ctrl/Alt/Shift/Win) 作为源键
            CapturedSCCode := "SC" . Format("{:02X}", sc)
        } else {
            ; 目标键: 用SC码识别, 先尝试标准键名, 不行则用SC码
            extended := (NumGet(lParam, 8, "uint") & 0x01) != 0
            keyName := SCToKeyName(sc, extended)
            if (keyName = "")
                keyName := "SC" . Format("{:02X}", sc)
            CapturedSCCode := keyName
        }

        SetTimer(UpdateCapturedKey, -1)
        return 1  ; 阻止原始按键
    }
    return DllCall("CallNextHookEx", "ptr", 0, "int", nCode, "uptr", wParam, "ptr", lParam, "int")
}

UpdateCapturedKey() {
    global RemapEditGui, CapturedSCCode, CaptureMode
    try {
        if (CaptureMode = "source") {
            current := RemapEditGui["RemapSource"].Text
            if (current = "")
                RemapEditGui["RemapSource"].Text := CapturedSCCode
            else
                RemapEditGui["RemapSource"].Text := current . "+" . CapturedSCCode
            RemapEditGui["CaptureBtn"].Text := "捕获"
        } else {
            current := RemapEditGui["RemapTarget"].Text
            if (current = "")
                RemapEditGui["RemapTarget"].Text := CapturedSCCode
            else
                RemapEditGui["RemapTarget"].Text := current . "+" . CapturedSCCode
            RemapEditGui["CaptureTargetBtn"].Text := "捕获"
        }
    }
    StopKeyCapture()
}


; ============================================================
;  确定 / 取消
; ============================================================
RemapEditOk(*) {
    global RemapEditGui, MainGui, Remaps, EditingRemapIndex, Items

    source := RemapEditGui["RemapSource"].Text
    target := RemapEditGui["RemapTarget"].Text
    note   := RemapEditGui["RemapNote"].Value

    if (source = "") {
        MsgBox("请捕获源键 (点击`"捕获`"后按键)", "提示", 48)
        return
    }
    if (target = "") {
        MsgBox("请输入目标键", "提示", 48)
        return
    }

    ; 检查源键冲突 (规范化后比较)
    normSrc := StrLower(Trim(source))
    for i, remap in Remaps {
        if (i = EditingRemapIndex)
            continue
        if (StrLower(Trim(remap.source)) = normSrc) {
            MsgBox("源键 " . source . " 已被其他映射使用", "提示", 48)
            return
        }
    }

    ; 源键与目标键相同 (换算为物理扫描码比较, 能识别 SC2A 与 LShift 这类等价写法)
    srcParts0 := StrSplit(source, "+")
    tgtParts0 := StrSplit(target, "+")
    if (srcParts0.Length = 1 && tgtParts0.Length = 1) {
        sSc := KeyToScan(Trim(srcParts0[1]))
        tSc := KeyToScan(Trim(tgtParts0[1]))
        if (sSc != "" && sSc = tSc) {
            MsgBox("源键与目标键是同一个按键, 此映射没有意义。", "提示", 48)
            return
        }
    }

    ; 与快捷键交叉冲突检测: 单键源键若与某快捷键主键是同一物理键, 二者会互相抢占
    if (srcParts0.Length = 1) {
        srcSc := KeyToScan(Trim(srcParts0[1]))
        if (srcSc != "") {
            for i, item in Items {
                if (ShortcutBaseScan(item.hotkey) = srcSc) {
                    res := MsgBox("该映射的源键与快捷键 `"" . item.desc . "` (" . item.hotkey . ") 是同一物理键,`n同时存在可能互相抢占。是否仍要保存?", "冲突提示", 52)
                    if (res = "No")
                        return
                    break
                }
            }
        }
    }

    ; 保存到数组
    if (EditingRemapIndex > 0) {
        Remaps[EditingRemapIndex].source := source
        Remaps[EditingRemapIndex].target := target
        Remaps[EditingRemapIndex].note   := note
    } else {
        Remaps.Push({source:source, target:target, note:note})
    }

    MainGui.Opt("-Disabled")
    RemapEditGui.Destroy()

    ; 重新注册并保存
    UnregisterAllRemaps()
    SaveConfig()
    RegisterAllRemaps()
    RefreshRemapList()
}

RemapEditCancel(*) {
    global MainGui, RemapEditGui
    StopKeyCapture()
    MainGui.Opt("-Disabled")
    RemapEditGui.Destroy()
}

RemapEditGuiClose(*) {
    global MainGui, RemapEditGui
    StopKeyCapture()
    MainGui.Opt("-Disabled")
    RemapEditGui.Destroy()
}
