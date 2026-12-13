class DashboardQuickStart {
    static Html() {
        return "
        (
            <section class='quick-start-overview' aria-labelledby='quickStartContents'>
                <div>
                    <h2 id='quickStartContents'>От записи до готового текста</h2>
                    <p>Для первой расшифровки подойдёт минутный фрагмент интервью.</p>
                </div>
                <ol class='quick-start-contents'>
                    <li><a href='#quickStartRecording' data-help-panel='quickStartPanel' data-help-target='quickStartRecording'>Подготовьте запись</a></li>
                    <li><a href='#quickStartVlc' data-help-panel='quickStartPanel' data-help-target='quickStartVlc'>Управляйте VLC из редактора</a></li>
                    <li><a href='#quickStartSpeakers' data-help-panel='quickStartPanel' data-help-target='quickStartSpeakers'>Разметьте участников</a></li>
                    <li><a href='#quickStartTyping' data-help-panel='quickStartPanel' data-help-target='quickStartTyping'>Ускорьте набор текста</a></li>
                    <li><a href='#quickStartReview' data-help-panel='quickStartPanel' data-help-target='quickStartReview'>Вычитайте и сохраните текст</a></li>
                    <li><a href='#quickStartMedia' data-help-panel='quickStartPanel' data-help-target='quickStartMedia'>Подготовьте медиа</a></li>
                    <li><a href='#quickStartSetup' data-help-panel='quickStartPanel' data-help-target='quickStartSetup'>Настройте рабочее место</a></li>
                </ol>
                <p class='quick-start-note'>В примерах указаны сочетания по умолчанию. Свои сочетания можно посмотреть в разделе <a href='#hotkeysPanel' data-help-panel='hotkeysPanel'>«Горячие клавиши»</a>.</p>
            </section>

            <article class='quick-start-course' aria-label='Вводный курс TypeMate'>
                <section class='quick-start-chapter' id='quickStartRecording' aria-labelledby='quickStartRecordingTitle'>
                    <h2 id='quickStartRecordingTitle'>Подготовьте запись</h2>
                    <div class='quick-start-body'>
                        <div class='quick-start-prose'>
                            <p>Откройте <a href='#dependenciesPanel' data-help-panel='dependenciesPanel'>«Компоненты»</a> и проверьте готовность VLC, VS Code, распознавания речи и модели Whisper. Модель скачивается при первой настройке. После загрузки распознавание работает на вашем компьютере.</p>
                            <p>На вкладке <a href='#jobPanel' data-help-panel='jobPanel'>«Записи»</a> нажмите «Добавить медиа» и выберите аудио или видео. Тот же путь есть в Проводнике в меню TypeMate → «Расшифровать через ИИ». Если открылась форма, укажите тему беседы и продолжите. Ход обработки виден в карточке записи.</p>
                            <p>Нажмите <strong>«Продолжить расшифровку»</strong> в карточке записи. TypeMate откроет рабочий TXT в VS Code и поставит VLC на паузу в сохранённом месте. Автосубтитры служат источником подсказок. Чтобы открыть только текст, выберите «Открыть рабочий TXT» в меню «…».</p>
                            <p><a href='#helpFirstRecording' data-help-panel='helpPanel' data-help-target='helpFirstRecording'>Первая расшифровка по шагам</a></p>
                        </div>
                        <aside class='quick-start-example' aria-label='Пример добавления записи'>
                            <h3>Попробуйте</h3>
                            <p>Возьмите минутный отрывок интервью. После обработки откройте рабочий TXT и послушайте первую реплику.</p>
                            <p>Если есть запись с готовым SRT, положите его рядом с исходником под тем же именем. TypeMate подхватит субтитры при добавлении.</p>
                        </aside>
                    </div>
                </section>

                <section class='quick-start-chapter' id='quickStartVlc' aria-labelledby='quickStartVlcTitle'>
                    <h2 id='quickStartVlcTitle'>Управляйте VLC из редактора</h2>
                    <div class='quick-start-body'>
                        <div class='quick-start-prose'>
                            <p>Оставьте курсор в рабочем TXT. <kbd>Caps Lock</kbd> ставит запись на паузу и возобновляет её. <kbd>Alt</kbd> + <kbd>←</kbd> или <kbd>→</kbd> перематывают VLC короткими шагами, пока фокус остаётся в редакторе.</p>
                            <p><kbd>Ctrl</kbd> + <kbd>Пробел</kbd> вставляет таймкод. Внутри реплики он отмечает неразборчивый фрагмент. В начале строки можно отметить отрезок записи и вписать описание действия. Если выделить в TXT фразу, которую TypeMate находит в субтитрах, в строке состояния появится переход к этому месту.</p>
                            <p>Позиция сохраняется для каждой записи. При необходимости отрегулируйте размер окна и отмотку при паузе в <a href='#settingsVlcSection' data-help-panel='settingsPanel' data-help-target='settingsVlcSection'>настройках VLC</a>.</p>
                            <p><a href='#helpPlayback' data-help-panel='helpPanel' data-help-target='helpPlayback'>Перемотка, таймкоды и интервалы</a></p>
                        </div>
                        <aside class='quick-start-example' aria-label='Пример перехода в VLC'>
                            <h3>Последние 10 минут</h3>
                            <p>Нажмите <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>J</kbd>, введите <code>10</code> и нажмите <kbd>Enter</kbd>. VLC перейдёт к месту, от которого до конца останется 10 минут.</p>
                            <pre aria-label='Метка неразборчивого места'>(НРЗБ 00:05:36)</pre>
                        </aside>
                    </div>
                </section>

                <section class='quick-start-chapter' id='quickStartSpeakers' aria-labelledby='quickStartSpeakersTitle'>
                    <h2 id='quickStartSpeakersTitle'>Разметьте участников</h2>
                    <div class='quick-start-body'>
                        <div class='quick-start-prose'>
                            <p>На вкладке <a href='#namesPanel' data-help-panel='namesPanel'>«Имена участников»</a> назначьте имена нужным позициям. В начале строки VS Code клавиша позиции вставляет метку говорящего. В середине строки цифры печатаются как обычно.</p>
                            <p>Словарь имён пополняется при назначении участников. При открытии новой расшифровки TypeMate предложит оставить или сбросить назначения. Из истории можно восстановить прежний состав или сохранить его в TXT.</p>
                            <p>При наборе TypeMate по умолчанию подсказывает имена участников, назначенные сейчас. Подсказки из всего словаря можно включить в <a href='#settingsParticipantNames' data-help-panel='vscodePanel' data-help-target='settingsParticipantNames'>настройках имён в редакторе</a>.</p>
                            <p><a href='#helpSpeakers' data-help-panel='helpPanel' data-help-target='helpSpeakers'>Назначение имён и работа со словарём</a></p>
                        </div>
                        <aside class='quick-start-example' aria-label='Пример разметки реплики'>
                            <h3>Одна реплика</h3>
                            <p>Назначьте Малику на позицию <kbd>1</kbd>. В начале новой строки нажмите <kbd>1</kbd> и напечатайте реплику.</p>
                            <pre>Малика: Давайте начнём.</pre>
                        </aside>
                    </div>
                </section>

                <section class='quick-start-chapter' id='quickStartTyping' aria-labelledby='quickStartTypingTitle'>
                    <h2 id='quickStartTypingTitle'>Ускорьте набор текста</h2>
                    <div class='quick-start-body'>
                        <div class='quick-start-prose'>
                            <p>Начните печатать реплику. Если TypeMate нашёл продолжение в записи, оно появится серым текстом. <kbd>Tab</kbd> принимает видимую подсказку. Можно продолжить набор своими словами.</p>
                            <p>Для повторяющихся фраз заведите <a href='#hotstringsPanel' data-help-panel='hotstringsPanel'>сокращения</a>. <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>S</kbd> открывает форму из редактора. Введите ярлык и нужную фразу. TypeMate сохранит их в «Прочее». В редакторе введите ярлык и нажмите пробел или Enter.</p>
                            <p>После пробела или Enter TypeMate исправляет слова в обе стороны. Например, <code>ghbdtn</code> → <code>привет</code> и <code>зщцук гз</code> → <code>power up</code>. Два быстрых пробела после слова ставят запятую и оставляют пробел. Кавычки, тире и регистр настраиваются во вкладке <a href='#vscodePanel' data-help-panel='vscodePanel'>«Настройки VS Code»</a>.</p>
                            <p><a href='#helpTyping' data-help-panel='helpPanel' data-help-target='helpTyping'>Подсказки, знаки и сочетания при наборе</a></p>
                        </div>
                        <aside class='quick-start-example' aria-label='Пример сокращения'>
                            <h3>Фраза в несколько клавиш</h3>
                            <p>Создайте сокращение для фразы, которую вы часто вставляете. Попробуйте эту пару в черновике.</p>
                            <pre>прзап → Продолжим запись.</pre>
                        </aside>
                    </div>
                </section>

                <section class='quick-start-chapter' id='quickStartReview' aria-labelledby='quickStartReviewTitle'>
                    <h2 id='quickStartReviewTitle'>Вычитайте и сохраните текст</h2>
                    <div class='quick-start-body'>
                        <div class='quick-start-prose'>
                            <p>Русский спеллер подчёркивает возможные опечатки во время набора. Нажмите <kbd>правый Shift</kbd> рядом с ошибкой. Если вариантов несколько, выберите нужный стрелками и подтвердите той же клавишей. Знакомое имя или термин можно добавить в словарь.</p>
                            <p>Для финальной вычитки нажмите счётчик внизу, чтобы открыть замечание с указанным номером. Стрелка слева возвращает к предыдущему замечанию. Команда «TypeMate: Действия вычитки» позволяет продолжить с сохранённого места или начать с первого. Предлагаемая замена применяется на месте. «В словарь» запоминает слово и открывает следующее замечание. Повторный клик по счётчику скрывает текущее замечание и его точные повторы в этом файле. Сразу после пропуска <kbd>Ctrl</kbd> + <kbd>Z</kbd> вернёт их.</p>
                            <p>При регулярной опечатке выберите «Всегда исправлять на…». Правило применяется при следующем наборе. В разделе <a href='#settingsSpellingReplacements' data-help-panel='vscodePanel' data-help-target='settingsSpellingReplacements'>«Личные автозамены»</a> можно просмотреть, изменить или удалить сохранённую пару.</p>
                            <p>Перед отправкой TXT откройте меню «Вычитка текста» по значку списка и выберите «Проверка перед сдачей…». Для дополнительной вычитки нажмите «ИИ-проверка» в строке состояния VS Code. Просмотрите замечания и примите подходящие. <a href='#jobTranscriptRulesSection' data-help-panel='jobPanel' data-help-target='jobTranscriptRulesSection'>Правила автосубтитров</a> отдельно помогают подготовить подсказки из записи, например расставляют запятые в однозначных конструкциях.</p>
                            <p>Готовый TXT сохраните через «Файл → Сохранить как…» в папку проекта. Для DOCX нажмите «В Word» внизу окна. Посмотрите <a href='#helpWord' data-help-panel='helpPanel' data-help-target='helpWord'>требования к шаблону</a>. Если нужен исходный материал с субтитрами, в меню карточки записи есть «Копировать запись и SRT на рабочий стол».</p>
                            <p><a href='#helpTyping' data-help-panel='helpPanel' data-help-target='helpTyping'>Работа с замечаниями в VS Code</a></p>
                        </div>
                        <aside class='quick-start-example' aria-label='Пример вычитки'>
                            <h3>Запомните частую опечатку</h3>
                            <p>Наберите <code>Нте</code>, поставьте пробел и вызовите варианты исправления. Для разовой правки выберите «Нет». Если ошибка повторяется, попробуйте «Всегда исправлять на „Нет“».</p>
                            <pre>Нте → Нет</pre>
                        </aside>
                    </div>
                </section>

                <section class='quick-start-chapter' id='quickStartMedia' aria-labelledby='quickStartMediaTitle'>
                    <h2 id='quickStartMediaTitle'>Подготовьте медиа</h2>
                    <div class='quick-start-body'>
                        <div class='quick-start-prose'>
                            <p>В разделе <a href='#mediaPanel' data-help-panel='mediaPanel'>«Очистка звука»</a> можно убрать фоновый шум из аудио или видео. Для шумных записей очистку можно включить и перед распознаванием. Дождитесь окончания подготовки в карточке состояния.</p>
                            <p>Из аудио можно сделать MP4 с чёрным экраном, чтобы слушать в VLC и видеть субтитры. Если большое видео тяжело перематывать, используйте «Облегчить видео для VLC».</p>
                            <p>Для отправки большой записи в Проводнике используйте TypeMate → «Сжать для Telegram (до 2 ГБ)». Программа сначала пробует сохранить исходные дорожки. Если под лимит они не помещаются, готовит перекодированную копию.</p>
                            <p><a href='#helpMedia' data-help-panel='helpPanel' data-help-target='helpMedia'>Инструменты обработки и папки с результатами</a></p>
                        </div>
                        <aside class='quick-start-example' aria-label='Пример выбора обработки'>
                            <h3>Пример</h3>
                            <p>В интервью слышен гул вентилятора. Очистите небольшой файл, прослушайте готовую копию и сравните, насколько разборчивее стала речь.</p>
                        </aside>
                    </div>
                </section>

                <section class='quick-start-chapter' id='quickStartSetup' aria-labelledby='quickStartSetupTitle'>
                    <h2 id='quickStartSetupTitle'>Настройте рабочее место</h2>
                    <div class='quick-start-body'>
                        <div class='quick-start-prose'>
                            <p><kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>Пробел</kbd> открывает быстрый поиск из любого окна. Он понимает названия действий, имена, сокращения и обычные запросы вроде «как перемотать». Стрелки выбирают строку, <kbd>Enter</kbd> открывает её.</p>
                            <p>В <a href='#hotkeysPanel' data-help-panel='hotkeysPanel'>«Горячих клавишах»</a> можно переназначить команды TypeMate. В <a href='#settingsPanel' data-help-panel='settingsPanel'>«Настройках»</a> находятся автозапуск, уведомления, наблюдение за папкой и поведение окна VLC. Категории сокращений, которые пока не нужны, можно убрать в <a href='#archivePanel' data-help-panel='archivePanel'>архив</a> и вернуть позже.</p>
                            <p>Если подсказки из записи пропали, проверьте, что одна и та же запись открыта в VLC и выбрана в TypeMate. Для сбоев загрузки и распознавания откройте <a href='#helpTroubleshooting' data-help-panel='helpPanel' data-help-target='helpTroubleshooting'>помощь по частым проблемам</a>.</p>
                        </div>
                        <aside class='quick-start-example' aria-label='Пример быстрого поиска'>
                            <h3>Найдите нужное действие</h3>
                            <p>Откройте быстрый поиск и введите «правила автосубтитров». Так можно попасть сразу в нужный блок, даже если вы не помните, на какой он вкладке.</p>
                        </aside>
                    </div>
                </section>
            </article>
            <footer class='quick-start-footer'>
                <a href='#quickStartTop' data-help-panel='quickStartPanel' data-help-target='quickStartTop'>К началу курса</a>
                <a href='#helpPanel' data-help-panel='helpPanel'>Подробная справка</a>
            </footer>
        )"
    }
}
