#Include hotkeys_handlers.ahk

class HotkeySettings {
    static section := "Hotkeys"
    static initialized := false
    static bindings := Map()
    static registered := Map()
    static definitionCache := ""
    static contextPredicates := Map()
    static modifierMismatchTicks := Map()
    static modifierMismatchConfirmMs := 25
    static modifierRecoveryDelayMs := 35
    static modifierRecoveryTimer := ""
    static rightShiftTapStarted := false

    static Init() {
        if this.initialized
            return

        DirCreate(AppPaths.UserDataDir())
        this.LoadBindings()
        Hotkey("~*$RShift", ObjBindMethod(this, "TrackRightShiftDown"), "On")
        WindowsScreenshotCloser.Init()
        this.RegisterAll()
        this.initialized := true
    }

    static Refresh() {
        if !this.initialized {
            this.Init()
            return
        }

        this.RegisterAll()
    }

    static Definitions() {
        if IsObject(this.definitionCache)
            return this.definitionCache

        defs := []
        add := defs.Push.Bind(defs)

        add({ id: "workflowSearch", group: "Системные", title: "Быстрый поиск TypeMate", description: "Ищет команды, имена, сокращения и сочетания клавиш.", context: "global", contextName: "В любом окне", defaultBinding: "^!Space", handler: ObjBindMethod(WorkflowSearch, "Show") })
        add({ id: "toggleDashboard", group: "Системные", title: "Открыть или скрыть рабочую панель", description: "Показывает окно TypeMate с записями, горячими клавишами и настройками.", context: "global", contextName: "В любом окне", defaultBinding: "^!D", handler: ObjBindMethod(this, "ToggleDashboard") })
        add({ id: "reloadScript", group: "Системные", title: "Перезапустить TypeMate", description: "Перезапускает программу и применяет новые изменения.", context: "global", contextName: "В любом окне", defaultBinding: "^!R", passThrough: true, handler: ObjBindMethod(this, "ReloadScript") })
        add({ id: "toggleGoogle", group: "Системные", title: "Показать или скрыть Google", description: "Показывает или скрывает встроенное окно Google.", context: "global", contextName: "В любом окне", defaultBinding: "^RShift", handler: ObjBindMethod(this, "ToggleGoogle") })
        add({ id: "searchGoogleHint", group: "Системные", title: "Google: поиск по подсказке", description: "Если видна inline-подсказка, открывает Google и сразу ищет её слово. Повторное нажатие скрывает окно.", context: "typingOrGoogleVisible", contextName: "При наборе текста или в окне Google", defaultBinding: "^!RShift", handler: ObjBindMethod(this, "SearchGoogleHint") })
        add({ id: "toggleActiveWindowAlwaysOnTop", group: "Системные", title: "Окно поверх остальных", description: "Закрепляет активное окно поверх остальных или снимает закрепление.", context: "global", contextName: "В любом окне", defaultBinding: "^Esc", handler: ObjBindMethod(this, "ToggleActiveWindowAlwaysOnTop") })
        add({ id: "googleBack", group: "Системные", title: "Google: назад", description: "Переходит на предыдущую страницу во встроенном окне Google.", context: "global", contextName: "В любом окне", defaultBinding: "^!Left", passThrough: true, handler: ObjBindMethod(this, "GoogleBack") })
        add({ id: "googleForward", group: "Системные", title: "Google: вперед", description: "Переходит на следующую страницу во встроенном окне Google.", context: "global", contextName: "В любом окне", defaultBinding: "^!Right", passThrough: true, handler: ObjBindMethod(this, "GoogleForward") })
        add({ id: "vlcVolumeDown", group: "Системные", title: "Сделать звук тише", description: "Уменьшает общую громкость Windows.", context: "global", contextName: "В любом окне", defaultBinding: "^!+WheelDown", handler: ObjBindMethod(this, "SystemVolumeDown") })
        add({ id: "vlcVolumeUp", group: "Системные", title: "Сделать звук громче", description: "Увеличивает общую громкость Windows.", context: "global", contextName: "В любом окне", defaultBinding: "^!+WheelUp", handler: ObjBindMethod(this, "SystemVolumeUp") })
        add({ id: "vlcMute", group: "Системные", title: "Выключить или включить звук", description: "Включает или снимает беззвучный режим Windows.", context: "global", contextName: "В любом окне", defaultBinding: "^!+MButton", handler: ObjBindMethod(this, "SystemMute") })
        add({ id: "closeWindowsScreenshot", group: "Системные", title: "Закрыть скриншот Windows", description: "Закрывает системное окно выбора скриншота по Esc, даже когда стандартная отмена Windows не срабатывает.", context: "windowsScreenshot", contextName: "Окно скриншота Windows", defaultBinding: "Esc", handler: ObjBindMethod(this, "CloseWindowsScreenshot") })

        add({ id: "accentMark", group: "Текст", title: "Поставить ударение", description: "Ставит ударение над буквой перед курсором.", context: "typing", contextName: "При наборе текста", defaultBinding: "!E", handler: ObjBindMethod(this, "InsertAccent") })
        add({ id: "moveToLineEnd", group: "Текст", title: "Перейти в конец строки", description: "Переносит курсор в конец строки, как клавиша End.", context: "typing", contextName: "При наборе текста", defaultBinding: "!vkBF", handler: ObjBindMethod(this, "MoveToLineEnd") })
        add({ id: "moveToLineStart", group: "Текст", title: "Перейти в начало строки", description: "Переносит курсор в начало строки, как клавиша Home.", context: "typing", contextName: "При наборе текста", defaultBinding: "!vkBE", handler: ObjBindMethod(this, "MoveToLineStart") })
        add({ id: "quickFix", group: "Текст", title: "Исправить опечатку или выбрать вариант", description: "Ищет опечатку под курсором или слева только в текущем абзаце. Однозначное исправление применяет сразу. Стрелки меняют выбор.", context: "typing", contextName: "При наборе текста", defaultBinding: "RShift", passThrough: true, handler: ObjBindMethod(this, "QuickFixAction") })
        add({ id: "findReplaceTranscript", group: "Текст", title: "Найти и заменить в расшифровке", description: "Ищет и заменяет текст в текущих автосубтитрах. Поля помнят последнее значение.", context: "typingOrFindReplaceDialog", contextName: "VS Code/Cursor или окно замены", defaultBinding: "^!F", handler: ObjBindMethod(this, "FindReplaceTranscript") })
        add({ id: "acceptSkippedWordInlineCompletion", group: "Текст", title: "Пропустить подсказанное слово", description: "Вставляет слово, которое следует за видимой подсказкой.", context: "typing", contextName: "При наборе текста", defaultBinding: "^+Space", handler: ObjBindMethod(this, "AcceptSkippedWordInlineCompletionAction") })
        add({ id: "openHotstringCreateDialog", group: "Текст", title: "Добавить сокращение", description: "Открывает в VS Code форму с ярлыком и текстом замены. Повторное нажатие закрывает форму.", context: "typingOrHotstringCreateDialog", contextName: "VS Code/Cursor или окно добавления", defaultBinding: "^!S", handler: ObjBindMethod(this, "OpenHotstringCreateDialog") })
        add({ id: "zoomOut", group: "Текст", title: "Уменьшить масштаб редактора", description: "Делает текст и кнопки редактора мельче.", context: "typing", contextName: "При наборе текста", defaultBinding: "^!WheelDown", handler: ObjBindMethod(this, "ZoomOut") })
        add({ id: "zoomIn", group: "Текст", title: "Увеличить масштаб редактора", description: "Делает текст и кнопки редактора крупнее.", context: "typing", contextName: "При наборе текста", defaultBinding: "^!WheelUp", handler: ObjBindMethod(this, "ZoomIn") })

        add({ id: "toggleRibbonVlcWindow", group: "Видео", title: "Word/VLC: лента или видео", description: "В Word переключает верхнюю ленту. В остальных окнах двойное нажатие ставит VLC в рабочее место или сворачивает его.", context: "wordOrVlc", contextName: "Word или при открытом VLC", defaultBinding: "Esc", passThrough: true, handler: ObjBindMethod(this, "ToggleRibbonAndVlc") })
        add({ id: "insertTimecode", group: "Видео", title: "Вставить время из VLC", description: "В начале строки вставляет таймкод, в реплике — метку НРЗБ. Два таймкода подряд образуют интервал.", context: "typingWithVlc", contextName: "Редактор + VLC", defaultBinding: "^Space", handler: ObjBindMethod(this, "InsertTimecodeAction") })
        add({ id: "vlcJumpBack", group: "Видео", title: "Короткая перемотка назад", description: "Перематывает VLC на его самый короткий шаг назад, сохраняя фокус в редакторе.", context: "typingWithVlc", contextName: "Редактор + VLC", defaultBinding: "!Left", handler: ObjBindMethod(this, "VlcJumpVeryShortAction", false) })
        add({ id: "vlcJumpForward", group: "Видео", title: "Короткая перемотка вперёд", description: "Перематывает VLC на его самый короткий шаг вперёд, сохраняя фокус в редакторе.", context: "typingWithVlc", contextName: "Редактор + VLC", defaultBinding: "!Right", handler: ObjBindMethod(this, "VlcJumpVeryShortAction", true) })
        add({ id: "vlcPlayPause", group: "Видео", title: "Пауза / перемотка вперед", description: "Короткое нажатие ставит VLC на паузу или продолжает воспроизведение. Удержание плавно перематывает вперед с ускорением.", context: "vlcControl", contextName: "В любом окне при VLC", defaultBinding: "CapsLock", handler: ObjBindMethod(this, "VlcPlayPauseAction") })
        add({ id: "vlcJumpFromEnd", group: "Видео", title: "Перейти за несколько минут до конца записи", description: "Открывает поле, где можно указать, сколько минут должно остаться до конца записи.", context: "vlcOpen", contextName: "При открытом VLC", defaultBinding: "^!J", handler: ObjBindMethod(this, "VlcJumpFromEndAction") })
        add({ id: "vlcEndAliasPlayPause", group: "Видео", title: "Перемотать VLC назад", description: "Короткое нажатие отматывает на один шаг. Удержание ускоряет перемотку и даёт услышать фрагменты речи. После перемотки запись играет дальше.", context: "vlcControl", contextName: "В любом окне при VLC", defaultBinding: "+CapsLock", handler: ObjBindMethod(this, "VlcRewindAction") })

        plainNameDefaults := ["!1", "!2", "!3", "!4", "!5", "!6", "!7", "!8", "!9", "!0", "!-", "!="]
        changeNameDefaults := ["^1", "^2", "^3", "^4", "^5", "^6", "^7", "^8", "^9", "^0", "^-", "^="]
        Loop 12 {
            index := A_Index
            add({ id: "insertNamePlain" index, group: "Участники", title: "Вставить имя участника " index, description: "Вставляет имя участника " index " без двоеточия в текущую позицию.", context: "typing", contextName: "При наборе текста", defaultBinding: plainNameDefaults[index], handler: ObjBindMethod(this, "InsertNamePlainAction", index) })
        }
        Loop 12 {
            index := A_Index
            add({ id: "changeName" index, group: "Участники", title: "Изменить участника " index, description: "Открывает окно для имени участника " index " и вставляет метку только в начале строки VS Code.", context: "typing", contextName: "При наборе текста", defaultBinding: changeNameDefaults[index], handler: ObjBindMethod(this, "ChangeNameAction", index) })
        }

        add({ id: "transcribeSelection", group: "Системные", title: "Расшифровать выделенный файл через ИИ", description: "Запускает расшифровку одного выделенного аудио или видео в фоне.", context: "explorerSelection", contextName: "Проводник и рабочий стол", defaultBinding: "^!T", handler: ObjBindMethod(ExplorerTranscription, "Start") })
        this.definitionCache := defs
        return defs
    }

