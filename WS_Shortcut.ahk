; ============================================================
; WS_Shortcut.ahk - 快捷键标签页
; 通过组合键启动任意文件 (.exe / .py / .bat / .ps1 ...)
; 结构: 全局变量 → 配置读写 → 注册/注销 → 执行
;       → 标签页UI → 列表刷新 → 增删改/排序 → 编辑对话框
; ============================================================

; ---- 快捷键模块全局变量 ----
global Items          := []       ; 配置数组
global MainLV         := 0        ; 快捷键 ListView
global EditingIndex   := 0        ; 0 = 添加模式, >0 = 编辑第 N 行
global EditGui        := 0        ; 编辑对话框
global RegisteredHotkeys := []    ; 实际已成功注册的快捷键 (注销时以此为准, 与 Items 解耦)


; ============================================================
;  配置加载 / 保存 (快捷键部分)
; ============================================================
LoadShortcuts() {
    global ConfigFile, Items
    Items := []
    count := Integer(IniRead(ConfigFile, "Settings", "shortcut_count", "0"))
    if (count = 0)
        count := 9999  ; 兼容旧配置: 无计数变量时用哨兵值检测
    Loop count {
        idx := A_Index
        hk := IniRead(ConfigFile, "Shortcut" . idx, "hotkey", "__END__")
        if (hk = "__END__")
            break
        desc    := IniRead(ConfigFile, "Shortcut" . idx, "desc", "")
        file    := IniRead(ConfigFile, "Shortcut" . idx, "file", "")
        args    := IniRead(ConfigFile, "Shortcut" . idx, "args", "")
        workdir := IniRead(ConfigFile, "Shortcut" . idx, "workdir", "")
        mode    := IniRead(ConfigFile, "Shortcut" . idx, "mode", "normal")
        Items.Push({hotkey:hk, desc:desc, file:file, args:args, workdir:workdir, mode:mode})
    }
}

SaveShortcuts(tempFile) {
    global Items
    IniWrite(Items.Length, tempFile, "Settings", "shortcut_count")
    for i, item in Items {
        IniWrite(item.hotkey, tempFile, "Shortcut" . i, "hotkey")
        if (item.desc != "")
            IniWrite(item.desc, tempFile, "Shortcut" . i, "desc")
        IniWrite(item.file, tempFile, "Shortcut" . i, "file")
        if (item.args != "")
            IniWrite(item.args, tempFile, "Shortcut" . i, "args")
        if (item.workdir != "")
            IniWrite(item.workdir, tempFile, "Shortcut" . i, "workdir")
        IniWrite(item.mode, tempFile, "Shortcut" . i, "mode")
    }
}

CreateDefaultShortcuts() {
    global Items
    Items := []
    Items.Push({hotkey:"^1", desc:"打开计算器", file:"calc.exe", args:"", workdir:"", mode:"normal"})
    Items.Push({hotkey:"^2", desc:"打开记事本", file:"notepad.exe", args:"", workdir:"", mode:"normal"})
    Items.Push({hotkey:"^3", desc:"打开终端", file:"cmd.exe", args:"", workdir:"", mode:"normal"})
}


; ============================================================
;  快捷键注册 / 注销
; ============================================================
RegisterAllHotkeys() {
    global Items, RegisteredHotkeys
    RegisteredHotkeys := []
    failed := ""
    for i, item in Items {
        if (item.hotkey = "")
            continue
        try {
            Hotkey(item.hotkey, ExecuteAction, "On")
            RegisteredHotkeys.Push(item.hotkey)
        } catch {
            failed .= item.hotkey . "  "
        }
    }
    if (failed != "") {
        ToolTip("以下快捷键注册失败, 请检查或删除:`n" . failed)
        SetTimer(RemoveToolTip, -5000)
    }
}

UnregisterAllHotkeys() {
    global RegisteredHotkeys
    ; 以"实际注册过的键"为准注销, 避免先删除数据项导致旧热键残留在系统中
    for hk in RegisteredHotkeys {
        try Hotkey(hk, ExecuteAction, "Off")
    }
    RegisteredHotkeys := []
}


; ============================================================
;  快捷键执行
; ============================================================
ExecuteAction(*) {
    global Items
    hk := A_ThisHotkey
    for i, item in Items {
        if (item.hotkey = hk) {
            RunItem(item)
            return
        }
    }
}

