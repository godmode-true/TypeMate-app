#Include <WebView2>

class GoogleWindow {
    static window := ""
    static isVisible := false
    static createErrorShown := false
    static isCreating := false
    static pendingOpen := false
    static pagePrimed := false
    static layoutPrimed := false
    static lastHintQuery := ""
    static copiedHintReplacement := ""
    static openedFromHint := false

    static Preload(*) {
        if this.HasWindow()
            return true
        if !WebView2Runtime.IsInstalled()
            return false

        if !this.Create(true)
            return false

        return this.pagePrimed
    }

    static Create(hidden := false) {
        if this.HasWindow()
            return true
        if this.isCreating {
            if !hidden
                this.pendingOpen := true
            return false
        }

        this.ResetWindowState()

        WebViewToo.DllPath := AppPaths.WebView2LoaderDll()
        if !FileExist(WebViewToo.DllPath)
            return hidden ? false : this.ShowCreateError("Не найден WebView2Loader.dll:`n" WebViewToo.DllPath)

        if hidden && !WebView2Runtime.IsInstalled()
            return false
        if !hidden && !WebView2Runtime.EnsureInstalled()
            return this.ShowCreateError(
                "Google-окно недоступно без Microsoft Edge WebView2 Runtime.`n`n"
                . "Остальные хоткеи TypeMate продолжат работать."
            )

        this.isCreating := true
        try {
            this.window := WebViewToo(, , , False)
            this.window.Opt("+Resize +MinimizeBox +MaximizeBox +SysMenu +Caption -ToolWindow")
            try this.window.Gui.OnEvent("Close", ObjBindMethod(this, "OnClose"), 1)
            try this.window.Gui.OnEvent("Size", ObjBindMethod(this, "OnWindowSize"), 1)
            this.window.NewWindowRequested(ObjBindMethod(this, "OnNewWindowRequested"))
            try this.window.IsWebMessageEnabled := true
            this.window.WebMessageReceived(ObjBindMethod(this, "OnWebMessage"))
            this.window.AddScriptToExecuteOnDocumentCreated(this.ClickToCopyScript())
            this.ApplyWindowStyles()
            this.PrimeHomePage()
            this.PrimeLayoutWhileHidden()
            try this.window.Hide()
            return true
        } catch as err {
            this.window := ""
            if !hidden
                return this.ShowCreateError(
                    "Не удалось запустить WebView2.`n`n"
                    . "Если это exe на другом компьютере, установи Microsoft Edge WebView2 Runtime.`n`n"
                    . err.Message
                )
            return false
        } finally {
            this.isCreating := false
            if this.pendingOpen
                SetTimer(ObjBindMethod(this, "Show"), -1)
        }
    }

    static Toggle() {
        if this.isVisible {
            this.Hide(true)
            return
        }

        if !this.HasWindow() && !this.Create(false)
            return

        this.Show()
    }

    static Search(query, fromHint := false) {
        query := Trim(query)
        if (query = "")
            return false

        if !this.HasWindow() && !this.Create(false)
            return false

        this.openedFromHint := !!fromHint
        this.lastHintQuery := query
        this.copiedHintReplacement := ""
        if fromHint
            FindReplaceDialog.TouchInlineCompletionSignal()

        try this.window.Navigate("https://www.google.com/search?q=" this.UrlEncode(query))
        this.pagePrimed := true
        this.Show()
        return true
    }

    static UrlEncode(value) {
        size := StrPut(value, "UTF-8")
        if (size <= 1)
            return ""

        utf8Buffer := Buffer(size)
        length := StrPut(value, utf8Buffer, "UTF-8") - 1
        encoded := ""

        Loop length {
            byte := NumGet(utf8Buffer, A_Index - 1, "UChar")
            if ((byte >= 0x30 && byte <= 0x39)
                || (byte >= 0x41 && byte <= 0x5A)
                || (byte >= 0x61 && byte <= 0x7A)
                || byte = 0x2D || byte = 0x2E || byte = 0x5F || byte = 0x7E) {
                encoded .= Chr(byte)
            } else {
                encoded .= "%" Format("{:02X}", byte)
            }
        }

        return encoded
    }

