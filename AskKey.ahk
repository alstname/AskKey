#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook true
Persistent

; AskKey - https://github.com/alstname/AskKey
; Press the Copilot key (or the second hotkey in settings.ini), type what you want,
; check the preview, press Enter. Claude Code does the thinking (on your Claude
; subscription); this script copies your selection, takes a screenshot, and applies
; the result with normal keyboard and mouse input.

DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")  ; real pixel coordinates
CoordMode "Mouse", "Screen"

global AppDir := A_ScriptDir
global WorkDir := EnvGet("LOCALAPPDATA") "\AskKey"
global IniPath := AppDir "\settings.ini"
DirCreate WorkDir

global TimeoutSec := Integer(IniRead(IniPath, "AskKey", "TimeoutSeconds", "120"))
global BridgePid := 0, BridgeRestarts := [], BridgeGaveUp := false
global Busy := false, AskGui := 0, PreviewGui := 0, AskStart := 0
global PromptCtl := 0, StatusCtl := 0, AskBtn := 0, ApplyBtn := 0
global Target := {}, Actions := []

; Windows where Ctrl+C would interrupt a running command instead of copying.
global TerminalExes := Map()
TerminalExes.CaseSense := "Off"
for exe in ["WindowsTerminal.exe", "cmd.exe", "powershell.exe", "pwsh.exe", "conhost.exe", "OpenConsole.exe", "wt.exe", "mintty.exe"]
    TerminalExes[exe] := 1

; ---------- tray icon ----------
A_IconTip := "AskKey - press the Copilot key"
tray := A_TrayMenu
tray.Delete()
tray.Add("Ask Claude", StartAsk)
tray.Add("Open log", (*) => Run('notepad.exe "' WorkDir '\bridge.log"'))
tray.Add("Open folder", (*) => Run('explorer.exe "' AppDir '"'))
tray.Add("Restart", (*) => Reload())
tray.Add()
tray.Add("Exit", (*) => ExitApp())
tray.Default := "Ask Claude"
tray.ClickCount := 1

; ---------- hotkeys ----------
Hotkey "#+F23", StartAsk          ; the Copilot key sends Win+Shift+F23
second := Trim(IniRead(IniPath, "AskKey", "SecondHotkey", ""))
if (second != "") {
    try Hotkey second, StartAsk
    catch
        TrayTip "Couldn't use the extra hotkey '" second "' from settings.ini.", "AskKey", 2
}

; ---------- background helper ----------
OnExit Cleanup
StartBridge()
SetTimer WatchBridge, 5000
return

StartBridge() {
    global BridgePid
    cmd := 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "'
        . AppDir '\bridge.ps1" -ParentPid ' DllCall("GetCurrentProcessId")
    try {
        Run cmd, WorkDir, "Hide", &pid
        BridgePid := pid
    } catch {
        BridgePid := 0
    }
}

WatchBridge() {
    global BridgePid, BridgeRestarts, BridgeGaveUp
    if (BridgeGaveUp || (BridgePid && ProcessExist(BridgePid)))
        return
    now := A_TickCount
    recent := []
    for t in BridgeRestarts
        if (now - t < 120000)
            recent.Push(t)
    BridgeRestarts := recent
    if (BridgeRestarts.Length >= 5) {
        BridgeGaveUp := true
        TrayTip "The background helper keeps stopping. Right-click the tray icon > Open log.", "AskKey", 3
        return
    }
    BridgeRestarts.Push(now)
    StartBridge()
}

Cleanup(*) {
    global BridgePid
    try FileAppend "", WorkDir "\quit.req"
    if (BridgePid && ProcessExist(BridgePid)) {
        ProcessWaitClose BridgePid, 2
        try ProcessClose BridgePid
    }
}

WriteFileAtomic(path, text) {
    tmp := path ".tmp"
    try FileDelete tmp
    FileAppend text, tmp, "UTF-8-RAW"
    FileMove tmp, path, 1
}

