const vscode = require("vscode");
const { correctionReplacementFeedback, showCorrectionMessage } = require("./sage-autocorrect-feedback");
const { createProblemDiagnostic } = require("./problem-diagnostics");
const {
  PROBLEM_KIND_REPEATED_WORD,
  PROBLEM_KIND_UNKNOWN_SPEAKER_NAME,
  PROBLEM_KIND_SINGLE_LETTER_WORD,
  PROBLEM_KIND_TEXT_CORRECTION,
  createProblemHoverMessage,
  createProblemRange,
  comparePositions,
  documentProblemDocumentId,
  problemIntersectsRange,
} = require("./problems");
const { addParticipantName } = require("./participant-names-actions");
const {
  addSpeakerLabelException,
  ensureSpeakerLabelExceptionsFile,
  normalizeSpeakerLabelException,
  readSpeakerLabelExceptionKeySet,
} = require("./speaker-label-exceptions");
const {
  addSageCorrectionIgnoreWord,
  normalizeSageCorrectionIgnoreEntry,
  readSageCorrectionIgnoreWords,
} = require("./sage-correction-exceptions");
const { speakerNameCandidateFromLabel, participantNameInSpeakerLabel } = require("./local-text-problems");
const {
  buildProblemSuggestions,
  applyProblemSuggestion,
  getPreferredProblemSuggestion,
  findQuickFixTarget,
  restoreEditorSelectionAfterFix,
} = require("./problem-fix-utils");
const { RUSSIAN_SPELLING_SOURCE } = require("./russian-spelling-problems");
const { RUSSIAN_CASE_GOVERNMENT_SOURCE } = require("./russian-case-government");
const { RUSSIAN_AGREEMENT_SOURCE } = require("./russian-agreement");
const { isSpellingReplacementPair, saveSpellingReplacement, disposeSpellingReplacements } = require("./spelling-replacements");
const {
  clearSageDocumentProblems,
  removeSageProblemByKey,
  refreshSageProtectedTermsForOpenDocuments,
} = require("./sage-correction-problems");
const { addAcceptedWord, normalizeAcceptedWord, ensureAcceptedWordsFile } = require("./accepted-words");
const { CORRECTION_CATEGORY_SPELLING } = require("./sage-correction-categories");
const {
  configureProblemNavigation,
  getNavigationConfig,
  getProblemNavigationState,
  getNavigatedProblem,
  setProblemNavigationState,
  resetProblemNavigationStateForDocument,
  clearProblemNavigationKey,
  setProblemReviewOutcome,
  getProblemReviewOutcome,
  isAtProblemReviewEnd,
  withNavigationSelectionGuard,
  shouldClearNavigationHighlightOnSelectionChange,
} = require("./problem-navigation-shared");
const {
  getDocumentProblems,
  getVisibleDocumentProblems,
  getNavigableDocumentProblems,
  exactSelectedProblem,
  findDocumentProblemAtPosition,
  findDocumentProblemForRange,
  findDocumentProblemByKey,
  dismissedProblemsStorageKey,
  pruneDismissedProblemsForDocumentChange,
  clearDocumentProblemsCache,
} = require("./problem-document-problems");
const {
  problemReviewSignature,
  setProblemSignatureHidden,
  restoreHiddenProblemSignatures,
  getLastProblemSkipSignature,
  getProblemReviewOffset,
  persistProblemReviewProgress,
  rememberProblemReviewPosition,
  trackProblemReviewEdit,
  recordProblemSkipUndo,
  getProblemSkipUndo,
  consumeProblemSkipUndo,
  updateReviewUndoContext,
} = require("./problem-review-state");
const { setCurrentProblemHighlight, clearCurrentProblemHighlight, disposeProblemHighlight } = require("./problem-highlight");
const {
  registerProblemStatusBars: registerProblemStatusItems,
  updateProblemStatusBars,
  disposeProblemStatusBars,
  showProblemStatusMenu,
  resolveProblemStatusDisplayProblem,
  resolveArmedReviewProblem,
  getProblemStatusDisplayMode,
  PROBLEM_STATUS_DISPLAY_MODE_LAST,
} = require("./problem-status-bar");

const SPELLING_MENU_KIND = "typemate.spelling";
const SPELLING_QUICK_FIX_PREFIX = SPELLING_MENU_KIND + ".";
let spellingMenuRequest;
let reviewActionInFlight = false;

function registerProblemStatusBars(context) {
  registerProblemStatusItems(context, {
    advanceProblemReview,
    undoProblemSkip,
    restoreDismissedProblemsForActiveDocument,
    reviewExceptionCommand,
  });
}

function isSpellingProblem(problem) {
  return problem?.kind === PROBLEM_KIND_TEXT_CORRECTION &&
    problem.correctionCategory === CORRECTION_CATEGORY_SPELLING;
}

function registerProblemHoverProvider(context) {
  context.subscriptions.push(
    vscode.languages.registerHoverProvider([{ scheme: "file" }, { scheme: "untitled" }], {
      provideHover(document, position) {
        return provideProblemHover(document, position);
      },
    }),
  );
}

function provideProblemHover(document, position) {
  const config = vscode.workspace.getConfiguration("typemate");
  const problem = findDocumentProblemAtPosition(document, position, config);
  if (!problem) {
    return null;
  }
  return new vscode.Hover(createProblemHoverMessage(problem), createProblemRange(problem));
}

function registerRepeatedWordCodeActionProvider(context) {
  context.subscriptions.push(
    vscode.languages.registerCodeActionsProvider(
      [{ scheme: "file" }, { scheme: "untitled" }],
      {
        provideCodeActions(document, range, context, token) {
          return provideProblemCodeActions(document, range, context, token);
        },
      },
      {
        providedCodeActionKinds: [vscode.CodeActionKind.QuickFix, new vscode.CodeActionKind(SPELLING_MENU_KIND)],
      },
    ),
  );
}

