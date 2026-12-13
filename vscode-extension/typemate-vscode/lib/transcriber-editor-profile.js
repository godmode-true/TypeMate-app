const vscode = require("vscode");

const saveActions = [
  { language: "plaintext", rule: "textNormalize", kind: "typemateTextNormalize" },
  { language: "srt", rule: "srtNormalize", kind: "typemateSrtNormalize" },
];
const profileRuleKeys = new Set(["title", "find", "replace", "isRegex", "matchCase", "preserveSelections"]);
const codeActionsSetting = "codeActionsOnSave";

function readProfileRules(scope, rule) {
  return vscode.workspace.getConfiguration("findInCurrentFile", scope).get(rule);
}

function compileProfileRules(definition) {
  if (!definition || definition.isRegex !== true ||
      Object.keys(definition).some((key) => !profileRuleKeys.has(key)) ||
      !Array.isArray(definition.find) || !Array.isArray(definition.replace) ||
      definition.find.length !== definition.replace.length ||
      definition.find.some((pattern) => typeof pattern !== "string" || !pattern || /\$\{/.test(pattern)) ||
      definition.replace.some((value) => typeof value !== "string" ||
        /\$(?![0-9](?![0-9]))|\\(?![ULul]\$[0-9])/.test(value))) {
    return null;
  }
  try {
    const flags = definition.matchCase === true ? "gm" : "gmi";
    return definition.find.map((pattern, index) => ({
      pattern: new RegExp(pattern, flags),
      replacement: definition.replace[index],
    }));
  } catch {
    return null;
  }
}

function resolveReplacement(template, match) {
  return template.replace(/(?:\\([ULul]))?\$(\d)/g, (_token, modifier, group) => {
    // Find and Transform wraps a pattern with no capture groups when $1 is used.
    const value = (group === "1" && match.length === 1 ? match[0] : match[Number(group)]) ?? "";
    switch (modifier) {
      case "U": return value.toLocaleUpperCase();
      case "L": return value.toLocaleLowerCase();
      case "u": return value.slice(0, 1).toLocaleUpperCase() + value.slice(1);
      case "l": return value.slice(0, 1).toLocaleLowerCase() + value.slice(1);
      default: return value;
    }
  });
}

function trimUnchangedEdges(start, before, after) {
  let prefix = 0;
  while (prefix < before.length && prefix < after.length && before[prefix] === after[prefix]) {
    prefix += 1;
  }
  let oldEnd = before.length;
  let newEnd = after.length;
  while (oldEnd > prefix && newEnd > prefix && before[oldEnd - 1] === after[newEnd - 1]) {
    oldEnd -= 1;
    newEnd -= 1;
  }
  return { start: start + prefix, end: start + oldEnd, text: after.slice(prefix, newEnd) };
}

function isInsideCrLf(text, index) {
  return text[index - 1] === "\r" && text[index] === "\n";
}

function applyTrackedReplacements({ text: source, origins }, pattern, replace, eol) {
  const edits = [];
  let length = source.length;
  for (const match of source.matchAll(pattern)) {
    const replacement = replace(match).replace(/\r\n|[\r\n]/g, eol);
    const matchEnd = match.index + match[0].length;
    // VS Code represents a CRLF as one line break. Regex matches inside it
    // address the end of the preceding line, just like TextDocument.positionAt.
    const start = isInsideCrLf(source, match.index) ? match.index - 1 : match.index;
    const end = isInsideCrLf(source, matchEnd) ? matchEnd - 1 : matchEnd;
    const before = source.slice(start, end);
    if (before !== replacement) {
      const edit = trimUnchangedEdges(start, before, replacement);
      edits.push(edit);
      length += edit.text.length - (edit.end - edit.start);
    }
  }
  if (!edits.length) {
    return { text: source, origins };
  }

  // Keep the original offsets of surviving text as the ordered rules run. This
  // lets VS Code apply separate edits even when an SRT rule removes line breaks.
  const nextOrigins = new Int32Array(length).fill(-1);
  const parts = [];
  let start = 0;
  let offset = 0;
  edits.push({ start: source.length, end: source.length, text: "" });
  for (const edit of edits) {
    parts.push(source.slice(start, edit.start), edit.text);
    if (origins) {
      nextOrigins.set(origins.subarray(start, edit.start), offset);
    } else {
      for (let index = start; index < edit.start; index += 1) {
        nextOrigins[offset + index - start] = index;
      }
    }
    offset += edit.start - start + edit.text.length;
    start = edit.end;
  }
  return { text: parts.join(""), origins: nextOrigins };
}

function isOriginalLine(source, original, line) {
  const end = original + line.length;
  return original >= 0 && (original === 0 || source[original - 1] === "\n") &&
    (end === source.length || /[\r\n]/.test(source[end])) && source.slice(original, end) === line;
}

function buildProfileNormalizationEdits(source, rules, eol, normalizeLine) {
  let state = { text: source, origins: null };
  for (const { pattern, replacement } of rules) {
    state = applyTrackedReplacements(state, pattern, (match) => resolveReplacement(replacement, match), eol);
  }
  if (normalizeLine && source !== state.text) {
    const { origins } = state;
    // A profile rule can create a new sentence start or turn an inner quote
    // into a straight one. Finish those lines before sending the edit to VS Code.
    state = applyTrackedReplacements(state, /[^\r\n]+/g, (match) => {
      const line = match[0];
      return isOriginalLine(source, origins[match.index], line) ? line : normalizeLine(line);
    }, eol);
  }
  if (source === state.text) {
    return [];
  }

  const edits = [];
  let oldStart = 0;
  let newStart = 0;
  for (let index = 0; index <= state.text.length; index += 1) {
    const original = index === state.text.length ? source.length : state.origins[index];
    if (original < 0 || isInsideCrLf(source, original) || isInsideCrLf(state.text, index)) {
      continue;
    }
    const lineBreak = isInsideCrLf(source, original + 1);
    const newLineBreak = isInsideCrLf(state.text, index + 1);
    if (lineBreak !== newLineBreak || (lineBreak && state.origins[index + 1] !== original + 1)) {
      continue;
    }
    const before = source.slice(oldStart, original);
    const after = state.text.slice(newStart, index);
    if (before !== after) {
      edits.push({ start: oldStart, end: original, text: after });
    }
    oldStart = original + 1;
    newStart = index + 1;
    if (lineBreak) {
      oldStart += 1;
      newStart += 1;
      index += 1;
    }
  }
  return edits;
}

function applyProfileEdits(document, edits) {
  const editor = vscode.window.visibleTextEditors.find((item) => item.document === document);
  if (editor) {
    return editor.edit((builder) => {
      for (const { range, newText } of edits) {
        builder.replace(range, newText);
      }
    });
  }
  // Save All can include documents in background tabs.
  const edit = new vscode.WorkspaceEdit();
  edit.set(document.uri, edits);
  return vscode.workspace.applyEdit(edit);
}

function registerProfileSaveActions(context, { rememberSaveNormalization, createSaveLineNormalizer }) {
  // A focus change and an explicit save can request edits for the same text.
  // CodeAction.edit can be applied after the offsets have changed. Check the
  // snapshot here and use edit APIs that also send the version to VS Code.
  const applyCommand = "_typemate.applyProfileNormalization";
  const pending = new WeakMap();
  context.subscriptions.push(vscode.commands.registerCommand(applyCommand, async (document, version, edits) => {
    if (!document || document.isClosed || document.version !== version || !vscode.workspace.textDocuments.includes(document)) {
      return false;
    }
    const active = pending.get(document);
    if (active?.version === version) {
      return active.result;
    }
    rememberSaveNormalization(document, edits);
    const result = applyProfileEdits(document, edits);
    pending.set(document, { version, result });
    try {
      return await result;
    } finally {
      if (pending.get(document)?.result === result) {
        pending.delete(document);
      }
    }
  }));

  for (const { language, rule, kind } of saveActions) {
    const actionKind = vscode.CodeActionKind.Source.append(kind);
    const provider = {
      provideCodeActions(document, _range, { only }, token) {
        if (only?.value !== actionKind.value || token.isCancellationRequested) {
          return [];
        }
        const definition = readProfileRules(document, rule);
        const rules = compileProfileRules(definition);
        if (!rules) {
          // A user may extend the rule with Find and Transform's commands or
          // variables after migration. Keep that custom action operational.
          if (definition && vscode.extensions.getExtension("arturodent.find-and-transform")) {
            const title = definition.title || rule;
            const action = new vscode.CodeAction(title, actionKind);
            action.command = { title, command: `findInCurrentFile.${rule}` };
            return [action];
          }
          return [];
        }
        const eol = document.eol === vscode.EndOfLine.CRLF ? "\r\n" : "\n";
        const changes = buildProfileNormalizationEdits(
          document.getText(), rules, eol, createSaveLineNormalizer(document),
        );
        if (!changes.length) {
          return [];
        }
        const edits = changes.map(({ start, end, text }) =>
          vscode.TextEdit.replace(new vscode.Range(document.positionAt(start), document.positionAt(end)), text));
        const action = new vscode.CodeAction(definition.title || rule, actionKind);
        action.command = { title: action.title, command: applyCommand, arguments: [document, document.version, edits] };
        return [action];
      },
    };
    context.subscriptions.push(vscode.languages.registerCodeActionsProvider(
      { language, scheme: "file" }, provider, { providedCodeActionKinds: [actionKind] },
    ));
  }
}

async function migrateTranscriberEditorProfile() {
  const global = vscode.ConfigurationTarget.Global;
  let transcriberProfile = false;
  for (const { language, rule, kind } of saveActions) {
    const scope = { languageId: language };
    const editor = vscode.workspace.getConfiguration("editor", scope);
    const actions = editor.inspect(codeActionsSetting)?.globalLanguageValue;
    const legacy = `source.${rule}`;
    const native = `source.${kind}`;
    if (actions && Object.hasOwn(actions, native)) {
      transcriberProfile = true;
    } else if (actions && Object.hasOwn(actions, legacy) && compileProfileRules(readProfileRules(scope, rule))) {
      await editor.update(codeActionsSetting, { ...actions, [legacy]: "never", [native]: actions[legacy] }, global, true);
      transcriberProfile = true;
    }
  }
  if (!transcriberProfile) {
    return;
  }
  const window = vscode.workspace.getConfiguration("window");
  if (window.inspect("newWindowDimensions")?.globalValue === undefined && window.get("newWindowDimensions") === "default") {
    await window.update("newWindowDimensions", "maximized", global);
  }
  const editor = vscode.workspace.getConfiguration("editor");
  if ([undefined, 25].includes(editor.inspect("padding.bottom")?.globalValue)) {
    await editor.update("padding.bottom", 48, global);
  }
  if (!vscode.extensions.getExtension("mikeylau.typewriter-auto-scroll")) {
    return;
  }

  const config = vscode.workspace.getConfiguration("typemate");
  const legacy = vscode.workspace.getConfiguration("typewriterAutoScroll");
  const enabled = legacy.get("enable", true);
  if (config.inspect("typewriterScrollEnabled")?.globalValue === undefined) {
    await config.update("typewriterScrollEnabled", enabled, global);
  }
  if (config.inspect("typewriterScrollOffset")?.globalValue === undefined) {
    await config.update("typewriterScrollOffset", Math.trunc(legacy.get("offset", 0)), global);
  }
  if (enabled) {
    await legacy.update("enable", false, global);
  }
}

module.exports = {
  buildProfileNormalizationEdits,
  compileProfileRules,
  migrateTranscriberEditorProfile,
  registerProfileSaveActions,
};
