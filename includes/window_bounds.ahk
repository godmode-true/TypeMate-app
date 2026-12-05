class WindowBounds {
    static DefaultScale := 0.999
    static SWP_NOSIZE := 0x1
    static SWP_NOMOVE := 0x2
    static SWP_NOZORDER := 0x4
    static SWP_NOACTIVATE := 0x10
    static SWP_FRAMECHANGED := 0x20
    static SWP_SHOWWINDOW := 0x40
    static SWP_HIDEWINDOW := 0x80

    static TargetBounds(referenceHwnd := 0, useWorkArea := true, scale := "") {
        if (scale = "")
            scale := this.DefaultScale

        monitor := this.MonitorForWindow(referenceHwnd)
        return this.BoundsForMonitor(monitor, useWorkArea, scale)
    }

    static PrimaryBounds(useWorkArea := true, scale := "") {
        if (scale = "")
            scale := this.DefaultScale

        return this.BoundsForMonitor(this.PrimaryMonitor(), useWorkArea, scale)
    }

    static BoundsForMonitor(monitor, useWorkArea := true, scale := "") {
        if (scale = "")
            scale := this.DefaultScale

        if useWorkArea {
            try MonitorGetWorkArea(monitor, &left, &top, &right, &bottom)
            catch
                MonitorGet(monitor, &left, &top, &right, &bottom)
        } else {
            MonitorGet(monitor, &left, &top, &right, &bottom)
        }

        fullWidth := right - left
        fullHeight := bottom - top
        width := Max(1, Round(fullWidth * scale))
        height := Max(1, Round(fullHeight * scale))

        return {
            x: left + Floor((fullWidth - width) / 2),
            y: top + Floor((fullHeight - height) / 2),
            width: width,
            height: height
        }
    }

    static PrimaryMonitor() {
        try return MonitorGetPrimary()
        return 1
    }

    static MonitorForWindow(referenceHwnd := 0) {
        if !referenceHwnd
            return this.PrimaryMonitor()

        centerX := ""
        centerY := ""

        ; У свёрнутого окна WinGetPos возвращает фиктивные координаты (-32000),
        ; поэтому берём прямоугольник восстановленного положения.
        minimized := false
        try minimized := WinGetMinMax("ahk_id " referenceHwnd) = -1
        if minimized {
            placement := Buffer(44, 0)
            NumPut("UInt", 44, placement, 0)
            if DllCall("GetWindowPlacement", "Ptr", referenceHwnd, "Ptr", placement) {
                left := NumGet(placement, 28, "Int")
                top := NumGet(placement, 32, "Int")
                right := NumGet(placement, 36, "Int")
                bottom := NumGet(placement, 40, "Int")
                if (right > left && bottom > top) {
                    centerX := left + Floor((right - left) / 2)
                    centerY := top + Floor((bottom - top) / 2)
                }
            }
        }

        if (centerX = "") {
            try WinGetPos(&windowX, &windowY, &windowWidth, &windowHeight, "ahk_id " referenceHwnd)
            catch
                return this.PrimaryMonitor()

            centerX := windowX + Floor(windowWidth / 2)
            centerY := windowY + Floor(windowHeight / 2)
        }

        loop MonitorGetCount() {
            MonitorGet(A_Index, &left, &top, &right, &bottom)
            if (centerX >= left && centerX < right && centerY >= top && centerY < bottom)
                return A_Index
        }

        return this.PrimaryMonitor()
    }

    static RevealFlags(activate := true) {
        flags := this.SWP_FRAMECHANGED | this.SWP_SHOWWINDOW
        if !activate
            flags |= this.SWP_NOACTIVATE
        return flags
    }

    static SetVisibleBounds(hwnd, bounds, flags := "") {
        if !hwnd
            return

        if (flags = "")
            flags := this.SWP_NOZORDER | this.SWP_NOACTIVATE | this.SWP_FRAMECHANGED | this.SWP_SHOWWINDOW

        this.SetOuterBounds(hwnd, bounds, flags)

        if !this.VisibleFrame(hwnd, &frame)
            return

        try WinGetPos(&outerX, &outerY, &outerW, &outerH, "ahk_id " hwnd)
        catch
            return

        leftInset := frame.left - outerX
        topInset := frame.top - outerY
        rightInset := (outerX + outerW) - frame.right
        bottomInset := (outerY + outerH) - frame.bottom

        adjusted := {
            x: bounds.x - leftInset,
            y: bounds.y - topInset,
            width: bounds.width + leftInset + rightInset,
            height: bounds.height + topInset + bottomInset
        }

        this.SetOuterBounds(hwnd, adjusted, flags)
    }

    static SetOuterBounds(hwnd, bounds, flags) {
        DllCall("SetWindowPos"
            , "Ptr", hwnd
            , "Ptr", 0
            , "Int", bounds.x
            , "Int", bounds.y
            , "Int", bounds.width
            , "Int", bounds.height
            , "UInt", flags)
    }

    static VisibleFrame(hwnd, &frame) {
        rect := Buffer(16, 0)
        if DllCall("dwmapi\DwmGetWindowAttribute"
            , "Ptr", hwnd
            , "UInt", 9 ; DWMWA_EXTENDED_FRAME_BOUNDS
            , "Ptr", rect
            , "UInt", 16
            , "Int") != 0
            return false

        frame := {
            left: NumGet(rect, 0, "Int"),
            top: NumGet(rect, 4, "Int"),
            right: NumGet(rect, 8, "Int"),
            bottom: NumGet(rect, 12, "Int")
        }

        return frame.right > frame.left && frame.bottom > frame.top
    }
}