function provideProblemCodeActions(document, range, context, token) {
  const config = vscode.workspace.getConfiguration("typemate");
  const kind = context?.only;
  if (kind?.value.startsWith(SPELLING_QUICK_FIX_PREFIX)) {
    const key = kind.value.slice(SPELLING_QUICK_FIX_PREFIX.length);
    const problem = findDocumentProblemByKey(document, key, config);
    if (!isSpellingProblem(problem)) {
      return [];
    }
    const actions = createProblemCodeActions(document, problem, kind);
    const request = spellingMenuRequest;
    if (request?.kind === kind.value && request.editor.document === document) {
      // Return the actions before moving VS Code's initial focus from the first row to the last.
      setImmediate(() => {
        if (request !== spellingMenuRequest) {
          return;
        }
        spellingMenuRequest = undefined;
        if (token?.isCancellationRequested || vscode.window.activeTextEditor !== request.editor ||
            document.version !== request.version || !request.editor.selection.isEqual(request.selection)) {
          return;
        }
        void vscode.commands.executeCommand("selectPrevCodeAction").then(undefined, (error) => {
          console.warn("TypeMate: unable to focus the spelling suggestion", error);
        });
      });
    }
    return actions;
  }
  const problem = resolveProblemForCodeActions(document, range, config, context);
  return problem ? createProblemCodeActions(document, problem) : [];
}

function createProblemCodeActions(document, problem, kind = vscode.CodeActionKind.QuickFix) {
  const actions = [];
  const diagnostic = createProblemDiagnostic(problem);
  const suggestions = buildProblemSuggestions(document, problem);
  const seenTitles = new Set();
  suggestions.forEach((suggestion) => {
    const title = String(suggestion.label || "").trim();
    if (!title || seenTitles.has(title)) {
      return;
    }
    seenTitles.add(title);
    const fixAction = new vscode.CodeAction(title, vscode.CodeActionKind.QuickFix);
    fixAction.command = {
      command: "typemate.fixProblem",
      title,
      arguments: [document.uri.toString(), problem.key, suggestion.id, document.version],
    };
    fixAction.diagnostics = [diagnostic];
    fixAction.isPreferred = suggestion.isPreferred === true;
    actions.push(fixAction);
  });
  const extraActions = [];
  const addDictionaryAction = createAddToDictionaryAction(document, problem, diagnostic);
  if (addDictionaryAction) {
    extraActions.push(addDictionaryAction);
  }
  const preferred = getPreferredProblemSuggestion({ suggestions });
  if (problem.source === RUSSIAN_SPELLING_SOURCE && isSpellingReplacementPair(problem.fragment, preferred?.replacement)) {
    const title = `Всегда исправлять на «${preferred.replacement}»`;
    const rememberAction = new vscode.CodeAction(title, vscode.CodeActionKind.QuickFix);
    rememberAction.command = {
      command: "typemate.fixProblem",
      title,
      arguments: [document.uri.toString(), problem.key, preferred.id, document.version, true],
    };
    rememberAction.diagnostics = [diagnostic];
    extraActions.push(rememberAction);
  }
  extraActions.push(...createTextCorrectionExceptionActions(problem, document.version));
  extraActions.push(...createSpeakerNameDictionaryActions(document, problem));
  extraActions.push(...createSpeakerNameReplacementActions(document, problem, diagnostic, seenTitles));
  const dismissAction = new vscode.CodeAction("Пропустить", vscode.CodeActionKind.QuickFix);
  dismissAction.command = {
    command: "typemate.dismissProblem",
    title: "Пропустить",
    arguments: [document.uri.toString(), problem.key, document.version],
  };
  dismissAction.diagnostics = [diagnostic];
  const bottomFirst = kind.value?.startsWith(SPELLING_QUICK_FIX_PREFIX);
  const best = actions.find((action) => action.isPreferred) ?? actions[0];
  const ordered = bottomFirst
    ? [...actions.filter((action) => action !== best).reverse(), dismissAction, ...extraActions, ...(best ? [best] : [])]
    : [...actions, ...extraActions, dismissAction];
  for (const action of ordered) {
    action.kind = kind;
    if (bottomFirst) {
      // VS Code otherwise moves preferred actions back to the top of the menu.
      action.isPreferred = false;
    }
  }
  return ordered;
}

function sageCorrectionExceptionFromProblem(problem) {
  if (!problem || problem.kind !== PROBLEM_KIND_TEXT_CORRECTION ||
      [RUSSIAN_SPELLING_SOURCE, RUSSIAN_CASE_GOVERNMENT_SOURCE, RUSSIAN_AGREEMENT_SOURCE].includes(problem.source)) {
    return "";
  }
  return normalizeSageCorrectionIgnoreEntry(problem.ignoreFragment || problem.fragment);
}

function createTextCorrectionExceptionActions(problem, documentVersion) {
  const value = sageCorrectionExceptionFromProblem(problem);
  if (!value) {
    return [];
  }
  const actionLabel = `Добавить в исключения Sage: ${value}`;
  const action = new vscode.CodeAction(actionLabel, vscode.CodeActionKind.QuickFix);
  action.command = {
    command: "typemate.addSageCorrectionToExceptions",
    title: actionLabel,
    arguments: [problem, documentVersion],
  };
  return [action];
}

function resolveProblemForCodeActions(document, range, config, context) {
  const active = vscode.window.activeTextEditor;
  const editor = active?.document === document ? active : null;
  if (editor) {
    const selected = getNavigatedProblem(getNavigableDocumentProblems(document, editor, config), editor);
    if (selected && (problemIntersectsRange(selected, range) ||
        (range?.isEmpty && comparePositions(range.start, selected.end) === 0))) {
      return selected;
    }
  }

  const direct = findDocumentProblemForRange(document, range, config, editor);
  const automatic = context && context.triggerKind === vscode.CodeActionTriggerKind?.Automatic;
  const hasSelection = range?.start && range.end && comparePositions(range.start, range.end) !== 0;
  if (direct || automatic || hasSelection) {
    return direct;
  }
  const position = range && (range.start || range.active || range);
  if (!position) {
    return null;
  }
  const problems = getVisibleDocumentProblems(document, editor, config);
  return findProblemForCodeActionCursor(problems, position, getProblemStatusDisplayMode());
}

function findNearestProblemLeftOfCaret(problems, position) {
  return findNearestProblemBeforePosition(problems, position);
}

function positionInsideProblemInclusive(problem, position) {
  if (!problem || !problem.start || !problem.end || !position) {
    return false;
  }
  return comparePositions(problem.start, position) <= 0 && comparePositions(problem.end, position) >= 0;
}

function sortedProblems(problems) {
  return (Array.isArray(problems) ? problems : [])
    .filter((problem) => problem && problem.start && problem.end)
    .slice()
    .sort((left, right) => comparePositions(left.start, right.start));
}

