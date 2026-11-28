Option Explicit

Dim sh, fso, scriptDir, ps1Path, psExe, cmd, i, arg, exitCode

Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")

scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
ps1Path = scriptDir & "\steam_launcher.ps1"
psExe = "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"

Function QuoteArg(s)
    Dim escaped
    If Len(s) = 0 Then
        QuoteArg = """"""
    ElseIf InStr(s, " ") > 0 Or InStr(s, vbTab) > 0 Or InStr(s, """") > 0 Then
        escaped = Replace(s, """", "\""")
        QuoteArg = """" & escaped & """"
    Else
        QuoteArg = s
    End If
End Function

cmd = QuoteArg(psExe) & " -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File " & QuoteArg(ps1Path)

For i = 0 To WScript.Arguments.Count - 1
    arg = WScript.Arguments(i)
    cmd = cmd & " " & QuoteArg(arg)
Next

' 0 = SW_HIDE (prevents Windows Terminal/conhost window), True = wait for completion (Steam overlay & Cloud)
exitCode = sh.Run(cmd, 0, True)
WScript.Quit exitCode
