class WorkflowSearch {
    static window := ""
    static opening := false
    static openingLayout := ""
    static visible := false
    static previousWindow := 0
    static searchActions := Map()

    static Commands() {
        static entries := [
            { title: "Создать сокращение", detail: "Открывает форму, где можно указать короткий ввод и полный текст.",
                aliases: "добавить автозамену|сократить фразу|создать аббревиатуру|hotstring", action: "newHotstring", hotkey: "openHotstringCreateDialog", scope: "В VS Code" },
            { title: "Расшифровать через ИИ", detail: "Распознаёт речь в аудио или видео для подсказок в VS Code.",
                aliases: "расшифровать аудио или видео|подготовить подсказки при наборе|новая запись|начать работу|рабочий стол|правый клик|mp3 mp4 wav|распознать речь", action: "import" },
            { title: "Словарь имён", detail: "Открывает сохранённые имена. Здесь можно найти, добавить или изменить имя.",
                aliases: "имена|словарь участников|словарь респондентов|сохранённые имена|список имён|name dictionary", action: "nameDictionary", panel: "namesPanel", target: "nameCollectionOpenButton" },
            { title: "Открыть рабочий TXT", detail: "Открывает расшифровку текущей записи в VS Code.",
                aliases: "редактор|продолжить печатать|где мой текст|мой документ|рабочий текст|vs code", action: "editor" },
            { title: "Продолжить расшифровку", detail: "Открывает рабочий текст и ставит запись на паузу в сохранённом месте.",
                aliases: "продолжить прошлую запись|вернуться к работе|продолжить набор|текст и vlc", action: "continueTranscript" },
            { title: "Открыть текущую запись в VLC", detail: "Открывает в плеере запись, выбранную текущей в TypeMate.",
                aliases: "открыть видео|слушать аудио|показать запись в плеере|включить VLC", action: "play" },
            { title: "Проверить свой текст с ИИ", detail: "Запускает проверку открытого рабочего документа в VS Code.",
                aliases: "sage|проверить текст|проверить документ|проверить файл|найти ошибки|вычитка после расшифровки", action: "sage" },
            { title: "Личные автозамены", detail: "Просмотрите, измените или удалите сохранённые исправления опечаток.",
                aliases: "автозамена|автозамены орфографии|всегда исправлять|удалить автозамену|правила спеллера", action: "spellingReplacements", panel: "vscodePanel", target: "settingsSpellingReplacements", group: "Разделы" },
            { title: "Поиск и замена в авторасшифровке", detail: "Открывает окно замены в автосубтитрах. Подходит для исправления повторяющихся ошибок распознавания.",
                aliases: "найти и заменить в расшифровке|поиск и замена в субтитрах|исправить слово в SRT|замена в подсказках", action: "findReplace", hotkey: "findReplaceTranscript", scope: "В VS Code" },
            { title: "Пауза или продолжение VLC", detail: "Ставит открытую запись на паузу или продолжает воспроизведение.",
                aliases: "vlc|влс|плеер|остановить видео|включить звук записи|caps lock", action: "pause", hotkey: "vlcPlayPause" },
            { title: "Добавить имя в словарь", detail: "Открывает форму для одного или нескольких имён.",
                aliases: "сохранить имя|пополнить словарь|добавить имя участника", action: "addName", panel: "namesPanel", target: "nameCollectionModalAddButton" },
            { title: "Сжать для Telegram (до 2 ГБ)", detail: "Готовит копию записи до 2 ГБ. При необходимости TypeMate перекодирует файл.",
                aliases: "telegram|телеграм|уменьшить размер|сжать запись|сжать медиа|подготовить видео|подготовить аудио", action: "telegramMedia", media: "telegramMedia" },
            { title: "Убрать шум из аудио", detail: "Выберите аудиофайл. Очищенная копия появится рядом с исходником.",
                aliases: "очистить аудио|убрать фон|подавить шум|deepfilter|шумодав", action: "cleanAudio", media: "cleanAudio" },
            { title: "Убрать шум из видео", detail: "Очищает звуковую дорожку и сохраняет копию видео.",
                aliases: "очистить звук в видео|шум на видео|почистить речь в mp4", action: "cleanVideo", media: "cleanVideo" },
            { title: "Сделать MP4 с чёрным экраном", detail: "Подготавливает отдельный MP4 для работы с записью в VLC.",
                aliases: "аудио в видео|mp3 в mp4|mp4 для vlc", action: "blackVideo", media: "blackVideo" },
            { title: "Облегчить видео для VLC", detail: "Создаёт более лёгкую копию видео для проигрывателя.",
                aliases: "тормозит видео|уменьшить видео для vlc|легкий mp4", action: "compressVlc", media: "compressVlc" },
            { title: "Записи", detail: "Текущая запись, очередь распознавания и готовые расшифровки.",
                aliases: "очередь|где расшифровка|история записей", action: "jobsPanel", panel: "jobPanel", group: "Разделы" },
            { title: "Сокращения", detail: "Список категорий и поиск по сокращениям и заменам.",
                aliases: "категории|управление сокращениями|редактировать автозамены|hotstrings", action: "hotstringsPanel", panel: "hotstringsPanel", group: "Разделы" },
            { title: "Имена участников", detail: "Открывает назначения имён и клавиши для вставки в текст.",
                aliases: "участники|респонденты|спикеры|изменить назначение|слоты имён", action: "namesPanel", panel: "namesPanel", group: "Разделы" },
            { title: "Правила автосубтитров", detail: "Автозамены, словарь названий и пунктуация в подсказках из записи.",
                aliases: "правила расшифровки|словарь названий|правила субтитров|править подсказки", action: "subtitleRules", panel: "jobPanel", target: "jobTranscriptRulesSection", group: "Разделы" },
            { title: "Очистка звука", detail: "Открывает все инструменты подготовки аудио и видео.",
                aliases: "подготовка медиа|улучшение звука|обработка файлов", action: "mediaPanel", panel: "mediaPanel", group: "Разделы" },
            { title: "Настройки VS Code", detail: "Открывает настройки набора, подсказок, подсветки и проверки текста.",
                aliases: "настройки редактора|автоточка|точка по enter|подсветка замечаний", action: "vscodePanel", panel: "vscodePanel", group: "Разделы" },
            { title: "Горячие клавиши", detail: "Список сочетаний. Нажмите на клавишу в строке, чтобы изменить её.",
                aliases: "настроить шорткаты|поменять сочетание|клавиатура|hotkeys", action: "hotkeysPanel", panel: "hotkeysPanel", group: "Разделы" },
            { title: "Компоненты", detail: "Проверяет состояние VLC, VS Code, Vibe, модели и других компонентов TypeMate.",
                aliases: "зависимости|установить модель|установить vlc|модель не загружена|проверить компоненты", action: "dependenciesPanel", panel: "dependenciesPanel", group: "Разделы" },
            { title: "Настройки", detail: "Открывает настройки запуска, уведомлений, расшифровки и VLC.",
                aliases: "автозапуск|уведомления|автосканирование|параметры программы", action: "settingsPanel", panel: "settingsPanel", group: "Разделы" },
            { title: "Настройки VLC", detail: "Открывает настройки окна VLC, положения и перемотки.",
                aliases: "размер окна vlc|окно плеера|отступ vlc|отмотка при паузе", action: "vlcSettings", panel: "settingsPanel", target: "settingsVlcSection", group: "Разделы" },
            { title: "Быстрый старт", detail: "Вводный курс с примерами от первой записи до готового текста.",
                aliases: "обзор возможностей|обучение|первые шаги|знакомство с программой|вводный курс", action: "quickStartPanel", panel: "quickStartPanel", group: "Разделы" },
            { title: "Как работать", detail: "Инструкция по расшифровке, сочетаниям и частым проблемам.",
                aliases: "справка|руководство|что делать|помощь", action: "helpPanel", panel: "helpPanel", group: "Разделы" },
            { title: "Архив категорий", detail: "Открывает архив сокращений. Здесь можно восстановить категорию.",
                aliases: "архив|вернуть категорию|восстановить сокращения", action: "archivePanel", panel: "archivePanel", group: "Разделы" },
            { title: "Перемотать VLC назад", detail: "Удерживайте сочетание. VLC перематывает с короткими слышимыми отрывками речи.",
                aliases: "vlc|влс|как перемотать|отмотать назад|прослушать ещё раз", hotkey: "vlcEndAliasPlayPause", scope: "Удерживать", group: "Подсказки" },
            { title: "Перейти за несколько минут до конца записи", detail: "Введите число минут, которое должно остаться до конца записи.",
                aliases: "vlc|влс|последние минуты|минут до конца|перемотать к концу|jump", hotkey: "vlcJumpFromEnd", scope: "При открытом VLC", group: "Подсказки" },
            { title: "Вставить таймкод VLC", detail: "Нажмите сочетание в рабочем тексте VS Code при открытой записи в VLC.",
                aliases: "vlc|влс|быстро вставить время|метка времени|текущая секунда|timestamp", hotkey: "insertTimecode", scope: "В VS Code", group: "Подсказки" },
            { title: "Принять подсказку из записи", detail: "Когда в VS Code виден серый текст подсказки, нажмите Tab.",
                aliases: "серый текст|автодополнение|подсказки из субтитров|как принять слово", keys: "Tab", scope: "В VS Code", group: "Подсказки" },
            { title: "Изменить имя участника", detail: "Сочетание справа открывает имя первого участника в VS Code. У каждой позиции есть своя клавиша.",
                aliases: "назначить имя|новое имя|как добавить спикера|задать имя респонденту|модератор интервьюер", hotkey: "changeName1", scope: "Участник 1", group: "Подсказки" },
            { title: "Вставить имя в начале строки", detail: "В VS Code клавиша позиции вставляет имя участника с двоеточием.",
                aliases: "метка говорящего|вставить спикера|кто говорит", keys: "1–9, 0, −, =", scope: "В VS Code", group: "Подсказки" },
            { title: "Сбросить назначения для новой записи", detail: "Откройте «Имена участников», нажмите «Сбросить назначения» под карточками и подтвердите. Прежние назначения сохранятся в истории.",
                aliases: "сбросить назначенные имена|очистить участников|новая запись другие люди|убрать имя|обнулить респондентов", group: "Подсказки" },
            { title: "Перемотать VLC вперёд", detail: "Удерживайте клавишу паузы для перемотки вперёд.",
                aliases: "vlc|влс|промотать вперед|ускоренная перемотка|caps lock", hotkey: "vlcPlayPause", scope: "Удерживать", group: "Подсказки" },
            { title: "Заменить слова в своём тексте", detail: "В VS Code это сочетание открывает поиск и замену в текущем тексте.",
                aliases: "найти и заменить|заменить везде|найти слово|ошибка повторяется", keys: "Ctrl + H", scope: "В VS Code", group: "Подсказки" },
            { title: "Создать одноимённый TXT (ФГ)", detail: "Пункт меню TypeMate в Проводнике создаёт рядом с записью фокус-группы TXT со вступлением модератора.",
                aliases: "фг|фокус группа|пустой txt|новый текстовый документ|файл рядом с записью", group: "Подсказки" },
            { title: "Создать одноимённый TXT (ГИ)", detail: "Пункт меню TypeMate в Проводнике создаёт рядом с записью интервью TXT со вступлением интервьюера.",
                aliases: "ги|глубинное интервью|пустой txt|новый текстовый документ|файл рядом с записью", group: "Подсказки" }
        ]
        if !HotstringSettings.initialized
            HotstringSettings.Init()
        result := entries.Clone()
        for category in HotstringSettings.categories {
            result.Push({ title: category.name, detail: category.description != "" ? category.description : "Открывает список сокращений в этой категории.",
                aliases: "категория " category.name "|сокращения " category.name "|" category.description,
                action: "category:" category.id, panel: "hotstringsPanel", target: "category:" category.id, group: "Категории сокращений" })
        }
        return result
    }