function findNearestProblemBeforePosition(problems, position) {
  let nearest = null;
  for (const problem of sortedProblems(problems)) {
    if (positionInsideProblemInclusive(problem, position)) {
      return problem;
    }
    if (comparePositions(problem.end, position) > 0) {
      continue;
    }
    if (!nearest || comparePositions(problem.end, nearest.end) > 0) {
      nearest = problem;
    }
  }
  return nearest;
}

function findNearestProblemAfterPosition(problems, position) {
  for (const problem of sortedProblems(problems)) {
    if (positionInsideProblemInclusive(problem, position)) {
      return problem;
    }
    if (comparePositions(problem.start, position) < 0) {
      continue;
    }
    return problem;
  }
  return null;
}

function findProblemForCodeActionCursor(problems, position, displayMode = getProblemStatusDisplayMode()) {
  if (displayMode === PROBLEM_STATUS_DISPLAY_MODE_LAST) {
    return findNearestProblemBeforePosition(problems, position);
  }
  return findNearestProblemAfterPosition(problems, position);
}

function speakerNameFromProblem(document, problem) {
  if (problem?.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
    return normalizeSpeakerLabelException(
      speakerNameCandidateFromLabel(problem.nameCandidate || problem.labelName || problem.fragment),
    );
  }
  if (!acceptedWordFromProblem(problem) || !problem.start || !problem.end || problem.start.line !== problem.end.line) {
    return "";
  }
  const label = participantNameInSpeakerLabel(
    document.lineAt(problem.start.line).text, readSpeakerLabelExceptionKeySet(),
  );
  return label && problem.start.character >= label.start && problem.end.character <= label.end ? label.name : "";
}

function speakerLabelExceptionFromProblem(problem) {
  if (!problem || problem.kind !== PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
    return "";
  }
  return normalizeSpeakerLabelException(problem.labelName || problem.fragment);
}

function normalizedSpeakerActionKey(value) {
  return normalizeSpeakerLabelException(value).toLocaleLowerCase("ru-RU");
}

function speakerLabelExceptionDuplicatesName(label, name) {
  return Boolean(label && name && normalizedSpeakerActionKey(label) === normalizedSpeakerActionKey(name));
}

function createSpeakerNameReplacementActions(document, problem, diagnostic, seenTitles = new Set()) {
  if (!problem || problem.kind !== PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
    return [];
  }
  const sourceKey = normalizeSpeakerLabelException(problem.nameCandidate || problem.labelName || problem.fragment).toLowerCase();
  const seen = new Set();
  return (Array.isArray(problem.nameSuggestions) ? problem.nameSuggestions : [])
    .map((value) => normalizeSpeakerLabelException(value))
    .filter((value) => {
      const key = value.toLowerCase();
      if (!value || key === sourceKey || seen.has(key)) {
        return false;
      }
      seen.add(key);
      return true;
    })
    .map((replacement, index) => {
      const actionLabel = `Заменить на: ${replacement}`;
      if (seenTitles.has(actionLabel)) {
        return null;
      }
      seenTitles.add(actionLabel);
      const action = new vscode.CodeAction(actionLabel, vscode.CodeActionKind.QuickFix);
      action.command = {
        command: "typemate.fixProblem",
        title: actionLabel,
        arguments: [document.uri.toString(), problem.key, `speaker:${replacement}`, document.version],
      };
      action.diagnostics = diagnostic ? [diagnostic] : undefined;
      action.isPreferred = index === 0;
      return action;
    })
    .filter(Boolean);
}

function createSpeakerNameDictionaryActions(document, problem) {
  const { version: documentVersion } = document;
  const name = speakerNameFromProblem(document, problem);
  const label = speakerLabelExceptionFromProblem(problem);
  if (!name && !label) {
    return [];
  }

  const actions = [];
  if (name) {
    const actionLabel = `Добавить «${name}» в словарь имён`;
    const action = new vscode.CodeAction(actionLabel, vscode.CodeActionKind.QuickFix);
    action.command = {
      command: "typemate.addSpeakerNameToDictionary",
      title: actionLabel,
      arguments: [problem, documentVersion],
    };
    actions.push(action);
  }
  if (label && !speakerLabelExceptionDuplicatesName(label, name)) {
    const actionLabel = `Добавить в исключения: ${label}`;
    const action = new vscode.CodeAction(actionLabel, vscode.CodeActionKind.QuickFix);
    action.command = {
      command: "typemate.addSpeakerLabelToExceptions",
      title: actionLabel,
      arguments: [problem, documentVersion],
    };
    actions.push(action);
  }
  return actions;
}

function acceptedWordFromProblem(problem) {
  if (!problem || problem.kind !== PROBLEM_KIND_TEXT_CORRECTION) {
    return "";
  }
  if (problem.correctionCategory && problem.correctionCategory !== CORRECTION_CATEGORY_SPELLING) {
    return "";
  }
  const fragment = String(problem.ignoreFragment || problem.fragment || "").trim();
  const word = normalizeAcceptedWord(fragment);
  if (!word || word !== fragment) {
    return "";
  }
  return word;
}

function createAddToDictionaryAction(document, problem, diagnostic) {
  const word = acceptedWordFromProblem(problem);
  if (!word) {
    return null;
  }
  const label = `Добавить в словарь: ${word}`;
  const action = new vscode.CodeAction(label, vscode.CodeActionKind.QuickFix);
  action.command = {
    command: "typemate.addWordToDictionary",
    title: label,
    arguments: [document.uri.toString(), problem.key, document.version],
  };
  action.diagnostics = [diagnostic];
  return action;
}

function reviewExceptionCommand(document, problem) {
  if (problem.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
    return createSpeakerNameDictionaryActions(document, problem)[0]?.command;
  }
  return createAddToDictionaryAction(document, problem, undefined)?.command ||
    createTextCorrectionExceptionActions(problem, document.version)[0]?.command;
}

function provideRepeatedWordCodeActions(document, range) {
  return provideProblemCodeActions(document, range);
}

function navigateToNextProblem() {
  return advanceProblemReview();
}