    static LoadBindings() {
        for def in this.Definitions() {
            storedValue := IniRead(this.SettingsPath(), this.section, def.id, "")
            value := this.NormalizeBinding(storedValue)
            migratedValue := this.MigrateBinding(def.id, value)
            this.bindings[def.id] := migratedValue != "" ? migratedValue : def.defaultBinding
            if (storedValue != "" && migratedValue != value)
                IniWrite(this.bindings[def.id], this.SettingsPath(), this.section, def.id)
        }
        this.PruneStaleBindings()
    }

    static PruneStaleBindings() {
        path := this.SettingsPath()
        if !FileExist(path)
            return

        valid := Map()
        for def in this.Definitions()
            valid[def.id] := true

        for key in this.HotkeysSectionKeys(path) {
            if !valid.Has(key)
                try IniDelete(path, this.section, key)
        }
    }

    static HotkeysSectionKeys(path) {
        keys := []
        inSection := false
        for line in StrSplit(FileRead(path, "UTF-8"), "`n", "`r") {
            trimmed := Trim(line)
            if RegExMatch(trimmed, "^\[(.+)\]$", &match) {
                inSection := (StrLower(match[1]) = StrLower(this.section))
                continue
            }
            if !inSection
                continue
            if RegExMatch(trimmed, "^([^=;]+)=", &match)
                keys.Push(Trim(match[1]))
        }
        return keys
    }