RunItem(item) {
    target := QuotePath(item.file)
    if (item.mode = "cmd" && SubStr(target, 1, 1) != "`"")
        target := "`"" . target . "`""
    if (item.args != "") {
        if (item.mode = "cmd")
            target .= " " . EscapeArgs(item.args)
        else
            target .= " " . item.args
    }

    try {
        if (item.mode = "hide") {
            if (item.workdir != "")
                Run(target, item.workdir, "Hide")
            else
                Run(target, "", "Hide")
        } else if (item.mode = "cmd") {
            cmdTarget := "cmd /k " . target
            if (item.workdir != "")
                Run(cmdTarget, item.workdir)
            else
                Run(cmdTarget, "")
        } else {
            if (item.workdir != "")
                Run(target, item.workdir)
            else
                Run(target, "")
        }
    } catch Error as err {
        MsgBox("无法执行:`n" . item.file . "`n" . err.Message, "执行失败", 48)
    }
}


; ============================================================
;  快捷键标签页 UI
; ============================================================
ShowShortcutTab(MainGui) {
    global MainLV

    MainLV := MainGui.Add("ListView", "w770 h340 vItemList -Multi", ["#", "快捷键", "描述", "文件路径", "参数", "工作目录", "模式"])
    MainLV.OnEvent("DoubleClick", LvDoubleClick)

    MainGui.Add("Button", "x25 y390 w90 h30 vBtnAdd1", "添加").OnEvent("Click", AddItem)
    MainGui.Add("Button", "x+10 w90 h30 vBtnEdit1", "编辑").OnEvent("Click", EditItem)
    MainGui.Add("Button", "x+10 w90 h30 vBtnDel1", "删除").OnEvent("Click", DeleteItem)
    MainGui.Add("Button", "x+10 w90 h30 vBtnTest1", "测试").OnEvent("Click", TestItem)
    MainGui.Add("Button", "x+10 w90 h30 vBtnUp1", "上移").OnEvent("Click", MoveItemUp)
    MainGui.Add("Button", "x+10 w90 h30 vBtnDown1", "下移").OnEvent("Click", MoveItemDown)
}

LvDoubleClick(lv, row) {
    if (row = 0)  ; 空白处双击
        return
    EditItem()
}

RefreshShortcutList() {
    global MainLV, Items, MainGui
    MainLV.Delete()
    for i, item in Items {
        hkDisplay   := GetHotkeyDisplay(item.hotkey)
        modeDisplay := GetModeDisplay(item.mode)
        MainLV.Add("", i, hkDisplay, item.desc, item.file, item.args, item.workdir, modeDisplay)
    }
    MainLV.ModifyCol(1, 40)
    MainLV.ModifyCol(2, 100)
    MainLV.ModifyCol(3, 140)
    MainLV.ModifyCol(4, 200)
    MainLV.ModifyCol(5, 100)
    MainLV.ModifyCol(6, 120)
    MainLV.ModifyCol(7, 50)

    MainGui["StatusText"].Value := "共 " . Items.Length . " 个快捷键  |  双击列表项可编辑"
}


; ============================================================
;  增删改 / 测试 / 排序
; ============================================================
AddItem(*) {
    global EditingIndex
    EditingIndex := 0
    ShowEditGui()
}

EditItem(*) {
    global MainLV, EditingIndex
    selRow := MainLV.GetNext(0, "F")
    if (selRow = 0) {
        MsgBox("请先选择一个项目", "提示", 48)
        return
    }
    EditingIndex := selRow
    ShowEditGui()
}

DeleteItem(*) {
    global MainLV, Items
    selRow := MainLV.GetNext(0, "F")
    if (selRow = 0) {
        MsgBox("请先选择一个项目", "提示", 48)
        return
    }
    itemDesc := Items[selRow].desc
    result := MsgBox("确定要删除 `"" . itemDesc . "` ?", "确认删除", 36)
    if (result = "No")
        return

    Items.RemoveAt(selRow)

    UnregisterAllHotkeys()
    SaveConfig()
    RegisterAllHotkeys()
    RefreshShortcutList()
}

TestItem(*) {
    global MainLV, Items
    selRow := MainLV.GetNext(0, "F")
    if (selRow = 0) {
        MsgBox("请先选择一个项目", "提示", 48)
        return
    }
    RunItem(Items[selRow])
}


; ---- 上移 / 下移 (调整顺序, 纯展示/保存顺序, 不影响功能) ----
MoveItemUp(*) {
    MoveItemBy(-1)
}

MoveItemDown(*) {
    MoveItemBy(1)
}