function navigateToPrevProblem() {
  if (reviewActionInFlight || problemFixInFlight) {
    return;
  }
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    vscode.window.setStatusBarMessage("Нет открытого текста для проверки.", 1800);
    return;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const problems = getNavigableDocumentProblems(editor.document, editor, config);
  if (!problems.length) {
    vscode.window.setStatusBarMessage("В текущем файле нет замечаний.", 1800);
    updateProblemStatusBars();
    return;
  }
  const displayed = isAtProblemReviewEnd(problems, editor) ? null : resolveProblemStatusDisplayProblem(problems, editor);
  const previous = problems.at(problems.indexOf(displayed) > 0 ? problems.indexOf(displayed) - 1 : -1);
  if (previous) {
    showNavigatedProblem(editor, previous);
  }
}

function activeReviewProblem(problems, editor) {
  return exactSelectedProblem(editor, problems) || getNavigatedProblem(problems, editor);
}

function firstProblemFromPosition(problems, position) {
  return problems.find((problem) => comparePositions(problem.start, position) >= 0);
}

async function advanceProblemReview(start = "displayed", target) {
  const editor = vscode.window.activeTextEditor;
  if (!editor || reviewActionInFlight || problemFixInFlight) {
    return false;
  }
  const { document } = editor;
  const config = vscode.workspace.getConfiguration("typemate");
  const problems = getNavigableDocumentProblems(document, editor, config);
  let next;
  if (start === "displayed") {
    const atEnd = isAtProblemReviewEnd(problems, editor);
    const displayed = atEnd ? problems[0] : resolveProblemStatusDisplayProblem(problems, editor);
    const armed = atEnd ? null : resolveArmedReviewProblem(problems, editor);
    if (target) {
      if (target.documentId !== documentProblemDocumentId(document) || target.version !== document.version ||
          target.problemKey !== displayed?.key) {
        updateProblemStatusBars();
        return false;
      }
      if (target.skip) {
        return armed === displayed ? skipDocumentProblem(editor, armed, true) : false;
      }
    }
    next = armed ? problems[(problems.indexOf(armed) + 1) % problems.length] : displayed;
  } else if (start === "first") {
    next = problems[0];
  } else {
    const offset = getProblemReviewOffset(document);
    if (offset !== null) {
      const anchor = document.positionAt(offset);
      next = firstProblemFromPosition(problems, anchor);
      if (!next) {
        clearProblemNavigationKey();
        setProblemReviewOutcome(editor, { anchor });
        updateProblemStatusBars();
        return true;
      }
    } else {
      next = resolveProblemStatusDisplayProblem(problems, editor);
    }
  }
  if (next) {
    showNavigatedProblem(editor, next);
    return true;
  }
  updateProblemStatusBars();
  return false;
}

async function skipDocumentProblem(editor, problem, reviewing) {
  if (!problem || reviewActionInFlight || problemFixInFlight) {
    return false;
  }
  reviewActionInFlight = true;
  try {
    const { document, selection } = editor;
    reviewing ??= isReviewingProblem(editor, problem);
    const signature = problemReviewSignature(document, problem);
    const version = document.version;
    const offset = document.offsetAt(new vscode.Position(problem.start.line, problem.start.character));
    if (!await setProblemSignatureHidden(document, signature, true)) {
      return false;
    }
    recordProblemSkipUndo(document, signature, offset, version);
    if (vscode.window.activeTextEditor !== editor || document.version !== version ||
        (typeof selection.isEqual === "function" && !selection.isEqual(editor.selection))) {
      getNavigationConfig().scheduleDocumentDecorationsUpdate(document, { immediate: true });
      updateProblemStatusBars();
      return true;
    }
    const finished = finishProblemActionInPlace(editor, problem, undefined, reviewing, reviewing);
    if (!reviewing) {
      vscode.window.setStatusBarMessage(`Пропущено: ${problem.title} - ${problem.fragment}`, 1800);
    }
    return finished;
  } catch (error) {
    console.warn("TypeMate: unable to hide the document problem", error);
    vscode.window.setStatusBarMessage("Не удалось скрыть замечание в этом файле.", 2400);
    return false;
  } finally {
    reviewActionInFlight = false;
  }
}

async function undoProblemSkip(restoreLast = false) {
  const editor = vscode.window.activeTextEditor;
  const document = editor?.document;
  const recent = document && getProblemSkipUndo(document);
  const signature = restoreLast ? document && getLastProblemSkipSignature(document) : recent?.signature;
  if (!signature) {
    return restoreLast ? false : vscode.commands.executeCommand("undo");
  }
  if (reviewActionInFlight || problemFixInFlight) {
    return false;
  }
  const step = recent?.signature === signature ? recent : null;
  reviewActionInFlight = true;
  try {
    const restoredSkip = await setProblemSignatureHidden(document, signature, false);
    if (step) {
      consumeProblemSkipUndo(document, step);
    }
    if (!restoredSkip) {
      updateProblemStatusBars();
      return false;
    }
    getNavigationConfig().scheduleDocumentDecorationsUpdate(document, { immediate: true });
    if (step && vscode.window.activeTextEditor === editor && document.version === step.version) {
      const config = vscode.workspace.getConfiguration("typemate");
      const items = getNavigableDocumentProblems(document, editor, config);
      const position = document.positionAt(step.offset);
      const restored = items.find((problem) => comparePositions(problem.start, position) === 0 &&
        problemReviewSignature(document, problem) === step.signature);
      if (restored) {
        showNavigatedProblem(editor, restored);
        return true;
      }
    }
    if (vscode.window.activeTextEditor === editor) {
      setProblemReviewOutcome(editor, {
        anchor: getProblemReviewOutcome(editor)?.anchor,
        feedback: "Пропуск отменён",
      });
    }
    updateProblemStatusBars();
    return true;
  } catch (error) {
    console.warn("TypeMate: unable to undo skipping a problem", error);
    vscode.window.setStatusBarMessage("Не удалось вернуть скрытые замечания.", 2400);
    return false;
  } finally {
    reviewActionInFlight = false;
  }
}

function showNavigatedProblem(editor, problem) {
  rememberProblemReviewPosition(editor.document, problem.start);
  setProblemNavigationState({
    documentId: documentProblemDocumentId(editor.document),
    editor,
    problemKey: problem.key,
    navigationHighlightActive: true,
  });
  revealNavigatedProblem(editor, problem);
  updateProblemStatusBars();
}