; ---------- step 1: hotkey pressed ----------
StartAsk(*) {
    global Busy, Target
    if Busy {
        g := AskGui ? AskGui : PreviewGui
        if g
            try WinActivate "ahk_id " g.Hwnd
        return
    }
    ; Wait for the hotkey's own keys to be let go, so Ctrl+C isn't mixed with them.
    for k in ["LWin", "RWin", "Shift", "Ctrl", "Alt", "Space"]
        KeyWait k, "L T1"

    hwnd := WinExist("A")
    if !hwnd
        return
    Busy := true
    Target := {hwnd: hwnd, title: "", exe: "", sel: ""}
    try Target.title := WinGetTitle(hwnd)
    try Target.exe := WinGetProcessName(hwnd)

    ; Copy the selected text (your clipboard is put back straight after).
    if !TerminalExes.Has(Target.exe) {
        saved := ClipboardAll()
        A_Clipboard := ""
        Send "^c"
        if ClipWait(0.6)
            Target.sel := A_Clipboard
        A_Clipboard := saved
        saved := ""
    }

    Target.mon := MonitorOfWindow(hwnd)
    Target.scale := TakeScreenshot(Target.mon)
    ShowAskGui()
}

MonitorOfWindow(hwnd) {
    try {
        WinGetPos &x, &y, &w, &h, hwnd
        cx := x + w // 2, cy := y + h // 2
        Loop MonitorGetCount() {
            MonitorGet A_Index, &l, &t, &r, &b
            if (cx >= l && cx < r && cy >= t && cy < b)
                return {x: l, y: t, w: r - l, h: b - t}
        }
    }
    MonitorGet MonitorGetPrimary(), &l, &t, &r, &b
    return {x: l, y: t, w: r - l, h: b - t}
}

; Asks the helper for a screenshot; returns its scale, or 0 if there isn't one.
TakeScreenshot(mon) {
    done := WorkDir "\snap.done"
    try FileDelete done
    try FileDelete WorkDir "\snap.jpg"
    if !(BridgePid && ProcessExist(BridgePid))
        return 0
    WriteFileAtomic(WorkDir "\snap.req", mon.x " " mon.y " " mon.w " " mon.h)
    start := A_TickCount
    while (A_TickCount - start < 2500) {
        if FileExist(done) {
            s := Trim(FileRead(done))
            try FileDelete done
            return IsNumber(s) ? Number(s) : 0
        }
        Sleep 20
    }
    return 0
}

