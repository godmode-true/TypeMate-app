const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const vm = require("node:vm");
const { spawnSync } = require("node:child_process");

const repoRoot = path.resolve(__dirname, "..");
const includesDir = path.join(repoRoot, "includes");
const fixturesDir = path.join(__dirname, "fixtures");

const dashboardCssModules = [
  "dashboard_app_css_primitives.ahk",
  "dashboard_app_css_layout.ahk",
  "dashboard_app_css_hotstrings.ahk",
  "dashboard_app_css_settings.ahk",
  "dashboard_app_css_names.ahk",
  "dashboard_app_css_jobs.ahk",
  "dashboard_app_css_help.ahk",
  "dashboard_app_css_components.ahk",
  "dashboard_app_css_modals.ahk",
  "dashboard_app_css_hotkeys.ahk",
  "dashboard_app_css_controls.ahk",
  "dashboard_app_css_typography.ahk",
  "dashboard_app_css_alignment.ahk",
  "dashboard_app_css_motion.ahk",
  "dashboard_app_css_responsive.ahk",
];

const uiWebViewCssMethods = [
  "DesignTokensCss",
  "BaseDocumentCss",
  "ButtonComponentsCss",
  "SelectButtonCss",
  "SelectLayerCss",
];

function extractAhkCssPart(source, methodName) {
  const marker = `static ${methodName}()`;
  const start = source.indexOf(marker);
  assert.ok(start >= 0, `Missing ${methodName}()`);
  const returnStart = source.indexOf('return "', start);
  assert.ok(returnStart >= 0, `Missing return string in ${methodName}()`);
  const openParen = source.indexOf("(", returnStart);
  const closeParen = source.indexOf(')"', openParen);
  assert.ok(closeParen > openParen, `Missing closing continuation in ${methodName}()`);
  return source.slice(openParen + 1, closeParen);
}

function readDashboardCss() {
  const uiSource = fs.readFileSync(path.join(includesDir, "ui_webview.ahk"), "utf8");
  const foundation = uiWebViewCssMethods.map((name) => extractAhkCssPart(uiSource, name)).join("\n");
  const dashboard = dashboardCssModules
    .map((name) => {
      const source = fs.readFileSync(path.join(includesDir, name), "utf8");
      return extractAhkCssPart(source, "Part");
    })
    .join("\n");
  return `${foundation}\n${dashboard}`;
}