    static Normalize(value) {
        return Trim(RegExReplace(StrReplace(StrLower(value), "ё", "е"), "[^\pL\pN]+", " "))
    }

    static AlternateLayout(value) {
        english := "qwertyuiop[]asdfghjkl;'zxcvbnm,."
        russian := "йцукенгшщзхъфывапролджэячсмитьбю"
        output := ""
        for char in StrSplit(StrLower(value)) {
            latin := InStr(english, char, true)
            cyrillic := InStr(russian, char, true)
            output .= latin ? SubStr(russian, latin, 1) : cyrillic ? SubStr(english, cyrillic, 1) : char
        }
        return this.Normalize(output)
    }

    static Score(query, command, shortcut) {
        if (query = "")
            return 0
        title := this.Normalize(command.title)
        aliases := this.Normalize(command.aliases)
        if (query = title)
            return 220
        if (query = shortcut)
            return 205
        for alias in StrSplit(command.aliases, "|") {
            if (query = this.Normalize(alias))
                return 180
        }
        if (InStr(title, query) = 1)
            return 160
        if InStr(aliases, query)
            return 135
        words := StrSplit(title " " aliases " " shortcut " " this.Normalize(command.detail), " ")
        score := 0
        tokens := 0
        for term in StrSplit(query, " ") {
            if RegExMatch(term, "^(как|где|мне|что|это|можно|хочу|нужно|могу|в|из|по|для|на|ли|и|с)$")
                continue
            tokens += 1
            best := 0
            for word in words {
                if (term = word) {
                    best := 12
                    break
                }
                if (StrLen(term) >= 3 && InStr(word, term) = 1)
                    best := Max(best, 9)
                else if StrLen(term) >= 5 && SubStr(word, 1, 4) = SubStr(term, 1, 4)
                    best := Max(best, 6)
                else if (StrLen(term) >= 4 && this.OneTypo(term, word))
                    best := Max(best, 4)
            }
            if !best
                return 0
            score += best
        }
        return tokens ? 20 + Round(score / tokens * 5) : 0
    }

