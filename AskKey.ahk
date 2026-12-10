#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook true
Persistent

; AskKey - https://github.com/alstname/claude-speeddial
; Press the Copilot key (or the second hotkey in settings.ini), type what you want,
; check the preview, press Enter. Claude Code does the thinking (on your Claude
; subscription); this script copies your selection, takes screenshots, and applies
; the result with normal keyboard and mouse input. Tasks can take several steps:
; after each step a new screenshot goes back to Claude, until it says it's done.
; Esc stops a running task.

DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")  ; real pixel coordinates
CoordMode "Mouse", "Screen"

global AppDir := A_ScriptDir
global WorkDir := EnvGet("LOCALAPPDATA") "\AskKey"
global IniPath := AppDir "\settings.ini"
DirCreate WorkDir

global TimeoutSec := Integer(IniRead(IniPath, "AskKey", "TimeoutSeconds", "120"))
global MaxSteps := Integer(IniRead(IniPath, "AskKey", "MaxSteps", "20"))
global StepDelay := Integer(IniRead(IniPath, "AskKey", "StepDelayMs", "700"))
global ConfirmEach := IniRead(IniPath, "AskKey", "ConfirmEachStep", "0") = "1"
global BridgePid := 0, BridgeRestarts := [], BridgeGaveUp := false
global Busy := false, AskGui := 0, PreviewGui := 0, AskStart := 0
global PromptCtl := 0, StatusCtl := 0, AskBtn := 0, ApplyBtn := 0
global StatusGui := 0, StatusTextCtl := 0, StatusFootCtl := 0, StatusHidden := false
global Target := {}, Pending := 0
global Task := {step: 0, stop: false, running: false, approved: false, lastActive: 0, note: ""}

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
Hotkey "Esc", StopTask, "Off"     ; only active while a task is running

; ---------- background helper ----------
OnExit Cleanup
StartBridge()
SetTimer WatchBridge, 5000

; The desktop shortcut starts AskKey with "show", or pings it if it's running.
OnMessage DllCall("RegisterWindowMessage", "str", "AskKey.ShowRunning", "uint"), ShowRunning
if (A_Args.Length && A_Args[1] = "show")
    ShowRunning()
return

ShowRunning(*) {
    global BridgeGaveUp, BridgeRestarts
    if (BridgeGaveUp || !(BridgePid && ProcessExist(BridgePid))) {
        BridgeGaveUp := false, BridgeRestarts := []
        StartBridge()
    }
    TrayTip "AskKey is running. Select something (optional), then press the Copilot key or Ctrl+Alt+Space.", "AskKey", 1
}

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
    global Busy, Target, Task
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
    Task := {step: 0, stop: false, running: false, approved: false, lastActive: hwnd, note: ""}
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

WriteMeta(scale) {
    WriteFileAtomic(WorkDir "\meta.txt"
        , "has_selection=" (Target.sel != "" ? 1 : 0) "`n"
        . "screenshot=" (scale > 0 ? 1 : 0) "`n"
        . "scale=" scale "`n"
        . "mon_x=" Target.mon.x "`nmon_y=" Target.mon.y "`nmon_w=" Target.mon.w "`nmon_h=" Target.mon.h "`n"
        . "title=" StrReplace(StrReplace(Target.title, "`r", " "), "`n", " ") "`n"
        . "process=" Target.exe "`n")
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
    global AskStart, Task
    text := Trim(PromptCtl.Value, " `t`r`n")
    if (text = "")
        return
    PromptCtl.Opt("+ReadOnly")
    AskBtn.Enabled := false
    StatusCtl.Text := "Thinking...     (Esc = cancel)"
    try FileDelete WorkDir "\answer.txt"
    WriteFileAtomic(WorkDir "\instruction.txt", text)
    WriteFileAtomic(WorkDir "\selection.txt", Target.sel)
    WriteMeta(Target.scale)
    if !(BridgePid && ProcessExist(BridgePid))
        StartBridge()
    Task.step := 1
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
    ans := ReadAnswer(f)
    CloseAsk()
    HandleAnswer(ans)
}

CancelAsk(*) {
    if AskStart
        try FileAppend "", WorkDir "\cancel.req"
    SetTimer PollAnswer, 0
    CloseAsk()
    EndTask()
}

CloseAsk() {
    global AskGui, AskStart
    AskStart := 0
    if AskGui {
        AskGui.Destroy()
        AskGui := 0
    }
}

