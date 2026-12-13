const vscode = require("vscode");
const { canExportFinishedTranscript, exportFinishedTranscript } = require("./typemate-job-actions");
const { findTranscriptPlaybackMarks, listenToNextUnclearMark } = require("./vlc-timecode-links");
const { getNavigableDocumentProblems } = require("./problem-document-problems");
const { PROBLEM_KIND_UNKNOWN_SPEAKER_NAME } = require("./problem-shared");
const { formatProblemSummary } = require("./problem-collection");
const { getSageScanProgress } = require("./sage-correction-problems");

function readUnnamedSpeakers(document, unknownSpeakers) {
  const lines = new Set(unknownSpeakers.map(({ start }) => start.line));
  const unnamed = [];
  for (let line = 0; line < document.lineCount; line += 1) {
    if (lines.has(line)) continue;
    const { text } = document.lineAt(line);
    const match = /^([ \t]*)(Респондент[ \t]+\d{1,3})(?=[ \t]*:)/iu.exec(text);
    if (match) {
      const start = match[1].length;
      unnamed.push({ label: match[2], line, start, end: start + match[2].length, detail: text.trim().slice(0, 110) });
    }
  }
  return unnamed;
}

function reviewMarkerItem(mark) {
  return {
    label: mark.label,
    description: `Строка ${mark.line + 1}`,
    detail: mark.detail,
    position: { start: [mark.line, mark.start], end: [mark.line, mark.end] },
  };
}

function reviewProblemItem(problem) {
  return {
    label: formatProblemSummary(problem),
    description: `Строка ${problem.start.line + 1}`,
    position: { start: [problem.start.line, problem.start.character], end: [problem.end.line, problem.end.character] },
  };
}

async function showTranscriptPreflight() {
  const editor = vscode.window.activeTextEditor;
  const document = editor?.document;
  if (!canExportFinishedTranscript(document)) {
    vscode.window.setStatusBarMessage("Откройте рабочий TXT, чтобы проверить его перед сдачей.", 2400);
    return false;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const version = document.version;
  const marks = findTranscriptPlaybackMarks(document).filter((mark) => mark.unclear);
  // The final check includes the paragraph under the caret.
  const problems = getNavigableDocumentProblems(document, undefined, config);
  const unknownSpeakers = problems.filter((problem) => problem.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME);
  const unnamed = readUnnamedSpeakers(document, unknownSpeakers);
  const corrections = problems.filter((problem) => problem.kind !== PROBLEM_KIND_UNKNOWN_SPEAKER_NAME);
  const progress = getSageScanProgress(document, config);
  const items = [{ label: "$(save-as) Сохранить копию TXT для сдачи…", action: "save" }];
  if (marks.length) {
    items.push({ label: "$(unmute) Прослушать следующий неразборчивый фрагмент", action: "listen" });
  }
  if (progress.visible && !progress.completed && !progress.active) {
    items.push({ label: progress.paused ? "$(sparkle) Продолжить ИИ-проверку" : "$(sparkle) Запустить ИИ-проверку", action: "scan" });
  } else if (progress.active) {
    items.push({ label: `$(sync) ИИ-проверка идёт · ${progress.scanned}/${progress.total}`, action: "status" });
  }
  const separator = vscode.QuickPickItemKind.Separator;
  for (const [label, group] of [
    ["Неразборчивые фрагменты", marks.map(reviewMarkerItem)],
    ["Замечания", corrections.map(reviewProblemItem)],
    ["Метки участников для проверки", [...unknownSpeakers.map(reviewProblemItem), ...unnamed.map(reviewMarkerItem)]],
  ]) {
    if (group.length) items.push({ label: `${label} · ${group.length}`, kind: separator }, ...group);
  }

  const picked = await vscode.window.showQuickPick(items, {
    title: "Проверка перед сдачей",
    placeHolder: `НРЗБ ${marks.length} · замечания ${corrections.length} · метки участников ${unknownSpeakers.length + unnamed.length}`,
    matchOnDescription: true,
    matchOnDetail: true,
  });
  if (!picked || vscode.window.activeTextEditor !== editor) return false;
  if (document.version !== version) {
    vscode.window.setStatusBarMessage("Текст обновился. Откройте проверку перед сдачей ещё раз.", 2800);
    return false;
  }
  if (picked.action === "save") return exportFinishedTranscript();
  if (picked.action === "listen") return listenToNextUnclearMark();
  if (picked.action === "scan") return vscode.commands.executeCommand("typemate.rescanCurrentDocument");
  if (picked.position) {
    editor.selection = new vscode.Selection(...picked.position.start, ...picked.position.end);
    editor.revealRange(editor.selection, vscode.TextEditorRevealType.InCenterIfOutsideViewport);
    return true;
  }
  return false;
}

module.exports = { showTranscriptPreflight };