    static OneTypo(left, right) {
        gap := StrLen(left) - StrLen(right)
        if Abs(gap) > 1
            return false
        if (gap < 0)
            return this.OneTypo(right, left)
        loop StrLen(right) {
            i := A_Index
            if (SubStr(left, i, 1) = SubStr(right, i, 1))
                continue
            if (gap = 1)
                return SubStr(left, i + 1) = SubStr(right, i)
            return SubStr(left, i + 1) = SubStr(right, i + 1)
                || (SubStr(left, i, 1) = SubStr(right, i + 1)
                    && SubStr(left, i + 1, 1) = SubStr(right, i, 1)
                    && SubStr(left, i + 2) = SubStr(right, i + 2))
        }
        return true
    }

    static Find(value) {
        if (Trim(value) = "")
            return this.Commands()
        query := this.Normalize(value)
        alternate := this.AlternateLayout(value)
        ranked := []
        commands := this.Commands()
        described := Map()
        for command in commands {
            if command.HasOwnProp("hotkey")
                described[command.hotkey] := true
        }
        for definition in HotkeySettings.Definitions() {
            if !described.Has(definition.id)
                commands.Push({ title: definition.title, detail: definition.description, aliases: "", group: "Горячие клавиши",
                    hotkey: definition.id, scope: definition.contextName })
        }
        for command in commands {
            shortcut := this.Normalize(this.Shortcut(command))
            score := this.Score(query, command, shortcut)
            if (alternate != "" && alternate != query && StrLen(alternate) >= StrLen(query) * 0.8)
                score := Max(score, this.Score(alternate, command, shortcut) - 12)
            if (score <= 0)
                continue
            if (command.HasOwnProp("group") && command.group = "Категории сокращений" && score < 168)
                score := Max(1, score - 24)
            index := ranked.Length + 1
            for i, item in ranked {
                if (score > item.score) {
                    index := i
                    break
                }
            }
            ranked.InsertAt(index, {score: score, command: command})
        }
        result := []
        for item in ranked
            result.Push(item.command)
        abbreviations := this.FindAbbreviations(Trim(value), alternate)
        names := this.FindNames(query, alternate)
        if (!ranked.Length || ranked[1].score < 180) {
            if (abbreviations.Length && abbreviations[1].exact) {
                result.InsertAt(1, abbreviations*)
                abbreviations := []
            } else if (names.Length && names[1].exact) {
                result.InsertAt(1, names*)
                names := []
            }
        }
        for row in abbreviations
            result.Push(row)
        for row in names
            result.Push(row)
        return result
    }

