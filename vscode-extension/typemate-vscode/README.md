# TypeMate

Private VS Code/Cursor extension for TypeMate.

Current behavior:

- `1`-`9`, `0`, `-`, `=` expand to participant names at the start of an editor line, including after leading spaces.
- `М` expands to `Модератор: `, `Р` expands to `Респондент: ` and `И` expands to `Интервьюер: ` at the start of an editor line, including after leading spaces.
- English `"` quotes in direct speech are replaced with `«` and `»` while typing when the quoted word starts with a Russian letter; inner quotes inside `«…»` stay English.
- With the caret after a speaker label on a line with no dialogue, `Ctrl+Backspace` clears the label and keeps the cursor on that line. If the new turn contains text and repeats the preceding speaker, it removes that new turn and returns to the end of the previous one. Undo restores either edit.
- `Ctrl+Shift+Backspace` clears only the paragraph text after the speaker label. `Ctrl+Shift+Alt+Backspace` deletes the whole paragraph including the label line.
- Adjacent timecodes like `(01:22:56)(01:23:10)` are formatted as `(01:22:56 – 01:23:10)`.
- Away from the start of a line, digits and role letters keep the default VS Code typing behavior. `М`/`Р`/`И` shortcuts only work at line start.
- Hotstrings in the `Имена` category expand to `Имя: ` at the first non-whitespace position of a line and to the bare `Имя` inside text; legacy replacements ending in `:` are normalized automatically.
- Names are read from `%APPDATA%\TypeMate\names.txt` unless `typemate.namesPath` is configured.
- TypeMate installs a lightweight transcription profile tune-up that reduces editor animation, background suggestions, and per-keystroke UI work.
- TypeMate requests VS Code centered editor layout once per workspace when `typemate.centeredLayoutOnStartup` is enabled.