    static Show(*) {
        if !this.HasWindow()
            return

        referenceHwnd := WinExist("A")
        bounds := Dashboard.DefaultBounds(referenceHwnd)
        guiHwnd := this.GuiHwnd()
        if !guiHwnd
            return

        try this.window.Gui.Title := "Google"

        if !this.isVisible {
            hiddenFlags := WindowBounds.SWP_NOZORDER | WindowBounds.SWP_NOACTIVATE | WindowBounds.SWP_FRAMECHANGED | WindowBounds.SWP_HIDEWINDOW
            WindowBounds.SetVisibleBounds(guiHwnd, bounds, hiddenFlags)
            this.SyncWebViewBounds()
        }

        this.window.Gui.Show("Maximize")

        hwnd := this.WindowHwnd()
        if !hwnd {
            this.ResetWindowState()
            return
        }

        this.isVisible := true
        this.pendingOpen := false
        this.layoutPrimed := true
        Dashboard.EnsureTopmost(hwnd)
        try WinActivate("ahk_id " hwnd)
        Dashboard.EnsureTopmost(hwnd)
        SetTimer(ObjBindMethod(this, "SyncWebViewBounds"), -1)
        SetTimer(ObjBindMethod(this, "FocusWebView"), -80)
    }

    static FocusWebView(*) {
        if !this.isVisible || !this.HasWindow()
            return

        try this.window.MoveFocus(0)
    }

    static Hide(finishHintSession := false) {
        seed := ""
        if finishHintSession
            seed := this.ConsumeHintCloseSeed()

        if !this.HasWindow() {
            if IsObject(seed)
                this.ScheduleFindReplaceFromHint(seed)
            return
        }

        hwnd := this.GuiHwnd()
        if hwnd {
            Dashboard.ClearTopmost(hwnd)
            try DllCall("ShowWindow", "Ptr", hwnd, "Int", 0) ; SW_HIDE
        }

        this.isVisible := false
        SetTimer(ObjBindMethod(this, "PrimeHomePage"), -80)
        if IsObject(seed)
            this.ScheduleFindReplaceFromHint(seed)
    }

    static ScheduleFindReplaceFromHint(seed) {
        if !IsObject(seed)
            return
        ; Defer so Google can release focus before the dialog activates.
        SetTimer(() => FindReplaceDialog.OpenWithSeed(seed), -120)
    }

    static ConsumeHintCloseSeed() {
        if !this.openedFromHint {
            return ""
        }
        find := Trim(this.lastHintQuery)
        replacement := this.copiedHintReplacement
        this.openedFromHint := false
        this.copiedHintReplacement := ""
        if (find = "")
            return ""

        FindReplaceDialog.TouchInlineCompletionSignal()
        try VscodeIpc.RequestEditorCommand("typemate.rearmInlineCompletion")
        catch {
            ; A copied result can still seed Find/Replace when the extension is offline.
        }

        if (replacement = "")
            return ""

        return { find: find, replacement: replacement, focusReplace: true }
    }

    static PrimeLayoutWhileHidden() {
        guiHwnd := this.GuiHwnd()
        if !guiHwnd
            return

        bounds := Dashboard.DefaultBounds(0)
        this.ApplyWindowStyles()
        flags := WindowBounds.SWP_NOZORDER | WindowBounds.SWP_NOACTIVATE | WindowBounds.SWP_FRAMECHANGED | WindowBounds.SWP_HIDEWINDOW
        WindowBounds.SetVisibleBounds(guiHwnd, bounds, flags)
        this.SyncWebViewBounds()
        this.layoutPrimed := true
    }

    static PrimeHomePage(*) {
        if !this.HasWindow() || this.isVisible
            return

        try this.window.Navigate("https://www.google.com/")
        this.pagePrimed := true
    }

    static OnClose(guiObj) {
        this.Hide(true)
        return true
    }

    static OnWindowSize(guiObj, minMax, width, height) {
        if !this.isVisible
            return

        this.SyncWebViewBounds()
    }

    static OnNewWindowRequested(ICoreWebView2, Args) {
        try Args.Handled := true

        try uri := Args.Uri
        catch
            return

        if (uri = "")
            return

        try ICoreWebView2.Navigate(uri)
    }

    static OnWebMessage(sender, args) {
        message := ""
        try message := args.TryGetWebMessageAsString()
        catch
            return

        if InStr(message, "copy|") != 1
            return

        text := ""
        try text := NameInputDialog.UrlDecode(SubStr(message, 6))
        catch
            return

        text := Trim(RegExReplace(String(text), "[\r\n]+", " "))
        if (text = "")
            return

        try A_Clipboard := text
        if this.openedFromHint && StrLen(text) <= 300
            this.copiedHintReplacement := text
    }