    static FindAbbreviations(value, alternate) {
        entries := HotstringEditor.AllEntries()
        hits := HotstringEditor.SearchEntries(entries, value, 6, false)
        if (!hits.Length && StrLen(alternate) >= 2 && alternate != value)
            hits := HotstringEditor.SearchEntries(entries, alternate, 6, false)

        rows := []
        featureEnabled := HotstringSettings.IsFeatureEnabled()
        for hit in hits {
            if (StrLen(value) = 1 && hit.score > 1)
                break
            entry := hit.entry
            detail := "Категория «" entry.categoryName "»"
            if !featureEnabled
                detail .= " · сокращения отключены"
            else if !entry.categoryEnabled
                detail .= " · категория отключена"
            else if (entry.optionsLabel != "")
                detail .= " · " entry.optionsLabel
            title := Trim(RegExReplace(entry.replacement, "\s+", " "))
            rows.Push({ title: title = "" ? "Сокращение" : title, detail: detail, keys: entry.abbr,
                group: "Найденные сокращения", exact: hit.score <= 1, panel: "hotstringsPanel",
                action: "abbreviation:" entry.categoryId ":" entry.id, target: "category:" entry.categoryId, query: entry.abbr })
        }
        return rows
    }

    static FindNames(query, alternate) {
        if (query = "")
            return []

        entries := Map()
        for entry in NamesManager.CollectionEntries() {
            key := this.Normalize(entry.name)
            if (key != "")
                entries[key] := { name: entry.name, inDictionary: true, participant: 0 }
        }
        for participant in NamesManager.Entries() {
            if !participant.isCustom
                continue
            key := this.Normalize(participant.name)
            if (key = "")
                continue
            if !entries.Has(key)
                entries[key] := { name: participant.name, inDictionary: false, participant: participant.index }
            else if !entries[key].participant
                entries[key].participant := participant.index
        }

        ranked := [[], [], [], []]
        featureEnabled := NamesManager.IsFeatureEnabled()
        for key, entry in entries {
            score := this.NameMatchScore(key, query)
            if (score = 0 && alternate != query)
                score := this.NameMatchScore(key, alternate)
            if !score
                continue
            scope := entry.participant ? "Участник " entry.participant : ""
            detail := entry.inDictionary ? "Имя сохранено в словаре." : "Имя назначено участнику текущей записи."
            if !featureEnabled
                detail := "Работа с именами отключена в настройках."
            ranked[score].Push({ title: entry.name, detail: detail, scope: scope, group: "Найденные имена", exact: score = 1,
                action: "savedName:" key, panel: "namesPanel", query: entry.name,
                target: entry.inDictionary ? "nameCollectionOpenButton" : "participant:" entry.participant })
        }
        rows := []
        for bucket in ranked {
            for row in bucket {
                rows.Push(row)
                if (rows.Length = 6)
                    return rows
            }
        }
        return rows
    }

    static NameMatchScore(key, query) {
        if (query = "")
            return 0
        if (key = query)
            return 1
        if (StrLen(query) < 2)
            return 0
        if (InStr(key, query) = 1)
            return 2
        if (StrLen(query) >= 3 && InStr(key, query))
            return 3
        return StrLen(query) >= 4 && this.OneTypo(query, key) ? 4 : 0
    }

    static Shortcut(command) {
        if command.HasOwnProp("hotkey") {
            binding := HotkeySettings.Binding(command.hotkey)
            return binding = "" ? "" : StrReplace(HotkeySettings.DisplayName(binding), "CapsLock", "Caps Lock")
        }
        return command.HasOwnProp("keys") ? command.keys : ""
    }

    static Show(*) {
        if this.opening
            return
        if this.visible && WinActive("ahk_id " this.window.Hwnd) {
            this.Hide()
            return
        }

        referenceHwnd := WinExist("A")
        this.opening := true
        this.openingLayout := { result: "", layoutSeq: 0 }
        try {
            reopening := IsObject(this.window)
            if !reopening && !this.CreateWindow()
                return

            this.previousWindow := referenceHwnd
            this.visible := true
            if reopening
                this.window.ExecuteScriptAsync("window.resetWorkflowSearch?.(" this.RowsJson(this.Commands()) ")")
            if !NameInputDialog.ShowPrepared(this.window, 608, 414, referenceHwnd, this.openingLayout) {
                if (this.openingLayout.result = "")
                    throw Error("Форма быстрого поиска не загрузилась.")
                this.Hide(false)
            }
        } catch as err {
            this.Hide()
            if IsObject(this.window)
                try this.window.Destroy()
            this.window := ""
            AppErrorHandler.Report("WorkflowSearch.Show", err)
        } finally {
            this.openingLayout := ""
            this.opening := false
        }
    }