    static MigrateBinding(id, binding) {
        switch id {
            case "vlcVolumeDown":
                if (StrLower(binding) = "alt & wheeldown")
                    return "^!+WheelDown"
            case "vlcVolumeUp":
                if (StrLower(binding) = "alt & wheelup")
                    return "^!+WheelUp"
            case "vlcMute":
                if (StrLower(binding) = "alt & mbutton")
                    return "^!+MButton"
            case "vlcEndAliasPlayPause":
                if (StrLower(binding) = "capslock")
                    return "+CapsLock"
            case "moveToLineEnd":
                if (StrLower(binding) = "+space" || StrLower(binding) = "!vkbe")
                    return "!vkBF"
            case "moveToLineStart":
                if (StrLower(binding) = "^+space" || StrLower(binding) = "!vkbf")
                    return "!vkBE"
            case "acceptSkippedWordInlineCompletion":
                ; Shift+Tab is too easy to hit while accepting with Tab.
                ; Space+Tab made Space an AHK prefix and could drop ordinary spaces.
                if (StrLower(binding) = "+tab" || StrLower(binding) = "space & tab")
                    return "^+Space"
        }

        if RegExMatch(id, "^insertNamePlain(\d+)$", &match) {
            oldDefaults := ["+!1", "+!2", "+!3", "+!4", "+!5", "+!6", "+!7", "+!8", "+!9", "+!0", "+!-", "+!="]
            rightAltDefaults := [">!1", ">!2", ">!3", ">!4", ">!5", ">!6", ">!7", ">!8", ">!9", ">!0", ">!-", ">!="]
            altGrDefaults := ["<^>!1", "<^>!2", "<^>!3", "<^>!4", "<^>!5", "<^>!6", "<^>!7", "<^>!8", "<^>!9", "<^>!0", "<^>!-", "<^>!="]
            leftAltDefaults := ["<!1", "<!2", "<!3", "<!4", "<!5", "<!6", "<!7", "<!8", "<!9", "<!0", "<!-", "<!="]
            newDefaults := ["!1", "!2", "!3", "!4", "!5", "!6", "!7", "!8", "!9", "!0", "!-", "!="]
            index := Integer(match[1])
            if (index >= 1 && index <= oldDefaults.Length && (binding = oldDefaults[index] || binding = rightAltDefaults[index] || binding = altGrDefaults[index] || binding = leftAltDefaults[index]))
                return newDefaults[index]
        }

        return binding
    }

    static RegisterAll() {
        this.UnregisterRegistered()
        seen := []

        for def in this.Definitions() {
            binding := this.bindings.Get(def.id, def.defaultBinding)
            if this.IsReservedWindowsBinding(binding) || this.FindRegisteredConflict(def, binding, seen)
                binding := def.defaultBinding

            registered := !this.FindRegisteredConflict(def, binding, seen)
                && this.TryRegisterDefinition(def, binding)
            if !registered && binding != def.defaultBinding {
                binding := def.defaultBinding
                registered := !this.FindRegisteredConflict(def, binding, seen)
                    && this.TryRegisterDefinition(def, binding)
            }
            if !registered {
                this.ReportHotkeyRegistrationError(def, binding)
                continue
            }

            if (this.bindings.Get(def.id, def.defaultBinding) != binding) {
                this.bindings[def.id] := binding
                IniWrite(binding, this.SettingsPath(), this.section, def.id)
            }
            this.registered[def.id] := this.RegistrationName(def, binding)
            seen.Push({ context: def.context, binding: binding })
        }

        this.VerifyCriticalHotkeysRegistered()
    }

    static FindRegisteredConflict(def, binding, seen) {
        for other in seen {
            if this.BindingsConflict(def.context, binding, other.context, other.binding)
                return true
        }
        return false
    }

