const vscode = require("vscode");
const { RIGHT_STATUS_PRIORITY } = require("./status-bar-order");
const { setForegroundEditorTask } = require("./background-tasks");
const { sanitizeStatusBarText, truncateStatusBarText } = require("./hotstring-hints");
const {
  correctionAccentColor, getLastSageAutocorrectStatus, registerCorrectionMessages, showCorrectionReplacement,
} = require("./sage-autocorrect-feedback");
const { canExportFinishedTranscript } = require("./typemate-job-actions");
const {
  PROBLEM_STATUS_FRAGMENT_COLOR,
  comparePositions,
  documentProblemDocumentId,
  findProblemAtPosition,
  formatProblemStatusBarText,
  formatNoProblemStatusBarTooltip,
  formatProblemStatusPrevText,
  formatProblemStatusNextText,
  formatProblemStatusSkipText,
  formatKeybindingLabel,
  getProblemNavigationKeybindings,
  formatProblemSummary,
  formatProblemStatusBarFragment,
  getSageScanProgress,
  shouldScanDocument,
} = require("./problems");
const {
  getNavigationConfig, getNavigatedProblem, getProblemReviewOutcome, isAtProblemReviewEnd,
} = require("./problem-navigation-shared");
const { getNavigableDocumentProblems, getSageReviewProblems, otherReviewProblems, exactSelectedProblem, readDismissedProblemKeys } = require("./problem-document-problems");
const { getLastProblemSkipSignature, getProblemReviewOffset, getProblemSkipUndo } = require("./problem-review-state");
const { setCurrentProblemHighlight, clearCurrentProblemHighlight } = require("./problem-highlight");
const { buildProblemSuggestions } = require("./problem-fix-utils");
const { RUSSIAN_SPELLING_SOURCE } = require("./russian-spelling-problems");
const { hideVlcSelectionSeekStatusBar } = require("./vlc-timecode-links");

let typeMateAutocorrectStatusBar = null;
let typeMateProblemCountStatusBar = null;
let typeMateProblemFragmentStatusBar = null;
let typeMateProblemFixStatusBar = null;
let typeMateProblemExceptionStatusBar = null;
let typeMateProblemPrevStatusBar = null;
let typeMateProblemSkipStatusBar = null;
let typeMateProblemMenuStatusBar = null;
let typeMateOtherProblemsStatusBar = null;
let typeMateSageScanStatusBar = null;
let typeMateSageRestartStatusBar = null;
let typeMateSageClearStatusBar = null;

const PROBLEM_STATUS_DISPLAY_MODE_FIRST = "first";
const PROBLEM_STATUS_DISPLAY_MODE_LAST = "last";

let reviewActions;
let renderedReview;

function otherProblemsLabel(count) {
  return `Остальные замечания: ${count}`;
}

function problemStatusDisplayModeLabel(mode = PROBLEM_STATUS_DISPLAY_MODE_LAST) {
  return mode === PROBLEM_STATUS_DISPLAY_MODE_LAST ? "снизу-вверх" : "сверху-вниз";
}

function getProblemStatusDisplayMode() {
  return PROBLEM_STATUS_DISPLAY_MODE_LAST;
}

function isProblemStatusDisplayModeLast() {
  return true;
}

async function updateProblemStatusBarEnabled(config, enabled) {
  if (!config || typeof config.update !== "function") {
    return false;
  }

  await config.update("problemStatusBarEnabled", enabled, vscode.ConfigurationTarget.Global);
  return true;
}