    static CreateWindow() {
        if !NameInputDialog.CanUseWebView() {
            NotificationCenter.Show("Быстрый поиск", "Установите Microsoft Edge WebView2 Runtime, чтобы открыть быстрый поиск.", "error")
            return false
        }
        WebViewToo.DllPath := AppPaths.WebView2LoaderDll()
        this.window := WebViewToo(this.Html(), this.Css(), this.Script(), false)
        this.window.Opt("-DPIScale -Caption +ToolWindow -Resize -MinimizeBox -MaximizeBox +AlwaysOnTop")
        this.window.Gui.Title := "Быстрый поиск TypeMate"
        this.window.Gui.BackColor := "181B22"
        try this.window.DefaultBackgroundColor := "181B22"
        try this.window.AreBrowserAcceleratorKeysEnabled := false
        try this.window.AreDevToolsEnabled := false
        Dashboard.ApplyModernTitleBar(this.window.Hwnd)
        this.window.Gui.OnEvent("Escape", (*) => this.Hide())
        this.window.Gui.OnEvent("Close", (*) => this.Hide())
        this.window.WebMessageReceived(ObjBindMethod(this, "OnMessage"))
        return true
    }

    static Hide(restoreFocus := true) {
        if IsObject(this.openingLayout)
            this.openingLayout.result := "cancel"
        if !this.visible
            return
        this.visible := false
        this.searchActions := Map()
        previousWindow := this.previousWindow
        this.previousWindow := 0
        this.window.Gui.Hide()
        if (restoreFocus && previousWindow && WinExist("ahk_id " previousWindow))
            try WinActivate("ahk_id " previousWindow)
    }

    static OnMessage(sender, args) {
        try message := args.TryGetWebMessageAsString()
        catch
            return

        if (message = "ready" && IsObject(this.openingLayout)) {
            this.openingLayout.layoutSeq += 1
            return
        }
        if !this.visible
            return
        parts := StrSplit(message, "|", , 3)
        switch parts[1] {
            case "find":
                if (parts.Length = 3 && RegExMatch(parts[2], "^\d{1,9}$")) {
                    rows := this.Find(SubStr(parts[3], 1, 120))
                    actions := Map()
                    for row in rows {
                        if row.HasOwnProp("query")
                            actions[row.action] := row
                    }
                    this.searchActions := actions
                    this.window.PostWebMessageAsJson('{"revision":' Integer(parts[2]) ',"rows":' this.RowsJson(rows) '}')
                }
            case "run":
                if (parts.Length != 2)
                    return
                command := this.searchActions.Get(parts[2], "")
                if !IsObject(command) {
                    for row in this.Commands() {
                        if row.HasOwnProp("action") && (row.action == parts[2]) {
                            command := row
                            break
                        }
                    }
                }
                if IsObject(command) {
                    reference := this.previousWindow
                    this.Hide()
                    SetTimer(ObjBindMethod(this, "Run", command, reference), -1)
                }
            case "guide":
                this.Hide()
                SetTimer(() => Dashboard.OpenWorkflowPanel("helpPanel"), -1)
            case "close":
                this.Hide()
            case "blur":
                if !this.opening && !WinActive("ahk_id " this.window.Hwnd)
                    this.Hide(false)
        }
    }

    static RowsJson(commands) {
        json := "["
        for command in commands {
            action := command.HasOwnProp("action") ? command.action : ""
            scope := command.HasOwnProp("scope") ? command.scope : ""
            group := command.HasOwnProp("group") ? command.group : "Действия"
            json .= (A_Index > 1 ? "," : "")
                . '{"title":"' AppUtil.JsonEscape(command.title) '","detail":"' AppUtil.JsonEscape(command.detail)
                . '","shortcut":"' AppUtil.JsonEscape(this.Shortcut(command)) '","shortcutPurpose":"' AppUtil.JsonEscape(scope)
                . '","action":"' AppUtil.JsonEscape(action) '","group":"' AppUtil.JsonEscape(group) '"}'
        }
        return json "]"
    }

    static Run(command, reference) {
        if command.HasOwnProp("panel") {
            Dashboard.OpenWorkflowPanel(command.panel, command.HasOwnProp("query") ? command.query : "",
                command.HasOwnProp("target") ? command.target : "")
            return
        }
        if command.HasOwnProp("media") {
            result := MediaActions.StartFromSelection(command.media)
            if (result.message != "Файл не выбран.")
                NotificationCenter.Show(MediaActions.ActionConfig(command.media).label, result.message, result.ok ? "info" : "error")
            return
        }
        switch command.action {
            case "import":
                result := JobManager.CreateFromFile()
                if result.ok && !result.HasOwnProp("cancelled")
                    Dashboard.OpenWorkflowPanel("jobPanel")
                else if !result.ok && result.message != "Файл не выбран."
                    NotificationCenter.Show("Расшифровка", result.message, "error")
            case "newHotstring":
                HotstringCreateDialog.Open()
            case "findReplace":
                FindReplaceDialog.Open()
            case "pause":
                if WinExist("ahk_exe vlc.exe")
                    ToggleVlcPlayback()
                else
                    NotificationCenter.Show("VLC", "Сначала откройте запись в плеере.", "info")
            case "editor":
                this.ShowResult(AppController.OpenJobInVSCode(JobManager.activeJobId))
            case "continueTranscript":
                this.ShowResult(AppController.OpenJobInVSCode(JobManager.activeJobId, true))
            case "play":
                this.ShowResult(AppController.OpenJobMediaInVlc(JobManager.activeJobId))
            case "sage":
                if reference && WinActive("ahk_id " reference) && EditorContext.IsEditorForeground(reference)
                    && VscodeIpc.RequestEditorCommand("typemate.restartSageDocumentScan")
                    return
                NotificationCenter.Show("Проверить свой текст с ИИ", "Откройте свой текст в VS Code и нажмите «ИИ-проверка» внизу окна.", "info")
        }
    }