test("dashboard search covers the navigation and recognizes localized key combinations", () => {
  const readPart = (name) => extractAhkCssPart(fs.readFileSync(path.join(includesDir, name), "utf8"), "Part");
  const context = { document: { getElementById: () => null } };
  const source = [
    readPart("dashboard_script_section_search.ahk"),
    readPart("dashboard_script_hotkeys.ahk"),
    "({ sections: dashboardSearchSections.map((section) => section.id), matches: hotkeySearchMatches, normalize: normalizeDashboardSearch });",
  ].join("\n");
  const { sections, matches, normalize } = vm.runInNewContext(source, context);
  const shell = fs.readFileSync(path.join(includesDir, "dashboard_shell.ahk"), "utf8");
  const panels = Array.from(shell.matchAll(/class='tab[^']*'[^>]*\bdata-panel='([^']+)'/gu), (match) => match[1]);
  assert.deepEqual(Array.from(sections).sort(), panels.sort());

  function row(title, ...keys) {
    return {
      textContent: title,
      dataset: {},
      querySelectorAll: () => keys.map((textContent) => ({ textContent })),
      closest: () => null,
    };
  }
  const timecode = row("Вставить таймкод VLC", "Ctrl+Space");
  const skip = row("Пропустить подсказанное слово", "Ctrl+Shift+Space");
  const rewind = row("Перемотать VLC назад", "Shift+CapsLock");

  assert.equal(matches(timecode, normalize("Ctrl + Пробел")), true);
  assert.equal(matches(skip, normalize("Ctrl + Пробел")), false);
  assert.equal(matches(skip, normalize("Ctrl Shift Пробел")), true);
  assert.equal(matches(rewind, normalize("Shift + Caps Lock")), true);
  assert.equal(matches(rewind, normalize("назад перемотать")), true);
});

test("quick start links refer to real panels and anchors", () => {
  const read = (name) => fs.readFileSync(path.join(includesDir, name), "utf8");
  const shell = read("dashboard_shell.ahk");
  const guide = read("dashboard_quick_start.ahk");
  const panels = read("dashboard_panels.ahk");
  const panelIds = new Set(Array.from(shell.matchAll(/class='tab[^']*'[^>]*\bdata-panel='([^']+)'/gu), (match) => match[1]));
  const anchorIds = new Set([
    ...Array.from((shell + guide + panels).matchAll(/\bid='([^']+)'/gu), (match) => match[1]),
    ...Array.from(panels.matchAll(/SettingsCollapsibleGroupOpen\("[^"]+",\s*(?:true|false),\s*"([^"]+)"/gu), (match) => match[1]),
  ]);

  const links = Array.from(guide.matchAll(/<a href='#([^']+)' data-help-panel='([^']+)'(?: data-help-target='([^']+)')?/gu));
  assert.ok(links.some(([, , panel]) => panel === "helpPanel"), "the course links to detailed help");
  for (const [, fragment, panel, target] of links) {
    assert.ok(panelIds.has(panel), `Unknown dashboard panel ${panel}`);
    assert.equal(fragment, target || panel);
    assert.ok(anchorIds.has(fragment), `Unknown dashboard anchor ${fragment}`);
  }
});

const toolbarSelectors = [
  ".panel-toolbar",
  ".hotkeys-toolbar",
  ".hotstring-toolbar",
  ".text-file-toolbar",
];

const centeredControlSelectors = [
  ".primary-button",
  ".secondary-button",
  ".topic-action",
  ".hotkey-reset",
  ".hotkey-capture",
  ".feature-control",
  ".dashboard-select-button",
  ".icon-button",
  ".status",
  ".tab",
];

const auditSections = [
  {
    id: "hotkeys-toolbar",
    title: "Панель поиска горячих клавиш",
    html: `
      <div class="panel-toolbar hotkeys-toolbar">
        <label class="hotkey-search field-as-placeholder">
          <span class="visually-hidden">Поиск команд</span>
          <input type="search" placeholder="Название команды или сочетание клавиш" value="">
        </label>
        <button class="secondary-button" type="button">Сбросить все</button>
      </div>`,
  },
  {
    id: "topic-row",
    title: "Карточка категории",
    html: `
      <article class="topic-row ui-card ui-card--raised is-active">
        <div class="topic-toggle">
          <span class="topic-body">
            <span class="topic-title-line"><span class="topic-title">Авто</span></span>
            <span class="topic-meta-line"><span class="topic-count">156 сокращений</span></span>
            <span class="topic-description">Марки авто, модели, дилеры.</span>
          </span>
        </div>
        <div class="topic-actions">
          <button class="topic-action topic-manage" type="button">Открыть список</button>
          <button class="topic-action topic-archive secondary-button" type="button" aria-label="Архив"></button>
        </div>
      </article>`,
  },
  {
    id: "page-actions",
    title: "Заголовок страницы и статус",
    html: `
      <header class="page-header">
        <div class="page-heading">
          <div class="page-title-row">
            <h1>Команды и клавиши</h1>
          </div>
          <p>Поиск команд и настройка сочетаний клавиш.</p>
        </div>
        <div class="page-actions">
          <div class="status">12 команд</div>
          <button class="secondary-button" type="button" data-quick-key="q"><span class="quick-key-badge">Q</span><span class="control-label">Действие</span></button>
        </div>
      </header>`,
  },
  {
    id: "settings-row",
    title: "Строка настроек",
    html: `
      <div class="settings-row settings-row--control ui-card">
        <div class="setting-body">
          <div class="setting-title">Автозапуск</div>
          <div class="setting-description">Запускать TypeMate вместе с Windows.</div>
        </div>
        <label class="feature-control">
          <span class="feature-state is-on">Включено</span>
          <span class="feature-switch">
            <input class="feature-toggle" type="checkbox" checked>
            <span class="feature-switch-track"><span class="feature-switch-thumb"></span></span>
          </span>
        </label>
      </div>`,
  },
  {
    id: "hotkey-row",
    title: "Строка горячей клавиши",
    html: `
      <div class="hotkey-row ui-card">
        <div class="hotkey-copy">
          <div class="hotkey-title">Открыть дашборд</div>
          <div class="hotkey-description">Показать панель управления TypeMate.</div>
        </div>
        <div class="hotkey-controls">
          <span class="hotkey-context">Глобально</span>
          <button class="hotkey-capture" type="button"><kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>D</kbd></button>
          <button class="hotkey-reset secondary-button" type="button">Сбросить</button>
        </div>
      </div>`,
  },
  {
    id: "buttons",
    title: "Кнопки",
    html: `
      <div class="action-bar">
        <button class="primary-button" type="button">Основная</button>
        <button class="secondary-button" type="button">Вторичная</button>
        <button class="hotstring-action" type="button"><span class="control-label">Изменить</span></button>
        <button class="hotstring-action danger-button is-delete-action" type="button"><span class="control-label">Удалить</span></button>
        <button class="icon-button" type="button" aria-label="Закрыть"></button>
      </div>`,
  },
  {
    id: "chips",
    title: "Чипы и бейджи",
    html: `
      <div class="action-bar">
        <span class="status-chip status">Статус</span>
        <span class="setting-state">Включено</span>
        <span class="quick-key-badge">Q</span>
      </div>`,
  },
  {
    id: "transcript-autocorrect-matrix",
    title: "Редактор словоформ автозамены",
    html: `
      <div class="transcript-autocorrect-group-items">
        <div class="transcript-autocorrect-matrix" role="table" aria-label="Словоформы автозамены">
          <div class="transcript-autocorrect-matrix-head" role="row">
            <span class="transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-variants-heading" role="columnheader">Искать</span>
            <span class="transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-correct-heading" role="columnheader">Заменять на</span>
            <span class="transcript-autocorrect-matrix-heading transcript-autocorrect-matrix-settings-heading" role="columnheader">Условия</span>
          </div>
          <div class="transcript-autocorrect-matrix-body" role="rowgroup">
            <div class="transcript-autocorrect-matrix-row" role="row">
              <div class="transcript-autocorrect-matrix-variants-cell" role="cell">
                <span class="transcript-autocorrect-matrix-cell-label">Искать</span>
                <div class="transcript-autocorrect-matrix-variants">
                  <article class="transcript-autocorrect-item transcript-autocorrect-matrix-item">
                    <input class="transcript-autocorrect-source-input" value="ахтавигин" aria-label="Искать">
                    <button class="transcript-autocorrect-delete" type="button" aria-label="Удалить вариант">×</button>
                  </article>
                  <article class="transcript-autocorrect-item transcript-autocorrect-matrix-item">
                    <input class="transcript-autocorrect-source-input" value="актовигин" aria-label="Искать">
                    <button class="transcript-autocorrect-delete" type="button" aria-label="Удалить вариант">×</button>
                  </article>
                </div>
              </div>
              <div class="transcript-autocorrect-matrix-correct-cell" role="cell">
                <span class="transcript-autocorrect-matrix-cell-label">Заменять на</span>
                <input class="transcript-autocorrect-matrix-replacement-input" value="«Актовегин»" aria-label="Заменять на">
                <button class="primary-button transcript-autocorrect-matrix-save" type="button" disabled>Сохранить</button>
              </div>
              <div class="transcript-autocorrect-matrix-settings-cell" role="cell">
                <span class="transcript-autocorrect-matrix-cell-label">Условия</span>
                <div class="transcript-autocorrect-matrix-settings">
                  <span class="transcript-autocorrect-options" role="group" aria-label="Режим автоправки">
                    <button class="transcript-autocorrect-option" type="button">Aa</button>
                    <button class="transcript-autocorrect-option is-active" type="button">ab</button>
                    <button class="transcript-autocorrect-option" type="button">.*</button>
                    <button class="transcript-autocorrect-option is-active" type="button">A=a</button>
                    <button class="transcript-autocorrect-option" type="button">аА</button>
                  </span>
                </div>
              </div>
            </div>
            <div class="transcript-autocorrect-matrix-row is-dirty" role="row">
              <div class="transcript-autocorrect-matrix-variants-cell" role="cell">
                <span class="transcript-autocorrect-matrix-cell-label">Искать</span>
                <div class="transcript-autocorrect-matrix-variants">
                  <article class="transcript-autocorrect-item transcript-autocorrect-matrix-item">
                    <input class="transcript-autocorrect-source-input" value="ахтавигина" aria-label="Искать">
                    <button class="transcript-autocorrect-delete" type="button" aria-label="Удалить вариант">×</button>
                  </article>
                </div>
              </div>
              <div class="transcript-autocorrect-matrix-correct-cell" role="cell">
                <span class="transcript-autocorrect-matrix-cell-label">Заменять на</span>
                <input class="transcript-autocorrect-matrix-replacement-input" value="«Актовегина»" aria-label="Заменять на">
                <button class="primary-button transcript-autocorrect-matrix-save" type="button">Сохранить</button>
              </div>
              <div class="transcript-autocorrect-matrix-settings-cell" role="cell">
                <span class="transcript-autocorrect-matrix-cell-label">Условия</span>
                <div class="transcript-autocorrect-matrix-settings">
                  <span class="transcript-autocorrect-options" role="group" aria-label="Режим автоправки">
                    <button class="transcript-autocorrect-option" type="button">Aa</button>
                    <button class="transcript-autocorrect-option is-active" type="button">ab</button>
                    <button class="transcript-autocorrect-option" type="button">.*</button>
                    <button class="transcript-autocorrect-option is-active" type="button">A=a</button>
                    <button class="transcript-autocorrect-option" type="button">аА</button>
                  </span>
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>`,
  },
  {
    id: "hotstring-toolbar",
    title: "Тулбар модального окна сокращений",
    html: `
      <div class="hotstring-toolbar">
        <label class="hotstring-search field-as-placeholder">
          <span class="visually-hidden">Поиск</span>
          <input type="search" placeholder="Поиск по сокращениям" value="">
        </label>
        <button class="secondary-button" type="button">Добавить</button>
      </div>`,
  },
  {
    id: "shared-select",
    title: "Общий выпадающий список",
    html: `
      <div class="audit-select-stage">
        <button class="dashboard-select-button is-open" type="button" aria-haspopup="listbox" aria-expanded="true">
          <span class="dashboard-select-button-label">Категория</span>
        </button>
        <div class="dashboard-select-layer is-open" role="listbox">
          <button class="dashboard-select-option is-selected is-active" type="button" role="option" aria-selected="true">Категория</button>
          <button class="dashboard-select-option" type="button" role="option" aria-selected="false">Авто</button>
          <button class="dashboard-select-option" type="button" role="option" aria-selected="false">Банки</button>
          <button class="dashboard-select-option" type="button" role="option" aria-selected="false">Еда и напитки</button>
          <button class="dashboard-select-option" type="button" role="option" aria-selected="false">Имена</button>
        </div>
      </div>`,
  },
];

function cssBlockIncludes(css, selector, requiredTokens) {
  const escaped = selector.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const pattern = new RegExp(`(?:^|[\\n{,])\\s*${escaped}\\s*\\{`, "mu");
  const match = css.match(pattern);
  assert.ok(match, `Missing CSS block for ${selector}`);
  const blockStart = match.index + match[0].length - 1;
  const blockEnd = css.indexOf("}", blockStart);
  const block = css.slice(blockStart, blockEnd + 1);
  for (const token of requiredTokens) {
    assert.match(block, token, `${selector} must include ${token}`);
  }
  return block;
}

test("dashboard CSS forbids toolbar bottom alignment and block-end padding hacks", () => {
  const css = readDashboardCss();

  assert.doesNotMatch(css, /\.hotkeys-toolbar[\s\S]{0,220}align-self:\s*end/u);
  assert.doesNotMatch(css, /padding-block:\s*0\s+var\(--control-pad-block-end\)/u);
  assert.match(css, /display:\s*inline-flex[\s\S]{0,120}align-items:\s*center/u);

  for (const selector of toolbarSelectors) {
    assert.match(css, new RegExp(`${selector.replace(".", "\\.")}[\\s\\S]{0,260}align-items:\\s*center`, "u"));
  }

  const alignmentCss = extractAhkCssPart(
    fs.readFileSync(path.join(includesDir, "dashboard_app_css_alignment.ahk"), "utf8"),
    "Part",
  );
  assert.match(alignmentCss, /\.hotkeys-toolbar \.secondary-button/u);
  assert.match(alignmentCss, /height:\s*var\(--control-height\)/u);
  assert.match(alignmentCss, /align-self:\s*center/u);

  assert.match(alignmentCss, /padding-block:\s*calc\(\(var\(--search-height\) - 14px\) \/ 2\)/u);
  cssBlockIncludes(css, ".visually-hidden", [/clip-path:\s*inset\(50%\)/u]);
  assert.doesNotMatch(css, /\.field-as-placeholder\s*>\s*span\s*\{/u);
});

test("dashboard typography module defines semantic type hierarchy", () => {
  const css = readDashboardCss();
  const typographyCss = extractAhkCssPart(
    fs.readFileSync(path.join(includesDir, "dashboard_app_css_typography.ahk"), "utf8"),
    "Part",
  );

  assert.match(css, /--text-page-title:/u);
  assert.match(css, /--text-body:/u);
  assert.match(typographyCss, /font-size:\s*var\(--text-page-title\)/u);
  assert.match(typographyCss, /\.topic-title,/u);
  assert.match(typographyCss, /font-size:\s*var\(--text-title-sm\)/u);
  assert.match(typographyCss, /\.topic-description,/u);
  assert.match(typographyCss, /font-size:\s*var\(--text-body-secondary\)/u);
  assert.match(typographyCss, /\.topic-count,/u);
  assert.match(typographyCss, /font-size:\s*var\(--text-caption\)/u);
});

test("dashboard alignment module centers interactive controls", () => {
  const css = readDashboardCss();

  for (const selector of centeredControlSelectors) {
    const index = css.indexOf(selector);
    assert.ok(index >= 0, `Missing selector ${selector}`);
  }

  const alignmentCss = extractAhkCssPart(
    fs.readFileSync(path.join(includesDir, "dashboard_app_css_alignment.ahk"), "utf8"),
    "Part",
  );
  assert.match(alignmentCss, /\.primary-button[\s\S]{0,420}line-height:\s*var\(--control-text-line\)/u);
  assert.match(alignmentCss, /\.control-label \{[\s\S]{0,320}translateY\(var\(--control-text-shift\)\)/u);
  assert.match(alignmentCss, /button\[data-quick-key\][\s\S]{0,240}line-height:\s*1/u);
  cssBlockIncludes(css, ".dashboard-select-button", [/padding-block:\s*0/u]);
  cssBlockIncludes(css, ".dashboard-select-layer.is-open", [/align-content:\s*start/u]);
  cssBlockIncludes(css, ".topic-row", [/align-items:\s*center/u]);
  cssBlockIncludes(css, ".hotkey-row", [/align-items:\s*center/u]);
});

test("dashboard delete buttons use one optical centering label", () => {
  const alignmentCss = extractAhkCssPart(
    fs.readFileSync(path.join(includesDir, "dashboard_app_css_alignment.ahk"), "utf8"),
    "Part",
  );
  const shellScript = fs.readFileSync(path.join(includesDir, "dashboard_script_shell.ahk"), "utf8");

  assert.match(alignmentCss, /--delete-control-text-shift:\s*-0\.06em/u);
  assert.match(
    alignmentCss,
    /button\.is-delete-action \.control-label[\s\S]{0,180}translateY\(var\(--delete-control-text-shift\)\)/u,
  );
  assert.doesNotMatch(shellScript, /element\.classList\.contains\('hotstring-action'\)/u);
  assert.match(shellScript, /classList\.toggle\('is-delete-action',\s*\/\^Удалить/u);
});

test("dashboard title row centers status badge with page title", () => {
  const alignmentCss = extractAhkCssPart(
    fs.readFileSync(path.join(includesDir, "dashboard_app_css_alignment.ahk"), "utf8"),
    "Part",
  );

  assert.match(alignmentCss, /\.page-title-line,\s*\n\s*\.modal-title-line\s*\{[\s\S]*?display:\s*flex[\s\S]*?align-items:\s*center/u);
  assert.match(alignmentCss, /\.page-title-line > h1[\s\S]{0,240}line-height:\s*1/u);
  assert.match(alignmentCss, /\.page-title-line > \.section-message\.settings-message:not\(:empty\)[\s\S]*?align-self:\s*center/u);
});

test("autocorrect matrix variants fill their row without clipping the input width", () => {
  const css = readDashboardCss();

  cssBlockIncludes(css, ".transcript-autocorrect-matrix-variants", [
    /display:\s*grid/u,
    /grid-template-columns:\s*repeat\(/u,
    /auto-fit/u,
    /minmax\(min\(100%,\s*var\(--variant-min-width\)\),\s*1fr\)/u,
    /width:\s*100%/u,
  ]);
  cssBlockIncludes(css, ".transcript-autocorrect-group-items .transcript-autocorrect-matrix-item", [
    /width:\s*100%/u,
    /max-width:\s*none/u,
    /min-width:\s*0/u,
  ]);
  cssBlockIncludes(css, ".transcript-autocorrect-matrix-item .transcript-autocorrect-source-input", [
    /display:\s*block/u,
    /width:\s*100%/u,
    /max-width:\s*none/u,
  ]);
});

test("quick search finds saved names and abbreviations and opens their destinations", {
  skip: process.platform !== "win32" || !fs.existsSync(path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey/v2/AutoHotkey64.exe")),
}, () => {
  const ahkExe = path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey/v2/AutoHotkey64.exe");
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-quick-search-"));
  const script = path.join(scratch, "review.ahk");
  const source = path.join(includesDir, "workflow_search.ahk");
  const hotstrings = path.join(scratch, "includes", "hotstrings");
  fs.mkdirSync(hotstrings, { recursive: true });
  fs.writeFileSync(path.join(hotstrings, "cars.ahk"), "::сп::Spotify\n", "utf8");
  fs.writeFileSync(script, `#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${source}
#Include ${path.join(includesDir, "hotstring_editor.ahk")}
#Include ${path.join(includesDir, "hotstring_runtime.ahk")}

class AppPaths {
    static UserDataFile(name) => A_ScriptDir "\\data\\" name
    static HotstringsCatalogPath() => this.UserDataFile("hotstrings_catalog.txt")
}

class HotstringSettings {
    static initialized := true
    static categories := [
        {id: "cars", name: "Авто", description: "Марки авто и модели"},
        {id: "rare", name: "Северный маяк", description: "Пользовательская категория"}
    ]
    static IsEnabled(id) => id = "cars"
    static IsFeatureEnabled() => true
    static IsUserCategory(id) => false
    static DefaultCategoryId() => "typemate_misc"
}

class NamesManager {
    static CollectionEntries() => [{name: "Александр"}, {name: "Александра"}]
    static Entries() => [{name: "Респондент 1", isCustom: false, index: 1}, {name: "Есемжан", isCustom: true, index: 2}]
    static IsFeatureEnabled() => true
}

class HotkeySettings {
    static Binding(id) => Map("openHotstringCreateDialog", "^!s", "findReplaceTranscript", "^!g", "accentMark", "!e").Get(id, "")
    static DisplayName(binding) => Map("^!s", "Ctrl + Alt + S", "^!g", "Ctrl + Alt + G", "!e", "Alt + E")[binding]
    static Definitions() => [{ id: "accentMark", title: "Поставить ударение", description: "Над буквой перед курсором", contextName: "При наборе текста" }]
}

class Dashboard {
    static route := ""
    static query := ""
    static OpenWorkflowPanel(panel, query, target) {
        this.route := panel "|" target
        this.query := query
    }
}

FindFirst(query, action) {
    rows := WorkflowSearch.Find(query)
    if !rows.Length || !rows[1].HasOwnProp("action") || rows[1].action != action
        throw Error("Unexpected first result: " query)
    return rows[1]
}

defaults := WorkflowSearch.Find("")
if defaults[1].action != "newHotstring" || defaults[3].action != "nameDictionary" || defaults[defaults.Length].action != "category:rare"
    throw Error("Default choices and categories are out of order")
for spelling in ["словарь имён", "словарь имне", "ckjdfhm bvty", "имена"] {
    WorkflowSearch.Run(FindFirst(spelling, "nameDictionary"), 0)
    if Dashboard.route != "namesPanel|nameCollectionOpenButton"
        throw Error("Quick search did not open the names dictionary directly")
}
WorkflowSearch.Run(FindFirst("добавить имя", "addName"), 0)
if Dashboard.route != "namesPanel|nameCollectionModalAddButton"
    throw Error("Quick search lost the add-name action")
WorkflowSearch.Run(FindFirst("Северный маяк", "category:rare"), 0)
if Dashboard.route != "hotstringsPanel|category:rare"
    throw Error("Quick search lost the selected category")
FindFirst("категории", "hotstringsPanel")
WorkflowSearch.Run(FindFirst("вводный курс", "quickStartPanel"), 0)
if Dashboard.route != "quickStartPanel|"
    throw Error("The quick start command did not open the course")
FindFirst("Ctrl + Alt + S", "newHotstring")
replacement := FindFirst("Поиск и замена в авторасшифровке", "findReplace")
if WorkflowSearch.Shortcut(replacement) != "Ctrl + Alt + G" || FindFirst("Ctrl + Alt + G", "findReplace").title != replacement.title
    throw Error("The palette ignored the current find and replace shortcut")
accent := WorkflowSearch.Find("поставить ударение")
if (!accent.Length || WorkflowSearch.Shortcut(accent[1]) != "Alt + E")
    throw Error("A configured hotkey was missing from search")
for spelling in ["Spotify", "сп", "СП"] {
    abbreviation := FindFirst(spelling, "abbreviation:cars:1")
    WorkflowSearch.Run(abbreviation, 0)
    if (abbreviation.title != "Spotify" || abbreviation.keys != "сп" || Dashboard.route != "hotstringsPanel|category:cars" || Dashboard.query != "сп")
        throw Error("The saved abbreviation did not open the category with its shortcut")
}
names := WorkflowSearch.Find("Алекса")
if (names.Length < 2 || names[1].title != "Александр" || names[2].title != "Александра")
    throw Error("Names starting with the search phrase were not found")
WorkflowSearch.Run(FindFirst("Александра", "savedName:александра"), 0)
if (Dashboard.route != "namesPanel|nameCollectionOpenButton" || Dashboard.query != "Александра")
    throw Error("The dictionary route lost its name filter")
WorkflowSearch.Run(FindFirst("Есемжан", "savedName:есемжан"), 0)
if (Dashboard.route != "namesPanel|participant:2" || Dashboard.query != "Есемжан")
    throw Error("The participant route lost its selected name")
if (WorkflowSearch.Find("Респондент 1").Length)
    throw Error("A placeholder name was treated as saved data")
HotstringSettings.categories.Pop()
if WorkflowSearch.Find("Северный маяк").Length
    throw Error("Archived category was left in the search index")
ExitApp(0)
`, "utf8");
  try {
    const result = spawnSync(ahkExe, ["/ErrorStdOut", script], { cwd: scratch, encoding: "utf8", timeout: 20_000 });
    assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
  } finally {
    fs.rmSync(scratch, { recursive: true, force: true });
  }
});

test("dashboard alignment audit fixture renders all audited components", () => {
  const css = readDashboardCss();
  const body = auditSections
    .map(
      (section) => `
      <section class="audit-section" id="${section.id}">
        <h2 class="audit-title">${section.title}</h2>
        <div class="audit-canvas">${section.html}</div>
      </section>`,
    )
    .join("\n");

  const html = `<!DOCTYPE html>
<html lang="ru">
<head>
  <meta charset="utf-8">
  <title>TypeMate Dashboard Alignment Audit</title>
  <style>
    html, body {
      margin: 0;
      background: #0d1015;
      color: #eef2f7;
      font-family: 'Segoe UI', system-ui, sans-serif;
    }
    .app {
      max-width: 980px;
      margin: 0 auto;
      padding: 24px;
      display: grid;
      gap: 20px;
    }
    .audit-title {
      margin: 0 0 12px;
      font-size: 13px;
      font-weight: 700;
      letter-spacing: 0.04em;
      text-transform: uppercase;
      color: #9aa4b2;
    }
    .audit-canvas {
      display: grid;
      gap: 12px;
    }
    .audit-select-stage {
      width: min(440px, 100%);
      display: grid;
      gap: 4px;
    }
    .audit-select-stage .dashboard-select-layer {
      position: static;
      width: 100%;
      max-height: 260px;
      transform: none;
    }
    h1 {
      margin: 0;
      font-size: 24px;
    }
    ${css}
  </style>
</head>
<body>
  <main class="app hotstring-dashboard">
    ${body}
  </main>
</body>
</html>`;

  fs.mkdirSync(fixturesDir, { recursive: true });
  const outputPath = path.join(fixturesDir, "dashboard-alignment-audit.html");
  fs.writeFileSync(outputPath, html.replace(/[ \t]+$/gmu, ""), "utf8");
  assert.ok(fs.existsSync(outputPath));

  for (const section of auditSections) {
    assert.match(html, new RegExp(`id="${section.id}"`, "u"), `Audit fixture missing ${section.id}`);
  }
});