async function showProblemStatusMenu() {
  const config = vscode.workspace.getConfiguration("typemate");
  const enabled = config.get("problemStatusBarEnabled", true);
  const editor = vscode.window.activeTextEditor;
  const document = editor?.document;
  const items = [];

  if (enabled) {
    const canScan = shouldScanDocument(document);
    const problems = canScan ? getNavigableDocumentProblems(document, editor, config) : [];
    const others = otherReviewProblems(problems);
    const progress = canScan && getSageScanProgress(document, config);
    if (problems.length && getSageReviewProblems(document, config).length) {
      items.push({ label: "$(sparkle) Разобрать ИИ-замечания…", command: "typemate.reviewSageCorrections" });
    }
    if (others.length) {
      items.push({ label: "$(list-unordered) " + otherProblemsLabel(others.length), description: "Проверки без ИИ", command: "typemate.reviewOtherProblems" });
    }
    items.push({ label: "$(book) Словарь и автозамены…", command: "typemate.showDictionaryMenu" });
    if (progress?.visible) {
      const label = progress.active ? "$(debug-pause) Приостановить ИИ-проверку" :
        progress.paused ? "$(debug-continue) Продолжить ИИ-проверку" : "$(sparkle) Запустить ИИ-проверку";
      items.push({ label, command: "typemate.rescanCurrentDocument" });
    }
    if (problems.length) {
      items.push({ label: "Переходы и исправления", kind: vscode.QuickPickItemKind.Separator });
      const { atEnd, displayed, armed, index, prevIndex, nextIndex } = problemNavigationTargets(problems, editor);
      const position = (i) => `${i + 1} из ${problems.length}`;
      if (problems.length > 1) {
        items.push({ label: "$(chevron-left) Предыдущее замечание", description: position(prevIndex), command: "typemate.gotoPrevProblem" });
      }
      if (!armed || problems.length > 1) {
        items.push({
          label: armed ? "$(chevron-right) Следующее замечание" : "$(chevron-right) Открыть замечание",
          description: position(nextIndex),
          action: "displayed",
          target: problemReviewTarget(document, displayed, false),
        });
      }
      if (!atEnd) {
        items.push({ label: "$(lightbulb) Действия с текущим замечанием", description: position(index), command: "typemate.showCurrentProblemActions" });
      }
      if (armed) {
        items.push({
          label: "$(debug-step-over) Пропустить замечание",
          description: "Скрыть совпадающие замечания в этом файле",
          action: "displayed",
          target: problemReviewTarget(document, armed, true),
        });
      }
      if (problems.length > 1 && nextIndex !== 0) {
        items.push({ label: "$(debug-restart) Начать вычитку с первого замечания", action: "first" });
      }
    }
    if (document && getProblemReviewOffset(document) !== null) {
      items.push({
        label: "$(arrow-right) Продолжить вычитку с сохранённого места",
        action: "saved",
      });
    }
    const hasSkip = document && getLastProblemSkipSignature(document);
    if (hasSkip) {
      items.push({ label: "$(discard) Отменить последний пропуск", action: "undo-skip" });
    }
    if (hasSkip || (document && readDismissedProblemKeys(document).size)) {
      items.push({ label: "$(history) Вернуть все пропущенные замечания", action: "restore-skips" });
    }
    if (canExportFinishedTranscript(document)) {
      items.push({ label: "Текст", kind: vscode.QuickPickItemKind.Separator });
      items.push({ label: "$(tasklist) Проверка перед сдачей…", command: "typemate.showTranscriptPreflight" });
      items.push({ label: "$(play) Открыть запись в VLC", command: "typemate.openTranscriptMediaInVlc" });
      items.push({ label: "$(unmute) Прослушать следующий неразборчивый фрагмент", command: "typemate.listenToNextUnclearMark" });
      items.push({ label: "$(bookmark) Прослушать фрагмент по метке…", command: "typemate.listenToTranscriptMarks" });
    }
    items.push({ label: "Интерфейс", kind: vscode.QuickPickItemKind.Separator });
    items.push({
      label: "$(eye-closed) Скрыть замечания в строке состояния",
      description: "Счётчик и кнопки вычитки",
      action: "hide",
    });
  } else {
    items.push({
      label: "$(eye) Показать замечания в строке состояния",
      description: "Счётчик и кнопки вычитки",
      action: "show",
    });
  }

  const picked = await vscode.window.showQuickPick(items, {
    title: "Вычитка · TypeMate",
    placeHolder: "Найти действие",
    matchOnDescription: true,
  });
  if (!picked) {
    return false;
  }

  if (picked.action === "hide" || picked.action === "show") {
    const nextEnabled = picked.action === "show";
    const updated = await updateProblemStatusBarEnabled(config, nextEnabled);
    if (updated) {
      updateProblemStatusBars();
      vscode.window.setStatusBarMessage(
        nextEnabled
          ? "Замечания видны в строке состояния."
          : "Замечания скрыты в строке состояния.",
        1800,
      );
    }
    return updated;
  }

  if (vscode.window.activeTextEditor?.document !== document) {
    return false;
  }
  if (picked.command) {
    return vscode.commands.executeCommand(picked.command);
  }
  if (picked.action === "first" || picked.action === "saved" || picked.action === "displayed") {
    return reviewActions?.advanceProblemReview(picked.action, picked.target);
  }
  if (picked.action === "undo-skip") {
    return reviewActions?.undoProblemSkip(true);
  }
  if (picked.action === "restore-skips") {
    return reviewActions?.restoreDismissedProblemsForActiveDocument();
  }
  return false;
}