MoveItemBy(delta) {
    global MainLV, Items
    sel := MainLV.GetNext(0, "F")
    if (sel = 0) {
        MsgBox("请先选择一个项目", "提示", 48)
        return
    }
    tgt := sel + delta
    if (tgt < 1 || tgt > Items.Length)
        return   ; 已在首/尾, 不再移动
    item := Items.RemoveAt(sel)
    Items.InsertAt(tgt, item)
    SaveConfig()
    RefreshShortcutList()
    try MainLV.Modify(tgt, "Select Focus Vis")
}


; ============================================================
;  编辑 / 添加 对话框
; ============================================================
ShowEditGui() {
    global EditGui, MainGui, Items, EditingIndex

    try EditGui.Destroy()

    EditGui := Gui("+Owner" . MainGui.Hwnd)
    EditGui.SetFont("s10", "Microsoft YaHei")
    EditGui.OnEvent("Close", EditGuiClose)
    EditGui.OnEvent("Escape", EditGuiClose)

    EditGui.Add("Text", "w90 Right", "快捷键:")
    hkCtrl := EditGui.Add("Hotkey", "x+5 w120 vEditHotkey")
    hkCtrl.OnEvent("Change", HotkeyPreview)
    EditGui.Add("Checkbox", "x+10 vEditModCtrl", "Ctrl").OnEvent("Click", HotkeyPreview)
    EditGui.Add("Checkbox", "x+10 vEditModAlt", "Alt").OnEvent("Click", HotkeyPreview)
    EditGui.Add("Checkbox", "x+10 vEditModShift", "Shift").OnEvent("Click", HotkeyPreview)
    EditGui.Add("Checkbox", "x+10 vEditModWin", "Win").OnEvent("Click", HotkeyPreview)
    EditGui.Add("Text", "x+10 w120 vHotkeyPreviewText cBlue", "")

    EditGui.Add("Text", "xm w90 Right", "描述:")
    EditGui.Add("Edit", "x+5 w350 vEditDesc", "")

    EditGui.Add("Text", "xm w90 Right", "文件路径:")
    EditGui.Add("Edit", "x+5 w270 vEditFile", "")
    EditGui.Add("Button", "x+5 w75", "浏览...").OnEvent("Click", BrowseFile)

    EditGui.Add("Text", "xm w90 Right", "参数:")
    EditGui.Add("Edit", "x+5 w350 vEditArgs", "")

    EditGui.Add("Text", "xm w90 Right", "工作目录:")
    EditGui.Add("Edit", "x+5 w270 vEditWorkdir", "")
    EditGui.Add("Button", "x+5 w75", "浏览...").OnEvent("Click", BrowseDir)

    EditGui.Add("Text", "xm w90 Right", "运行模式:")
    EditGui.Add("DropDownList", "x+5 w200 vEditMode", ["正常运行", "命令行(cmd)", "隐藏窗口"])

    EditGui.SetFont("s9 cGray", "Microsoft YaHei")
    EditGui.Add("Text", "xm w540", "提示: 点击快捷键框后直接按键即可识别，勾选修饰键组合使用")
    EditGui.SetFont("s10", "Microsoft YaHei")

    EditGui.Add("Button", "xm w90 h30 default", "确定").OnEvent("Click", EditOk)
    EditGui.Add("Button", "x+10 w90 h30", "测试").OnEvent("Click", EditTest)
    EditGui.Add("Button", "x+10 w90 h30", "取消").OnEvent("Click", EditCancel)

    if (EditingIndex > 0) {
        item := Items[EditingIndex]
        hk := item.hotkey
        EditGui["EditModCtrl"].Value  := InStr(hk, "^") ? 1 : 0
        EditGui["EditModAlt"].Value   := InStr(hk, "!") ? 1 : 0
        EditGui["EditModShift"].Value := InStr(hk, "+") ? 1 : 0
        EditGui["EditModWin"].Value   := InStr(hk, "#") ? 1 : 0
        keyOnly := RegExReplace(hk, "^[\^!+#]*")
        EditGui["EditHotkey"].Value := keyOnly
        EditGui["HotkeyPreviewText"].Value := GetHotkeyDisplay(hk)
        EditGui["EditDesc"].Value    := item.desc
        EditGui["EditFile"].Value    := item.file
        EditGui["EditArgs"].Value    := item.args
        EditGui["EditWorkdir"].Value := item.workdir

        modeIdx := 1
        if (item.mode = "cmd")
            modeIdx := 2
        else if (item.mode = "hide")
            modeIdx := 3
        EditGui["EditMode"].Value := modeIdx

        EditGui.Title := "编辑快捷键"
        EditGui.Show("w560 h310")
    } else {
        EditGui.Title := "添加快捷键"
        EditGui.Show("w560 h310")
    }
    MainGui.Opt("+Disabled")
}

