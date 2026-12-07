; @label Pause Chrome
; @description Pauses the audio or video playing in Google Chrome, whichever tab or window it is in, without switching to it.
; @request pause whatever is playing in Chrome, regardless of which tab I am on
; @test full

Script_PauseChrome(*) {
    ; Windows' own media controls (the ones in the volume flyout, GlobalSystemMediaTransportControls) list
    ; Chrome's media session whichever tab plays it. Pausing through them needs no window, tab or key, so the
    ; tab Dan is on and the chord's held modifiers do not matter. Nothing playing in Chrome: nothing to do.
    static CLASS_MANAGER := "Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager"
    static IID_MANAGER_STATICS := "{2050C4EE-11A0-57DE-AED7-C97C70338245}"
    static IID_ASYNC_INFO := "{00000036-0000-0000-C000-000000000046}"
    static STATUS_PLAYING := 4

    statics := Factory(CLASS_MANAGER, IID_MANAGER_STATICS)
    ComCall(6, statics, "Ptr*", &op := 0)                       ; RequestAsync()
    manager := ComValue(13, Await(op, 5000))

    deadline := A_TickCount + 5000
    loop {
        sessions := ChromePlaying(manager)
        if !sessions.Length
            return
        if A_TickCount > deadline
            throw Error("Chrome kept playing after it was asked to pause")
        for s in sessions {
            ComCall(11, s, "Ptr*", &op := 0)                    ; TryPauseAsync()
            Await(op, 3000)
        }
        Sleep(250)                                              ; Chrome reports the new state a moment later
    }

    ; The media sessions of Chrome ("Chrome", or "Chrome.<id>" for another install) that are playing now.
    ChromePlaying(manager) {
        found := []
        ComCall(7, manager, "Ptr*", &p := 0)                    ; GetSessions(): IVectorView<Session>
        list := ComValue(13, p)
        ComCall(7, list, "UInt*", &n := 0)                      ; Size
        loop n {
            ComCall(6, list, "UInt", A_Index - 1, "Ptr*", &p := 0) ; GetAt(i)
            session := ComValue(13, p)
            ComCall(6, session, "Ptr*", &h := 0)                ; SourceAppUserModelId
            app := HText(h)
            if !RegExMatch(app, "i)^Chrome(\.|$)")
                continue
            ComCall(9, session, "Ptr*", &p := 0)                ; GetPlaybackInfo()
            info := ComValue(13, p)
            ComCall(7, info, "Int*", &status := 0)              ; PlaybackStatus
            if status = STATUS_PLAYING
                found.Push(session)
        }
        return found
    }

    ; A WinRT activation factory (static methods) of a class, as the given interface.
    Factory(cls, iid) {
        DllCall("combase\WindowsCreateString", "WStr", cls, "UInt", StrLen(cls), "Ptr*", &h := 0, "HRESULT")
        try DllCall("combase\RoGetActivationFactory", "Ptr", h, "Ptr", Guid(iid), "Ptr*", &f := 0, "HRESULT")
        finally DllCall("combase\WindowsDeleteString", "Ptr", h)
        return ComValue(13, f)
    }

    ; Waits for a WinRT IAsyncOperation (released here) and returns its result (an object pointer, or a bool).
    Await(op, timeoutMs) {
        op := ComValue(13, op)
        async := ComObjQuery(op, IID_ASYNC_INFO)
        t0 := A_TickCount
        loop {
            ComCall(7, async, "UInt*", &st := 0)                ; Status: 0 started, 1 completed, 2 canceled, 3 error
            if st != 0
                break
            if A_TickCount - t0 > timeoutMs
                throw Error("Windows' media controls did not answer")
            Sleep(10)
        }
        if st != 1 {
            ComCall(8, async, "Int*", &hr := 0)                 ; ErrorCode
            throw Error("Windows' media controls failed (" Format("0x{:08X}", hr & 0xFFFFFFFF) ")")
        }
        ComCall(8, op, "Ptr*", &r := 0)                         ; GetResults()
        return r
    }

    ; The text of an HSTRING (deleted here).
    HText(h) {
        p := DllCall("combase\WindowsGetStringRawBuffer", "Ptr", h, "UInt*", &len := 0, "Ptr")
        s := len ? StrGet(p, len, "UTF-16") : ""
        DllCall("combase\WindowsDeleteString", "Ptr", h)
        return s
    }

    Guid(s) {
        buf := Buffer(16)
        DllCall("ole32\CLSIDFromString", "WStr", s, "Ptr", buf, "HRESULT")
        return buf
    }
}
