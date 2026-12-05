const vscode = require("vscode");
const {
  correctionAccentColor, getLastSageAutocorrectStatus, registerCorrectionMessages, showCorrectionReplacement,
} = require("./sage-autocorrect-feedback");
const { canExportFinishedTranscript } = require("./typemate-job-actions");
const { ADD_PARTICIPANT_NAMES_LABEL } = require("./participant-names-actions");
const {
  PROBLEM_STATUS_FRAGMENT_COLOR,
  comparePositions,
  documentProblemDocumentId,
  findProblemAtPosition,
  formatProblemStatusBarText,
  formatNoProblemStatusBarTooltip,
  formatProblemStatusPrevText,
  formatProblemNavigatePrevTooltip,
  formatProblemSummary,
  formatProblemStatusBarFragment,
  getSageScanProgress,
  shouldScanDocument,
} = require("./problems");
const { pluralRu } = require("./problem-shared");
const {
  getNavigationConfig, getNavigatedProblem, getProblemReviewOutcome, isAtProblemReviewEnd,
} = require("./problem-navigation-shared");
const { getNavigableDocumentProblems, exactSelectedProblem, readDismissedProblemKeys } = require("./problem-document-problems");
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
let typeMateSageScanStatusBar = null;
let typeMateSageRestartStatusBar = null;
let typeMateSageClearStatusBar = null;

const PROBLEM_STATUS_DISPLAY_MODE_FIRST = "first";
const PROBLEM_STATUS_DISPLAY_MODE_LAST = "last";