function registerProblemStatusBars(context, actions) {
  const navigationConfig = getNavigationConfig();
  if (typeof navigationConfig.createStatusBarItem !== "function") {
    return;
  }
  const createStatusBarItem = navigationConfig.createStatusBarItem;
  registerCorrectionMessages(context);
  if (actions && !reviewActions && typeof vscode.commands.registerCommand === "function") {
    context.subscriptions.push(
      vscode.commands.registerCommand("typemate.reviewSageCorrections", () => actions.showReview("sage")),
      vscode.commands.registerCommand("typemate.reviewOtherProblems", () => actions.showReview("other")),
      vscode.commands.registerCommand("typemate.toggleProblemNav", (target) => actions.advanceProblemReview("displayed", target)),
      vscode.commands.registerCommand("typemate.undoProblemSkip", () => actions.undoProblemSkip()),
      vscode.commands.registerCommand("typemate.restoreLastProblemSkip", () => actions.undoProblemSkip(true)),
    );
  }
  reviewActions = actions;
  typeMateAutocorrectStatusBar = createStatusBarItem(context, {
    id: "typemate.autocorrect",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.autocorrect,
    name: "TypeMate · Последняя автозамена",
  });
  typeMateProblemFragmentStatusBar = createStatusBarItem(context, {
    id: "typemate.problemFragment",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.problemFragment,
    name: "TypeMate · Текущее замечание",
    command: "typemate.showCurrentProblemActions",
  });
  typeMateProblemExceptionStatusBar = createStatusBarItem(context, {
    id: "typemate.problemException",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.problemException,
    name: "TypeMate · Добавить исключение",
  });
  typeMateProblemFixStatusBar = createStatusBarItem(context, {
    id: "typemate.problemFix",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.problemFix,
    name: "TypeMate · Исправить замечание",
    command: "typemate.fixCurrentProblem",
  });
  // Keep both arrows anchored when the optional skip action appears.
  typeMateProblemPrevStatusBar = createStatusBarItem(context, {
    id: "typemate.problemPrev",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.problemPrev,
    name: "TypeMate · Предыдущее замечание",
    command: "typemate.gotoPrevProblem",
  });
  typeMateProblemSkipStatusBar = createStatusBarItem(context, {
    id: "typemate.problemSkip",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.problemSkip,
    name: "TypeMate · Пропустить замечание",
  });
  typeMateProblemSkipStatusBar.accessibilityInformation = { label: "Пропустить совпадающие замечания в этом файле", role: "button" };
  typeMateProblemCountStatusBar = createStatusBarItem(context, {
    id: "typemate.problemCount",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.problemCount,
    name: "TypeMate · Счётчик замечаний",
    command: "typemate.toggleProblemNav",
  });
  typeMateProblemMenuStatusBar = createStatusBarItem(context, {
    id: "typemate.problemMenu",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.problemMenu,
    name: "TypeMate · Вычитка текста",
    command: "typemate.showProblemStatusMenu",
  });
  typeMateProblemMenuStatusBar.accessibilityInformation = { label: "Действия вычитки", role: "button" };
  typeMateOtherProblemsStatusBar = createStatusBarItem(context, {
    id: "typemate.otherProblems",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.otherProblems,
    name: "TypeMate · Остальные замечания",
    command: "typemate.reviewOtherProblems",
  });
  typeMateSageScanStatusBar = createStatusBarItem(context, {
    id: "typemate.sageScan",
    alignment: vscode.StatusBarAlignment.Right,
    // VS Code clips the leftmost right-aligned items first. Keep the primary
    // control to the right of restart and clear, anchored across pause/resume.
    priority: RIGHT_STATUS_PRIORITY.sageScan,
    name: "TypeMate · ИИ-проверка",
    command: "typemate.rescanCurrentDocument",
  });
  typeMateSageRestartStatusBar = createStatusBarItem(context, {
    id: "typemate.sageRestart",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.sageRestart,
    name: "TypeMate · Перезапустить ИИ-проверку",
    command: "typemate.restartSageDocumentScan",
  });
  typeMateSageClearStatusBar = createStatusBarItem(context, {
    id: "typemate.sageClear",
    alignment: vscode.StatusBarAlignment.Right,
    priority: RIGHT_STATUS_PRIORITY.sageClear,
    name: "TypeMate · Убрать отметки ИИ-проверки",
    command: "typemate.clearSageDocumentProblems",
  });
}

