#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent

;@Ahk2Exe-SetName copy-feedback
;@Ahk2Exe-SetDescription copy-feedback
;@Ahk2Exe-SetVersion 1.0.0
;@Ahk2Exe-SetCopyright MIT License

; ===== copy-feedback: instant feedback for Ctrl+C / Ctrl+X =====
; Success        -> green tip with char / line count
; Nothing copied -> orange tip; if the clipboard changes a moment later, it turns green in place
; Other writes   -> optional grey tip (right-click copy, copy buttons, programs)
; No tips while a fullscreen app / presentation is running

CHECK_DELAY_MS := 500      ; how long after the key press before a copy counts as failed
LATE_MS        := 2500     ; keep watching this long after a failure (slow copies: big Excel ranges, RDP)
HOLD_MS        := 1500     ; how long failure / other tips stay visible
HOLD_MS_OK     := 1500     ; how long success tips stay visible

LOG_FILE := (A_Args.Length && A_Args[1] = "--log") ? A_ScriptDir "\copy-feedback.log" : ""

global notifyOther := true ; toggled from the tray menu
global pending := false
global pendingAction := ""
global seqAtPress := 0
global lateUntil := 0
global anchor := 0         ; tip position, computed when Ctrl+C is pressed
global lastText := ""
global lastChangeTick := 0
global lastMouseSel := 0, lastKeySel := 0
global tip := 0

TERMINALS := Map("WindowsTerminal.exe",1, "cmd.exe",1, "powershell.exe",1, "pwsh.exe",1
               , "conhost.exe",1, "mintty.exe",1, "wezterm-gui.exe",1, "alacritty.exe",1)

; ---- Tray menu ----
A_IconTip := "copy-feedback"
A_TrayMenu.Add()
A_TrayMenu.Add("Notify on other clipboard changes", ToggleOther)
A_TrayMenu.Check("Notify on other clipboard changes")
ToggleOther(name, *) {
    global notifyOther
    notifyOther := !notifyOther
    A_TrayMenu.ToggleCheck(name)
}

; ---- Hotkeys (~ = pass through, the app still receives the key) ----
~^c::OnCopyKey("Copied")
~^Insert::OnCopyKey("Copied")
~^x::OnCopyKey("Cut")

; Remember whether the last selection was made with the mouse or the keyboard,
; so the tip can appear next to the mouse or next to the text caret
~*LButton Up::MarkMouseSel()
~*+Left::MarkKeySel()
~*+Right::MarkKeySel()
~*+Up::MarkKeySel()
~*+Down::MarkKeySel()
~*+Home::MarkKeySel()
~*+End::MarkKeySel()
~*+PgUp::MarkKeySel()
~*+PgDn::MarkKeySel()
~^a::MarkKeySel()
MarkMouseSel() {
    global lastMouseSel := A_TickCount
}
MarkKeySel() {
    global lastKeySel := A_TickCount
}

OnCopyKey(action) {
    global pending, pendingAction, seqAtPress, lateUntil, anchor
    seqAtPress := DllCall("GetClipboardSequenceNumber", "UInt")
    pending := true
    pendingAction := action
    lateUntil := 0
    anchor := (lastKeySel > lastMouseSel) ? CaretAnchor() : 0
    if !anchor
        anchor := MouseAnchor()
    SetTimer(CheckFailed, -CHECK_DELAY_MS)
}

CheckFailed() {
    global pending, lateUntil
    if !pending
        return
    if DllCall("GetClipboardSequenceNumber", "UInt") != seqAtPress {
        ; Clipboard changed but OnClipboardChange hasn't fired yet: treat as success
        HandleChange(DllCall("IsClipboardFormatAvailable", "UInt", 1) ? 1 : 2, true)
        return
    }
    pending := false
    lateUntil := A_TickCount + LATE_MS
    try exe := WinGetProcessName("A")
    catch
        exe := ""
    if TERMINALS.Has(exe)
        ShowTip("⚠", "Nothing " StrLower(pendingAction) "  ·  Ctrl+C is interrupt in terminals", "D9822B", HOLD_MS, anchor)
    else
        ShowTip("⚠", "Nothing " StrLower(pendingAction) " (no selection?)", "D9822B", HOLD_MS, anchor)
}

OnClipboardChange(ClipChanged)
ClipChanged(dataType) {
    ; A change within LATE_MS of a failure is the late result of that Ctrl+C
    HandleChange(dataType, pending || A_TickCount < lateUntil)
}

HandleChange(dataType, fromKey) {
    global pending, lateUntil, lastChangeTick
    pending := false
    lateUntil := 0
    ; Many apps fire several change events for one copy: ignore follow-ups within 1s,
    ; which also keeps a grey tip from replacing a green one that just appeared
    recent := (A_TickCount - lastChangeTick < 1000)
    lastChangeTick := A_TickCount
    if !fromKey && (!notifyOther || recent)
        return
    if dataType = 0            ; clipboard was emptied
        return

    detail := Describe(dataType)
    if fromKey
        ShowTip("✓", pendingAction "  " detail, "3FA35B", HOLD_MS_OK, anchor)
    else
        ShowTip("•", "Clipboard updated  " detail, "777777")
}