function revealNavigatedProblem(editor, problem) {
  withNavigationSelectionGuard(() => {
    const range = createProblemRange(problem);
    const landing = navigatedProblemCursorPosition(range);
    editor.selection = new vscode.Selection(landing, landing);
    editor.revealRange(range, vscode.TextEditorRevealType.InCenter);
  });
  setCurrentProblemHighlight(editor, problem);
}

function navigatedProblemCursorPosition(range) {
  return range && range.end ? range.end : range?.start;
}

function selectDisplayProblem() {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const problems = getNavigableDocumentProblems(editor.document, editor, config);
  if (!problems.length) {
    return;
  }
  showNavigatedProblem(editor, resolveProblemStatusDisplayProblem(problems, editor));
}

async function showCurrentProblemActions() {
  const editor = vscode.window.activeTextEditor;
  const problem = getCurrentProblemForEditor(editor);
  if (!problem) {
    vscode.window.setStatusBarMessage("В текущем файле нет замечаний.", 1800);
    return;
  }
  if (!exactSelectedProblem(editor, [problem])) {
    showNavigatedProblem(editor, problem);
  }
  await showProblemActionPicker(editor, problem);
}

async function showProblemActionPicker(editor, problem) {
  if (isSpellingProblem(problem)) {
    // Scope the editor menu to this typo while keeping the caret at the typing position.
    const kind = SPELLING_QUICK_FIX_PREFIX + problem.key;
    spellingMenuRequest = { kind, editor, version: editor.document.version, selection: editor.selection };
    return vscode.commands.executeCommand("editor.action.codeAction", {
      kind,
      apply: "never",
    });
  }
  const items = createProblemCodeActions(editor.document, problem).map((action) => ({
    label: action.title,
    command: action.command,
  }));
  const picked = await vscode.window.showQuickPick(items, {
    title: problem.title,
    placeHolder: problem.fragment ? `Что сделать с «${problem.fragment}»?` : "Выберите действие",
  });
  if (picked) {
    await vscode.commands.executeCommand(picked.command.command, ...picked.command.arguments);
  }
}

function disposeProblemNavigation() {
  spellingMenuRequest = undefined;
  disposeSpellingReplacements();
  disposeProblemHighlight();
  disposeProblemStatusBars();
  resetProblemNavigationStateForDocument("");
}

async function fixCurrentProblem() {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    vscode.window.setStatusBarMessage("Нет открытого текста для проверки.", 1800);
    return;
  }
  const problem = getCurrentProblemForEditor(editor);
  if (!problem) {
    vscode.window.setStatusBarMessage("Рядом с курсором нет исправляемых замечаний.", 2200);
    return;
  }
  if (problem.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
    return showCurrentProblemActions();
  }
  await applyProblemFix(editor, problem);
}

function isProblemPayload(value) {
  return !!value && typeof value === "object" && typeof value.key === "string" && !!value.kind;
}

async function fixProblem(documentUriOrProblem, problemKey, suggestionId, documentVersion, remember = false) {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return;
  }

  // Legacy quick-fix payloads passed the problem object as the first argument.
  if (isProblemPayload(documentUriOrProblem)) {
    const legacyProblem = documentUriOrProblem;
    const problem = resolveExplicitProblem(editor, legacyProblem.documentId, legacyProblem.key, documentVersion);
    const fixId = legacyProblem.replacementName
      ? `speaker:${legacyProblem.replacementName}`
      : suggestionId || legacyProblem.sageFixId;
    return applyProblemFix(editor, problem, fixId);
  }
  const problem = resolveExplicitProblem(editor, documentUriOrProblem, problemKey, documentVersion);
  return applyProblemFix(editor, problem, suggestionId, remember === true);
}

let problemFixInFlight = false;

async function applyProblemFix(editor, problem, suggestionId, remember = false) {
  if (!editor || !problem || problemFixInFlight || reviewActionInFlight) {
    return false;
  }

  const offlineSpelling = problem.source === RUSSIAN_SPELLING_SOURCE;
  problemFixInFlight = true;
  const reviewing = isReviewingProblem(editor, problem);
  try {
    if (problem.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME) {
      return await applySpeakerNameFix(editor, problem, suggestionId, reviewing);
    }
    const suggestions = buildProblemSuggestions(editor.document, problem);
    if (isSpellingProblem(problem) && !suggestionId &&
        (suggestions.length !== 1 || suggestions[0].requiresSelection)) {
      await showProblemActionPicker(editor, problem);
      return false;
    }
    const fix = suggestionId
      ? suggestions.find((item) => item.id === suggestionId)
      : getPreferredProblemSuggestion({ suggestions });
    if (!fix) {
      vscode.window.setStatusBarMessage("Для этого замечания нет доступного исправления.", 2200);
      return false;
    }
    const version = editor.document.version;
    const selection = editor.selection;
    const before = fix.replacement ? editor.document.getText(fix.range) : "";
    const feedback = correctionReplacementFeedback(before, fix.replacement,
      fix.replacement ? `Исправлено → ${fix.label}` : "Фрагмент удалён");
    if (reviewing) {
      rememberProblemReviewPosition(editor.document, problem.start);
    }
    if (!await applyProblemSuggestion(editor, problem, fix.id)) {
      vscode.window.setStatusBarMessage("Не удалось применить исправление.", 2200);
      return false;
    }
    if (offlineSpelling && !reviewing) {
      if (vscode.window.activeTextEditor === editor && editor.document.version === version + 1 && editor.selections.length === 1) {
        withNavigationSelectionGuard(() => restoreEditorSelectionAfterFix(editor, selection, fix.range, fix.replacement));
      }
      getNavigationConfig().scheduleDocumentDecorationsUpdate(editor.document);
      updateProblemStatusBars();
    } else {
      if (problem.kind === PROBLEM_KIND_TEXT_CORRECTION && !offlineSpelling) {
        removeSageProblemByKey(editor.document, problem.key);
      }
      finishProblemActionInPlace(
        editor,
        problem,
        positionAfterReplacement(fix.range.start, fix.replacement),
        reviewing,
        false,
        feedback,
      );
    }
    if (remember && offlineSpelling && isSpellingReplacementPair(problem.fragment, fix.replacement)) {
      try {
        saveSpellingReplacement(problem.fragment, fix.replacement);
        vscode.window.setStatusBarMessage(`Автозамена сохранена: ${problem.fragment} → ${fix.replacement}`, 2500);
      } catch (error) {
        console.warn("TypeMate: unable to save spelling replacement", error);
        vscode.window.setStatusBarMessage("Слово исправлено. Не удалось сохранить автозамену.", 3000);
      }
      return true;
    }
    if (!reviewing) {
      showCorrectionMessage(editor.document, fix.replacement ? feedback : `Удалено: ${problem.fragment}`);
    }
    return true;
  } finally {
    problemFixInFlight = false;
  }
}