    static SetBinding(id, binding) {
        if !this.initialized
            this.Init()

        def := this.DefinitionById(id)
        if !IsObject(def)
            return this.Result(false, id, "", "Неизвестная команда.")

        binding := this.NormalizeBinding(binding)
        if (binding = "")
            return this.Result(false, id, this.Binding(id), "Не удалось распознать клавиши.")

        if this.IsTypingPrefixCombo(binding)
            return this.Result(false, id, this.Binding(id), "Нельзя использовать Пробел как первую клавишу комбинации — это ломает печать.")

        if this.IsReservedWindowsBinding(binding)
            return this.Result(false, id, this.Binding(id), "Это сочетание зарезервировано для Windows.")

        if this.HasConflict(id, binding, &conflict)
            return this.Result(false, id, this.Binding(id), "Эти клавиши уже используются для «" conflict.title "».")

        oldBinding := this.Binding(id)
        if (oldBinding = binding)
            return this.Result(true, id, binding, "Сочетание уже назначено.")

        if !this.TrySwap(def, oldBinding, binding, &message)
            return this.Result(false, id, oldBinding, message)

        this.bindings[id] := binding
        this.registered[id] := this.RegistrationName(def, binding)
        IniWrite(binding, this.SettingsPath(), this.section, id)
        return this.Result(true, id, binding, "Клавиша обновлена.")
    }

    static ResetBinding(id) {
        if !this.initialized
            this.Init()

        def := this.DefinitionById(id)
        if !IsObject(def)
            return this.Result(false, id, "", "Неизвестная команда.")

        return this.SetBinding(id, def.defaultBinding)
    }

    static ResetAll() {
        if !this.initialized
            this.Init()

        for def in this.Definitions() {
            oldBinding := this.Binding(def.id)
            this.UnregisterDefinition(def, oldBinding)
        }

        this.bindings.Clear()
        this.registered.Clear()

        for def in this.Definitions() {
            this.bindings[def.id] := def.defaultBinding
            IniWrite(def.defaultBinding, this.SettingsPath(), this.section, def.id)
        }

        this.RegisterAll()
        return { ok: true, message: "Клавиши сброшены.", bindingsJson: this.BindingsJson(), status: this.StatusText() }
    }

    static TrySwap(def, oldBinding, newBinding, &message) {
        try {
            this.UnregisterDefinition(def, oldBinding)
            this.RegisterDefinition(def, newBinding)
            message := ""
            return true
        } catch as err {
            try this.UnregisterDefinition(def, newBinding)
            try this.RegisterDefinition(def, oldBinding)
            message := "Не удалось назначить эти клавиши."
            return false
        }
    }

    static RegisterDefinition(def, binding) {
        this.ApplyContext(def.context)
        try {
            guardedHandler := ObjBindMethod(this, "RunGuardedHotkey", def.handler)
            Hotkey(this.RegistrationName(def, binding), guardedHandler, "On")
        } finally {
            HotIf
        }
    }

    static RunGuardedHotkey(handler, args*) {
        ; A released right Shift may have just been used as a modifier for another command.
        if RegExMatch(A_ThisHotkey, "i)RShift Up$") && A_PriorKey != "RShift"
            return
        try return handler.Call(args*)
        finally {
            ; A handler may synthesize Ctrl/Alt/Shift or run until a VLC hold ends.
            ; Reconcile after every path, including exceptions, without touching a
            ; modifier which the user is still physically holding.
            try this.GuardModifierState()
        }
    }

    ; Custom combos like "Space & Tab" make Space a prefix key and suppress typing.
    static IsTypingPrefixCombo(binding) {
        binding := this.NormalizeBinding(binding)
        if !InStr(binding, " & ")
            return false
        prefix := Trim(StrSplit(binding, " & ")[1])
        return StrLower(prefix) = "space"
    }

    static TryRegisterDefinition(def, binding, logFailure := false) {
        try {
            this.RegisterDefinition(def, binding)
            return true
        } catch as err {
            if logFailure
                this.ReportHotkeyRegistrationError(def, binding, err)
            return false
        }
    }

    static UnregisterRegistered() {
        for id, registrationName in this.registered {
            def := this.DefinitionById(id)
            if IsObject(def)
                this.UnregisterRegistration(def, registrationName)
            else
                try Hotkey(registrationName, "Off")
        }
        this.registered.Clear()
    }

    static UnregisterRegistration(def, registrationName) {
        if (registrationName = "")
            return

        this.ApplyContext(def.context)
        try {
            Hotkey(registrationName, "Off")
        } catch {
        } finally {
            HotIf
        }
    }

    static UnregisterDefinition(def, binding) {
        if (binding = "")
            return

        this.UnregisterRegistration(def, this.RegistrationName(def, binding))
    }

    static VerifyCriticalHotkeysRegistered() {
        for id in ["toggleDashboard", "reloadScript"] {
            if !this.registered.Has(id) {
                def := this.DefinitionById(id)
                if IsObject(def)
                    this.ReportHotkeyRegistrationError(def, this.Binding(id))
            }
        }
    }

    static ReportHotkeyRegistrationError(def, binding, err := "") {
        message := FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") " [HotkeySettings.RegisterDefinition] failed"
            . " | id=" def.id
            . " | title=" def.title
            . " | binding=" binding
            . " | registration=" this.RegistrationName(def, binding)
        if IsObject(err) {
            try message .= " | error=" err.Message
            try message .= " | what=" err.What
            try message .= " | extra=" err.Extra
        }
        try AppErrorHandler.WriteLog(message)
    }

    static ApplyContext(context) {
        predicate := this.ContextPredicate(context)
        if IsObject(predicate)
            HotIf(predicate)
        else
            HotIf
    }