ReadAnswer(f) {
    Sleep 30
    content := FileRead(f, "UTF-8")
    try FileDelete f
    ans := {status: "error", message: "", acts: [], next: "done", model: "", confirm: false}
    for line in StrSplit(content, "`n", "`r") {
        if (line = "")
            continue
        p := StrSplit(line, "|")
        try {
            switch p[1] {
                case "status": ans.status := p[2]
                case "message": ans.message := B64Decode(p[2])
                case "next": ans.next := p[2]
                case "model": ans.model := p[2]
                case "confirm": ans.confirm := (p[2] = "1")
                case "paste": ans.acts.Push({type: "paste", text: B64Decode(p[2]), label: B64Decode(p[3])})
                case "type": ans.acts.Push({type: "type", text: B64Decode(p[2]), label: B64Decode(p[3])})
                case "send": ans.acts.Push({type: "send", keys: B64Decode(p[2]), label: B64Decode(p[3])})
                case "click": ans.acts.Push({type: "click", x: Integer(p[2]), y: Integer(p[3]), button: p[4], count: Integer(p[5]), label: B64Decode(p[6]), mods: p.Length >= 7 ? p[7] : ""})
                case "drag": ans.acts.Push({type: "drag", x: Integer(p[2]), y: Integer(p[3]), x2: Integer(p[4]), y2: Integer(p[5]), button: p[6], mods: p[7], label: B64Decode(p[8])})
                case "scroll": ans.acts.Push({type: "scroll", x: Integer(p[2]), y: Integer(p[3]), dir: p[4], amount: Integer(p[5]), label: B64Decode(p[6])})
                case "move": ans.acts.Push({type: "move", x: Integer(p[2]), y: Integer(p[3]), label: B64Decode(p[4])})
                case "wait": ans.acts.Push({type: "wait", ms: Integer(p[2]), label: B64Decode(p[3])})
            }
        }
    }
    if (ans.status = "error" && ans.message = "")
        ans.message := "The helper sent back an answer that couldn't be read."
    return ans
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

; ---------- step 3: what to do with Claude's answer ----------
HandleAnswer(ans) {
    global Pending
    if (ans.status != "ok") {
        EndTask()
        ShowMessage(ans.message)
        return
    }
    if (ans.acts.Length = 0) {
        if (ans.next = "continue" && !Task.stop) {
            ContinueTask(ans)          ; Claude only wants to look again
            return
        }
        if (Task.step <= 1) {
            EndTask()
            ShowPreview("ok", ans)     ; an answer to a question: keep it on screen
        } else {
            EndTask(ans.message != "" ? ans.message : "Done.")
        }
        return
    }
    ; The first step that does anything always needs the user's OK.
    if (!Task.approved || ans.confirm || ConfirmEach) {
        Pending := ans
        if Task.running
            ShowStatus("Step " Task.step "  -  waiting for your OK...")
        ShowPreview("ok", ans)
        return
    }
    RunStep(ans)
}

ShowMessage(msg) {
    global Busy := true
    ShowPreview("error", {message: msg, acts: [], next: "done", model: "", confirm: false})
}

ShowPreview(status, ans, title := "") {
    global PreviewGui, ApplyBtn, Pending, Busy
    Busy := true
    Pending := ans
    acts := ans.acts
    if (title = "")
        title := status != "ok" ? "Claude - problem" : (ans.confirm && Task.step > 1 ? "Claude - please confirm" : "Claude - check before applying")
    PreviewGui := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", title)
    PreviewGui.SetFont("s10", "Segoe UI")
    PreviewGui.MarginX := 14, PreviewGui.MarginY := 12
    message := ans.message
    if (message = "")
        message := acts.Length ? "Claude suggests:" : "Claude had nothing to do."
    PreviewGui.Add("Text", "w560", message)
    if acts.Length {
        detail := "", hasText := false
        for a in acts {
            detail .= A_Index ". " a.label
            if (a.type = "paste" || a.type = "type") {
                hasText := true
                detail .= ":`r`n" StrReplace(StrReplace(a.text, "`r`n", "`n"), "`n", "`r`n")
            }
            detail .= "`r`n`r`n"
        }
        PreviewGui.Add("Edit", "w560 r12 ReadOnly", RTrim(detail, "`r`n"))
        info := "Step " Task.step "  -  model: " ans.model
        if (ans.next = "continue")
            info .= "`nAfter this, AskKey keeps going on its own: it takes a new screenshot after each step and asks Claude what to do next (up to " MaxSteps " steps). Don't use the mouse or keyboard meanwhile. Press Esc any time to stop."
        PreviewGui.SetFont("s9 cGray")
        PreviewGui.Add("Text", "w560", info)
        PreviewGui.SetFont("s10 cDefault")
        ApplyBtn := PreviewGui.Add("Button", "Default w120", ans.next = "continue" ? "Start (Enter)" : "Apply (Enter)")
        ApplyBtn.OnEvent("Click", ApplyFromPreview)
        if hasText
            PreviewGui.Add("Button", "x+8 w120", "Copy text").OnEvent("Click", CopyResult)
        PreviewGui.Add("Button", "x+8 w120", Task.step > 1 ? "Stop (Esc)" : "Cancel (Esc)").OnEvent("Click", CancelPreview)
    } else {
        ApplyBtn := PreviewGui.Add("Button", "Default w120", "OK")
        ApplyBtn.OnEvent("Click", CancelPreview)
        if (status = "ok")
            PreviewGui.Add("Button", "x+8 w120", "Copy answer").OnEvent("Click", (*) => (A_Clipboard := message, CancelPreview()))
    }
    PreviewGui.OnEvent("Escape", CancelPreview)
    PreviewGui.OnEvent("Close", CancelPreview)
    ShowCentered(PreviewGui, Target.mon)
    try WinActivate "ahk_id " PreviewGui.Hwnd
    ApplyBtn.Focus()
}

ClosePreviewWindow() {
    global PreviewGui
    if PreviewGui {
        PreviewGui.Destroy()
        PreviewGui := 0
    }
}

CopyResult(*) {
    text := ""
    for a in Pending.acts
        if (a.type = "paste" || a.type = "type")
            text .= a.text
    A_Clipboard := text
    CancelPreview()
}

CancelPreview(*) {
    ClosePreviewWindow()
    EndTask()
}

ApplyFromPreview(*) {
    global Task
    ans := Pending
    Task.approved := true
    ClosePreviewWindow()
    KeyWait "Enter", "T1"
    RunStep(ans)
}

; ---------- running steps ----------
RunStep(ans) {
    global Task
    Task.running := true
    Task.stop := false
    Hotkey "Esc", "On"
    ShowStatus("Step " Task.step "  -  " (ans.message != "" ? ans.message : "working..."))
    ; Put the right window in front: the original one for the first step,
    ; otherwise whatever was in front when the screenshot was taken.
    hwnd := Task.step <= 1 ? Target.hwnd : Task.lastActive
    if (hwnd && WinExist("ahk_id " hwnd)) {
        try WinActivate "ahk_id " hwnd
        WinWaitActive "ahk_id " hwnd, , 2
    } else if (Task.step <= 1) {
        EndTask()
        ShowMessage("The window you were working in has closed, so nothing was done.")
        return
    }
    Sleep 120
    Task.note := ""
    DoActions(ans.acts)
    if Task.stop
        return
    if (ans.next = "continue") {
        ContinueTask(ans)
        return
    }
    EndTask("Done" (Task.step > 1 ? " after " Task.step " steps" : "") (ans.message != "" ? ":  " ans.message : "."))
}

DoActions(acts) {
    global Task
    for a in acts {
        if Task.stop
            return
        try {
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
                case "type":
                    SendText a.text
                    Sleep 80
                case "send":
                    Send a.keys
                    Sleep 100
                case "click":
                    ModsDown(a.mods)
                    Click a.x, a.y, a.button, a.count
                    ModsUp(a.mods)
                    Sleep 250
                case "drag":
                    DoDrag(a)
                case "scroll":
                    Click a.x, a.y, a.dir, a.amount
                    Sleep 250
                case "move":
                    MouseMove a.x, a.y, 0
                    Sleep 250
                case "wait":
                    Sleep a.ms
            }
        } catch as e {
            Task.note .= "Action '" a.label "' failed: " e.Message ". "
        }
    }
}

