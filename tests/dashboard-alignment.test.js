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
    "({ sections: dashboardWorkSections.map((section) => section.id), matches: hotkeySearchMatches, normalize: normalizeDashboardSearch });",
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
  const panelIds = new Set(Array.from(shell.matchAll(/class='panel(?: is-hidden)?' id='([^']+)'/gu), (match) => match[1]));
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
        <button class="topic-toggle" type="button" aria-pressed="true">
          <span class="topic-body">
            <span class="topic-title-line"><span class="topic-title">Авто</span></span>
            <span class="topic-meta-line"><span class="topic-count">156 сокращений</span></span>
            <span class="topic-description">Марки авто, модели, дилеры.</span>
          </span>
        </button>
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
        <span class="feature-switch">
          <input class="setting-checkbox feature-toggle" type="checkbox" role="switch" aria-label="Автозапуск" checked>
          <span class="feature-switch-track"><span class="feature-switch-thumb"></span></span>
        </span>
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
  assert.match(alignmentCss, /\.page-title-line > h1,\s*\.modal-title-line > h2\s*\{[^}]*line-height:\s*var\(--leading-title\)/u);
  assert.match(alignmentCss, /\.page-title-line > \.section-message\.settings-message:not\(:empty\)[\s\S]*?align-self:\s*center/u);
});