    static ContextPredicate(context) {
        if this.contextPredicates.Has(context)
            return this.contextPredicates[context]

        switch context {
            case "explorerSelection":
                predicate := (*) => ExplorerTranscription.ActiveWindow()
            case "typing":
                predicate := (*) => EditorContext.IsTypingTargetActive()
            case "typingOrFindReplaceDialog":
                predicate := (*) => EditorContext.IsTypingTargetActive() || FindReplaceDialog.IsDialogForeground()
            case "typingOrHotstringCreateDialog":
                predicate := (*) => EditorContext.IsTypingTargetActive() || HotstringCreateDialog.IsDialogForeground()
            case "typingOrGoogleVisible":
                predicate := (*) => EditorContext.IsTypingTargetActive() || GoogleWindow.isVisible
            case "typingNoVlc":
                predicate := (*) => EditorContext.IsTypingTargetActive() && !WinExist("ahk_exe vlc.exe")
            case "typingWithVlc":
                predicate := (*) => EditorContext.IsTypingTargetActive() && WinExist("ahk_exe vlc.exe")
            case "wordOrVlc":
                predicate := (*) => !WindowsScreenshotCloser.IsActive()
                    && (WinActive("ahk_exe WINWORD.EXE") || WinExist("ahk_exe vlc.exe"))
            case "vlcOpen":
                predicate := (*) => !WindowsScreenshotCloser.IsActive()
                    && WinExist("ahk_exe vlc.exe")
            case "windowsScreenshot":
                predicate := (*) => WindowsScreenshotCloser.IsActive()
            case "vlcControl":
                predicate := (*) => WinExist("ahk_exe vlc.exe")
            default:
                return ""
        }

        this.contextPredicates[context] := predicate
        return predicate
    }

    static RegistrationName(def, binding) {
        prefix := this.DefinitionPassThrough(def) ? "~" : ""
        if this.ShouldUseKeyboardHook(binding)
            prefix .= "$"
        name := this.NormalizeBinding(binding)
        if (def.id = "toggleDashboard" && this.ShouldUseKeyboardHook(binding))
            return prefix . name . " Up"
        if (def.id = "toggleGoogle" && name = "^RShift")
            || (def.id = "searchGoogleHint" && name = "^!RShift")
            return "~$" . name . " Up"
        if (def.id = "quickFix" && name = "RShift")
            return prefix . name . " Up"
        return prefix . name
    }

    static DefinitionPassThrough(def) {
        return def.HasOwnProp("passThrough") && def.passThrough
    }

    static ShouldUseKeyboardHook(binding) {
        binding := this.NormalizeBinding(binding)
        if InStr(binding, " & ")
            return false

        return !RegExMatch(binding, "i)(Button|Wheel)")
    }

    static Binding(id) {
        if this.bindings.Has(id)
            return this.bindings[id]

        def := this.DefinitionById(id)
        return IsObject(def) ? def.defaultBinding : ""
    }

    static HasConflict(id, binding, &conflict) {
        def := this.DefinitionById(id)
        if !IsObject(def)
            return false
        for other in this.Definitions() {
            if (other.id != id && this.BindingsConflict(def.context, binding, other.context, this.Binding(other.id))) {
                conflict := other
                return true
            }
        }
        return false
    }

    static BindingsConflict(context, binding, otherContext, otherBinding) {
        if (this.ConflictSignature(binding) != this.ConflictSignature(otherBinding))
            return false
        if (context = "windowsScreenshot" || otherContext = "windowsScreenshot") {
            other := context = "windowsScreenshot" ? otherContext : context
            if (other = "wordOrVlc" || other = "vlcOpen")
                return false
        }
        if (context = "typingNoVlc" || otherContext = "typingNoVlc") {
            other := context = "typingNoVlc" ? otherContext : context
            if (other = "typingWithVlc" || other = "vlcOpen" || other = "vlcControl")
                return false
        }
        return true
    }

    static ConflictSignature(binding) {
        name := this.NormalizeBinding(binding)
        if InStr(name, " & ") || !RegExMatch(name, "^([<>!^+#]*)(.+)$", &parts)
            return StrLower(name)
        modifiers := ""
        for symbol in ["#", "^", "!", "+"] {
            if InStr(parts[1], symbol)
                modifiers .= symbol
        }
        key := StrLower(parts[2])
        try {
            vk := GetKeyVK(key)
            if vk
                key := "vk" Format("{:02X}", vk)
        }
        return modifiers "|" key
    }

    static IsReservedWindowsBinding(binding) {
        signature := this.ConflictSignature(binding)
        for reserved in ["!Tab", "#Tab", "#Space", "^!Delete", "!Shift", "!LShift", "!RShift"] {
            if (signature = this.ConflictSignature(reserved))
                return true
        }
        return false
    }

    static DefinitionById(id) {
        for def in this.Definitions() {
            if (def.id = id)
                return def
        }
        return ""
    }

    static Records() {
        if !this.initialized
            this.Init()

        records := []
        for def in this.Definitions() {
            binding := this.Binding(def.id)
            records.Push({
                id: def.id,
                group: def.group,
                title: def.title,
                description: def.description,
                context: def.context,
                contextName: def.contextName,
                binding: binding,
                defaultBinding: def.defaultBinding,
                display: this.DisplayName(binding),
                defaultDisplay: this.DisplayName(def.defaultBinding),
                isCustom: binding != def.defaultBinding
            })
        }
        return records
    }

    static CountCustom() {
        count := 0
        for record in this.Records() {
            if record.isCustom
                count += 1
        }
        return count
    }

    static StatusText() {
        custom := this.CountCustom()
        total := this.Definitions().Length
        return custom ? custom " изменено из " total : total " по умолчанию"
    }

