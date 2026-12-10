const { test } = require("node:test");
const { runInNewContext } = require("node:vm");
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
const { readAppControllerSource } = require("./lib/app-controller-source");
const { withMockVscode } = require("./mock-vscode");

const participantNamesActionsPath = path.resolve(
  __dirname,
  "../vscode-extension/typemate-vscode/lib/participant-names-actions.js",
);

function loadParticipantNamesActions(namesPath) {
  const actions = withMockVscode(() => {
    delete require.cache[require.resolve(participantNamesActionsPath)];
    return require(participantNamesActionsPath);
  });
  actions.configureParticipantNamesActions({
    getDefaultNamesPath: () => namesPath,
    expandPath: (value) => value,
    pathExists: fs.existsSync,
  });
  return actions;
}

function writeNamesFixture(namesPath, names) {
  fs.mkdirSync(path.dirname(namesPath), { recursive: true });
  fs.writeFileSync(namesPath, names.join(os.EOL), "utf8");
}

function withNamesFixture(run) {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-participant-names-"));
  const namesPath = path.join(directory, "TypeMate", "names.txt");
  try {
    return run({ directory, namesPath, actions: loadParticipantNamesActions(namesPath) });
  } finally {
    fs.rmSync(directory, { recursive: true, force: true });
  }
}

test("the assigned names export keeps shortcut positions and excludes the dictionary", () => {
  withNamesFixture(({ namesPath, actions }) => {
    const { DEFAULT_NAMES, normalizeParticipantNamesText } =
      require("../vscode-extension/typemate-vscode/lib/participant-names");
    const names = DEFAULT_NAMES.slice();
    names[0] = "Алина";
    names[3] = "Денис";
    names.push("Имя из прежней сессии");
    writeNamesFixture(namesPath, names);
    const exported = actions.formatAssignedParticipantNames(actions.readParticipantNames());
    assert.deepEqual(exported.split(os.EOL), ["Алина", "", "", "Денис"]);
    assert.deepEqual(normalizeParticipantNamesText(exported).split(os.EOL), names.slice(0, DEFAULT_NAMES.length));
    assert.equal(actions.formatAssignedParticipantNames(DEFAULT_NAMES), "");
  });
});

test("participant name completion uses only one uppercase letter", () => {
  const completion = api.createParticipantNameCompletion(
    "А",
    ["Алексей", "Респондент 2"],
    config({ minAutocompletePrefixLength: 2 }),
  );

  assert.equal(completion.insertText, "лексей ");
  assert.equal(completion.completionText, "Алексей ");
  assert.equal(
    api.createParticipantNameCompletion("Ал", ["Алексей"], config({ minAutocompletePrefixLength: 1 })).insertText,
    "",
  );
  assert.equal(api.createParticipantNameCompletion("Р", ["Респондент 1"], config()).insertText, "");
});

test("participant name completion rejects lowercase and multi-letter known-name prefixes", () => {
  assert.equal(api.createParticipantNameCompletion("мал", ["Малика"], config()).insertText, "");
  assert.equal(api.createParticipantNameCompletion("М", ["Малика"], config()).insertText, "алика ");
  assert.equal(api.createParticipantNameCompletion("Ма", ["Малика"], config()).insertText, "");
  assert.equal(api.createParticipantNameCompletion("Мал", ["Малика"], config()).insertText, "");
});

test("participant name completion rejects lowercase prefixes after speaker labels", () => {
  assert.equal(api.createParticipantNameCompletion("Модератор: ж", ["Жулдыз"], config()).insertText, "");
});

test("participant name completion works after speaker labels", () => {
  const completion = api.createParticipantNameCompletion("Модератор: Ж", ["Жулдыз", "Айсулу"], config());

  assert.equal(completion.insertText, "улдыз ");
  assert.equal(completion.completionText, "Жулдыз ");
  assert.equal(api.createParticipantNameCompletion("Модератор: Жу", ["Жулдыз", "Айсулу"], config()).insertText, "");
});

test("participant name completion prefers active participants over dictionary names", () => {
  const names = api.normalizeParticipantNames([
    "Карлыгаш",
    "Нурсулу",
    "Айзере",
    "Жанара",
    "Айсулу",
    "Айша",
    "Респондент 7",
    "Респондент 8",
    "Респондент 9",
    "Респондент 10",
    "Респондент 11",
    "Респондент 12",
    "Капитолина",
  ]);

  const completion = api.createParticipantNameCompletion("К", names, config({ participantDictionaryAutocompleteEnabled: true }));

  assert.equal(completion.insertText, "арлыгаш ");
  assert.equal(completion.completionText, "Карлыгаш ");
});

test("typing suggests historical names only when dictionary autocomplete is enabled", () => {
  const { DEFAULT_NAMES } = require("../vscode-extension/typemate-vscode/lib/participant-names");
  const names = ["Нурсултан", ...DEFAULT_NAMES.slice(1), "Александра"];

  assert.equal(api.createParticipantNameCompletion("А", names, config()).insertText, "");
  assert.equal(api.createParticipantNameCompletion("Н", names, config()).insertText, "урсултан ");
  assert.equal(api.createParticipantNameCompletion("А", names, config({
    participantDictionaryAutocompleteEnabled: true,
  })).insertText, "лександра ");
});

test("participant name completion chooses the longest active participant match", () => {
  const names = api.normalizeParticipantNames([
    "Кар",
    "Карлыгаш",
    "Респондент 3",
    "Респондент 4",
    "Респондент 5",
    "Респондент 6",
    "Респондент 7",
    "Респондент 8",
    "Респондент 9",
    "Респондент 10",
    "Респондент 11",
    "Респондент 12",
    "Карина",
  ]);

  const completion = api.createParticipantNameCompletion("К", names, config());

  assert.equal(completion.insertText, "арлыгаш ");
  assert.equal(completion.completionText, "Карлыгаш ");
});

test("preferred blank line completion suggests question addressee without vlc context", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument([
    "Модератор: Надеюсь, у вас получится ответить доступным языком.",
    "Карлыгаш, вы как считаете?",
    "",
  ]);
  const result = api.createPreferredTypeMateCompletionSync(document, { line: 2, character: 0 }, config(), names);

  assert.equal(result.triggerKind, "blank");
  assert.equal(result.completion.insertText, "Карлыгаш: ");
  assert.deepEqual(result.completion.ghost, { primaryText: "Карлыгаш: ", secondaryText: "" });
});

test("preferred participant completion returns ghost text for uppercase name prefixes", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const line = "Айзере: К";
  const result = api.createPreferredTypeMateCompletionSync(
    textDocument([line]),
    { line: 0, character: line.length },
    config(),
    names,
  );

  assert.equal(result.triggerKind, "text");
  assert.equal(result.completion.insertText, "арлыгаш ");
  assert.equal(result.completion.prefix, "К");
  assert.deepEqual(result.completion.ghost, { primaryText: "арлыгаш ", secondaryText: "" });

  const twoLetterLine = "Айзере: Ка";
  const blocked = api.createPreferredTypeMateCompletionSync(
    textDocument([twoLetterLine]),
    { line: 0, character: twoLetterLine.length },
    config(),
    names,
  );

  assert.equal(blocked.triggerKind, "text");
  assert.equal(blocked.completion.insertText, "");
});

test("speaker role keybindings only expand at line start", () => {
  const bindings = packageJson.contributes.keybindings;
  const lineStartRoleWhen =
    "editorTextFocus && !editorReadonly && typemate.activeLineStart && typemate.expandSpeakerRolesEnabled";

  assert.equal(
    bindings.find((binding) => binding.command === "typemate.insertModeratorRole" && binding.key === "shift+v"),
    undefined,
  );
  assert.equal(
    bindings.find((binding) => binding.command === "typemate.insertRespondentRole" && binding.key === "shift+h"),
    undefined,
  );

  for (const [key, command] of [
    ["м", "typemate.insertModeratorRole"],
    ["р", "typemate.insertRespondentRole"],
    ["и", "typemate.insertInterviewerRole"],
  ]) {
    const binding = bindings.find((entry) => entry.command === command && entry.key === key);
    assert.ok(binding, `missing ${key} binding for ${command}`);
    assert.equal(binding.when, lineStartRoleWhen);
  }
});

test("line-start speaker role expansion replaces a single role letter on a blank line", () => {
  assert.deepEqual(api.createLineStartSpeakerRoleExpansionPlan(textDocument(["И"]), insertionChange(0, 0, "И")), {
    start: { line: 0, character: 0 },
    end: { line: 0, character: 1 },
    replacement: "Интервьюер: ",
    cursor: { line: 0, character: "Интервьюер: ".length },
  });
  assert.deepEqual(api.createLineStartSpeakerRoleExpansionPlan(textDocument(["   М"]), insertionChange(0, 3, "М")), {
    start: { line: 0, character: 0 },
    end: { line: 0, character: 4 },
    replacement: "Модератор: ",
    cursor: { line: 0, character: "Модератор: ".length },
  });
  assert.equal(
    api.createLineStartSpeakerRoleExpansionPlan(textDocument(["уже М"]), insertionChange(0, 4, "М")),
    null,
  );
});

test("line-start speaker role expansion preserves text after the caret", () => {
  assert.deepEqual(
    api.createLineStartSpeakerRoleExpansionPlan(textDocument(["Рглиниды"]), insertionChange(0, 0, "Р")),
    {
      start: { line: 0, character: 0 },
      end: { line: 0, character: 1 },
      replacement: "Респондент: ",
      cursor: { line: 0, character: "Респондент: ".length },
    },
  );
  assert.deepEqual(
    api.createLineStartSpeakerRoleExpansionPlan(textDocument(["Муже есть текст"]), insertionChange(0, 0, "М")),
    {
      start: { line: 0, character: 0 },
      end: { line: 0, character: 1 },
      replacement: "Модератор: ",
      cursor: { line: 0, character: "Модератор: ".length },
    },
  );
  assert.deepEqual(
    api.createLineStartSpeakerRoleExpansionPlan(textDocument(["   Руже есть текст"]), insertionChange(0, 3, "Р")),
    {
      start: { line: 0, character: 0 },
      end: { line: 0, character: 4 },
      replacement: "Респондент: ",
      cursor: { line: 0, character: "Респондент: ".length },
    },
  );
});

