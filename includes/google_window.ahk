#Include <WebView2>

class GoogleWindow {
    static window := ""
    static isVisible := false
    static createErrorShown := false
    static isCreating := false
    static pendingOpen := false
    static pagePrimed := false
    static layoutKey := ""
    static request := ""
    static returnHwnd := 0
    static homeTitle := "Google   ·   Enter — найти имя, название или слово      Ctrl+Enter — обычный поиск"
    static answerInstruction := "Для расшифровки восстанови по слуху слово, выражение, термин, аббревиатуру, имя или название (место, улица, район, ЖК, бренд, организация, произведение). Первая строка — только ответ в «ёлочках» без пояснений. Сохрани форму слова, регистр, дефисы и оригинальное название. Для человека дай «Имя Фамилия», при известном личном публичном аккаунте «Имя Фамилия (@ник)». Если неясно, дай «?». Ниже укажи соцсеть вместе с @ником, если она известна. Повтори ответ и кратко поясни."
    static lastQuery := ""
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
        if this.isCreating {
            if !hidden && !this.pendingOpen
                this.pendingOpen := ObjBindMethod(this, "Toggle")
            return false
        }
        if this.HasWindow()
            return true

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
            this.window := WebViewToo("", , , False)
            this.window.AreHostObjectsAllowed := false
            this.window.Gui.BackColor := "222428"
            this.window.Gui["WebViewTooContainer"].Text := ""
            this.window.DefaultBackgroundColor := "222428"
            this.window.Opt("+Resize +MinimizeBox +MaximizeBox +SysMenu +Caption -ToolWindow")
            try this.window.Gui.OnEvent("Close", ObjBindMethod(this, "OnClose"), 1)
            this.window.NewWindowRequested(ObjBindMethod(this, "OnNewWindowRequested"))
            this.window.IsWebMessageEnabled := true
            this.window.WebMessageReceived(ObjBindMethod(this, "OnWebMessage"))
            this.window.NavigationStarting(ObjBindMethod(this, "OnNavigationStarting"))
            this.window.DOMContentLoaded(ObjBindMethod(this, "OnDocumentReady"))
            this.window.NavigationCompleted(ObjBindMethod(this, "OnNavigationCompleted"))
            this.window.AddScriptToExecuteOnDocumentCreated(this.SearchScript())
            this.ApplyWindowStyles()
            this.PrimeHomePage()
            this.PrimeLayoutWhileHidden()
            try this.window.Hide()
            return true
        } catch as err {
            try this.window.Destroy()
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
            if this.pendingOpen {
                SetTimer(this.pendingOpen, -1)
                this.pendingOpen := false
            }
        }
    }

    static Toggle() {
        if this.isVisible {
            this.Hide(true)
            return
        }

        if this.Create(false) {
            if !this.pagePrimed
                this.PrimeHomePage()
            this.Show()
        }
    }

    static Search(query, fromHint := false) {
        query := Trim(query)
        if (query = "")
            return false
        if this.isCreating {
            this.pendingOpen := ObjBindMethod(this, "Search", query, fromHint)
            return true
        }
        if !this.Create(false)
            return false

        this.openedFromHint := !!fromHint
        this.lastHintQuery := query
        if fromHint
            FindReplaceDialog.TouchInlineCompletionSignal()

        this.Show()
        return this.Submit(query)
    }

    static Submit(query, aiMode := true) {
        this.CancelRequest()
        this.copiedHintReplacement := ""
        this.lastQuery := query
        search := aiMode ? query "`n" this.answerInstruction : query
        url := "https://www.google.com/search?q=" this.UrlEncode(search) (aiMode ? "&udm=50&hl=ru" : "")
        this.request := { url: url, search: search, ai: aiMode, navId: 0, clipboard: DllCall("GetClipboardSequenceNumber", "UInt")
            , timeout: ObjBindMethod(this, "OnTimeout") }
        this.window.Gui.Title := "Google   ·   Отправляю запрос…"
        ; Allow for page load before the response observer starts.
        SetTimer(this.request.timeout, aiMode ? -45000 : -18000)
        try this.window.Navigate(url)
        catch {
            this.NothingCopied("Не удалось отправить запрос. Повторите поиск.", "error")
            return false
        }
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

        if !this.isVisible
            this.returnHwnd := referenceHwnd
        this.window.Gui.Title := this.homeTitle
        changed := this.PositionHidden(guiHwnd, bounds)
        cloak := (changed || !DllCall("IsZoomed", "Ptr", guiHwnd)) && NameInputDialog.SetCloaked(guiHwnd, true)
        try {
            this.window.Gui.Show("Maximize")
            this.isVisible := true
            if cloak || changed
                this.SyncWebViewBounds()
            hwnd := this.WindowHwnd()
            Dashboard.EnsureTopmost(hwnd)
        } finally {
            if cloak
                NameInputDialog.SetCloaked(guiHwnd, false)
        }

        try WinActivate("ahk_id " hwnd)
        this.FocusWebView()
        if cloak
            SetTimer(ObjBindMethod(this, "FocusWebView"), -40)
    }

    static FocusWebView() {
        if !this.isVisible || this.request
            return
        if WinActive("ahk_id " this.GuiHwnd())
            try this.window.MoveFocus(0)
        try this.window.PostWebMessageAsString("focus")
    }

    static Hide(finishHintSession := false) {
        this.CancelRequest()
        this.lastQuery := ""
        seed := ""
        if finishHintSession
            seed := this.ConsumeHintCloseSeed()

        if !this.HasWindow() {
            if IsObject(seed)
                this.ScheduleFindReplaceFromHint(seed)
            return
        }

        hwnd := this.GuiHwnd()
        active := hwnd && WinActive("ahk_id " hwnd)
        this.isVisible := false
        if hwnd {
            try DllCall("ShowWindow", "Ptr", hwnd, "Int", 0) ; SW_HIDE
            Dashboard.ClearTopmost(hwnd)
        }
        if active && this.returnHwnd && WinExist("ahk_id " this.returnHwnd)
            try WinActivate("ahk_id " this.returnHwnd)
        this.returnHwnd := 0
        this.PrimeHomePage()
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

        this.PositionHidden(guiHwnd, Dashboard.DefaultBounds(0))
        this.SyncWebViewBounds()
    }

    static PositionHidden(guiHwnd, bounds) {
        key := bounds.x "|" bounds.y "|" bounds.width "|" bounds.height
        if this.isVisible || (this.layoutKey = key && DllCall("IsZoomed", "Ptr", guiHwnd))
            return false

        hiddenFlags := WindowBounds.SWP_NOZORDER | WindowBounds.SWP_NOACTIVATE | WindowBounds.SWP_HIDEWINDOW
        WindowBounds.SetVisibleBounds(guiHwnd, bounds, hiddenFlags)
        this.layoutKey := key
        return true
    }

    static PrimeHomePage(*) {
        if !this.HasWindow() || this.isVisible
            return

        this.pagePrimed := false
        try {
            this.window.Navigate("https://www.google.com/")
            this.pagePrimed := true
        }
    }

    static OnClose(guiObj) {
        this.Hide(true)
        return true
    }

    static OnNewWindowRequested(ICoreWebView2, Args) {
        try Args.Handled := true

        try uri := Args.Uri
        catch
            return

        if !RegExMatch(uri, "i)^https?://")
            return

        try ICoreWebView2.Navigate(uri)
    }

    static IsSearchPage(url) {
        return RegExMatch(url, "i)^https://www\.google\.com/(?:search|webhp)?(?:[?#]|$)")
    }

    ; Google can reload the same query in a new document with extra URL parameters.
    ; Do not carry a pending copy over to a different search or another result tab.
    static MatchesRequest(url, pending) {
        if url == pending.url
            return true
        if !RegExMatch(url, "^https://www\.google\.com/search\?([^#]+)", &match)
            return false
        params := Map()
        for item in StrSplit(match[1], "&") {
            if item = ""
                continue
            field := StrSplit(item, "=", , 2)
            key := Dashboard.UrlDecode(field[1])
            if !(key == "q" || key == "udm" || key == "tbm")
                continue
            if key == "tbm" || params.Has(key) || field.Length != 2
                return false
            params[key] := Dashboard.UrlDecode(field[2])
        }
        if !(params.Get("udm", "") == (pending.ai ? "50" : ""))
            return false
        ; A redirect may fold the line break before the instruction into a space.
        query := params.Get("q", "")
        return query == pending.search || (pending.ai
            && RegExReplace(query, "[ \t\r\n]+", " ") == RegExReplace(pending.search, "[ \t\r\n]+", " "))
    }

    static OnNavigationStarting(sender, args) {
        pending := this.request
        if !pending
            return
        if !pending.navId && this.MatchesRequest(args.Uri, pending) {
            pending.navId := args.NavigationId
            this.window.Gui.Title := pending.ai
                ? "Google   ·   Ищу ответ ИИ…      Ctrl+Enter — обычный поиск"
                : "Google   ·   Обычный поиск…      Enter — найти имя, название или слово"
        } else if pending.navId {
            if (args.NavigationId = pending.navId || !args.IsUserInitiated) && this.MatchesRequest(args.Uri, pending)
                pending.navId := args.NavigationId
            else
                this.NothingCopied(RegExMatch(args.Uri, "i)^https://(?:www\.)?google\.com/sorry/")
                    ? "Google просит пройти проверку. После неё повторите запрос."
                    : "Страница изменилась до получения ответа.")
        }
    }

    static OnDocumentReady(sender, args) {
        if !this.isVisible || !this.IsSearchPage(sender.Source)
            return
        if this.request {
            if this.request.navId = args.NavigationId && this.MatchesRequest(sender.Source, this.request) {
                ; Keep the original clue separate even when Google folds the prompt onto one line.
                mode := this.request.ai ? "ai|" SubStr(this.lastQuery, 1, 300) : "web"
                sender.PostWebMessageAsString("watch|" args.NavigationId "|" mode)
            }
        } else if !InStr(sender.Source, "/search") {
            this.FocusWebView()
        }
    }

    static OnNavigationCompleted(sender, args) {
        if args.IsSuccess {
            ; Some Google navigations replace the document during load.
            if this.request && this.request.navId = args.NavigationId
                this.OnDocumentReady(sender, args)
            return
        }
        if this.request && this.request.navId = args.NavigationId
            this.NothingCopied("Не удалось загрузить результаты. Проверьте подключение.", "error")
        else if !this.request && !this.isVisible
            this.pagePrimed := false
    }

    static CancelRequest() {
        if this.request {
            SetTimer(this.request.timeout, 0)
            this.request := ""
        }
    }

    static OnTimeout() {
        if this.request
            this.NothingCopied("Google не успел ответить. Повторите запрос.")
    }

    static NothingCopied(reason, kind := "info") {
        this.CancelRequest()
        this.window.Gui.Title := "Google   ·   Ничего не скопировано   ·   " reason
        try NotificationCenter.Show("Ничего не скопировано", reason, kind, 3600)
    }

    static OnWebMessage(sender, args) {
        if !this.isVisible || !this.IsSearchPage(args.Source)
            return
        try message := args.TryGetWebMessageAsString()
        catch
            return

        parts := StrSplit(message, "|", , 3)
        if parts.Length != 3
            return
        if parts[1] = "search" {
            if !(sender.Source == args.Source)
                return
            if parts[2] = "original" && this.lastQuery != "" {
                this.Submit(this.lastQuery, false)
                return
            }
            query := Trim(parts[3])
            ; The native "All" tab can put the entire AI question back into Google's search field.
            if (SubStr(query, -StrLen(this.answerInstruction)) == this.answerInstruction)
                query := RTrim(SubStr(query, 1, StrLen(query) - StrLen(this.answerInstruction)), " `t`r`n")
            if query != "" && (parts[2] = "ai" || parts[2] = "web")
                this.Submit(query, parts[2] = "ai")
            return
        }

        pending := this.request
        if !pending || !pending.navId || parts[2] != pending.navId
            return
        ; History updates can add tracking parameters between posting and receipt.
        ; Both URLs must still identify the same request and mode.
        if !this.MatchesRequest(args.Source, pending) ||
            (!(sender.Source == args.Source) && !this.MatchesRequest(sender.Source, pending)) {
            this.NothingCopied("Страница изменилась до получения ответа.")
            return
        }
        if parts[1] = "empty" {
            if parts[3] = "selected"
                this.NothingCopied("Вариант выделен. Проверьте его и нажмите Ctrl+C для копирования.")
            else if parts[3] = "ambiguous" && pending.ai
                this.NothingCopied("Google ответил «?». Уточните запрос или нажмите Ctrl+Enter для обычного поиска.")
            else if parts[3] = "unclear"
                this.NothingCopied("Не удалось однозначно подтвердить написание.")
            else if pending.ai
                this.NothingCopied("Нет краткого ответа ИИ. Ctrl+Enter — обычный поиск.")
            else
                this.NothingCopied("Нет подтверждённого варианта. Enter в строке поиска — спросить ИИ.")
            return
        }
        site := parts[1] = "profile" ? "instagram" : ""
        if RegExMatch(parts[1], "^answer:([a-z]+)$", &account)
            site := account[1]
        else if parts[1] != "answer" && parts[1] != "profile"
            return
        text := Trim(parts[3])
        if (text = "" || StrLen(text) > 120 || RegExMatch(text, "[\x00-\x1f|\x7f]")) {
            this.NothingCopied("В ответе ИИ нет однозначного варианта.")
            return
        }
        if InStr(text, "(@")
            text := SocialProfile.Annotate(text)
        if pending.clipboard != DllCall("GetClipboardSequenceNumber", "UInt") {
            this.NothingCopied("Буфер уже изменился. Вариант Google — " text)
            return
        }
        if !WinActive("ahk_id " this.GuiHwnd()) {
            this.NothingCopied("Окно неактивно. Вариант Google — " text)
            return
        }

        this.CancelRequest()
        try {
            A_Clipboard := text
            if !(A_Clipboard == text)
                throw Error("Clipboard changed")
        } catch {
            this.NothingCopied("Буфер недоступен. Вариант Google — " text, "error")
            return
        }
        if this.openedFromHint
            this.copiedHintReplacement := text
        this.window.Gui.Title := "Google   ·   Скопировано   ·   " text
        title := parts[1] = "profile" ? "Скопировано из профиля" : "Скопировано в буфер обмена"
        try NotificationCenter.Show(title, text, "success", 4200)
        ; A clipboard acknowledgement must not wait for idle time or pause VLC.
        if NotificationSettings.TaskSoundsEnabled()
            try TaskNotificationSound.Play(AppPaths.TaskSoundPath("clipboard-copy"))
        if site != "" {
            try SocialProfile.Remember(text, site)
            catch as err
                AppErrorHandler.Report("GoogleWindow.RememberProfileSite", err)
        }
    }

    static SearchScript() {
        ; Ahk2Exe requires single quotes inside this continuation.
        return "
        (
        (() => {
            if (window !== window.top || location.origin !== 'https://www.google.com' ||
                !['/', '/webhp', '/search'].includes(location.pathname)) return;
            const bridge = window.chrome?.webview;
            if (!bridge) return;

            const searchBox = 'textarea[name=q], input[name=q]';
            const composer = 'textarea[placeholder],textarea[role=searchbox],textarea[role=textbox][aria-label],input[role=searchbox],' +
                '[contenteditable][role=searchbox],[contenteditable][role=textbox]:is([aria-label],[aria-placeholder],[data-placeholder])';
            function focusSearch(force) {
                if (location.pathname === '/search') return;
                const box = document.querySelector(searchBox);
                if (box && (force === true || !document.activeElement || document.activeElement === document.body || document.activeElement === document.documentElement))
                    box.focus({preventScroll: true});
            }
            document.addEventListener('DOMContentLoaded', focusSearch, {once: true});
            window.addEventListener('focus', focusSearch);

            window.addEventListener('keydown', event => {
                if (!event.isTrusted || event.isComposing || event.keyCode === 229 || event.altKey || event.metaKey) return;
                const field = event.target;
                if (field === document.body && event.key.length === 1) focusSearch();
                if (event.key !== 'Enter' || event.shiftKey) return;
                const inAi = new URLSearchParams(location.search).get('udm') === '50';
                if (field.closest?.('dialog,[role=dialog],[role=alertdialog],[aria-hidden=true]')) return;
                const box = field.matches?.(searchBox) || (inAi && field.matches?.(composer)) ? field :
                    field === document.body ? document.querySelector(searchBox) : null;
                const form = box?.form || box?.closest?.('form');
                if (box?.disabled || box?.readOnly || box?.getAttribute?.('aria-disabled') === 'true' ||
                    box?.getAttribute?.('aria-readonly') === 'true' ||
                    form?.querySelector('input[type=file]')?.files?.length) return;
                const query = (box?.isContentEditable ? box.innerText : box?.value)?.trim();
                let message;
                if (inAi && event.ctrlKey && (field === document.body || (box && !query))) {
                    message = 'search|original|web';
                } else {
                    if (!query || (field !== box && location.pathname === '/search' && !event.ctrlKey)) return;
                    message = 'search|' + (event.ctrlKey ? 'web|' : 'ai|') + query;
                }
                if (!event.repeat) bridge.postMessage(message);
                event.preventDefault();
                event.stopImmediatePropagation();
            }, true);

            const params = new URLSearchParams(location.search);
            const withoutLayoutMarks = value => value.replace(/[\u00ad\u200b\u200e\u200f\u2060\ufeff]/gu, '');
            const clean = value => withoutLayoutMarks(value).normalize('NFC').replace(/\s+/gu, ' ').trim();
            const normalize = value => clean(value).toLowerCase().replace(/ё/g, 'е');
            const visible = el => el.getClientRects().length && el.checkVisibility?.({visibilityProperty: true}) !== false &&
                !el.closest('[aria-hidden=true],[role=dialog],[data-text-ad],[data-ad-slot]');
            const readable = el => visible(el) && !el.closest('[aria-busy=true],aside,[role=complementary],li,[role=listitem]');
            const headings = 'h1,h2,h3,h4,[role=heading]';
            const answerLabel = /^(?:Ответ (?:в режиме ИИ|режима ИИ|(?:от )?ИИ)|AI (?:Mode )?(?:response|answer)|(?:Response|Answer) in AI Mode|ЖИ (?:режиміндегі жауап|жауабы))(?:$|[\s:.,])/iu;
            const overviewLabel = /^(Обзор от ИИ|AI Overview)$/i;
            const controlSelector = 'button[aria-label],[role=button][aria-label],button[title],[role=button][title]';
            const controlLabel = el => clean(el.getAttribute('aria-label') || el.getAttribute('title') || '');
            const copyEnabled = button => /^(?:С?копировать (?:текст|ответ|текст ответа)(?: ИИ)?|Copy (?:AI )?(?:text|answer|response)|(?:Жауапты|Мәтінді) көшіру)$/iu.test(controlLabel(button)) &&
                !button.disabled && button.getAttribute('aria-disabled') !== 'true' && readable(button) &&
                !button.closest('nav,header,footer,form,pre,code,#tads,#tadsb');
            const generating = button => /^(?:Остановить(?: генерацию| создание)?(?: ответа?)?|Stop(?: generating)?(?: response| answer)?|Тоқтату)$/iu
                .test(controlLabel(button)) && !button.disabled && button.getAttribute('aria-disabled') !== 'true' && visible(button);

            // WebView2 includes screen-reader announcements in innerText. A clipped
            // inline label also creates a line break on either side of the highlight.
            const highlightLabel = /(?:\r?\n)?\[(?:(?:начало|конец) выделения|(?:start|end) of highlight)\](?:\r?\n)?/giu;
            function answerText(el) {
                return withoutLayoutMarks(el.innerText).replace(highlightLabel, (label, at, text) => {
                    // Rejoin inline fragments, but keep separate answers on separate lines.
                    if (!label.includes('\n') || /[\s«“„(\x22]/u.test(text.charAt(at - 1)) ||
                        /[\s»”)\x22]/u.test(text.charAt(at + label.length))) return '';
                    return '\n';
                }).trim();
            }

            const regions = 'section,[role=region],article';
            const markers = headings + ',section[aria-label],[role=region][aria-label],article[aria-label]';
            const nonAnswer = 'nav,form,footer,pre,code,[role=status],[role=toolbar],[role=navigation],#tads,#tadsb,' +
                'a,button,[role=button],aside,[role=complementary],li,[role=listitem]';
            const mixedContent = 'aside,li,pre,code,[aria-busy=true],[data-text-ad],[data-ad-slot]';
            function markerLabel(el) {
                const label = el.getAttribute?.('aria-label');
                return clean(label || el.textContent || '');
            }

            function linkOnly(el, text) {
                const link = el.querySelector?.('a[href]');
                return link?.innerText && clean(link.innerText) === clean(text);
            }

            // A heading can be the only child of a header. Look after it, stopping
            // at the response boundary instead of scanning unrelated page text.
            function firstBlock(heading, column) {
                const boundary = heading.closest(regions);
                let marker = heading.matches?.(regions) ? null : heading;
                let root = marker ? heading.parentElement : heading;
                for (let depth = 0; root && root !== document.body && depth < 3; depth++) {
                    const region = boundary || root;
                    const children = Array.from(root.children);
                    const blocks = column ? children.slice(children.indexOf(marker) + 1) : region.querySelectorAll('p,[role=paragraph]');
                    for (const el of blocks) {
                        if (!/^(DIV|P|ARTICLE|SECTION|SPAN)$/.test(el.tagName) || !visible(el) ||
                            el.closest(nonAnswer) || el.matches(headings)) continue;
                        if (el.closest('[aria-busy=true]') || el.querySelector?.('[aria-busy=true]')) return null;
                        const text = answerText(el);
                        if (!text || linkOnly(el, text)) continue;
                        return {answer: el, text, region, root};
                    }
                    if (!column || root === boundary || root.matches?.('main,[role=main]')) break;
                    marker = root;
                    root = root.parentElement;
                }
                return null;
            }

            function readAnswer(direct) {
                // The stop button may be in the composer, outside the response.
                const controls = direct ? Array.from(document.querySelectorAll(controlSelector)) : [];
                if (controls.some(generating)) return null;
                // In a conversation the earlier response can still have an enabled
                // copy control while the current answer has only its heading.
                const candidates = Array.from(document.querySelectorAll(markers));
                if (direct) candidates.reverse();
                for (const heading of candidates) {
                    const label = markerLabel(heading);
                    const column = answerLabel.test(label);
                    if (!column && !overviewLabel.test(label)) continue;
                    if (heading.closest('[hidden],[aria-hidden=true],[role=dialog],[data-text-ad],[data-ad-slot],' + nonAnswer)) continue;
                    const block = firstBlock(heading, column);
                    if (!block) {
                        if (direct) return null;
                        continue;
                    }
                    const {answer, region, root} = block;
                    let {text} = block;
                    const toolbar = direct && region === root && !root.matches?.(regions) ? root.parentElement || root : region;
                    const ready = Array.from(toolbar.querySelectorAll(controlSelector)).some(copyEnabled);
                    // The name, an optional standalone account and the explanation
                    // can be separate siblings. Never walk into the sources column.
                    const fragments = [answer];
                    if (column && !text.includes('\n')) {
                        let next = answer.nextElementSibling;
                        let paragraphs = 0;
                        for (let i = 0; i < 4 && next && readable(next); i++, next = next.nextElementSibling) {
                            if (next.closest(nonAnswer)) break;
                            const paragraph = next.tagName === 'P' || next.matches('[role=paragraph]') ||
                                (next.tagName === 'DIV' && !next.querySelector('a,button,aside,ul,ol,' + headings));
                            if (!paragraph) break;
                            const extra = answerText(next);
                            if (!extra) continue;
                            text += '\n' + extra;
                            fragments.push(next);
                            if (!/^(?:\(@[\w.]+\)|\[@[\w.]+\])$/u.test(extra) && !accountLabel(extra) && ++paragraphs === 2) break;
                        }
                    }
                    return { text, ready, answer, region, fragments };
                }
                // Some layouts only expose the toolbar. Stay inside its response,
                // and require the requested delimiter at the very start.
                if (direct) {
                    for (const button of controls.reverse()) {
                        if (!copyEnabled(button)) continue;
                        for (let el = button.parentElement; el && el !== document.body; el = el.parentElement) {
                            if (!readable(el) || el.matches('main,[role=main]')) break;
                            const text = answerText(el);
                            if (text.startsWith('«')) {
                                if (el.querySelector?.(mixedContent) || linkOnly(el, text)) return null;
                                return { text, ready: true, fragments: [el] };
                            }
                            if (el.matches(regions)) break;
                        }
                    }
                    // A localized live response can have neither a known heading nor a
                    // known button label. Accept only one isolated, repeated definition.
                    const live = Array.from(document.querySelectorAll(':is(main,[role=main]) :is([aria-live=polite],[role=log])'))
                        .filter(el => readable(el) && !el.closest(nonAnswer));
                    if (live.length === 1) {
                        const el = live[0];
                        if (el.querySelector('a,' + mixedContent)) return null;
                        const text = answerText(el);
                        const pair = text.match(/^«([^«»\r\n]{2,80})»\.?\s+([^\r\n]+[.!?…])(?:\r?\n|$)/u);
                        if (pair && headword(pair[2], pair[1])) return {text, ready: false, fragments: [el]};
                    }
                }
                return null;
            }

            // Google resolves the entity. Only decode a short, complete first line.
            // Never search later paragraphs, highlights or captions for an answer.
            const handleSuffix = / \(@((?=[\w.]{1,30}\))\w+(?:\.\w+)*)\)$/u;
            // A source chip may be inline or on its own line in innerText.
            const sourceBadge = row => row?.match(/^[\p{L}\d._-]+(?: [\p{L}\d._-]+)?\s*[·•]\s*@?([\w.]{1,30})(?:\s*\+\s*\d+)?$/u)?.[1];
            const sameHandle = (a, b) => !!a && !!b && a.toLowerCase() === b.toLowerCase();
            const namePair = /^(\p{Lu}[\p{L}\p{M}’'ʼ-]+) (\p{Lu}[\p{L}\p{M}’'ʼ-]+)$/u;
            const wordPart = /[\p{L}\p{M}\d_’'ʼ‐‑-]/u;
            const closingQuote = { '«': '»', '“': '”', '„': '“', '\x22': '\x22' };
            const unquote = text => text && closingQuote[text[0]] === text.at(-1) ? text.slice(1, -1).trim() : text;
            // A dash between two proper names may be part of the title. Never use
            // the first name alone as the fallback when the full title lacks proof.
            function routeTitle(line) {
                const parts = line.split(/ [—–] /u, 2);
                if (parts.length !== 2 || !parts.every(part =>
                    part.split(' ').every(word => /^\p{Lu}[\p{L}\p{M}\d’'ʼ‐‑-]*$/u.test(word)))) return '';
                return line.slice(0, parts[0].length + 3 + parts[1].length);
            }
            // A refusal can precede or follow the verb. Keep both cues in one sentence.
            function unresolved(text) {
                return text.split(/[.!?…]/u).some(sentence =>
                    /(?:^| )(?:не удалось|невозможно|нельзя|трудно|сложно|недостаточно)(?: |$)/u.test(sentence) &&
                    /определить|установить|подтверж?д|сказать|точный ответ/u.test(sentence));
            }
            function candidateKind(value) {
                if (value.length < 2 || value.length > 80 || value.split(' ').length > 10) return '';
                // Refusals, field labels and echoes of the instruction are not candidates.
                if (/^(?:что |как (?:пиш|правиль)|пишется |(?:правильное )?написание$|ответ(?: |$))/iu.test(value) ||
                    /^(?:имя(?: фамилия| собственное)?|название(?: в оригинале| [а-яё]+)?|неизвестно)$/iu.test(value) ||
                    /^(?:нет |ничего |уточните(?: |$)|не (?:могу|удалось|знаю|уверен)(?: |$))|(?:^| )недостаточно(?: |$)| не найден/iu.test(value) ||
                    /^(?:нуж(?:ен|на|ны|но) .*?(?:контекст|информац|данн)|(?:звук|речь) неразборчив)/iu.test(value) ||
                    /^(?:(?:возможные )?варианты(?: написания)?|правильный ответ)$/iu.test(value) || unresolved(normalize(value)))
                    return '';
                if (/^\p{Lu}{2,8}\/\p{Lu}{2,8}$|^\p{Lu}#$|^\.\p{Lu}{2,10}$/u.test(value)) return 'name';
                // Keep the inner quotes of a development, station or organisation.
                // Two separate quoted alternatives must not turn into a single name.
                const plain = value.replace(/^([^«»“”„\x22]+ )([«“„\x22].+[»”“\x22])$/u, (_, prefix, title) => prefix + unquote(title));
                if (!/\p{L}/u.test(plain) || /https?\.|www\.|\.\.|:(?![\p{L}\d])|№(?! ?\d)/iu.test(plain)) return '';
                // Compound titles require corroboration of the complete heading.
                if (routeTitle(plain) === plain ||
                    (/^[-\p{L}\p{M}\d ’'ʼ‐‑.]+, \d+\p{L}?(?:\/\d+\p{L}?)?$/u.test(plain) && /\p{Lu}/u.test(plain)) ||
                    /^\p{Lu}[\p{L}\p{M}\d ’'ʼ‐‑-]+, [\p{L}\p{M}\d ’'ʼ‐‑-]+[!?]?$/u.test(plain)) return 'title';
                // Unusual brand typography requires a second, complete heading.
                // A quoted sentence or a matching query alone is not enough.
                if (/^(?:\p{Lu}\.){2,8}$/u.test(plain) ||
                    /^\p{Lu}[\p{L}\d &’'‐‑-]*,? \p{Lu}\p{Ll}{1,3}\.$/u.test(plain) ||
                    /^\p{Lu}[\p{L}\d ’'‐‑-]*[!・*](?: ?\p{L}[\p{L}\d ’'‐‑-]*)?$/u.test(plain) ||
                    /^\d+\p{Ll}[\p{Ll}\d-]+$/u.test(plain)) return 'heading';
                if (!/^[\p{L}\d][\p{L}\p{M}\d₀-₉ &’'ʼ.:№+‐‑-]*[\p{L}\p{M}\d₀-₉+]$/u.test(plain) ||
                    / (?:или|либо|or) /iu.test(plain)) return '';
                if (/\p{Lu}|№\s?\d|^\d+[-‐‑]\p{Ll}+ /u.test(plain) || /^[a-z][a-z\d-]+$/u.test(plain)) return 'name';
                if (/^\p{Ll}.* \d+ \p{Ll}/u.test(plain)) return 'numbered';
                return /^[\p{Ll}\p{M}]+(?:[ ’'ʼ‐‑-][\p{Ll}\p{M}]+){0,6}$/u.test(plain) ? 'term' : '';
            }

            // Compare whole runs of query words, ignoring spacing and hyphenation.
            // The appended Google instruction and unrelated parts of the page are
            // never spelling evidence. Distance only validates an answer, never edits it.
            const letters = text => normalize(text).replace(/\u0301/gu, '').match(/[\p{L}\d]+/gu) || [];
            let query, queryWords, queryPhrase;
            function matchesSpelling(value, clue = query) {
                const spellingQuestion = /пиш[еу]т|писать|написан|правильн|слитно|раздельно|дефис| или /u.test(query);
                const target = letters(value).join('');
                const words = letters(clue);
                // A context word copied verbatim from a longer clue is weak
                // evidence unless the user explicitly asked how to spell it.
                if (!spellingQuestion && clue !== normalize(value) && wholePhrase(clue, normalize(value))) return false;
                // Doubled consonants are often placed on the wrong syllable.
                if (spellingQuestion) {
                    const singles = word => word.replace(/(\p{L})\1+/gu, '$1');
                    if (words.some(word => singles(word) === singles(target))) return true;
                }
                // Two changed letters can already turn a short headword into a
                // different word of the same family. Require stronger evidence then.
                const limit = Math.min(2, Math.floor(target.length / 6));
                let prev = Array.from({length: target.length + 1}, (_, i) => i);
                let row = [];
                for (const word of words) {
                    prev[0] = 0;
                    for (const char of word) {
                        row[0] = prev[0] + 1;
                        for (let i = 1; i <= target.length; i++)
                            row[i] = Math.min(row[i-1] + 1, prev[i] + 1, prev[i-1] + (target[i-1] === char ? 0 : 1));
                        [row, prev] = [prev, row];
                    }
                    if (prev[target.length] <= limit) return true;
                }
                return false;
            }

            function wholePhrase(text, phrase) {
                for (let i = text.indexOf(phrase); i !== -1; i = text.indexOf(phrase, i + 1)) {
                    const edges = text.charAt(i - 1) + text.charAt(i + phrase.length);
                    if (!wordPart.test(edges)) return true;
                }
                return false;
            }

            // Only compare forms of the proposed first line. Never build a name from
            // loose words in the page, or copy the patronymic from a biography.
            const comparable = text => clean(text).replace(/\u0301/gu, '').replace(/ё/g, 'е').replace(/Ё/g, 'Е')
                .replace(/[‐‑]/gu, '-').replace(/[«»“”„\x22]/gu, '')
                .replace(/(^| )ул\. /giu, '$1улица ').replace(/(^| )пр-т /giu, '$1проспект ')
                .replace(/(^| )мкр\.? /giu, '$1микрорайон ').replace(/(^| )им\. /giu, '$1имени ');
            const wordSet = value => letters(comparable(value)).sort().join(' ');
            function repeatsQuery(name) {
                return queryWords === wordSet(name) ||
                    (namePair.test(name) && wholePhrase(queryPhrase, letters(comparable(name)).join(' ')));
            }
            // A definition or source heading can identify a term even when the
            // query is a description in another language. Incidental prose cannot.
            function headword(text, value, citation = false) {
                const heading = normalize(comparable(text));
                const key = normalize(comparable(value));
                if (!heading.startsWith(key)) return false;
                const tail = heading.slice(key.length);
                return citation ? /^(?:$|\s+(?:[—–•|(-]|\d{4}\b))/.test(tail) : /^ [—–-] \S/u.test(tail);
            }
            const middleName = /^\p{Lu}(?:\.|[\p{Ll}\p{M}]+(?:ич|вна|чна|ұлы|улы|қызы|кызы))$/u;
            function mentions(text, value, citation = false) {
                const context = comparable(text);
                const name = comparable(value);
                if (wholePhrase(context, name) || (/^\p{Ll}/u.test(name) &&
                    wholePhrase(context, name[0].toUpperCase() + name.slice(1)))) return true;
                const pair = name.match(namePair);
                if (!pair) return false;
                const [, first, last] = pair;
                // In prose a comma may separate two different people. Only accept
                // surname-first indexing at the beginning of a source title.
                const words = context.split(' ');
                if (citation && words[0] === last + ',' && words[1] === first &&
                    (!words[2] || /^[—–|-]$/u.test(words[2]) || middleName.test(words[2]))) return true;
                return words.some(word => middleName.test(word) &&
                    wholePhrase(context, first + ' ' + word + ' ' + last));
            }

            // The profile title can be in another script or use a different surname.
            // Only compare the exact account already given in the proposed answer.
            function profileTitle(row, handle) {
                const title = clean(row);
                const owner = title.split(/\s+[|·•—–-]\s+/u, 1)[0];
                return sameHandle(handle, owner.match(handleSuffix)?.[1]) || sameHandle(handle, sourceBadge(title));
            }

            const profileSites = new Map([['instagram.com','instagram'], ['x.com','x'], ['twitter.com','x'],
                ['youtube.com','youtube'], ['tiktok.com','tiktok'], ['t.me','telegram'], ['vk.com','vk']]);
            function* profileLinks(handle) {
                // A second column is not always marked as an aside. Check visible
                // profile links, never arbitrary occurrences in the page or search box.
                for (const link of document.querySelectorAll('a[href]')) {
                    let url;
                    try { url = new URL(link.href); } catch { continue; }
                    if (url.protocol !== 'https:') continue;
                    const host = url.hostname.replace(/^(?:www|m|mobile)\./, '');
                    const path = url.pathname.replace(/\/$/, '');
                    const wrapped = host === 'google.com' && ['/goto', '/url'].includes(path);
                    const site = profileSites.get(host);
                    const prefix = site === 'youtube' || site === 'tiktok' ? '/@' : '/';
                    if (!(wrapped || (site && sameHandle(path, prefix + handle))) || !visible(link) ||
                        link.closest('nav,header,footer,form,#tads,#tadsb,[aria-busy=true]')) continue;
                    if (!wrapped || link.innerText.split(/\r?\n/u).some(row => profileTitle(row, handle)))
                        yield {link, site};
                }
            }

            // Source cards can confirm the first line but never supply a candidate.
            function* sourceLines(answer, region) {
                if (!answer) return;
                const blocks = Array.from(answer.parentElement.children);
                if (region !== answer.parentElement)
                    blocks.push(...region.querySelectorAll('aside,[role=complementary]'));
                for (const el of blocks) {
                    if (el !== answer && /^(DIV|ASIDE|ARTICLE|SECTION)$/.test(el.tagName) && visible(el) &&
                        !el.matches(headings + ',[role=button],[data-text-ad],[data-ad-slot]') &&
                        !el.closest('[aria-busy=true]') && el.querySelector('a[href]'))
                        yield* el.innerText.split(/\r?\n/u);
                }
            }

            function cited(answer, region, value, handle, kind) {
                for (const row of sourceLines(answer, region)) {
                    if (kind === 'name' ? mentions(row, value, true) || (handle && profileTitle(row, handle))
                        : headword(row, value, true)) return true;
                }
                if (answer && handle) {
                    for (const {link} of profileLinks(handle)) {
                        // The proposal itself may have been automatically linked.
                        if (!answer.contains(link) || !link.innerText.includes('@')) return true;
                    }
                }
                return false;
            }

            const aliases = new Map([['инстаграм','instagram'], ['телеграм','telegram'], ['вк','vk'], ['ютуб','youtube'],
                ['тикток','tiktok'], ['twitter','x'], ['твиттер','x']]);
            function accountLabel(row) {
                row = clean(row);
                const label = row.match(/(?:^|\)»?\s*)(\p{L}+)(?:\s*[·•:—–-]\s*@?|\s+@)([\w.]{1,30}?)(?:\s*\+\s*\d+)?\.?$/u);
                const title = !label && row.match(/ \(@([\w.]{1,30})\) [·•|—–-] (\p{L}+)(?: |$)/u);
                if (!label && !title) return null;
                const name = (label ? label[1] : title[2]).toLowerCase();
                const site = aliases.get(name) || name;
                return /^(?:instagram|youtube|tiktok|telegram|x|vk)$/.test(site)
                    ? {site, handle: label ? label[2] : title[1]} : null;
            }

            // Inline lists of networks must be interpreted the same as separate
            // lines. Never split a sentence that merely mentions another account.
            function accountRows(row) {
                const parts = row.split(/\s*[,;•·|/]\s*(?=\p{L}+\s*:\s*@)/u);
                return parts.length > 1 && parts.every(accountLabel) ? parts : [row];
            }

            // Never copy an address from a page. Send just a platform identifier
            // bound to the exact account in the accepted text.
            function accountSite(result, handle) {
                const sites = new Set();
                function inspect(row) {
                    for (const part of accountRows(row)) {
                        const label = accountLabel(part);
                        if (sameHandle(label?.handle, handle)) sites.add(label.site);
                    }
                }
                for (const row of result.text.split(/\r?\n/u)) inspect(row);
                for (const row of sourceLines(result.answer, result.region)) inspect(row);
                for (const {site} of profileLinks(handle)) if (site) sites.add(site);
                return sites.size > 1 ? 'conflict' : [...sites][0];
            }

            // Compare subjects, not people or places mentioned later in a description.
            function competingSubject(line, name) {
                const [subject, description] = line.split(/\s+[—–-]\s+/u, 2);
                const title = unquote(subject);
                // A definition often begins with the original spelling in another script.
                if (description && /\p{Script=Cyrillic}/u.test(title) !== /\p{Script=Cyrillic}/u.test(name)) return false;
                if (title !== subject && !/[«»“”„\x22]/u.test(title))
                    return !mentions(title, name) && !mentions(name, title);
                if (!description || !namePair.test(name)) return false;
                const person = subject.replace(handleSuffix, '');
                const parts = person.split(' ');
                const full = parts.length === 3 && middleName.test(parts[1]) && namePair.test(parts[0] + ' ' + parts[2]);
                return (full || namePair.test(person)) && !mentions(person, name) && !mentions(description, name);
            }

            // Check the opening explanation too. The requested quotes alone are
            // insufficient when the model itself gives alternatives or disclaims an ID.
            function disputed(lead, name) {
                // A second candidate can start a sentence within the same paragraph.
                return lead.split(/(?<=[.!?…])\s+(?=[«“\p{Lu}])/u).some(sentence => disputesSubject(sentence, name));
            }
            function disputesSubject(lead, name) {
                if (competingSubject(lead, name)) return true;
                // A headword can itself be a conjunction, as in a river's name.
                if (lead.startsWith(name) && /^\s+[—–-]\s/u.test(lead.slice(name.length)))
                    lead = lead.slice(name.length).trim();
                const lower = normalize(lead);
                return /^(?:или|либо|or)\s/iu.test(lead) ||
                    /\s(?:или|либо|or)\s[«“\p{Lu}]/u.test(lead) ||
                    /(?:может (?:означать|быть|относиться)|возможно,? (?:это|речь)|речь (?:может идти|идёт))[^.!?]{0,120} (?:или|либо) /iu.test(lead) ||
                    /может быть (?:как |[«“\p{Lu}])/u.test(lead) ||
                    wholePhrase(lower, 'не ' + normalize(name)) ||
                    /неоднознач|личность неизвестна|(?:may|could) refer to (?:multiple|several)|multiple (?:possible )?matches|not sure which/u.test(lower) ||
                    /(?:нескольк(?:о|их|им)|два|двух|оба|од(?:ин|на|но) из|не единственный)\s+(?:(?:возможн|разн|подходящ)[ыи][хм]\s+)?(?:вариант|ответ|кандидат|люд|человек|значени|написани|местам)/u.test(lower) ||
                    /^(?:варианты:|(?:есть )?втор(?:ой вариант|ая версия))|возможны (?:также )?другие варианты|не уверен|только предположение|однозначного ответа нет/u.test(lower) ||
                    /зависит от контекста|слишком общ/u.test(lower) ||
                    unresolved(lower);
            }

            // Questions about details can follow a definite answer. Require a
            // completed definition plus separate evidence for the same subject.
            // An identity question or a correction of the query still needs review.
            function needsReview(rows, name, corroborated) {
                const text = normalize(rows.join(' '));
                const ask = text.search(/(?:^|[ .!?])(?:уточните(?:[ ,]|$)|(?:какой|какая|что) именно )/u);
                if (ask < 0) return false;
                const definition = text.slice(0, ask);
                const question = text.slice(ask);
                if (!headword(definition, name) || letters(query).some(word =>
                    word.length >= 3 && wholePhrase(definition, 'не ' + word))) return true;
                const conditional = /если (?:вы )?(?:(?:имели|имеете|имелось) в виду|речь (?:идет )?о) друг/u.test(text);
                if (!conditional && /(?:кого |контекст|в виду|чтобы определить|что именно )/u.test(question)) return true;
                if (repeatsQuery(name) || corroborated()) return false;
                // Only validate an already defined personal name. A similar word
                // in the prompt cannot supply a spelling by itself.
                return !namePair.test(name) || !letters(name).some(word =>
                    word.length >= 6 && (wholePhrase(queryPhrase, word) || matchesSpelling(word)));
            }

            // Only an explicit name/account pair in the answer belongs to the person.
            // A byline, a source card or a nearby mention of somebody else never does.
            function withAccount(name, handle, rows) {
                const person = comparable(name);
                for (const row of rows) {
                    const line = comparable(row);
                    for (const pair of line.matchAll(/ \(@[\w.]{1,30}\)/gu)) {
                        const before = line.slice(0, pair.index);
                        if (!before.endsWith(person) || wordPart.test(before.charAt(before.length - person.length - 1))) continue;
                        const nick = pair[0].match(handleSuffix)?.[1];
                        if (!nick) continue;
                        if (handle && handle.toLowerCase() !== nick.toLowerCase()) return name;
                        handle ||= nick;
                    }
                }
                return handle ? name + ' (@' + handle + ')' : name;
            }

            function firstLine({ text, ready, answer, region }) {
                const [line, ...rest] = text.split(/\r?\n/u).map(row =>
                    clean(row).replace(/\[(@[\w.]{1,30})\]/gu, '($1)')).filter(Boolean);
                if (!line) return null;
                const isolated = !ready && !rest.length;
                if (isolated && line === unquote(line)) return null;
                const split = line.match(/^(.+?(?: \(@[\w.]{1,30}\)»?|»))\s*([^»\s].*)$/u);
                const inline = split && sourceBadge(split[2]);
                // A compact citation can show just a domain or “+2”. Strip it
                // only when the actual trailing control supplies that text.
                const control = split && !inline && answer && !split[2].includes('@') &&
                    Array.from(answer.querySelectorAll('button,[role=button],a[href]'))
                    .some(el => visible(el) && clean(el.innerText) === split[2]);
                let first = inline || control ? split[1] : line;
                // Some layouts collapse the line break between a quoted answer
                // and its repeated definition. Require the same complete headword.
                const joined = first.match(/^(«[^«»]+»|“[^“”]+”|„[^„“]+“|\x22[^\x22]+\x22)\.?\s+(.+)$/u);
                if (joined && headword(joined[2], unquote(joined[1]).replace(handleSuffix, ''))) {
                    first = joined[1];
                    rest.unshift(joined[2]);
                }
                // A visible toolbar may precede the end of a streamed name or account.
                const pendingProof = ready ? { value: '', wait: 3000 } : null;
                if (/^«[^»]*$|[(\[]@[\w.]*$/u.test(first) ||
                    rest.slice(0, 2).some(row => /[(\[]@[\w.]*$/u.test(row))) return pendingProof;
                // Google may keep the definition on the same line or put an
                // account outside the closing quote. Never take a later sentence.
                const route = routeTitle(first);
                const closing = closingQuote[first[0]];
                const start = route.length || (closing ? first.indexOf(closing, 1) + 1 : 0);
                const dash = first.slice(start).search(/ [—–-] /u);
                if (dash >= 0 && start + dash >= 2) {
                    rest.unshift(first.slice(start + dash + 3));
                    first = first.slice(0, start + dash);
                }
                const spellingLabel = /^(?:правильное написание|правильно):\s*/iu;
                const labeled = spellingLabel.test(first);
                first = first.replace(spellingLabel, '').replace(/([»”\x22])\.$/u, '$1');
                const suffix = first.match(/ (?:\(@[\w.]+\)|@[\w.]+)$/u)?.[0] || '';
                const head = first.slice(0, first.length - suffix.length);
                const inner = unquote(head);
                const quoted = head !== inner;
                let value = inner + suffix;
                if (/^\(@[\w.]+\)$/u.test(rest[0])) value += ' ' + rest.shift();
                value = value.replace(/ @([\w.]+)$/u, ' (@$1)');
                const handle = value.match(handleSuffix)?.[1];
                const name = value.replace(handleSuffix, '');
                const badge = inline || sourceBadge(rest[0]);
                if (badge && !inline) rest.shift();
                const kind = candidateKind(name);
                if (kind && (kind === 'name' || !handle)) {
                    const opening = rest.slice(0, 4).flatMap(accountRows);
                    const linked = sameHandle(handle, badge) || (handle && opening.some(row => sameHandle(handle, accountLabel(row)?.handle)));
                    const context = opening.filter(row => !accountLabel(row)).slice(0, 2);
                    const next = context[0] || '';
                    const incomplete = next && context.at(-1) === rest.at(-1) && !/[.!?…]$/u.test(context.at(-1));
                    const conflicting = (context.length === 2 && context.every(row => /^\d+[.)] /u.test(row))) ||
                        context.some(row => disputed(row.slice(0, 600), name));
                    const evidence = () => linked || cited(answer, region, name, handle, kind);
                    if (conflicting) return { value: '', wait: ready && !incomplete ? 65 : 2000, conflict: true };
                    if (needsReview(context, name, evidence))
                        return { value: '', wait: ready && !incomplete ? 65 : 2000 };
                    const repeated = kind === 'name' || kind === 'numbered'
                        ? rest.some(row => comparable(row) !== comparable(name) && mentions(row, name))
                        : headword(next, name);
                    const confirmed = repeated ||
                        (kind === 'title' && letters(query).join(' ') === letters(name).join(' ')) ||
                        evidence();
                    // A missing toolbar must not strand a complete, corroborated answer.
                    // A lone quoted line still needs a matching query or an independent source.
                    if (isolated && !confirmed && queryWords !== wordSet(name)) return null;
                    const spelling = !confirmed && kind === 'term' && (quoted || labeled || dash >= 0) && matchesSpelling(name);
                    const named = kind === 'name' && (quoted ||
                        (/[«“„\x22]/u.test(name) && normalize(comparable(name)) === normalize(comparable(query))));
                    if (confirmed || named || spelling) {
                        const result = kind === 'name' ? withAccount(name, handle, rest) : name;
                        // A source can arrive before the account or the explanation.
                        // Re-evaluate immediately when the response becomes complete.
                        const bareName = !next && !handle && namePair.test(name);
                        if (isolated && !bareName && !handle) return { value: result, wait: 600 };
                        if (incomplete || (!ready && (!next || !handle)) || (bareName && (!quoted || repeatsQuery(name))))
                            return { value: result, wait: 2000 };
                        if (bareName || !ready) return { value: result, wait: 1200 };
                        return { value: result, wait: !confirmed && !handle ? 300 : 65 };
                    }
                    return pendingProof;
                }
                return ready ? { value: '', wait: 900 } : null;
            }

            function organicResults() {
                const results = [];
                for (const heading of document.querySelectorAll('a[href] h3,a[href] [role=heading]')) {
                    if (!visible(heading) || !heading.closest('#search,#rso,main,[role=main]') ||
                        heading.closest('#tads,#tadsb,[data-text-ad],[data-ad-slot]')) continue;
                    let url;
                    try { url = new URL(heading.closest('a[href]').href); } catch { continue; }
                    if (url.protocol !== 'https:') continue;
                    let host = url.hostname.replace(/^(?:www|m|mobile)\./, '');
                    if (/(^|\.)google\./.test(host)) {
                        // Google sometimes wraps every result. The title is still
                        // visible, but we cannot attest to the destination domain.
                        if (host !== 'google.com' || !['/goto', '/url'].includes(url.pathname)) continue;
                        host = '';
                    }
                    results.push({ title: clean(heading.innerText), host, path: url.pathname });
                }
                return results;
            }

            // Ordinary results are only evidence, never a source of arbitrary bold text.
            function confirmedLead(answer, results) {
                // A highlight can introduce a line break on either side of the dash.
                const lead = clean(answer.text.slice(0, 280));
                const intro = lead.match(/^([^()—–:!?]{2,80}?)(\s+\([^()]+\))?\s+[—–](?:\s|$)/u);
                if (!intro) return '';
                const route = routeTitle(lead);
                const name = route || unquote(intro[1]);
                const kind = candidateKind(name);
                const explanation = lead.slice(route ? route.length : intro[0].length);
                if (!kind || (kind === 'term' && !matchesSpelling(name)) || disputed(explanation, name) ||
                    needsReview([explanation], name, () => false)) return '';
                const matches = results.filter(({ title }) => headword(title, name, true));
                if (!matches.some(result => result.host) && new Set(matches.map(result => result.title)).size < 2) return '';
                const nick = intro[2]?.match(handleSuffix)?.[1];
                return nick && kind === 'name' ? name + ' (@' + nick + ')' : name;
            }

            // Only for an explicit single-word spelling question on the ordinary
            // results page. Two dictionary titles must agree across domains.
            function dictionarySpelling(results) {
                const question = query.match(/^как (?:правильно )?(?:пишется|писать) (?:слово )?([\p{Ll}‐‑-]{4,})\??$/u) ||
                    query.match(/^([\p{Ll}‐‑-]{4,}) как (?:правильно )?(?:пишется|писать)\??$/u);
                if (!question) return '';
                let word = '';
                const sites = new Set();
                for (const { title, host } of results) {
                    if (!host) continue;
                    const entry = title.match(/^([\p{Ll}‐‑-]+) [—–|-] [^|]{0,40}словарь/iu) ||
                        title.match(/^«([^»]+)» в словарях/iu);
                    if (!entry || candidateKind(entry[1]) !== 'term' || !matchesSpelling(entry[1], question[1])) continue;
                    if (word && word !== entry[1]) return '';
                    word = entry[1];
                    sites.add(host.split('.').slice(-2).join('.'));
                }
                return sites.size >= 2 ? word : '';
            }

            // Without an overview, require the exact full name, a profile URL matching
            // its handle, a second site naming the person and no competing profiles.
            function confirmedProfile(results) {
                const query = normalize(params.get('q') || '');
                if (!/^\p{L}[\p{L}’'ʼ-]+(?: \p{L}[\p{L}’'ʼ-]+){1,2}$/u.test(query)) return '';
                const profiles = new Set();
                let corroborated = false;
                for (const { title, host, path } of results) {
                    if (!host) continue;
                    const name = title.split(/\s+(?:\(|[|—–•-])/u)[0];
                    if (normalize(name) !== query || !name.split(' ').every(word => /^\p{Lu}/u.test(word))) continue;
                    if (!/(?:^|\.)instagram\.com$/u.test(host)) {
                        corroborated = true;
                        continue;
                    }
                    if (host !== 'instagram.com') continue;
                    const handle = title.split(/\s+[|—–•-]/u)[0].match(handleSuffix)?.[1];
                    if (handle && path.toLowerCase().replace(/\/$/, '') === '/' + handle.toLowerCase())
                        profiles.add(name + ' (@' + handle + ')');
                }
                return corroborated && profiles.size === 1 ? [...profiles][0] : '';
            }

            // A manual suggestion is a native selection, never a clipboard write.
            // Keep the user's own selection and any work in the next search field.
            function suggestSelection({fragments, text}) {
                if (!document.hasFocus() || editing) return false;
                const selection = document.getSelection();
                const active = document.activeElement;
                if (!selection?.isCollapsed || active?.isContentEditable || active?.value ||
                    active?.closest?.('dialog,[role=dialog]')) return false;
                const [first, ...rest] = text.split(/\r?\n/u).map(clean).filter(Boolean);
                if (/^«[^»]*$|[(\[]@[\w.]*$/u.test(first)) return false;
                const heading = routeTitle(first) || first.split(/\s+[—–-]\s+/u, 1)[0];
                const visibleText = clean(text);
                const context = normalize(comparable(text));
                const choices = [];
                let disputedLead = false;
                function consider(root, fragment, primary = false) {
                    const label = fragment.replace(/[,;:]$|([»”\x22])\.$/u, '$1');
                    const inner = unquote(label);
                    const value = inner.replace(/ \([^@()]+\)$/u, '');
                    const name = value.replace(handleSuffix, '');
                    // Styled characters can be only the middle of a word or a compound name.
                    if (!candidateKind(name) || !wholePhrase(visibleText, value)) return;
                    const key = normalize(comparable(name));
                    if (context.includes(key + ':') || wholePhrase(context, 'не ' + key)) return;
                    const words = letters(name);
                    const matches = words.some(word => word.length >= 3 && wholePhrase(queryPhrase, word));
                    const named = namePair.test(name) || label !== inner || /[«“„\x22]/u.test(name);
                    if (!named && name.includes(' ') && !(matches && words.length <= 5)) return;
                    const defined = primary && rest.slice(0, 4).some(row => headword(row, name));
                    if (primary && !defined && rest.slice(0, 2).some(row => disputed(row, name))) {
                        disputedLead = true;
                        return;
                    }
                    if (disputedLead && !matches) return;
                    if (primary && !defined && !matches && !namePair.test(name) &&
                        rest.some(row => wholePhrase(normalize(row), key))) return;
                    if (choices.some(item => wholePhrase(item.value, value))) return;
                    // A repeated definition outweighs typography in a follow-up question.
                    let rank = defined ? 4 : repeatsQuery(name) ? 3 : matches ? 2 : named ? 1 : 0;
                    // A complete name includes a styled surname or a quoted development title.
                    for (let i = choices.length - 1; named && i >= 0; i--) {
                        if (wholePhrase(value, choices[i].value)) {
                            rank = Math.max(rank, choices[i].rank);
                            choices.splice(i, 1);
                        }
                    }
                    choices.push({root, value, rank, anchor: label !== inner ? label : value});
                }
                consider(fragments[0], heading, true);
                for (const block of fragments) {
                    // Keep quotes around a title inside a name, but not those around the answer.
                    const body = answerText(block).slice(0, 2000);
                    for (const match of body.matchAll(/«[^«»\n]{2,80}»|“[^“”\n]{2,80}”|\x22[^\x22\n]{2,80}\x22/gu)) {
                        if (heading === match[0]) continue;
                        consider(block, match[0]);
                    }
                    for (const el of block.querySelectorAll('strong,b,mark,em,u,[role=emphasis],span')) {
                        if (!readable(el) || el.closest('button,a,nav,form')) continue;
                        const style = el.tagName === 'SPAN' && getComputedStyle(el);
                        const underlined = el.tagName === 'U' || (style && (style.textDecorationLine.includes('underline') ||
                            style.borderBottomStyle === 'dotted'));
                        if (!underlined && (el.closest('[role=button]') || (style && Number(style.fontWeight) < 600))) continue;
                        consider(el, clean(el.innerText));
                    }
                }
                choices.sort((a, b) => b.rank - a.rank);
                if (!choices.length || choices[0].rank === choices[1]?.rank) return false;
                return selectFragment(choices[0], selection, active);
            }

            // A single name may cross links and inline formatting. Map the exact
            // visible spelling back to its text nodes, excluding the outer quotes.
            function selectFragment({root, value, anchor}, selection, active) {
                const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
                const positions = [];
                let text = '', node;
                while (text.length < 2000 && (node = walker.nextNode())) {
                    if (!node.data || !readable(node.parentElement)) continue;
                    const data = node.data.replace(/\s/gu, ' ');
                    for (let i = 0; i < data.length && text.length < 2000; i++) {
                        if (data[i] === ' ' && text.endsWith(' ')) continue;
                        positions.push({node, offset: i});
                        text += data[i];
                    }
                    const start = text.indexOf(anchor);
                    if (start < 0) continue;
                    const index = start + anchor.indexOf(value);
                    const from = positions[index], to = positions[index + value.length - 1];
                    if (active?.matches?.('textarea,input')) active.blur();
                    if (!selection.isCollapsed || !document.hasFocus() || editing || node.isConnected === false) return false;
                    selection.setBaseAndExtent(from.node, from.offset, to.node, to.offset + 1);
                    if (clean(selection.toString()) === value) return true;
                    selection.removeAllRanges();
                    return false;
                }
                return false;
            }

            let editing = false;
            document.addEventListener('input', event => { if (event.isTrusted) editing = true; }, true);
            let watching;
            function watch(id, direct, original) {
                if (watching === id) return;
                watching = id;
                query = normalize((original ?? params.get('q') ?? '').split(/\r?\n/u, 1)[0].slice(0, 300));
                queryWords = wordSet(query);
                queryPhrase = letters(comparable(query)).join(' ');
                let tick, verify, previous, lastText, stableSince, settled = false;
                const observer = new MutationObserver(schedule);
                const expiry = setTimeout(() => finish('empty|' + id + '|missing', readAnswer(direct)), direct ? 35000 : 14500);
                const overviewWait = direct ? null : setTimeout(() => {
                    settled = true;
                    schedule();
                }, 2800);
                function stop() {
                    observer.disconnect();
                    clearTimeout(tick);
                    clearTimeout(verify);
                    clearTimeout(expiry);
                    clearTimeout(overviewWait);
                }
                function finish(message, fallback) {
                    stop();
                    if (watching !== id) return;
                    if (fallback && message.startsWith('empty|')) {
                        try {
                            if (suggestSelection(fallback)) message = 'empty|' + id + '|selected';
                        } catch {
                            // The DOM can be replaced during blur. Keep the original failure notice.
                        }
                    }
                    bridge.postMessage(message);
                }
                function schedule() {
                    if (!tick) tick = setTimeout(() => {
                        tick = 0;
                        check();
                    }, 65);
                }
                function check(recheck = false) {
                    const answer = readAnswer(direct);
                    if (direct && answer?.text !== lastText) {
                        lastText = answer?.text;
                        stableSince = performance.now();
                    }
                    const declined = direct && answer && /^(?:«\?»|\?)[^\S\r\n]*(?:\r?\n|$)/u.test(answer.text);
                    let value = null;
                    let conflict = false;
                    let source = 'answer';
                    let wait = 65;
                    if (direct) {
                        if (params.get('udm') !== '50') return finish('empty|' + id + '|missing');
                        if (declined) {
                            value = '';
                            if (!answer.ready) wait = 900;
                        } else if (answer) {
                            const decision = firstLine(answer);
                            if (decision) ({value, wait, conflict = false} = decision);
                        }
                    } else if (answer) {
                        value = confirmedLead(answer, organicResults()) || (answer.ready || settled ? '' : null);
                    } else if (settled) {
                        // A pending or unrecognised overview is not evidence for a profile.
                        const pending = Array.from(document.querySelectorAll(markers)).some(el =>
                            answerLabel.test(markerLabel(el)) || overviewLabel.test(markerLabel(el)));
                        if (!pending) {
                            const results = organicResults();
                            value = dictionarySpelling(results);
                            if (!value) {
                                source = 'profile';
                                value = confirmedProfile(results);
                            }
                        }
                    }

                    if (value === null) {
                        clearTimeout(verify);
                        previous = undefined;
                        return;
                    }
                    const handle = value && answer && value.match(handleSuffix)?.[1];
                    const site = handle && accountSite(answer, handle);
                    if (site) source += ':' + site;
                    const reason = declined ? 'ambiguous' : answer ? 'unclear' : 'missing';
                    const message = value ? source + '|' + id + '|' + value : 'empty|' + id + '|' + reason;
                    // Restart verification when a provisional decision gains evidence,
                    // even if the output string itself has not changed.
                    const trackText = direct && !declined && (!value || wait > 65);
                    const key = message + '\n' + wait + (trackText ? '\n' + answer.text : '');
                    if (key !== previous) {
                        previous = key;
                        clearTimeout(verify);
                        // Late evidence should not start another full delay for the
                        // same text. Always verify once more before a clipboard write.
                        const elapsed = direct && value ? performance.now() - stableSince : 0;
                        verify = setTimeout(() => check(true), Math.max(65, wait - elapsed));
                    } else if (recheck) {
                        finish(message, value || conflict ? null : answer);
                    }
                }
                observer.observe(document.body, {childList: true, subtree: true, characterData: true,
                    attributes: true, attributeFilter: ['disabled', 'aria-disabled', 'aria-busy', 'aria-label', 'aria-hidden', 'aria-live', 'role', 'title', 'hidden', 'style', 'class', 'href']});
                window.addEventListener('pagehide', stop, {once: true});
                check();
            }

            bridge.addEventListener('message', ({data}) => {
                if (data === 'focus') focusSearch(true);
                const start = typeof data === 'string' && data.match(/^watch\|(\d+)\|(ai|web)(?:\|([\s\S]*))?$/);
                if (location.pathname === '/search' && start) watch(start[1], start[2] === 'ai', start[3]);
            });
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
        this.CancelRequest()
        this.layoutKey := ""
        this.returnHwnd := 0
        this.lastQuery := ""
        this.lastHintQuery := ""
        this.copiedHintReplacement := ""
        this.openedFromHint := false
    }

    static ApplyWindowStyles() {
        hwnd := this.WindowHwnd()
        if hwnd {
            Dashboard.ApplyShellWindowStyles(hwnd)
            ; Avoid the Windows restore/maximize animation when revealing the preloaded page.
            try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 3, "Int*", 1, "UInt", 4)
        }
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
