const vscode = require("vscode");
const { showEditorPreview, sendEditorSound } = require("./editor-status-bar");

const contextKey = "typemate.repeatedSpeakerDraft";
const warning = "Повтор имени · Ввод заблокирован";
const recovery = "Ctrl+Backspace — убрать имя";
let guard;

function isSpeakerInputBlocked(editor = vscode.window.activeTextEditor) {
  return Boolean(guard && guard.editor === editor && editor.document.version === guard.version &&
    editor.selections.length === 1 && editor.selection.isEmpty &&
    editor.selection.active.line === guard.line && editor.selection.active.character === guard.character);
}

function rejectSpeakerInput() {
  if (!isSpeakerInputBlocked()) return false;
  void sendEditorSound(guard.editor.document, "speaker-blocked");
  return true;
}

function clearSpeakerInputGuard() {
  if (!guard) return;
  const previous = guard;
  guard = undefined;
  clearInterval(previous.lease);
  previous.typing.dispose();
  previous.preview?.dispose();
  previous.status?.dispose();
  void vscode.commands.executeCommand("setContext", contextKey, false);
}

// A native status item pushes the other controls sideways. Only create one
// after the desktop app has declined or lost the centered warning.
function showFallback(current) {
  if (guard !== current || current.status) return;
  const status = vscode.window.createStatusBarItem("typemate.speakerGuard", vscode.StatusBarAlignment.Left, 10010);
  status.name = "Повтор участника";
  status.text = `$(lock) ${warning} · ${recovery}`;
  status.tooltip = "Смените участника или нажмите Ctrl+Backspace, чтобы убрать повторное имя и продолжить ввод.";
  status.backgroundColor = new vscode.ThemeColor("statusBarItem.errorBackground");
  current.status = status;
  status.show();
}

function updateSpeakerInputGuard(editor) {
  if (editor && isSpeakerInputBlocked(editor)) return;
  clearSpeakerInputGuard();
  if (!editor) return;

  // Only override typing for the lifetime of this empty draft. A delayed
  // command after movement must still reach VS Code with its original payload.
  let typing;
  try {
    typing = vscode.commands.registerCommand("type", (args) => {
      if (!rejectSpeakerInput()) return vscode.commands.executeCommand("default:type", args);
    });
  } catch (error) {
    // Another typing extension owns the command. Never advertise a false lock.
    console.warn("TypeMate: cannot protect the repeated speaker draft", error);
    return;
  }
  const { line, character } = editor.selection.active;
  const current = guard = { editor, line, character, version: editor.document.version, typing };
  void vscode.commands.executeCommand("setContext", contextKey, true);
  void vscode.commands.executeCommand("editor.action.inlineSuggest.hide");
  current.preview = showEditorPreview(editor.document, {
    originalText: warning, correctedText: recovery,
  }, "speaker-block");
  if (!current.preview) return showFallback(current);
  void current.preview.shown.then((shown) => {
    if (guard !== current) return;
    if (!shown) return showFallback(current);
    current.lease = setInterval(async () => {
      if (!await current.preview.renew() && guard === current) {
        clearInterval(current.lease);
        showFallback(current);
      }
    }, 10000);
  });
}

module.exports = { updateSpeakerInputGuard, clearSpeakerInputGuard, isSpeakerInputBlocked, rejectSpeakerInput };