async function applySpeakerNameFix(editor, problem, suggestionId, reviewing) {
  const names = Array.isArray(problem.nameSuggestions) ? problem.nameSuggestions : [];
  const replacement = suggestionId
    ? names.find((name) => `speaker:${name}` === suggestionId)
    : names[0];
  if (!replacement) {
    vscode.window.setStatusBarMessage("Для этого имени нет надежного варианта замены.", 2200);
    return false;
  }
  if (reviewing) {
    rememberProblemReviewPosition(editor.document, problem.start);
  }
  const feedback = correctionReplacementFeedback(problem.fragment, replacement, `Исправлено → ${replacement}`);
  const applied = await editor.edit((editBuilder) => {
    editBuilder.replace(createProblemRange(problem), replacement);
  });
  if (applied) {
    finishProblemActionInPlace(
      editor,
      problem,
      positionAfterReplacement(problem.start, replacement),
      reviewing,
      false,
      feedback,
    );
    if (!reviewing) {
      showCorrectionMessage(editor.document, feedback);
    }
  }
  return applied;
}

function getCurrentProblemForEditor(editor) {
  if (!editor) {
    return null;
  }
  const config = vscode.workspace.getConfiguration("typemate");
  const problems = getNavigableDocumentProblems(editor.document, editor, config);
  return resolveProblemStatusDisplayProblem(problems, editor);
}

async function dismissCurrentProblem() {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    vscode.window.setStatusBarMessage("Нет открытого текста для проверки.", 1800);
    return;
  }
  const problem = getCurrentProblemForEditor(editor);
  if (!problem) {
    vscode.window.setStatusBarMessage("В текущем файле нет замечаний.", 1800);
    return;
  }
  await skipDocumentProblem(editor, problem);
}

async function dismissProblem(documentUri, problemKey, documentVersion) {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return;
  }
  const problem = resolveExplicitProblem(editor, documentUri, problemKey, documentVersion);
  if (problem) {
    await skipDocumentProblem(editor, problem);
  }
}

async function addSpeakerNameToDictionary(problem, documentVersion) {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return;
  }
  const current = resolveProblemArgument(editor, problem, documentVersion);
  if (current) {
    await addProblemSpeakerNameToDictionary(editor, current);
  }
}

async function addSpeakerLabelToExceptions(problem, documentVersion) {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return;
  }
  const current = resolveProblemArgument(editor, problem, documentVersion);
  if (current) {
    await addProblemSpeakerLabelToExceptions(editor, current);
  }
}

async function addSageCorrectionToExceptions(problem, documentVersion) {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return;
  }
  const current = resolveProblemArgument(editor, problem, documentVersion);
  if (current) {
    await addProblemSageCorrectionToExceptions(editor, current);
  }
}

function resolveProblemArgument(editor, problem, documentVersion) {
  return problem
    ? resolveExplicitProblem(editor, problem.documentId, problem.key, documentVersion)
    : getCurrentProblemForEditor(editor);
}

function resolveExplicitProblem(editor, documentUri, problemKey, documentVersion) {
  const document = editor.document;
  const matches = documentProblemDocumentId(document) === documentUri &&
    (documentVersion === undefined || document.version === documentVersion);
  const problem = matches
    ? findDocumentProblemByKey(document, problemKey, vscode.workspace.getConfiguration("typemate"))
    : null;
  if (!problem) {
    vscode.window.setStatusBarMessage("Замечание изменилось. Откройте исправления ещё раз.", 2200);
  }
  return problem;
}

async function addProblemSpeakerNameToDictionary(editor, problem) {
  const name = speakerNameFromProblem(editor.document, problem);
  if (!name) {
    vscode.window.setStatusBarMessage("Это замечание нельзя добавить в словарь имен.", 2200);
    return false;
  }
  const result = addParticipantName(name);
  if (!result.ok) {
    vscode.window.setStatusBarMessage(result.message || "Не удалось добавить имя в словарь.", 2200);
    return false;
  }
  clearDocumentProblemsCache();
  if (!finishProblemException(editor, problem)) {
    vscode.window.setStatusBarMessage(
      result.added ? `Добавлено в словарь имен: ${name}` : `Уже есть в словаре имен: ${name}`, 2200,
    );
  }
  return true;
}

async function addProblemSpeakerLabelToExceptions(editor, problem) {
  const label = speakerLabelExceptionFromProblem(problem);
  if (!label) {
    vscode.window.setStatusBarMessage("Это замечание нельзя добавить в исключения меток.", 2200);
    return false;
  }
  const result = addSpeakerLabelException(label);
  if (!result.ok) {
    vscode.window.setStatusBarMessage(result.message || "Не удалось добавить метку в исключения.", 2200);
    return false;
  }
  clearDocumentProblemsCache();
  if (!finishProblemException(editor, problem)) {
    vscode.window.setStatusBarMessage(
      result.added ? `Добавлено в исключения: ${label}` : `Уже есть в исключениях: ${label}`, 2200,
    );
  }
  return true;
}

async function syncSageCorrectionIgnoreWordsConfig() {
  try {
    const config = vscode.workspace.getConfiguration("typemate");
    if (!config || typeof config.update !== "function") {
      return;
    }
    const current = config.get("sageCorrectionIgnoreWords", []);
    const values = readSageCorrectionIgnoreWords(config);
    const configured = Array.isArray(current) ? current : [];
    if (values.length === configured.length && values.every((value, index) => value === configured[index])) {
      return;
    }
    await config.update("sageCorrectionIgnoreWords", values, vscode.ConfigurationTarget.Global);
  } catch {
    // The file-backed ignore list is already saved; config sync is best effort.
  }
}