ModsDown(mods) {
    if (mods != "")
        for m in StrSplit(mods, ",")
            Send "{" m " down}"
}

ModsUp(mods) {
    if (mods != "")
        for m in StrSplit(mods, ",")
            Send "{" m " up}"
}

DoDrag(a) {
    ; Event mode so the pointer glides; some apps ignore drags that jump.
    SendMode "Event"
    SetMouseDelay 10
    ModsDown(a.mods)
    MouseMove a.x, a.y, 0
    Sleep 80
    Click a.button " Down"
    Sleep 120
    MouseMove a.x + (a.x2 - a.x) // 10, a.y + (a.y2 - a.y) // 10, 5
    MouseMove a.x2, a.y2, 12
    Sleep 150
    Click a.button " Up"
    ModsUp(a.mods)
    SendMode "Input"
    Sleep 250
}

; After a step: let the screen settle, take a new screenshot, ask for the next step.
ContinueTask(ans) {
    global Task
    if Task.stop
        return
    if (Task.step >= MaxSteps) {
        EndTask()
        ShowMessage("Stopped after " MaxSteps " steps (MaxSteps in settings.ini). Last step: " ans.message)
        return
    }
    Task.running := true
    Hotkey "Esc", "On"
    Task.step += 1
    ShowStatus("Step " Task.step "  -  waiting for the screen to settle...")
    SetTimer SendNextStep, -StepDelay
}

