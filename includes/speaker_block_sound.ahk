; Small, overlapping one-shots for rejected typing. The bundled click is a
; 44 ms mono PCM WAV. Keep its data alive until every source voice is gone.
class SpeakerBlockSound {
    static player := ""
    static retryAfter := 0
    static pauseTimer := (*) => SpeakerBlockSound.Pause()
    static maxLeadMs := 42

    static Prepare(path) {
        if !IsObject(this.player) && A_TickCount >= this.retryAfter {
            try {
                player := SpeakerBlockSound()
                player.Open(path)
                this.player := player
                SetTimer(this.pauseTimer, -1000)
            } catch {
                this.retryAfter := A_TickCount + 5000
            }
        }
        return this.player
    }

    static Pause() {
        player := this.player
        if IsObject(player) && !player.paused {
            ComCall(9, player.engine, "Int") ; StopEngine, keep the sample ready
            player.paused := true
        }
    }

    static Release() {
        SetTimer(this.pauseTimer, 0)
        this.player := ""
    }

    static Play(path) {
        player := this.Prepare(path)
        if IsObject(player) {
            try {
                SetTimer(this.pauseTimer, -1000)
                return player.Trigger()
            } catch {
                this.Release()
                this.retryAfter := A_TickCount + 5000
            }
        }
        ; Legacy Windows, unavailable endpoint, or a different WAV format.
        return DllCall("winmm\PlaySoundW", "Str", path, "Ptr", 0, "UInt", 0x00020003, "Int")
    }

    voices := []
    engine := 0
    master := 0
    lastOnset := 0
    paused := false

    Open(path) {
        wav := FileRead(path, "RAW")
        if (wav.Size <= 44 || StrGet(wav.Ptr, 4, "CP0") != "RIFF" || StrGet(wav.Ptr + 8, 8, "CP0") != "WAVEfmt "
            || NumGet(wav, 16, "UInt") != 16 || NumGet(wav, 20, "UShort") != 1 || NumGet(wav, 22, "UShort") != 1
            || NumGet(wav, 24, "UInt") != 24000 || NumGet(wav, 28, "UInt") != 48000
            || NumGet(wav, 32, "UShort") != 2 || NumGet(wav, 34, "UShort") != 16
            || StrGet(wav.Ptr + 36, 4, "CP0") != "data" || NumGet(wav, 40, "UInt") != wav.Size - 44)
            throw Error("Unsupported speaker cue")
        format := Buffer(18, 0)
        DllCall("RtlMoveMemory", "Ptr", format, "Ptr", wav.Ptr + 20, "UPtr", 16)
        this.bytes := wav.Size - 44
        this.bytesPerMs := NumGet(wav, 28, "UInt") // 1000
        this.pcm := Buffer(this.bytes + SpeakerBlockSound.maxLeadMs * this.bytesPerMs, 0)
        DllCall("RtlMoveMemory", "Ptr", this.pcm.Ptr + this.pcm.Size - this.bytes, "Ptr", wav.Ptr + 44, "UPtr", this.bytes)

        static dll := DllCall("LoadLibraryExW", "Str", "xaudio2_9.dll", "Ptr", 0, "UInt", 0x800, "Ptr")
        if !dll
            throw Error("XAudio2 unavailable")
        DllCall("xaudio2_9\XAudio2Create", "Ptr*", &engine := 0, "UInt", 0, "UInt", 0xFFFFFFFF, "HRESULT")
        this.engine := engine
        ComCall(7, engine, "Ptr*", &master := 0, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt", 4)
        this.master := master
        ; Six independent voices cover the 44 ms clip plus a small burst.
        loop 6 {
            ComCall(5, engine, "Ptr*", &voice := 0, "Ptr", format, "UInt", 0, "Float", 1, "Ptr", 0, "Ptr", 0, "Ptr", 0)
            this.voices.Push(voice)
            ComCall(19, voice, "UInt", 0, "UInt", 0) ; Start
        }
    }

    Trigger() {
        if this.paused {
            ComCall(8, this.engine) ; StartEngine
            this.paused := false
        }
        state := Buffer(24, 0)
        for voice in this.voices {
            ComCall(25, voice, "Ptr", state, "UInt", 0x100, "Int") ; GetState, NOSAMPLESPLAYED
            if NumGet(state, A_PtrSize, "UInt") ; BuffersQueued
                continue
            ; A single mailbox scan can contain several keys. Separate their
            ; attacks with a short PCM prefix, never queue behind a whole click.
            now := A_TickCount
            lead := Min(SpeakerBlockSound.maxLeadMs, Max(0, this.lastOnset + 14 - now))
            bytes := this.bytes + lead * this.bytesPerMs
            packet := Buffer(48, 0) ; XAUDIO2_BUFFER, END_OF_STREAM
            NumPut("UInt", 0x40, "UInt", bytes, "Ptr", this.pcm.Ptr + this.pcm.Size - bytes, packet)
            ComCall(21, voice, "Ptr", packet, "Ptr", 0) ; SubmitSourceBuffer
            this.lastOnset := now + lead
            return true
        }
        return false
    }

    __Delete() {
        for voice in this.voices
            ComCall(18, voice, "Int") ; DestroyVoice before releasing PCM
        if this.master
            ComCall(18, this.master, "Int")
        if this.engine
            ObjRelease(this.engine)
    }
}