function showStatusBarItem(item, options) {
  item.text = options.text;
  item.tooltip = options.tooltip;
  item.color = options.color;
  item.backgroundColor = options.backgroundColor;
  item.show();
}

function hideStatusBarItems(items) {
  if (items.includes(typeMateSageScanStatusBar)) setForegroundEditorTask();
  if (items.includes(typeMateProblemFragmentStatusBar)) {
    renderedReview = undefined;
  }
  items.filter(Boolean).forEach((item) => item.hide());
}

function problemStatusBarItems() {
  return [
    typeMateAutocorrectStatusBar,
    typeMateProblemPrevStatusBar,
    typeMateProblemCountStatusBar,
    typeMateProblemMenuStatusBar,
    typeMateOtherProblemsStatusBar,
    typeMateProblemSkipStatusBar,
    ...problemReviewItems(),
  ];
}

function problemReviewItems() {
  return [typeMateProblemFragmentStatusBar, typeMateProblemExceptionStatusBar, typeMateProblemFixStatusBar];
}

function sageStatusBarItems() {
  return [typeMateSageScanStatusBar, typeMateSageRestartStatusBar, typeMateSageClearStatusBar];
}

function auxiliaryStatusBarItems() {
  return [...problemStatusBarItems(), ...sageStatusBarItems()];
}

function hasProblemStatusBarItems() {
  return problemStatusBarItems().every(Boolean);
}

function renderAutocorrectStatus() {
  if (!typeMateAutocorrectStatusBar) {
    return;
  }
  const status = getLastSageAutocorrectStatus();
  if (!status) {
    typeMateAutocorrectStatusBar.hide();
    return;
  }
  showStatusBarItem(typeMateAutocorrectStatusBar, {
    text: status.text,
    tooltip: status.tooltip,
    color: status.color,
  });
}

function updateProblemStatusBars() {
  if (!hasProblemStatusBarItems()) {
    return;
  }
  const navigationConfig = getNavigationConfig();
  if (navigationConfig.shouldHideTypeMateAuxiliaryStatus()) {
    hideAuxiliaryStatusBars();
    return;
  }
  const editor = vscode.window.activeTextEditor;
  const config = vscode.workspace.getConfiguration("typemate");
  if (!editor || !shouldScanDocument(editor.document)) {
    hideAuxiliaryStatusBars();
    return;
  }
  const progress = getSageScanProgress(editor.document, config);
  updateSageScanStatusBar(editor, config, progress);
  if (!config.get("problemStatusBarEnabled", true)) {
    hideProblemStatusBars();
    return;
  }
  renderAutocorrectStatus();
  showStatusBarItem(typeMateProblemMenuStatusBar, {
    text: "$(checklist) Вычитка",
    tooltip: "Открыть меню вычитки, вернуть пропуски или проверить текст перед сдачей.",
  });
  const scanUnfinished = progress.active || progress.paused || Boolean(progress.error);
  const navigableProblems = getNavigableDocumentProblems(editor.document, editor, config);
  const countOther = otherReviewProblems(navigableProblems).length;
  if (countOther) {
    const label = otherProblemsLabel(countOther);
    const tooltip = "Нажмите, чтобы посмотреть результаты проверок без ИИ и варианты исправления.";
    typeMateOtherProblemsStatusBar.accessibilityInformation = { label: label + ". " + tooltip, role: "button" };
    showStatusBarItem(typeMateOtherProblemsStatusBar, { text: "$(list-unordered) " + label, tooltip });
  } else {
    typeMateOtherProblemsStatusBar.hide();
  }
  const outcome = getProblemReviewOutcome(editor);
  const undoHint = getProblemSkipUndo(editor.document) ? "Ctrl+Z вернёт пропущенное." : "";
  const undoTooltip = undoHint ? "\n" + undoHint : "";
  if (!navigableProblems.length) {
    clearCurrentProblemHighlight();
    const saveReady = progress.completed && !scanUnfinished && canExportFinishedTranscript(editor.document);
    typeMateProblemCountStatusBar.command = saveReady ? "typemate.showTranscriptPreflight" : undefined;
    typeMateProblemCountStatusBar.accessibilityInformation = {
      label: [scanUnfinished ? "Пока нет замечаний." : "Нет открытых замечаний.",
        saveReady ? "Открыть проверку перед сдачей." : "", undoHint].filter(Boolean).join(" "),
      ...(saveReady ? { role: "button" } : {}),
    };
    showStatusBarItem(typeMateProblemCountStatusBar, {
      text: scanUnfinished ? "0" : "$(check) 0",
      tooltip: (scanUnfinished ? "Пока нет замечаний. Статус проверки указан рядом." : formatNoProblemStatusBarTooltip()) +
        (saveReady ? "\nНажмите, чтобы открыть проверку перед сдачей." : "") + undoTooltip,
      color: new vscode.ThemeColor(scanUnfinished ? "statusBar.foreground" : "charts.green"),
    });
    typeMateProblemPrevStatusBar.hide();
    typeMateProblemSkipStatusBar.hide();
    renderProblemReviewFeedback(outcome?.feedback);
    return;
  }
  const targets = problemNavigationTargets(navigableProblems, editor);
  if (targets.selected) hideVlcSelectionSeekStatusBar();
  renderProblemNavigation(editor.document, navigableProblems, targets, config, undoTooltip);
  const reviewedProblem = targets.selected || targets.armed;
  if (!reviewedProblem) {
    clearCurrentProblemHighlight();
    renderProblemReviewFeedback(outcome?.feedback);
    return;
  }
  setCurrentProblemHighlight(editor, reviewedProblem);
  renderProblemReviewActions(editor.document, reviewedProblem);
}