HotkeyPreview(ctrl, *) {
    global EditGui

    EditHotkey    := EditGui["EditHotkey"].Value
    EditModCtrl   := EditGui["EditModCtrl"].Value
    EditModAlt    := EditGui["EditModAlt"].Value
    EditModShift  := EditGui["EditModShift"].Value
    EditModWin    := EditGui["EditModWin"].Value

    if (ctrl.Name = "EditHotkey") {
        EditModCtrl := InStr(EditHotkey, "^") ? 1 : 0
        EditGui["EditModCtrl"].Value := EditModCtrl
        EditModAlt := InStr(EditHotkey, "!") ? 1 : 0
        EditGui["EditModAlt"].Value := EditModAlt
        EditModShift := InStr(EditHotkey, "+") ? 1 : 0
        EditGui["EditModShift"].Value := EditModShift
        EditModWin := InStr(EditHotkey, "#") ? 1 : 0
        EditGui["EditModWin"].Value := EditModWin
        keyOnly := RegExReplace(EditHotkey, "^[\^!+#]*")
        if (keyOnly != EditHotkey and keyOnly != "") {
            EditGui["EditHotkey"].Value := keyOnly
            EditHotkey := keyOnly
        }
    } else {
        keyOnly := RegExReplace(EditHotkey, "^[\^!+#]*")
    }

    preview := ""
    if (EditModCtrl)
        preview .= "Ctrl+"
    if (EditModAlt)
        preview .= "Alt+"
    if (EditModShift)
        preview .= "Shift+"
    if (EditModWin)
        preview .= "Win+"
    preview .= keyOnly
    EditGui["HotkeyPreviewText"].Value := preview
}

BrowseFile(*) {
    global EditGui
    selFile := FileSelect("3", , "选择文件", "所有文件 (*.*)")
    if (selFile != "")
        EditGui["EditFile"].Value := selFile
}

BrowseDir(*) {
    global EditGui

    ; 起始目录:
    ;   1) 工作目录有值 -> 用它; 若该目录不存在, 逐级向上取"最后一个存在的目录"
    ;   2) 工作目录为空 -> 用"文件路径"所在目录(同样保证取到存在的目录)
    startDir := ""

    wd := Trim(EditGui["EditWorkdir"].Value)
    if (wd != "")
        startDir := NearestExistingDir(wd)

    if (startDir = "") {
        filePath := Trim(EditGui["EditFile"].Value)
        if (filePath != "") {
            filePath := Trim(filePath, Chr(34))   ; 去掉可能带的引号(Chr(34)=双引号)
            SplitPath(filePath, , &fileDir)        ; 提取文件所在目录
            if (fileDir != "")
                startDir := NearestExistingDir(fileDir)
        }
    }

    ; 目录存在才作为起始位置传入(前缀 * 表示允许向上导航), 否则让对话框用默认目录
    startParam := (startDir != "") ? "*" . startDir : ""
    selDir := DirSelect(startParam, 3, "选择工作目录")
    if (selDir != "")
        EditGui["EditWorkdir"].Value := selDir
}

