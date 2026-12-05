# Changelog

All notable changes to TypeMate are documented in this file.

## [0.3.0] - 2026-06-05

### VS Code extension refactor

- Split large `lib/` modules into focused files: subtitles, problems, problem navigation, capitalization, and others.
- Added `extension-module-registry.js` to load extension modules in one ordered list.
- Auto-spread `_private` test exports from the registry instead of a manual export list.
- Thin `extension-bootstrap.js` entry that wires activate/deactivate only.

### Russian quotes

- Instant outer guillemets (`«` / `»`) with deferred inner quote normalization (`„` / `"`).
- Sync keyboard layout cache for instant correction; refresh cache on window focus.
- Close outer guillemet after a balanced inner pair (`«„"»`).
- Restart quote cycle after a closed guillemet and space (no repeated `»` only).
- Typing smoke tests through the document-change handler.

### Fixes

- Delete speaker paragraph (`Ctrl+Shift+Alt+Backspace`) removes only the current line when the cursor is not on a speaker label.
- Outer guillemet closing for phrases like `«Мне кажется"`.

### Tests and tooling

- 227 automated checks in `scripts/check.ps1`.
- Extended `scripts/audit-extension-refactor.mjs` smoke coverage for quotes.