// Until a remark is explicitly visited, forward opens the displayed one.
// After a visit it advances. The two arrows wrap without dismissing anything.
function problemNavigationTargets(problems, editor) {
  if (!problems.length) return {};
  const atEnd = isAtProblemReviewEnd(problems, editor);
  const selected = atEnd ? null : exactSelectedProblem(editor, problems);
  const armed = atEnd ? null : resolveArmedReviewProblem(problems, editor, selected);
  const displayed = atEnd ? problems[0] : selected || armed || resolveProblemStatusDisplayProblem(problems, editor);
  const index = problems.indexOf(displayed);
  const nextIndex = armed ? (index + 1) % problems.length : index;
  const prevIndex = index > 0 ? index - 1 : problems.length - 1;
  return { atEnd, selected, armed, displayed, index, nextIndex, prevIndex };
}

function renderProblemNavigation(document, problems, targets, config, undoTooltip) {
  const { atEnd, armed, displayed, index, nextIndex, prevIndex } = targets;
  const total = problems.length;
  const keys = getProblemNavigationKeybindings(config);
  const showActions = total === 1 && Boolean(armed);
  const forward = !armed ? "Открыть замечание" : nextIndex === 0 ? "К первому замечанию" : "Следующее замечание";
  const title = showActions ? "Показать варианты исправления" :
    `${forward} · ${nextIndex + 1} из ${total} (${formatKeybindingLabel(keys.next)})`;
  const hint = atEnd ? "\nВсе оставшиеся замечания выше курсора." : "";
  // A queued arrow click steps from the latest selection, even when the
  // renderer hasn't received the new ordinal yet. Actions stay tied to a key.
  const target = showActions
    ? { ...problemReviewTarget(document, displayed, false), actions: true }
    : { documentId: documentProblemDocumentId(document), version: document.version, step: true };
  typeMateProblemCountStatusBar.command = { command: "typemate.toggleProblemNav", title, arguments: [target] };
  typeMateProblemCountStatusBar.accessibilityInformation = {
    label: showActions ? "Единственное замечание. " + title : title + hint,
    role: "button",
  };
  // Reserve the digit width of the total so 9/12 → 10/12 keeps Back still.
  const position = formatProblemStatusBarText(problems, index).padStart(String(total).length * 2 + 1, "\u2007");
  let icon = formatProblemStatusNextText();
  if (total === 1) icon = showActions ? "$(lightbulb)" : atEnd ? "$(arrow-up)" : "$(arrow-down)";
  showStatusBarItem(typeMateProblemCountStatusBar, {
    text: `${position} ${icon}`,
    tooltip: title + hint + undoTooltip,
    color: atEnd ? undefined : new vscode.ThemeColor("charts.red"),
  });
  if (total > 1) {
    const back = index === 0 ? "К последнему замечанию" : "Предыдущее замечание";
    const tooltip = `${back} · ${prevIndex + 1} из ${total} (${formatKeybindingLabel(keys.prev)})`;
    typeMateProblemPrevStatusBar.accessibilityInformation = { label: tooltip, role: "button" };
    showStatusBarItem(typeMateProblemPrevStatusBar, { text: formatProblemStatusPrevText(), tooltip });
  } else {
    typeMateProblemPrevStatusBar.hide();
  }
  if (armed) {
    typeMateProblemSkipStatusBar.command = {
      command: "typemate.toggleProblemNav",
      title: "Пропустить замечание",
      arguments: [problemReviewTarget(document, armed, true)],
    };
    showStatusBarItem(typeMateProblemSkipStatusBar, {
      text: formatProblemStatusSkipText(),
      tooltip: `Скрыть совпадающие замечания в этом файле (${formatKeybindingLabel(keys.dismiss)}). Ctrl+Z вернёт пропущенное.`,
    });
  } else {
    typeMateProblemSkipStatusBar.hide();
  }
}

