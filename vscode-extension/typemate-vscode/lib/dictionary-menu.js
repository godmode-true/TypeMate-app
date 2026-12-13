const path = require("node:path");
const vscode = require("vscode");
const {
  acceptedWordsSnapshot, acceptedWordGroups, normalizeAcceptedWord, changeAcceptedWord, undoAcceptedAddition,
  saveAcceptedForms,
} = require("./accepted-words");
const { normalizeWord } = require("./text-normalize");
const {
  readSpellingReplacements, spellingReplacementPath, isSpellingReplacementPair, changeSpellingReplacement,
} = require("./spelling-replacements");

function ensureSaved(filePath) {
  const key = (p) => path.resolve(p).toLowerCase();
  if (vscode.workspace.textDocuments.some((doc) =>
    doc.isDirty && doc.uri.scheme === "file" && key(doc.uri.fsPath) === key(filePath))) {
    throw new Error("В файле есть несохранённые изменения. Сначала сохраните его.");
  }
}

async function editEntry(title, value, validateInput) {
  const action = await vscode.window.showQuickPick([
    { label: "$(edit) Исправить…", edit: true },
    { label: "$(trash) Удалить…" },
  ], { title, placeHolder: "Выберите действие" });
  if (!action) return;
  if (action.edit) {
    const result = await vscode.window.showInputBox({ title, value, validateInput });
    if (result && result !== value && !validateInput(result)) return result;
    return;
  }
  const confirmed = await vscode.window.showWarningMessage(`Удалить «${title}»?`, { modal: true }, "Удалить");
  if (confirmed === "Удалить") return "";
}

async function manageReplacement() {
  const items = Object.entries(readSpellingReplacements())
    .sort(([a], [b]) => a.localeCompare(b, "ru"))
    .map(([original, value]) => ({ label: `${original} → ${value}`, original, value }));
  if (!items.length) {
    vscode.window.setStatusBarMessage("Пока нет правил «Всегда исправлять».", 2400);
    return;
  }
  const rule = await vscode.window.showQuickPick(items, {
    title: "Автозамены", placeHolder: "Найти исходное слово или замену",
  });
  if (!rule) return;
  const replacement = await editEntry(rule.label, rule.value, (text) => isSpellingReplacementPair(rule.original, text)
    ? undefined : "Укажите другое слово на русском языке.");
  if (replacement === undefined) return;
  ensureSaved(spellingReplacementPath(rule.original));
  changeSpellingReplacement(rule.original, rule.value, replacement);
  vscode.window.setStatusBarMessage(replacement ? "Автозамена изменена" : "Автозамена удалена", 1800);
}

function formCount(n) {
  if (n >= 11 && n <= 14) return `${n} форм`;
  if (n % 10 === 1) return `${n} форма`;
  return `${n} ${[2, 3, 4].includes(n % 10) ? "формы" : "форм"}`;
}

function pickDictionaryEntry(actions, words) {
  if (!words.length) return vscode.window.showQuickPick(actions, {
    title: "Словарь", placeHolder: "Личный словарь пока пуст", matchOnDescription: true,
  });
  // Open immediately. Only the dictionary menu needs morphology, never the typing path.
  const picker = vscode.window.createQuickPick();
  picker.title = "Словарь";
  picker.placeholder = "Найти слово, словоформу или действие";
  picker.matchOnDescription = true;
  picker.busy = true;
  picker.items = actions;
  return new Promise((resolve, reject) => {
    let closed = false;
    const finish = (choice, error) => {
      if (closed) return;
      closed = true;
      picker.dispose();
      if (error) reject(error);
      else resolve(choice);
    };
    picker.onDidHide(() => finish());
    picker.onDidAccept(() => {
      const item = picker.selectedItems[0] || picker.activeItems[0];
      if (item) finish(item);
    });
    picker.show();
    acceptedWordGroups(words).then((groups) => {
      if (closed) return;
      const render = (value) => {
        const query = normalizeWord(value.trim());
        const entries = groups.map((group) => {
          const word = group.words.find((form) => normalizeWord(form).includes(query)) || group.head;
          const description = [];
          if (word !== group.head) description.push(group.head);
          if (group.words.length > 1) description.push(formCount(group.words.length));
          if (group.words.length < group.forms.length) description.push("Есть ещё формы");
          return { label: word, description: description.join("  ·  "), group, word };
        });
        picker.items = [...actions, { kind: vscode.QuickPickItemKind.Separator, label: "Личные слова" }, ...entries];
      };
      picker.onDidChangeValue(render);
      render(picker.value);
      picker.busy = false;
    }).catch((error) => finish(undefined, error));
  });
}