async function addProblemSageCorrectionToExceptions(editor, problem) {
  const value = sageCorrectionExceptionFromProblem(problem);
  if (!value) {
    vscode.window.setStatusBarMessage("Это замечание нельзя добавить в исключения Sage.", 2200);
    return false;
  }
  const result = addSageCorrectionIgnoreWord(value);
  if (!result.ok) {
    vscode.window.setStatusBarMessage(result.message || "Не удалось добавить исключение Sage.", 2600);
    return false;
  }
  if (problem && problem.kind === PROBLEM_KIND_TEXT_CORRECTION) {
    removeSageProblemByKey(editor.document, problem.key);
  }
  if (!finishProblemException(editor, problem)) {
    vscode.window.setStatusBarMessage(
      result.added ? `Добавлено в исключения Sage: ${value}` : `Уже есть в исключениях Sage: ${value}`, 2200,
    );
  }
  await syncSageCorrectionIgnoreWordsConfig();
  return true;
}

async function openSpeakerLabelExceptionsFile() {
  try {
    const filePath = ensureSpeakerLabelExceptionsFile();
    const document = await vscode.workspace.openTextDocument(filePath);
    await vscode.window.showTextDocument(document);
  } catch (error) {
    const message = error && error.message ? error.message : String(error || "");
    vscode.window.setStatusBarMessage(`Не удалось открыть исключения меток: ${message}`, 3000);
  }
}

async function addWordToDictionary(documentUri, problemKey, documentVersion) {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return;
  }
  const problem = documentUri === undefined
    ? getCurrentProblemForEditor(editor)
    : resolveExplicitProblem(editor, documentUri, problemKey, documentVersion);
  if (problem) {
    await addProblemWordToDictionary(editor, problem);
  }
}

async function addProblemWordToDictionary(editor, problem) {
  const word = acceptedWordFromProblem(problem);
  if (!word) {
    vscode.window.setStatusBarMessage("Это замечание нельзя добавить в словарь слов.", 2200);
    return false;
  }
  const result = addAcceptedWord(word);
  if (!result.ok) {
    vscode.window.setStatusBarMessage(result.message || "Не удалось добавить слово в словарь.", 2200);
    return false;
  }
  removeSageProblemByKey(editor.document, problem.key);
  refreshSageProtectedTermsForOpenDocuments();
  if (!finishProblemException(editor, problem)) {
    vscode.window.setStatusBarMessage(
      result.added ? `Добавлено в словарь: ${word}` : `Уже есть в словаре: ${word}`, 2200,
    );
  }
  return true;
}

async function openAcceptedWordsFile() {
  try {
    const filePath = ensureAcceptedWordsFile();
    const document = await vscode.workspace.openTextDocument(filePath);
    await vscode.window.showTextDocument(document);
  } catch (error) {
    const message = error && error.message ? error.message : String(error || "");
    vscode.window.setStatusBarMessage(`Не удалось открыть словарь слов: ${message}`, 3000);
  }
}

function isReviewingProblem(editor, problem) {
  return activeReviewProblem([problem], editor) === problem;
}

function finishProblemException(editor, problem) {
  const reviewing = isReviewingProblem(editor, problem);
  return finishProblemActionInPlace(editor, problem, undefined, reviewing, reviewing) && reviewing;
}

function finishProblemActionInPlace(editor, problem, cursor, reviewing = isReviewingProblem(editor, problem), advance = false, feedback) {
  const { document } = editor;
  getNavigationConfig().scheduleDocumentDecorationsUpdate(document, { immediate: reviewing });
  const state = getProblemNavigationState();
  if (vscode.window.activeTextEditor !== editor ||
      (state.problemKey && state.problemKey !== problem.key && !exactSelectedProblem(editor, [problem]))) {
    updateProblemStatusBars();
    return false;
  }
  clearProblemNavigationKey();
  if (advance) {
    const config = vscode.workspace.getConfiguration("typemate");
    const remaining = getNavigableDocumentProblems(document, editor, config);
    const next = firstProblemFromPosition(remaining.filter((item) => item.key !== problem.key), problem.start);
    if (next) {
      showNavigatedProblem(editor, next);
      return true;
    }
  }
  clearCurrentProblemHighlight();
  if (reviewing) {
    if (!cursor) {
      rememberProblemReviewPosition(editor.document, problem.start);
    } else {
      persistProblemReviewProgress(editor.document);
    }
  }
  if (cursor || exactSelectedProblem(editor, [problem])) {
    withNavigationSelectionGuard(() => {
      const target = cursor || problem.end;
      const position = editor.document.validatePosition(new vscode.Position(target.line, target.character));
      editor.selection = new vscode.Selection(position, position);
    });
  }
  if (reviewing && (advance || cursor)) {
    setProblemReviewOutcome(editor, { anchor: cursor || problem.start, feedback });
  }
  updateProblemStatusBars();
  return true;
}

function positionAfterReplacement(start, replacementText) {
  const base = start || { line: 0, character: 0 };
  const lines = String(replacementText || "").split(/\r\n|\r|\n/u);
  if (lines.length <= 1) {
    return { line: base.line, character: base.character + lines[0].length };
  }
  return {
    line: base.line + lines.length - 1,
    character: lines[lines.length - 1].length,
  };
}

async function restoreDismissedProblemsForActiveDocument() {
  const editor = vscode.window.activeTextEditor;
  const extensionContext = getNavigationConfig().getExtensionContext();
  if (!editor || !extensionContext || reviewActionInFlight || problemFixInFlight) {
    return false;
  }
  reviewActionInFlight = true;
  try {
    await extensionContext.workspaceState.update(dismissedProblemsStorageKey(editor.document), undefined);
    await restoreHiddenProblemSignatures(editor.document);
    if (vscode.window.activeTextEditor === editor) {
      clearProblemNavigationKey();
      setProblemReviewOutcome(editor, { feedback: "Пропуски восстановлены" });
    }
    getNavigationConfig().scheduleDocumentDecorationsUpdate(editor.document, { immediate: true });
    updateProblemStatusBars();
    return true;
  } catch (error) {
    console.warn("TypeMate: unable to restore skipped problems", error);
    vscode.window.setStatusBarMessage("Не удалось вернуть скрытые замечания.", 2400);
    return false;
  } finally {
    reviewActionInFlight = false;
  }
}

function resetProblemNavigationIfDocumentChanged() {
  const editor = vscode.window.activeTextEditor;
  updateReviewUndoContext();
  const documentId = editor ? documentProblemDocumentId(editor.document) : "";
  const state = getProblemNavigationState();
  if (state.documentId !== documentId || (state.editor && state.editor !== editor)) {
    resetProblemNavigationStateForDocument(documentId);
    clearCurrentProblemHighlight();
  }
}