function problemReviewTarget(document, problem, skip) {
  return {
    documentId: documentProblemDocumentId(document),
    version: document.version,
    problemKey: problem.key,
    skip,
  };
}

function compactReviewText(value, limit = 29) {
  return truncateStatusBarText(sanitizeStatusBarText(value).replace(/\s+/gu, " "), limit);
}

function renderProblemReviewFeedback(feedback) {
  renderedReview = undefined;
  hideStatusBarItems([typeMateProblemExceptionStatusBar, typeMateProblemFixStatusBar]);
  if (!feedback) {
    typeMateProblemFragmentStatusBar.hide();
    return;
  }
  if (typeof feedback !== "string") {
    showCorrectionReplacement(typeMateProblemFragmentStatusBar, typeMateProblemFixStatusBar, feedback);
    return;
  }
  typeMateProblemFragmentStatusBar.command = undefined;
  showStatusBarItem(typeMateProblemFragmentStatusBar, {
    text: "$(check) " + compactReviewText(feedback, 40),
    tooltip: feedback,
    color: /^(?:Исправлено|Фрагмент удалён)/u.test(feedback) ? correctionAccentColor() : new vscode.ThemeColor("charts.green"),
  });
}

function directFixPresentation(fragment, { id, label, replacement }) {
  if (id === "append-period") return { text: "Поставить точку", tooltip: label };
  if (id === "remove-duplicate") return { text: "Убрать повтор", tooltip: label };
  if (id === "remove-terminal-separator" || id === "remove-trailing-separator") {
    return { text: "Убрать лишний знак", tooltip: label };
  }
  if (!replacement) return { text: "Удалить", tooltip: "Удалить отмеченный фрагмент" };
  return { text: "→ " + replacement, tooltip: `Заменить «${fragment}» на «${replacement}»` };
}

function renderProblemReviewActions(document, problem) {
  if (renderedReview?.document === document && renderedReview.version === document.version &&
      renderedReview.problem === problem) {
    return;
  }
  renderedReview = { document, version: document.version, problem };
  const actionTooltip = formatProblemSummary(problem) + "\nНажмите, чтобы увидеть все варианты.";
  const fragment = formatProblemStatusBarFragment(problem) || problem.title;
  const suggestions = buildProblemSuggestions(document, problem);
  const spelling = problem.source === RUSSIAN_SPELLING_SOURCE;
  // Match keyboard review. Uncertain spelling and competing fixes require a choice.
  const suggestion = suggestions.length === 1 ? suggestions[0] : null;
  const directFix = suggestion && !suggestion.requiresSelection && (!suggestion.replacement || compactReviewText(suggestion.replacement) === suggestion.replacement);
  if (directFix) {
    const presentation = directFixPresentation(fragment, suggestion);
    typeMateProblemFragmentStatusBar.command = {
      command: "typemate.fixProblem", title: presentation.tooltip,
      arguments: [documentProblemDocumentId(document), problem.key, suggestion.id, document.version],
    };
    showStatusBarItem(typeMateProblemFragmentStatusBar, {
      ...presentation,
      color: new vscode.ThemeColor("charts.green"),
    });
  } else {
    typeMateProblemFragmentStatusBar.command = "typemate.showCurrentProblemActions";
    showStatusBarItem(typeMateProblemFragmentStatusBar, {
      text: suggestions.length ? "Варианты $(chevron-down)" : compactReviewText(fragment),
      tooltip: actionTooltip,
      color: suggestions.length ? undefined : new vscode.ThemeColor(PROBLEM_STATUS_FRAGMENT_COLOR),
    });
  }
  const exception = reviewActions?.reviewExceptionCommand(document, problem);
  if (exception) {
    typeMateProblemExceptionStatusBar.command = exception;
    showStatusBarItem(typeMateProblemExceptionStatusBar, {
      text: exception.command === "typemate.addSpeakerNameToDictionary" ? "В словарь имён"
        : exception.command === "typemate.addWordToDictionary" ? "В словарь" : "В исключения",
      tooltip: exception.title,
    });
  } else {
    typeMateProblemExceptionStatusBar.hide();
  }
  if (directFix && spelling) {
    typeMateProblemFixStatusBar.command = "typemate.showCurrentProblemActions";
    showStatusBarItem(typeMateProblemFixStatusBar, {
      text: "Варианты $(chevron-down)",
      tooltip: actionTooltip,
    });
  } else {
    typeMateProblemFixStatusBar.hide();
  }
}

