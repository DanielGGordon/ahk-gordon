; @label Say Hello
; @description Shows a tooltip saying "Hello" next to the mouse pointer for three seconds.
; @request show a tooltip saying hello
; @test full

Script_SayHello(*) {
    ; tooltip number 14: main.ahk's own messages use 15 to 20, so this one never replaces them
    static tipNumber := 14
    HideTip() {
        ToolTip(, , , tipNumber)
    }
    ToolTip("Hello", , , tipNumber)
    ; a new press restarts the three seconds
    SetTimer(HideTip, -3000)
}
