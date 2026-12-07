#Requires AutoHotkey v2.0
#Include ..\lib\script-test.ahk
; PauseChrome: the chord pauses the audio playing in a Chrome tab that is NOT the active tab, while Chrome is not
; even the foreground window. The test page plays a looping tone and puts its state in its title ("playing", or
; "paused <Date.now()>" on the pause event); after the chord the test switches back to that tab and reads the
; window title: it must say paused, at a time after the chord was pressed.
ScriptTestBegin("PauseChrome")

dir := "C:\Users\Public\forge\pausechrome-test"
chrome := "C:\Program Files\Google\Chrome\Application\chrome.exe"
DirCreate(dir)
html := "
(
<!doctype html><html><head><meta charset="utf-8"><title>PauseChrome audio: loading</title></head><body>
<script>
function wav(seconds) {
  const rate = 8000, n = rate * seconds, b = new ArrayBuffer(44 + n), v = new DataView(b);
  const s = (o, t) => { for (let i = 0; i < t.length; i++) v.setUint8(o + i, t.charCodeAt(i)); };
  s(0, "RIFF"); v.setUint32(4, 36 + n, true); s(8, "WAVE"); s(12, "fmt ");
  v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
  v.setUint32(24, rate, true); v.setUint32(28, rate, true); v.setUint16(32, 1, true); v.setUint16(34, 8, true);
  s(36, "data"); v.setUint32(40, n, true);
  for (let i = 0; i < n; i++) v.setUint8(44 + i, 128 + Math.round(40 * Math.sin(2 * Math.PI * 440 * i / rate)));
  return URL.createObjectURL(new Blob([b], {type: "audio/wav"}));
}
const a = document.createElement("audio");
a.controls = true; a.loop = true; a.src = wav(30);
document.body.appendChild(a);
a.onplaying = () => document.title = "PauseChrome audio: playing";
a.onpause = () => document.title = "PauseChrome audio: paused " + Date.now();
a.play().catch(e => document.title = "PauseChrome audio: error " + e.name);
</script></body></html>
)"
try FileDelete(dir "\audio.html")
FileAppend(html, dir "\audio.html", "UTF-8-RAW")
try FileDelete(dir "\other.html")
FileAppend('<!doctype html><html><head><title>PauseChrome other tab</title></head><body>another tab</body></html>'
    , dir "\other.html", "UTF-8-RAW")
url := "file:///" StrReplace(dir, "\", "/") "/"
args := ' --user-data-dir="' dir '\profile" --no-first-run --no-default-browser-check --autoplay-policy=no-user-gesture-required'

Check("Chrome is installed", FileExist(chrome), chrome)
pid := 0, hwnd := 0, g := 0
try {
    ; 1. the audio page in its own Chrome (own profile, so its browser process is ours), playing
    Run('"' chrome '"' args ' --new-window "' url 'audio.html"', , , &pid)
    hwnd := WinWait("ahk_pid " pid " ahk_class Chrome_WidgetWin_1", , 30)
    Check("Chrome opened a window", hwnd, "pid " pid)
    title := WaitTitle(hwnd, "^PauseChrome audio: playing", 20000)
    Check("the audio page plays in the first tab", InStr(title, "PauseChrome audio: playing") = 1, title)

    ; 2. a second tab becomes the active one, so the audio plays in a background tab
    Run('"' chrome '"' args ' "' url 'other.html"')
    title := WaitTitle(hwnd, "^PauseChrome other tab", 20000)
    Check("a second tab is the active tab", InStr(title, "PauseChrome other tab") = 1, title)

    ; 3. and another window is in the foreground
    g := Gui("+AlwaysOnTop", "PauseChrome test")
    g.Add("Text", "w300", "PauseChrome test window")
    g.Show()
    WinActivate("ahk_id " g.Hwnd)
    Check("the test window, not Chrome, is active", WinWaitActive("ahk_id " g.Hwnd, , 5), "active: " ActiveTitle())
    Sleep(1500)                                     ; the audio keeps playing in the background tab

    sent := EpochMs()
    ScriptTestSend("^+#F13")
    ScriptTestRanOk("PauseChrome")

    ; 4. back to the first tab: its title tells whether (and when) the audio was paused
    Sleep(500)
    WinActivate("ahk_id " hwnd)
    WinWaitActive("ahk_id " hwnd, , 5)
    Send("^1")
    title := WaitTitle(hwnd, "^PauseChrome audio: paused \d+", 10000)
    at := RegExMatch(title, "^PauseChrome audio: paused (\d+)", &m) ? Integer(m[1]) : 0
    Check("the audio in the background tab is paused", at > 0, title)
    Check("it was paused by the chord (after it was pressed)", at >= sent - 500, "paused at " at ", chord at " sent)
    Sleep(1500)
    title := WinGetTitle("ahk_id " hwnd)
    Check("it stays paused", InStr(title, "PauseChrome audio: paused") = 1, title)
} catch as e {
    Check("the test ran without an error", false, e.Message " (line " e.Line ")")
} finally {
    if g
        g.Destroy()
    if pid && ProcessExist(pid) {
        try WinClose("ahk_id " hwnd)
        ProcessWaitClose(pid, 10)
        if ProcessExist(pid)
            ProcessClose(pid)
        ProcessWaitClose(pid, 10)
    }
}
ScriptTestEnd()

; Waits until the window's title matches the regex; returns the last title seen.
WaitTitle(hwnd, regex, timeoutMs) {
    t0 := A_TickCount, title := ""
    loop {
        try title := WinGetTitle("ahk_id " hwnd)
        if RegExMatch(title, regex) || A_TickCount - t0 > timeoutMs
            return title
        Sleep(100)
    }
}

ActiveTitle() {
    try return WinGetTitle("A")
    return ""
}

; The time now in ms since 1970 (UTC), as JavaScript's Date.now().
EpochMs() {
    return DateDiff(A_NowUTC, "19700101000000", "Seconds") * 1000 + A_MSec
}