let reviewActions;
let renderedReview;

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
    const problems = shouldScanDocument(document) ? getNavigableDocumentProblems(document, editor, config) : [];
    const atEnd = isAtProblemReviewEnd(problems, editor);
    const problem = atEnd ? null : resolveProblemStatusDisplayProblem(problems, editor);
    if (problem) {
      const skip = resolveArmedReviewProblem(problems, editor) === problem;
      const position = `${problems.indexOf(problem) + 1} из ${problems.length}`;
      items.push({
        label: skip ? "$(debug-step-over) Пропустить замечание" : "$(chevron-right) Открыть замечание",
        description: skip ? `${position} · скрыть совпадающие замечания в этом файле` : position,
        action: "displayed",
        target: problemReviewTarget(document, problem, skip),
      });
      items.push({ label: "$(lightbulb) Действия с текущим замечанием", command: "typemate.showCurrentProblemActions" });
    }
    if (problems.length > 1 || (problems.length && atEnd)) {
      items.push({ label: "$(chevron-left) Предыдущее замечание", command: "typemate.gotoPrevProblem" });
    }
    if (problems.length) {
      items.push({ label: "$(debug-restart) Начать вычитку с первого замечания", action: "first" });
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
    if (shouldScanDocument(document)) {
      items.push({ label: `$(person-add) ${ADD_PARTICIPANT_NAMES_LABEL}`, command: "typemate.addParticipantNamesFromDocument" });
    }
    if (canExportFinishedTranscript(document)) {
      items.push({ label: "$(tasklist) Проверка перед сдачей…", command: "typemate.showTranscriptPreflight" });
      items.push({ label: "$(play) Прослушать следующий неразборчивый фрагмент", command: "typemate.listenToNextUnclearMark" });
      items.push({ label: "$(play) Прослушать фрагмент по метке…", command: "typemate.listenToTranscriptMarks" });
    }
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
    placeHolder: "Действия вычитки TypeMate",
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
      vscode.commands.registerCommand("typemate.toggleProblemNav", (target) => actions.advanceProblemReview("displayed", target)),
      vscode.commands.registerCommand("typemate.undoProblemSkip", () => actions.undoProblemSkip()),
      vscode.commands.registerCommand("typemate.restoreLastProblemSkip", () => actions.undoProblemSkip(true)),
    );
  }
  reviewActions = actions;
  typeMateAutocorrectStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10012,
    name: "TypeMate Last Autocorrect",
  });
  typeMateProblemFragmentStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10009,
    name: "TypeMate Current Problem Fragment",
    command: "typemate.showCurrentProblemActions",
  });
  typeMateProblemExceptionStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10007,
    name: "TypeMate Add Problem Exception",
  });
  typeMateProblemFixStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10008,
    name: "TypeMate Fix Current Problem",
    command: "typemate.fixCurrentProblem",
  });
  typeMateProblemPrevStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10005,
    name: "TypeMate Previous Problem",
    command: "typemate.gotoPrevProblem",
  });
  typeMateProblemPrevStatusBar.accessibilityInformation = { label: "Предыдущее замечание", role: "button" };
  typeMateProblemSkipStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10003,
    name: "TypeMate Skip Current Problem",
  });
  typeMateProblemSkipStatusBar.accessibilityInformation = { label: "Пропустить замечание", role: "button" };
  typeMateProblemCountStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10004,
    name: "TypeMate Document Problem Count",
    command: "typemate.toggleProblemNav",
  });
  typeMateProblemMenuStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10006,
    name: "TypeMate Review Actions",
    command: "typemate.showProblemStatusMenu",
  });
  typeMateProblemMenuStatusBar.accessibilityInformation = { label: "Действия вычитки", role: "button" };
  typeMateSageScanStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10019,
    name: "TypeMate Sage Manual Check",
    command: "typemate.rescanCurrentDocument",
  });
  typeMateSageRestartStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10018,
    name: "TypeMate Restart Sage Manual Check",
    command: "typemate.restartSageDocumentScan",
  });
  typeMateSageClearStatusBar = createStatusBarItem(context, {
    alignment: vscode.StatusBarAlignment.Right,
    priority: 10017,
    name: "TypeMate Clear Sage Highlights",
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
  typeMateProblemSkipStatusBar.hide();
  showStatusBarItem(typeMateProblemMenuStatusBar, {
    text: "$(ellipsis)",
    tooltip: "Действия вычитки",
  });
  const scanUnfinished = progress.active || progress.paused || Boolean(progress.error);
  const navigableProblems = getNavigableDocumentProblems(editor.document, editor, config);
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
    renderProblemReviewFeedback(outcome?.feedback);
    return;
  }
  if (isAtProblemReviewEnd(navigableProblems, editor, outcome)) {
    clearCurrentProblemHighlight();
    const count = navigableProblems.length;
    const actionLabel = "Открыть первое оставшееся замечание";
    const label = `${actionLabel}. Выше ${count} ${pluralRu(count, "замечание", "замечания", "замечаний")}.`;
    typeMateProblemCountStatusBar.command = {
      command: "typemate.toggleProblemNav",
      title: actionLabel,
      arguments: [problemReviewTarget(editor.document, navigableProblems[0], false)],
    };
    typeMateProblemCountStatusBar.accessibilityInformation = {
      label: undoHint ? `${label} ${undoHint}` : label,
      role: "button",
    };
    showStatusBarItem(typeMateProblemCountStatusBar, {
      text: `$(arrow-up) ${count} выше`,
      tooltip: label + " Стрелка влево откроет ближайшее замечание выше." + undoTooltip,
    });
    showStatusBarItem(typeMateProblemPrevStatusBar, {
      text: formatProblemStatusPrevText(),
      tooltip: formatProblemNavigatePrevTooltip(config),
    });
    renderProblemReviewFeedback(outcome?.feedback);
    return;
  }
  const selectedProblem = exactSelectedProblem(editor, navigableProblems);
  if (selectedProblem) {
    hideVlcSelectionSeekStatusBar();
  }
  const armedProblem = resolveArmedReviewProblem(navigableProblems, editor, selectedProblem);
  const reviewedProblem = selectedProblem || armedProblem;
  const displayProblem = reviewedProblem || resolveProblemStatusDisplayProblem(navigableProblems, editor);
  const displayIndex = navigableProblems.indexOf(displayProblem);
  const positionLabel = `${displayIndex + 1} из ${navigableProblems.length}`;
  const actionLabel = armedProblem ? "Следующее замечание" : `Открыть замечание ${positionLabel}`;
  typeMateProblemCountStatusBar.command = {
    command: "typemate.toggleProblemNav",
    title: actionLabel,
    arguments: [problemReviewTarget(editor.document, displayProblem, false)],
  };
  typeMateProblemCountStatusBar.accessibilityInformation = {
    label: undoHint ? `${actionLabel}. ${undoHint}` : actionLabel,
    role: "button",
  };
  const position = formatProblemStatusBarText(navigableProblems, displayIndex);
  showStatusBarItem(typeMateProblemCountStatusBar, {
    text: `${position} $(chevron-right)`,
    tooltip: actionLabel + "." + undoTooltip,
    color: new vscode.ThemeColor("charts.red"),
  });
  if (armedProblem) {
    typeMateProblemSkipStatusBar.command = {
      command: "typemate.toggleProblemNav",
      title: "Пропустить замечание",
      arguments: [problemReviewTarget(editor.document, armedProblem, true)],
    };
    showStatusBarItem(typeMateProblemSkipStatusBar, {
      text: "$(debug-step-over)",
      tooltip: "Скрыть совпадающие замечания в этом файле. Ctrl+Z вернёт пропущенное.",
    });
  }
  if (navigableProblems.length > 1) {
    showStatusBarItem(typeMateProblemPrevStatusBar, {
      text: formatProblemStatusPrevText(),
      tooltip: formatProblemNavigatePrevTooltip(config),
    });
  } else {
    typeMateProblemPrevStatusBar.hide();
  }
  if (!reviewedProblem) {
    clearCurrentProblemHighlight();
    renderProblemReviewFeedback(outcome?.feedback);
    return;
  }
  setCurrentProblemHighlight(editor, reviewedProblem);
  renderProblemReviewActions(editor.document, reviewedProblem);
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
  const text = String(value ?? "").replace(/\s+/gu, " ").trim();
  return text.length > limit ? text.slice(0, limit - 1) + "…" : text;
}

