; ============================================================
; Lib_Drag.ahk - ListView 拖拽排序 (按住 Ctrl 才能拖动行)
; ------------------------------------------------------------
; 依赖(全局): MainLV / RemapLV / Items / Remaps
;             SaveConfig / RefreshShortcutList / RefreshRemapList
; 原理: 监听 LVN_BEGINDRAG 记录源行 -> 30ms 轮询鼠标左键
;       松开时用 LVM_HITTEST 求目标行 -> 移动数组元素 -> 刷新并保存
;       拖动中在目标行显示橙色插入高亮条, 光标切换为"上下移动"
; ============================================================

; ---- 拖拽排序状态 ----
global DragLV      := 0    ; 正在拖拽的 ListView 控件
global DragSrc     := 0    ; 源行号 (1-based)
global DragKind    := ""   ; "shortcut" 或 "remap"
global DragLineGui := 0    ; 插入位置高亮条 (一个无边框小窗口)

; 监听 LVN_BEGINDRAG (仅按住 Ctrl 时生效)
OnMessage(0x004E, OnLVNotify)   ; 0x004E = WM_NOTIFY


; ============================================================
;  拖拽流程
; ============================================================
OnLVNotify(wParam, lParam, msg, hwnd) {
    global MainLV, RemapLV, DragLV, DragSrc, DragKind
    ; NMHDR 结构: hwndFrom(ptr) 偏移0, idFrom(uptr) 偏移 A_PtrSize, code(int) 偏移 2*A_PtrSize
    if (NumGet(lParam, 2 * A_PtrSize, "int") != -109)   ; -109 = LVN_BEGINDRAG
        return
    if (!GetKeyState("Ctrl", "P"))                       ; 必须按住 Ctrl 才允许拖动
        return
    hFrom := NumGet(lParam, 0, "ptr")
    if (IsObject(MainLV) && hFrom = MainLV.Hwnd) {
        src := MainLV.GetNext(0, "F")                    ; 被拖拽行(点击后即为焦点行)
        if (src = 0)
            return
        DragLV := MainLV, DragKind := "shortcut", DragSrc := src
    } else if (IsObject(RemapLV) && hFrom = RemapLV.Hwnd) {
        src := RemapLV.GetNext(0, "F")
        if (src = 0)
            return
        DragLV := RemapLV, DragKind := "remap", DragSrc := src
    } else {
        return
    }
    DllCall("SetCursor", "ptr", LoadResCursor(32645))   ; 立即切换为"上下移动"光标 (IDC_SIZENS)
    SetTimer(CheckDrop, 30)
}

CheckDrop() {
    global DragLV, DragSrc, DragKind, Items, Remaps, MainLV, RemapLV
    if (!IsObject(DragLV) || DragSrc = 0) {
        SetTimer(CheckDrop, 0)
        HideDragLine()
        return
    }
    hLV := DragLV.Hwnd

    ; 光标 -> 客户区坐标
    pt := Buffer(8, 0)
    DllCall("GetCursorPos", "ptr", pt)
    DllCall("ScreenToClient", "ptr", hLV, "ptr", pt)
    cx := NumGet(pt, 0, "int")
    cy := NumGet(pt, 4, "int")
    row0 := HitTestRow(hLV, cx, cy)   ; 0-based, -1=空白/表头

    if (GetKeyState("LButton", "P")) {
        ; ---- 拖动中: 更新插入位置高亮条 + "上下移动"光标 ----
        DragLineShow(hLV, row0)
        DllCall("SetCursor", "ptr", LoadResCursor(32645))   ; IDC_SIZENS
        return
    }

    ; ---- 松开鼠标: 结算落点 ----
    SetTimer(CheckDrop, 0)
    HideDragLine()
    DllCall("SetCursor", "ptr", LoadResCursor(32512))       ; 恢复 IDC_ARROW
    src  := DragSrc
    kind := DragKind
    DragLV := 0, DragSrc := 0, DragKind := ""

    if (row0 < 0)
        return   ; 落在空白/表头, 不移动
    tgt := row0 + 1   ; 转成 1-based
    count := (kind = "shortcut") ? Items.Length : Remaps.Length
    if (tgt > count)
        tgt := count
    if (tgt < 1 || tgt = src)
        return
    if (kind = "shortcut") {
        if (src > Items.Length)
            return
        item := Items.RemoveAt(src)
        Items.InsertAt(tgt, item)
        SaveConfig()
        RefreshShortcutList()
        try MainLV.Modify(tgt, "Select Focus Vis")
    } else {
        if (src > Remaps.Length)
            return
        item := Remaps.RemoveAt(src)
        Remaps.InsertAt(tgt, item)
        SaveConfig()
        RefreshRemapList()
        try RemapLV.Modify(tgt, "Select Focus Vis")
    }
}


; ============================================================
;  拖拽高亮条 / 光标 辅助
; ============================================================
; 命中行: 返回 0-based 行号, 空白/表头返回 -1
HitTestRow(hLV, cx, cy) {
    hiti := Buffer(32, 0)
    NumPut("int", cx, hiti, 0)
    NumPut("int", cy, hiti, 4)
    return DllCall("SendMessage", "ptr", hLV, "uint", 0x1012, "uptr", 0, "ptr", hiti, "ptr")  ; LVM_HITTEST
}

; 载入系统光标 (IDC_SIZENS=32645, IDC_ARROW=32512)
LoadResCursor(id) {
    return DllCall("LoadCursor", "ptr", 0, "ptr", id, "ptr")
}

; 惰性创建"插入位置高亮条"窗口 (无边框/不抢焦点/置顶)
EnsureDragLine() {
    global DragLineGui
    if (!IsObject(DragLineGui)) {
        ; 无边框、置顶、工具窗口(不进任务栏/Alt-Tab); Show 时用 NoActivate 避免抢焦点
        DragLineGui := Gui("+AlwaysOnTop -Caption -Border +ToolWindow")
        DragLineGui.BackColor := "FF6600"
    }
}

HideDragLine() {
    global DragLineGui
    if (IsObject(DragLineGui))
        DragLineGui.Hide()
}

; 在目标行顶部画一条 2px 的高亮线, 标示松手后的落点
DragLineShow(hLV, row0) {
    global DragLineGui
    if (row0 < 0) {
        HideDragLine()
        return
    }
    rect := Buffer(16, 0)
    NumPut("int", 0, rect, 0)                       ; rect.left = LVIR_BOUNDS
    if (!DllCall("SendMessage", "ptr", hLV, "uint", 0x100E, "uptr", row0, "ptr", rect, "ptr")) {  ; LVM_GETITEMRECT
        HideDragLine()
        return
    }
    top := NumGet(rect, 4, "int")
    ; ListView 客户区宽度
    crc := Buffer(16, 0)
    DllCall("GetClientRect", "ptr", hLV, "ptr", crc)
    cw := NumGet(crc, 8, "int")
    ; 客户区坐标 (0, top) -> 屏幕坐标
    sp := Buffer(8, 0)
    NumPut("int", 0, sp, 0)
    NumPut("int", top, sp, 4)
    DllCall("ClientToScreen", "ptr", hLV, "ptr", sp)
    sx := NumGet(sp, 0, "int")
    sy := NumGet(sp, 4, "int")
    EnsureDragLine()
    DragLineGui.Show("NoActivate x" . sx . " y" . (sy - 1) . " w" . cw . " h2")
}
