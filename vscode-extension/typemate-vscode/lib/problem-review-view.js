const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");

// Only packaged code goes into the page. Transcript data arrives after
// the client is ready and is inserted exclusively as text.
function reviewHtml() {
  const nonce = crypto.randomBytes(18).toString("base64");
  const client = fs.readFileSync(path.join(__dirname, "../media/problem-review.js"), "utf8");
  return `<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Вычитка текста</title>
<style nonce="${nonce}">
:root { --line: var(--vscode-panel-border, var(--vscode-widget-border, currentColor)); --soft: var(--vscode-descriptionForeground); }
* { box-sizing: border-box; }
[hidden] { display: none !important; }
body { height: 100vh; margin: 0; padding: 0; display: flex; flex-direction: column; color: var(--vscode-editor-foreground);
  background: var(--vscode-editor-background); font: var(--vscode-font-size)/1.5 var(--vscode-font-family); }
header, footer, ol, #empty { margin: auto; width: min(100%, 880px); padding: 0 24px; }
header { margin-block: 0; padding-top: 20px; }
h1 { font-weight: 600; font-size: 1.55em; margin: 0; }
h1 b { font-weight: inherit; }
h1 span { color: var(--vscode-badge-foreground); background: var(--vscode-badge-background);
  display: inline-block; vertical-align: middle; padding: 1px 8px; border-radius: 1em; font-size: 0.7em; }
#file { color: var(--soft); text-overflow: ellipsis; white-space: nowrap; overflow: hidden; }
.bar, .actions, .change, .edit, label { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 10px; }
.bar { justify-content: space-between; padding: 12px 0; }
.bar.heading { padding: 0; }
main { flex: 1; min-height: 0; overflow: auto; border-block: 1px solid var(--line); }
ol { list-style: none; }
li { padding: 16px 12px; margin-inline: -12px; border-bottom: 1px solid var(--line); overflow-wrap: anywhere; }
li:last-child { border-bottom: 0; }
li.checked { background: var(--vscode-editor-inactiveSelectionBackground); box-shadow: inset 3px 0 var(--vscode-focusBorder); }
.change > label { flex: 1 1 220px; flex-wrap: nowrap; font-weight: 600; cursor: pointer; }
.change > small { color: var(--soft); font-size: 0.94em; }
.diff { font-size: 1.18em; white-space: pre-wrap; overflow-wrap: anywhere; min-width: 0; }
del, ins, mark { color: inherit; padding: 1px 4px; border-radius: 3px; }
del { background: var(--vscode-diffEditor-removedTextBackground); text-decoration-thickness: 1px; }
ins { background: var(--vscode-diffEditor-insertedTextBackground); text-decoration: none; }
mark { color: var(--vscode-editor-foreground); background: var(--vscode-editor-findMatchHighlightBackground); font-weight: 600; }
p { margin: 7px 0 12px; line-height: 1.6; font-size: 1.05em; white-space: pre-wrap; }
p, .actions, .edit { margin-left: 26px; }
input, button, select { font: inherit; color: inherit; border-radius: 3px; }
input[type=checkbox] { color-scheme: light dark; width: 16px; height: 16px; margin: 0; flex: 0 0 auto; accent-color: var(--vscode-focusBorder); cursor: pointer; }
input[type=text] { padding: 5px 8px; flex: 1 1 160px; min-width: 0; background: var(--vscode-input-background);
  color: var(--vscode-input-foreground); border: 1px solid var(--vscode-input-border, var(--vscode-focusBorder)); }
select { background: var(--vscode-dropdown-background); color: var(--vscode-dropdown-foreground); padding: 4px 8px;
  max-width: 100%; border: 1px solid var(--vscode-dropdown-border, var(--soft)); }
button { border: 1px solid var(--vscode-contrastBorder, transparent); padding: 4px 10px; cursor: pointer; background: transparent; }
button:hover:enabled { background: var(--vscode-toolbar-hoverBackground); }
button.secondary { border-color: var(--vscode-contrastBorder, var(--vscode-button-border, var(--vscode-descriptionForeground))); background: var(--vscode-button-secondaryBackground); color: var(--vscode-button-secondaryForeground); }
button.secondary:hover:enabled { background: var(--vscode-button-secondaryHoverBackground); }
button.primary { background: var(--vscode-button-background); color: var(--vscode-button-foreground); }
button.primary:hover:enabled { background: var(--vscode-button-hoverBackground); }
button.link { color: var(--vscode-textLink-foreground); padding-inline: 4px; }
button:disabled { cursor: default; opacity: 0.56; }
:focus-visible { outline: 2px solid var(--vscode-focusBorder); outline-offset: 2px; }
footer { margin-block: 0; padding-block: 12px; }
footer .bar { padding: 0; }
#message { color: var(--soft); margin-bottom: 8px; overflow-wrap: anywhere; }
#message.error { color: var(--vscode-errorForeground); }
#empty { padding-block: 48px; text-align: center; }
#empty strong { display: block; margin-bottom: 6px; font-size: 1.2em; }
#apply { padding: 6px 16px; font-weight: 600; }
@media (max-width: 570px) {
  header, footer, ol { padding-inline: 14px; }
  header { padding-top: 10px; }
  p, .actions, .edit { margin-left: 0; }
  .change > label { flex-basis: 100%; }
  .actions, .bar { gap: 6px 2px; }
  button { padding-inline: 7px; }
}
@media (max-height: 420px) {
  header { padding-top: 4px; }
  h1 { font-size: 1em; }
  #file { display: none; }
  .bar, footer { padding-block: 4px; }
  footer .bar { padding: 0; }
  header, footer { max-height: 35vh; overflow: auto; }
}
</style>
</head>
<body>
<header>
  <div class="bar heading">
    <h1><b id="title"></b> <span id="count"></span></h1>
    <button id="switch" class="link"></button>
  </div>
  <div id="file"></div>
  <div class="bar">
    <label id="select"><input id="all" type="checkbox"><span id="choiceLabel">Выбрать все</span></label>
    <button id="scan" class="link">Проверить изменения</button>
  </div>
</header>
<main tabindex="0" aria-label="Предложенные изменения">
  <ol></ol>
  <div id="empty" hidden><strong></strong><span></span></div>
</main>
<footer>
  <div id="message" role="status" aria-live="polite" aria-atomic="true"></div>
  <div class="bar">
    <button id="back" class="secondary">К тексту</button>
    <button id="restore" class="link" hidden>Отменить пропуск</button>
    <button id="apply" class="primary" disabled>Применить выбранные</button>
  </div>
</footer>
<script nonce="${nonce}">${client}</script>
</body></html>`;
}

module.exports = { reviewHtml };