function updateSageScanStatusBar(editor, config, progress = getSageScanProgress(editor.document, config)) {
  if (!typeMateSageScanStatusBar) {
    return;
  }
  if (!progress.visible) {
    hideStatusBarItems(sageStatusBarItems());
    return;
  }
  setForegroundEditorTask(editor.document);
  if (progress.completed && progress.problemCount > 0) {
    const settings = config || vscode.workspace.getConfiguration("typemate");
    progress = { ...progress, problemCount: getSageReviewProblems(editor.document, settings).length };
  }
  typeMateSageScanStatusBar.command = progress.completed && !progress.error && progress.problemCount > 0
    ? "typemate.reviewSageCorrections" : "typemate.rescanCurrentDocument";
  const tooltip = formatSageScanTooltip(progress);
  typeMateSageScanStatusBar.accessibilityInformation = { label: tooltip.replaceAll("\n", " "), role: "button" };
  showStatusBarItem(typeMateSageScanStatusBar, {
    text: formatSageScanStatusText(progress),
    tooltip,
    color: new vscode.ThemeColor(progress.active ? "charts.yellow" : "statusBar.foreground"),
  });
  const showActions = progress.started && !progress.active && (progress.total > 0 || progress.problemCount > 0);
  if (typeMateSageRestartStatusBar && showActions) {
    showStatusBarItem(typeMateSageRestartStatusBar, {
      text: "$(debug-restart)",
      tooltip: formatSageRestartTooltip(progress),
      color: new vscode.ThemeColor("statusBar.foreground"),
    });
  } else if (typeMateSageRestartStatusBar) {
    typeMateSageRestartStatusBar.hide();
  }
  if (typeMateSageClearStatusBar && showActions) {
    showStatusBarItem(typeMateSageClearStatusBar, {
      text: "$(clear-all)",
      tooltip: "Сбросить прогресс и убрать отметки ИИ-проверки в текущем файле.",
      color: new vscode.ThemeColor("statusBar.foreground"),
    });
  } else if (typeMateSageClearStatusBar) {
    typeMateSageClearStatusBar.hide();
  }
}

function formatSageScanStatusText(progress) {
  const { scanned, total, problemCount = 0 } = progress;
  if (progress.active) {
    if (progress.stallHint) return "$(sync~spin) ИИ: ожидание…";
    if (progress.processingIndex < 0 && progress.waitingSince) {
      return progress.error
        ? "$(sync~spin) ИИ: восстановление…"
        : "$(sync~spin) ИИ: подготовка…";
    }
    return `$(sync~spin) ИИ ${scanned}/${total}`;
  }
  if (progress.paused) {
    return `$(debug-pause) ИИ ${scanned}/${total}`;
  }
  if (progress.error) {
    return scanned > 0 ? `$(error) ИИ ${scanned}/${total}` : "$(error) Сбой ИИ";
  }
  if (progress.completed) {
    if (!total && !problemCount) return "$(info) ИИ: нет текста";
    return problemCount > 0 ? `$(sparkle) ИИ-замечаний: ${problemCount}` : "$(check) ИИ: готово";
  }
  return "$(sparkle) ИИ-проверка";
}