    static Result(ok, id, binding, message) {
        def := this.DefinitionById(id)
        defaultBinding := IsObject(def) ? def.defaultBinding : ""
        return {
            ok: ok,
            id: id,
            binding: binding,
            display: this.DisplayName(binding),
            isCustom: IsObject(def) && binding != defaultBinding,
            message: message,
            status: this.StatusText()
        }
    }

    static BindingsJson() {
        json := "{"
        for index, record in this.Records() {
            if (index > 1)
                json .= ","
            json .= '"' this.JsonEscape(record.id) '":{'
            json .= '"binding":"' this.JsonEscape(record.binding) '",'
            json .= '"display":"' this.JsonEscape(record.display) '",'
            json .= '"isCustom":' (record.isCustom ? "true" : "false")
            json .= "}"
        }
        return json . "}"
    }

    static RecordsJson() {
        json := "["
        for index, record in this.Records() {
            if (index > 1)
                json .= ","
            json .= "{"
            json .= '"id":"' this.JsonEscape(record.id) '",'
            json .= '"group":"' this.JsonEscape(record.group) '",'
            json .= '"title":"' this.JsonEscape(record.title) '",'
            json .= '"description":"' this.JsonEscape(record.description) '",'
            json .= '"context":"' this.JsonEscape(record.context) '",'
            json .= '"contextName":"' this.JsonEscape(record.contextName) '",'
            json .= '"binding":"' this.JsonEscape(record.binding) '",'
            json .= '"defaultBinding":"' this.JsonEscape(record.defaultBinding) '",'
            json .= '"display":"' this.JsonEscape(record.display) '",'
            json .= '"defaultDisplay":"' this.JsonEscape(record.defaultDisplay) '",'
            json .= '"isCustom":' (record.isCustom ? "true" : "false")
            json .= "}"
        }
        return json . "]"
    }

    static NormalizeBinding(binding) {
        binding := Trim(binding)
        while (binding != "" && InStr("~*$", SubStr(binding, 1, 1)))
            binding := SubStr(binding, 2)
        binding := RegExReplace(binding, "\s+", " ")
        binding := StrReplace(binding, " + ", "+")
        return binding
    }

    static DisplayName(binding) {
        binding := this.NormalizeBinding(binding)
        if (binding = "")
            return "Не назначено"

        if InStr(binding, " & ") {
            parts := StrSplit(binding, " & ")
            return this.KeyDisplay(parts[1]) " + " this.KeyDisplay(parts[2])
        }

        labels := []
        pos := 1
        side := ""
        while (pos <= StrLen(binding)) {
            if (SubStr(binding, pos, 4) = "<^>!") {
                labels.Push("Правый Alt")
                pos += 4
                continue
            }
            char := SubStr(binding, pos, 1)
            if (char = "<" || char = ">") {
                side := char
                pos += 1
            } else if (char = "^") {
                labels.Push(side = ">" ? "Правый Ctrl" : side = "<" ? "Левый Ctrl" : "Ctrl")
                side := ""
                pos += 1
            } else if (char = "!") {
                labels.Push(side = ">" ? "Правый Alt" : side = "<" ? "Левый Alt" : "Alt")
                side := ""
                pos += 1
            } else if (char = "+") {
                labels.Push(side = ">" ? "Правый Shift" : side = "<" ? "Левый Shift" : "Shift")
                side := ""
                pos += 1
            } else if (char = "#") {
                labels.Push(side = ">" ? "Правый Win" : side = "<" ? "Левый Win" : "Win")
                side := ""
                pos += 1
            } else {
                break
            }
        }

        key := SubStr(binding, pos)
        labels.Push(this.KeyDisplay(key))
        return this.Join(labels, " + ")
    }

    static KeyDisplay(key) {
        switch key {
            case "BackSpace":
                return "Backspace"
            case "Space":
                return "Пробел"
            case "Esc":
                return "Esc"
            case "Enter":
                return "Enter"
            case "CapsLock":
                return "CapsLock"
            case "Tab":
                return "Tab"
            case "Del":
                return "Delete"
            case "Home":
                return "Home"
            case "End":
                return "End"
            case "PgUp":
                return "Page Up"
            case "PgDn":
                return "Page Down"
            case "LButton":
                return "Левая кнопка мыши"
            case "RButton":
                return "Правая кнопка мыши"
            case "MButton":
                return "Средняя кнопка"
            case "WheelDown":
                return "Колесо вниз"
            case "WheelUp":
                return "Колесо вверх"
            case "Left":
                return "Стрелка влево"
            case "Right":
                return "Стрелка вправо"
            case "Up":
                return "Стрелка вверх"
            case "Down":
                return "Стрелка вниз"
            case "RShift":
                return "Правый Shift"
            case "LShift":
                return "Левый Shift"
            case "RControl":
                return "Правый Ctrl"
            case "LControl":
                return "Левый Ctrl"
            case "RAlt":
                return "Правый Alt"
            case "LAlt":
                return "Левый Alt"
            case "vkBE":
                return "."
            case "vkBF":
                return "/"
            default:
                return key
        }
    }

    static Join(values, separator) {
        text := ""
        for index, value in values {
            if (index > 1)
                text .= separator
            text .= value
        }
        return text
    }

    static TriggerKey(id) {
        binding := this.Binding(id)
        if InStr(binding, " & ") {
            parts := StrSplit(binding, " & ")
            binding := parts[2]
        }

        while (binding != "" && InStr("^!+#<>", SubStr(binding, 1, 1)))
            binding := SubStr(binding, 2)
        return binding
    }

    static HoldModifier(id) {
        binding := this.Binding(id)
        if InStr(binding, "+")
            return "Shift"
        if InStr(binding, "^")
            return "Ctrl"
        if InStr(binding, "!")
            return "Alt"
        if InStr(binding, "#")
            return "LWin"
        return ""
    }

