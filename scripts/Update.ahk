; @label Update AHK scripts
; @description Brings ahk-gordon up to GitHub's main, checks that it loads and restarts the scripts with it.
; @request (built in)
; @test none: covered by test/update-test.sh

Script_Update(*) {
    ; lib\update.ahk: fetch, fast-forward only, validate, restart; undone when the new version does not load
    AhkUpdate()
}
