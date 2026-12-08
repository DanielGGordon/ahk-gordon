#Requires AutoHotkey v2.0
#Include ..\lib\script-test.ahk
; UnzipLatestDownload: the chord unzips the newest .zip of the Downloads folder into the folder of the active File
; Explorer window. Two zips are made one after the other (the second is the newest when it is pressed): one holding a
; single folder, which must land in the Explorer folder as that folder, and one holding two loose files, which must
; land in a new folder named after the zip. Which unzipper runs (7-Zip, or Windows' own when 7-Zip is not installed)
; depends on the machine; both end in the same files.
ScriptTestBegin("UnzipLatestDownload")

root := "C:\Users\Public\forge\unziptest"
src := root "\src"
target := root "\target"
downloads := EnvGet("USERPROFILE") "\Downloads"
zipOne := downloads "\UnzipTestOne.zip"
zipTwo := downloads "\UnzipTestTwo.zip"
explorerWin := 0

Check("the Downloads folder exists", DirExist(downloads), downloads)
try DirDelete(root, true)
try FileDelete(zipOne)
try FileDelete(zipTwo)
DirCreate(src "\inner"), DirCreate(target)
FileAppend("one", src "\inner\hello.txt", "UTF-8-RAW")
FileAppend("a", src "\a.txt", "UTF-8-RAW")
FileAppend("b", src "\b.txt", "UTF-8-RAW")

try {
    ; 1. a zip with one folder in it is the newest zip; File Explorer is open on the target folder and active
    Zip('"' src '\inner"', zipOne)
    Check("the first zip exists", FileExist(zipOne), zipOne)
    Run('explorer.exe "' target '"')
    explorerWin := WinWait("target ahk_class CabinetWClass", , 20)
    Check("File Explorer opened the target folder", explorerWin, "no window titled target")
    WinActivate("ahk_id " explorerWin)
    Check("that window is active", WinWaitActive("ahk_id " explorerWin, , 5), "")
    Sleep(1000)                                   ; the window is ready to answer Shell.Application

    ScriptTestSend("^+#F14")
    ScriptTestRanOk("UnzipLatestDownload")
    Check("the folder of the zip is in the target folder", WaitFile(target "\inner\hello.txt"), "no inner\hello.txt")
    Check("its file holds what was zipped", FileExist(target "\inner\hello.txt") && FileRead(target "\inner\hello.txt") = "one", "")
    Check("no temporary folder is left", !FileExist(target "\Unzipping*"), "")

    ; 2. a newer zip with two loose files: they go into a new folder named after the zip
    FileDelete(zipOne)
    Sleep(1100)
    Zip('"' src '\a.txt","' src '\b.txt"', zipTwo)
    Check("the second zip exists", FileExist(zipTwo), zipTwo)
    WinActivate("ahk_id " explorerWin)
    Check("the Explorer window is active again", WinWaitActive("ahk_id " explorerWin, , 5), "")
    ScriptTestSend("^+#F14")
    Check("the loose files are in a folder named after the zip"
        , WaitFile(target "\UnzipTestTwo\a.txt") && WaitFile(target "\UnzipTestTwo\b.txt"), "no UnzipTestTwo\a.txt and b.txt")
    Check("the first result was not touched", FileExist(target "\inner\hello.txt"), "")
    Check("no temporary folder is left", !FileExist(target "\Unzipping*"), "")
} catch as err {
    Check("the test ran to its end", false, err.Message)
}

; clean up what the test made: its own Explorer window (by id), its zips and its folders
if explorerWin
    try WinClose("ahk_id " explorerWin)
try FileDelete(zipOne)
try FileDelete(zipTwo)
try DirDelete(root, true)
ScriptTestEnd()

; Compress-Archive in a hidden PowerShell: paths is a quoted, comma separated list.
Zip(paths, zipFile) {
    q := "'"
    cmd := "Compress-Archive -Path " StrReplace(paths, '"', q) " -DestinationPath " q zipFile q " -Force"
    code := RunWait('powershell.exe -NoProfile -Command "' cmd '"', , "Hide")
    if code != 0
        throw Error("Compress-Archive failed with " code)
}

WaitFile(path, ms := 15000) {
    t0 := A_TickCount
    while !FileExist(path) && A_TickCount - t0 < ms
        Sleep(100)
    return FileExist(path) != ""
}