; 返回"最后一个存在的目录": 从给定路径开始, 若不存在则逐级向上, 直到找到存在的目录(最坏到盘符根 C:\)
; 一直都不存在(理论上盘符根总会存在)则返回空字符串
NearestExistingDir(path) {
    p := Trim(path)
    p := Trim(p, Chr(34))
    p := StrReplace(p, "/", "\")            ; 统一用反斜杠(Windows 路径)
    ; 去掉末尾多余的反斜杠(保留盘符根, 如 C:\)
    while (StrLen(p) > 1) {
        last := SubStr(p, StrLen(p), 1)
        if (last != "\")
            break
        isDriveRoot := (StrLen(p) = 3 && SubStr(p, 2, 1) = ":")   ; 形如 C:\
        if (isDriveRoot || p = "\")
            break
        p := SubStr(p, 1, StrLen(p) - 1)
    }
    ; 逐级向上找第一个存在的目录
    loop {
        if (p = "")
            return ""
        if DirExist(p)
            return p
        SplitPath(p, , &parent)              ; 取上一级目录(不含末尾反斜杠)
        if (StrLen(parent) = 2 && SubStr(parent, 2, 1) = ":")
            parent .= "\"                   ; 盘符根 "C:" -> "C:\"
        if (parent = "" || parent = p)
            return ""                        ; 已到顶仍不存在
        p := parent
    }
}

EditOk(*) {
    global EditGui, MainGui, Items, EditingIndex, Remaps

    EditHotkey    := EditGui["EditHotkey"].Value
    EditModCtrl   := EditGui["EditModCtrl"].Value
    EditModAlt    := EditGui["EditModAlt"].Value
    EditModShift  := EditGui["EditModShift"].Value
    EditModWin    := EditGui["EditModWin"].Value
    EditDesc      := EditGui["EditDesc"].Value
    EditFile      := EditGui["EditFile"].Value
    EditArgs      := EditGui["EditArgs"].Value
    EditWorkdir   := EditGui["EditWorkdir"].Value
    EditMode      := EditGui["EditMode"].Value

    EditHotkey := RegExReplace(EditHotkey, "^[\^!+#]*")

    finalHotkey := ""
    if (EditModCtrl)
        finalHotkey .= "^"
    if (EditModAlt)
        finalHotkey .= "!"
    if (EditModShift)
        finalHotkey .= "+"
    if (EditModWin)
        finalHotkey .= "#"
    finalHotkey .= EditHotkey

    if (EditHotkey = "") {
        MsgBox("请输入快捷键", "提示", 48)
        return
    }
    if (EditFile = "") {
        MsgBox("请输入文件路径", "提示", 48)
        return
    }

    if (StrLen(EditFile) > 2 && SubStr(EditFile, 2, 1) = ":" && !FileExist(EditFile))
        MsgBox("注意: 文件 `"" . EditFile . "` 不存在`n配置仍将保存。", "提示", 48)

    mode := "normal"
    if (EditMode = 2)
        mode := "cmd"
    else if (EditMode = 3)
        mode := "hide"

    ; 重复检测 (规范化后比较, 避免 ^+a 与 +^a 这类语义相同的写法漏判)
    normNew := NormalizeHotkey(finalHotkey)
    for i, item in Items {
        if (i = EditingIndex)
            continue
        if (NormalizeHotkey(item.hotkey) = normNew) {
            MsgBox("快捷键 " . finalHotkey . " 已被其他项目使用 (等价于 " . item.hotkey . ")", "提示", 48)
            return
        }
    }

    ; 与热键映射交叉冲突检测: 快捷键主键若与某映射源键(单键)是同一物理键, 二者会互相抢占
    baseSc := ShortcutBaseScan(finalHotkey)
    if (baseSc != "") {
        for i, remap in Remaps {
            srcKeys := StrSplit(remap.source, "+")
            if (srcKeys.Length != 1)
                continue
            if (KeyToScan(Trim(srcKeys[1])) = baseSc) {
                res := MsgBox("该快捷键的主键与热键映射 `"" . remap.source . " → " . remap.target . "`" 是同一物理键,`n同时存在可能互相抢占按键。是否仍要保存?", "冲突提示", 52)
                if (res = "No")
                    return
                break
            }
        }
    }

    if (EditingIndex > 0) {
        Items[EditingIndex].hotkey  := finalHotkey
        Items[EditingIndex].desc    := EditDesc
        Items[EditingIndex].file    := EditFile
        Items[EditingIndex].args    := EditArgs
        Items[EditingIndex].workdir := EditWorkdir
        Items[EditingIndex].mode    := mode
    } else {
        Items.Push({hotkey:finalHotkey, desc:EditDesc, file:EditFile, args:EditArgs, workdir:EditWorkdir, mode:mode})
    }

    MainGui.Opt("-Disabled")
    EditGui.Destroy()

    UnregisterAllHotkeys()
    SaveConfig()
    RegisterAllHotkeys()
    RefreshShortcutList()
}

EditTest(*) {
    global EditGui

    EditFile := EditGui["EditFile"].Value
    if (EditFile = "") {
        MsgBox("请输入文件路径", "提示", 48)
        return
    }

    EditMode := EditGui["EditMode"].Value
    mode := "normal"
    if (EditMode = 2)
        mode := "cmd"
    else if (EditMode = 3)
        mode := "hide"

    ; 构造临时 item, 复用 RunItem 逻辑
    item := {hotkey:"", desc:"", file:EditFile, args:EditGui["EditArgs"].Value, workdir:EditGui["EditWorkdir"].Value, mode:mode}
    RunItem(item)
}

EditCancel(*) {
    global MainGui, EditGui
    MainGui.Opt("-Disabled")
    EditGui.Destroy()
}

EditGuiClose(*) {
    global MainGui, EditGui
    MainGui.Opt("-Disabled")
    EditGui.Destroy()
}