    static SettingsPath() {
        return AppPaths.UserDataFile("settings.ini")
    }

    static JsonEscape(value) {
        return AppUtil.JsonEscape(value)
    }

    static ReloadScript(*) {
        this.ReleaseStuckInputState()
        EnvSet("TYPEMATE_RELEASE_MODIFIERS_ON_START", "1")
        EnvSet("TYPEMATE_LAUNCH_MODE", Dashboard.IsOpen() ? "open" : "background")
        ; The replacement waits for this process to exit before registering hotkeys.
        SetTimer(() => HotkeySettings.RestartProcessClean(), -30)
    }

    static RestartProcessClean(*) {
        this.ReleaseStuckInputState()
        restartArgument := " --restart-after=" DllCall("GetCurrentProcessId", "UInt")
        try {
            if A_IsCompiled
                Run('"' A_ScriptFullPath '"' restartArgument, A_ScriptDir, "Hide")
            else
                Run(Format('"{1}" "{2}"', A_AhkPath, A_ScriptFullPath) restartArgument, A_ScriptDir, "Hide")
        } catch as err {
            try AppErrorHandler.Report("HotkeySettings.RestartProcessClean", err)
            return
        }
        ExitApp()
    }

    static ForceNormalLockStates(permanent := true) {
        ; CapsLock doubles as VLC play/pause; ScrollLock is unused. Keep both off.
        ; NumLock stays on so the keypad remains usable while TypeMate runs.
        if permanent {
            try SetCapsLockState("AlwaysOff")
            try SetNumLockState("AlwaysOn")
            try SetScrollLockState("AlwaysOff")
            return
        }

        try SetCapsLockState("Off")
        try SetNumLockState("On")
        try SetScrollLockState("Off")
    }

    static WatchLockStates(*) {
        if GetKeyState("CapsLock", "T")
            || GetKeyState("ScrollLock", "T")
            || !GetKeyState("NumLock", "T") {
            this.ForceNormalLockStates(true)
        }

        this.ReleaseStaleModifiers()
    }

    static GuardModifierState(*) {
        ; Check once now and once after the physical key-up has had time to reach
        ; the keyboard hook. The periodic watcher remains the final fallback when
        ; a long VLC gesture temporarily suppresses timers.
        this.ReleaseStaleModifiers()
        this.ScheduleModifierRecovery()
    }

    static ScheduleModifierRecovery(*) {
        if !IsObject(this.modifierRecoveryTimer)
            this.modifierRecoveryTimer := ObjBindMethod(this, "ReleaseStaleModifiers")
        try SetTimer(this.modifierRecoveryTimer, 0 - this.modifierRecoveryDelayMs)
    }

    static ModifierDefinitions() {
        static definitions := [
            { key: "LWin", vk: 0x5B, flags: 0x3 },
            { key: "RWin", vk: 0x5C, flags: 0x3 },
            { key: "LControl", vk: 0xA2, flags: 0x2 },
            { key: "RControl", vk: 0xA3, flags: 0x3 },
            { key: "LAlt", vk: 0xA4, flags: 0x2 },
            { key: "RAlt", vk: 0xA5, flags: 0x3 },
            { key: "LShift", vk: 0xA0, flags: 0x2 },
            { key: "RShift", vk: 0xA1, flags: 0x2 }
        ]
        return definitions
    }

    static ReleaseStaleModifiers(*) {
        now := A_TickCount
        for modifier in this.ModifierDefinitions() {
            key := modifier.key
            logicalDown := GetKeyState(key)
            physicalDown := GetKeyState(key, "P")
            if !logicalDown || physicalDown {
                if this.modifierMismatchTicks.Has(key)
                    this.modifierMismatchTicks.Delete(key)
                continue
            }

            if !this.modifierMismatchTicks.Has(key) {
                this.modifierMismatchTicks[key] := now
                continue
            }

            mismatchTick := this.modifierMismatchTicks[key]
            elapsed := now - mismatchTick
            if (elapsed < 0) {
                ; A_TickCount wraps after long uptimes; begin a fresh confirmation.
                this.modifierMismatchTicks[key] := now
                continue
            }
            if (elapsed < this.modifierMismatchConfirmMs)
                continue

            ; Re-read immediately before injecting KeyUp so the release is not
            ; based solely on an older observation of the physical keyboard.
            if GetKeyState(key) && !GetKeyState(key, "P")
                this.ReleaseModifier(modifier)
            this.modifierMismatchTicks.Delete(key)
        }
    }

    static ReleaseModifier(modifier) {
        try DllCall(
            "keybd_event",
            "UChar", modifier.vk,
            "UChar", 0,
            "UInt", modifier.flags,
            "UPtr", 0
        )
        ; keybd_event fixes the Windows state; Blind side-specific KeyUp also clears
        ; AutoHotkey's logical state without altering any other held modifier.
        try SendEvent("{Blind}{" modifier.key " Up}")
    }

    static ReleaseStuckInputState(*) {
        this.ReleaseModifiers()
        this.ForceNormalLockStates(true)
    }

    static ReleaseModifiers(*) {
        this.modifierMismatchTicks.Clear()
        keyUp := 0x2
        for vk in [0x10, 0x11, 0x12, 0x5B, 0x5C, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5] {
            try DllCall("keybd_event", "UChar", vk, "UChar", 0, "UInt", keyUp, "UPtr", 0)
        }
        ; Also clear AHK's logical modifier state used by Send/hotkeys.
        try SendEvent("{Blind}{LWin Up}{RWin Up}{LControl Up}{RControl Up}{LAlt Up}{RAlt Up}{LShift Up}{RShift Up}")
    }