test("dashboard feedback renews, pauses on hover and cannot clear a later error or progress report", () => {
  const source = fs.readFileSync(path.join(includesDir, "dashboard_script_names.ahk"), "utf8");
  const start = source.indexOf("function isDashboardProgressMessage");
  const end = source.indexOf("function setNamesMessage", start);
  const events = new Map();
  const timers = new Map();
  const classes = new Set();
  let clock = 0;
  const element = {
    textContent: "",
    classList: { toggle: (key, value) => value ? classes.add(key) : classes.delete(key) },
    addEventListener: (event, listener) => events.set(event, listener),
    removeEventListener: (event, listener) => {
      if (events.get(event) === listener) events.delete(event);
    },
    matches: () => false,
  };
  const context = {
    dashboardMessageTimers: new WeakMap(),
    dashboardMessageTimeoutMs: 3000,
    performance: { now: () => clock },
    setTimeout: (fn, ms) => { timers.set(fn, clock + ms); return fn; },
    clearTimeout: (fn) => timers.delete(fn),
  };
  const advance = (ms) => {
    clock += ms;
    for (const [fn, deadline] of timers) {
      if (deadline <= clock) {
        timers.delete(fn);
        fn();
      }
    }
  };
  vm.runInNewContext(source.slice(start, end), context);
  const show = (text, error = false) => context.setDashboardMessage(element, text, error);
  show("Готово");
  advance(2000);
  show("Готово");
  advance(1500);
  assert.equal(element.textContent, "Готово");
  events.get("pointerenter")();
  advance(5000);
  assert.equal(element.textContent, "Готово");
  events.get("pointerleave")();
  advance(1600);
  assert.equal(element.textContent, "");
  assert.equal(events.size, 0);

  show("Готово");
  show("Идёт проверка…");
  advance(15000);
  assert.equal(element.textContent, "Идёт проверка…");
  assert.ok(classes.has("is-progress"));
  show("Готово");
  show("Файл недоступен", true);
  advance(15000);
  assert.equal(element.textContent, "Файл недоступен");
  assert.deepEqual([...classes], ["is-error"]);
  show("");
  assert.equal(classes.size + timers.size + events.size, 0);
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

test("topic picker stays in the visible panel and closes when its trigger scrolls out", () => {
  const source = fs.readFileSync(path.join(includesDir, "dashboard_script_transcript.ahk"), "utf8");
  const start = source.indexOf("var openTranscriptTopics");
  const end = source.indexOf("function transcriptAutocorrectBatchPayload", start);
  assert.ok(start >= 0 && end > start);
  const panel = { getBoundingClientRect: () => ({ left: 0, top: 340, bottom: 730, right: 380 }) };
  const anchor = { left: 40, right: 120, top: 650, bottom: 682 };
  const menu = { style: {}, offsetWidth: 220, scrollHeight: 600 };
  const target = {
    isConnected: true,
    open: true,
    matches: () => true,
    querySelector: () => menu,
    closest: () => panel,
    getBoundingClientRect: () => anchor,
  };
  const context = { dashboardContent: panel, window: { innerHeight: 730, innerWidth: 390 } };
  vm.runInNewContext(source.slice(start, end), context);
  context.onTranscriptAutocorrectTopicsToggle({ target });
  assert.ok(menu.style.bottom && menu.style.bottom !== "auto");
  const left = anchor.left + parseFloat(menu.style.left);
  assert.ok(left >= 0 && left + menu.offsetWidth <= 380);
  assert.ok(parseFloat(menu.style.maxHeight) <= anchor.top - 340);

  Object.assign(anchor, { top: 412, bottom: 444 });
  context.window.innerHeight = 590;
  context.positionTranscriptTopicsMenu();
  assert.ok(!menu.style.bottom || menu.style.bottom === "auto");
  assert.ok(parseFloat(menu.style.maxHeight) > 72 && parseFloat(menu.style.maxHeight) <= 590 - anchor.bottom);
  Object.assign(anchor, { top: 300, bottom: 332 });
  context.positionTranscriptTopicsMenu();
  assert.equal(target.open, false);
});

test("category actions do not change expansion and a toggle reports its real setting to TypeMate", () => {
  const posted = [];
  const pressed = [];
  const handlers = {};
  const row = {
    dataset: { id: "cars", enabled: "true" },
    classList: { toggle() {} },
    querySelector: () => ({ setAttribute: (key, value) => pressed.push([key, value]) }),
    addEventListener: (event, listener) => { handlers[event] = listener; },
  };
  const context = {
    document: {
      getElementById: () => null,
      querySelectorAll: (selector) => selector === ".topic-row" ? [row] : [],
    },
    chrome: { webview: { postMessage: (message) => posted.push(message) } },
  };
  const parts = ["shared", "settings", "hotstrings"].map((module) =>
    extractAhkCssPart(fs.readFileSync(path.join(includesDir, "dashboard_script_" + module + ".ahk"), "utf8"), "Part"),
  );
  vm.runInNewContext(parts.join("\n") + "\nbindTopicControls();", context);
  const action = { closest: () => ({}) };
  handlers.keydown?.({ target: action, key: "Enter", preventDefault() {} });
  handlers.click({ target: action });
  assert.deepEqual(posted, []);
  assert.equal(row.dataset.enabled, "true");

  const toggle = { closest: () => null };
  handlers.click({ target: toggle });
  assert.deepEqual(posted, ["set|cars|0"]);
  assert.deepEqual(pressed.at(-1), ["aria-pressed", "false"]);
  handlers.click({ target: toggle });
  assert.deepEqual(posted, ["set|cars|0", "set|cars|1"]);
  assert.deepEqual(pressed.at(-1), ["aria-pressed", "true"]);
});

function hotstringDashboardContext() {
  const context = { document: { getElementById: () => null, querySelectorAll: () => [] } };
  const parts = ["shared", "ui", "hotstrings"].map((name) =>
    extractAhkCssPart(fs.readFileSync(path.join(includesDir, "dashboard_script_" + name + ".ahk"), "utf8"), "Part"));
  vm.runInNewContext(parts.join("\n"), context);
  return context;
}

test("deleting a duplicate confirms the exact mapping and blocks repeat requests while pending", () => {
  const context = hotstringDashboardContext();
  const posted = [];
  const buttons = [{}, {}];
  const row = {
    dataset: { entryId: "31", categoryId: "test", categoryName: "Работа", abbr: "зп", replacement: "Запись" },
    querySelectorAll: () => buttons,
  };
  const target = {
    closest: (selector) => selector.includes(".hotstring-duplicate-delete") ? target
      : selector.includes(".hotstring-duplicate-row") ? row : null,
  };
  const confirmations = [];
  Object.assign(context, {
    pendingHotstringDeleteRow: null,
    hotstringGlobalSearch: { value: "тест" },
    setHotstringGlobalMessage() {},
    openConfirmModal: (options, accept) => confirmations.push({ options, accept }),
    chrome: { webview: { postMessage: (value) => posted.push(value) } },
  });
  context.onHotstringDashboardClick({ target });
  assert.deepEqual(posted, []);
  const { options, accept } = confirmations[0];
  assert.equal(options.danger, true);
  assert.equal(options.subtitle, "Работа");
  assert.equal(options.message, "зп → Запись");
  accept();
  assert.ok(buttons.every((button) => button.disabled));
  context.onHotstringDashboardClick({ target });
  assert.equal(confirmations.length, 1);
  assert.deepEqual(posted, ["hotstring|deleteDashboardGroup|test|31|" + encodeURIComponent("тест")]);
});

test("abbreviations keep category, special behavior and accessible actions in both lists", () => {
  const { hotstringResultCells: render, normalizeHotstringSearchValue: normalize } = hotstringDashboardContext();
  const entry = { abbr: 'е"ё', replacement: "<ёлка>", categoryName: "Дом & сад", optionsLabel: "Стандартный" };
  const globalRow = render(entry, false, true);
  assert.match(globalRow, /Дом &amp; сад/u);
  assert.match(globalRow, /&lt;ёлка&gt;/u);
  assert.match(globalRow, /aria-label="Удалить сокращение «е&quot;ё»"/u);
  assert.doesNotMatch(globalRow, /Стандартный|Отключено| disabled/u);
  const categoryRow = render({ ...entry, optionsLabel: "Без пробела", categoryEnabled: false }, true);
  assert.doesNotMatch(categoryRow, /Дом &amp; сад/u);
  assert.match(categoryRow, /Отключено · Без пробела · Только чтение/u);
  assert.match(categoryRow, /<button [^>]*hotstring-edit[^>]* disabled>/u);
  assert.match(categoryRow, /<button [^>]*hotstring-delete[^>]* disabled>/u);
  assert.equal(normalize(" Е\u0308ЛКА "), normalize("елка"));
});

const ahkExe = path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey/v2/AutoHotkey64.exe");
const ahkOptions = { skip: process.platform !== "win32" || !fs.existsSync(ahkExe) };

test("updating a profile keeps active speakers, dictionary words and per-category choices", ahkOptions, () => {
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-dictionaries-"));
  const script = path.join(scratch, "upgrade.ahk");
  try {
    const data = path.join(scratch, "data");
    const profile = path.join(scratch, "Roaming", "TypeMate");
    fs.mkdirSync(data, { recursive: true });
    fs.mkdirSync(profile, { recursive: true });
    const settings = [
      "[Hotstrings]", "__enabled=0", "cars=0", "kids=1",
      "[HotstringCategory.base]", "Archived=1",
      "[Names]", "__enabled=0",
    ].join("\r\n");
    fs.writeFileSync(path.join(data, "settings.ini"), settings);
    const speakers = Array.from({ length: 12 }, (_, i) => "Респондент " + (i + 1));
    speakers[1] = "Оксана";
    const names = [...speakers, "Валентина"].join("\r\n");
    fs.writeFileSync(path.join(profile, "names.txt"), names);
    fs.writeFileSync(script, `#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(includesDir, "app_paths.ahk")}
#Include ${path.join(includesDir, "app_util.ahk")}
#Include ${path.join(includesDir, "hotstring_guard.ahk")}
#Include ${path.join(includesDir, "hotstring_runtime.ahk")}
#Include ${path.join(includesDir, "hotstring_settings.ahk")}
#Include ${path.join(includesDir, "names_manager.ahk")}
class Style {
    #Include ${path.join(includesDir, "job_manager", "transcript_style.ahk")}
}
class Terms {
    static TranscriptHotstringEntries() => []
    static ManualTranscriptStyleEntries() => []
    static NormalizeTranscriptStyleValue(value) => StrLower(value)
    #Include ${path.join(includesDir, "job_manager", "transcript_cleanup.ahk")}
}
OnError((err, *) => (FileAppend(err.Message Chr(10) err.Stack, "**", "UTF-8"), ExitApp(1)))
AppPaths.selfTestRoot := A_ScriptDir
HotstringSettings.Init()
if (!HotstringSettings.IsEnabled("kids") || HotstringSettings.IsEnabled("cars") || HotstringSettings.IsEnabled("base"))
    throw Error("Disabled or archived categories were reset")
HotstringSettings.SetEnabled("cars", true)
if (IniRead(HotstringSettings.SettingsPath(), "Hotstrings", "cars", "") != "1" || !FileExist(HotstringRuntime.CatalogRevisionPath()))
    throw Error("Category change was not persisted and published to VS Code")
if (NamesManager.GetName(2) != "Оксана")
    throw Error("Lost the assigned speaker")
entries := Map()
Style.AddTranscriptEntries(entries, [
    {categoryId:"cars", abbr:"хнд", rawReplacement:"Honda", disabled:false, block:false},
    {categoryId:"cars", abbr:"мзд", rawReplacement:"Mazda", disabled:true, block:false},
    {categoryId:"cars", abbr:"блок", rawReplacement:"Block", disabled:false, block:true}
])
if (entries.Count != 1 || !entries.Has("cars|хнд"))
    throw Error("Transcript dictionary must keep active replacements and reject disabled or blocked entries")
protected := Terms.BuildProtectedTranscriptTerms()
if (!protected.Has("оксана") || !protected.Has("валентина"))
    throw Error("Transcript cleanup stopped protecting participants or dictionary names")
FileAppend("upgrade-ok", "*", "UTF-8")
ExitApp(0)
`, "utf8");
    const result = spawnSync(ahkExe, ["/ErrorStdOut", script], { windowsHide: true, cwd: scratch, encoding: "utf8", timeout: 20_000 });
    assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
    assert.equal(result.stdout.trim(), "upgrade-ok");
    assert.equal(fs.readFileSync(path.join(profile, "names.txt"), "utf8"), names);
  } finally {
    fs.rmSync(scratch, { recursive: true, force: true });
  }
});

test("quick search finds saved names and abbreviations and opens their destinations", ahkOptions, () => {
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
    static IsUserCategory(id) => false
    static DefaultCategoryId() => "typemate_misc"
}

class NamesManager {
    static CollectionEntries() => [{name: "Александр"}, {name: "Александра"}]
    static Entries() => [{name: "Респондент 1", isCustom: false, index: 1}, {name: "Есемжан", isCustom: true, index: 2}]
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

OnError((err, *) => (FileAppend(err.Message Chr(10) err.Stack, "**", "UTF-8"), ExitApp(1)))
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
seenGroups := Map()
lastGroup := ""
for row in defaults {
    if !row.HasOwnProp("action") || (row.HasOwnProp("panel") && (row.panel = "helpPanel" || row.panel = "quickStartPanel"))
        throw Error("Initial quick menu contains a teaching entry or an unavailable action")
    section := row.HasOwnProp("group") ? row.group : "Действия"
    if (section != lastGroup && seenGroups.Has(section))
        throw Error("Quick search split a group into separate lists: " section)
    seenGroups[section] := true
    lastGroup := section
}
FindFirst("клавиши", "hotkeysPanel")
WorkflowSearch.Run(FindFirst("docx", "wordExportHelp"), 0)
if Dashboard.route != "helpPanel|helpWord"
    throw Error("Quick search did not open the Word template requirements")
for row in WorkflowSearch.Find("словарь") {
    if row.HasOwnProp("action") && row.action = "findReplace"
        throw Error("A search for a dictionary incorrectly matched the word 'слово'")
}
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
FileAppend("workflow-ok", "*", "UTF-8")
ExitApp(0)
`, "utf8");
  try {
    const result = spawnSync(ahkExe, ["/ErrorStdOut", script], { windowsHide: true, cwd: scratch, encoding: "utf8", timeout: 20_000 });
    assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
    assert.equal(result.stdout.trim(), "workflow-ok", result.stderr || result.stdout);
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