Describe(dataType) {
    global lastText
    if DllCall("IsClipboardFormatAvailable", "UInt", 15) {          ; CF_HDROP
        n := StrSplit(Trim(A_Clipboard, "`r`n"), "`n").Length
        return n (n = 1 ? " file" : " files")
    }
    if dataType = 1 {
        text := A_Clipboard
        same := (text == lastText)
        lastText := text
        lines := StrSplit(text, "`n").Length
        n := StrLen(text)
        return n (n = 1 ? " char" : " chars") (lines > 1 ? " · " lines " lines" : "") (same ? " · unchanged" : "")
    }
    if DllCall("IsClipboardFormatAvailable", "UInt", 8)              ; CF_DIB
    || DllCall("IsClipboardFormatAvailable", "UInt", 2)              ; CF_BITMAP
        return "Image"
    return "Non-text content"
}

; ---- Tip position ----
; anchor: px/py = reference point (picks the monitor), x/y = default position,
;         upY = where the tip's bottom edge goes if it doesn't fit below
MouseAnchor() {
    CoordMode("Mouse", "Screen")
    MouseGetPos(&mx, &my)
    return {src: "mouse", px: mx, py: my, x: mx + 16, y: my + 20, upY: my - 8}
}

CaretAnchor() {
    if !GetCaretRect(&cx, &cy, &ch)
        return 0
    return {src: "caret", px: cx, py: cy, x: cx, y: cy + ch + 6, upY: cy - 6}
}

GetCaretRect(&cx, &cy, &ch) {
    static IID_IAccessible := 0
    if !IID_IAccessible {
        IID_IAccessible := Buffer(16)
        DllCall("ole32\CLSIDFromString", "Str", "{618736E0-3C3D-11CF-810C-00AA00389B71}", "Ptr", IID_IAccessible)
    }
    ; 1) MSAA caret (Chrome / Edge / Electron / Office, ...)
    try {
        hwnd := WinExist("A"), pacc := 0
        ; 0xFFFFFFF8 = OBJID_CARET
        if hwnd && !DllCall("oleacc\AccessibleObjectFromWindow", "Ptr", hwnd, "UInt", 0xFFFFFFF8
                            , "Ptr", IID_IAccessible, "Ptr*", &pacc) && pacc {
            acc := ComObjFromPtr(pacc)
            bx := Buffer(4, 0), by := Buffer(4, 0), bw := Buffer(4, 0), bh := Buffer(4, 0)
            acc.accLocation(ComValue(0x4003, bx.Ptr), ComValue(0x4003, by.Ptr)
                          , ComValue(0x4003, bw.Ptr), ComValue(0x4003, bh.Ptr), 0)
            cx := NumGet(bx, "Int"), cy := NumGet(by, "Int"), ch := NumGet(bh, "Int")
            if (cx || cy) && ch > 0
                return true
        }
    }
    ; 2) Win32 system caret (Notepad and other classic apps)
    CoordMode("Caret", "Screen")
    if CaretGetPos(&cx, &cy) {
        ch := 20
        return true
    }
    return false
}

; ---- Fullscreen / presentation detection ----
IsQuietMode() {
    try cls := WinGetClass("A")
    catch
        cls := ""
    if (cls = "Progman" || cls = "WorkerW")      ; the desktop itself is not "fullscreen"
        return false
    state := 0
    if DllCall("shell32\SHQueryUserNotificationState", "Int*", &state) != 0
        return false
    ; 2 = fullscreen app, 3 = D3D fullscreen game, 4 = presentation mode
    return state = 2 || state = 3 || state = 4
}

; ---- Tip window: never takes focus, click-through ----
ShowTip(icon, msg, color, hold := HOLD_MS, a := 0) {
    global tip
    if !a
        a := MouseAnchor()
    quiet := IsQuietMode()
    if LOG_FILE
        FileAppend(FormatTime(, "HH:mm:ss") " " icon " " msg "  [@" a.src (quiet ? ", muted" : "") "]`n", LOG_FILE, "UTF-8")
    if quiet
        return

    SetTimer(FadeStep, 0)
    if tip
        tip.Destroy()

    ; +E0x08000020 = WS_EX_NOACTIVATE | WS_EX_TRANSPARENT
    tip := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x08000020")
    tip.BackColor := "202020"
    tip.MarginX := 12, tip.MarginY := 7
    tip.SetFont("s10 c" color " bold", "Segoe UI")
    tip.Add("Text", "ym", icon)
    tip.SetFont("s10 cEEEEEE norm", "Segoe UI")
    tip.Add("Text", "x+8 yp", msg)

    tip.Show("NoActivate Hide AutoSize")
    tip.GetPos(, , &w, &h)
    PlaceTip(a, w, h, &x, &y)
    tip.Show("NoActivate x" x " y" y)
    WinSetTransparent(235, tip)

    SetTimer(StartFade, -hold)
}

PlaceTip(a, w, h, &x, &y) {
    x := a.x, y := a.y
    loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
        if (a.px >= l && a.px < r && a.py >= t && a.py < b) {
            if (x + w > r)
                x := r - w
            if (y + h > b)
                y := a.upY - h
            x := Max(x, l), y := Max(y, t)
            return
        }
    }
}

global alpha := 235
StartFade() {
    global alpha := 235
    SetTimer(FadeStep, 25)
}
FadeStep() {
    global alpha, tip
    alpha -= 30
    if (alpha <= 0 || !tip) {
        SetTimer(FadeStep, 0)
        if tip
            tip.Destroy(), tip := 0
        return
    }
    try WinSetTransparent(alpha, tip)
}