    static ToggleDashboard(*) {
        try {
            ; Never let soft-load HTTP/Sleep eat ^!D.
            this.ForceNormalLockStates(true)
            try AppController.CancelActiveSubtitleLoad(true)
            try VlcController.AbortSubtitleWait()
            return Dashboard.Toggle()
        } finally {
            ; The trigger key is already up. Restore modifiers lost during window activation.
            this.RestorePhysicallyHeldModifiers(true)
            this.MaskAltMenuIfHeld()
        }
    }
    static ToggleGoogle(*) {
        if (this.Binding("toggleGoogle") = "^RShift") {
            toggleKey := "HKCU\Keyboard Layout\Toggle"
            ; Windows value 2 reserves Ctrl+Shift for changing the language or layout.
            if (RegRead(toggleKey, "Language Hotkey", RegRead(toggleKey, "Hotkey", "")) = "2"
                || RegRead(toggleKey, "Layout Hotkey", "") = "2")
                return
        }
        try GoogleWindow.Toggle()
    }
    static SearchGoogleHint(*) {
        try {
            if GoogleWindow.isVisible {
                GoogleWindow.Hide(true)
                return
            }
            hint := FindReplaceDialog.ReadInlineCompletionFindWord()
            if (hint = "")
                return
            GoogleWindow.Search(hint, true)
        } finally this.GuardModifierState()
    }
    static GoogleBack(*) {
        try GoogleWindow.window.GoBack()
    }
    static GoogleForward(*) {
        try GoogleWindow.window.GoForward()
    }
    static ToggleActiveWindowAlwaysOnTop(*) {
        try return ActiveWindowAlwaysOnTop.Toggle()
        finally this.GuardModifierState()
    }
    static CloseWindowsScreenshot(*) => WindowsScreenshotCloser.Close(this.TriggerKey("closeWindowsScreenshot"))
    static ToggleRibbonAndVlc(*) => ToggleRibbonAndVlcWindow(this.TriggerKey("toggleRibbonVlcWindow"))
    static InsertAccent(*) => Send("́")
    static SendPlainNavigation(key) {
        this.MaskAltMenuIfHeld()
        this.ReleaseModifiers()
        Sleep(10)
        SendEvent("{" key "}")
        Sleep(10)
        this.RestorePhysicallyHeldModifiers()
        this.MaskAltMenuIfHeld()
    }
    static RestorePhysicallyHeldModifiers(onlyMissing := false) {
        restoreKeys := ""
        for key in ["LShift", "RShift", "LControl", "RControl", "LAlt", "RAlt", "LWin", "RWin"] {
            if GetKeyState(key, "P") && (!onlyMissing || !GetKeyState(key))
                restoreKeys .= "{" key " Down}"
        }
        if (restoreKeys != "") {
            SendEvent("{Blind}" restoreKeys)
            this.GuardModifierState()
        }
    }
    static MaskAltMenuIfHeld() {
        if GetKeyState("LAlt", "P") || GetKeyState("RAlt", "P") || GetKeyState("Alt", "P")
            SendEvent("{Blind}{vk07}")
    }
    static SendBinding(id) {
        binding := this.NormalizeBinding(this.Binding(id))
        if (binding = "" || InStr(binding, " & "))
            return

        modifiers := ""
        pos := 1
        while (pos <= StrLen(binding)) {
            if (SubStr(binding, pos, 4) = "<^>!") {
                modifiers .= "^!"
                pos += 4
                continue
            }

            char := SubStr(binding, pos, 1)
            if (char = "<" || char = ">") {
                pos += 1
                continue
            }
            if InStr("^!+#", char) {
                modifiers .= char
                pos += 1
                continue
            }
            break
        }

        key := SubStr(binding, pos)
        if (key = "")
            return

        sendKey := StrLen(key) = 1 ? key : "{" key "}"
        SendEvent(modifiers sendKey)
    }
    static MoveToLineEnd(*) => this.SendPlainNavigation("End")
    static MoveToLineStart(*) => this.SendPlainNavigation("Home")
    static TrackRightShiftDown(*) {
        this.rightShiftTapStarted := !(GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P")
            || GetKeyState("LShift", "P") || GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))
    }
    static QuickFixAction(*) {
        if RegExMatch(A_ThisHotkey, "i)^~?\$?RShift Up$") && !this.rightShiftTapStarted
            return
        return QuickFix()
    }
    static AcceptSkippedWordInlineCompletionAction(*) => AcceptSkippedWordInlineCompletion()
    static FindReplaceTranscript(*) {
        this.GuardModifierState()
        return FindReplaceDialog.Open()
    }
    static OpenHotstringCreateDialog(*) {
        this.GuardModifierState()
        return HotstringCreateDialog.Open()
    }
    static ZoomOut(*) => SendInput("^!-")
    static ZoomIn(*) => SendInput("^!=")
    static InsertTimecodeAction(*) => InsertTimecode()
    static InsertNamePlainAction(index, *) => InsertNamePlain(index)
    static ChangeNameAction(index, *) {
        NamesManager.ChangeName(index)
    }
    static SystemVolumeDown(*) => Send("{Volume_Down}")
    static SystemVolumeUp(*) => Send("{Volume_Up}")
    static SystemMute(*) => Send("{Volume_Mute}")
    static VlcJumpVeryShortAction(forward, *) => JumpVlcVeryShort(forward)
    static VlcJumpFromEndAction(*) => JumpFromVlcEnd()
    static VlcPlayPauseAction(*) => ToggleOrForwardScrubVlc(this.TriggerKey("vlcPlayPause"), this.HoldModifier("vlcPlayPause"))
    static VlcRewindAction(*) => RewindVlc(this.TriggerKey("vlcEndAliasPlayPause"), this.HoldModifier("vlcEndAliasPlayPause"))
}