async function manageForms(snapshot, group, word) {
  const title = `${group.head} · ${formCount(group.words.length)}`;
  const missing = group.forms.filter((form) => !group.words.includes(form));
  const actions = [];
  if (missing.length) actions.push({ label: "$(add) Добавить недостающие формы…",
    description: formCount(missing.length), action: "complete" });
  actions.push(
    { label: "$(checklist) Выбрать словоформы…", action: "select" },
    { label: "$(edit) Исправить «" + word + "»…", action: "edit" },
    { label: group.words.length > 1 ? "$(trash) Удалить все формы…" : "$(trash) Удалить слово…", action: "remove" },
  );
  const choice = await vscode.window.showQuickPick(actions, { title, placeHolder: "Выберите действие" });
  if (!choice) return;
  if (choice.action === "edit") {
    const replacement = await vscode.window.showInputBox({ title, value: word, validateInput: validateWord });
    if (!replacement || replacement === word || validateWord(replacement)) return;
    ensureSaved(snapshot.filePath);
    changeAcceptedWord(snapshot, word, replacement);
    return "Слово исправлено";
  }
  let selected = [];
  if (choice.action === "select") {
    const items = await vscode.window.showQuickPick(group.forms.map((form) => ({
      label: form, picked: group.words.includes(form),
    })), { title, canPickMany: true, placeHolder: "Оставьте галочки у нужных форм и нажмите Enter" });
    if (!items) return;
    selected = items.map((item) => item.label);
  } else if (choice.action === "complete") {
    const answer = await vscode.window.showWarningMessage(`Дополнить «${group.head}»?`,
      { modal: true, detail: missing.join(", ") }, "Добавить");
    if (answer !== "Добавить") return;
    selected = group.forms;
  }
  const remove = group.words.filter((form) => !selected.includes(form));
  if (remove.length) {
    const answer = await vscode.window.showWarningMessage(`Убрать из словаря ${formCount(remove.length)}?`,
      { modal: true, detail: remove.join(", ") }, "Удалить");
    if (answer !== "Удалить") return;
  } else if (selected.length === group.words.length) return;
  ensureSaved(snapshot.filePath);
  saveAcceptedForms(snapshot, group, selected);
  return selected.length ? `В словаре · ${formCount(selected.length)}` : "Слово удалено из словаря";
}

function validateWord(text) {
  return text && normalizeAcceptedWord(text) === text ? undefined : "Укажите одно слово.";
}

async function showDictionaryMenu(onWordsChanged) {
  try {
    const snapshot = acceptedWordsSnapshot();
    const { words, undo, filePath } = snapshot;
    const entries = [];
    if (undo) {
      entries.push({ label: `$(discard) Отменить добавление «${undo.word}»…`, action: "undo",
        description: undo.count > 1 ? `Записей — ${undo.count}` : "" });
    }
    entries.push(
      { label: "$(replace) Автозамены…", description: "Правила «Всегда исправлять»", action: "rules" },
      { label: "$(go-to-file) Открыть словарь в редакторе", description: "accepted_words.txt", action: "file" },
    );
    const chosen = await pickDictionaryEntry(entries, words);
    if (!chosen) return;
    if (chosen.action === "file") return await vscode.commands.executeCommand("typemate.openAcceptedWordsFile");
    if (chosen.action === "rules") return await manageReplacement();
    let message;
    if (chosen.action === "undo") {
      const confirmed = await vscode.window.showWarningMessage(`Отменить добавление «${undo.word}»?`, {
        modal: true, detail: `Записей к удалению — ${undo.count}. Ранее добавленные слова сохранятся.`,
      }, "Убрать из словаря");
      if (confirmed !== "Убрать из словаря") return;
      ensureSaved(filePath);
      undoAcceptedAddition(snapshot);
      message = "Добавление отменено";
    } else if (chosen.group.forms.length > 1) {
      message = await manageForms(snapshot, chosen.group, chosen.word);
      if (!message) return;
    } else {
      const replacement = await editEntry(chosen.word, chosen.word, validateWord);
      if (replacement === undefined) return;
      ensureSaved(filePath);
      changeAcceptedWord(snapshot, chosen.word, replacement);
      message = replacement ? "Слово исправлено" : "Слово удалено из словаря";
    }
    onWordsChanged();
    vscode.window.setStatusBarMessage(message, 1800);
  } catch (error) {
    void vscode.window.showErrorMessage(`Словарь TypeMate. ${error.message}`);
  }
}

module.exports = { showDictionaryMenu };