ShowCentered(g, mon) {
    g.Show("Hide AutoSize")
    g.GetPos(, , &w, &h)
    g.Show("x" (mon.x + (mon.w - w) // 2) " y" (mon.y + (mon.h - h) // 3) " AutoSize")
}

; ---------- step 2: type the request ----------
ShowAskGui() {
    global AskGui, PromptCtl, StatusCtl, AskBtn
    title := Target.title
    if (StrLen(title) > 60)
        title := SubStr(title, 1, 57) "..."
    info := "In: " (title != "" ? title : Target.exe) "`n"
    info .= (Target.sel != "" ? "Selected text: " StrLen(Target.sel) " characters" : "Nothing selected")
    info .= (Target.scale > 0 ? "  -  screenshot taken" : "  -  no screenshot")

    AskGui := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", "Ask Claude")
    AskGui.SetFont("s10", "Segoe UI")
    AskGui.MarginX := 14, AskGui.MarginY := 12
    AskGui.Add("Text", "w480 cGray", info)
    PromptCtl := AskGui.Add("Edit", "w480 r3 -WantReturn")
    StatusCtl := AskGui.Add("Text", "w480 cGray", "Enter = ask     Ctrl+Enter = new line     Esc = cancel")
    AskBtn := AskGui.Add("Button", "Default w100", "Ask")
    AskBtn.OnEvent("Click", SubmitAsk)
    AskGui.Add("Button", "x+8 w100", "Cancel").OnEvent("Click", CancelAsk)
    AskGui.OnEvent("Escape", CancelAsk)
    AskGui.OnEvent("Close", CancelAsk)
    ShowCentered(AskGui, Target.mon)
    try WinActivate "ahk_id " AskGui.Hwnd
    PromptCtl.Focus()
}

SubmitAsk(*) {
    global AskStart
    text := Trim(PromptCtl.Value, " `t`r`n")
    if (text = "")
        return
    PromptCtl.Opt("+ReadOnly")
    AskBtn.Enabled := false
    StatusCtl.Text := "Thinking...     (Esc = cancel)"
    try FileDelete WorkDir "\answer.txt"
    WriteFileAtomic(WorkDir "\instruction.txt", text)
    WriteFileAtomic(WorkDir "\selection.txt", Target.sel)
    meta := "has_selection=" (Target.sel != "" ? 1 : 0) "`n"
        . "screenshot=" (Target.scale > 0 ? 1 : 0) "`n"
        . "scale=" Target.scale "`n"
        . "mon_x=" Target.mon.x "`nmon_y=" Target.mon.y "`nmon_w=" Target.mon.w "`nmon_h=" Target.mon.h "`n"
        . "title=" StrReplace(StrReplace(Target.title, "`r", " "), "`n", " ") "`n"
        . "process=" Target.exe "`n"
    WriteFileAtomic(WorkDir "\meta.txt", meta)
    if !(BridgePid && ProcessExist(BridgePid))
        StartBridge()
    WriteFileAtomic(WorkDir "\ask.req", "1")
    AskStart := A_TickCount
    SetTimer PollAnswer, 100
}

PollAnswer() {
    if !AskGui {
        SetTimer PollAnswer, 0
        return
    }
    f := WorkDir "\answer.txt"
    if !FileExist(f) {
        secs := (A_TickCount - AskStart) // 1000
        StatusCtl.Text := "Thinking... " secs "s     (Esc = cancel)"
        if (secs > TimeoutSec + 15) {
            SetTimer PollAnswer, 0
            try FileAppend "", WorkDir "\cancel.req"
            CloseAsk()
            ShowMessage("Claude didn't answer in time. Try again, or check the log (tray icon > Open log).")
        }
        return
    }
    SetTimer PollAnswer, 0
    Sleep 30
    content := FileRead(f, "UTF-8")
    try FileDelete f
    ParseAnswer(content, &status, &message, &acts)
    CloseAsk()
    ShowPreview(status, message, acts)
}

CancelAsk(*) {
    global Busy
    if AskStart
        try FileAppend "", WorkDir "\cancel.req"
    SetTimer PollAnswer, 0
    CloseAsk()
    Busy := false
}

CloseAsk() {
    global AskGui, AskStart
    AskStart := 0
    if AskGui {
        AskGui.Destroy()
        AskGui := 0
    }
}

ParseAnswer(content, &status, &message, &acts) {
    status := "error", message := "", acts := []
    for line in StrSplit(content, "`n", "`r") {
        if (line = "")
            continue
        p := StrSplit(line, "|")
        try {
            switch p[1] {
                case "status": status := p[2]
                case "message": message := B64Decode(p[2])
                case "paste": acts.Push({type: "paste", text: B64Decode(p[2]), label: B64Decode(p[3])})
                case "send": acts.Push({type: "send", keys: B64Decode(p[2]), label: B64Decode(p[3])})
                case "click": acts.Push({type: "click", x: Integer(p[2]), y: Integer(p[3]), button: p[4], count: Integer(p[5]), label: B64Decode(p[6])})
                case "wait": acts.Push({type: "wait", ms: Integer(p[2]), label: B64Decode(p[3])})
            }
        }
    }
    if (status = "error" && message = "")
        message := "The helper sent back an answer that couldn't be read."
}

B64Decode(s) {
    if (s = "")
        return ""
    size := 0
    DllCall("crypt32\CryptStringToBinary", "str", s, "uint", 0, "uint", 1, "ptr", 0, "uint*", &size, "ptr", 0, "ptr", 0)
    buf := Buffer(size)
    DllCall("crypt32\CryptStringToBinary", "str", s, "uint", 0, "uint", 1, "ptr", buf, "uint*", &size, "ptr", 0, "ptr", 0)
    return StrGet(buf, size, "UTF-8")
}

; ---------- step 3: preview, then apply ----------
ShowMessage(msg) {
    global Busy := true
    ShowPreview("error", msg, [])
}

ShowPreview(status, message, acts) {
    global PreviewGui, Actions, ApplyBtn
    Actions := acts
    PreviewGui := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", status = "ok" ? "Claude - check before applying" : "Claude - problem")
    PreviewGui.SetFont("s10", "Segoe UI")
    PreviewGui.MarginX := 14, PreviewGui.MarginY := 12
    if (message = "")
        message := acts.Length ? "Claude suggests:" : "Claude had nothing to do."
    PreviewGui.Add("Text", "w560", message)
    if acts.Length {
        detail := "", hasText := false
        for a in acts {
            detail .= A_Index ". " a.label
            if (a.type = "paste") {
                hasText := true
                detail .= ":`r`n" StrReplace(StrReplace(a.text, "`r`n", "`n"), "`n", "`r`n")
            }
            detail .= "`r`n`r`n"
        }
        PreviewGui.Add("Edit", "w560 r14 ReadOnly", RTrim(detail, "`r`n"))
        ApplyBtn := PreviewGui.Add("Button", "Default w120", "Apply (Enter)")
        ApplyBtn.OnEvent("Click", ApplyActions)
        if hasText
            PreviewGui.Add("Button", "x+8 w120", "Copy text").OnEvent("Click", CopyResult)
        PreviewGui.Add("Button", "x+8 w120", "Cancel (Esc)").OnEvent("Click", ClosePreview)
    } else {
        ApplyBtn := PreviewGui.Add("Button", "Default w120", "OK")
        ApplyBtn.OnEvent("Click", ClosePreview)
        if (status = "ok")
            PreviewGui.Add("Button", "x+8 w120", "Copy answer").OnEvent("Click", (*) => (A_Clipboard := message, ClosePreview()))
    }
    PreviewGui.OnEvent("Escape", ClosePreview)
    PreviewGui.OnEvent("Close", ClosePreview)
    ShowCentered(PreviewGui, Target.mon)
    try WinActivate "ahk_id " PreviewGui.Hwnd
    ApplyBtn.Focus()
}

CopyResult(*) {
    text := ""
    for a in Actions
        if (a.type = "paste")
            text .= a.text
    A_Clipboard := text
    ClosePreview()
}

ClosePreview(*) {
    global PreviewGui, Busy
    if PreviewGui {
        PreviewGui.Destroy()
        PreviewGui := 0
    }
    Busy := false
}

ApplyActions(*) {
    acts := Actions
    ClosePreview()
    KeyWait "Enter", "T1"
    hwnd := Target.hwnd
    if !WinExist("ahk_id " hwnd) {
        ShowMessage("The window you were working in has closed, so nothing was done.")
        return
    }
    try WinActivate "ahk_id " hwnd
    if !WinWaitActive("ahk_id " hwnd, , 2) {
        ShowMessage("Couldn't switch back to your window, so nothing was done.")
        return
    }
    Sleep 120
    for a in acts {
        switch a.type {
            case "paste":
                if (a.text = "") {
                    if InStr(a.label, "Replace")
                        Send "{Delete}"
                    continue
                }
                saved := ClipboardAll()
                A_Clipboard := a.text
                ClipWait 1
                Send "^v"
                Sleep 300
                A_Clipboard := saved
                saved := ""
            case "send":
                Send a.keys
                Sleep 80
            case "click":
                Click a.x, a.y, a.button, a.count
                Sleep 200
            case "wait":
                Sleep a.ms
        }
    }
}