function renderProblemReviewFeedback(feedback) {
  renderedReview = undefined;
  hideStatusBarItems([typeMateProblemExceptionStatusBar, typeMateProblemFixStatusBar]);
  if (!feedback) {
    typeMateProblemFragmentStatusBar.hide();
    return;
  }
  typeMateProblemFragmentStatusBar.command = undefined;
  if (typeof feedback !== "string") {
    typeMateProblemFixStatusBar.command = undefined;
    showCorrectionReplacement(typeMateProblemFragmentStatusBar, typeMateProblemFixStatusBar, feedback);
    return;
  }
  showStatusBarItem(typeMateProblemFragmentStatusBar, {
    text: "$(check) " + compactReviewText(feedback, 40),
    tooltip: feedback,
    color: /^(?:Исправлено|Фрагмент удалён)/u.test(feedback) ? correctionAccentColor() : new vscode.ThemeColor("charts.green"),
  });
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
  const suggestion = spelling
    ? suggestions.find((item) => item.isPreferred) || suggestions[0]
    : suggestions.length === 1 ? suggestions[0] : null;
  const directFix = suggestion && (!suggestion.replacement || compactReviewText(suggestion.replacement) === suggestion.replacement);
  if (directFix) {
    const replacement = suggestion.replacement || "удалить";
    const title = suggestion.replacement ? `Заменить «${fragment}» на «${suggestion.replacement}»` : "Удалить отмеченный фрагмент";
    typeMateProblemFragmentStatusBar.command = {
      command: "typemate.fixProblem", title, arguments: [documentProblemDocumentId(document), problem.key, suggestion.id, document.version],
    };
    showStatusBarItem(typeMateProblemFragmentStatusBar, {
      text: "→ " + replacement,
      tooltip: title,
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
  if (directFix && (spelling || suggestions.length > 1)) {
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
  const stateText = formatSageScanStatusText(progress);
  const tooltip = formatSageScanTooltip(progress);
  showStatusBarItem(typeMateSageScanStatusBar, {
    text: stateText,
    tooltip,
    color: new vscode.ThemeColor(progress.active ? "charts.yellow" : "statusBar.foreground"),
  });
  if (typeMateSageRestartStatusBar && progress.started) {
    showStatusBarItem(typeMateSageRestartStatusBar, {
      text: "$(debug-restart)",
      tooltip: formatSageRestartTooltip(progress),
      color: new vscode.ThemeColor("statusBar.foreground"),
    });
  } else if (typeMateSageRestartStatusBar) {
    typeMateSageRestartStatusBar.hide();
  }
  if (typeMateSageClearStatusBar && (progress.started || (progress.problemCount || 0) > 0)) {
    showStatusBarItem(typeMateSageClearStatusBar, {
      text: "$(clear-all)",
      tooltip: "Очистить замечания ИИ-проверки в текущем файле.",
      color: new vscode.ThemeColor("statusBar.foreground"),
    });
  } else if (typeMateSageClearStatusBar) {
    typeMateSageClearStatusBar.hide();
  }
}

function formatSageScanStatusText(progress) {
  if (progress.active) {
    const total = Math.max(0, Number(progress.total) || 0);
    const scanned = Math.max(0, Number(progress.scanned) || 0);
    const processingIndex = Number(progress.processingIndex);
    if (progress.stallHint) {
      return total > 0
        ? `$(sync~spin) Перезапуск… ${Math.min(total, (Number.isFinite(processingIndex) && processingIndex >= 0 ? processingIndex : scanned) + 1)}/${total}`
        : "$(sync~spin) Перезапуск…";
    }
    if (total > 0 && scanned === 0 && !(Number.isFinite(processingIndex) && processingIndex >= 0)) {
      return "$(sync~spin) ИИ-проверка: подготовка…";
    }
    if (total > 0) {
      const current =
        Number.isFinite(processingIndex) && processingIndex >= 0
          ? processingIndex + 1
          : Math.min(total, scanned || 1);
      return `$(sync~spin) ИИ-проверка: ${current}/${total}`;
    }
    return "$(sync~spin) ИИ-проверка…";
  }
  if (progress.paused) {
    const total = Math.max(0, Number(progress.total) || 0);
    const scanned = Math.max(0, Number(progress.scanned) || 0);
    if (total > 0) {
      return `$(debug-pause) ИИ-проверка на паузе: ${Math.min(total, scanned)}/${total}`;
    }
    return "$(debug-pause) ИИ-проверка на паузе";
  }
  if (progress.completed) {
    if (progress.error) {
      return "$(circle-slash) Сбой ИИ-проверки";
    }
    const found = Math.max(0, Number(progress.problemCount) || 0);
    return found > 0 ? `$(check) ИИ-проверка · ${found}` : "$(check) ИИ-проверка готова";
  }
  return "$(sparkle) ИИ-проверка";
}

function formatSageScanTooltip(progress) {
  if (progress.active) {
    const total = Math.max(0, Number(progress.total) || 0);
    const scanned = Math.max(0, Number(progress.scanned) || 0);
    const processingIndex = Number(progress.processingIndex);
    const lines = ["Идёт проверка документа по абзацам."];
    if (total > 0) {
      const current =
        Number.isFinite(processingIndex) && processingIndex >= 0
          ? processingIndex + 1
          : Math.min(total, Math.max(scanned, 1));
      lines.push(`Абзац: ${current}/${total} (готово: ${scanned}).`);
    }
    if (progress.stallHint) {
      lines.push("Ответ слишком долгий — сервис перезапустится и перейдёт к следующему абзацу.");
    } else if (scanned === 0 && !(Number.isFinite(processingIndex) && processingIndex >= 0)) {
      lines.push("Запускаем сервис и загружаем модель.");
      lines.push("Первый запуск обычно занимает 1–2 минуты.");
    }
    lines.push("Нажмите, чтобы приостановить проверку.");
    return lines.join("\n");
  }
  if (progress.paused) {
    return [
      "Проверка на паузе.",
      `Проверено: ${progress.scanned}/${progress.total}.`,
      "Нажмите, чтобы продолжить с места остановки.",
    ].join("\n");
  }
  if (progress.completed) {
    if (progress.error) {
      return [
        `Проверка завершилась со сбоем. ${progress.error}`,
        "Нажмите, чтобы снова проверить пропущенные и изменённые абзацы.",
        "Команда «Запустить ИИ-проверку заново» проверит документ с начала.",
      ].join("\n");
    }
    return [
      `Проверка завершена. Замечаний: ${progress.problemCount || 0}.`,
      "Нажмите, чтобы проверить добавленные или изменённые абзацы.",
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
  problemStatusDisplayModeLabel,
  getProblemStatusDisplayMode,
  isProblemStatusDisplayModeLast,
  PROBLEM_STATUS_DISPLAY_MODE_FIRST,
  PROBLEM_STATUS_DISPLAY_MODE_LAST,
};
