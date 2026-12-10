#Requires AutoHotkey v2.0
#NoTrayIcon
; Used by the AskKey desktop shortcut: starts AskKey, or, if it is already
; running, asks it to say so (and to restart its helper if that had stopped).
DetectHiddenWindows true
SetTitleMatchMode 2
main := A_ScriptDir "\AskKey.ahk"
hwnd := WinExist(main " - AutoHotkey ahk_class AutoHotkey")
if hwnd {
    msg := DllCall("RegisterWindowMessage", "str", "AskKey.ShowRunning", "uint")
    PostMessage msg, 0, 0, , "ahk_id " hwnd
} else {
    Run '"' A_AhkPath '" "' main '" show', A_ScriptDir
}
ExitApp