function formatSageScanTooltip(progress) {
  const checked = `Проверено фрагментов: ${progress.scanned}/${progress.total}.`;
  if (progress.active) {
    let detail = progress.scope === "sentence" ? "Идёт ИИ-проверка по предложениям." : "Идёт ИИ-проверка по абзацам.";
    if (progress.stallHint) {
      detail = "ИИ-проверка ждёт ответа сервиса. Это занимает больше времени, чем обычно.";
    } else if (progress.processingIndex < 0 && progress.waitingSince) {
      detail = progress.error ? "Восстанавливаем ИИ-проверку после сбоя." : "Готовим локальную модель к ИИ-проверке.";
    }
    return [detail, checked, "Нажмите, чтобы приостановить проверку. На паузе доступны перезапуск и сброс."].join("\n");
  }
  if (progress.paused) {
    return ["ИИ-проверка на паузе.", checked, "Нажмите, чтобы продолжить с места остановки."].join("\n");
  }
  if (progress.completed) {
    if (!progress.error && !progress.total && !progress.problemCount) {
      return "Нет подходящих фрагментов для ИИ-проверки. Добавьте текст и нажмите, чтобы проверить его.";
    }
    const result = progress.scanned ? "ИИ-проверка завершена частично." : "Сбой ИИ-проверки.";
    return [
      progress.error ? result + " " + progress.error : "ИИ-проверка завершена.",
      `${checked} Замечаний: ${progress.problemCount || 0}.`,
      progress.error
        ? "Нажмите, чтобы снова проверить пропущенные и изменённые абзацы."
        : progress.problemCount
          ? "Нажмите, чтобы посмотреть правки, выбрать нужные и применить их."
          : "Нажмите, чтобы проверить добавленные или изменённые абзацы.",
      "Команда «Запустить ИИ-проверку заново» проверит документ с начала.",
    ].join("\n");
  }
  return "Запустить локальную ИИ-проверку открытой расшифровки.";
}

function formatSageRestartTooltip(progress) {
  const details = progress.total > 0 ? `Текущий прогресс: ${progress.scanned}/${progress.total}.` : "";
  return ["Запустить проверку заново с начала документа.", details].filter(Boolean).join("\n");
}

function resolveProblemStatusDisplayProblem(problems, editor, navigationState) {
  const items = Array.isArray(problems) ? problems : [];
  if (!items.length || !editor) {
    return null;
  }

  const position = editor.selection?.active;
  return exactSelectedProblem(editor, items) || getNavigatedProblem(items, editor, navigationState) ||
    (position && (findProblemAtPosition(items, position) ||
      items.find((problem) => comparePositions(problem.start, position) >= 0) || items[items.length - 1])) ||
    items[0];
}

function resolveArmedReviewProblem(problems, editor, selected = exactSelectedProblem(editor, problems)) {
  const navigated = getNavigatedProblem(problems, editor);
  return selected && selected !== navigated ? null : navigated;
}

function hideProblemStatusBars() {
  clearCurrentProblemHighlight();
  hideStatusBarItems(problemStatusBarItems());
}

function hideAuxiliaryStatusBars() {
  clearCurrentProblemHighlight();
  hideStatusBarItems(auxiliaryStatusBarItems());
}

function disposeProblemStatusBars() {
  setForegroundEditorTask();
  reviewActions = undefined;
  renderedReview = undefined;
  typeMateAutocorrectStatusBar = null;
  typeMateProblemCountStatusBar = null;
  typeMateProblemFragmentStatusBar = null;
  typeMateProblemFixStatusBar = null;
  typeMateProblemExceptionStatusBar = null;
  typeMateProblemPrevStatusBar = null;
  typeMateProblemSkipStatusBar = null;
  typeMateProblemMenuStatusBar = null;
  typeMateOtherProblemsStatusBar = null;
  typeMateSageScanStatusBar = null;
  typeMateSageRestartStatusBar = null;
  typeMateSageClearStatusBar = null;
}

module.exports = {
  registerProblemStatusBars,
  updateProblemStatusBars,
  hideProblemStatusBars,
  hideAuxiliaryStatusBars,
  disposeProblemStatusBars,
  showProblemStatusMenu,
  updateSageScanStatusBar,
  formatSageScanStatusText,
  formatSageScanTooltip,
  formatSageRestartTooltip,
  resolveProblemStatusDisplayProblem,
  resolveArmedReviewProblem,
  problemNavigationTargets,
  problemStatusDisplayModeLabel,
  getProblemStatusDisplayMode,
  isProblemStatusDisplayModeLast,
  PROBLEM_STATUS_DISPLAY_MODE_FIRST,
  PROBLEM_STATUS_DISPLAY_MODE_LAST,
};
