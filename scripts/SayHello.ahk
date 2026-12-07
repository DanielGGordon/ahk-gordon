; @label Say Hello
; @description Shows a tooltip saying hello next to the mouse pointer for three seconds.
; @request show a tooltip saying hello
; @test full

Script_SayHello(*) {
    ; tooltip number 1: main.ahk's own tooltips use 15 to 20, so this one never replaces theirs;
    ; a second press while it shows restarts the three seconds (same timer function)
    ToolTip("hello", , , 1)
    SetTimer(HideHello, -3000)

    HideHello() {
        ToolTip(, , , 1)
    }
}
