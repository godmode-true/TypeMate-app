# TypeMate

TypeMate помогает редактировать расшифровки в Windows. Настольное приложение и расширение VS Code подставляют имена участников, вставляют таймкоды из VLC, подсвечивают ошибки и помогают применять частые правки.

## Установка

1. Скачайте и запустите **[TypeMate для Windows 10/11 x64](https://github.com/godmode-true/TypeMate-app/releases/latest/download/TypeMate-Setup-win64.exe)**.
2. Запустите TypeMate и откройте документ в профиле **Transcriber** в VS Code. В этом профиле работает расширение TypeMate.

TypeMate проверяет новые выпуски при запуске и в фоне. Когда появится обновление, нажмите **Обновить до …** в верхней панели любой вкладки или **Обновить** в меню значка TypeMate рядом с часами. [История выпусков](https://github.com/godmode-true/TypeMate-app/releases)

В начале строки клавиши `1`–`9`, `0`, `-` и `=` подставляют имена участников. `Ctrl+Space` вставляет текущий таймкод VLC. Модель Sage для исправлений на русском языке работает локально после загрузки.

## Настройки и данные

TypeMate и расширение обмениваются сообщениями внутри одной учётной записи Windows через `%APPDATA%\TypeMate`. Там же хранятся настройки и пользовательский список имён.

Чтобы перенести личные категории, сокращения и автозамены, нажмите **Загрузить конфиг** в верхней панели и выберите файл `.typemate-config`. TypeMate покажет, сколько новых записей найдёт и где на компьютере уже есть своё правило. Кнопка **Сохранить конфиг** находится на вкладке **Сокращения**.

## Разработка и сборка

Для настольной сборки нужны Windows x64, AutoHotkey v2 x64 и Ahk2Exe. Публичная сборка использует AutoHotkey v2.1-alpha.18. Для тестов и сборки расширения используйте Node.js 24 и Python 3.12. Зависимости Python для тестов указаны в [конфигурации CI](.github/workflows/check.yml).

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\check.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build.ps1 -RestartRunningExe
```

Расширение находится в `vscode-extension/typemate-vscode`. Для обновления в открытом профиле **Transcriber** выполните **Extensions: Install from VSIX…**, выберите `resources/vscode/typemate-vscode.vsix` и нажмите **Restart Extensions** в карточке TypeMate. Активная версия записывается в `%APPDATA%\TypeMate\vscode-extension-active.json`.

Для сборки меню Проводника Windows 11 задайте переменную `TYPEMATE_NATIVE_TOOLS` с путём к каталогу инструментов. В нём должны быть `mingw64\bin\gcc.exe` и каталог `sdk-buildtools` с x64-версиями `MakeAppx.exe` и `signtool.exe`. По умолчанию сборка ищет их в каталоге `tools` внутри репозитория.

Для сборки публичного установщика выполните команду ниже. При первом выпуске добавьте `-InitializeSigningKey`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\pack-release.ps1 -PublicRelease
```

Для каждого нового выпуска повышайте версию в `release-version.txt` и создавайте соответствующий тег `vX.Y.Z`. Прикрепите к черновику релиза все три файла из `dist\release\public-vX.Y.Z`. Опубликуйте выпуск после проверки пакета и установите его как актуальный. Пользователю для первой установки нужен `TypeMate-Setup-win64.exe`.

Подпись манифеста создаётся ключом, защищённым текущей учётной записью Windows. Храните его резервную копию вне репозитория. При утрате ключа пользователям понадобится заново установить сборку с новым доверенным ключом.

Для подготовки публичной копии исходников передайте скрипту новый каталог за пределами репозитория.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\export-public-source.ps1 -Destination (Join-Path $env:TEMP 'TypeMate-public')
```

## Лицензия

Собственный код TypeMate распространяется по [GNU GPL версии 3 или любой более поздней версии](LICENSE), `GPL-3.0-or-later`. Условия распространения сторонних компонентов и словарей приведены в [уведомлениях о лицензиях](docs/THIRD-PARTY-NOTICES.txt).