SendNextStep() {
    global Task, AskStart
    if Task.stop
        return
    if !StatusHidden            ; older Windows: hide the box for the screenshot
        HideStatus()
    Sleep 60
    hwnd := WinExist("A")
    Task.lastActive := hwnd
    title := "", exe := ""
    try title := WinGetTitle(hwnd)
    try exe := WinGetProcessName(hwnd)
    scale := TakeScreenshot(Target.mon)
    if Task.stop
        return
    ShowStatus("Step " Task.step "  -  Claude is thinking...")
    WriteFileAtomic(WorkDir "\note.txt", "The window in front is now: " StrReplace(StrReplace(title, "`r", " "), "`n", " ") " (" exe "). " Task.note)
    WriteMeta(scale)
    try FileDelete WorkDir "\answer.txt"
    WriteFileAtomic(WorkDir "\next.req", "1")
    AskStart := A_TickCount
    SetTimer PollStep, 100
}

PollStep() {
    if Task.stop {
        SetTimer PollStep, 0
        return
    }
    f := WorkDir "\answer.txt"
    if !FileExist(f) {
        secs := (A_TickCount - AskStart) // 1000
        ShowStatus("Step " Task.step "  -  Claude is thinking... " secs "s")
        if (secs > TimeoutSec + 15) {
            SetTimer PollStep, 0
            try FileAppend "", WorkDir "\cancel.req"
            EndTask()
            ShowMessage("Claude didn't answer in time at step " Task.step ". Check the log (tray icon > Open log).")
        }
        return
    }
    SetTimer PollStep, 0
    ans := ReadAnswer(f)
    ShowStatus("Step " Task.step "  -  " (ans.model != "" ? ans.model ": " : "") ans.message)
    HandleAnswer(ans)
}

StopTask(*) {
    global Task
    Task.stop := true
    try FileAppend "", WorkDir "\cancel.req"
    EndTask("Stopped at step " Task.step ".", "AskKey - stopped")
}

; Ends the task. With a message, the status box shows it for a few seconds first.
EndTask(finish := "", footer := "AskKey - finished") {
    global Task, Busy
    SetTimer SendNextStep, 0
    SetTimer PollStep, 0
    try Hotkey "Esc", "Off"
    if (finish != "") {
        ShowStatus(finish, footer)
        SetTimer HideStatus, -Min(10000, 3000 + 40 * StrLen(finish))
    } else {
        HideStatus()
    }
    ClosePreviewWindow()
    if (Task.step >= 1)               ; lets the helper drop this task's conversation
        try WriteFileAtomic(WorkDir "\end.req", "1")
    Task.running := false
    Busy := false
}

; ---------- status box while a task runs ----------
; It stays up for the whole task. It is left out of screenshots (so Claude never
; sees it) and clicks go straight through it.
ShowStatus(text, footer := "AskKey is working - Esc to stop") {
    global StatusGui, StatusTextCtl, StatusFootCtl, StatusHidden
    SetTimer HideStatus, 0            ; cancel a pending hide from a finished task
    if !StatusGui {
        ; Click-through (0x20), never takes focus (0x08000000).
        ; Sized in real pixels: with display scaling, automatic scaling made the
        ; text wider than the box.
        StatusGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x20 +E0x08000000 -DPIScale")
        k := A_ScreenDPI / 96
        StatusGui.BackColor := "1F1F1F"
        StatusGui.MarginX := Round(12 * k), StatusGui.MarginY := Round(8 * k)
        StatusGui.SetFont("s10 cWhite", "Segoe UI")
        StatusTextCtl := StatusGui.Add("Text", "w" Round(440 * k) " r4", "")
        StatusGui.SetFont("s8 cSilver")
        StatusFootCtl := StatusGui.Add("Text", "w" Round(440 * k), "")
        ; WDA_EXCLUDEFROMCAPTURE: Windows 10 2004 and later leave it out of screenshots.
        StatusHidden := DllCall("SetWindowDisplayAffinity", "ptr", StatusGui.Hwnd, "uint", 0x11)
    }
    if (StrLen(text) > 260)
        text := SubStr(text, 1, 257) "..."
    StatusTextCtl.Text := text
    StatusFootCtl.Text := footer
    ; Measure the box (display scaling changes its size), then keep it inside the
    ; screen's top-right corner, clear of the edges.
    if !DllCall("IsWindowVisible", "ptr", StatusGui.Hwnd)
        StatusGui.Show("Hide AutoSize")
    StatusGui.GetPos(, , &bw, &bh)
    margin := Round(16 * A_ScreenDPI / 96)
    m := Target.mon
    x := Max(m.x, m.x + m.w - bw - margin)
    y := m.y + margin
    StatusGui.Show("NoActivate x" x " y" y)
    try WinSetTransparent 248, "ahk_id " StatusGui.Hwnd
}

HideStatus() {
    if StatusGui
        StatusGui.Hide()
}