test("participant keybindings reach the live caret after a text edit in a transcript", () => {
  const bindings = packageJson.contributes.keybindings;

  for (let index = 1; index <= api.PARTICIPANT_KEYS.length; index += 1) {
    const binding = bindings.find((entry) => entry.command === `typemate.insertParticipant${index}`);
    assert.ok(binding);
    assert.match(binding.when, /editorTextFocus && !editorReadonly && !editorHasSelection && !editorHasMultipleSelections/u);
    assert.match(binding.when, /config\.typemate\.expandParticipantDigitsOnBlankLine/u);
    assert.match(binding.when, /typemate\.activeLineStart \|\| editorLangId == plaintext \|\| editorLangId == markdown/u);
  }
});

test("participant status bar text is one uniform centered block", () => {
  assert.equal(
    api.formatParticipantNamesStatusText([
      { key: "1", name: "Карлыгаш" },
      { key: "2", name: "Нурсулу" },
    ]),
    "1: Карлыгаш\u2009·\u20092: Нурсулу",
  );
  assert.equal(api.PARTICIPANT_STATUS_BAR_PRIORITY, 99);
  assert.equal(api.TYPEMATE_STATUS_BAR_PRIORITY, 99999);
});

test("participant name dialog shows a muted Tab inline suggestion badge", () => {
  const uiWebViewSource = fs.readFileSync(path.resolve(__dirname, "../includes/ui_webview.ahk"), "utf8");
  const dialogSource = fs.readFileSync(path.resolve(__dirname, "../includes/name_input_dialog.ahk"), "utf8");
  const namesSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_manager.ahk"), "utf8");

  assert.match(uiWebViewSource, /--inline-suggest-color: var\(--hint\)/u);
  assert.match(uiWebViewSource, /\.inline-hint \.tab-badge[\s\S]*?color: var\(--inline-suggest-color\)/u);
  assert.match(dialogSource, /\+AlwaysOnTop/u);
  assert.match(dialogSource, /static ActivateAndFocus\(dialog, \*\)[\s\S]*?WinSetAlwaysOnTop\(1,/u);
  assert.match(dialogSource, /attachInlineInputCompletion\(input, findInlineSuggestion, \{ hint: inlineHint/u);
  assert.match(uiWebViewSource, /badge\.textContent = 'Tab'/u);
  assert.match(uiWebViewSource, /line\.append\(prefix, tail, badge\)/u);
  assert.match(dialogSource, /static Resolve\(state, result, \*\)/u);
  assert.match(namesSource, /NotificationCenter\.Show\("Добавление имени отменено"/u);
  assert.match(namesSource, /NotificationCenter\.Show\("Участник сохранен"/u);
});

test("names save confirm uses the webview participant dialog shell", () => {
  const confirmSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_confirm_dialog.ahk"), "utf8");
  const nameInputSource = fs.readFileSync(path.resolve(__dirname, "../includes/name_input_dialog.ahk"), "utf8");
  const dashboardSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_bridge.ahk"), "utf8");
  const namesScriptSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_names.ahk"), "utf8");

  assert.match(confirmSource, /ThemedDialog\.WebViewDesignTokensCss\(\)/u);
  assert.match(confirmSource, /\+AlwaysOnTop/u);
  assert.match(confirmSource, /Имена участников/u);
  assert.match(confirmSource, /Сохранить изменения\?/u);
  assert.match(confirmSource, /ContentHeight/u);
  assert.match(confirmSource, /ApplyMeasuredWebViewLayout/u);
  assert.match(nameInputSource, /static ApplyMeasuredWebViewLayout\(/u);
  assert.match(nameInputSource, /static ResizeClientAtomic\(/u);
  assert.match(confirmSource, /layoutBottom/u);
  assert.match(confirmSource, /layoutInner/u);
  assert.match(confirmSource, /layoutSeq/u);
  assert.match(confirmSource, /addEventListener\('resize'/u);
  assert.doesNotMatch(confirmSource, /FitClientToContent/u);
  assert.doesNotMatch(confirmSource, /dialog\.ExecuteScript/u);
  assert.match(confirmSource, /HostCss/u);
  assert.match(confirmSource, /id='namesChangesData'/u);
  assert.match(confirmSource, /function renderChanges\(/u);
  assert.match(confirmSource, /name-change-arrow/u);
  assert.match(dashboardSource, /NamesConfirmDialog\.Prompt\(changesJson\)/u);
  assert.match(dashboardSource, /NormalizeExecuteScriptJson/u);
  assert.match(dashboardSource, /ResolvePendingNamesChangesGuarded/u);
  assert.doesNotMatch(dashboardSource, /MonitorNamesFocusLoss/u);
  assert.match(namesScriptSource, /window\.TypeMateNamesChangesSummary = namesChangesSummary/u);
  assert.match(namesScriptSource, /names\|confirm\|' \+ encodeURIComponent\(JSON\.stringify\(namesChangesSummary\(\)\)\)/u);
  assert.match(namesScriptSource, /index: row \? String\(row\.dataset\.index/u);
  assert.match(confirmSource, /name-changes-list/u);
  assert.match(confirmSource, /name-change-index/u);
  assert.match(bridgeSource, /pendingNamesConfirmJson/u);
});

test("names payload from webview decodes escaped newlines before save", () => {
  const dashboardSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard.ahk"), "utf8");
  const namesSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_manager.ahk"), "utf8");
  assert.match(dashboardSource, /NormalizeExecuteScriptString/u);
  assert.match(dashboardSource, /GetNamesPayloadFromWebView\(\)[\s\S]*NormalizeExecuteScriptString\(payload\)/u);
  assert.match(namesSource, /RepairLiteralNewlines/u);
});

test("dashboard names confirm defers modal work outside the webview message handler", () => {
  const bridgeSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_bridge.ahk"), "utf8");
  assert.match(bridgeSource, /QueueNamesConfirmRequest\(\)/u);
  assert.match(bridgeSource, /ProcessQueuedNamesConfirmRequest/u);
  assert.match(bridgeSource, /SetTimer\(ObjBindMethod\(DashboardBridge, "ProcessQueuedNamesConfirmRequest"\), -1\)/u);
});

test("dashboard names save shows notification toast", () => {
  const bridgeSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_bridge.ahk"), "utf8");
  assert.match(bridgeSource, /static NotifyNamesResult\(result, action := ""\)/u);
  assert.match(bridgeSource, /DashboardBridge\.NotifyNamesResult\(result, action\)/u);
  assert.match(bridgeSource, /NotificationCenter\.Show\(title, message, "success"\)/u);
});

test("cancelled names confirm shows a revert notification toast", () => {
  const dashboardSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard.ahk"), "utf8");
  assert.match(
    dashboardSource,
    /RevertNamesInWebView\(\)\s*\r?\n\s*try NotificationCenter\.Show\("Изменения не сохранены"/u
  );
});

test("names confirm does not restore a minimized dashboard", () => {
  const dashboardSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard.ahk"), "utf8");
  assert.match(dashboardSource, /static IsWindowMinimized\(/u);
  const activations = dashboardSource.match(/IsWindowActuallyVisible\(hwnd\) && !this\.IsWindowMinimized\(hwnd\)/gu) || [];
  assert.ok(activations.length >= 2, "BeginNativeDialog and EndNativeDialog must skip WinActivate when minimized");
});

test("names confirm opens on the dashboard monitor", () => {
  const confirmSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_confirm_dialog.ahk"), "utf8");
  const boundsSource = fs.readFileSync(path.resolve(__dirname, "../includes/window_bounds.ahk"), "utf8");
  assert.match(confirmSource, /try referenceHwnd := Dashboard\.WindowHwnd\(\)/u);
  assert.match(boundsSource, /GetWindowPlacement/u);
});

test("names confirm sizes its content before the prepared window is revealed", () => {
  const confirmSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_confirm_dialog.ahk"), "utf8");
  const ownerSource = fs.readFileSync(path.resolve(__dirname, "../includes/name_input_dialog.ahk"), "utf8");
  assert.match(confirmSource, /NameInputDialog\.ShowPrepared\([\s\S]*?ApplyLayoutFromState\(dialog, state, referenceHwnd\)/u);
  assert.match(
    ownerSource,
    /SetCloaked\(hwnd, true\)[\s\S]*?WaitForInitialLayout\(state, applyLayout\)[\s\S]*?SetCloaked\(hwnd, false\)[\s\S]*?ActivateAndFocus\(dialog\)/u
  );
});

test("TypeMate dialogs and notifications stay always-on-top", () => {
  const includesDir = path.resolve(__dirname, "../includes");
    const expectedTopmost = new Set([
    "name_input_dialog.ahk",
    "names_confirm_dialog.ahk",
    "notification_center.ahk",
    "themed_dialog.ahk",
    "transcription_setup_dialog.ahk",
  ]);
  const offenders = [];

  for (const filePath of fs.readdirSync(includesDir)) {
    if (!filePath.endsWith(".ahk") || !expectedTopmost.has(filePath)) continue;

    const source = fs.readFileSync(path.join(includesDir, filePath), "utf8");
    if (!/AlwaysOnTop|WinSetAlwaysOnTop|HWND_TOPMOST|AlwaysOnTopTracker|active_window_topmost/u.test(source))
      offenders.push(filePath);
  }

  assert.deepEqual(offenders, []);
});

test("notification toast stays non-modal and uses the active monitor", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/notification_center.ahk"), "utf8");
  assert.match(source, /-Caption \+AlwaysOnTop \+ToolWindow/u);
  assert.match(source, /static TargetMonitor\(/u);
  assert.match(source, /Show\("NoActivate/u);
  assert.match(source, /WindowBounds\.MonitorForWindow\(WinExist\("A"\)\)/u);
});

test(
  "notification cards stack without overlaps, keep distinct messages, and promote the queue",
  {
    skip: process.platform !== "win32" || !fs.existsSync(
      path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe"),
    ),
  },
  () => {
    const ahkExe = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-notification-layout-"));
    const harnessPath = path.join(directory, "notification-layout.ahk");
    const includes = path.resolve(__dirname, "../includes");
    const source = String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${includes}\ui_native.ahk
#Include ${includes}\notification_center.ahk

class TestNotification extends NotificationCenter {
    static clock := 10000
    static dpi := 96
    static Now() => this.clock
    static TargetMonitor() => 1
    static ClientAnimationEnabled() => false
    static MonitorDpi(monitor) => this.dpi
    static SafeArea(monitor) => { left: -900, top: 25, right: 0, bottom: 720 }
}

class AppPaths {
    static TranscriptRewardEmojiPath() => "${path.resolve(__dirname, "../resources/transcript-reward-emoji.png")}"
}

Check(condition, message) {
    if condition
        return
    FileAppend(message, "*")
    ExitApp(1)
}

NotificationSettings.initialized := true
sampleTitle := "Имя сохранено"
sampleBody := "Участник 1 без изменений."
for dpi in [96, 144, 192] {
    card := NotificationToast({ title: sampleTitle, message: sampleBody, kind: "info" })
    scale := dpi / 96
    card.Layout(Round(354 * scale), Round(200 * scale), scale)
    Check(card.titleControl.Value = sampleTitle, "Title text missing")
    Check(card.messageControl.Value = sampleBody, "Message text missing")
    Check(card.SendControlMessage(card.titleControl.Hwnd, 0xBA) = 1, "Short title wraps")
    card.closeControl.GetPos(&closeX, &closeY, &closeW, &closeH)
    card.iconControl.GetPos(&iconX, &iconY, &iconW, &iconH)
    Check(closeY = iconY && closeW = iconW && closeH = iconH, "Close button and icon are misaligned")
    card.Destroy()
}

for scale in [1, 1.5, 2] {
    anchor := { x: -1600, y: 710, width: 1923, height: Round(22 * scale), scale: scale }
    card := NotificationToast({ title: "+300 ₸", message: "7 658,7 ₸", kind: "reward", editorAnchor: anchor })
    TestNotification.LayoutEditorCard(card)
    bounds := TestNotification.EditorCardBounds(card, anchor)
    Check(Abs(2 * bounds.x + bounds.w - (2 * anchor.x + anchor.width)) <= 1, "Reward is not centered horizontally")
    Check(Abs(2 * bounds.y + bounds.h - (2 * anchor.y + anchor.height)) <= 1, "Reward is not centered vertically")
    Check(bounds.h <= anchor.height && !card.closeControl.Visible, "Reward does not fit the status bar")
    card.messageControl.GetPos(, , &totalWidth)
    card.titleControl.GetPos(, , &increaseWidth)
    Check(totalWidth >= UiNative.SingleLineWidth(card.messageControl) && increaseWidth >= UiNative.SingleLineWidth(card.titleControl),
        "The centered reward clipped the amount")
    for kind in ["hotstring", "correction"] {
        original := kind = "hotstring" ? "фф →" : "пирвет →"
        replacement := kind = "hotstring" ? "фастфуд" : "привет"
        feedback := NotificationToast({ title: original, message: replacement, kind: kind, editorAnchor: anchor })
        TestNotification.LayoutEditorCard(feedback)
        feedbackBounds := TestNotification.EditorCardBounds(feedback, anchor)
        Check(feedbackBounds.y = bounds.y && feedbackBounds.h = bounds.h, "Feedback and reward use different vertical anchors")
        Check(Abs(2 * feedbackBounds.x + feedbackBounds.w - (2 * anchor.x + anchor.width)) <= 1, "Feedback is not centered")
        Check(feedback.titleControl.Text = original && feedback.messageControl.Text = replacement
            && feedback.surface != card.surface && !feedback.closeControl.Visible, "Feedback does not distinguish the replacement")
        feedback.titleControl.GetPos(&beforeX, , &beforeWidth)
        feedback.messageControl.GetPos(&afterX, , &afterWidth)
        Check(beforeWidth >= UiNative.SingleLineWidth(feedback.titleControl)
            && afterWidth >= UiNative.SingleLineWidth(feedback.messageControl), "Short feedback was clipped")
        Check(beforeX > 0 && beforeX <= feedbackBounds.h / 2 && beforeX = feedbackBounds.w - afterX - afterWidth,
            "Short feedback has excessive or unbalanced side padding")
        feedback.Destroy()
    }
    card.Destroy()
}

anchor := { x: -900, y: 710, width: 839, height: 31, scale: 1.2 }
feedback := NotificationToast({ title: "фф →", message: "фастфуд", kind: "hotstring", editorAnchor: anchor })
TestNotification.LayoutEditorCard(feedback)
shortWidth := feedback.width
feedback.messageControl.Text := "Широкий текст новой замены ШШШШШШ"
TestNotification.LayoutEditorCard(feedback)
bounds := TestNotification.EditorCardBounds(feedback, anchor)
feedback.titleControl.GetPos(&beforeX, , &beforeWidth)
feedback.messageControl.GetPos(&afterX, , &afterWidth)
Check(bounds.w > shortWidth && bounds.w <= Round(anchor.width * .45)
    && Abs(2 * bounds.x + bounds.w - (2 * anchor.x + anchor.width)) <= 1, "Long feedback did not fit the available bar width")
Check(beforeWidth >= UiNative.SingleLineWidth(feedback.titleControl) && afterWidth > 0
    && afterWidth < UiNative.SingleLineWidth(feedback.messageControl)
    && beforeX = bounds.w - afterX - afterWidth, "Clamped feedback did not preserve the short label and side padding")
feedback.messageControl.Text := "фастфуд"
TestNotification.LayoutEditorCard(feedback)
Check(feedback.width = shortWidth, "Updating the feedback did not shrink its card")
feedback.Destroy()

longText := "Проверьте папку «Материалы & записи»."
Loop 24
    longText .= " C:\Работа\Интервью_длинное_имя_файла_без_пробелов_20261130.wav"
card := NotificationToast({ title: "Не удалось импортировать запись", message: longText, kind: "error" })
card.Layout(390, 225, 1.5)
Check(card.messageControl.Value = longText, "Long message was truncated")
Check(card.height <= 225, "Long message exceeded the space budget")
Check(card.SendControlMessage(card.messageControl.Hwnd, 0xBA) > 5, "Long text did not wrap")
style := DllCall(A_PtrSize = 8 ? "GetWindowLongPtr" : "GetWindowLong", "Ptr", card.messageControl.Hwnd, "Int", -16, "Ptr")
Check((style & 0x00200000) != 0, "Overflow has no vertical scroll bar")
card.Destroy()

TrackActivation(wParam, lParam, message, hwnd) {
    global notificationActivated
    if (wParam & 0xffff)
        notificationActivated := true
}

notificationActivated := false
OnMessage(0x0006, TrackActivation) ; WM_ACTIVATE, delivered only to this test's windows
foreground := DllCall("GetActiveWindow", "Ptr")
Check(TestNotification.Show("Одна", "Текст 1", "info", 750), "Could not show first notification")
TestNotification.Show("Две", "Текст 2", "success", 5000)
TestNotification.Show("Три", "Текст 3", "warning", 5000)
TestNotification.Show("Четыре", "", "info", 5000)
TestNotification.Show("Ошибка", "Текст ошибки", "error", 5000)
TestNotification.Show("Одна", "Текст 1", "info", 750)
TestNotification.Show("Одна", "Другой текст", "info", 5000)
Check(TestNotification.visible.Length = 3 && TestNotification.queue.Length = 3, "Burst is not bounded")
Check(TestNotification.visible[1].item.count = 2, "Identical message did not coalesce")
Check(TestNotification.queue[1].kind = "error", "Error did not get priority")
Check(TestNotification.queue[3].message = "Другой текст", "Distinct messages were lost")
Check(!notificationActivated && DllCall("GetActiveWindow", "Ptr") = foreground, "Notification took keyboard focus")
for card in TestNotification.visible {
    exStyle := DllCall(A_PtrSize = 8 ? "GetWindowLongPtr" : "GetWindowLong", "Ptr", card.window.Hwnd, "Int", -20, "Ptr")
    Check((exStyle & 0x08000000) != 0, "Notification permits activation")
}
for corner in ["bottomRight", "topRight", "bottomLeft", "topLeft"] {
    NotificationSettings.cornerValue := corner
    TestNotification.LayoutStack()
    previous := ""
    for current in TestNotification.visible {
        bounds := current.bounds
        Check(bounds.x >= -900 && bounds.x + bounds.w <= 0, "Card outside monitor horizontally")
        Check(bounds.y >= 25 && bounds.y + bounds.h <= 720, "Card outside work area vertically")
        if IsObject(previous) {
            gap := InStr(corner, "bottom") ? previous.y - bounds.y - bounds.h : bounds.y - previous.y - previous.h
            Check(gap = 9, "Gap is not uniform or cards overlap")
        }
        previous := bounds
    }
}
first := TestNotification.visible[1]
Check(!first.Tick(10200, first.window.Hwnd, first.closeControl.Hwnd), "Hover did not pause the card")
Check(!first.Tick(12000, first.window.Hwnd, first.closeControl.Hwnd), "Hovered card expired")
Check(!first.Tick(12000, 0, 0), "Hover lost the remaining display time")
TestNotification.clock := 13100
TestNotification.CloseCard(first)
TestNotification.Tick()
Check(TestNotification.visible.Length = 3 && TestNotification.queue.Length = 2, "Closing a card did not advance the queue")
Check(TestNotification.visible[3].item.kind = "error", "Wrong notification was promoted")
TestNotification.Shutdown()
Check(!TestNotification.visible.Length && !TestNotification.queue.Length && !IsObject(TestNotification.tickTimer),
    "Shut down left active notifications or a timer")
ExitApp(0)
`;
    try {
      fs.writeFileSync(harnessPath, source, "utf8");
      const result = childProcess.spawnSync(ahkExe, ["/ErrorStdOut", harnessPath], {
        cwd: directory, encoding: "utf8", timeout: 30_000,
      });
      assert.equal(result.status, 0, result.stderr || result.stdout || "AutoHotkey notification layout harness failed");
    } finally {
      fs.rmSync(directory, { recursive: true, force: true });
    }
  },
);

test("notification sounds are removed from runtime assets and build", () => {
  const assetsSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_assets.ahk"), "utf8");
  const buildSource = fs.readFileSync(path.resolve(__dirname, "../scripts/build.ps1"), "utf8");
  const appPathsSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_paths.ahk"), "utf8");

  assert.match(assetsSource, /static EnsureAssetRevision\(source, destination, revision\)/u);
  assert.match(assetsSource, /static RemoveLegacySoundAssets\(\)/u);
  assert.match(assetsSource, /DirDelete\(legacyDir, true\)/u);
  assert.doesNotMatch(assetsSource, /InstallNotificationSounds/u);
  assert.doesNotMatch(assetsSource, /resources\\sounds/u);
  assert.match(buildSource, /function Remove-LegacyRuntimeSounds/u);
  assert.doesNotMatch(buildSource, /generate-notification-sounds/u);
  assert.doesNotMatch(buildSource, /notification-sounds/u);
  assert.doesNotMatch(appPathsSource, /NotificationSoundPath/u);
});

test("notification sound files are not present in the project", () => {
  const soundsDir = path.resolve(__dirname, "../resources/sounds");
  const generator = path.resolve(__dirname, "../scripts/generate-notification-sounds.ps1");

  assert.equal(fs.existsSync(soundsDir), false);
  assert.equal(fs.existsSync(generator), false);
});

test("compiled hyphen assets refresh stale runtime files", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/app_assets.ahk"), "utf8");
  assert.match(source, /InstallLiteralAsset\("resources\\hyphen_words\.tsv", AppPaths\.HyphenWordsPath\(\), true\)/u);
  assert.match(
    source,
    /InstallLiteralAsset\("resources\\hyphen_instant_words\.tsv", AppPaths\.HyphenInstantWordsPath\(\), true\)/u,
  );
  assert.match(
    source,
    /InstallLiteralAsset\("resources\\hyphen_suffix_rules\.json", AppPaths\.HyphenSuffixRulesPath\(\), true\)/u,
  );
  assert.match(source, /InstallLiteralAsset\("resources\\hyphen_engine\.json", AppPaths\.HyphenEnginePath\(\), true\)/u);
  assert.match(source, /static InstallLiteralAsset\(source, destination, replaceExisting := false\)/u);
  assert.match(source, /static PromotePendingAsset\(source, destination, replaceExisting := false\)/u);
});

test("VLC linked sync no longer repositions the window repeatedly", () => {
  const source = readAppControllerSource();
  assert.doesNotMatch(source, /ScheduleLinkedVlcSync|SyncLinkedVlcWindow|CancelLinkedVlcSync|vlcLinkSyncToken/u);
  assert.doesNotMatch(source, /for delay in \[80, 220, 520, 1000\]/u);
  assert.doesNotMatch(source, /for delay in \[80, 180, 350, 700, 1200, 2000, 3200\]/u);
});

test("VLC double Esc focus defaults to enabled on the primary monitor", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_behavior_settings.ahk"), "utf8");
  assert.match(source, /static layoutWithVscode := true/u);
  assert.match(source, /ReadBool\("layoutWithVscode", true\)/u);
  assert.match(source, /static IsDoubleEscFocusEnabled\(\)/u);
  assert.match(source, /static layoutTopOffset := 15/u);
  assert.match(source, /static layoutWidthPercent := 99\.9/u);
  assert.match(source, /static layoutHeightPercent := 77\.7/u);
});

test("VS Code activation restores VLC without reapplying the focus layout", () => {
  const source = readAppControllerSource();
  assert.match(source, /static ToggleVlcFocusLayout\(hwnd := 0\)/u);
  assert.match(source, /VlcBehaviorSettings\.IsDoubleEscFocusEnabled\(\)/u);
  assert.doesNotMatch(source, /ShouldArrangeVlcForVscodeLayout|ScheduleVlcArrange|ArrangeVisibleVlcWindow|vlcArrangeToken/u);
  assert.match(source, /static MinimizeVlcForEditorFocusLoss\(\)/u);
  assert.match(source, /static RestoreVlcParkedForEditorFocus\(/u);
  assert.match(
    source,
    /static SyncWorkspaceState\(\) \{[\s\S]*?MinimizeVlcForEditorFocusLoss\(\)/u,
  );
  const hideStart = source.indexOf("static MinimizeVlcForEditorFocusLoss()");
  const hideEnd = source.indexOf("static MinimizeVlcWithEditor(", hideStart);
  assert.ok(hideStart >= 0 && hideEnd > hideStart);
  const hideBody = source.slice(hideStart, hideEnd);
  assert.doesNotMatch(hideBody, /IsVlcUserFocusProtected/u);
  assert.match(hideBody, /ShouldKeepCompanionVlcForForeground\(\)/u);
  assert.match(source, /static IsTypeMateOwnedWindow\(/u);
  assert.match(source, /static IsTransientSystemWindow\(/u);
  assert.match(source, /typemate\.exe/u);
  assert.match(source, /shell_traywnd/u);
  assert.match(
    source,
    /static MinimizeVlcCompanionWindow\(\)[\s\S]*?vlcParkedForEditorFocus := true[\s\S]*?VlcController\.MinimizeFocusLayout\(vlcHwnd\)/u,
  );
  assert.match(
    source,
    /static _OnVscodeActive\([\s\S]*?RestoreVlcParkedForEditorFocus\(\)/u,
  );
});

test("VLC focus layout uses primary monitor bounds from dashboard settings", () => {
  const vlcSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  assert.match(vlcSource, /static PrimaryWorkArea\(\)/u);
  assert.match(vlcSource, /VlcBehaviorSettings\.LayoutWidthFraction\(\)/u);
  assert.match(vlcSource, /VlcBehaviorSettings\.LayoutHeightFraction\(\)/u);
  assert.match(vlcSource, /VlcBehaviorSettings\.LayoutTopOffsetValue\(\)/u);
});

test("VLC uses the focus layout to raise the window while passive moves preserve z-order", () => {
  const vlcSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const moveStart = vlcSource.indexOf("    static MoveAndResizeForReference");
  const moveEnd = vlcSource.indexOf("    static FocusLayout", moveStart);
  const manualFocus = vlcSource.slice(moveEnd);

  assert.ok(moveStart >= 0 && moveEnd > moveStart);
  assert.match(vlcSource.slice(moveStart, moveEnd), /flags := 0x4 \| 0x10 \| 0x40 ; NOZORDER \| NOACTIVATE \| SHOWWINDOW/u);
  assert.doesNotMatch(vlcSource.slice(moveStart, moveEnd), /WinSetAlwaysOnTop|HWND_TOPMOST|-1 ; HWND_TOPMOST/u);
  assert.match(manualFocus, /static FocusLayout\(hwnd\)[\s\S]*WinSetAlwaysOnTop\(1/u);
  assert.match(manualFocus, /HWND_TOPMOST/u);
  assert.match(manualFocus, /static MinimizeFocusLayout\(hwnd\)[\s\S]*ClearAlwaysOnTop/u);
});

test("VLC double Esc layout preserves the exact VS Code foreground window", () => {
  const appSource = readAppControllerSource();
  const vlcSource = fs.readFileSync(path.resolve(__dirname, "../includes/vlc_controller.ahk"), "utf8");
  const toggleStart = appSource.indexOf("    static ToggleVlcFocusLayout");
  const toggleEnd = appSource.indexOf("    static Shutdown", toggleStart);
  const focusStart = vlcSource.indexOf("    static FocusLayout");
  const focusEnd = vlcSource.indexOf("    static MinimizeFocusLayout", focusStart);

  assert.ok(toggleStart >= 0 && toggleEnd > toggleStart);
  assert.ok(focusStart >= 0 && focusEnd > focusStart);

  const toggleBody = appSource.slice(toggleStart, toggleEnd);
  const focusBody = vlcSource.slice(focusStart, focusEnd);
  assert.match(
    toggleBody,
    /editorHwnd := VlcController\.RootWindow\(WinExist\("A"\)\)[\s\S]*?IsUsableVscodeWindow\(editorHwnd\)/u,
  );
  assert.match(
    toggleBody,
    /arranged := VlcController\.FocusLayout\(hwnd\)[\s\S]*?NameInputDialog\.RestoreEditorFocus\(editorHwnd\)/u,
  );
  assert.match(focusBody, /RestoreNoActivate\(hwnd\)/u);
  assert.match(focusBody, /ShowWindow[\s\S]*?SW_SHOWNOACTIVATE/u);
  assert.match(focusBody, /0x10 \| 0x40\) ; NOACTIVATE \| SHOWWINDOW/u);
  assert.doesNotMatch(focusBody, /WinActivate|SetForegroundWindow/u);
  const minimizeEnd = vlcSource.indexOf("    static OverlapsEditor", focusEnd);
  const minimizeBody = vlcSource.slice(focusEnd, minimizeEnd);
  assert.match(minimizeBody, /ClearAlwaysOnTop\(hwnd\)[\s\S]*?SW_SHOWMINNOACTIVE/u);
  assert.doesNotMatch(minimizeBody, /WinMinimize|WinActivate|SetForegroundWindow/u);
});

test("participant name dictionary refreshes external names file changes", () => {
  const namesSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_manager.ahk"), "utf8");
  const pathsSource = fs.readFileSync(path.resolve(__dirname, "../includes/app_paths.ahk"), "utf8");
  const appControllerSource = readAppControllerSource();

  assert.match(pathsSource, /static NamesFile\(\)[\s\S]*PersistentUserDataDir\(\) "\\names\.txt"/u);
  assert.match(pathsSource, /static NamesLegacyFile\(\)/u);
  assert.match(pathsSource, /static NamesLegacyMigrationMarkerFile\(\)/u);
  assert.match(namesSource, /this\.namesPath := AppPaths\.NamesFile\(\)/u);
  assert.match(namesSource, /static MergeLegacyNames\(\)/u);
  assert.match(namesSource, /static MarkLegacyMigrationComplete\(\)/u);
  assert.match(namesSource, /static namesFileSnapshot := ""/u);
  assert.match(namesSource, /static RefreshExternalChanges\(postDashboard := false\)/u);
  assert.match(namesSource, /static ContentSnapshot\(content\)/u);
  assert.match(namesSource, /NamesFileStamp\(\)[\s\S]*ContentSnapshot\(this\.ReadStableNamesText\(this\.namesPath\)\)/u);
  assert.match(namesSource, /preservedDictionary := this\.PersistentDictionaryNames\(this\.names\)/u);
  assert.match(
    namesSource,
    /if postDashboard && Dashboard\.HasWindow\(\)[\s\S]*result\.syncOnly := true[\s\S]*result\.preserveDrafts := true[\s\S]*PostNamesResult\(result\)/u,
  );
  assert.match(
    namesSource,
    /static ChangeName\(i\)[\s\S]*result\.syncOnly := true[\s\S]*result\.preserveDrafts := true[\s\S]*Dashboard\.PostNamesResult\(result\)/u,
  );
  assert.doesNotMatch(namesSource, /RefreshExternalChanges\(postDashboard := false\)[\s\S]*Dashboard\.HasUnsavedNames\(\)/u);
  assert.doesNotMatch(
    namesSource.slice(
      namesSource.indexOf("    static RefreshExternalChanges("),
      namesSource.indexOf("    static GetName(", namesSource.indexOf("    static RefreshExternalChanges(")),
    ),
    /HasUnsavedNames|Dashboard\.IsOpen/u,
  );
  assert.match(namesSource, /static PurgeLegacyDictionary\(\)[\s\S]*this\.names\.Length - defaultNames\.Length[\s\S]*participantNames\.Push\(name\)/u);
  assert.match(appControllerSource, /NamesManager\.RefreshExternalChanges\(true\)/u);
});

test("participant dictionary writes are grow-only except explicit dashboard mutations", () => {
  const namesSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_manager.ahk"), "utf8");

  assert.match(namesSource, /static PersistentDictionaryNames\(names\)/u);
  assert.match(namesSource, /static AppendDictionaryNames\(target, dictionaryNames, excludedKeys := ""\)/u);
  assert.match(
    namesSource,
    /static SetNamesFromText\(text, assignmentFile := unset\)[\s\S]*preservedDictionary := this\.PersistentDictionaryNames\(this\.names\)[\s\S]*this\.AppendDictionaryNames\(this\.names, preservedDictionary\)/u,
  );
  assert.match(
    namesSource,
    /static SaveNames\(preserveDiskDictionary := true, excludedKeys := "", assignmentFile := unset\)[\s\S]*this\.PersistentDictionaryNames\(diskNames\)/u,
  );
  assert.match(namesSource, /static RemoveCollectionName\(name\)[\s\S]*this\.SaveNames\(true, excludedKeys\)/u);
  assert.match(namesSource, /static RenameCollectionName\(oldName, newName\)[\s\S]*this\.SaveNames\(true, excludedKeys\)/u);
});

test("participant dictionary uses an interprocess lock, atomic backup, and canonical sibling files", () => {
  const namesSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_manager.ahk"), "utf8");

  assert.match(namesSource, /static NamesBackupPath\(\)[\s\S]*this\.namesPath "\.bak"/u);
  assert.match(namesSource, /static NamesLockPath\(\)[\s\S]*this\.namesPath "\.lock"/u);
  assert.match(namesSource, /static AcquireNamesLock\(timeoutMs := 0\)/u);
  assert.match(namesSource, /"CreateFileW"[\s\S]*"UInt", 1/u);
  assert.match(namesSource, /static DeleteStaleNamesLock\(lockPath\)/u);
  assert.match(namesSource, /AppUtil\.WriteTextAtomic\(this\.NamesBackupPath\(\), existingContent\)/u);
  assert.match(namesSource, /AppUtil\.WriteTextAtomic\(this\.namesPath, content\)/u);
  assert.match(
    namesSource,
    /recoveredFromBackup := false[\s\S]*content := backupContent[\s\S]*recoveredFromBackup := true[\s\S]*if expanded \|\| recoveredFromBackup[\s\S]*this\.SaveNames\(false\)/u,
  );
  assert.match(
    namesSource,
    /static IsUsableNamesContent\(content\)[\s\S]*lines\.Length >= this\.DefaultNames\(\)\.Length/u,
  );
});

test("participant names keep the first twelve slots and preserve collection names", () => {
  const names = api.normalizeParticipantNames([
    "Дана",
    "",
    "Дина",
    "",
    "",
    "",
    "",
    "",
    "",
    "",
    "",
    "",
    "Малика",
    "малика",
    "Екатерина",
  ]);

  assert.equal(names[0], "Дана");
  assert.equal(names[1], api.DEFAULT_NAMES[1]);
  assert.equal(names[12], "Малика");
  assert.equal(names[13], "Екатерина");
  assert.equal(names.length, 14);
});

test("line-start speaker replacement preserves existing text after the caret", () => {
  assert.deepEqual(api.createLineStartReplacementPlan("", 0, "Алексей: ", 2), {
    start: { line: 2, character: 0 },
    end: { line: 2, character: 0 },
    replacement: "Алексей: ",
    cursor: { line: 2, character: "Алексей: ".length },
  });
  assert.deepEqual(api.createLineStartReplacementPlan("   ", 2, "Алексей: ", 2), {
    start: { line: 2, character: 0 },
    end: { line: 2, character: 3 },
    replacement: "Алексей: ",
    cursor: { line: 2, character: "Алексей: ".length },
  });
  assert.deepEqual(api.createLineStartReplacementPlan("   уже есть текст", 3, "Алексей: ", 2), {
    start: { line: 2, character: 0 },
    end: { line: 2, character: 3 },
    replacement: "Алексей: ",
    cursor: { line: 2, character: "Алексей: ".length },
  });
  assert.equal(api.createLineStartReplacementPlan("слово", 2, "Алексей: ", 2), null);
  assert.equal(api.createLineStartReplacementPlan("не давай. привет", "не давай. привет".length, "Алексей: ", 2), null);
});

test("line-start insert bridge accepts only fresh single-line requests", () => {
  const request = api.normalizeLineStartInsertRequest({
    id: "rename-1",
    text: "Алексей: ",
    requestedAt: 1000,
  });

  assert.deepEqual(request, {
    id: "rename-1",
    text: "Алексей: ",
    requestedAt: 1000,
  });
  assert.equal(api.isFreshLineStartInsertRequest(request, 1500, 2000), true);
  assert.equal(api.isFreshLineStartInsertRequest(request, 3501, 2000), false);
  assert.equal(
    api.normalizeLineStartInsertRequest({
      id: "rename-2",
      text: "Алексей:\n",
      requestedAt: 1000,
    }),
    null,
  );
});

test("clear speaker paragraph plan deletes only text after the speaker label", () => {
  const document = textDocument(["Модератор: вопрос", "", "Алексей: привет", "текст", "Респондент: следующий"]);

  assert.deepEqual(api.createClearSpeakerParagraphPlan(document, 2, ["Алексей"]), {
    start: { line: 2, character: "Алексей: ".length },
    end: { line: 3, character: "текст".length },
    cursor: { line: 2, character: "Алексей: ".length },
  });
  assert.deepEqual(api.createClearSpeakerParagraphPlan(document, 3, ["Алексей"]), {
    start: { line: 3, character: 0 },
    end: { line: 3, character: "текст".length },
    cursor: { line: 3, character: 0 },
  });
  assert.equal(api.createClearSpeakerParagraphPlan(document, 1, ["Алексей"]), null);
});

test("delete speaker paragraph plan removes the whole paragraph including the label", () => {
  const document = textDocument(["Модератор: вопрос", "", "Алексей: привет", "текст", "Респондент: следующий"]);

  assert.deepEqual(api.createDeleteSpeakerParagraphPlan(document, 2, ["Алексей"]), {
    start: { line: 2, character: 0 },
    end: { line: 4, character: 0 },
    cursor: { line: 2, character: 0 },
  });
  assert.deepEqual(api.createDeleteSpeakerParagraphPlan(document, 3, ["Алексей"]), {
    start: { line: 3, character: 0 },
    end: { line: 3, character: "текст".length },
    cursor: { line: 3, character: 0 },
  });
  assert.deepEqual(api.createDeleteSpeakerParagraphPlan(document, 0, ["Модератор"]), {
    start: { line: 0, character: 0 },
    end: { line: 0, character: "Модератор: вопрос".length },
    cursor: { line: 0, character: 0 },
  });
});

test("delete speaker paragraph does not remove previous labeled paragraph for standalone name line", () => {
  const document = textDocument(["Карлыгаш: Привет, потому что.", "Карлыгаш"]);

  assert.deepEqual(api.createDeleteSpeakerParagraphPlan(document, 1, ["Карлыгаш"]), {
    start: { line: 1, character: 0 },
    end: { line: 1, character: "Карлыгаш".length },
    cursor: { line: 1, character: 0 },
  });
});

test("delete speaker paragraph removes only the current line when cursor is not on speaker label", () => {
  const document = textDocument(["Модератор: Нет. «Мне.", "Тест"]);

  assert.deepEqual(api.createDeleteSpeakerParagraphPlan(document, 1, ["Модератор"]), {
    start: { line: 1, character: 0 },
    end: { line: 1, character: "Тест".length },
    cursor: { line: 1, character: 0 },
  });
  assert.deepEqual(api.createClearSpeakerParagraphPlan(document, 1, ["Модератор"]), {
    start: { line: 1, character: 0 },
    end: { line: 1, character: "Тест".length },
    cursor: { line: 1, character: 0 },
  });
});

test("delete speaker paragraph removes only blank-separated orphan block", () => {
  const document = textDocument(["Модератор: Нет. «Мне.", "", "Тест"]);

  assert.deepEqual(api.createDeleteSpeakerParagraphPlan(document, 2, ["Модератор"]), {
    start: { line: 2, character: 0 },
    end: { line: 2, character: "Тест".length },
    cursor: { line: 2, character: 0 },
  });
  assert.deepEqual(api.createClearSpeakerParagraphPlan(document, 2, ["Модератор"]), {
    start: { line: 2, character: 0 },
    end: { line: 2, character: "Тест".length },
    cursor: { line: 2, character: 0 },
  });
});

test("speaker paragraph keybindings distinguish clear text and delete paragraph", () => {
  const bindings = packageJson.contributes.keybindings;
  const clearText = bindings.find((entry) => entry.command === "typemate.clearSpeakerParagraph");
  const deleteParagraph = bindings.find((entry) => entry.command === "typemate.deleteSpeakerParagraph");
  const clearDraft = bindings.find((entry) => entry.command === "typemate.speakerDraftBackspace");

  assert.equal(clearText.key, "ctrl+shift+backspace");
  assert.equal(deleteParagraph.key, "ctrl+shift+alt+backspace");
  assert.equal(clearDraft.key, "ctrl+backspace");
  assert.match(clearDraft.when, /typemate\.speakerDraftBackspace/u);
  assert.match(String(clearText.when || ""), /editorTextFocus/u);
  assert.doesNotMatch(String(clearText.when || ""), /!altKey/u);
});

test("draft Backspace removes an empty label in place and returns from a repeated speaker", () => {
  const { createSpeakerDraftBackspacePlan } = require("../vscode-extension/typemate-vscode/lib/speaker-paragraph");
  const empty = textDocument(["Модератор: Вопрос.", "Алимбек: "]);
  assert.deepEqual(createSpeakerDraftBackspacePlan(empty, { line: 1, character: 9 }, ["Алимбек"]), {
    start: { line: 1, character: 0 }, end: { line: 1, character: 9 }, cursor: { line: 1, character: 0 },
  });
  const repeated = textDocument(["Модератор: Вопрос.", "Продолжение.", "Модератор: Черновик", "Алимбек: Следующий."]);
  const caret = { line: 2, character: repeated.lineAt(2).text.length };
  assert.deepEqual(createSpeakerDraftBackspacePlan(repeated, caret, ["Алимбек"]), {
    start: { line: 1, character: 12 }, end: caret, cursor: { line: 1, character: 12 },
  });
  assert.equal(createSpeakerDraftBackspacePlan(repeated, { line: 2, character: 12 }, ["Алимбек"]), null);
  for (const previous of ["Алимбек: Вопрос.", "", "Без метки.", "Модератор: "]) {
    assert.equal(createSpeakerDraftBackspacePlan(textDocument([previous, "Модератор: Черновик"]), {
      line: 1, character: "Модератор: Черновик".length,
    }, ["Алимбек"]), null);
  }
});

test("speaker paragraph commands use separate clear and delete handlers", () => {
  const handlersSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/speaker-paragraph-handlers.js"),
    "utf8",
  );
  const extensionSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/extension.js"),
    "utf8",
  );
  const activateSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"),
    "utf8",
  );
  assert.match(handlersSource, /async function handleClearSpeakerParagraph\(\)/u);
  assert.match(handlersSource, /async function handleDeleteSpeakerParagraph\(\)/u);
  assert.match(handlersSource, /createClearSpeakerParagraphPlan/u);
  assert.match(handlersSource, /createDeleteSpeakerParagraphPlan/u);
  assert.match(activateSource, /d\.configureSpeakerParagraphHandlers\(/u);
  assert.doesNotMatch(extensionSource, /win-modifiers/u);
  assert.doesNotMatch(extensionSource, /TypeMateAltCheck/u);
});

test("speaker labels are classified into staff and respondent groups", () => {
  assert.equal(api.isStaffSpeakerLabel("Модератор"), true);
  assert.equal(api.isStaffSpeakerLabel("Интервьюер"), true);
  assert.equal(api.isStaffSpeakerLabel("Карлыгаш"), false);
  assert.equal(api.isStaffSpeakerLabel("R1"), false);
  assert.equal(api.isStaffSpeakerLabel("Респондент 1"), false);

  const parsedStaff = api.parseSpeakerLabelPrefixInLine("  Модератор: текст");
  assert.deepEqual(parsedStaff, {
    labelName: "Модератор",
    start: 2,
    end: 12,
    isStaff: true,
  });

  const parsedRespondent = api.parseSpeakerLabelPrefixInLine("Карлыгаш: Нет,");
  assert.deepEqual(parsedRespondent, {
    labelName: "Карлыгаш",
    start: 0,
    end: 9,
    isStaff: false,
  });

  const document = textDocument(["Модератор: вопрос?", "Интервьюер: уточнение.", "R1: ответ.", "Айсулу: ещё ответ."]);
  const labels = api.findSpeakerLabelHighlightRanges(document);
  assert.equal(labels.staff.length, 2);
  assert.equal(labels.respondents.length, 2);
  assert.equal(labels.staff[0].labelName, "Модератор");
  assert.equal(labels.respondents[0].labelName, "R1");
});

test("the dashboard communicates that resetting assignments keeps a version", () => {
  const namesScriptSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_names.ahk"), "utf8");
  const shellSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_shell.ahk"), "utf8");

  assert.match(namesScriptSource, /if \(action === 'resetAll'\)[\s\S]*назначения сохранятся в истории[\s\S]*danger: true/u);
  assert.match(shellSource, /id='namesHistory'/u);
  assert.doesNotMatch(shellSource, /очистить словарь/u);
});

test("dashboard resends the authoritative name dictionary after load and every show", () => {
  const dashboardSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_bridge.ahk"), "utf8");
  const namesScriptSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_names.ahk"), "utf8");

  const showStart = dashboardSource.indexOf("    static Show(");
  const showEnd = dashboardSource.indexOf("    static SuspendVlcAfterShow", showStart);
  const readyStart = dashboardSource.indexOf("    static EnsureDocumentReady(");
  const readyEnd = dashboardSource.indexOf("    static DefaultBounds", readyStart);

  assert.ok(showStart >= 0 && showEnd > showStart);
  assert.ok(readyStart >= 0 && readyEnd > readyStart);
  assert.match(dashboardSource.slice(showStart, showEnd), /this\.QueueNamesSnapshotRefresh\(\)/u);
  assert.match(dashboardSource.slice(readyStart, readyEnd), /static CompleteDocumentBoot\(token\)[\s\S]*?this\.documentReady := true[\s\S]*?this\.FlushPendingOpen\(\)/u);
  assert.match(
    dashboardSource,
    /static QueueNamesSnapshotRefresh\(\)[\s\S]*ObjBindMethod\(DashboardBridge, "PostNamesSnapshot"\)/u,
  );
  assert.match(
    bridgeSource,
    /static PostNamesSnapshot\(\*\)[\s\S]*NamesManager\.RefreshExternalChanges\(false\)[\s\S]*result\.syncOnly := true[\s\S]*result\.preserveDrafts := true/u,
  );
  assert.match(
    namesScriptSource,
    /setTimeout\(function \(\) \{\s*chrome\.webview\.postMessage\('names\|sync'\);\s*\}, 0\)/u,
  );
});

test("the dashboard dictionary searches personal and bundled names without duplicate rows", () => {
  const source = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_names.ahk"), "utf8");
  const start = source.indexOf("                function nameDictionary()");
  const end = source.indexOf("                function nameResultsHeaderHtml()", start);
  assert.ok(end > start);
  let personal = ["Алёна", "Аружана"];
  const referenceNameIndex = new Map([
    ["а", [{ name: "Алена", key: "алена" }, { name: "Аружан", key: "аружан" }]],
    ["н", [{ name: "Нилуфар", key: "нилуфар" }]],
  ]);
  const view = runInNewContext("let nameDictionaryCache;\n" + source.slice(start, end) + "\n({ nameDictionary, findDictionaryNames })", {
    referenceNameIndex,
    nameKey: (name) => name.normalize("NFC").trim().toLowerCase().replace(/ё/gu, "е"),
    allDictionarySearchNames: () => personal,
  });
  const initial = view.nameDictionary();
  assert.equal(initial.referenceCount, 3);
  assert.equal(initial.names.length, 4);
  assert.deepEqual(Array.from(view.findDictionaryNames(initial.names, "алена"), (entry) => entry.name), ["Алёна"]);
  const suggestions = view.findDictionaryNames(initial.names, " АРУЖАН ");
  assert.deepEqual(Array.from(suggestions, (entry) => entry.name), ["Аружан", "Аружана"]);
  assert.equal(suggestions[0].personal, undefined);
  assert.equal(view.findDictionaryNames(initial.personal, "нилуфар").length, 0);
  personal = [...personal, "Нилуфар"];
  const updated = view.nameDictionary();
  assert.equal(updated.names.length, initial.names.length);
  assert.equal(view.findDictionaryNames(updated.names, "Нилуфар")[0].personal, true);
});

test("passive name sync preserves participant drafts while refreshing the dictionary", () => {
  const namesScriptSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_names.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_bridge.ahk"), "utf8");

  assert.match(namesScriptSource, /function applyNames\(entries, collection, preserveDirtyDrafts\)/u);
  assert.match(namesScriptSource, /var keepDraft = !!preserveDirtyDrafts && isRespondentDirty\(input\)/u);
  assert.match(namesScriptSource, /input\.value = keepDraft \? draftValue : savedValue/u);
  assert.match(namesScriptSource, /input\.dataset\.saved = savedValue\.trim\(\)/u);
  assert.match(namesScriptSource, /var syncOnly = !!data\.syncOnly/u);
  assert.match(namesScriptSource, /data\.preserveDrafts !== false/u);
  assert.match(namesScriptSource, /if \(syncOnly\) \{\s*return;\s*\}/u);
  assert.match(bridgeSource, /syncOnly := result\.HasOwnProp\("syncOnly"\) \? !!result\.syncOnly : false/u);
  assert.match(bridgeSource, /preserveDrafts := result\.HasOwnProp\("preserveDrafts"\)/u);
});

test("participant confirmation payload cannot replace a newer name dictionary", () => {
  const dashboardSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_bridge.ahk"), "utf8");
  const namesScriptSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_names.ahk"), "utf8");

  const payloadStart = namesScriptSource.indexOf("                function namesPayload()");
  const payloadEnd = namesScriptSource.indexOf("                function namesChangesSummary()", payloadStart);
  const payloadBody = namesScriptSource.slice(payloadStart, payloadEnd);

  assert.ok(payloadStart >= 0 && payloadEnd > payloadStart);
  assert.match(payloadBody, /respondentInputs\.map/u);
  assert.doesNotMatch(payloadBody, /nameCollectionNames|concat/u);
  assert.match(
    dashboardSource,
    /static MergeNamesPayloadWithCurrentCollection\(participantPayload\)[\s\S]*NamesManager\.RefreshExternalChanges\(false\)[\s\S]*NamesManager\.CollectionEntries\(\)/u,
  );
  assert.match(
    dashboardSource,
    /payload := this\.MergeNamesPayloadWithCurrentCollection\(payload\)[\s\S]*NamesManager\.SetNamesFromText\(payload\)/u,
  );
  assert.match(
    bridgeSource,
    /case "save":[\s\S]*Dashboard\.MergeNamesPayloadWithCurrentCollection\([\s\S]*Dashboard\.UrlDecode\(parts\[3\]\)/u,
  );
  assert.match(
    namesScriptSource,
    /function openNameCollectionModal\(\)[\s\S]*nameCollectionModalSearch\.value = ''[\s\S]*renderNameCollectionModal\(\)/u,
  );
});

test("dashboard modals close on Escape through a single handler", () => {
  const shellSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_shell.ahk"), "utf8");
  const runtimeSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_runtime.ahk"), "utf8");
  const searchSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_search_inputs.ahk"), "utf8");

  assert.match(shellSource, /function closeActiveDashboardModal\(\)/u);
  assert.match(shellSource, /case 'nameCollectionAddModal':[\s\S]*closeNameCollectionAddModal\(\)/u);
  assert.match(shellSource, /case 'nameCollectionModal':[\s\S]*closeNameCollectionModal\(\)/u);
  assert.match(runtimeSource, /event\.key === 'Escape' && closeActiveDashboardModal\(\)/u);
  assert.match(searchSource, /closeActiveDashboardModal\(\)/u);
  const shellHtml = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_shell.ahk"), "utf8");
  assert.match(shellHtml, /id='nameCollectionAddToggle'[\s\S]*data-quick-action-key='e'/u);
  assert.match(shellHtml, /id='nameCollectionOpenButton'[\s\S]*data-quick-action-key='r'/u);
});

test("name search edit uses inline row editing on the participants panel", () => {
  const namesScriptSource = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_script_names.ahk"), "utf8");
  const namesSource = fs.readFileSync(path.resolve(__dirname, "../includes/names_manager.ahk"), "utf8");
  const shellHtml = fs.readFileSync(path.resolve(__dirname, "../includes/dashboard_shell.ahk"), "utf8");

  assert.doesNotMatch(shellHtml, /id='nameGlobalEditForm'/u);
  assert.match(namesScriptSource, /function startNameResultRowEdit\(/u);
  assert.match(namesScriptSource, /name-result-edit-input/u);
  assert.match(namesScriptSource, /name-result-save/u);
  assert.match(namesScriptSource, /hotstring-action primary-button name-result-save/u);
  assert.match(namesScriptSource, /hotstring-action danger-button name-result-cancel/u);
  assert.match(namesSource, /static RenameCollectionName\(oldName, newName\)[\s\S]*Loop this\.names\.Length[\s\S]*this\.names\[A_Index\] := newName/u);
  assert.match(shellHtml, /class='secondary-button danger-button names-action names-reset-all'[\s\S]*data-action='resetAll'/u);
});

test("VS Code participant names default to the canonical roaming TypeMate file", () => {
  const { getDefaultNamesPath } = require("../vscode-extension/typemate-vscode/lib/typemate-paths");
  const appData = path.join("C:", "Users", "tester", "AppData", "Roaming");

  assert.equal(
    getDefaultNamesPath({ APPDATA: appData }, path.join("C:", "Users", "tester")),
    path.join(appData, "TypeMate", "names.txt"),
  );
});

test("VS Code name add rereads disk under lock and unions with an external update", () => {
  withNamesFixture(({ directory, namesPath, actions }) => {
    const initial = [...api.DEFAULT_NAMES, "Феруза"];
    writeNamesFixture(namesPath, initial);
    const initialStat = fs.statSync(namesPath);
    assert.deepEqual(actions.readParticipantNames(), initial);

    const external = [...api.DEFAULT_NAMES, "Балнур"];
    writeNamesFixture(namesPath, external);
    fs.utimesSync(namesPath, initialStat.atime, initialStat.mtime);

    const result = actions.addParticipantName("Гульнур");
    const saved = actions.readParticipantNamesStorageFromDisk(namesPath);

    assert.equal(result.added, true);
    assert.deepEqual(saved, [...api.DEFAULT_NAMES, "Балнур", "Гульнур"]);
    assert.equal(fs.existsSync(namesPath + ".history"), false, "editing the dictionary alone does not create a version");
    assert.equal(saved.includes("Феруза"), false, "a stale extension cache must not overwrite newer disk data");
    assert.equal(fs.readFileSync(`${namesPath}.bak`, "utf8"), external.join(os.EOL));
    assert.equal(fs.existsSync(`${namesPath}.lock`), false);
    assert.deepEqual(
      fs.readdirSync(path.dirname(namesPath)).filter((name) => name.includes(".tmp.")),
      [],
    );
    assert.equal(fs.existsSync(directory), true);
  });
});

test("VS Code reset changes the twelve slots without shrinking the collected dictionary", () => {
  withNamesFixture(({ namesPath, actions }) => {
    const current = api.DEFAULT_NAMES.slice();
    current[0] = "Данагуль";
    current[1] = "Гулим";
    current.push("Старое имя");
    writeNamesFixture(namesPath, current);
    const source = path.join(path.dirname(namesPath), "Прежняя запись.txt");
    writeNamesFixture(namesPath + ".context", [...current.slice(0, 12), "source=" + source]);

    assert.equal(actions.resetParticipantNamesIfUnchanged(current.slice(0, api.DEFAULT_NAMES.length), namesPath), true);

    const saved = actions.readParticipantNamesFromDisk(namesPath);
    assert.deepEqual(saved.slice(0, api.DEFAULT_NAMES.length), api.DEFAULT_NAMES);
    assert.deepEqual(saved.slice(api.DEFAULT_NAMES.length), ["Старое имя", "Данагуль", "Гулим"]);
    const directory = namesPath + ".history";
    const [version] = fs.readdirSync(directory);
    assert.deepEqual(fs.readFileSync(path.join(directory, version), "utf8").split(os.EOL), [
      ...current.slice(0, 12), "source=" + source,
    ]);
  });
});

test("reset leaves newer assignments alone and refuses a reset it cannot back up", () => {
  withNamesFixture(({ namesPath, actions }) => {
    const before = api.DEFAULT_NAMES.slice();
    before[0] = "Алина";
    writeNamesFixture(namesPath, before);
    const concurrent = before.slice();
    concurrent[1] = "Денис";
    writeNamesFixture(namesPath, concurrent);
    assert.equal(actions.resetParticipantNamesIfUnchanged(before, namesPath), false);
    assert.deepEqual(actions.readParticipantNamesFromDisk(namesPath), concurrent);

    fs.writeFileSync(namesPath + ".history", "unavailable");
    assert.throws(() => actions.resetParticipantNamesIfUnchanged(concurrent, namesPath));
    assert.deepEqual(actions.readParticipantNamesFromDisk(namesPath), concurrent);
    assert.equal(fs.existsSync(namesPath + ".lock"), false);
  });
});

test("only clean starter transcripts are eligible for the names reset prompt", () => {
  const { starterTranscriptKind } = withMockVscode(() => require(
    "../vscode-extension/typemate-vscode/lib/participant-names-prompt",
  ));
  const document = (text, extra = {}) => ({
    uri: { scheme: "file", fsPath: "Новая запись.txt" },
    lineAt: () => ({ text: text.split("\n")[0] }),
    getText: () => text,
    ...extra,
  });
  assert.equal(starterTranscriptKind(document("Вступление модератора.\n\n")), "template");
  assert.equal(starterTranscriptKind(document("Вступление интервьюера.\r\n")), "template");
  assert.equal(starterTranscriptKind(document("\n \t")), "empty");
  assert.equal(starterTranscriptKind(document("Вступление модератора.\nМодератор: Вопрос.")), "");
  assert.equal(starterTranscriptKind(document("Вступление модератора.", { isDirty: true })), "");
  assert.equal(starterTranscriptKind(document("", { uri: { scheme: "untitled" } })), "");
});

test("batch names come from speaker labels and leave assignments and spelling alone", () => {
  const { collectNewParticipantNames } = require("../vscode-extension/typemate-vscode/lib/local-text-problems");
  const doc = textDocument([
    "Модератор: Начнём.",
    "Респондент 5: Тут.",
    "Тема записи: обсуждение.",
    "Спикер 8: реплика.",
    "00:24:11",
    "Мырзайым:",
    "Алимбек: Асему знаю.",
    "Жибек 1: Да.",
    "Жибек 2: Понятно.",
    "Асемa: другой текст.",
  ]);
  withNamesFixture(({ namesPath, actions }) => {
    const current = [...api.DEFAULT_NAMES, "Алимбек"];
    writeNamesFixture(namesPath, current);
    const candidates = collectNewParticipantNames(doc, current, new Set(["асемa"]));
    assert.deepEqual(candidates, ["Мырзайым", "Жибек"]);
    const { added, names } = actions.addParticipantNames([...candidates, "мырзайым"]);
    assert.deepEqual(added, candidates);
    assert.deepEqual(names, [...current, ...candidates]);
    assert.equal(fs.existsSync(namesPath + ".history"), false);
    assert.equal(fs.existsSync(path.join(path.dirname(namesPath), "accepted-words.txt")), false);
  });
});

test("a starter offers one choice only when assignments are customized", async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-names-prompt-"));
  const namesPath = path.join(directory, "names.txt");
  const promptPath = require.resolve("../vscode-extension/typemate-vscode/lib/participant-names-prompt");
  const state = new Map();
  const subscriptions = [];
  const choices = ["Оставить назначения", "Сбросить назначения"];
  let changeEditor;
  let prompts = 0;
  const window = {
    state: { focused: true },
    activeTextEditor: null,
    onDidChangeActiveTextEditor(handler) {
      changeEditor = handler;
      return { dispose() {} };
    },
    async showInformationMessage() {
      return choices[prompts++];
    },
    async showWarningMessage(message) {
      assert.fail(message);
    },
    setStatusBarMessage() {},
  };
  const starter = "Вступление модератора.\n\n";
  const open = async (filename, content = starter) => {
    window.activeTextEditor = {
      document: {
        uri: { scheme: "file", fsPath: path.join(directory, filename) },
        isDirty: false,
        lineAt: () => ({ text: content.split("\n")[0] }),
        getText: () => content,
      },
    };
    await changeEditor(window.activeTextEditor);
  };

  try {
    writeNamesFixture(namesPath, api.DEFAULT_NAMES);
    const actions = loadParticipantNamesActions(namesPath);
    delete require.cache[promptPath];
    const { registerParticipantNamesPrompt } = withMockVscode(() => require(promptPath), { window });
    registerParticipantNamesPrompt({
      subscriptions,
      globalState: { get: (key) => state.get(key), update: async (key, value) => state.set(key, value) },
    });
    await open("Без назначений.txt");
    assert.equal(prompts, 0);

    const named = api.DEFAULT_NAMES.slice();
    named[1] = "Денис";
    actions.writeParticipantNames(named.join(os.EOL));
    await open("Новая запись.txt");
    assert.equal(prompts, 1);
    assert.equal(actions.readParticipantNames()[1], "Денис");

    await open("Заметки.txt", "Произвольный текст");
    await open("Новая запись.txt");
    await open("Без назначений.txt");
    assert.equal(prompts, 1);

    await open("Другая запись.txt");
    assert.equal(prompts, 2);
    assert.deepEqual(actions.readParticipantNames().slice(0, api.DEFAULT_NAMES.length), api.DEFAULT_NAMES);
  } finally {
    subscriptions.forEach((subscription) => subscription.dispose());
    delete require.cache[promptPath];
    fs.rmSync(directory, { recursive: true, force: true });
  }
});

test("VS Code import replaces participant slots and unions both dictionaries", () => {
  withNamesFixture(({ namesPath, actions }) => {
    const current = api.DEFAULT_NAMES.slice();
    current[0] = "Старый участник";
    current.push("Старое имя");
    writeNamesFixture(namesPath, current);

    const imported = api.DEFAULT_NAMES.slice();
    imported[0] = "Новый участник";
    imported.push("Импортированное имя");
    actions.writeParticipantNames(imported.join(os.EOL));

    const saved = actions.readParticipantNamesStorageFromDisk(namesPath);
    assert.equal(saved[0], "Новый участник");
    assert.deepEqual(saved.slice(api.DEFAULT_NAMES.length), [
      "Старое имя",
      "Старый участник",
      "Импортированное имя",
      "Новый участник",
    ]);
  });
});

test("VS Code name mutation recovers a stale shared lock", () => {
  withNamesFixture(({ namesPath, actions }) => {
    writeNamesFixture(namesPath, api.DEFAULT_NAMES);
    const lockPath = `${namesPath}.lock`;
    fs.writeFileSync(lockPath, "stale", "utf8");
    const staleTime = new Date(Date.now() - actions.PARTICIPANT_NAMES_LOCK_STALE_MS - 1_000);
    fs.utimesSync(lockPath, staleTime, staleTime);

    assert.equal(actions.addParticipantName("Балнур").added, true);
    assert.equal(fs.existsSync(lockPath), false);
    assert.equal(actions.readParticipantNamesFromDisk(namesPath).includes("Балнур"), true);
  });
});

test("VS Code name mutation restores a truncated primary from the last valid backup", () => {
  withNamesFixture(({ namesPath, actions }) => {
    const backup = [...api.DEFAULT_NAMES, "Феруза", "Гульнур"];
    writeNamesFixture(`${namesPath}.bak`, backup);
    fs.writeFileSync(namesPath, "Респондент 1", "utf8");

    assert.equal(actions.addParticipantName("Балнур").added, true);
    assert.deepEqual(actions.readParticipantNamesFromDisk(namesPath), [...backup, "Балнур"]);
    assert.equal(fs.readFileSync(`${namesPath}.bak`, "utf8"), backup.join(os.EOL));
  });
});

test(
  "AHK name storage unions concurrent additions, restores backup, and migrates legacy names once",
  {
    skip:
      process.platform !== "win32" ||
      !fs.existsSync(path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe")),
  },
  () => {
    const ahkExe = path.join(
      process.env.ProgramFiles || "C:\\Program Files",
      "AutoHotkey",
      "v2",
      "AutoHotkey64.exe",
    );
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-names-ahk-"));
    const harnessPath = path.join(directory, "names-persistence.ahk");
    const appUtilPath = path.resolve(__dirname, "../includes/app_util.ahk");
    const namesManagerPath = path.resolve(__dirname, "../includes/names_manager.ahk");
    const harness = String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off

class AppPaths {
    static PersistentUserDataDir() {
        return A_ScriptDir "\store"
    }

    static NamesFile() {
        return this.PersistentUserDataDir() "\names.txt"
    }

    static NamesLegacyFile() {
        return A_ScriptDir "\legacy-names.txt"
    }

    static NamesLegacyMigrationMarkerFile() {
        return this.PersistentUserDataDir() "\names-legacy-union-v1.done"
    }

    static UserDataFile(fileName) {
        return this.PersistentUserDataDir() "\" fileName
    }
}

class Dashboard {
    static HasWindow() {
        return false
    }
}

#Include ${appUtilPath}
#Include ${namesManagerPath}

Fail(message) {
    FileAppend(message, "*")
    ExitApp(1)
}

Expect(condition, message) {
    if !condition
        Fail(message)
}

WriteNames(path, names) {
    SplitPath(path, , &dir)
    DirCreate(dir)
    try FileDelete(path)
    FileAppend(NamesManager.NamesContent(names), path, "UTF-8")
}

ResetManager() {
    NamesManager.namesPath := AppPaths.NamesFile()
    NamesManager.names := []
    NamesManager.namesFileSnapshot := ""
    NamesManager.names := NamesManager.LoadNames()
}

HasDictionaryName(name) {
    key := NamesManager.NameKey(name)
    for entry in NamesManager.CollectionEntries() {
        if (NamesManager.NameKey(entry.name) = key)
            return true
    }
    return false
}

defaults := NamesManager.DefaultNames()
initial := defaults.Clone()
initial.Push("Феруза")
WriteNames(AppPaths.NamesFile(), initial)
ResetManager()

external := defaults.Clone()
external.Push("Балнур")
WriteNames(AppPaths.NamesFile(), external)
NamesManager.SetNamesFromText(NamesManager.NamesContent(defaults))
Expect(HasDictionaryName("Феруза"), "stale AHK dictionary entry was lost")
Expect(HasDictionaryName("Балнур"), "external dictionary entry was overwritten")

result := NamesManager.RemoveCollectionName("Феруза")
Expect(result.ok, "explicit dashboard deletion failed")
Expect(!HasDictionaryName("Феруза"), "explicit dashboard deletion was reverted")
Expect(HasDictionaryName("Балнур"), "explicit deletion removed an unrelated name")

FileCopy(AppPaths.NamesFile(), AppPaths.NamesFile() ".bak", true)
FileDelete(AppPaths.NamesFile())
FileAppend("Респондент 1", AppPaths.NamesFile(), "UTF-8")
ResetManager()
Expect(HasDictionaryName("Балнур"), "truncated primary did not recover from backup")
Expect(StrSplit(StrReplace(FileRead(AppPaths.NamesFile(), "UTF-8"), Chr(13) Chr(10), Chr(10)), Chr(10)).Length >= 12,
    "recovered primary was not healed")

legacy := defaults.Clone()
legacy[1] := "Данагуль"
legacy.Push("Гулим")
WriteNames(AppPaths.NamesLegacyFile(), legacy)
Expect(NamesManager.MergeLegacyNames(), "legacy names were not merged")
NamesManager.SaveNames()
NamesManager.MarkLegacyMigrationComplete()
Expect(HasDictionaryName("Данагуль"), "legacy participant name was not made durable")
Expect(HasDictionaryName("Гулим"), "legacy dictionary name was not migrated")

Expect(NamesManager.RemoveCollectionName("Данагуль").ok, "migrated name could not be explicitly deleted")
NamesManager.namesPath := ""
NamesManager.names := []
NamesManager.namesFileSnapshot := ""
NamesManager.Init()
Expect(!HasDictionaryName("Данагуль"), "one-time migration resurrected an explicitly deleted name")

assigned := defaults.Clone()
assigned[2] := "Айсулу"
Expect(NamesManager.SetNamesFromText(NamesManager.NamesContent(assigned), "Прежняя запись.txt").ok, "participant could not be assigned")
Expect(NamesManager.ResetAll().ok, "participant assignments could not be reset")
Expect(NamesManager.GetName(2) = defaults[2], "participant still had an assigned name after reset")
Expect(HasDictionaryName("Айсулу") && HasDictionaryName("Гулим"), "reset lost dictionary entries")
history := NamesManager.HistoryEntries()
Expect(history.Length >= 2, "previous versions were not stored")
versionId := ""
for entry in history {
    if (entry.labels.Length && InStr(entry.labels[1], "Айсулу")) {
        Expect(entry.fileName = "Прежняя запись.txt", "version lost its original file")
        versionId := entry.id
    }
}
Expect(versionId != "", "history did not contain the assigned name")
Expect(NamesManager.RestoreHistoryVersion(versionId).ok, "version could not be restored")
Expect(NamesManager.GetName(2) = "Айсулу", "restoration lost the original slot")
Expect(NamesManager.HistoryEntries().Length = history.Length + 1, "restoration did not save the previous version")
Expect(HasDictionaryName("Гулим"), "restoration lost the live dictionary")
Expect(!NamesManager.RestoreHistoryVersion("..\names").ok, "history accepted a path instead of a version")
Expect(!FileExist(AppPaths.NamesFile() ".lock"), "shared names lock leaked")
ExitApp(0)
`;

    try {
      fs.writeFileSync(harnessPath, harness, "utf8");
      const result = childProcess.spawnSync(ahkExe, ["/ErrorStdOut", harnessPath], {
        cwd: directory,
        encoding: "utf8",
        timeout: 15_000,
      });
      assert.equal(result.status, 0, result.stderr || result.stdout || "AHK names persistence harness failed");
    } finally {
      fs.rmSync(directory, { recursive: true, force: true });
    }
  },
);

test("lowercase abbreviations stay available alongside uppercase speaker roles", () => {
  assert.equal(api.createLineStartSpeakerRoleExpansionPlan(textDocument(["м"]), insertionChange(0, 0, "м")), null);
  assert.equal(api.createLineStartSpeakerRoleExpansionPlan(textDocument(["р"]), insertionChange(0, 0, "р")), null);
  assert.equal(api.createLineStartSpeakerRoleExpansionPlan(textDocument(["М"]), insertionChange(0, 0, "М")).replacement, "Модератор: ");
  const suggestions = new Map([["ма", { abbr: "ма", replacement: "Марина:", rawReplacement: "Марина:" }]]);
  const plan = api.createHotstringExpansionPlan(textDocument(["ма "]), insertionChange(0, 2, " "), suggestions);
  assert.equal(plan.replacement, "Марина: ");
});
