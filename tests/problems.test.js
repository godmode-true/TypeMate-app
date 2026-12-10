const { test } = require("node:test");
const {
  api,
  packageJson,
  assert,
  childProcess,
  config,
  duplicates,
  escapeRegExp,
  fs,
  hyphenPlan,
  hyphenSuffixRules,
  os,
  parseJsonc,
  path,
  repeatedWords,
  sourceHasStatusBarCommand,
  textDocument,
  insertionChange,
  capitalizationPlan,
  assertCapPlan,
} = require("./helpers");


test("problem navigation commands are contributed", () => {
  const commandIds = new Set(packageJson.contributes.commands.map((entry) => entry.command));
  const extensionEntrySource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/extension.js"),
    "utf8",
  );
  const bootstrapSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-bootstrap.js"),
    "utf8",
  );
  const bootstrapSetupSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-bootstrap-setup.js"),
    "utf8",
  );
  const extensionSource = `${extensionEntrySource}\n${bootstrapSource}\n${bootstrapSetupSource}`;
  const activateSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"),
    "utf8",
  );
  const problemsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problems.js"),
    "utf8",
  );
  const problemCollectionSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problem-collection.js"),
    "utf8",
  );
  const transcriptHighlightSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/transcript-highlight-ranges.js"),
    "utf8",
  );
  const problemNavigationSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problem-navigation.js"),
    "utf8",
  );
  const problemStatusBarSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problem-status-bar.js"),
    "utf8",
  );
  const problemHighlightSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problem-highlight.js"),
    "utf8",
  );
  const hotstringHintsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/hotstring-hints.js"),
    "utf8",
  );

  const participantNamesSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/participant-names.js"),
    "utf8",
  );

  assert.ok(commandIds.has("typemate.gotoNextProblem"));
  assert.ok(commandIds.has("typemate.gotoPrevProblem"));
  assert.ok(commandIds.has("typemate.fixCurrentProblem"));
  assert.ok(commandIds.has("typemate.dismissCurrentProblem"));
  assert.ok(commandIds.has("typemate.openSpeakerLabelExceptionsFile"));
  assert.ok(commandIds.has("typemate.showProblemStatusMenu"));
  assert.ok(commandIds.has("typemate.rescanCurrentDocument"));
  assert.ok(commandIds.has("typemate.restartSageDocumentScan"));
  assert.ok(commandIds.has("typemate.clearSageDocumentProblems"));
  assert.ok(commandIds.has("typemate.addSageCorrectionToExceptions"));
  const problemBindings = packageJson.contributes.keybindings.filter((entry) =>
    ["typemate.gotoNextProblem", "typemate.gotoPrevProblem", "typemate.fixCurrentProblem", "typemate.dismissCurrentProblem"].includes(
      entry.command,
    ),
  );
  assert.deepEqual(
    problemBindings.map((entry) => entry.key).sort(),
    ["alt+[", "alt+]", "ctrl+alt+,", "ctrl+alt+."].sort(),
  );
  assert.ok(commandIds.has("typemate.restoreDismissedProblems"));
  assert.ok(commandIds.has("typemate.restoreLastProblemSkip"));
  assert.equal(
    sourceHasStatusBarCommand(problemStatusBarSource, "typeMateProblemFragmentStatusBar", "typemate.showCurrentProblemActions"),
    true,
  );
  assert.equal(
    sourceHasStatusBarCommand(problemStatusBarSource, "typeMateProblemCountStatusBar", "typemate.toggleProblemNav"),
    true,
  );
  assert.match(
    problemStatusBarSource,
    /registerCommand\("typemate\.toggleProblemNav",\s*\(target\) => actions\.advanceProblemReview\("displayed", target\)\)/u,
  );
  assert.equal(
    sourceHasStatusBarCommand(problemStatusBarSource, "typeMateProblemPrevStatusBar", "typemate.gotoPrevProblem"),
    true,
  );
  assert.equal(
    sourceHasStatusBarCommand(problemStatusBarSource, "typeMateProblemMenuStatusBar", "typemate.showProblemStatusMenu"),
    true,
  );
  assert.doesNotMatch(problemStatusBarSource, /typeMateProblem(?:Next|Resolve)StatusBar/u);
  const undoSkip = packageJson.contributes.keybindings.find((entry) => entry.command === "typemate.undoProblemSkip");
  assert.equal(undoSkip.key, "ctrl+z");
  assert.match(undoSkip.when, /typemate\.canUndoProblemSkip && \(editorTextFocus \|\| statusBarFocused\)/u);
  assert.equal(
    sourceHasStatusBarCommand(problemStatusBarSource, "typeMateSageScanStatusBar", "typemate.rescanCurrentDocument"),
    true,
  );
  assert.equal(
    sourceHasStatusBarCommand(problemStatusBarSource, "typeMateSageRestartStatusBar", "typemate.restartSageDocumentScan"),
    true,
  );
  assert.match(problemStatusBarSource, /typeMateSageRestartStatusBar[\s\S]*?text:\s*"\$\(debug-restart\)"/u);
  assert.match(problemStatusBarSource, /progress\.started/u);
  assert.match(problemStatusBarSource, /renderProblemReviewActions\(editor\.document, reviewedProblem\)/u);
  assert.match(problemStatusBarSource, /PROBLEM_STATUS_DISPLAY_MODE_LAST/u);
  assert.match(problemStatusBarSource, /function showProblemStatusMenu\(/u);
  assert.match(problemHighlightSource, /backgroundColor:\s*"rgba\(255,\s*208,\s*56,\s*0\.52\)"/u);
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/document-decorations.js"), "utf8"),
    /REPEATED_WORD_PROBLEM_BACKGROUND_COLOR/u,
  );
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/repeated-word-problems.js"), "utf8"),
    /REPEATED_WORD_PROBLEM_COLOR = "rgba\(255, 64, 64, 0\.95\)"/u,
  );
  assert.match(problemNavigationSource, /function selectDisplayProblem\(/u);
  assert.match(problemNavigationSource, /typemate\.addSageCorrectionToExceptions/u);
  assert.match(problemNavigationSource, /Добавить в исключения Sage/u);
  assert.match(problemNavigationSource, /findProblemForCodeActionCursor/u);
  assert.match(problemNavigationSource, /new vscode\.Selection\(landing,\s*landing\)/u);
  assert.match(problemNavigationSource, /function navigatedProblemCursorPosition\(/u);
  assert.match(problemNavigationSource, /function finishProblemActionInPlace\(/u);
  assert.match(problemNavigationSource, /function positionAfterReplacement\(/u);
  assert.doesNotMatch(problemNavigationSource, /revealNextProblemAfterAction/u);
  assert.match(activateSource, /d\.configureProblemNavigation\(/u);
  assert.match(activateSource, /onDecorationsUpdated:\s*d\.updateProblemStatusBars/u);
  assert.equal(packageJson.contributes.configuration.properties["typemate.problemStatusBarEnabled"].default, true);
  assert.equal(
    packageJson.contributes.configuration.properties["typemate.hotstringHintStatusBarEnabled"].default,
    true,
  );
  assert.equal(
    packageJson.contributes.configuration.properties["typemate.hotstringHintEditorBadgeEnabled"].default,
    false,
  );
  assert.equal(packageJson.contributes.configuration.properties["typemate.hotstringHintMinPrefixLength"].default, 2);
  assert.equal(packageJson.contributes.configuration.properties["typemate.hotstringHintMinPrefixLength"].maximum, 8);
  assert.equal(packageJson.contributes.configuration.properties["typemate.hotstringHintBadgeMaxMatches"].default, 2);
  assert.equal(packageJson.contributes.configuration.properties["typemate.hotstringHintBadgeMaxMatches"].maximum, 6);
  assert.equal(packageJson.contributes.configuration.properties["typemate.speakerNameCheckEnabled"].default, true);
  assert.equal(packageJson.contributes.configuration.properties["typemate.singleLetterWordCheckEnabled"].default, true);
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageCorrectionEnabled"].default, true);
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageCorrectionTimeoutMs"].default, 45000);
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageModelId"].default, "ai-forever/sage-fredt5-distilled-95m");
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageCheckScope"].default, "paragraph");
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageBatchSize"].default, 1);
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageBatchSize"].maximum, 32);
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageThreads"].default, "auto");
  assert.equal(packageJson.contributes.configuration.properties["typemate.sageProcessPriority"].default, "normal");
  assert.deepEqual(packageJson.contributes.configuration.properties["typemate.sageCorrectionIgnoreWords"].default, []);
  assert.deepEqual(
    packageJson.contributes.configuration.properties["typemate.singleLetterWordExceptions"].default,
    ["а", "б", "в", "ж", "и", "к", "о", "с", "у", "я", "a", "i"],
  );
  const hotstringHintUiSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/hotstring-hint-ui.js"),
    "utf8",
  );
  const typemateStatusBarSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/typemate-status-bar.js"),
    "utf8",
  );
  assert.match(activateSource, /d\.configureHotstringHintUi\(/u);
  assert.match(activateSource, /d\.registerHotstringHintStatusBar\(context\)/u);
  assert.match(extensionSource, /wireHotstringHintUi\(\)/u);
  assert.doesNotMatch(typemateStatusBarSource, /TypeMate Hotstring Hint/u);
  assert.doesNotMatch(typemateStatusBarSource, /attachHotstringHintStatusBar/u);
  assert.match(hotstringHintUiSource, /config\.get\("hotstringHintMinPrefixLength"/u);
  assert.doesNotMatch(hotstringHintUiSource, /config\.get\("minAutocompletePrefixLength"/u);
  assert.match(hotstringHintUiSource, /hotstringHintStatusBarEnabled/u);
  assert.match(hotstringHintUiSource, /typemate\.hotstringHint/u);
  assert.match(hotstringHintUiSource, /function registerHotstringHintStatusBar\(context\)/u);
  assert.match(hotstringHintUiSource, /function updateHotstringHintStatusBar\(/u);
  assert.match(hotstringHintUiSource, /formatHotstringHintStatusBarText/u);
  assert.doesNotMatch(hotstringHintUiSource, /statusBarItem\.warningBackground/u);
  assert.doesNotMatch(hotstringHintUiSource, /\$\(symbol-keyword\)/u);
  assert.doesNotMatch(hotstringHintUiSource, /charts\.yellow/u);
  assert.match(hotstringHintUiSource, /font-weight: 700/u);
  assert.match(hotstringHintUiSource, /const HOTSTRING_HINT_BADGE_TEXT_DECORATION = HOTSTRING_HINT_BADGE_SOLO_TEXT_DECORATION/u);
  assert.doesNotMatch(hotstringHintUiSource, /HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION[\s\S]*?font-size/u);
  assert.match(hotstringHintUiSource, /const HOTSTRING_HINT_BADGE_PRIMARY_COLOR = "#f2c94c"/u);
  assert.match(hotstringHintUiSource, /const HOTSTRING_HINT_BADGE_SECONDARY_COLOR = "#9aa4b2"/u);
  assert.match(hotstringHintUiSource, /const HOTSTRING_HINT_BADGE_FRAME_BORDER = "none"/u);
  assert.match(hotstringHintUiSource, /HOTSTRING_HINT_BADGE_UNIT_PADDING = "0"/u);
  assert.match(hotstringHintUiSource, /HOTSTRING_HINT_BADGE_UNIT_TEXT_DECORATION[\s\S]*vertical-align: baseline/u);
  assert.match(hotstringHintUiSource, /HOTSTRING_HINT_BADGE_LEAD_MARGIN = "0 0 0 0\.4ch"/u);
  assert.match(hotstringHintUiSource, /HOTSTRING_HINT_BADGE_SEPARATOR_TEXT_DECORATION/u);
  assert.match(
    hotstringHintUiSource,
    /const signature = \[[\s\S]*documentDecorationCacheKey\(editor\.document\)[\s\S]*position\.line[\s\S]*hotstringHintBadgePartSignature\(badgeParts\)/u,
  );
  assert.doesNotMatch(
    hotstringHintUiSource,
    /const signature = \[[\s\S]*position\.character[\s\S]*hotstringHintBadgePartSignature\(badgeParts\)/u,
  );
  assert.match(extensionSource, /m\.hotstringHintUi/u);
  assert.match(
    fs.readFileSync(
      path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-module-registry.js"),
      "utf8",
    ),
    /"hotstring-hints"/u,
  );
  assert.match(hotstringHintUiSource, /formatHotstringHintBadgeSegments/u);
  assert.match(hotstringHintsSource, /function hotstringHintBadgeSeparatorText\(\) \{[\s\S]*return HOTSTRING_HINT_BADGE_SEPARATOR_CHAR;/u);
  assert.match(hotstringHintsSource, /HOTSTRING_HINT_BADGE_SEPARATOR_CHAR = "·"/u);
  assert.match(hotstringHintsSource, /formatHotstringHintCompactMatchParts/u);
  assert.doesNotMatch(hotstringHintsSource, /kind === "remainder"/u);
  assert.match(hotstringHintsSource, /buildHotstringHintBadgeParts/u);
  assert.match(hotstringHintUiSource, /typeMateHotstringHintBadgePartDecorationTypes/u);
  assert.doesNotMatch(hotstringHintUiSource, /HOTSTRING_HINT_ACCEPT_BADGE/u);
  assert.match(hotstringHintUiSource, /createHotstringHintBadgeDecorationType/u);
  assert.doesNotMatch(hotstringHintUiSource, /typeMateHotstringHintAcceptDecorationType/u);
  assert.doesNotMatch(hotstringHintUiSource, /isExactHotstringHint/u);
  assert.doesNotMatch(hotstringHintUiSource, /развернуть Tab/u);
  assert.doesNotMatch(extensionSource, /function updateHotstringHintStatusBar\(\)/u);
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-wiring.js"), "utf8"),
    /configureInlineCompletionProvider\(/u,
  );
  const editorEventHandlersSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/editor-event-handlers.js"),
    "utf8",
  );
  assert.match(editorEventHandlersSource, /function runDocumentChangeTask\(label, task\)/u);
  assert.match(
    editorEventHandlersSource,
    /runDocumentChangeTask\("apply typing corrections then trigger inline"/u,
  );
  assert.doesNotMatch(editorEventHandlersSource, /runDocumentChangeTask\("trigger inline completion"/u);
  assert.match(editorEventHandlersSource, /await handlersConfig\.runTypingCorrectionsOnDocumentChange\(event, subtitleCorrection\)/u);
  assert.match(editorEventHandlersSource, /handlersConfig\.scheduleInlineCompletionTrigger\(event && event\.document/u);
  assert.match(activateSource, /d\.configureTypingCorrections\(/u);
  const typingCorrectionsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/typing-corrections.js"),
    "utf8",
  );
  assert.match(
    typingCorrectionsSource,
    /TYPING_CORRECTION_PIPELINE[\s\S]*?"applyDoubleSpaceComma"[\s\S]*?"applyHotstringExpansion"[\s\S]*?"applyCapitalizationCorrection"/u,
  );
  const inlineCompletionProviderSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-provider.js"),
    "utf8",
  );
  assert.match(inlineCompletionProviderSource, /const INLINE_COMPLETION_CONTEXT_CACHE_MS = 10000/u);
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-wiring.js"), "utf8"),
    /configureVlcSubtitleContext\(/u,
  );
  assert.match(extensionSource, /wireVlcSubtitleContext\(\)/u);
  assert.match(activateSource, /d\.configureEditorEventHandlers\(/u);
  assert.match(editorEventHandlersSource, /clearVlcSubtitleFileCaches\(\)/u);
  const vlcSubtitleContextSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/vlc-subtitle-context.js"),
    "utf8",
  );
  assert.match(vlcSubtitleContextSource, /const VLC_STATUS_CACHE_MS = 350/u);
  assert.match(vlcSubtitleContextSource, /const VLC_STATUS_PAUSED_CACHE_MS = 750/u);
  assert.match(vlcSubtitleContextSource, /const VLC_STATUS_UNAVAILABLE_CACHE_MS = 1500/u);
  assert.match(vlcSubtitleContextSource, /function vlcStatusCacheTtlMs\(/u);
  assert.match(vlcSubtitleContextSource, /function peekCachedVlcStatus\(/u);
  assert.match(vlcSubtitleContextSource, /function readVlcStatus\(config, options = \{\}\)/u);
  assert.match(vlcSubtitleContextSource, /function getCurrentSubtitleContextForVlcStatus\(vlcStatus/u);
  assert.doesNotMatch(extensionSource, /function readVlcStatus\(config\)/u);
  assert.match(activateSource, /d\.registerProblemHoverProvider\(context\)/u);
  assert.match(problemNavigationSource, /function registerProblemHoverProvider\(context\)/u);
  assert.match(problemNavigationSource, /function registerRepeatedWordCodeActionProvider\(context\)/u);
  assert.match(activateSource, /d\.configureDocumentDecorations\(/u);
  assert.doesNotMatch(extensionSource, /createDiagnosticCollection\("typemate"\)/u);
  const documentDecorationsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/document-decorations.js"),
    "utf8",
  );
  assert.match(documentDecorationsSource, /function refreshDocumentDecorationsNow\(document\)/u);
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"), "utf8"),
    /scheduleDocumentDecorationsStartupRetries\(context\)/u,
  );
  assert.match(
    editorEventHandlersSource,
    /onDidOpenTextDocument\(\(document\) => \{[\s\S]*?scheduleDocumentDecorationsUpdate\(document\)/u,
  );
  assert.match(
    documentDecorationsSource,
    /ensureParagraphPunctuationDecorationType\(\)[\s\S]*?textDecoration: createProblemSquiggleTextDecoration\(PARAGRAPH_PUNCTUATION_PROBLEM_COLOR\)/u,
  );
  assert.match(documentDecorationsSource, /ensureSpellingCorrectionDecorationType\(\)[\s\S]*?SPELLING_PROBLEM_COLOR/u);
  assert.match(
    documentDecorationsSource,
    /ensureSagePunctuationCorrectionDecorationType\(\)[\s\S]*?SAGE_PUNCTUATION_PROBLEM_COLOR/u,
  );
  assert.match(documentDecorationsSource, /ensureAgreementCorrectionDecorationType\(\)[\s\S]*?AGREEMENT_PROBLEM_COLOR/u);
  assert.match(problemCollectionSource, /PROBLEM_STATUS_KIND_COLOR = "editor\.foreground"/u);
  assert.match(problemCollectionSource, /PROBLEM_STATUS_FRAGMENT_COLOR = "charts\.red"/u);
  assert.match(problemStatusBarSource, /text: "→ " \+ replacement/u);
  assert.match(problemStatusBarSource, /"В словарь"/u);
  assert.match(problemStatusBarSource, /new vscode\.ThemeColor\(PROBLEM_STATUS_FRAGMENT_COLOR\)/u);
  assert.match(problemStatusBarSource, /text: scanUnfinished \? "0" : "\$\(check\) 0"/u);
  assert.doesNotMatch(problemStatusBarSource, /\$\(warning\)/u);
  assert.match(problemCollectionSource, /const vscode = require\("vscode"\)/u);
  assert.match(problemCollectionSource, /function createProblemRange\(problem\)/u);
  assert.match(problemCollectionSource, /function createProblemDecorationOptions\(matches\)/u);
  assert.match(transcriptHighlightSource, /function createSpeakerLabelDecorationOptions\(matches\)/u);
  assert.match(problemsSource, /require\("\.\/local-text-problems"\)/u);
  assert.match(problemsSource, /require\("\.\/speaker-label-exceptions"\)/u);
  assert.match(documentDecorationsSource, /PROBLEM_KIND_UNKNOWN_SPEAKER_NAME/u);
  assert.match(documentDecorationsSource, /PROBLEM_KIND_SINGLE_LETTER_WORD/u);
  assert.match(problemsSource, /require\("\.\/problem-collection"\)/u);
  assert.match(extensionSource, /m\.problems/u);
  assert.match(participantNamesSource, /PARTICIPANT_STATUS_BAR_PRIORITY = 99/u);
  assert.match(typemateStatusBarSource, /TYPEMATE_STATUS_BAR_PRIORITY = 99999/u);
  assert.match(
    typemateStatusBarSource,
    /participantNamesStatusBar = createStatusBarItem\(context, \{[\s\S]*?alignment: vscode\.StatusBarAlignment\.Left[\s\S]*?priority: statusBarConfig\.participantStatusBarPriority/u,
  );
});

test("manual Sage checks stay cold until explicitly started", () => {
  const sageProblemsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/sage-correction-problems.js"),
    "utf8",
  );
  const activateSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"),
    "utf8",
  );
  const document = textDocument(["Модератор: Это ошбика."]);
  const line = document.lineAt(0).text;
  const target = { line: 0, offset: "Модератор: ".length, text: "Это ошбика.", scope: "sentence" };

  assert.doesNotMatch(sageProblemsSource, /onDidChangeTextDocument|onDidChangeTextEditorSelection/u);
  assert.match(sageProblemsSource, /setInterval/u);
  assert.doesNotMatch(activateSource, /scheduleSageViewportScan/u);
  assert.match(activateSource, /syncSageProblemsForDocumentChange/u);
  assert.deepEqual(api.getSageCorrectionProblems(document), []);

  const problems = api.createProblemsFromSageResult(
    document,
    line,
    target,
    "sig",
    {
      ok: true,
      changed: true,
      corrected: "Это ошибка.",
      suggestions: [{ start: 4, end: 10, fragment: "ошбика", replacement: "ошибка" }],
    },
  );

  assert.equal(problems.length, 1);
  assert.equal(problems[0].kind, "textCorrection");
  assert.equal(problems[0].correctionCategory, "spelling");
  assert.equal(problems[0].rankedFixes[0].replacement, "ошибка");
});

test("Sage problems stay underlined while editing until replacement matches", () => {
  const lines = ["Модератор: Это ошбика."];
  const document = {
    get lineCount() {
      return lines.length;
    },
    lineAt(line) {
      return { text: lines[line] };
    },
  };
  const speaker = "Модератор: ";
  const target = { line: 0, offset: speaker.length, text: "Это ошбика.", scope: "sentence" };
  const problems = api.createProblemsFromSageResult(document, lines[0], target, "sig", {
    ok: true,
    changed: true,
    corrected: "Это ошибка.",
    suggestions: [{ start: 4, end: 10, fragment: "ошбика", replacement: "ошибка" }],
  });
  assert.equal(problems.length, 1);
  api.installSageDocumentProblemsForTests(document, problems);

  const insertAt = speaker.length;
  lines[0] = `${lines[0].slice(0, insertAt)}Ну ${lines[0].slice(insertAt)}`;
  assert.equal(
    api.syncSageProblemsForDocumentChange({
      document,
      contentChanges: [
        {
          text: "Ну ",
          range: {
            start: { line: 0, character: insertAt },
            end: { line: 0, character: insertAt },
          },
        },
      ],
    }),
    true,
  );

  let remapped = api.getSageCorrectionProblems(document);
  assert.equal(remapped.length, 1);
  assert.equal(lines[0].slice(remapped[0].start.character, remapped[0].end.character), "ошбика");
  assert.equal(remapped[0].start.character, problems[0].start.character + 3);

  const mid = remapped[0].start.character + 1;
  lines[0] = `${lines[0].slice(0, mid)}о${lines[0].slice(mid)}`;
  assert.equal(
    api.syncSageProblemsForDocumentChange({
      document,
      contentChanges: [
        {
          text: "о",
          range: {
            start: { line: 0, character: mid },
            end: { line: 0, character: mid },
          },
        },
      ],
    }),
    true,
  );
  remapped = api.getSageCorrectionProblems(document);
  assert.equal(remapped.length, 1);
  assert.equal(remapped[0].fragment, "оошбика");
  assert.equal(lines[0].slice(remapped[0].start.character, remapped[0].end.character), "оошбика");

  const liveStart = remapped[0].start.character;
  const liveEnd = remapped[0].end.character;
  lines[0] = `${lines[0].slice(0, liveStart)}ошибка${lines[0].slice(liveEnd)}`;
  assert.equal(
    api.syncSageProblemsForDocumentChange({
      document,
      contentChanges: [
        {
          text: "ошибка",
          range: {
            start: { line: 0, character: liveStart },
            end: { line: 0, character: liveEnd },
          },
        },
      ],
    }),
    true,
  );
  assert.deepEqual(api.getSageCorrectionProblems(document), []);
});

test("Sage apply fix uses the live range and refuses only invalid ranges", async () => {
  const lines = ["Модератор: Это ошбика."];
  const document = {
    get lineCount() {
      return lines.length;
    },
    lineAt(line) {
      return { text: lines[line] };
    },
  };
  const target = { line: 0, offset: "Модератор: ".length, text: "Это ошбика.", scope: "sentence" };
  const [problem] = api.createProblemsFromSageResult(document, lines[0], target, "sig", {
    ok: true,
    changed: true,
    corrected: "Это ошибка.",
    suggestions: [{ start: 4, end: 10, fragment: "ошбика", replacement: "ошибка" }],
  });
  api.installSageDocumentProblemsForTests(document, [problem]);

  const mid = problem.start.character + 1;
  lines[0] = `${lines[0].slice(0, mid)}о${lines[0].slice(mid)}`;
  api.syncSageProblemsForDocumentChange({
    document,
    contentChanges: [
      {
        text: "о",
        range: {
          start: { line: 0, character: mid },
          end: { line: 0, character: mid },
        },
      },
    ],
  });
  const [liveProblem] = api.getSageCorrectionProblems(document);
  assert.equal(liveProblem.fragment, "оошбика");

  let replacedWith = null;
  const applied = await api.applySageProblemFix(
    {
      document,
      edit: async (builder) => {
        builder({
          replace(_range, text) {
            replacedWith = text;
            lines[0] = `${lines[0].slice(0, liveProblem.start.character)}${text}${lines[0].slice(liveProblem.end.character)}`;
          },
        });
        return true;
      },
    },
    liveProblem,
  );
  assert.equal(applied, true);
  assert.equal(replacedWith, "ошибка");
  assert.deepEqual(api.getSageCorrectionProblems(document), []);

  const stale = {
    ...problem,
    start: { line: 0, character: 0 },
    end: { line: 0, character: 500 },
  };
  api.installSageDocumentProblemsForTests(document, [stale]);
  let edited = false;
  const refused = await api.applySageProblemFix(
    {
      document,
      edit: async () => {
        edited = true;
        return true;
      },
    },
    stale,
  );
  assert.equal(refused, false);
  assert.equal(edited, false);
});

test("Sage speaker-turn scope and real-error corpus keep quick fixes precise", () => {
  const corpus = JSON.parse(
    fs.readFileSync(path.resolve(__dirname, "fixtures/sage-real-error-corpus.json"), "utf8"),
  );
  const document = textDocument(corpus.map((entry) => entry.line));
  const targets = api.collectDocumentSageTargets(document, { scope: "speakerTurn" });

  assert.equal(targets.length, corpus.length);
  assert.equal(targets[0].text, "Я делала это, потом я сделал себе чай.");
  assert.equal(targets[0].offset, "Модератор: ".length);
  assert.equal(targets[0].scope, "paragraph");
  assert.deepEqual(api.collectDocumentSageTargets(document, { scope: "sentence" })[0], {
    line: 0,
    text: "Я делала это, потом я сделал себе чай.",
    offset: "Модератор: ".length,
    scope: "sentence",
  });
  const multiSentenceDocument = textDocument(["Модератор: Первая фраза. Вторая фраза."]);
  assert.equal(api.collectDocumentSageTargets(multiSentenceDocument, { scope: "paragraph" }).length, 1);
  assert.equal(api.collectDocumentSageTargets(multiSentenceDocument, { scope: "speakerTurn" }).length, 1);
  assert.equal(api.collectDocumentSageTargets(multiSentenceDocument, { scope: "sentence" }).length, 2);

  const longReply = `Модератор: ${"Очень длинный ответ респондента. ".repeat(40).trim()}`;
  assert.ok(longReply.length > 800);
  assert.equal(api.collectDocumentSageTargets(textDocument([longReply]), { scope: "paragraph" }).length, 1);

  const wrappedPlain = textDocument([
    "Праведи пооолный аудит проекта. Пока",
    "ничего не меняй.",
    "",
    "Она сказал, что всё готово.",
  ]);
  const wrappedTurnTargets = api.collectDocumentSageTargets(wrappedPlain, { scope: "speakerTurn" });
  assert.equal(wrappedTurnTargets.length, 2);
  assert.equal(
    wrappedTurnTargets[0].text,
    "Праведи пооолный аудит проекта. Пока ничего не меняй.",
  );
  assert.ok(Array.isArray(wrappedTurnTargets[0].sourceSpans));
  assert.equal(wrappedTurnTargets[0].sourceSpans.length, 2);
  assert.equal(wrappedTurnTargets[1].text, "Она сказал, что всё готово.");
  const wrappedSentenceTargets = api.collectDocumentSageTargets(wrappedPlain, { scope: "sentence" });
  assert.equal(wrappedSentenceTargets.length, 3);
  assert.equal(wrappedSentenceTargets[0].text, "Праведи пооолный аудит проекта.");
  assert.equal(wrappedSentenceTargets[1].text, "Пока ничего не меняй.");
  assert.equal(wrappedSentenceTargets[1].sourceSpans.length, 2);

  const consecutivePlain = textDocument([
    "$komfi-project-health",
    "Праведи пооолный аудит проекта. Пока ничего не меняй.",
    "Объясни простыми словами 3 самых важных улучшения:",
    "Что не так, зачем исправлять и как проверить результат. Она сказал, что придет.",
    "$komfi-project-health",
    "Сделай пункт 1. Остальные пункты пока не",
  ]);
  const consecutiveTurnTargets = api.collectDocumentSageTargets(consecutivePlain, { scope: "speakerTurn" });
  assert.ok(consecutiveTurnTargets.length >= 4);
  assert.equal(consecutiveTurnTargets.length, 4);
  assert.ok(consecutiveTurnTargets.every((target) => !String(target.text).includes("$komfi")));
  assert.equal(
    consecutiveTurnTargets.find((target) => target.text.includes("Праведи")).text,
    "Праведи пооолный аудит проекта. Пока ничего не меняй.",
  );
  assert.equal(
    consecutiveTurnTargets.find((target) => target.text.includes("Она сказал")).text,
    "Что не так, зачем исправлять и как проверить результат. Она сказал, что придет.",
  );
  assert.ok(consecutiveTurnTargets.every((target) => target.text.length < 200));

  const joinedTarget = wrappedTurnTargets[0];
  const pravediStart = joinedTarget.text.indexOf("Праведи");
  const problems = api.createProblemsFromSageResult(
    wrappedPlain,
    wrappedPlain.lineAt(0).text,
    joinedTarget,
    "sig-wrapped",
    {
      ok: true,
      changed: true,
      corrected: joinedTarget.text.replace("Праведи", "Проведи"),
      suggestions: [
        {
          start: pravediStart,
          end: pravediStart + "Праведи".length,
          fragment: "Праведи",
          replacement: "Проведи",
          category: "spelling",
          tag: "replace",
        },
      ],
    },
  );
  assert.equal(problems.length, 1);
  assert.equal(problems[0].start.line, 0);
  assert.equal(problems[0].fragment, "Праведи");
  assert.equal(problems[0].replacement, "Проведи");

  for (let lineIndex = 0; lineIndex < corpus.length; lineIndex += 1) {
    const entry = corpus[lineIndex];
    const line = document.lineAt(lineIndex).text;
    const target = targets[lineIndex];
    const spec = entry.expect || entry.reject;
    const contextStart = spec.context ? target.text.indexOf(spec.context) : -1;
    const localStart =
      contextStart >= 0 ? contextStart + spec.context.indexOf(spec.fragment) : target.text.indexOf(spec.fragment);
    assert.ok(localStart >= 0, `${entry.id}: fragment must exist in target text`);
    const corrected = `${target.text.slice(0, localStart)}${spec.replacement}${target.text.slice(
      localStart + spec.fragment.length,
    )}`;
    const problems = api.createProblemsFromSageResult(document, line, target, `sig-${entry.id}`, {
      ok: true,
      changed: true,
      corrected,
      suggestions: [
        {
          start: localStart,
          end: localStart + spec.fragment.length,
          fragment: spec.fragment,
          replacement: spec.replacement,
          category: spec.category,
          tag: spec.replacement ? "replace" : "delete",
        },
      ],
    });

    if (entry.reject) {
      assert.deepEqual(problems, [], `${entry.id}: unsafe model suggestion must be hidden`);
      continue;
    }

    assert.equal(problems.length, 1, `${entry.id}: expected one quick fix`);
    assert.equal(problems[0].fragment, spec.fragment);
    assert.equal(problems[0].replacement, spec.replacement);
    assert.equal(problems[0].correctionCategory, spec.category);
  }
});

test("Sage exception quick fix uses the whole word when a model span starts inside it", () => {
  const line = "Русиля: занимаюсь связью с акимата, местного.";
  const document = textDocument([line]);
  const target = { line: 0, offset: "Русиля: ".length, text: line.slice("Русиля: ".length), scope: "sentence" };
  const localStart = target.text.indexOf("кимата");

  const problems = api.createProblemsFromSageResult(document, line, target, "sig", {
    ok: true,
    changed: true,
    corrected: target.text.replace(/\.$/u, "!"),
    suggestions: [
      {
        start: localStart,
        end: localStart + "кимата".length,
        fragment: "кимата",
        replacement: "кимате",
      },
    ],
  });
  const problem = problems.find((item) => item.replacement === "кимате");

  assert.ok(problem);
  assert.equal(problem.fragment, "кимата");
  assert.equal(problem.ignoreFragment, "акимата");
  assert.equal(api.sageCorrectionExceptionFromProblem(problem), "акимата");
});

test("Sage service prefers a windowless Python launcher on Windows", () => {
  const serviceSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/sage-correction-service.js"),
    "utf8",
  );

  assert.match(serviceSource, /process\.platform === "win32" \? "pyw -3" : "python3"/u);
  assert.match(serviceSource, /function resolveWindowedPythonExecutable\(/u);
  assert.match(serviceSource, /baseName === "py\.exe" \|\| baseName === "py"[\s\S]*?"pyw\.exe"/u);
  assert.match(serviceSource, /baseName === "python\.exe" \|\| baseName === "python"[\s\S]*?"pythonw\.exe"/u);
  assert.match(serviceSource, /detached:\s*process\.platform !== "win32"/u);
  assert.match(serviceSource, /windowsHide:\s*true/u);
  assert.match(serviceSource, /DEFAULT_MODEL_ID = "ai-forever\/sage-fredt5-distilled-95m"/u);
  assert.match(serviceSource, /DEFAULT_SAGE_BATCH_SIZE = 1/u);
  assert.match(serviceSource, /function resolveSageBatchSize\(/u);
  assert.match(serviceSource, /TYPEMATE_SAGE_THREADS:\s*threads/u);
  assert.match(serviceSource, /applyWindowsSageProcessPriority\(child,\s*serviceState\.processPriority\)/u);
  assert.match(serviceSource, /const chunkSize = resolveSageBatchSize\(serviceState\.batchSize\)/u);
});

test("Sage document scan and backend use real batch inference", () => {
  const sageProblemsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/sage-correction-problems.js"),
    "utf8",
  );
  const sageLibSource = fs.readFileSync(path.resolve(__dirname, "../scripts/sage_correction_lib.py"), "utf8");

  assert.match(sageProblemsSource, /configureSageCorrectionService\(\{[\s\S]*batchSize:[\s\S]*threads:[\s\S]*processPriority:/u);
  assert.match(sageProblemsSource, /readSageTargetOptions\(config\)/u);
  assert.match(sageProblemsSource, /collectDocumentSageTargets\(document,\s*readSageTargetOptions\(config\)\)/u);
  assert.match(sageProblemsSource, /scanSageTargetBatch\(document,\s*\[targets\[index\]\],\s*generation,\s*timeoutMs\)/u);
  assert.match(sageProblemsSource, /bounceSharedSageServerAfterStuckRequest/u);
  assert.match(sageProblemsSource, /state\.targets = targets/u);
  assert.match(sageProblemsSource, /function canContinueSageDocumentScan\(state\)/u);
  assert.match(sageProblemsSource, /if \(canContinueSageDocumentScan\(state\)\)/u);
  assert.match(sageProblemsSource, /return resumeSageDocumentScan\(targetDocument,\s*config\)/u);
  assert.match(sageProblemsSource, /runSageDocumentScan\(document,\s*config,\s*targets,\s*generation,\s*scanned\)/u);
  assert.match(sageProblemsSource, /async function restartCurrentSageDocumentScan\(/u);
  assert.match(sageProblemsSource, /async function scanSageTargetBatch\(/u);
  assert.match(sageProblemsSource, /requestSageCorrections\(\s*items\.map\(\(item\) => item\.payload\.requestText\)/u);
  assert.doesNotMatch(sageProblemsSource, /promptDeleteMediaAfterSage|requestTypeMateDeleteJob/u);

  assert.match(sageLibSource, /def generate_corrections\(/u);
  assert.match(sageLibSource, /def _generate_correction_batch\(/u);
  assert.match(sageLibSource, /DEFAULT_MODEL_ID = "ai-forever\/sage-fredt5-distilled-95m"/u);
  assert.match(sageLibSource, /FAST_MODEL_ID = "ai-forever\/sage-fredt5-distilled-95m"/u);
  assert.match(sageLibSource, /FALLBACK_MODEL_ID = "ai-forever\/sage-fredt5-distilled-95m"/u);
  assert.match(sageLibSource, /def prepare_sage_model_for_device\(/u);
  assert.match(sageLibSource, /torch\.cuda\.is_bf16_supported\(\)/u);
  assert.match(sageLibSource, /dtype=torch\.bfloat16/u);
  assert.match(sageLibSource, /model\.generate\(\*\*inputs,\s*use_cache=True,\s*max_new_tokens=max_new_tokens\)/u);
  assert.match(sageLibSource, /def correct_texts[\s\S]*generate_corrections\(tokenizer,\s*model,\s*check_texts/u);
  assert.match(sageLibSource, /_is_out_of_memory_error\(exc\)[\s\S]*normalized\[:midpoint\][\s\S]*normalized\[midpoint:\]/u);
  assert.match(sageLibSource, /def build_word_suggestions\(/u);
  assert.match(sageLibSource, /def build_punctuation_suggestions\(/u);
  assert.match(sageLibSource, /SUBORDINATE_COMMA_CONNECTORS/u);
  assert.match(sageLibSource, /COMPOUND_CONJUNCTION_PREFIXES_BEFORE_CHTO/u);
  assert.match(sageLibSource, /def is_safe_comma_insertion\(/u);
  assert.match(sageLibSource, /def is_safe_comma_deletion\(/u);
  assert.match(sageLibSource, /def word_edit_distance\(/u);
  assert.match(sageLibSource, /def is_plausible_spelling_distance\(/u);
  assert.match(sageLibSource, /word_known\(frag_word\)[\s\S]*word_known\(repl_word\)/u);
  assert.doesNotMatch(sageLibSource, /return \[correct_text\(tokenizer,\s*model,\s*text/u);
});

test("Sage punctuation diff keeps only low-risk comma suggestions", () => {
  const { buildPunctuationDiffSuggestions } = require(path.resolve(
    __dirname,
    "../vscode-extension/typemate-vscode/lib/sage-correction-filters.js",
  ));
  const unsafeCases = [
    [
      "Прошу вас написать имена на бумажках с ударением для меня, чтобы я была вежлива.",
      "Прошу вас написать имена на бумажках с ударением для меня чтобы я была вежлива.",
    ],
    [
      "На самом деле, когда заполняешь всякие формуляры, это напрягает.",
      "На самом деле когда заполняешь всякие формуляры, это напрягает.",
    ],
    [
      "Я из корпоративного департамента, Департамента корпоративной связи.",
      "Я из корпоративного департамента Департамента корпоративной связи.",
    ],
    ["Нам нужно сегодня покреативить.", "Нам нужно сегодня, покреативить."],
    ["Он работает как инженер.", "Он работает, как инженер."],
    ["Такой же как раньше.", "Такой же, как раньше."],
    ["А еще если получится.", "А еще, если получится."],
    ["Я ушел потому что устал.", "Я ушел потому, что устал."],
  ];

  for (const [original, corrected] of unsafeCases) {
    assert.deepEqual(buildPunctuationDiffSuggestions(original, corrected, 8), []);
  }

  assert.deepEqual(buildPunctuationDiffSuggestions("Я вижу что вы пришли.", "Я вижу, что вы пришли.", 8), [
    {
      start: 2,
      end: 6,
      fragment: "вижу",
      replacement: "вижу,",
      label: "вижу,",
      category: "punctuation",
      tag: "replace",
    },
  ]);
  assert.deepEqual(buildPunctuationDiffSuggestions("Я вижу как он идет.", "Я вижу, как он идет.", 8), [
    {
      start: 2,
      end: 6,
      fragment: "вижу",
      replacement: "вижу,",
      label: "вижу,",
      category: "punctuation",
      tag: "replace",
    },
  ]);
  assert.deepEqual(
    buildPunctuationDiffSuggestions(
      "Первое задание, которое я хочу вам, предложить, называется разминкой.",
      "Первое задание, которое я хочу вам предложить, называется разминкой.",
      8,
    ),
    [
      {
        start: 34,
        end: 35,
        fragment: ",",
        replacement: "",
        label: "удалить запятую",
        category: "punctuation",
        tag: "delete",
      },
    ],
  );

  const pythonCases = [
    ...unsafeCases.map(([original, corrected]) => ({ original, corrected, count: 0 })),
    { original: "Я вижу что вы пришли.", corrected: "Я вижу, что вы пришли.", count: 1, replacement: "вижу," },
    { original: "Я вижу как он идет.", corrected: "Я вижу, как он идет.", count: 1, replacement: "вижу," },
    {
      original: "Первое задание, которое я хочу вам, предложить, называется разминкой.",
      corrected: "Первое задание, которое я хочу вам предложить, называется разминкой.",
      count: 1,
      replacement: "",
    },
  ];
  const pythonScript = [
    "import json",
    "import sys",
    `sys.path.insert(0, ${JSON.stringify(path.resolve(__dirname, "../scripts"))})`,
    "from sage_correction_lib import build_punctuation_suggestions",
    `cases = json.loads(${JSON.stringify(JSON.stringify(pythonCases))})`,
    "for case in cases:",
    "    suggestions = build_punctuation_suggestions(case['original'], case['corrected'], 8)",
    "    if len(suggestions) != case['count']:",
    "        raise AssertionError(f\"{case['original']!r}: expected {case['count']}, got {suggestions!r}\")",
    "    if 'replacement' in case and not any(item.get('replacement') == case['replacement'] for item in suggestions):",
    "        raise AssertionError(f\"{case['original']!r}: missing replacement {case['replacement']!r}: {suggestions!r}\")",
    "print('ok')",
  ].join("\n");

  const configuredPython = String(process.env.TYPEMATE_PYTHON || "").trim();
  const pythonCommand = configuredPython || "py";
  const pythonArgs = configuredPython
    ? ["-X", "utf8", "-c", pythonScript]
    : ["-3", "-X", "utf8", "-c", pythonScript];
  const pythonResult = childProcess.execFileSync(pythonCommand, pythonArgs, {
    cwd: path.resolve(__dirname, ".."),
    encoding: "utf8",
  });
  assert.equal(pythonResult.trim(), "ok");
});

test("Sage filters unsafe suggestions and respects local dictionaries", () => {
  const line = "Айдана: Русиля сказала про RRP и иногда.";
  const document = textDocument([line]);
  const target = { line: 0, offset: "Айдана: ".length, text: "Русиля сказала про RRP и иногда.", scope: "sentence" };

  assert.equal(
    api.isTrustworthySageSpan(line, line.indexOf("иногда"), line.indexOf("иногда") + "иногда".length, "иногда", ","),
    false,
  );

  api.configureSageCorrectionProblems({
    readParticipantNames: () => ["Русиля"],
    readEnabledHotstringAbbreviations: () => new Set(["rrp"]),
    readEnabledHotstringTitleWords: () => new Set(),
  });
  try {
    const problems = api.createProblemsFromSageResult(document, line, target, "sig", {
      ok: true,
      changed: true,
      corrected: "Русили сказала про RPP и иногда.",
      suggestions: [
        { start: 0, end: 6, fragment: "Русиля", replacement: "Русили" },
        { start: target.text.indexOf("RRP"), end: target.text.indexOf("RRP") + 3, fragment: "RRP", replacement: "RPP" },
      ],
    });

    assert.deepEqual(problems, []);
  } finally {
    api.configureSageCorrectionProblems({
      readParticipantNames: () => [],
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
    });
  }
});

test("Sage creates fixes only from model corrections, not local punctuation rules", () => {
  const line = "Модератор: первое задание, которое я хочу вам, предложить, называется тестом.";
  const text = "первое задание, которое я хочу вам, предложить, называется тестом.";
  const document = textDocument([line]);
  const target = { line: 0, offset: "Модератор: ".length, text, scope: "sentence" };

  assert.deepEqual(
    api.createProblemsFromSageResult(document, line, target, "sig", {
      ok: true,
      accepted: false,
      changed: true,
      corrected: "первое задание, которое я хочу вам предложить, называется тестом.",
      suggestions: [],
    }),
    [],
  );

  assert.deepEqual(
    api.createProblemsFromSageResult(document, line, target, "sig", {
      ok: true,
      changed: false,
      corrected: text,
      suggestions: [],
    }),
    [],
  );

  const problems = api.createProblemsFromSageResult(document, line, target, "sig", {
    ok: true,
    changed: true,
    corrected: "первое задание, которое я хочу вам предложить, называется тестом.",
    suggestions: [
      {
        start: text.indexOf("вам") + "вам".length,
        end: text.indexOf("вам") + "вам".length + 1,
        fragment: ",",
        replacement: "",
        tag: "delete",
        category: "punctuation",
      },
    ],
  });

  assert.deepEqual(
    problems.map((problem) => ({ fragment: problem.fragment, replacement: problem.replacement })),
    [{ fragment: ",", replacement: "" }],
  );
});

test("Sage quick fixes use the full backend-vetted replacement", () => {
  const line = "Модератор: на вашвзгляд,д что мешает бизнесу?";
  const text = "на вашвзгляд,д что мешает бизнесу?";
  const document = textDocument([line]);
  const target = { line: 0, offset: "Модератор: ".length, text, scope: "sentence" };

  const problems = api.createProblemsFromSageResult(document, line, target, "sig", {
    ok: true,
    changed: true,
    corrected: "на ваш взгляд,д что мешает бизнесу?",
    suggestions: [
      {
        start: text.indexOf("вашвзгляд"),
        end: text.indexOf("вашвзгляд") + "вашвзгляд".length,
        fragment: "вашвзгляд",
        replacement: "ваш взгляд",
      },
    ],
  });

  assert.deepEqual(
    problems.map((problem) => ({ fragment: problem.fragment, replacement: problem.replacement })),
    [{ fragment: "вашвзгляд", replacement: "ваш взгляд" }],
  );
});

test("Sage does not resurrect corrected-text changes without backend suggestions", () => {
  const line = "Модератор: как Дима, только в конце «Ш».";
  const text = "как Дима, только в конце «Ш».";
  const document = textDocument([line]);
  const target = { line: 0, offset: "Модератор: ".length, text, scope: "sentence" };

  assert.deepEqual(
    api.createProblemsFromSageResult(document, line, target, "sig", {
      ok: true,
      changed: true,
      corrected: 'Как Дима, только в конце "Ш".',
      suggestions: [],
    }),
    [],
  );
});

test("the same Sage typo at two positions can be reviewed and skipped separately", () => {
  const prefix = "Модератор: ";
  const text = "Сначала была ошбика, а затем случилась другая ошбика.";
  const document = textDocument([prefix + text]);
  const [first, second] = api.createProblemsFromSageResult(
    document, prefix + text, { line: 0, offset: prefix.length, text, scope: "sentence" }, "sig",
    {
      ok: true,
      changed: true,
      corrected: text.replaceAll("ошбика", "ошибка"),
      suggestions: [text.indexOf("ошбика"), text.lastIndexOf("ошбика")].map((start) => ({
        start, end: start + "ошбика".length, fragment: "ошбика", replacement: "ошибка",
      })),
    },
  );
  assert.ok(first && second);
  assert.notEqual(first.key, second.key);
  assert.deepEqual(api.filterDismissedProblems([first, second], new Set([first.key])), [second]);
});

test("problem navigation keybindings read dashboard settings and format status labels", () => {
  const config = {
    get(key, fallback) {
      const values = {
        problemNavigationNextKey: "alt+]",
        problemNavigationPrevKey: "alt+[",
        problemNavigationFixKey: "ctrl+alt+.",
        problemNavigationDismissKey: "ctrl+alt+,",
      };
      return Object.prototype.hasOwnProperty.call(values, key) ? values[key] : fallback;
    },
  };

  assert.equal(api.normalizeVSCodeKeybinding(" Ctrl + Alt + . ", "alt+]"), "ctrl+alt+.");
  assert.equal(api.formatKeybindingLabel("ctrl+alt+,"), "Ctrl+Alt+,");
  assert.equal(api.formatProblemStatusSkipText(), "Пропустить");
  assert.equal(api.formatProblemStatusFixText(), "Исправить");
  assert.equal(api.formatProblemStatusPrevText(), "$(chevron-left)");
  assert.equal(api.formatProblemStatusNextText(), "$(chevron-right)");
  assert.equal(api.formatProblemNavigateNextTooltip(config), "Следующее замечание (Alt+]).");
  assert.equal(api.formatProblemResolveTooltip({ title: "Test", fragment: "x" }, config), "Пропустить это замечание (Ctrl+Alt+,)");
  assert.equal(api.formatProblemFixTooltip({ title: "Test", fragment: "x", kind: "repeatedWord" }, config), "Исправить замечание: Ctrl+Alt+.");
});

test("status bar follows the caret until a particular problem is under review", () => {
  const problems = [
    { key: "first", start: { line: 0, character: 1 }, end: { line: 0, character: 3 } },
    { key: "last", start: { line: 2, character: 4 }, end: { line: 2, character: 6 } },
  ];
  const editor = { document: { uri: { toString: () => "file:///test.txt" } } };

  assert.equal(api.resolveProblemStatusDisplayProblem(problems, editor).key, "first");
  const beforeFirst = { line: 0, character: 0 };
  editor.selection = { active: beforeFirst, start: beforeFirst, end: beforeFirst };
  assert.equal(api.resolveProblemStatusDisplayProblem(problems, editor).key, "first");
  const between = { line: 1, character: 0 };
  editor.selection = { active: between, start: between, end: between };
  assert.equal(api.resolveProblemStatusDisplayProblem(problems, editor).key, "last");
  assert.equal(
    api.resolveProblemStatusDisplayProblem(problems, editor, {
      documentId: api.documentProblemDocumentId(editor.document),
      problemKey: "first",
      navigationHighlightActive: true,
    }).key,
    "first",
  );
});

test("problem keyboard navigation lands the caret at the end of the problem range", () => {
  const end = { line: 1, character: 7 };

  assert.equal(api.navigatedProblemCursorPosition({ start: { line: 1, character: 3 }, end }), end);
});

test("problem squiggle underline is offset below descenders", () => {
  const decoration = api.createProblemSquiggleTextDecoration("rgba(1, 2, 3, 0.4)");

  assert.match(decoration, /^underline wavy rgba\(1, 2, 3, 0\.4\)/u);
  assert.match(decoration, /text-underline-offset:\s*0\.2em/u);
  assert.match(decoration, /text-decoration-skip-ink:\s*none/u);
});

test("repeated word detection ignores casing-only duplicates", () => {
  assert.equal(api.shouldIgnoreRepeatedWordDueToCasing("в", "В"), true);
  assert.equal(api.shouldIgnoreRepeatedWordDueToCasing("В", "В"), true);
  assert.equal(api.shouldIgnoreRepeatedWordDueToCasing("Кто", "Кто"), true);
  assert.equal(api.shouldIgnoreRepeatedWordDueToCasing("Не", "не"), false);
  assert.equal(api.shouldIgnoreRepeatedWordDueToCasing("кто", "кто"), false);

  assert.deepEqual(repeatedWords(["Если в В добавить"]), []);
  assert.deepEqual(repeatedWords(["Модератор: В B варианте мне понравилось"]), []);
  assert.deepEqual(repeatedWords(["В Варианте всё понятно"]), []);
});

test("repeated word detection marks adjacent repeated words", () => {
  const line = "Кто кто сказал, что это это не так?";
  assert.deepEqual(repeatedWords([line]), [
    {
      start: { line: 0, character: 4 },
      end: { line: 0, character: 7 },
      word: "кто",
      previousWord: "Кто",
    },
    {
      start: { line: 0, character: 24 },
      end: { line: 0, character: 27 },
      word: "это",
      previousWord: "это",
    },
  ]);
});

test("repeated word detection ignores punctuation, hyphenated forms, and configured exceptions", () => {
  assert.deepEqual(repeatedWords(["да, да. Кто-кто?"]), []);
  assert.deepEqual(repeatedWords(["ха ха", "Duran Duran"]), []);
  assert.deepEqual(repeatedWords(["да да"], { ignorePairs: ["да"] }), []);
  assert.deepEqual(repeatedWords(["да да"], { ignorePairs: [] }), [
    {
      start: { line: 0, character: 3 },
      end: { line: 0, character: 5 },
      word: "да",
      previousWord: "да",
    },
  ]);
});

test("repeated word detection handles whitespace across lines", () => {
  assert.deepEqual(repeatedWords(["это", "это"]), [
    {
      start: { line: 1, character: 0 },
      end: { line: 1, character: 3 },
      word: "это",
      previousWord: "это",
    },
  ]);
  assert.deepEqual(repeatedWords(["это.", "это"]), []);
});

test("repeated word hover explains what to check", () => {
  assert.deepEqual(api.findRepeatedWordMatchAtPosition(textDocument(["Не не знаю"]), { line: 0, character: 4 }), {
    start: { line: 0, character: 3 },
    end: { line: 0, character: 5 },
    word: "не",
    previousWord: "Не",
  });
  assert.equal(api.findRepeatedWordMatchAtPosition(textDocument(["Не не знаю"]), { line: 0, character: 1 }), null);
  assert.deepEqual(
    api.findRepeatedWordMatchForRange(textDocument(["Не не знаю"]), {
      start: { line: 0, character: 3 },
      end: { line: 0, character: 5 },
    }),
    {
      start: { line: 0, character: 3 },
      end: { line: 0, character: 5 },
      word: "не",
      previousWord: "Не",
    },
  );
  assert.equal(
    api.createRepeatedWordHoverDetails({ previousWord: "Не", word: "не" }),
    "«Не не»: Возможный повтор слов.",
  );
  assert.equal(
    api.createRepeatedWordHoverMessage({ previousWord: "Не", word: "не" }),
    "«Не не»: Возможный повтор слов.",
  );
});

test("unknown speaker name check uses participant names and skips technical labels", () => {
  const document = textDocument([
    "Аыймгуль: Я думаю, что это правильно.",
    "Жулдыыз: Да.",
    "Айымгуль: Я думаю, что это правильно.",
    "Жулдыз: Да.",
    "Респондент 1: Я думаю, что это правильно.",
    "Участник: Я думаю, что это правильно.",
    "Гость 1: Я думаю, что это правильно.",
    "R1: I think so.",
    "00:01:02 --> 00:01:04",
  ]);

  const matches = api.findUnknownSpeakerNameRanges(document, {
    participantNames: ["Айымгуль", "Жулдыз"],
    speakerLabelExceptions: ["Гость"],
  });

  assert.equal(matches.length, 2);
  assert.equal(matches[0].labelName, "Аыймгуль");
  assert.equal(matches[0].nameCandidate, "Аыймгуль");
  assert.deepEqual(matches[0].nameSuggestions, ["Айымгуль"]);
  assert.deepEqual(matches[0].start, { line: 0, character: 0 });
  assert.deepEqual(matches[0].end, { line: 0, character: "Аыймгуль".length });
  assert.equal(matches[1].labelName, "Жулдыыз");
  assert.deepEqual(matches[1].nameSuggestions, ["Жулдыз"]);

  assert.deepEqual(
    api.findSimilarSpeakerNameSuggestions("Жулдыыз", api.createKnownSpeakerNameCandidates(["Жулдыз", "Камшат"])),
    ["Жулдыз"],
  );
  assert.deepEqual(
    api.findSimilarSpeakerNameSuggestions("Айымгуль", api.createKnownSpeakerNameCandidates(["Айгуль"])),
    [],
  );
  assert.deepEqual(
    api.findSimilarSpeakerNameSuggestions("Жудлыз", api.createKnownSpeakerNameCandidates(["Жулдыз"])),
    ["Жулдыз"],
  );

  const problems = api.collectDocumentProblems(document, {
    repeatedWordHighlightEnabled: false,
    duplicateSpeakerHighlightEnabled: false,
    paragraphPunctuationCheckEnabled: false,
    speakerNameCheckEnabled: true,
    singleLetterWordCheckEnabled: false,
    participantNames: ["Айымгуль", "Жулдыз"],
    speakerLabelExceptions: ["Гость"],
  });
  assert.equal(problems.length, 2);
  assert.equal(problems[0].kind, "unknownSpeakerName");
  assert.equal(problems[0].title, "Проверьте имя участника");
  assert.equal(problems[0].fragment, "Аыймгуль");
  assert.deepEqual(problems[1].nameSuggestions, ["Жулдыз"]);
});

test("reference names recognise native spellings and leave unfamiliar labels for review", () => {
  const document = textDocument([
    "Аружан: Да.",
    "Нилуфар: Да.",
    "Бобомурод: Да.",
    "Абдулази: Да.",
    "Мырзайым: Да.",
    "Едгорбек: Да.",
    "Дзвіна: Так.",
    "Dumitru: Da.",
    "Bibigözel: Hawa.",
    "Аруузат: Да.",
    "Улуғбек: Да.",
    "Александр Петров: Да.",
    "Նարեկ: Այո։",
    "Hüseyn: Bəli.",
    "Siobhan: Yes.",
    "Сиобханй: Да.",
    "Изобретаонн: Да.",
    "Qwjxna: Yes.",
    "Speaker 2: Yes.",
    "URL: https://example.org",
    "R1: Yes.",
    "Тема: Обсуждение.",
    "00:01:02 --> 00:01:04",
  ]);
  const names = api.findUnknownSpeakerNameRanges(document).map((match) => match.nameCandidate);
  assert.deepEqual(names, ["Сиобханй", "Изобретаонн", "Qwjxna"]);
  assert.deepEqual(api.findUnknownSpeakerNameRanges(document, {
    participantNames: ["Сиобханй", "Изобретаонн", "Qwjxna"],
  }), []);
});

test("quick fix menu resolves unknown speaker name left of the caret without selection", () => {
  const Module = require("node:module");
  const originalLoad = Module._load;
  const line = "Жулдыыз: Я думаю, что это правильно.";
  const document = {
    uri: { toString: () => "file:///unknown-speaker.txt" },
    lineCount: 1,
    version: 1,
    isClosed: false,
    lineAt: () => ({ text: line }),
  };
  const editor = {
    document,
    selection: { active: { line: 0, character: line.length } },
  };
  class Position {
    constructor(line, character) {
      this.line = line;
      this.character = character;
    }
  }
  class Range {
    constructor(startOrLine, startCharacter, endLine, endCharacter) {
      if (typeof startOrLine === "number") {
        this.start = new Position(startOrLine, startCharacter);
        this.end = new Position(endLine, endCharacter);
      } else {
        this.start = startOrLine;
        this.end = startCharacter;
      }
    }
  }
  const vscodeMock = {
    Position,
    Range,
    CodeAction: class {
      constructor(title, kind) {
        this.title = title;
        this.kind = kind;
      }
    },
    CodeActionKind: { QuickFix: "quickfix" },
    ThemeColor: class {},
    Diagnostic: class {
      constructor(range, message, severity) {
        this.range = range;
        this.message = message;
        this.severity = severity;
      }
    },
    DiagnosticSeverity: { Error: 0, Warning: 1, Information: 2, Hint: 3 },
    window: {
      activeTextEditor: editor,
      visibleTextEditors: [editor],
      setStatusBarMessage: () => {},
      createTextEditorDecorationType: () => ({ dispose: () => {} }),
    },
    workspace: {
      getConfiguration: () => ({
        get(key, fallback) {
          const values = {
            repeatedWordHighlightEnabled: false,
            duplicateSpeakerHighlightEnabled: false,
            paragraphPunctuationCheckEnabled: false,
            singleLetterWordCheckEnabled: false,
            speakerNameCheckEnabled: true,
          };
          return Object.prototype.hasOwnProperty.call(values, key) ? values[key] : fallback;
        },
      }),
    },
    TextEditorRevealType: { InCenterIfOutsideViewport: 1 },
    Selection: class {},
    StatusBarAlignment: { Left: 1, Right: 2 },
    DecorationRangeBehavior: { ClosedClosed: 1 },
    OverviewRulerLane: { Center: 2, Full: 7 },
  };
  const modulePaths = [
    "../vscode-extension/typemate-vscode/lib/problem-navigation",
    "../vscode-extension/typemate-vscode/lib/problem-document-problems",
    "../vscode-extension/typemate-vscode/lib/problem-collection",
    "../vscode-extension/typemate-vscode/lib/problem-diagnostics",
    "../vscode-extension/typemate-vscode/lib/problems",
  ].map((modulePath) => require.resolve(modulePath));

  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return vscodeMock;
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    modulePaths.forEach((modulePath) => {
      delete require.cache[modulePath];
    });
    const problems = require("../vscode-extension/typemate-vscode/lib/problems");
    problems.configureProblemCollection({
      readParticipantNames: () => ["Жулдыз"],
      readSpeakerLabelExceptionKeys: () => new Set(),
    });
    const navigation = require("../vscode-extension/typemate-vscode/lib/problem-navigation");
    const actions = navigation.provideProblemCodeActions(
      document,
      new Range(new Position(0, line.length), new Position(0, line.length)),
    );

    assert.deepEqual(
      actions.map((action) => action.title),
      ["Добавить «Жулдыыз» в словарь имён", "Заменить на: Жулдыз", "Пропустить"],
    );
    assert.equal(actions[0].command.command, "typemate.addSpeakerNameToDictionary");
    assert.equal(actions[1].isPreferred, true);
    assert.equal(actions[1].command.command, "typemate.fixProblem");
  } finally {
    Module._load = originalLoad;
    modulePaths.forEach((modulePath) => {
      delete require.cache[modulePath];
    });
  }
});

test("single letter word check waits at line end and requires a typed separator", () => {
  const line = "Нет, не совсем это п правильно, а я к вам с ним.";
  const punctuationLine = "буквы п, п. п? п! п: п; п должны считаться";
  const document = textDocument([
    line,
    "т. д. не считается",
    "сложные 90-е». Это не одиночная буква.",
    punctuationLine,
    "черновик п",
  ]);
  const matches = api.findSingleLetterWordRanges(document);

  assert.equal(matches.length, 7);
  assert.equal(matches[0].word, "п");
  assert.deepEqual(matches[0].start, { line: 0, character: line.indexOf("п правильно") });
  assert.deepEqual(matches[0].end, { line: 0, character: line.indexOf("п правильно") + 1 });
  assert.deepEqual(
    matches.slice(1).map((match) => punctuationLine.slice(match.start.character, match.end.character + 1)),
    ["п,", "п?", "п!", "п:", "п;", "п "],
  );
  assert.equal(matches.some((match) => match.start.line === 4), false);
  assert.equal(
    matches.some((match) => match.start.line === 3 && punctuationLine[match.end.character] === "."),
    false,
  );

  const plan = api.createSingleLetterWordFixPlan(document, matches[0]);
  assert.deepEqual(plan, {
    start: { line: 0, character: line.indexOf(" п правильно") },
    end: { line: 0, character: line.indexOf(" правильно") },
    replacement: "",
  });
  assert.equal(
    line.slice(0, plan.start.character) + plan.replacement + line.slice(plan.end.character),
    "Нет, не совсем это правильно, а я к вам с ним.",
  );
});

test("document problems aggregate repeated words and support checked filtering", () => {
  const document = textDocument(["Не не знаю.", "что что."]);
  const problems = api.collectDocumentProblems(document);

  assert.equal(problems.length, 2);
  assert.deepEqual(
    problems.map((problem) => ({
      kind: problem.kind,
      title: problem.title,
      fragment: problem.fragment,
      start: problem.start,
    })),
    [
      {
        kind: "repeatedWord",
        title: "Возможный повтор слов",
        fragment: "Не не",
        start: { line: 0, character: 3 },
      },
      {
        kind: "repeatedWord",
        title: "Возможный повтор слов",
        fragment: "что что",
        start: { line: 1, character: 4 },
      },
    ],
  );

  assert.equal(api.formatProblemStatusBarText(problems), "2");
  assert.equal(api.formatProblemStatusBarText(problems, 1), "2/2");
  assert.equal(api.formatNoProblemStatusBarText(), "$(check) Замечаний нет");
  assert.match(api.formatNoProblemStatusBarTooltip(), /нет открытых замечаний TypeMate/u);
  assert.match(api.formatProblemStatusBarTooltip(problems, 0), /2 замечания в текущем файле\./u);
  assert.doesNotMatch(api.formatProblemStatusBarTooltip(problems, 0), /Текущее:|Не не|что что/u);
  assert.equal(api.formatProblemStatusTitle(problems[0]), "Возможный повтор слов: Не не");

  assert.deepEqual(
    api.filterDismissedProblems(problems, new Set([problems[0].key])).map((problem) => problem.fragment),
    ["что что"],
  );
});

test("skipped problem keys are cleared when their line is edited", () => {
  const document = textDocument(["Не не знаю.", "что что."]);
  const problems = api.collectDocumentProblems(document);
  const keys = problems.map((problem) => problem.key);

  assert.deepEqual(
    api.pruneDismissedProblemKeysForChanges(keys, [
      {
        range: {
          start: { line: 0, character: 3 },
          end: { line: 0, character: 5 },
        },
      },
    ]),
    [keys[1]],
  );

  assert.deepEqual(
    api.pruneDismissedProblemKeysForChanges(keys, [
      {
        range: {
          start: { line: 5, character: 0 },
          end: { line: 5, character: 0 },
        },
      },
    ]),
    keys,
  );
});

test("the ordered problem search can resume from a resolved location", () => {
  const document = textDocument(["Не не знаю", "что что"]);
  const problems = api.collectDocumentProblems(document);

  assert.equal(api.findNextProblemAfterPosition(problems, problems[0].start).key, problems[1].key);
  assert.equal(api.findNextProblemAfterPosition([problems[1]], problems[1].start).key, problems[1].key);
  assert.equal(api.findNextProblemAfterPosition([], problems[0].start), null);
});

test("resolveDisplayProblem prefers arrow navigation, then cursor, then next problem", () => {
  const document = textDocument(["Не не знаю", "что что"]);
  const problems = api.collectDocumentProblems(document);
  const documentId = api.documentProblemDocumentId(document);
  const editorAtSecond = {
    document,
    selection: {
      active: problems[1].start,
      start: problems[1].start,
      end: problems[1].start,
    },
  };
  const editorAway = {
    document,
    selection: {
      active: { line: 0, character: 0 },
      start: { line: 0, character: 0 },
      end: { line: 0, character: 0 },
    },
  };

  assert.equal(api.resolveDisplayProblem(problems, editorAtSecond).key, problems[1].key);
  assert.equal(
    api.resolveDisplayProblem(problems, editorAway, {
      documentId,
      problemKey: problems[1].key,
      navigationHighlightActive: true,
    }).key,
    problems[1].key,
  );
  assert.equal(
    api.resolveDisplayProblem(problems, editorAtSecond, {
      documentId,
      problemKey: problems[0].key,
      navigationHighlightActive: true,
    }).key,
    problems[0].key,
  );
  assert.equal(
    api.resolveDisplayProblem(problems, editorAtSecond, {
      documentId,
      problemKey: problems[0].key,
      navigationHighlightActive: false,
    }).key,
    problems[1].key,
  );
  assert.equal(api.resolveDisplayProblem(problems, editorAway).key, problems[0].key);
});

test("repeated word fix removes the duplicate word and adjacent separator", () => {
  const oneLine = textDocument(["Не не знаю"]);
  const [oneLineProblem] = api.collectDocumentProblems(oneLine);
  assert.deepEqual(api.createRepeatedWordFixPlan(oneLine, oneLineProblem), {
    start: { line: 0, character: 2 },
    end: { line: 0, character: 5 },
    replacement: "",
  });

  const acrossLines = textDocument(["это", "это дальше"]);
  const [acrossLinesProblem] = api.collectDocumentProblems(acrossLines);
  assert.deepEqual(api.createRepeatedWordFixPlan(acrossLines, acrossLinesProblem), {
    start: { line: 0, character: 3 },
    end: { line: 1, character: 3 },
    replacement: "",
  });
});

test("timecode highlight detects singles, bracketed singles, and intervals", () => {
  const sample =
    "00:11:00 (00:11:00) [00:11:00] (00:11:00 - 00:12:00) [00:11:00-00:12:00] (НРЗБ 00:11:00) [неразборчиво 00:11:00]";
  const ranges = api.findTimecodeHighlightRangesInText(sample);

  assert.equal(ranges.intervals.length, 2);
  assert.equal(ranges.singles.length, 5);
  assert.match(sample.slice(ranges.intervals[0].start, ranges.intervals[0].end), /\(00:11:00 - 00:12:00\)/u);
  assert.match(sample.slice(ranges.intervals[1].start, ranges.intervals[1].end), /\[00:11:00-00:12:00\]/u);
  assert.ok(ranges.singles.some((range) => sample.slice(range.start, range.end) === "[00:11:00]"));
  assert.ok(ranges.singles.some((range) => sample.slice(range.start, range.end) === "(НРЗБ 00:11:00)"));
  assert.ok(ranges.singles.some((range) => sample.slice(range.start, range.end) === "[неразборчиво 00:11:00]"));

  assert.deepEqual(
    ranges.intervals[0].tokens.map((range) => sample.slice(range.start, range.end)),
    ["00:11:00", "00:12:00"],
  );
  const [bracketedSingle] = ranges.singles.filter((range) => sample.slice(range.start, range.end) === "[00:11:00]");
  assert.deepEqual(
    bracketedSingle.tokens.map((range) => sample.slice(range.start, range.end)),
    ["00:11:00"],
  );

  const decorationLine = "SKU (00:07:45), затем [00:08:40].";
  const documentRanges = api.findTimecodeHighlightRanges(textDocument([decorationLine]));
  const decoratedTokens = api
    .createTimecodeDecorationOptions(documentRanges.singles)
    .map((option) => decorationLine.slice(option.range.start.character, option.range.end.character));
  assert.deepEqual(decoratedTokens, ["00:07:45", "00:08:40"]);
});

test("bracketed timecodes with prefix text are valid paragraph endings", () => {
  assert.equal(api.hasValidParagraphEnding("[неразборчиво 00:11:00]"), true);
  assert.equal(api.hasValidParagraphEnding("(НРЗБ 00:11:00)"), true);
  assert.equal(api.hasValidParagraphEnding("Модератор: фраза [неразборчиво 00:11:00]"), true);
  assert.equal(api.hasValidParagraphEnding("Карлыгаш: ответ (НРЗБ 00:11:00)"), true);
});

test("bracketed prefix timecodes are not flagged as paragraph punctuation issues", () => {
  const document = textDocument([
    "Модератор: Екатерина, подскажите, почему вы так считаете",
    "[неразборчиво 00:11:00]",
    "Карлыгаш: Нет,",
    "(НРЗБ 00:12:00)",
    "",
  ]);

  const issues = api.findParagraphPunctuationIssues(document);
  assert.equal(issues.length, 2);
  assert.equal(issues[0].word, "считаете");
  assert.equal(issues[1].word, "Нет");
});

test("timecode-only lines at EOF or before blank line skip punctuation check", () => {
  assert.equal(api.isTimecodeOnlyLine("[неразборчиво 00:11:00]"), true);
  assert.equal(api.isTimecodeOnlyLine("(НРЗБ 00:11:00)"), true);

  const eofDocument = textDocument(["Модератор: без знака", "[неразборчиво 00:11:00]"]);
  const eofIssues = api.findParagraphPunctuationIssues(eofDocument);
  assert.equal(eofIssues.length, 1);
  assert.equal(eofIssues[0].word, "знака");

  const blankDocument = textDocument([
    "Модератор: без знака",
    "(НРЗБ 00:11:00)",
    "",
  ]);
  const blankIssues = api.findParagraphPunctuationIssues(blankDocument);
  assert.equal(blankIssues.length, 1);
  assert.equal(blankIssues[0].word, "знака");
});

test("duplicate speaker lines are detected for consecutive paragraphs", () => {
  const document = textDocument([
    "Модератор: Екатерина, подскажите, почему вы так считаете?",
    "Екатерина: Не знаю, просто мне так кажется.",
    "Екатерина: Да, мне тоже так кажется.",
    "Асем: я думаю, что это действительно так.",
  ]);

  const duplicates = api.findDuplicateSpeakerLineRanges(document);
  assert.equal(duplicates.length, 2);
  assert.equal(duplicates[0].start.line, 1);
  assert.equal(duplicates[1].start.line, 2);
  assert.equal(duplicates[0].speakerName, "Екатерина");
});

test("unlabelled transcript paragraphs are detected but timecodes and plain notes are ignored", () => {
  const document = textDocument([
    "Модератор: Почему вы так считаете?",
    "Я думала, наоборот, в госах запрещают.",
    "(00:11:00-00:11:05)",
    "",
    "Айгуль: Потому что раньше было иначе.",
  ]);

  const missing = api.findMissingSpeakerLabelLineRanges(document);
  assert.equal(missing.length, 1);
  assert.equal(missing[0].start.line, 1);
  assert.equal(missing[0].end.character, document.lineAt(1).text.length);
  assert.equal(missing[0].preview, "Я думала, наоборот, в госах запрещают.");

  const problems = api.collectDocumentProblems(document, {
    repeatedWordHighlightEnabled: false,
    duplicateSpeakerHighlightEnabled: true,
    paragraphPunctuationCheckEnabled: false,
    speakerNameCheckEnabled: false,
    singleLetterWordCheckEnabled: false,
    sageCorrectionEnabled: false,
  });
  assert.equal(problems.length, 1);
  assert.equal(problems[0].kind, "missingSpeakerLabel");
  assert.equal(problems[0].title, "Нет имени в начале абзаца");

  const plainNotes = textDocument(["Первая заметка.", "Вторая заметка."]);
  assert.deepEqual(api.findMissingSpeakerLabelLineRanges(plainNotes), []);

  const wrappedReply = textDocument([
    "Модератор: Реплика продолжается без точки",
    "на следующей физической строке.",
    "Айгуль: Следующая размеченная реплика.",
  ]);
  assert.deepEqual(api.findMissingSpeakerLabelLineRanges(wrappedReply), []);

  const multilineMissing = textDocument([
    "Модератор: Вопрос?",
    "Ответ без метки продолжается",
    "на следующей строке.",
    "Айгуль: Следующая реплика.",
  ]);
  const [missingParagraph] = api.findMissingSpeakerLabelLineRanges(multilineMissing);
  assert.equal(missingParagraph.start.line, 1);
  assert.equal(missingParagraph.end.line, 2);

  const transcriptWithTechnicalNotes = textDocument([
    "Вступление интервьюера.",
    "Модератор: Вопрос?",
    "Пропущенный ответ без имени.",
    "(00:00:02 – 00:00:04) — Технические моменты.",
    "[тишина 00:00:05]",
    "Респондент: Следующая реплика.",
    "Прощание с респондентом.",
  ]);
  const remainingMissing = api.findMissingSpeakerLabelLineRanges(transcriptWithTechnicalNotes);
  assert.equal(remainingMissing.length, 1);
  assert.equal(remainingMissing[0].start.line, 2);
  assert.equal(remainingMissing[0].preview, "Пропущенный ответ без имени.");
});

test("paragraph punctuation issues appear before blank lines, speaker turns, and at file end", () => {
  const document = textDocument([
    "Модератор: А зачем тогда вы так ответили в анкете",
    "",
    "Асем: я думаю, что это действительно так.",
    "Екатерина: Нормальный абзац.",
    "Карлыгаш: То, что",
    "Модератор: вы помните про отдых?",
  ]);

  const issues = api.findParagraphPunctuationIssues(document);
  assert.equal(issues.length, 2);
  assert.equal(issues[0].word, "анкете");
  assert.equal(issues[0].start.line, 0);
  assert.equal(issues[1].word, "что");
  assert.equal(issues[1].start.line, 4);

  assert.equal(api.shouldCheckParagraphEnding(document, 4), true);
  assert.equal(api.shouldCheckParagraphEnding(document, 2), true);
  assert.equal(api.hasValidParagraphEnding("Модератор: Вопрос?"), true);
  assert.equal(api.hasValidParagraphEnding("Речь закончена»"), false);
  assert.equal(api.hasValidParagraphEnding("Речь закончена\""), false);
  assert.equal(api.hasValidParagraphEnding("Нурсулу: Он сказал: «Не знаю»"), false);
  assert.equal(api.hasValidParagraphEnding("Нурсулу: Он сказал: «Не знаю»."), true);
  assert.equal(api.hasValidParagraphEnding("Нурсулу: Он сказал: «Не знаю?»"), true);
  assert.equal(api.hasValidParagraphEnding("Жулдыз: «Ничего страшного. Но это не означает, что ты должна становиться...»"), true);
  assert.equal(api.hasValidParagraphEnding("говорит: «Мама, пап, ты что, (01:36:37)?»"), true);
  assert.equal(api.hasValidParagraphEnding("«Ура!»"), true);
  assert.equal(api.hasValidParagraphEnding("Продолжаем…"), true);
  assert.equal(api.hasValidParagraphEnding("Продолжаем..."), true);
  assert.equal(api.hasValidParagraphEnding("Таймкод (00:11:00)"), true);
  assert.equal(api.hasValidParagraphEnding("Карлыгаш: Нет,"), false);
  assert.equal(api.hasValidParagraphEnding("Карлыгаш: Нет."), true);
  assert.equal(api.hasValidParagraphEnding("Без знака"), false);
  assert.equal(api.lineStartsWithSpeakerLabel("Модератор: текст"), true);
  assert.equal(api.isTimecodeOnlyLine("(00:11:00-00:11:00)"), true);
  assert.equal(api.isTimecodeOnlyLine("00:11:00"), true);
  assert.equal(api.isTimecodeOnlyLine("Модератор: (00:11:00)"), false);
});

test("paragraph punctuation flags comma endings and lines before timecodes", () => {
  const document = textDocument([
    "Модератор: Екатерина, подскажите, почему вы так считаете",
    "(00:11:00-00:11:00)",
    "Карлыгаш: Нет,",
    "",
  ]);

  const issues = api.findParagraphPunctuationIssues(document);
  assert.equal(issues.length, 2);
  assert.equal(issues[0].word, "считаете");
  assert.equal(issues[1].word, "Нет");
});

test("paragraph punctuation highlights trailing junk after valid ending", () => {
  const document = textDocument([
    "Нурсулу: Нет, потому что я не знаю, но да?7",
    "",
  ]);

  const issues = api.findParagraphPunctuationIssues(document);
  assert.equal(issues.length, 1);
  assert.equal(issues[0].word, "7");
  assert.equal(issues[0].start.line, 0);
  assert.equal(
    document.lineAt(0).text.slice(issues[0].start.character, issues[0].end.character),
    "7",
  );
});

test("paragraph punctuation highlights conflicting closing marks while accepting normal endings", () => {
  const lines = [
    "Мария: Да, правильно,.", "",
    "Мария: Ты уверен, ?!", "",
    "Мария: Ты уверен?!", "",
    "Мария: Ну…", "",
    "Мария: Оценка 4,5.", "",
    "Мария: До свидания,", "",
  ];
  const document = textDocument(lines);
  const problems = api.collectDocumentProblems(document, { paragraphPunctuationCheckEnabled: true })
    .filter((problem) => problem.kind === "paragraphPunctuation");
  assert.deepEqual(problems.map((problem) => problem.start.line), [0, 2, 10]);
  assert.deepEqual(problems.slice(0, 2).map((problem) => problem.fragment), [",.", ", ?!"]);
  assert.equal(api.hasValidParagraphEnding(lines[0]), false);
});

test("paragraph punctuation highlights spaces after bare closing quotes", () => {
  const line = "Нурсулу: Он сказал: «Не знаю»";
  const quoteIndex = line.lastIndexOf("»");

  assert.equal(api.hasValidParagraphEnding(line), false);
  assert.equal(api.hasValidParagraphEnding("Нурсулу: Он сказал: «Не знаю»."), true);

  const bareQuoteRange = api.findBareClosingQuoteHighlightRangeInLine(line);
  assert.deepEqual(bareQuoteRange, {
    start: quoteIndex,
    end: quoteIndex + 1,
    word: "»",
  });

  const lineWithSpaces = "Айсулу: Он сказал: «Все правильно»  ";
  const spacesRange = api.findBareClosingQuoteHighlightRangeInLine(lineWithSpaces);
  assert.equal(spacesRange.start, lineWithSpaces.lastIndexOf("»") + 1);
  assert.equal(spacesRange.end - spacesRange.start, 2);
  assert.equal(spacesRange.word, "  ");

  const questionInsideQuotes = "Нурсулу: Он сказал: «Не знаю?»";
  assert.equal(api.findInvalidParagraphEndingRangeInLine(questionInsideQuotes), null);
  assert.equal(api.findParagraphPunctuationIssues(textDocument([questionInsideQuotes, ""])).length, 0);

  const ellipsisInsideQuotes = "Жулдыз: «текст...»";
  assert.equal(api.findParagraphPunctuationIssues(textDocument([ellipsisInsideQuotes, ""])).length, 0);
});

test("paragraph punctuation highlights trailing digits 1 and 7", () => {
  const line7 = "Айша: Вы так думаете7";
  const range7 = api.findTrailingDigitOneOrSevenRangeInLine(line7);
  assert.equal(line7.slice(range7.start, range7.end), "7");

  const line1 = "Айзере: Да, я так думаю1";
  const range1 = api.findTrailingDigitOneOrSevenRangeInLine(line1);
  assert.equal(line1.slice(range1.start, range1.end), "1");
});

test("paragraph punctuation highlights trailing space or last letter without punctuation", () => {
  const lineWithSpace = "Нурсулу: Даже нет предположений ";
  const spaceRange = api.findMissingPunctuationAfterLastWordRangeInLine(lineWithSpace);
  assert.equal(spaceRange.start, lineWithSpace.trimEnd().length);
  assert.equal(spaceRange.end, lineWithSpace.length);
  assert.equal(spaceRange.word, " ");

  const lineWithoutSpace = "Нурсулу: Даже нет предположений";
  const letterRange = api.findMissingPunctuationAfterLastWordRangeInLine(lineWithoutSpace);
  assert.equal(letterRange.word, "предположений");
  assert.equal(letterRange.end, lineWithoutSpace.length);
});

test("paragraph punctuation still highlights the ending when punctuation is missing", () => {
  const document = textDocument([
    "Модератор: нужно это сделать нет",
    "",
  ]);

  const issues = api.findParagraphPunctuationIssues(document);
  assert.equal(issues.length, 1);
  assert.equal(issues[0].word, "нет");
  assert.equal(issues[0].end.character, "Модератор: нужно это сделать нет".length);
});

test("paragraph punctuation accepts valid question mark ending", () => {
  const document = textDocument([
    "Модератор: текст?",
    "",
  ]);

  assert.equal(api.findParagraphPunctuationIssues(document).length, 0);
  assert.equal(api.hasValidParagraphEnding("Модератор: текст?"), true);
});

test("paragraph punctuation accepts bracket timecode endings", () => {
  const document = textDocument([
    "Модератор: речь [неразборчиво 00:11:00]",
    "",
  ]);

  assert.equal(api.findParagraphPunctuationIssues(document).length, 0);
  assert.equal(api.hasValidParagraphEnding("Модератор: речь [неразборчиво 00:11:00]"), true);
});

test("paragraph punctuation highlights extra content after valid period", () => {
  const document = textDocument([
    "Модератор: текст. лишнее",
    "",
  ]);

  const issues = api.findParagraphPunctuationIssues(document);
  assert.equal(issues.length, 1);
  assert.equal(issues[0].word, "лишнее");
});

test("paragraph punctuation highlights only the last word on a merged moderator line", () => {
  const line = "Модератор: Екатерина, подскажите, почему вы так считаете? Модератор: То,";
  const range = api.findInvalidParagraphEndingRangeInLine(line);

  assert.equal(range.word, "То");
  assert.equal(line.slice(range.start, range.end), "То");
  assert.equal(range.end - range.start, 2);
});

test("collectDocumentProblems includes duplicate speaker and punctuation issues", () => {
  const document = textDocument([
    "Екатерина: первая.",
    "Екатерина: вторая.",
    "Модератор: без знака",
    "",
  ]);

  const problems = api.collectDocumentProblems(document);
  const kinds = problems.map((problem) => problem.kind);
  assert.ok(kinds.includes("duplicateSpeaker"));
  assert.ok(kinds.includes("paragraphPunctuation"));
});

test("paragraph punctuation decorations skip the active editor line unless another problem overlaps", () => {
  const paragraphOnActive = {
    kind: "paragraphPunctuation",
    start: { line: 2, character: 10 },
    end: { line: 2, character: 12 },
  };
  const paragraphOnOtherLine = {
    kind: "paragraphPunctuation",
    start: { line: 5, character: 4 },
    end: { line: 5, character: 6 },
  };
  const repeatedOnActive = {
    kind: "repeatedWord",
    start: { line: 2, character: 10 },
    end: { line: 2, character: 12 },
  };
  const paragraphProblems = [paragraphOnActive, paragraphOnOtherLine];
  const editor = {
    document: textDocument(["", "", "active line text", "", "", "other line text"]),
    selection: {
      active: { line: 2, character: 15 },
    },
  };

  const visibleWithoutOverlap = api.filterParagraphPunctuationProblemsForEditor(
    paragraphProblems,
    editor,
    paragraphProblems,
  );
  assert.equal(visibleWithoutOverlap.length, 1);
  assert.equal(visibleWithoutOverlap[0].start.line, 5);

  const visibleWithOverlap = api.filterParagraphPunctuationProblemsForEditor(
    paragraphProblems,
    editor,
    [...paragraphProblems, repeatedOnActive],
  );
  assert.equal(visibleWithOverlap.length, 1);
  assert.equal(visibleWithOverlap[0].start.line, 5);
});

test("paragraph punctuation stays hidden while cursor is anywhere in the active paragraph", () => {
  const document = textDocument(["Модератор: первая строка", "без завершения", ""]);
  const problems = api.collectDocumentProblems(document, { paragraphPunctuationCheckEnabled: true });
  const paragraph = problems.find((problem) => problem.kind === "paragraphPunctuation");
  assert.ok(paragraph);
  assert.equal(paragraph.start.line, 1);

  const editorOnFirstLine = {
    document,
    selection: { active: { line: 0, character: 12 } },
  };
  assert.equal(
    api.filterParagraphPunctuationProblemsForEditor([paragraph], editorOnFirstLine, problems).length,
    0,
  );
  assert.equal(api.filterVisibleDocumentProblems(problems, editorOnFirstLine).length, 0);
  assert.equal(api.filterNavigableDocumentProblems(problems).length, 1);
  assert.equal(api.filterNavigableDocumentProblems(problems, editorOnFirstLine).length, 1);
  assert.equal(api.resolveDisplayProblem([], editorOnFirstLine), null);

  const editorOnEndingLine = {
    document,
    selection: { active: { line: 1, character: 3 } },
  };
  assert.equal(api.filterParagraphPunctuationProblemsForEditor([paragraph], editorOnEndingLine, problems).length, 0);
  assert.equal(api.filterVisibleDocumentProblems(problems, editorOnEndingLine).length, 0);
  assert.equal(api.filterNavigableDocumentProblems(problems).length, 1);
  assert.equal(api.filterNavigableDocumentProblems(problems, editorOnEndingLine).length, 1);
  assert.equal(api.resolveDisplayProblem([], editorOnEndingLine), null);
});

test("quick fix target ignores missing punctuation in the active paragraph", () => {
  const document = textDocument(["Я думаю, что потоум получится"]);
  const typoStart = document.lineAt(0).text.indexOf("потоум");
  const typo = {
    kind: "textCorrection",
    start: { line: 0, character: typoStart },
    end: { line: 0, character: typoStart + "потоум".length },
    rankedFixes: [
      {
        id: "primary",
        label: "потому",
        replacement: "потому",
        start: { line: 0, character: typoStart },
        end: { line: 0, character: typoStart + "потоум".length },
      },
    ],
  };
  const paragraph = api.collectDocumentProblems(document, { paragraphPunctuationCheckEnabled: true })
    .find((problem) => problem.kind === "paragraphPunctuation");
  assert.ok(paragraph);

  const editor = {
    document,
    selection: { active: { line: 0, character: document.lineAt(0).text.length } },
  };
  const visible = api.filterVisibleDocumentProblems([typo, paragraph], editor);
  const { findQuickFixTarget } = require("../vscode-extension/typemate-vscode/lib/problem-fix-utils");
  assert.equal(findQuickFixTarget(document, visible, editor.selection.active), typo);
});

test("quick fix suggestions cover punctuation, delete-word, and avoid sage duplicates", async () => {
  const Module = require("node:module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        Range: function Range(a, b) {
          this.start = a;
          this.end = b;
        },
        Position: function Position(line, character) {
          this.line = line;
          this.character = character;
        },
        CodeAction: class {
          constructor(title, kind) {
            this.title = title;
            this.kind = kind;
          }
        },
        CodeActionKind: { QuickFix: "quickfix" },
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { activeTextEditor: null, visibleTextEditors: [], setStatusBarMessage() {} },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    [
      "../vscode-extension/typemate-vscode/lib/problem-fix-utils",
      "../vscode-extension/typemate-vscode/lib/problem-navigation",
      "../vscode-extension/typemate-vscode/lib/problem-diagnostics",
    ].forEach((modulePath) => {
      delete require.cache[require.resolve(modulePath)];
    });
    const {
      buildProblemSuggestions,
      applyProblemSuggestion,
    } = require("../vscode-extension/typemate-vscode/lib/problem-fix-utils");
    require("../vscode-extension/typemate-vscode/lib/problem-navigation");

    const punctLine = "Модератор: Праведи со мной вечер";
    const punctDocument = {
      uri: { toString: () => "file:///punct.txt" },
      lineCount: 1,
      lineAt: () => ({ text: punctLine }),
    };
    const punctProblem = {
      kind: "paragraphPunctuation",
      key: "punct|1",
      fragment: "вечер",
      start: { line: 0, character: punctLine.length - 5 },
      end: { line: 0, character: punctLine.length },
    };
    const punctSuggestions = buildProblemSuggestions(punctDocument, punctProblem);
    assert.equal(punctSuggestions.length, 1);
    assert.equal(punctSuggestions[0].id, "append-period");
    assert.match(punctSuggestions[0].label, /Поставить точку/u);
    assert.equal(punctSuggestions[0].replacement, ".");
    for (const [line, expected] of [
      ["Да, правильно,.", "Да, правильно."],
      ["Ты уверен, ?!", "Ты уверен?!"],
      ["До свидания,", "До свидания."],
    ]) {
      const document = textDocument([line, ""]);
      const problem = api.collectDocumentProblems(document, { paragraphPunctuationCheckEnabled: true })
        .find((candidate) => candidate.kind === "paragraphPunctuation");
      const [fix] = buildProblemSuggestions(document, problem);
      assert.equal(line.slice(0, fix.range.start.character) + fix.replacement + line.slice(fix.range.end.character), expected);
    }

    let edited = null;
    const punctEditor = {
      document: punctDocument,
      async edit(callback) {
        const builder = {
          replace(range, text) {
            edited = { range, text };
          },
        };
        callback(builder);
        return true;
      },
    };
    assert.equal(await applyProblemSuggestion(punctEditor, punctProblem, "append-period"), true);
    assert.equal(edited.text, ".");
    assert.equal(edited.range.start.character, punctLine.length);
    assert.equal(edited.range.end.character, punctLine.length);
    edited = null;
    assert.equal(await applyProblemSuggestion(punctEditor, punctProblem, "expired-variant"), false);
    assert.equal(edited, null);

    const sageLine = "Праведи пооолный аудит";
    const sageDocument = {
      uri: { toString: () => "file:///sage.txt" },
      lineCount: 1,
      lineAt: () => ({ text: sageLine }),
    };
    const sageProblem = {
      kind: "textCorrection",
      key: "sage|1",
      fragment: "Праведи пооолный",
      replacement: "Проведи подробный",
      correctionCategory: "spelling",
      documentId: "file:///sage.txt",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 16 },
      rankedFixes: [
        {
          id: "primary",
          label: "Проведи подробный",
          replacement: "Проведи подробный",
          start: { line: 0, character: 0 },
          end: { line: 0, character: 16 },
        },
      ],
    };
    const sageSuggestions = buildProblemSuggestions(sageDocument, sageProblem);
    assert.deepEqual(
      sageSuggestions.map((item) => item.label),
      ["Проведи подробный"],
    );

    const navigationSource = require("node:fs").readFileSync(
      require("node:path").resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problem-navigation.js"),
      "utf8",
    );
    assert.match(navigationSource, /"Пропустить"/u);
    assert.doesNotMatch(navigationSource, /function createTextCorrectionActions\(/u);
    assert.doesNotMatch(navigationSource, /fix: заменить на/u);
    assert.doesNotMatch(navigationSource, /title: "skip"/u);
  } finally {
    Module._load = originalLoad;
    [
      "../vscode-extension/typemate-vscode/lib/problem-fix-utils",
      "../vscode-extension/typemate-vscode/lib/problem-navigation",
      "../vscode-extension/typemate-vscode/lib/problem-diagnostics",
    ].forEach((modulePath) => {
      delete require.cache[require.resolve(modulePath)];
    });
  }
});

test("diagnostics hide paragraph punctuation for the active paragraph", () => {
  const document = textDocument(["Модератор: первая строка", "без завершения", ""]);
  const problems = api.collectDocumentProblems(document, { paragraphPunctuationCheckEnabled: true });
  const paragraph = problems.find((problem) => problem.kind === "paragraphPunctuation");
  assert.ok(paragraph);

  const Module = require("node:module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        window: {
          activeTextEditor: {
            document,
            selection: { active: { line: 0, character: 5 } },
          },
        },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/problem-diagnostics")];
    const { visibleDiagnosticProblems } = require("../vscode-extension/typemate-vscode/lib/problem-diagnostics");
    assert.equal(visibleDiagnosticProblems(document, problems).some((problem) => problem === paragraph), false);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/problem-diagnostics")];
  }
});

test("navigable problem navigation keeps a stable count and index", () => {
  const document = textDocument([
    "Карлыгаш: Не стану этого делать.",
    "Нурсулу: Нет, потому что не не",
    "Айзере: Нет",
    "",
  ]);
  const config = { get: () => true };
  const allProblems = api.collectDocumentProblems(document);
  assert.equal(allProblems.length, 3);

  const editor = {
    document,
    selection: { active: { line: 1, character: 20 } },
  };
  const navigableProblems = api.filterNavigableDocumentProblems(allProblems);
  assert.equal(navigableProblems.length, 2);
  assert.equal(navigableProblems[0].kind, "repeatedWord");
  assert.equal(navigableProblems[1].kind, "paragraphPunctuation");
  assert.equal(navigableProblems[1].start.line, 2);

  const displayProblem = api.resolveDisplayProblem(navigableProblems, editor, { documentId: "", problemKey: "" });
  assert.equal(displayProblem.kind, "repeatedWord");
  assert.equal(api.formatProblemStatusBarText(navigableProblems, 0), "1/2");

  const editorInParagraph = {
    document,
    selection: {
      active: { line: 2, character: 12 },
      start: { line: 2, character: 12 },
      end: { line: 2, character: 12 },
    },
  };
  assert.equal(api.filterVisibleDocumentProblems(allProblems, editorInParagraph).length, 1);
  assert.equal(api.filterNavigableDocumentProblems(allProblems).length, 2);
  assert.deepEqual(api.filterNavigableDocumentProblems(allProblems, editorInParagraph), navigableProblems);
  assert.equal(api.formatProblemStatusBarText(navigableProblems, 1), "2/2");

  const afterRepeated = api.findNextProblemAfterPosition(navigableProblems, navigableProblems[0].start);
  assert.equal(afterRepeated.kind, "paragraphPunctuation");
  const wrapped = api.findNextProblemAfterPosition(navigableProblems, navigableProblems[1].start);
  assert.equal(wrapped.kind, "repeatedWord");
});

test("Enter supplies a period at the end of an unfinished plaintext reply", () => {
  const planAtEnd = (line, text = "\r\n", nextLine = "", languageId = "plaintext", start = line.length) =>
    api.createParagraphEndPeriodPlan(
      { ...textDocument([line, nextLine]), languageId },
      { rangeLength: 0, range: { start: { line: 0, character: start } }, text },
    );
  const plan = planAtEnd("Аида: Мы всё обсудили  ");
  assert.deepEqual(plan, {
    start: { line: 0, character: "Аида: Мы всё обсудили".length },
    end: { line: 0, character: "Аида: Мы всё обсудили".length },
    replacement: ".",
  });
  for (const line of ["", "Аида:", "Аида: Да.", "Аида: Почему?", "Аида: Ну…", "Аида: Нет,", "00:10:03", "Аида: Подробнее на https://example.com"]) {
    assert.equal(planAtEnd(line), null, line);
  }
  assert.equal(planAtEnd("Аида: Мы всё", "\n", "обсудили"), null);
  assert.equal(planAtEnd("Аида: Мы всё обсудили", "\nновая реплика"), null);
  assert.equal(planAtEnd("Аида: Мы всё обсудили", "\n", "", "srt"), null);
  for (const line of ['Он сказал «да»', 'Он сказал "да"', 'Он сказал «„да”»']) {
    assert.deepEqual(planAtEnd(line, "\r\n  ", "  "), {
      start: { line: 0, character: line.length },
      end: { line: 0, character: line.length },
      replacement: ".",
    });
  }
  for (const line of ['Он сказал «да.»', 'Он сказал «да!»', 'Он сказал "да?"', 'Он сказал «да…»', 'Он сказал «да,»', 'Он сказал «да:»', 'Он сказал «„да?”»']) {
    assert.equal(planAtEnd(line), null, line);
  }
});

test("repeated word squiggle and paragraph fill can appear on the same line", () => {
  const line = "Айымгуль: я воспитаю сама со своим мужем мужем";
  const document = textDocument([line, ""]);
  const problems = api.collectDocumentProblems(document, {
    repeatedWordHighlightEnabled: true,
    paragraphPunctuationCheckEnabled: true,
    duplicateSpeakerHighlightEnabled: false,
  });

  const repeated = problems.filter((problem) => problem.kind === "repeatedWord");
  const paragraph = problems.filter((problem) => problem.kind === "paragraphPunctuation");
  assert.equal(repeated.length, 1);
  assert.equal(repeated[0].word, "мужем");
  assert.equal(paragraph.length, 1);
  assert.equal(paragraph[0].end.character, line.length);
});

test("transcript highlight colors use dashboard defaults and normalize hex input", () => {
  assert.equal(api.normalizeHighlightColor("9c7cf5", api.DEFAULT_STAFF_SPEAKER_LABEL_COLOR), "#9C7CF5");
  assert.equal(api.normalizeHighlightColor("oops", api.DEFAULT_TIMECODE_HIGHLIGHT_COLOR), api.DEFAULT_TIMECODE_HIGHLIGHT_COLOR);

  const colors = api.getTranscriptHighlightColors(
    config({
      staffSpeakerLabelColor: "#b8a4ee",
      respondentSpeakerLabelColor: "#9c7cf5",
      timecodeHighlightColor: "#f8cf6d",
    }),
  );
  assert.equal(colors.staffSpeakerLabel, "#B8A4EE");
  assert.equal(colors.respondentSpeakerLabel, "#9C7CF5");
  assert.equal(colors.timecode, "#F8CF6D");
});

test("duplicate speaker paragraph fill color converts hex to rgba background", () => {
  const style = api.getDuplicateSpeakerHighlightStyle(
    config({ duplicateSpeakerParagraphFillColor: "#9c7cf5" }),
  );
  assert.equal(style.fillColor, "#9C7CF5");
  assert.equal(style.backgroundColor, "rgba(156, 124, 245, 0.16)");
  assert.equal(style.overviewRulerColor, "rgba(156, 124, 245, 0.95)");
});

test("createProblemDecorationOptions builds vscode ranges from problem matches", () => {
  const options = api.createProblemDecorationOptions([
    {
      start: { line: 2, character: 4 },
      end: { line: 2, character: 9 },
    },
  ]);
  assert.equal(options.length, 1);
  assert.equal(options[0].range.start.line, 2);
  assert.equal(options[0].range.start.character, 4);
  assert.equal(options[0].range.end.line, 2);
  assert.equal(options[0].range.end.character, 9);
});