    static ShowResult(result) {
        if !result.ok
            NotificationCenter.Show("TypeMate", result.message, "error")
    }

    static Html() {
        return "
        (
            <main class='palette' aria-label='Быстрый поиск TypeMate' lang='ru'>
                <header class='palette-header'>
                    <div class='palette-field'>
                        <svg class='palette-icon' viewBox='0 0 24 24' aria-hidden='true' focusable='false'>
                            <circle cx='10.8' cy='10.8' r='6.3'/><path d='m15.5 15.5 4.1 4.1'/>
                        </svg>
                        <span class='inline-completion-field'>
                            <input id='query' type='text' maxlength='120' role='combobox' aria-label='Поиск по TypeMate'
                                aria-controls='results' aria-expanded='false' aria-autocomplete='both' autocomplete='off'
                                spellcheck='false' placeholder='Действия, имена и сокращения' autofocus>
                        </span>
                    </div>
                    <button class='palette-close' id='close-palette' type='button' aria-label='Закрыть быстрый поиск' title='Закрыть (Esc)'>
                        <svg class='palette-icon' viewBox='0 0 24 24' aria-hidden='true' focusable='false'>
                            <path d='m7 7 10 10M17 7 7 17'/>
                        </svg>
                    </button>
                </header>
                <div class='palette-body'>
                    <div id='results' class='palette-results' role='listbox' aria-label='Результаты поиска TypeMate'></div>
                    <div id='empty' class='palette-empty' role='status' hidden>
                        <strong>Ничего не найдено</strong>
                        <span>Введите действие, имя, сокращение или его полный текст.</span>
                    </div>
                </div>
                <footer class='palette-footer'>
                    <p class='palette-detail' id='detail' aria-live='polite'></p>
                    <div class='palette-footer-row'>
                        <div class='palette-keys' id='keys' aria-hidden='true'>
                            <span><kbd>↑</kbd><kbd>↓</kbd> Выбрать</span>
                            <span id='run-key' hidden><kbd>Enter</kbd> Выполнить</span>
                        </div>
                        <button class='palette-guide' id='guide' type='button'>Как работать</button>
                    </div>
                </footer>
            </main>
        )"
    }

