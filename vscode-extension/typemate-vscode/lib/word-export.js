const { execFile } = require("child_process");
const fs = require("fs/promises");
const os = require("os");
const path = require("path");
const { promisify } = require("util");
const vscode = require("vscode");
const { RIGHT_STATUS_PRIORITY } = require("./status-bar-order");
const { findTypeMateWordExportExecutable } = require("./typemate-app-lifecycle");
const { setEditorBackgroundTask } = require("./background-tasks");

const runFile = promisify(execFile);
const COMMAND = "typemate.exportWord";

function activeTranscript() {
  const document = vscode.window.activeTextEditor?.document;
  return document?.uri.scheme === "file" && /\.txt$/iu.test(document.uri.fsPath) ? document : null;
}

async function exportTranscript(sourcePath, text) {
  const executable = findTypeMateWordExportExecutable();
  if (!executable) {
    throw new Error("Запустите TypeMate и повторите экспорт в Word.");
  }
  const scratch = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-word-"));
  const snapshot = path.join(scratch, "transcript.txt");
  try {
    await fs.writeFile(snapshot, text, "utf8");
    let stdout;
    try {
      ({ stdout } = await runFile(executable, ["--export-word", sourcePath, snapshot], { windowsHide: true }));
    } catch (error) {
      if (error.code === 2) return null;
      throw new Error(error.stderr?.trim() || "Экспорт в Word завершился с ошибкой.");
    }
    const result = stdout.trim().match(/^(\d+)\r?\n([^\r\n]+\.docx)$/iu);
    if (!result) throw new Error("TypeMate не подтвердил экспорт. Проверьте рабочий стол или обновите TypeMate.");
    return { characters: result[1], outputPath: result[2] };
  } finally {
    await fs.unlink(snapshot).catch(() => {});
    await fs.rmdir(scratch).catch(() => {});
  }
}

function registerWordExport(context) {
  if (process.platform !== "win32") return;

  const item = vscode.window.createStatusBarItem("typemate.wordExport", vscode.StatusBarAlignment.Right, RIGHT_STATUS_PRIORITY.wordExport);
  item.name = "TypeMate · Экспорт в Word";
  item.command = COMMAND;
  item.tooltip = "Создать .docx на рабочем столе и скопировать СБП из Word";
  let exporting = false;

  const update = () => {
    item.text = exporting ? "$(sync~spin) Экспорт…" : "$(file-text) В Word";
    if (activeTranscript()) item.show();
    else item.hide();
  };
  const command = vscode.commands.registerCommand(COMMAND, async () => {
    if (exporting) return;
    const document = activeTranscript();
    if (!document) {
      void vscode.window.showWarningMessage("Откройте файл .txt для экспорта в Word.");
      return;
    }
    exporting = true;
    setEditorBackgroundTask("word-export", { title: "Экспорт в Word", text: path.basename(document.uri.fsPath) });
    update();
    try {
      const result = await exportTranscript(document.uri.fsPath, document.getText());
      if (result) {
        void vscode.window.showInformationMessage(
          `«${path.basename(result.outputPath)}» на рабочем столе. СБП в буфере: ${result.characters}.`,
          "Открыть Word",
        ).then((action) => {
          if (action === "Открыть Word") return vscode.env.openExternal(vscode.Uri.file(result.outputPath));
        });
      }
    } catch (error) {
      void vscode.window.showErrorMessage(error.message);
    } finally {
      exporting = false;
      setEditorBackgroundTask("word-export");
      update();
    }
  });

  context.subscriptions.push(item, command, vscode.window.onDidChangeActiveTextEditor(update));
  update();
}

module.exports = { registerWordExport };