function selectionMatchesNavigatedProblem(editor, navigatedProblem) {
  if (!editor || !navigatedProblem || !editor.selection) {
    return false;
  }
  if (problemIntersectsRange(navigatedProblem, editor.selection)) {
    return true;
  }
  return !!editor.selection.active && comparePositions(editor.selection.active, navigatedProblem.end) === 0;
}

function handleProblemNavigationSelectionChange(event) {
  if (!shouldClearNavigationHighlightOnSelectionChange()) {
    return;
  }

  const navigationState = getProblemNavigationState();
  if (!navigationState.navigationHighlightActive) {
    return;
  }

  const editor = vscode.window.activeTextEditor;
  if (!editor || (event && event.textEditor !== editor)) {
    return;
  }

  const documentId = documentProblemDocumentId(editor.document);
  if (navigationState.documentId !== documentId || !navigationState.problemKey) {
    clearProblemNavigationKey();
    clearCurrentProblemHighlight();
    updateProblemStatusBars();
    return;
  }

  const config = vscode.workspace.getConfiguration("typemate");
  const problems = getNavigableDocumentProblems(editor.document, editor, config);
  const navigatedProblem = problems.find((problem) => problem.key === navigationState.problemKey);
  if (navigatedProblem && selectionMatchesNavigatedProblem(editor, navigatedProblem)) {
    setCurrentProblemHighlight(editor, navigatedProblem);
    return;
  }

  clearProblemNavigationKey();
  clearCurrentProblemHighlight();
  updateProblemStatusBars();
}

function getQuickFixProblems(document, editor, config) {
  if (editor && editor.document === document) {
    return getVisibleDocumentProblems(document, editor, config);
  }
  return getNavigableDocumentProblems(document, editor, config);
}

async function applyPreferredQuickFix() {
  const editor = vscode.window.activeTextEditor;
  if (!editor) {
    return false;
  }
  const caret = editor.selection.active;
  const config = vscode.workspace.getConfiguration("typemate");
  const problems = getQuickFixProblems(editor.document, editor, config);
  const selected = getNavigatedProblem(getNavigableDocumentProblems(editor.document, editor, config), editor);
  const problem = selected || findQuickFixTarget(editor.document, problems.filter((item) => item.source !== RUSSIAN_SPELLING_SOURCE), caret);
  return problem?.kind === PROBLEM_KIND_UNKNOWN_SPEAKER_NAME ? showCurrentProblemActions() : applyProblemFix(editor, problem);
}

let lastClassicQuickFix;

async function handleQuickFixTap() {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.isClosed) {
    lastClassicQuickFix = undefined;
    return;
  }
  if (editor.selections.length !== 1 || !editor.selection.isEmpty) {
    lastClassicQuickFix = undefined;
    return vscode.commands.executeCommand("editor.action.quickFix");
  }
  const { document, selection: { active: caret } } = editor;
  const config = vscode.workspace.getConfiguration("typemate");
  const problems = getVisibleDocumentProblems(document, editor, config);
  const selected = getNavigatedProblem(problems, editor);
  let spelling = null;
  if (!selected) {
    for (let index = problems.length - 1; index >= 0; index -= 1) {
      const problem = problems[index];
      if (isSpellingProblem(problem) && comparePositions(problem.end, caret) <= 0) {
        spelling = problem;
        break;
      }
    }
  }
  const spellingTarget = selected || spelling;
  if (isSpellingProblem(spellingTarget)) {
    lastClassicQuickFix = undefined;
    return applyProblemFix(editor, spellingTarget);
  }

  const now = Date.now();
  const previous = lastClassicQuickFix;
  if (previous?.editor === editor && previous.version === document.version &&
      comparePositions(previous.caret, caret) === 0 && now - previous.time <= 380) {
    lastClassicQuickFix = undefined;
    if (await applyPreferredQuickFix()) {
      await vscode.commands.executeCommand("hideCodeActionWidget");
    }
    return;
  }
  lastClassicQuickFix = { editor, version: document.version, caret, time: now };
  return vscode.commands.executeCommand("editor.action.quickFix");
}

async function handlePruneDismissedProblemsForDocumentChange(event) {
  trackProblemReviewEdit(event);
  return pruneDismissedProblemsForDocumentChange(event, updateProblemStatusBars);
}

module.exports = {
  configureProblemNavigation,
  registerProblemStatusBars,
  registerProblemHoverProvider,
  registerRepeatedWordCodeActionProvider,
  disposeProblemNavigation,
  updateProblemStatusBars,
  navigateToNextProblem,
  navigateToPrevProblem,
  selectDisplayProblem,
  showCurrentProblemActions,
  showProblemStatusMenu,
  resolveProblemStatusDisplayProblem,
  fixCurrentProblem,
  fixProblem,
  addWordToDictionary,
  openAcceptedWordsFile,
  addSpeakerNameToDictionary,
  addSpeakerLabelToExceptions,
  addSageCorrectionToExceptions,
  openSpeakerLabelExceptionsFile,
  dismissCurrentProblem,
  dismissProblem,
  restoreDismissedProblemsForActiveDocument,
  resetProblemNavigationIfDocumentChanged,
  handleProblemNavigationSelectionChange,
  getDocumentProblems,
  getVisibleDocumentProblems,
  getNavigableDocumentProblems,
  findDocumentProblemAtPosition,
  findDocumentProblemForRange,
  findDocumentProblemByKey,
  pruneDismissedProblemsForDocumentChange: handlePruneDismissedProblemsForDocumentChange,
  clearCurrentProblemHighlight,
  provideProblemHover,
  provideProblemCodeActions,
  createTextCorrectionExceptionActions,
  provideRepeatedWordCodeActions,
  resolveProblemForCodeActions,
  applyPreferredQuickFix,
  advanceProblemReview,
  handleQuickFixTap,
  findNearestProblemLeftOfCaret,
  findProblemForCodeActionCursor,
  findNearestProblemBeforePosition,
  findNearestProblemAfterPosition,
  navigatedProblemCursorPosition,
  finishProblemActionInPlace,
  positionAfterReplacement,
  speakerNameFromProblem,
  speakerLabelExceptionFromProblem,
  sageCorrectionExceptionFromProblem,
};