    static Css() {
        return UiWebView.DesignTokensCss() . UiWebView.InlineSuggestionCss() "
        (
            *, *::before, *::after { box-sizing: border-box; }
            html, body, .main { height: 100%; margin: 0; }
            body {
                overflow: hidden;
                background: var(--panel);
                color: var(--text);
                font: var(--text-body)/var(--leading-body) var(--font);
            }
            button, input { font: inherit; color: inherit; }
            button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }

            .palette {
                height: 100%;
                display: grid;
                grid-template-rows: auto minmax(0, 1fr) auto;
                border: 1px solid var(--line-strong);
                border-radius: 12px;
                overflow: hidden;
            }
            .palette-header {
                display: flex;
                align-items: center;
                gap: var(--space-2);
                padding: var(--space-3) var(--space-4);
                border-bottom: 1px solid var(--line);
            }
            .palette-field {
                display: flex;
                flex: 1;
                align-items: center;
                min-width: 0;
                gap: var(--space-2);
                padding-inline: var(--space-3);
                min-height: calc(var(--control-height) + 4px);
                color: var(--text-secondary);
                background: var(--surface-input);
                border: 1px solid var(--line-control);
                border-radius: var(--radius-card);
            }
            .palette-field:focus-within {
                color: var(--accent-text);
                border-color: var(--line-hover);
            }
            .palette-field input {
                width: 100%;
                min-width: 0;
                padding: var(--space-2) 0;
                background: transparent;
                color: var(--text);
                caret-color: var(--accent);
                border: 0;
                outline: 0;
                font-size: 16px;
            }
            .palette-field input::placeholder { color: var(--muted); opacity: 1; }
            .palette-icon {
                flex: none;
                width: 20px;
                height: 20px;
                fill: none;
                stroke: currentColor;
                stroke-width: 1.7;
                stroke-linecap: round;
            }
            .palette-close {
                display: grid;
                place-items: center;
                flex: 0 0 var(--control-height);
                width: var(--control-height);
                height: var(--control-height);
                padding: 0;
                background: transparent;
                color: var(--muted);
                border: 1px solid transparent;
                border-radius: var(--radius-control);
                cursor: pointer;
            }
            .palette-close:hover { background: var(--panel-2); color: var(--text); }

            .palette-body { display: grid; min-height: 0; }
            .palette-results {
                min-height: 0;
                overflow: auto;
                overscroll-behavior: contain;
                scrollbar-width: thin;
                scrollbar-color: var(--line-hover) transparent;
                scrollbar-gutter: stable;
                scroll-padding-block: var(--space-2);
                padding: var(--space-2) var(--space-2) var(--space-2) var(--space-4);
            }
            .palette-group + .palette-group {
                margin-top: var(--space-2);
                padding-top: var(--space-2);
                border-top: 1px solid var(--line);
            }
            .palette-group-label {
                margin: 0;
                padding: var(--space-1) var(--space-3);
                color: var(--muted);
                font-size: var(--text-caption);
                font-weight: var(--font-weight-semibold);
            }
            .palette-option {
                display: flex;
                align-items: center;
                justify-content: space-between;
                min-height: 37px;
                gap: var(--space-3);
                padding: var(--space-1) var(--space-3);
                border: 1px solid transparent;
                border-radius: var(--radius-card);
                cursor: pointer;
            }
            .palette-option-title { min-width: 0; overflow-wrap: anywhere; }
            .palette-option--abbreviation > .palette-option-title {
                display: -webkit-box;
                -webkit-box-orient: vertical;
                -webkit-line-clamp: 2;
                overflow: hidden;
            }
            .palette-option + .palette-option { margin-top: 2px; }
            .palette-option:hover { background: var(--surface-hover-strong); }
            .palette-option[aria-selected='true'] {
                background: var(--surface-hover-strong);
                border-color: var(--line-hover);
                box-shadow: inset 2px 0 var(--accent);
                font-weight: var(--font-weight-semibold);
            }
            .palette-shortcut {
                display: flex;
                justify-content: flex-end;
                align-items: center;
                flex-wrap: wrap;
                flex-shrink: 0;
                max-width: 48%;
                gap: var(--space-1) var(--space-2);
                color: var(--muted);
                font-size: var(--text-caption);
                font-weight: var(--font-weight-normal);
            }
            .palette kbd {
                display: inline-block;
                padding-inline: 6px;
                min-width: 21px;
                color: var(--text-secondary);
                background: var(--surface-input);
                border: 1px solid var(--line-control);
                border-radius: var(--radius-control);
                font: var(--text-caption)/1.6 var(--font);
                text-align: center;
            }
            .palette-empty {
                align-self: center;
                justify-self: center;
                text-align: center;
                padding: var(--space-4);
                color: var(--text-secondary);
            }
            .palette-empty strong { display: block; margin-bottom: var(--space-1); color: var(--text); }

            .palette-footer {
                display: grid;
                gap: var(--space-2);
                padding: var(--space-2) var(--space-4);
                border-top: 1px solid var(--line);
                background: var(--panel-raised);
            }
            .palette-detail {
                display: flex;
                align-items: center;
                margin: 0;
                min-height: 37px;
                padding: var(--space-1) var(--space-3);
                border-radius: var(--radius-control);
                background: #285f99;
                color: #fff;
                font-size: var(--text-body-secondary);
                font-weight: 500;
                line-height: var(--leading-secondary);
                overflow-wrap: anywhere;
            }
            .palette-detail:empty { visibility: hidden; }
            .palette-footer-row {
                display: flex;
                align-items: center;
                justify-content: space-between;
                gap: var(--space-2) var(--space-3);
                flex-wrap: wrap;
            }
            .palette-keys {
                display: flex;
                flex-wrap: wrap;
                gap: var(--space-1) var(--space-3);
                color: var(--muted);
                font-size: var(--text-caption);
            }
            .palette-keys[hidden], .palette-keys [hidden] { display: none; }
            .palette-keys kbd { margin-right: var(--space-1); }
            .palette-guide {
                margin-left: auto;
                min-height: var(--control-height-sm);
                padding-inline: var(--space-3);
                border: 1px solid var(--line-control);
                border-radius: var(--radius-control);
                background: var(--panel-2);
                font-size: var(--text-body-secondary);
                font-weight: var(--font-weight-semibold);
                cursor: pointer;
            }
            .palette-guide:hover { border-color: var(--accent-border-soft); color: var(--accent-text); }

            @media (forced-colors: active) {
                .palette-field:focus-within { outline: 2px solid Highlight; }
                .palette-option[aria-selected='true'] { border-color: Highlight; }
            }
        )"
    }

    static Script() {
        script := "
        (
            (() => {
                let initialRows = __WORKFLOW_DEFAULT_ROWS__;
                const bridge = window.chrome?.webview;
                const input = document.getElementById('query');
                const results = document.getElementById('results');
                const empty = document.getElementById('empty');
                const detail = document.getElementById('detail');
                const keys = document.getElementById('keys');
                const runKey = document.getElementById('run-key');
                let rows = [];
                let options = [];
                let selected = -1;
                let revision = 0;
                let searching = false;
                let runWhenReady = false;
                const refreshQueryCompletion = attachInlineInputCompletion(input, (value) => {
                    if (searching || value.length < 2 || value !== value.trim()) return '';
                    const prefix = inlineCompletionKey(value);
                    const titles = rows.map((row) => row.title);
                    if (titles.some((title) => inlineCompletionKey(title) === prefix)) return '';
                    return titles.find((title) => inlineCompletionKey(title).startsWith(prefix)) || '';
                }, { mode: 'both' });

                function send(message) {
                    bridge?.postMessage(message);
                }

                function select(index, scroll = true) {
                    if (!rows.length) return;
                    if (selected >= 0) options[selected].setAttribute('aria-selected', 'false');
                    selected = Math.max(0, Math.min(index, rows.length - 1));
                    const item = options[selected];
                    item.setAttribute('aria-selected', 'true');
                    input.setAttribute('aria-activedescendant', item.id);
                    if (detail.textContent !== rows[selected].detail) detail.textContent = rows[selected].detail;
                    runKey.hidden = !rows[selected].action;
                    if (scroll) item.scrollIntoView({block: 'nearest'});
                }

                function render(nextRows, grouped) {
                    rows = nextRows;
                    selected = -1;
                    searching = false;
                    results.setAttribute('aria-busy', 'false');
                    const content = document.createDocumentFragment();
                    let container = content;
                    let group = '';
                    options = rows.map((row, index) => {
                        const nextGroup = grouped || row.group === 'Найденные сокращения' || row.group === 'Найденные имена' ? row.group : '';
                        if (nextGroup !== group) {
                            group = nextGroup;
                            container = content;
                        }
                        if (group && container === content) {
                            container = document.createElement('div');
                            container.className = 'palette-group';
                            container.setAttribute('role', 'group');
                            const label = document.createElement('p');
                            label.id = 'palette-group-' + index;
                            label.className = 'palette-group-label';
                            label.textContent = group;
                            container.setAttribute('aria-labelledby', label.id);
                            container.append(label);
                            content.append(container);
                        }
                        const item = document.createElement('div');
                        item.id = 'hit-' + index;
                        item.className = 'palette-option';
                        item.dataset.index = index;
                        item.setAttribute('role', 'option');
                        item.setAttribute('aria-selected', 'false');

                        const title = document.createElement('span');
                        title.className = 'palette-option-title';
                        title.textContent = row.title;
                        item.append(title);
                        if (row.group === 'Найденные сокращения') {
                            item.classList.add('palette-option--abbreviation');
                            title.title = row.title;
                        }
                        if (row.shortcut) {
                            const shortcutWrap = document.createElement('span');
                            shortcutWrap.className = 'palette-shortcut';
                            if (row.shortcutPurpose) {
                                const purpose = document.createElement('span');
                                purpose.textContent = row.shortcutPurpose;
                                shortcutWrap.append(purpose);
                            }
                            const shortcut = document.createElement('kbd');
                            shortcut.textContent = row.shortcut;
                            shortcutWrap.append(shortcut);
                            item.append(shortcutWrap);
                        } else if ((!grouped && row.group === 'Категории сокращений') || row.shortcutPurpose) {
                            const type = document.createElement('span');
                            type.className = 'palette-shortcut';
                            type.textContent = row.shortcutPurpose || 'Категория';
                            item.append(type);
                        }
                        container.append(item);
                        return item;
                    });
                    results.replaceChildren(content);
                    results.hidden = !rows.length;
                    results.scrollTop = 0;
                    empty.hidden = !!rows.length;
                    keys.hidden = !rows.length;
                    input.setAttribute('aria-expanded', String(rows.length > 0));
                    input.removeAttribute('aria-activedescendant');
                    if (rows.length) select(0, false);
                    else detail.textContent = '';
                    refreshQueryCompletion();
                }

                function find() {
                    if (!bridge) return;
                    runWhenReady = false;
                    searching = true;
                    refreshQueryCompletion();
                    results.setAttribute('aria-busy', 'true');
                    send('find|' + (++revision) + '|' + input.value);
                }

                function run(index) {
                    if (!searching && rows[index]?.action) send('run|' + rows[index].action);
                }

                bridge?.addEventListener('message', (event) => {
                    if (!event.data || event.data.revision !== revision || !Array.isArray(event.data.rows)) return;
                    render(event.data.rows, !input.value.trim());
                    if (runWhenReady && document.activeElement === input) run(selected);
                    runWhenReady = false;
                });

                input.addEventListener('input', (event) => {
                    if (!event.isComposing) find();
                });
                input.addEventListener('compositionend', find);
                results.addEventListener('click', (event) => {
                    const item = event.target.closest('[role=option]');
                    if (!item || searching) return;
                    const index = Number(item.dataset.index);
                    select(index);
                    if (rows[index].action) run(index);
                    else input.focus({ preventScroll: true });
                });
                document.addEventListener('keydown', (event) => {
                    if (event.isComposing) return;
                    if (event.key === 'Escape') {
                        event.preventDefault();
                        send('close');
                    } else if (event.target === input && (event.key === 'ArrowDown' || event.key === 'ArrowUp')) {
                        event.preventDefault();
                        if (!searching) select(selected + (event.key === 'ArrowDown' ? 1 : -1));
                    } else if (event.target === input && event.key === 'Enter') {
                        event.preventDefault();
                        if (searching) runWhenReady = true;
                        else run(selected);
                    }
                });
                document.getElementById('close-palette').addEventListener('click', () => send('close'));
                document.getElementById('guide').addEventListener('click', () => send('guide'));
                window.addEventListener('blur', () => send('blur'));
                function signalReady() {
                    requestAnimationFrame(() => requestAnimationFrame(() => send('ready')));
                }
                window.resetWorkflowSearch = (currentRows) => {
                    if (Array.isArray(currentRows)) initialRows = currentRows;
                    input.value = '';
                    render(initialRows, true);
                    input.focus();
                    find();
                    signalReady();
                };
                render(initialRows, true);
                signalReady();
            })();
        )"
        rows := StrReplace(this.RowsJson(this.Commands()), "<", "\u003c")
        return UiWebView.InlineCompletionScript() . StrReplace(script, "__WORKFLOW_DEFAULT_ROWS__", rows)
    }
}