    static ClickToCopyScript() {
        ; Keep this JS free of double quotes: Ahk2Exe treats " inside quoted
        ; continuation sections as string delimiters.
        return "
        (
        (function () {
            if (window.__typeMateClickToCopyInstalled) {
                return;
            }
            window.__typeMateClickToCopyInstalled = true;

            var DRAG_PX = 4;
            var downX = 0;
            var downY = 0;
            var didDrag = false;
            var downTarget = null;
            var chromeSelector = [
                'input', 'textarea', 'select', 'button', 'option', 'label',
                '[contenteditable]',
                '[role=textbox]', '[role=searchbox]', '[role=button]',
                '[role=combobox]', '[role=listbox]', '[role=menu]',
                '[role=menubar]', '[role=menuitem]', '[role=tab]',
                '[role=tablist]', '[role=toolbar]', '[role=slider]',
                '[role=switch]', '[role=checkbox]', '[role=radio]',
                '#searchform', '#gb', 'form[role=search]', '[role=search]',
                '[role=navigation]', '[role=banner]', 'header', 'nav'
            ].join(',');

            function postCopy(text) {
                text = String(text || '').replace(/[\r\n]+/g, ' ').trim();
                if (!text) {
                    return;
                }
                if (window.chrome && chrome.webview && chrome.webview.postMessage) {
                    chrome.webview.postMessage('copy|' + encodeURIComponent(text));
                }
            }

            function isInteractiveChrome(el) {
                if (!el || el.nodeType !== 1) {
                    el = el && el.parentElement;
                }
                if (!el) {
                    return true;
                }
                if (el.isContentEditable) {
                    return true;
                }
                return !!el.closest(chromeSelector);
            }

            function isCopyableTarget(el) {
                return !!(el && !isInteractiveChrome(el));
            }

            function isWordChar(ch) {
                return !!ch && /[\p{L}\p{N}_'’\-‑]/u.test(ch);
            }

            function isWordEdgeMark(ch) {
                return ch === String.fromCharCode(39) || ch === '’' || ch === '-' || ch === '‑';
            }

            function expandWord(text, offset) {
                if (!text || offset < 0 || offset > text.length) {
                    return '';
                }
                var start = offset;
                var end = offset;
                while (start > 0 && isWordChar(text.charAt(start - 1))) {
                    start -= 1;
                }
                while (end < text.length && isWordChar(text.charAt(end))) {
                    end += 1;
                }
                while (start < end && isWordEdgeMark(text.charAt(start))) {
                    start += 1;
                }
                while (end > start && isWordEdgeMark(text.charAt(end - 1))) {
                    end -= 1;
                }
                return text.slice(start, end);
            }

            function rangeFromPoint(x, y) {
                if (document.caretRangeFromPoint) {
                    return document.caretRangeFromPoint(x, y);
                }
                if (document.caretPositionFromPoint) {
                    var pos = document.caretPositionFromPoint(x, y);
                    if (!pos || !pos.offsetNode) {
                        return null;
                    }
                    var range = document.createRange();
                    range.setStart(pos.offsetNode, pos.offset);
                    range.collapse(true);
                    return range;
                }
                return null;
            }

            function wordAtPoint(x, y) {
                var range = rangeFromPoint(x, y);
                if (!range || !range.startContainer) {
                    return '';
                }
                var node = range.startContainer;
                if (node.nodeType !== Node.TEXT_NODE) {
                    return '';
                }
                return expandWord(node.textContent || '', range.startOffset);
            }

            function selectWordAtPoint(x, y) {
                var range = rangeFromPoint(x, y);
                if (!range || !range.startContainer || range.startContainer.nodeType !== Node.TEXT_NODE) {
                    return;
                }
                var text = range.startContainer.textContent || '';
                var offset = range.startOffset;
                var start = offset;
                var end = offset;
                while (start > 0 && isWordChar(text.charAt(start - 1))) {
                    start -= 1;
                }
                while (end < text.length && isWordChar(text.charAt(end))) {
                    end += 1;
                }
                while (start < end && isWordEdgeMark(text.charAt(start))) {
                    start += 1;
                }
                while (end > start && isWordEdgeMark(text.charAt(end - 1))) {
                    end -= 1;
                }
                if (start >= end) {
                    return;
                }
                var wordRange = document.createRange();
                wordRange.setStart(range.startContainer, start);
                wordRange.setEnd(range.startContainer, end);
                var sel = window.getSelection();
                if (!sel) {
                    return;
                }
                sel.removeAllRanges();
                sel.addRange(wordRange);
            }

            function isModifierBypass(event) {
                return !!(event && (event.ctrlKey || event.metaKey));
            }

            function blockEvent(event) {
                event.preventDefault();
                event.stopPropagation();
                if (typeof event.stopImmediatePropagation === 'function') {
                    event.stopImmediatePropagation();
                }
            }

            document.addEventListener('mousedown', function (event) {
                if (event.button !== 0 || isModifierBypass(event)) {
                    return;
                }
                downX = event.clientX;
                downY = event.clientY;
                didDrag = false;
                downTarget = event.target;
            }, true);

            document.addEventListener('mousemove', function (event) {
                if (event.buttons !== 1 || isModifierBypass(event)) {
                    return;
                }
                if (Math.abs(event.clientX - downX) > DRAG_PX
                    || Math.abs(event.clientY - downY) > DRAG_PX) {
                    didDrag = true;
                }
            }, true);

            document.addEventListener('click', function (event) {
                // Enter can submit a form without a new mouse gesture.
                if (event.button !== 0 || event.detail === 0 || isModifierBypass(event)) {
                    return;
                }
                if (!isCopyableTarget(event.target) && !isCopyableTarget(downTarget)) {
                    return;
                }
                if (didDrag) {
                    blockEvent(event);
                    return;
                }
                var word = wordAtPoint(event.clientX, event.clientY);
                if (!word) {
                    return;
                }
                blockEvent(event);
                selectWordAtPoint(event.clientX, event.clientY);
                postCopy(word);
            }, true);

            document.addEventListener('mouseup', function (event) {
                if (event.button !== 0 || !didDrag || isModifierBypass(event)) {
                    return;
                }
                if (!isCopyableTarget(event.target) && !isCopyableTarget(downTarget)) {
                    return;
                }
                requestAnimationFrame(function () {
                    var sel = window.getSelection();
                    var text = sel ? String(sel.toString() || '') : '';
                    if (text.trim()) {
                        postCopy(text);
                    }
                });
            }, true);
        })();
        )"
    }

    static Shutdown(*) {
        oldWindow := this.window
        if IsObject(oldWindow) {
            try oldWindow.Hide()
            try oldWindow.Destroy()
        }
        this.ResetWindowState()
    }

    static ResetWindowState() {
        this.window := ""
        this.isVisible := false
        this.pendingOpen := false
        this.pagePrimed := false
        this.layoutPrimed := false
        this.lastHintQuery := ""
        this.copiedHintReplacement := ""
        this.openedFromHint := false
    }

    static ApplyWindowStyles() {
        hwnd := this.WindowHwnd()
        if hwnd
            Dashboard.ApplyShellWindowStyles(hwnd)
    }

    static SyncWebViewBounds(*) {
        if !this.HasWindow()
            return
        if (!this.isVisible && !this.pagePrimed)
            return

        try this.window.Gui.GetClientPos(, , &width, &height)
        catch
            return

        if (width <= 0 || height <= 0)
            return

        try this.window.Gui["WebViewTooContainer"].Move(0, 0, width, height)
        try {
            if IsObject(this.window)
                this.window.Fill()
        }
    }

    static HasWindow() {
        return this.WindowHwnd() != 0
    }

    static WindowHwnd() {
        if !IsObject(this.window)
            return 0

        try hwnd := this.window.Hwnd
        catch {
            this.ResetWindowState()
            return 0
        }

        if hwnd && DllCall("IsWindow", "Ptr", hwnd)
            return hwnd

        this.ResetWindowState()
        return 0
    }

    static GuiHwnd() {
        if !IsObject(this.window)
            return 0

        try hwnd := this.window.Gui.Hwnd
        catch {
            this.ResetWindowState()
            return 0
        }

        if hwnd && DllCall("IsWindow", "Ptr", hwnd)
            return hwnd

        this.ResetWindowState()
        return 0
    }

    static ShowCreateError(message) {
        if !this.createErrorShown {
            this.createErrorShown := true
            ThemedDialog.Alert("TypeMate", message)
        }
        return false
    }
}
