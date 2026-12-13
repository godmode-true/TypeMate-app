const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const Module = require("node:module");
const os = require("node:os");
const path = require("node:path");
const { pathToFileURL } = require("node:url");

const repoRoot = path.resolve(__dirname, "..");
const extRoot = path.join(repoRoot, "vscode-extension/typemate-vscode");
const libDir = path.join(extRoot, "lib");
const { createMockVscode, withMockVscode } = require("./mock-vscode");

function loadModule(modulePath) {
  return withMockVscode(() => {
    delete require.cache[require.resolve(modulePath)];
    return require(modulePath);
  });
}

function readSource(relativePath) {
  return fs.readFileSync(path.join(extRoot, relativePath), "utf8");
}

function readActivateSource() {
  return readSource("lib/extension-activate.js");
}

function readBootstrapSource() {
  return readSource("lib/extension-bootstrap.js");
}

function readBootstrapWiringSource() {
  return `${readBootstrapSource()}\n${readSource("lib/extension-bootstrap-setup.js")}`;
}

function readEntrySources() {
  return `${readSource("extension.js")}\n${readBootstrapWiringSource()}`;
}

const libFiles = fs
  .readdirSync(libDir)
  .filter((name) => name.endsWith(".js"))
  .map((name) => path.join(libDir, name))
  .sort();

test("all lib modules load without runtime errors", () => {
  for (const filePath of libFiles) {
    assert.doesNotThrow(() => loadModule(filePath), path.basename(filePath));
  }
  assert.doesNotThrow(() => loadModule(path.join(extRoot, "extension.js")));
});

test("the transcript VLC action recognizes exact local media and ignores a stale or unrelated playlist item", async (t) => {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-transcript-media-"));
  t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
  const { resolveTranscriptMedia, isTranscriptMediaOpen } = loadModule(path.join(libDir, "typemate-status-bar.js"));
  const document = path.join(folder, "Фокус-группа.txt");
  const media = path.join(folder, "Фокус-группа_enhanced.mp4");
  const original = path.join(folder, "Исходник.mkv");
  const missing = path.join(folder, "перемещено.mp4");
  for (const file of [document, media, original]) fs.writeFileSync(file, "");
  const sibling = await resolveTranscriptMedia(document, null);
  assert.deepEqual(sibling.paths, [media]);
  const paused = { state: "paused", playlistId: "3", mediaUri: pathToFileURL(media).href };
  assert.equal(isTranscriptMediaOpen(sibling, paused), true);
  assert.equal(isTranscriptMediaOpen(sibling, { ...paused, observationCurrent: false }), false);
  assert.equal(isTranscriptMediaOpen(sibling, { ...paused, mediaUri: pathToFileURL(path.join(folder, "other", path.basename(media))).href }), false);
  const linked = { id: "recording", workingTranscriptPath: document, playbackPath: missing, sourcePath: original, mediaAliases: [media] };
  const managed = await resolveTranscriptMedia(document, { jobs: [linked] }, linked.id);
  assert.deepEqual(managed.paths, [media]);
  assert.deepEqual((await resolveTranscriptMedia(document, { jobs: [linked] }, "old-id")).paths, []);
  assert.deepEqual((await resolveTranscriptMedia(document, { jobs: [{ ...linked, mediaAliases: [], sourcePath: missing }] }, linked.id)).paths, []);
  assert.equal(isTranscriptMediaOpen(managed, { ...paused, mediaUri: pathToFileURL(original).href }), true);
  assert.deepEqual((await resolveTranscriptMedia(path.join(folder, "заметки.txt"), null)).paths, []);
});

test("subtitle context reuses the matched job and refreshes on media, subtitle or catalog changes", () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-current-subtitle-"));
  const statePath = path.join(tempDir, "state.json");
  const firstSubtitle = path.join(tempDir, "first.srt");
  const secondSubtitle = path.join(tempDir, "second.srt");
  const firstMedia = "C:\\media\\first\\interview.mp4";
  const secondMedia = "C:\\media\\second\\interview.mp4";
  const jobs = [
    { id: "first", mediaAliases: [firstMedia], subtitlePath: firstSubtitle },
    { id: "second", mediaPath: secondMedia, subtitlePath: secondSubtitle },
  ];

  function writeCue(filePath, text) {
    fs.writeFileSync(filePath, `1\n00:00:00,000 --> 00:00:05,000\n${text}\n`);
  }

  try {
    const context = loadModule(path.join(libDir, "vlc-subtitle-context.js"));
    const { resolveAutocompleteJob } = loadModule(path.join(libDir, "typemate-status.js"));
    const { parseSrt } = loadModule(path.join(libDir, "srt-parse.js"));
    const timing = loadModule(path.join(libDir, "subtitle-word-timing.js"));
    let resolveCalls = 0;
    context.configureVlcSubtitleContext({
      getDefaultStatePath: () => statePath,
      resolveAutocompleteJob: (state, status) => {
        resolveCalls += 1;
        return resolveAutocompleteJob(state, status);
      },
      parseSrt,
      getSubtitleWordsNearTime: timing.getSubtitleWordsNearTime,
      getSubtitleWordsNearTimeWithPreviousContext: timing.getSubtitleWordsNearTimeWithPreviousContext,
    });
    fs.writeFileSync(statePath, JSON.stringify({ jobs }));
    writeCue(firstSubtitle, "Первый файл.");
    writeCue(secondSubtitle, "Второй файл.");

    const firstStatus = { mediaPath: firstMedia, playlistId: "1", time: 1, state: "playing", observationRevision: 1 };
    const laterStatus = { ...firstStatus, time: 2, observationRevision: 2 };
    assert.equal(context.getCurrentSubtitleContextForVlcStatus(firstStatus).words[0].text, "Первый");
    assert.equal(context.getCurrentSubtitleContextForVlcStatus(laterStatus).currentTime, 2);

    writeCue(firstSubtitle, "Исправленный первый файл.");
    assert.equal(context.getCurrentSubtitleContextForVlcStatus(laterStatus).words[0].text, "Исправленный");
    assert.equal(resolveCalls, 1, "a new VLC time or SRT revision must not repeat the job search");

    fs.writeFileSync(firstSubtitle, "1\n00:00:01,000 --> 00:00:03,000\nДо задания.\n\n2\n00:01:03,000 --> 00:01:10,000\nПосле задания.\n");
    for (const state of ["paused", "playing"]) {
      const gap = context.getCurrentSubtitleContextForVlcStatus({ ...laterStatus, state, time: 10 });
      assert.equal(gap.contextStatus, "subtitle-gap");
      assert.deepEqual(gap.words, []);
      assert.deepEqual(gap.chainWords, []);
    }
    assert.equal(context.getCurrentSubtitleContextForVlcStatus({ ...laterStatus, time: 63 }).words[0].text, "После");

    const secondStatus = { ...laterStatus, mediaPath: secondMedia, playlistId: "2", observationRevision: 3 };
    assert.equal(context.getCurrentSubtitleContextForVlcStatus(secondStatus).words[0].text, "Второй");

    jobs[0].mediaAliases.push(secondMedia);
    fs.writeFileSync(statePath, JSON.stringify({ jobs }));
    const ambiguous = context.getCurrentSubtitleContextForVlcStatus(secondStatus);
    assert.equal(ambiguous.contextStatus, "unmatched");
    assert.deepEqual(ambiguous.words, []);
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test("subtitle reload refreshes the active transcript immediately for an exact TypeMate job path", async () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-subtitle-reload-"));
  const subtitlePath = path.join(tempDir, "active.srt");
  const otherPath = path.join(tempDir, "other.srt");
  fs.writeFileSync(subtitlePath, "1\n00:00:00,000 --> 00:00:01,000\nОземпик\n", "utf8");

  try {
    const reload = loadModule(path.join(libDir, "subtitle-reload.js"));
    const calls = [];
    reload.configureSubtitleReload({
      getAllowedSubtitlePaths: () => [subtitlePath],
      clearVlcSubtitleFileCaches: () => calls.push("files"),
      clearInlineSubtitleContext: () => calls.push("context"),
      clearInlineCompletionCaches: (options) => calls.push(["completion", options]),
      scheduleInlineCompletionTrigger: (document, options) => calls.push(["trigger", document, options]),
      updateInlineCompletionPrefetch: (options) => calls.push(["prefetch", options]),
    });

    assert.equal(reload.isAllowedSubtitleReloadPath(subtitlePath), true);
    assert.equal(reload.isAllowedSubtitleReloadPath(otherPath), false);
    assert.equal(reload.isAllowedSubtitleReloadPath("active.srt"), false);
    assert.equal(
      await reload.applySubtitleReloadRequest({
        id: "reload-1",
        path: subtitlePath,
        content: fs.readFileSync(subtitlePath, "utf8"),
        requestedAt: Date.now(),
      }),
      true,
    );
    assert.deepEqual(calls, [
      "files",
      "context",
      [
        "completion",
        { clearObservation: true, hideSuggestion: true, clearSuppression: false },
      ],
      ["trigger", undefined, { immediate: true }],
      ["prefetch", { forceRefresh: true }],
    ]);
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test("an editor shortcut posted during an active request remains available", async () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-editor-command-"));
  const requestPath = path.join(tempDir, "vscode-editor-command-request.json");
  const firstCommand = "typemate.acceptInlineCompletionWithComma";
  const secondCommand = "typemate.acceptSkippedWordInlineCompletion";
  const calls = [];
  let finishFirst;
  const firstHandler = new Promise((resolve) => { finishFirst = resolve; });

  function postRequest(id, command) {
    const pendingPath = requestPath + ".tmp";
    fs.writeFileSync(pendingPath, JSON.stringify({ id, command, requestedAt: Date.now() }));
    fs.renameSync(pendingPath, requestPath);
  }

  try {
    const ipc = loadModule(path.join(libDir, "editor-command-request.js"));
    ipc.configureEditorCommandRequest({
      getRequestPath: () => requestPath,
      runEditorCommand: async (command) => {
        calls.push(command);
        if (command === firstCommand) {
          await firstHandler;
        }
        return true;
      },
    });
    postRequest("first", firstCommand);
    const firstRequest = ipc.processEditorCommandRequest();
    assert.deepEqual(calls, [firstCommand]);
    postRequest("second", secondCommand);
    assert.equal(await ipc.processEditorCommandRequest(), false);
    finishFirst();
    assert.equal(await firstRequest, true);
    assert.equal(await ipc.processEditorCommandRequest(), true);
    assert.deepEqual(calls, [firstCommand, secondCommand]);
    assert.deepEqual(fs.readdirSync(tempDir), []);
  } finally {
    finishFirst();
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test("extension entry stays thin", () => {
  const extensionSource = readSource("extension.js");
  assert.match(extensionSource, /require\("\.\/lib\/extension-bootstrap"\)/u);
  assert.doesNotMatch(extensionSource, /function activate\(/u);
  assert.doesNotMatch(extensionSource, /configureExtensionActivate\(/u);
});

test("extension bootstrap stays thin and delegates wiring setup", () => {
  const bootstrapSource = readBootstrapSource();
  const wiringSource = readBootstrapWiringSource();
  assert.match(bootstrapSource, /installExtensionBootstrap\(/u);
  assert.match(bootstrapSource, /loadExtensionLibModules\(/u);
  assert.match(bootstrapSource, /createExtensionTestExports\(/u);
  assert.match(bootstrapSource, /module\.exports = \{\s*activate:/u);
  assert.match(bootstrapSource, /function isCursorHost\(/u);
  assert.match(bootstrapSource, /skipped activation in Cursor/u);
  assert.doesNotMatch(bootstrapSource, /configureExtensionActivate\(/u);
  assert.match(wiringSource, /configureExtensionActivate\(/u);
  assert.match(wiringSource, /configureExtensionWiring\(/u);
  assert.match(wiringSource, /wireHotstringHintUi\(\)/u);
  assert.match(wiringSource, /peekCachedVlcStatus/u);
});

test("extension module registry loads every lib module", () => {
  const registrySource = readSource("lib/extension-module-registry.js");
  const bootstrapSource = readBootstrapSource();
  assert.match(bootstrapSource, /loadExtensionLibModules\(/u);
  assert.match(registrySource, /EXTENSION_LIB_MODULE_IDS/u);

  const registry = loadModule(path.join(libDir, "extension-module-registry.js"));
  const loaded = registry.loadExtensionLibModules();
  assert.deepEqual(loaded.ids, registry.EXTENSION_LIB_MODULE_IDS);

  for (const filePath of libFiles) {
    const baseName = path.basename(filePath, ".js");
    if (
      baseName === "extension-bootstrap" ||
      baseName === "extension-bootstrap-setup" ||
      baseName === "extension-module-registry" ||
      baseName === "extension-test-exports"
    ) {
      continue;
    }
    assert.ok(
      registry.EXTENSION_LIB_MODULE_IDS.includes(baseName),
      `${baseName}.js must be listed in EXTENSION_LIB_MODULE_IDS`,
    );
    assert.equal(typeof loaded.byId[baseName], "object", `${baseName}.js must load from registry`);
  }
});

test("extension test exports auto-spread registry modules", () => {
  const moduleSource = readSource("lib/extension-test-exports.js");
  assert.match(moduleSource, /TEST_EXPORT_SPREAD_MODULE_KEYS/u);
  assert.match(moduleSource, /createExtensionTestExports\(byCamel\)/u);
  assert.doesNotMatch(readBootstrapSource(), /_private:\s*\{/u);

  const { createExtensionTestExports } = loadModule(path.join(libDir, "extension-test-exports.js"));
  const { loadExtensionLibModules } = loadModule(path.join(libDir, "extension-module-registry.js"));
  const exports = createExtensionTestExports(loadExtensionLibModules().byCamel);
  assert.equal(typeof exports.instantHyphenSuffixMatch, "function");
  assert.equal(typeof exports.createCapitalizationCorrectionPlan, "function");
  assert.equal(typeof exports.navigateToNextProblem, "function");
  assert.equal(exports.CAPITALIZATION_SUPPRESSION_TTL_MS, 10 * 60 * 1000);
});

test("problems.js re-exports split problem modules", () => {
  const collectionSource = readSource("lib/problem-collection.js");
  const entrySources = readEntrySources();

  assert.match(collectionSource, /const vscode = require\("vscode"\)/u);
  assert.match(collectionSource, /function createProblemRange\(problem\)/u);
  assert.match(collectionSource, /function createProblemDecorationOptions\(matches\)/u);
  assert.match(readSource("lib/problems.js"), /require\("\.\/problem-collection"\)/u);
  assert.doesNotMatch(entrySources, /function createProblemRange\(problem\)/u);
  assert.match(readSource("lib/problem-navigation.js"), /createProblemRange\(/u);

  for (const moduleName of [
    "problem-shared",
    "repeated-word-problems",
    "duplicate-speaker-problems",
    "paragraph-punctuation-problems",
    "speaker-markup-problems",
    "transcript-highlight-ranges",
    "problem-collection",
  ]) {
    assert.doesNotThrow(() => loadModule(path.join(libDir, `${moduleName}.js`)), moduleName);
  }

  const problems = loadModule(path.join(libDir, "problems.js"));
  assert.equal(typeof problems.collectDocumentProblems, "function");
  assert.equal(typeof problems.findRepeatedWordRanges, "function");
  assert.equal(typeof problems.findDuplicateSpeakerLineRanges, "function");
  assert.equal(typeof problems.findParagraphPunctuationIssues, "function");
  assert.equal(typeof problems.findMissingSpeakerLabelLineRanges, "function");
  assert.equal(typeof problems.findTimecodeHighlightRanges, "function");
  assert.equal(typeof problems.comparePositions, "function");
  const options = problems.createProblemDecorationOptions([
    { start: { line: 1, character: 2 }, end: { line: 1, character: 5 } },
  ]);
  assert.equal(options.length, 1);
  assert.equal(options[0].range.start.line, 1);
  assert.equal(options[0].range.start.character, 2);
  assert.equal(options[0].range.end.character, 5);
});

test("extension wires injectable modules during activate", () => {
  const bootstrapSource = readBootstrapWiringSource();
  const activateSource = readSource("lib/extension-activate.js");
  const wiring = [
    ["configureExtensionActivate", ["configureHotstringCatalog", "configureTypingCorrections", "registerTypeMateInlineCompletionProvider", "registerVlcTimecodeLinkProvider", "registerTypeMateCommands", "scheduleDocumentDecorationsStartupRetries", "configureExtensionCommandHandlers"]],
    ["configureExtensionWiring", ["readParticipantNames", "scheduleDocumentDecorationsUpdate", "configureHotstringHintUi", "configureInlineCompletionProvider", "configureVlcSubtitleContext"]],
  ];

  for (const [configureCall, requiredKeys] of wiring) {
    assert.match(bootstrapSource, new RegExp(`${configureCall}\\(`), `${configureCall} must be called`);
    for (const key of requiredKeys) {
      assert.match(bootstrapSource, new RegExp(`${key}`), `${configureCall} must wire ${key}`);
    }
  }

  assert.match(activateSource, /function activate\(context\)/u);
  assert.match(activateSource, /d\.configureHotstringCatalog\(/u);
  assert.match(activateSource, /d\.registerTypeMateInlineCompletionProvider\(context\)/u);
  assert.match(activateSource, /d\.registerVlcTimecodeLinkProvider\(context\)/u);
  assert.match(activateSource, /d\.configureEditorEventHandlers\(/u);
  assert.match(activateSource, /d\.registerTypeMateCommands\(context, d\.createTypeMateCommandHandlers\(\)\)/u);
  assert.doesNotMatch(readSource("extension.js"), /function activate\(context\)/u);
});

test("selecting a uniquely located phrase opens the linked recording when VLC is empty", async (t) => {
  const folder = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-selection-media-"));
  t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
  const transcriptPath = path.join(folder, "Опыт.txt");
  const subtitlePath = path.join(folder, "Опыт.srt");
  const mediaPath = path.join(folder, "Опыт.mp4");
  const statePath = path.join(folder, "state.json");
  const phrase = "посмотрели все варианты";
  const writeState = (jobs) => fs.writeFileSync(statePath, JSON.stringify({ jobs }));
  const job = { id: "recording", workingTranscriptPath: transcriptPath, subtitlePath, mediaPath, hasSubtitle: true };
  fs.writeFileSync(mediaPath, "");
  fs.writeFileSync(subtitlePath, ["1", "00:00:42,250 --> 00:00:46,000", phrase, ""].join("\n"));
  writeState([job]);

  const document = {
    version: 1,
    uri: { scheme: "file", fsPath: transcriptPath, toString: () => pathToFileURL(transcriptPath).href },
    languageId: "plaintext",
    lineCount: 1,
    lineAt: () => ({ text: phrase }),
    getText: (range) => range ? phrase.slice(range.start.character, range.end.character) : phrase,
  };
  const selection = { isEmpty: false, start: { line: 0, character: 0 }, end: { line: 0, character: phrase.length } };
  const editor = { document, selections: [selection], selection };
  let shown = false;
  const statusItem = { show() { shown = true; }, hide() { shown = false; } };
  const window = { activeTextEditor: editor, createStatusBarItem: () => statusItem, setStatusBarMessage() {} };
  const vscode = createMockVscode({ window });
  const commands = [];
  vscode.commands.executeCommand = async (...args) => { commands.push(args); return true; };
  const modulePath = path.join(libDir, "vlc-timecode-links.js");
  const cached = require.cache[modulePath];
  const originalLoad = Module._load;
  let links;
  try {
    delete require.cache[modulePath];
    Module._load = function (name, ...args) {
      return name === "vscode" ? vscode : originalLoad.call(this, name, ...args);
    };
    links = require(modulePath);
  } finally {
    Module._load = originalLoad;
    if (cached) require.cache[modulePath] = cached;
    else delete require.cache[modulePath];
  }
  const context = loadModule(path.join(libDir, "vlc-subtitle-context.js"));
  const { resolveAutocompleteJob } = loadModule(path.join(libDir, "typemate-status.js"));
  const { parseSrt } = loadModule(path.join(libDir, "srt-parse.js"));
  context.configureVlcSubtitleContext({ getDefaultStatePath: () => statePath, resolveAutocompleteJob, parseSrt });
  const vlcIsEmpty = { state: "stopped", available: false, time: -1 };
  let vlcStatus = vlcIsEmpty;
  const transport = [];
  links.configureVlcTimecodeLinks({
    getSubtitleSeekCorpus: context.getSubtitleSeekCorpus,
    readVlcStatus: async () => vlcStatus,
    sendVlcCommand: async (_url, _auth, action, args) => { transport.push([action, args]); return true; },
  });

  const extension = { subscriptions: [] };
  links.registerVlcSelectionSeekStatusBar(extension);
  t.after(() => extension.subscriptions.forEach((entry) => entry.dispose?.()));
  links.updateVlcSelectionSeekStatusBar(editor, vlcIsEmpty);
  assert.equal(shown, true);
  assert.match(statusItem.text, /Открыть в VLC с 00:00:42/u);
  const offer = statusItem.command.arguments[0];
  assert.equal(await links.handleSeekVlcToSelection(offer), true);
  assert.deepEqual(commands, [
    ["typemate.openTranscriptMediaInVlc", {
      documentUri: document.uri.toString(), startSecond: 41.75, jobId: job.id,
    }],
  ]);

  assert.deepEqual(transport, []);
  document.version += 1;
  assert.equal(await links.handleSeekVlcToSelection(offer), false);
  assert.equal(commands.length, 1);

  vlcStatus = { available: true, state: "paused", time: 42, playlistId: "7", mediaPath };
  links.updateVlcSelectionSeekStatusBar(editor, vlcStatus);
  assert.match(statusItem.text, /Воспроизвести в VLC с 00:00:42/u);
  const liveOffer = statusItem.command.arguments[0];
  assert.equal(await links.handleSeekVlcToSelection(liveOffer), true);
  assert.deepEqual(transport, [["seek", { val: "41" }], ["pl_forceresume", undefined]]);

  vlcStatus = { ...vlcStatus, playlistId: "8", mediaPath: path.join(folder, "Другая запись.mp4") };
  assert.equal(await links.handleSeekVlcToSelection(liveOffer), false);
  assert.equal(transport.length, 2);
  links.updateVlcSelectionSeekStatusBar(editor, vlcStatus);
  assert.match(statusItem.text, /Открыть в VLC с 00:00:42/u);
  assert.equal(await links.handleSeekVlcToSelection(statusItem.command.arguments[0]), true);
  assert.equal(commands.length, 2);
  assert.equal(transport.length, 2);

  document.uri.fsPath = path.join(folder, "Другой.txt");
  links.updateVlcSelectionSeekStatusBar(editor, vlcIsEmpty);
  assert.equal(shown, false);
  document.uri.fsPath = transcriptPath;

  writeState([job, { ...job, id: "ambiguous" }]);
  links.updateVlcSelectionSeekStatusBar(editor, vlcIsEmpty);
  assert.equal(shown, false);
});

test("VLC selection seek status bar uses attention yellow", () => {
  const source = fs.readFileSync(path.join(libDir, "vlc-timecode-links.js"), "utf8");
  assert.match(
    source,
    /vlcSelectionSeekStatusBar\.color\s*=\s*new vscode\.ThemeColor\("charts\.yellow"\)/u,
  );
});

test("VLC timecode link command seeks and resumes only when VLC status is available", async () => {
  const links = loadModule(path.join(libDir, "vlc-timecode-links.js"));
  const sentCommands = [];

  links.configureVlcTimecodeLinks({
    readVlcStatus: async () => ({ time: -1, filename: "", state: "" }),
    sendVlcCommand: async (...args) => {
      sentCommands.push(args);
      return true;
    },
  });
  assert.equal(await links.handleVlcTimecodeLink({ timecode: "00:07:45" }), false);
  assert.deepEqual(sentCommands, []);

  links.configureVlcTimecodeLinks({
    readVlcStatus: async () => ({ time: 10, filename: "sample.mp4", state: "paused" }),
    sendVlcCommand: async (...args) => {
      sentCommands.push(args);
      return true;
    },
  });
  assert.equal(await links.handleVlcTimecodeLink({ timecode: "00:07:45" }), true);
  assert.deepEqual(sentCommands, [
    ["http://127.0.0.1:8080/requests/status.xml", "Basic OjAwMDA=", "seek", { val: "464" }],
    ["http://127.0.0.1:8080/requests/status.xml", "Basic OjAwMDA=", "pl_forceresume"],
  ]);
});

test("VLC timecode mouse selection triggers seek from a plain click", async () => {
  const links = loadModule(path.join(libDir, "vlc-timecode-links.js"));
  const sentCommands = [];
  const document = {
    lineCount: 1,
    uri: { toString: () => "file:///sample.txt" },
    lineAt: () => ({ text: "SKU (00:07:45), затем" }),
  };

  links.configureVlcTimecodeLinks({
    readVlcStatus: async () => ({ time: 10, filename: "sample.mp4", state: "playing" }),
    sendVlcCommand: async (...args) => {
      sentCommands.push(args);
      return true;
    },
  });

  const result = await links.handleVlcTimecodeMouseSelection({
    kind: 2,
    textEditor: { document },
    selections: [
      {
        active: { line: 0, character: 8 },
        anchor: { line: 0, character: 8 },
        isEmpty: true,
      },
    ],
  });

  assert.equal(result, true);
  assert.deepEqual(sentCommands, [
    ["http://127.0.0.1:8080/requests/status.xml", "Basic OjAwMDA=", "seek", { val: "464" }],
    ["http://127.0.0.1:8080/requests/status.xml", "Basic OjAwMDA=", "pl_forceresume"],
  ]);
});

test("a timecode click opens the linked recording at that time when VLC is closed", async () => {
  const documentUri = "file:///c%3A/Transcript.txt";
  const document = {
    uri: { scheme: "file", fsPath: "C:\\Transcript.txt", toString: () => documentUri },
    lineCount: 1,
    lineAt: () => ({ text: "(01:40:23)" }),
  };
  const editor = { document };
  const vscode = createMockVscode({ window: { activeTextEditor: editor } });
  const commands = [];
  vscode.commands.executeCommand = async (...args) => { commands.push(args); return true; };
  const modulePath = path.join(libDir, "vlc-timecode-links.js");
  const cached = require.cache[modulePath];
  const originalLoad = Module._load;
  let links;
  try {
    delete require.cache[modulePath];
    Module._load = function (name, ...args) {
      return name === "vscode" ? vscode : originalLoad.call(this, name, ...args);
    };
    links = require(modulePath);
  } finally {
    Module._load = originalLoad;
    if (cached) require.cache[modulePath] = cached;
    else delete require.cache[modulePath];
  }
  links.configureVlcTimecodeLinks({
    readVlcStatus: async (_config, options) => {
      assert.equal(options.forceRefresh, true);
      return { available: false, time: -1 };
    },
    sendVlcCommand: async () => assert.fail("A closed VLC has no active input to seek"),
  });
  assert.equal(await links.handleVlcTimecodeMouseSelection({
    kind: 2, textEditor: editor, selections: [{ isEmpty: true, active: { line: 0, character: 5 } }],
  }), true);
  assert.deepEqual(commands, [
    ["typemate.openTranscriptMediaInVlc", { documentUri, startSecond: 6022.5 }],
  ]);
  assert.equal(await links.handleVlcTimecodeLink({ timecode: "01:40:23", documentUri: "file:///other.txt" }), false);
  assert.equal(commands.length, 1);
});

test("typing correction pipeline applies Russian quotes before hotstrings", () => {
  const source = readSource("lib/typing-corrections.js");
  const pipelineMatch = source.match(/TYPING_CORRECTION_PIPELINE\s*=\s*\[([\s\S]*?)\];/u);
  assert.ok(pipelineMatch, "pipeline must exist");
  const pipeline = pipelineMatch[1];
  const russianIndex = pipeline.indexOf('"applyRussianQuoteCorrection"');
  const hotstringIndex = pipeline.indexOf('"applyHotstringExpansion"');
  const punctuationSpacingIndex = pipeline.indexOf('"applyPunctuationSpacingCorrection"');
  const commaIndex = pipeline.indexOf('"applyDoubleSpaceComma"');
  const hyphenIndex = pipeline.indexOf('"applyHyphenCorrection"');
  const capitalizationIndex = pipeline.indexOf('"applyCapitalizationCorrection"');
  assert.ok(
    russianIndex >= 0 &&
      hotstringIndex >= 0 &&
      punctuationSpacingIndex >= 0 &&
      commaIndex >= 0 &&
      hyphenIndex >= 0 &&
      capitalizationIndex >= 0,
  );
  assert.ok(russianIndex < hotstringIndex, "Russian quotes must run before hotstring expansion");
  assert.ok(hotstringIndex < punctuationSpacingIndex, "hotstring expansion must run before punctuation spacing");
  assert.ok(commaIndex < hotstringIndex, "record the first typed Space even if a later rule edits the word");
  assert.ok(hyphenIndex < capitalizationIndex, "hyphen correction must run before capitalization");
  assert.match(source, /applyRussianInnerQuoteNormalization/u);
  assert.match(source, /APPLYING_FLAG_STALE_MS = 2000/u);
  assert.match(source, /DOCUMENT_EDIT_TIMEOUT_MS = 1500/u);
  assert.match(source, /function clearStaleTypingCorrectionFlags\(/u);
  assert.match(source, /function withTimeout\(/u);
  assert.match(source, /function isTypingCorrectionFlagActive\(/u);
  const handlersSource = readSource("lib/typing-correction-handlers.js");
  const commaStart = handlersSource.indexOf("async function applyDoubleSpaceComma(");
  const commaEnd = handlersSource.indexOf("async function applyPunctuationSpacingCorrection(", commaStart);
  const commaBody = handlersSource.slice(commaStart, commaEnd > commaStart ? commaEnd : handlersSource.length);
  assert.match(commaBody, /isTypingCorrectionFlagActive\("doubleSpaceComma"\)/u);
  assert.doesNotMatch(commaBody, /isTypingCorrectionBusy\(/u);
  assert.match(commaBody, /clearVisibleInlineCompletion\(\)/u);
  assert.match(commaBody, /preserveCaretIfAhead:\s*true/u);
  assert.doesNotMatch(commaBody, /editor\.selection = new vscode\.Selection\(cursor, cursor\)/u);
  assert.match(source, /function resolveTypingCorrectionCursorAfterApply\(/u);
  assert.match(source, /preserveCaretIfAhead/u);
});

test("document decorations split transcript and problem application", () => {
  const source = readSource("lib/document-decorations.js");
  assert.match(source, /function applyTranscriptDecorationsForEditor\(/u);
  assert.match(source, /function applyProblemDecorationsForEditor\(/u);
  assert.match(source, /createProblemDecorationOptions\(/u);
  assert.match(source, /failed to apply transcript decorations/u);
  assert.match(source, /failed to apply problem decorations/u);
});

test("subtitle-autocomplete re-exports split subtitle modules", () => {
  for (const moduleName of [
    "subtitle-speaker-labels",
    "subtitle-word-timing",
    "subtitle-ghost-preview",
    "subtitle-line-context",
    "subtitle-chain-matching",
    "subtitle-blank-line",
    "subtitle-completion",
  ]) {
    assert.doesNotThrow(() => loadModule(path.join(libDir, `${moduleName}.js`)), moduleName);
  }

  const subtitleAutocomplete = loadModule(path.join(libDir, "subtitle-autocomplete.js"));
  assert.equal(typeof subtitleAutocomplete.configureSubtitleAutocomplete, "function");
  assert.equal(typeof subtitleAutocomplete.createSubtitleCompletion, "function");
  assert.equal(typeof subtitleAutocomplete.getSubtitleWordsNearTime, "function");
  assert.equal(typeof subtitleAutocomplete.withGhostPreview, "function");
  assert.equal(typeof subtitleAutocomplete.getCurrentWordPrefix, "function");
  assert.equal(subtitleAutocomplete.SUBTITLE_MAX_CONTEXT_WORDS, 64);
  assert.equal(subtitleAutocomplete.TYPEMATE_GHOST_TOTAL_MAX_CHARS, 96);
});

test("each extracted lib file is exported or used from extension", () => {
  const registrySource = readSource("lib/extension-module-registry.js");
  const bootstrapSource = readBootstrapSource();
  assert.match(readSource("extension.js"), /require\("\.\/lib\/extension-bootstrap"\)/u);
  assert.match(bootstrapSource, /require\("\.\/extension-module-registry"\)/u);
  for (const filePath of libFiles) {
    const baseName = path.basename(filePath, ".js");
    if (
      baseName === "extension-bootstrap" ||
      baseName === "extension-bootstrap-setup" ||
      baseName === "extension-module-registry" ||
      baseName === "extension-test-exports"
    ) {
      continue;
    }
    assert.match(
      registrySource,
      new RegExp(`"${baseName.replace(/-/g, "\\-")}"`),
      `${baseName}.js must be listed in extension module registry`,
    );
  }
});

test("line-start insert bridge stays in dedicated module", () => {
  const moduleSource = readSource("lib/line-start-insert.js");
  assert.match(moduleSource, /function normalizeLineStartInsertRequest\(/u);
  assert.match(moduleSource, /function isFreshLineStartInsertRequest\(/u);
  assert.match(moduleSource, /function startLineStartInsertRequestWatcher\(/u);
  assert.match(moduleSource, /LINE_START_INSERT_REQUEST_POLL_INTERVAL_MS = 400/u);
  assert.doesNotMatch(readSource("extension.js"), /function normalizeLineStartInsertRequest\(/u);
});

test("problem navigation re-exports split problem modules", () => {
  for (const moduleName of [
    "problem-navigation-shared",
    "problem-highlight",
    "problem-document-problems",
    "problem-status-bar",
  ]) {
    assert.doesNotThrow(() => loadModule(path.join(libDir, `${moduleName}.js`)), moduleName);
  }

  const statusBarSource = readSource("lib/problem-status-bar.js");
  assert.match(statusBarSource, /function updateProblemStatusBars\(/u);
  assert.match(statusBarSource, /function registerProblemStatusBars\(/u);
  const statusBar = loadModule(path.join(libDir, "problem-status-bar.js"));
  assert.equal(typeof statusBar.updateSageScanStatusBar, "function");
  assert.match(statusBar.formatSageScanTooltip({ active: true, scope: "paragraph" }), /по абзацам/u);
  assert.match(statusBar.formatSageScanTooltip({ active: true, scope: "sentence" }), /по предложениям/u);
  assert.match(statusBarSource, /command:\s*"typemate\.clearSageDocumentProblems"/u);
  assert.match(statusBarSource, /text:\s*"\$\(debug-restart\)"/u);
  assert.doesNotMatch(statusBarSource, /typeMateRescanStatusBar/u);
  assert.doesNotMatch(statusBarSource, /typeMateScanProgressStatusBar/u);

  const documentProblemsSource = readSource("lib/problem-document-problems.js");
  assert.match(documentProblemsSource, /function getDocumentProblems\(/u);

  const navigationSource = readSource("lib/problem-navigation.js");
  assert.match(navigationSource, /function navigateToNextProblem\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function updateProblemStatusBars\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function getDocumentProblems\(/u);
  assert.doesNotMatch(
    navigationSource,
    /setStatusBarMessage\([\s\S]*formatProblemStatusTitle/u,
  );

  const problemNavigation = loadModule(path.join(libDir, "problem-navigation.js"));
  assert.equal(typeof problemNavigation.updateProblemStatusBars, "function");
  assert.equal(typeof problemNavigation.navigateToNextProblem, "function");
  assert.equal(typeof problemNavigation.getDocumentProblems, "function");
});

test("a document skip persists across edits and reopening while another file keeps the same remarks", async () => {
  const { configureProblemNavigation, getNavigationConfig } = loadModule(path.join(libDir, "problem-navigation-shared.js"));
  const review = loadModule(path.join(libDir, "problem-review-state.js"));
  const { getDocumentProblems } = loadModule(path.join(libDir, "problem-document-problems.js"));
  const previous = getNavigationConfig();
  const values = new Map();
  const globalState = {
    get: (key) => values.get(key),
    async update(key, value) {
      values.set(key, value);
    },
  };
  const settings = { get: (key, fallback) => ["sageCorrectionEnabled", "russianSpellingEnabled", "paragraphPunctuationCheckEnabled"].includes(key) ? false : fallback };
  const makeDocument = (name, lines) => ({
    uri: { scheme: "file", toString: () => "file:///" + name },
    languageId: "plaintext",
    version: 1,
    lineCount: lines.length,
    lineAt: (line) => ({ text: lines[line] }),
    offsetAt: ({ line, character }) => lines.slice(0, line).reduce((length, text) => length + text.length + 1, 0) + character,
  });
  const words = ["Я я говорю.", "Она она отвечает.", "И я я слушаю."];
  const document = makeDocument("review.txt", words);
  configureProblemNavigation({ getExtensionContext: () => ({ globalState }) });
  try {
    const initial = getDocumentProblems(document, settings);
    assert.equal(initial.length, 3);
    const signature = review.problemReviewSignature(document, initial[0]);
    assert.equal(await review.setProblemSignatureHidden(document, signature, true), true);
    review.recordProblemSkipUndo(document, signature, document.offsetAt(initial[0].start), document.version);
    assert.equal(review.getProblemSkipUndo(document)?.signature, signature);
    assert.deepEqual(getDocumentProblems(document, settings).map((problem) => problem.fragment), [initial[1].fragment]);
    assert.equal(getDocumentProblems(makeDocument("another.txt", words), settings).length, 3);

    const offset = review.rememberProblemReviewPosition(document, initial[1].start);
    document.version += 1;
    review.trackProblemReviewEdit({ document, contentChanges: [{ rangeOffset: 0, rangeLength: 0, text: "Ещё " }] });
    assert.equal(review.getProblemSkipUndo(document), null);
    assert.equal(review.getLastProblemSkipSignature(document), signature);
    review.persistProblemReviewProgress(document);
    const reopened = makeDocument("review.txt", ["Ещё " + words[0], ...words.slice(1), "И я я пишу."]);
    assert.equal(review.getProblemReviewOffset(reopened), offset + "Ещё ".length);
    assert.equal(review.getLastProblemSkipSignature(reopened), signature);
    assert.deepEqual(getDocumentProblems(reopened, settings).map((problem) => problem.fragment), [initial[1].fragment]);
    assert.equal(await review.setProblemSignatureHidden(reopened, signature, false), true);
    assert.equal(getDocumentProblems(reopened, settings).length, 4);
  } finally {
    configureProblemNavigation(previous);
  }
});

test("review selects the displayed remark for typing, opens fixes only on request and wraps separately", async (t) => {
  const vscode = createMockVscode();
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const menus = [];
  vscode.CodeActionKind = { QuickFix: { value: "quickfix" } };
  vscode.CodeAction = class { constructor(title, kind) { Object.assign(this, { title, kind }); } };
  vscode.CancellationTokenSource = class {
    token = { isCancellationRequested: false };
    cancel() { this.token.isCancellationRequested = true; }
    dispose() {}
  };
  const commands = [];
  vscode.commands.executeCommand = async (...args) => { commands.push(args); };
  vscode.window.showQuickPick = (items, options, token) => new Promise((resolve) => {
    menus.push({ line: editor.selection.active.line, items, options, token, resolve });
  });
  vscode.Selection = class {
    constructor(start, end) {
      this.start = start;
      this.end = end;
      this.active = end;
      this.isEmpty = start.line === end.line && start.character === end.character;
    }
  };
  const lines = ["Я я здесь.", "Отдельная реплика.", "Мы мы дома."];
  const document = {
    languageId: "plaintext",
    uri: { scheme: "untitled", toString: () => "untitled:review-counter" },
    validatePosition: (position) => position,
    version: 1,
    lineCount: lines.length,
    lineAt: (line) => ({ text: lines[line] }),
    offsetAt: ({ line, character }) => line * 100 + character,
    positionAt: (offset) => new vscode.Position(Math.floor(offset / 100), offset % 100),
  };
  const caret = new vscode.Position(1, 0);
  let revealed;
  const editor = {
    document,
    selection: new vscode.Selection(caret, caret),
    get selections() { return [this.selection]; },
    revealRange: (range) => { revealed = range.start.line; },
  };
  vscode.window.activeTextEditor = editor;
  const settings = {
    get: (key, fallback) =>
      ["sageCorrectionEnabled", "russianSpellingEnabled", "paragraphPunctuationCheckEnabled"].includes(key)
        ? false : fallback,
  };
  vscode.workspace.getConfiguration = () => settings;
  const originalLoad = Module._load;
  const modulePath = path.join(libDir, "problem-navigation.js");
  const reviewModules = [
    "problem-navigation", "problem-navigation-shared", "problem-status-bar",
    "problem-review-state", "problem-document-problems", "problem-highlight",
  ].map((name) => require.resolve(path.join(libDir, name + ".js")));
  const cached = new Map(reviewModules.map((file) => [file, require.cache[file]]));
  try {
    Module._load = function loadWithVscode(request, parent, isMain) {
      return request === "vscode" ? vscode : originalLoad.call(this, request, parent, isMain);
    };
    for (const file of reviewModules) {
      delete require.cache[file];
    }
    const nav = require(modulePath);
    const state = require(path.join(libDir, "problem-navigation-shared.js"));
    const review = require(path.join(libDir, "problem-review-state.js"));
    const statusBar = require(path.join(libDir, "problem-status-bar.js"));
    review.rememberProblemReviewPosition(document, new vscode.Position(0, 0));
    const problems = nav.getNavigableDocumentProblems(document, editor, settings);
    assert.equal(statusBar.resolveProblemStatusDisplayProblem(problems, editor).start.line, 2);

    const eof = new vscode.Position(2, lines[2].length);
    editor.selection = new vscode.Selection(eof, eof);
    assert.equal(await nav.navigateToNextProblem(), true);
    assert.equal(revealed, 0);
    assert.equal(nav.getNavigableDocumentProblems(document, editor, settings).length, 2);
    state.clearProblemNavigationKey();

    const selected = problems[1];
    editor.selection = new vscode.Selection(selected.start, selected.end);
    assert.equal(await nav.navigateToNextProblem(), true);
    assert.equal(revealed, 2);
    assert.equal(nav.getNavigableDocumentProblems(document, editor, settings).length, 2);

    revealed = undefined;
    assert.equal(await nav.navigateToNextProblem(), true);
    assert.equal(revealed, 0);
    assert.equal(nav.getNavigableDocumentProblems(document, editor, settings).length, 2);
    assert.equal(await nav.navigateToNextProblem(), true);
    assert.equal(revealed, 2);

    t.mock.timers.tick(350);
    assert.deepEqual(menus, []);
    assert.deepEqual({ ...editor.selection.start }, { ...selected.start });
    assert.deepEqual({ ...editor.selection.end }, { ...selected.end });
    const explicit = nav.showCurrentProblemActions();
    assert.equal(menus.length, 1);
    const last = menus.pop();
    assert.equal(last.line, 2);
    assert.equal(last.options.ignoreFocusOut, false);
    assert.ok(last.items.some(({ command }) => command.command === "typemate.fixProblem"));
    assert.equal(last.token.isCancellationRequested, false);
    editor.visibleRanges = [{ contains: () => true }];
    revealed = undefined;
    nav.navigateToPrevProblem();
    t.mock.timers.tick(350);
    assert.equal(last.token.isCancellationRequested, true);
    last.resolve(last.items[0]);
    await explicit;
    assert.ok(commands.every(([command]) => command === "setContext"));
    assert.deepEqual(menus, []);
    assert.equal(editor.selection.isEmpty, false);
    assert.equal(revealed, undefined);
    await nav.navigateToNextProblem();
    editor.selection = new vscode.Selection(caret, caret);
    t.mock.timers.tick(350);
    assert.deepEqual(menus, []);
    await nav.navigateToNextProblem();
    document.version++;
    t.mock.timers.tick(350);
    assert.deepEqual(menus, []);
    editor.selection = new vscode.Selection(selected.start, selected.end);
    await nav.navigateToNextProblem();
    delete editor.visibleRanges;
    revealed = undefined;
    assert.equal(await nav.advanceProblemReview("displayed", {
      documentId: document.uri.toString(), version: document.version, problemKey: selected.key, skip: true,
    }), true);
    assert.equal(revealed, undefined);
    assert.equal(editor.selection.active.line, 2);
    assert.equal(nav.getNavigableDocumentProblems(document, editor, settings).length, 1);
    t.mock.timers.tick(350);
    assert.deepEqual(menus, []);

    assert.equal(await nav.navigateToNextProblem(), true);
    assert.equal(revealed, 0);
    assert.equal(nav.getNavigableDocumentProblems(document, editor, settings).length, 1);
  } finally {
    Module._load = originalLoad;
    for (const [file, module] of cached) {
      if (module) {
        require.cache[file] = module;
      } else {
        delete require.cache[file];
      }
    }
  }
});

test("typemate status bar stays in dedicated module", () => {
  const moduleSource = readSource("lib/typemate-status-bar.js");
  assert.match(moduleSource, /function registerTypeMateStatusBar\(/u);
  assert.match(moduleSource, /function updateTypeMateStatusBar\(/u);
  assert.match(moduleSource, /function handleOpenCurrentJobActions\(/u);
  assert.match(moduleSource, /showWorkbenchNavMenu/u);
  assert.match(moduleSource, /QuickPickItemKind\.Separator/u);
  assert.match(moduleSource, /workbench\.action\.openSettings/u);
  assert.match(moduleSource, /workbench\.profiles\.actions\.manageProfiles/u);
  assert.doesNotMatch(readSource("extension.js"), /function registerTypeMateStatusBar\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function updateTypeMateStatusBarAsync\(/u);
});

test("speaker paragraph plans stay in dedicated module", () => {
  const moduleSource = readSource("lib/speaker-paragraph.js");
  assert.match(moduleSource, /function findSpeakerParagraphSpan\(/u);
  assert.match(moduleSource, /function createClearSpeakerParagraphPlan\(/u);
  assert.match(moduleSource, /function createDeleteSpeakerParagraphPlan\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function findSpeakerParagraphSpan\(/u);

  const speakerParagraph = loadModule(path.join(libDir, "speaker-paragraph.js"));
  assert.equal(typeof speakerParagraph.createClearSpeakerParagraphPlan, "function");
  assert.equal(typeof speakerParagraph.createDeleteSpeakerParagraphPlan, "function");
});

test("participant names actions stay in dedicated module", () => {
  const moduleSource = readSource("lib/participant-names-actions.js");
  assert.match(moduleSource, /function readParticipantNames\(/u);
  assert.match(moduleSource, /function handleParticipantNamesActions\(/u);
  assert.match(moduleSource, /function reloadParticipantNames\(/u);
  assert.match(moduleSource, /function startParticipantNamesRefreshWatcher\(/u);
  assert.match(readActivateSource(), /startParticipantNamesRefreshWatcher\(context\)/u);
  assert.doesNotMatch(readSource("extension.js"), /function readParticipantNames\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function handleParticipantNamesActions\(/u);
  assert.match(readActivateSource(), /d\.registerTypeMateCommands\(context, d\.createTypeMateCommandHandlers\(\)\)/u);
  assert.doesNotMatch(readSource("extension.js"), /function createTypeMateCommandHandlers\(/u);
});

test("extension wiring stays in dedicated module", () => {
  const moduleSource = readSource("lib/extension-wiring.js");
  assert.match(moduleSource, /function wireHotstringHintUi\(/u);
  assert.match(moduleSource, /function wireVlcSubtitleContext\(/u);
  assert.match(moduleSource, /function wireInlineCompletionProvider\(/u);
  assert.match(moduleSource, /function scheduleDocumentDecorationsStartupRetries\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function wireHotstringHintUi\(/u);
  assert.match(readBootstrapWiringSource(), /configureExtensionWiring\(/u);
});

test("inline completion provider uses the native VS Code inline renderer", () => {
  const moduleSource = readSource("lib/inline-completion-provider.js");
  assert.match(moduleSource, /function registerTypeMateInlineCompletionProvider\(context\)/u);
  assert.match(moduleSource, /vscode\.languages\.registerInlineCompletionItemProvider/u);
  assert.doesNotMatch(moduleSource, /createTextEditorDecorationType/u);
  assert.doesNotMatch(moduleSource, /setDecorations\(/u);
});

test("extension command handlers stay in dedicated module", () => {
  const moduleSource = readSource("lib/extension-command-handlers.js");
  assert.match(moduleSource, /function createTypeMateCommandHandlers\(/u);
  assert.match(moduleSource, /function configureExtensionCommandHandlers\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function createTypeMateCommandHandlers\(/u);
  assert.match(readBootstrapWiringSource(), /configureExtensionActivate\(/u);
  assert.match(readActivateSource(), /d\.configureExtensionCommandHandlers\(/u);
});

test("extension commands stay in dedicated module", () => {
  const moduleSource = readSource("lib/extension-commands.js");
  assert.match(moduleSource, /function buildTypeMateCommandRegistrations\(/u);
  assert.match(moduleSource, /function registerTypeMateCommands\(/u);
  assert.match(moduleSource, /typemate\.clearSpeakerParagraph/u);
  assert.match(moduleSource, /typemate\.deleteSpeakerParagraph/u);
  assert.doesNotMatch(readSource("extension.js"), /TYPEMATE_COMMAND_REGISTRATIONS/u);
  assert.doesNotMatch(readSource("extension.js"), /function registerTypeMateCommands\(/u);

  const extensionCommands = loadModule(path.join(libDir, "extension-commands.js"));
  const registrations = extensionCommands.buildTypeMateCommandRegistrations({
    MODERATOR_LABEL: "M",
    RESPONDENT_LABEL: "R",
    INTERVIEWER_LABEL: "I",
    handleSpeakerRole: () => {},
    reloadParticipantNames: () => {},
    refreshDocumentDecorations: () => {},
    handleOpenCurrentJobActions: () => {},
    handleParticipantNamesActions: () => {},
    openParticipantNamesFile: () => {},
    importParticipantNames: () => {},
    exportParticipantNames: () => {},
    resetParticipantNames: () => {},
    handleClearSpeakerParagraph: () => {},
    handleDeleteSpeakerParagraph: () => {},
    queueAcceptPreferredInlineCompletion: () => {},
    queueAcceptInlineCompletionWithComma: () => {},
    queueAcceptSkippedWordInlineCompletion: () => {},
    navigateToNextProblem: () => {},
    navigateToPrevProblem: () => {},
    selectDisplayProblem: () => {},
    showProblemStatusMenu: () => {},
    fixCurrentProblem: () => {},
    fixProblem: () => {},
    addWordToDictionary: () => {},
    openAcceptedWordsFile: () => {},
    rescanCurrentDocument: () => {},
    clearCurrentSageProblems: () => {},
    dismissCurrentProblem: () => {},
    dismissProblem: () => {},
    restoreDismissedProblemsForActiveDocument: () => {},
    showWorkbenchNavMenu: () => {},
    handleVlcTimecodeLink: () => {},
    handleSeekVlcToSelection: () => {},
    handleParticipantDigit: () => {},
  });
  assert.ok(registrations.some((entry) => entry.command === "typemate.gotoNextProblem"));
  assert.ok(registrations.some((entry) => entry.command === "typemate.showProblemStatusMenu"));
  assert.ok(registrations.some((entry) => entry.command === "typemate.clearSpeakerParagraph"));
  assert.ok(registrations.some((entry) => entry.command === "typemate.addWordToDictionary"));
  assert.ok(registrations.some((entry) => entry.command === "typemate.rescanCurrentDocument"));
  assert.ok(registrations.some((entry) => entry.command === "typemate.clearSageDocumentProblems"));
  assert.ok(registrations.some((entry) => entry.command === "typemate.seekVlcToSelection"));
  const commandIds = registrations.map((entry) => entry.command);
  assert.equal(commandIds.length, new Set(commandIds).size, "command registrations must be unique");
});

test("Ctrl+Backspace dispatches to the configured speaker draft handler", async () => {
  const { configureExtensionCommandHandlers, createTypeMateCommandHandlers } =
    loadModule(path.join(libDir, "extension-command-handlers.js"));
  const { buildTypeMateCommandRegistrations } = loadModule(path.join(libDir, "extension-commands.js"));
  const binding = JSON.parse(readSource("package.json")).contributes.keybindings
    .find(({ key }) => key === "ctrl+backspace");
  const applied = Symbol("draft edited");
  configureExtensionCommandHandlers({ handleSpeakerDraftBackspace: async () => applied });

  const registration = buildTypeMateCommandRegistrations(createTypeMateCommandHandlers())
    .find(({ command }) => command === binding.command);
  assert.ok(registration);
  assert.equal(await registration.handler(), applied);
});

test("Ctrl+Backspace clears a reopened speaker label and keeps the line", async () => {
  const vscode = createMockVscode();
  vscode.Position.prototype.isEqual = function (other) {
    return this.line === other.line && this.character === other.character;
  };
  const lines = ["Алексей: Предыдущая реплика.", "Ибрагим: \u00a0 ", "Марина: Следующая реплика."];
  const caret = new vscode.Position(1, "Ибрагим:".length);
  const calls = [];
  let undoOptions;
  const editor = {
    document: { languageId: "plaintext", uri: { scheme: "file" }, lineAt: (line) => ({ text: lines[line] }) },
    selection: { active: caret, isEmpty: true },
    get selections() { return [this.selection]; },
    async edit(callback, options) {
      undoOptions = options;
      callback({ delete({ start, end }) {
        assert.equal(start.line, end.line);
        lines[start.line] = lines[start.line].slice(0, start.character) + lines[end.line].slice(end.character);
      } });
      return true;
    },
    revealRange() {},
  };
  vscode.window.activeTextEditor = editor;
  vscode.commands.executeCommand = (...args) => calls.push(args);
  const disposable = () => ({ dispose() {} });
  vscode.workspace.onDidChangeTextDocument = disposable;
  vscode.workspace.onDidChangeConfiguration = disposable;
  vscode.window.onDidChangeWindowState = disposable;
  vscode.window.onDidChangeTextEditorSelection = disposable;
  vscode.window.onDidChangeActiveTextEditor = disposable;

  const originalLoad = Module._load;
  let handlers;
  try {
    Module._load = (name, ...args) => name === "vscode" ? vscode : originalLoad.call(Module, name, ...args);
    const modulePath = path.join(libDir, "speaker-paragraph-handlers.js");
    delete require.cache[require.resolve(path.join(libDir, "transcript-view-state.js"))];
    delete require.cache[require.resolve(modulePath)];
    handlers = require(modulePath);
  } finally {
    Module._load = originalLoad;
  }
  handlers.configureSpeakerParagraphHandlers({ readParticipantNames: () => ["Ибрагим"] });
  handlers.registerSpeakerDraftBackspace({ subscriptions: [] });
  assert.deepEqual(calls, [["setContext", "typemate.speakerDraftBackspace", true]]);
  await handlers.handleSpeakerDraftBackspace();
  assert.deepEqual(lines, ["Алексей: Предыдущая реплика.", "", "Марина: Следующая реплика."]);
  assert.deepEqual(editor.selection.active, new vscode.Position(1, 0));
  assert.deepEqual(undoOptions, { undoStopBefore: true, undoStopAfter: true });

  for (const otherLine of ["Примечание: ", "Ибрагим: Реплика уже записана.", "Алексей: Первое."]) {
    lines[1] = otherLine;
    editor.selection = { isEmpty: true, active: new vscode.Position(1, otherLine.length) };
    await handlers.handleSpeakerDraftBackspace();
    assert.deepEqual(calls.at(-1), ["deleteWordLeft"]);
    assert.equal(lines[1], otherLine);
  }
});

test("editor event handlers stay in dedicated module", () => {
  const moduleSource = readSource("lib/editor-event-handlers.js");
  assert.match(moduleSource, /const vscode = require\("vscode"\)/u);
  assert.match(moduleSource, /function registerEditorEventHandlers\(/u);
  assert.match(moduleSource, /function handleDocumentChange\(/u);
  assert.match(moduleSource, /function handleWillSaveDocument\(/u);
  assert.match(moduleSource, /function handleConfigurationChange\(/u);
  assert.match(moduleSource, /onDidChangeWindowState/u);
  assert.match(moduleSource, /onWillSaveTextDocument/u);
  assert.match(moduleSource, /buildStableSaveNormalizationTextEdits/u);
  assert.match(moduleSource, /normalizeSentenceInitialCapitalizationInText/u);
  assert.match(moduleSource, /refreshRussianKeyboardLayoutCache/u);
  assert.match(readActivateSource(), /refreshRussianKeyboardLayoutCache:\s*d\.refreshRussianKeyboardLayoutCache/u);
  assert.match(readActivateSource(), /shouldNormalizeCapitalizationOnSave/u);
  assert.match(readActivateSource(), /readParticipantNames:\s*d\.readParticipantNames/u);
  assert.doesNotMatch(readSource("extension.js"), /function handleDocumentChange\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function handleConfigurationChange\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function registerEditorEventHandlers\(/u);
});

test("centered layout startup stays in dedicated module", () => {
  const moduleSource = readSource("lib/centered-layout.js");
  assert.match(moduleSource, /function scheduleCenteredLayoutOnStartup\(/u);
  assert.match(moduleSource, /function shouldRequestCenteredLayoutOnStartup\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function scheduleCenteredLayoutOnStartup\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function shouldRequestCenteredLayoutOnStartup\(/u);
});

test("typemate app lifecycle stays in dedicated module", () => {
  const moduleSource = readSource("lib/typemate-app-lifecycle.js");
  assert.match(moduleSource, /function isTypeMateAppRunning\(/u);
  assert.match(moduleSource, /function findTypeMateLaunchCommand\(/u);
  assert.match(moduleSource, /function stopTypeMateApp\(/u);
  assert.match(moduleSource, /function shouldHideTypeMateAuxiliaryStatus\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function isTypeMateAppRunning\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function findTypeMateLaunchCommand\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function shouldHideTypeMateAuxiliaryStatus\(/u);
});

test("speaker sidecars cache stays in dedicated module", () => {
  const moduleSource = readSource("lib/speaker-sidecars.js");
  assert.match(moduleSource, /function readSpeakerSidecarsForJob\(/u);
  assert.match(moduleSource, /function speakerLabelFromJobSidecars\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function readSpeakerSidecarsForJob\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function speakerLabelFromJobSidecars\(/u);
  assert.match(readActivateSource(), /d\.configureSpeakerSidecars\(/u);
});

test("hyphen disk resources stay in dedicated module", () => {
  const moduleSource = readSource("lib/hyphen-resources.js");
  assert.match(moduleSource, /function readHyphenSuffixRulesFromDisk\(/u);
  assert.match(moduleSource, /function readHyphenEngine\(/u);
  assert.match(moduleSource, /HYPHEN_RESOURCE_STAT_TTL_MS = 5000/u);
  assert.match(moduleSource, /function hyphenCacheIsFresh\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function readHyphenSuffixRulesFromDisk\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function readHyphenEngine\(/u);
  assert.match(readActivateSource(), /d\.configureHyphenResources\(/u);
});

test("extension context stays in dedicated module", () => {
  const moduleSource = readSource("lib/extension-context.js");
  assert.match(moduleSource, /function updateActiveLineStartContext\(/u);
  assert.match(moduleSource, /function updateExtensionContexts\(/u);
  assert.match(
    moduleSource,
    /if \(!force && lastActiveLineStartContext === isLineStart\)[\s\S]*?executeCommand\("setContext", "typemate\.activeLineStart"/u,
  );
  assert.doesNotMatch(
    moduleSource,
    /if \(lastActiveLineStartContext === isLineStart\)\{\s*return;\s*\}/u,
  );
  assert.doesNotMatch(readSource("extension.js"), /function updateActiveLineStartContext\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function updateExtensionContexts\(/u);
  assert.match(readActivateSource(), /d\.clearLeftoverPostUndoHotstringSignal\(\)/u);
  assert.match(
    readSource("lib/inline-completion-ipc.js"),
    /function clearLeftoverPostUndoHotstringSignal\([\s\S]*?fs\.existsSync\(signalPath\)[\s\S]*?fs\.unlinkSync\(signalPath\)/u,
  );
  assert.doesNotMatch(
    readSource("lib/inline-completion-ipc.js"),
    /publishPostUndoHotstringSignalSoon|shouldClearPostUndoHotstringSignalOnSelection/u,
  );
  assert.doesNotMatch(
    readSource("lib/editor-event-handlers.js"),
    /publishPostUndoHotstringSignalSoon|clearPostUndoHotstringSignal/u,
  );
});

test("participant name completion stays in dedicated module", () => {
  const moduleSource = readSource("lib/participant-name-completion.js");
  assert.match(moduleSource, /function createParticipantNameCompletion\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function createParticipantNameCompletion\(/u);

  const participantNameCompletion = loadModule(path.join(libDir, "participant-name-completion.js"));
  const settings = { get: (key, fallback) => key === "participantDictionaryAutocompleteEnabled" ? true : fallback };
  const completion = participantNameCompletion.createParticipantNameCompletion("М", ["Малика"], settings);
  assert.equal(completion.insertText, "алика ");
  assert.equal(participantNameCompletion.createParticipantNameCompletion("Ма", ["Малика"], settings).insertText, "");
});

test("line start utils stay in dedicated module", () => {
  const moduleSource = readSource("lib/line-start-utils.js");
  assert.match(moduleSource, /function isAtExpandableLineStart\(/u);
  assert.match(moduleSource, /function createLineStartReplacementPlan\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function isAtExpandableLineStart\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function createLineStartReplacementPlan\(/u);
});

test("capitalization correction re-exports split plan builder modules", () => {
  for (const moduleName of [
    "capitalization-text-utils",
    "capitalization-word-rules",
    "capitalization-plan-builders",
  ]) {
    assert.doesNotThrow(() => loadModule(path.join(libDir, `${moduleName}.js`)), moduleName);
  }

  const planBuildersSource = readSource("lib/capitalization-plan-builders.js");
  assert.match(planBuildersSource, /function createBoundaryCapitalizationCorrectionPlan\(/u);
  assert.match(planBuildersSource, /function createTwoInitialCapsCorrectionPlan\(/u);

  const wordRulesSource = readSource("lib/capitalization-word-rules.js");
  assert.match(wordRulesSource, /function correctKnownNameCapitalization\(/u);

  const capitalizationCorrection = loadModule(path.join(libDir, "capitalization-correction.js"));
  assert.equal(typeof capitalizationCorrection.createCapitalizationCorrectionPlan, "function");
  assert.equal(typeof capitalizationCorrection.createCapitalizationExceptionMap, "function");
  assert.ok(Array.isArray(capitalizationCorrection.DEFAULT_CAPITALIZATION_EXCEPTIONS));
});

test("capitalization suppressions stay in dedicated module", () => {
  const moduleSource = readSource("lib/capitalization-suppressions.js");
  assert.match(moduleSource, /function isCapitalizationCorrectionSuppressed\(/u);
  assert.match(moduleSource, /function clearCapitalizationCorrectionSuppressions\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function isCapitalizationCorrectionSuppressed\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function clearCapitalizationCorrectionSuppressions\(/u);
});

test("typing correction handlers wire readParticipantNames from extension activate", () => {
  const handlersSource = readSource("lib/typing-correction-handlers.js");
  assert.doesNotMatch(handlersSource, /require\("\.\/participant-names"\)/u);
  assert.match(handlersSource, /handlersConfig\.readParticipantNames\(\)/u);
  assert.match(readBootstrapWiringSource(), /configureExtensionActivate\([\s\S]*readParticipantNames/u);
  assert.match(readActivateSource(), /d\.configureTypingCorrectionHandlers\([\s\S]*readParticipantNames/u);
});

test("typing correction handlers stay in dedicated module", () => {
  const moduleSource = readSource("lib/typing-correction-handlers.js");
  assert.match(moduleSource, /function applyHotstringExpansion\(/u);
  assert.match(moduleSource, /function applyPunctuationSpacingCorrection\(/u);
  assert.match(moduleSource, /function applyDoubleSpaceComma\(/u);
  assert.match(moduleSource, /function createTypingCorrectionHandlerMap\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function applyHotstringExpansion\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function applyDoubleSpaceComma\(/u);
  assert.match(readActivateSource(), /d\.configureTypingCorrectionHandlers\(/u);
});

test("hyphen correction plan stays in dedicated module", () => {
  const moduleSource = readSource("lib/hyphen-correction.js");
  assert.match(moduleSource, /function createHyphenCorrectionPlan\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function createHyphenCorrectionPlan\(/u);
});

test("line start actions stay in dedicated module", () => {
  const moduleSource = readSource("lib/line-start-actions.js");
  assert.match(moduleSource, /function replaceLineStartWithText\(/u);
  assert.match(moduleSource, /function handleParticipantDigit\(/u);
  assert.match(moduleSource, /function handleSpeakerRole\(/u);
  assert.match(moduleSource, /actionsConfig\.readParticipantNames\(\)/u);
  assert.doesNotMatch(readSource("extension.js"), /function replaceLineStartWithText\(/u);
});

test("speaker paragraph handlers stay in dedicated module", () => {
  const moduleSource = readSource("lib/speaker-paragraph-handlers.js");
  assert.match(moduleSource, /function handleClearSpeakerParagraph\(/u);
  assert.match(moduleSource, /function handleDeleteSpeakerParagraph\(/u);
  assert.match(moduleSource, /handlersConfig\.readParticipantNames\(\)/u);
  assert.doesNotMatch(readSource("extension.js"), /function handleClearSpeakerParagraph\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function applySpeakerParagraphEdit\(/u);
});

test("inline completion actions stay in dedicated module", () => {
  const moduleSource = readSource("lib/inline-completion-actions.js");
  assert.match(moduleSource, /function queueAcceptPreferredInlineCompletion\(/u);
  assert.match(moduleSource, /function queueAcceptSkippedWordInlineCompletion\(/u);
  assert.match(moduleSource, /function handleAcceptPreferredInlineCompletion\(/u);
  assert.match(moduleSource, /function handleAcceptSkippedWordInlineCompletion\(/u);
  assert.match(moduleSource, /function resolveSkippedWordInlineCompletion\(/u);
  assert.match(moduleSource, /function removeTrailingTabCharacter\(/u);
  assert.match(moduleSource, /function insertInlineCompletionText\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function queueAcceptPreferredInlineCompletion\(/u);
  assert.doesNotMatch(readSource("extension.js"), /function handleAcceptPreferredInlineCompletion\(/u);
  assert.match(readBootstrapWiringSource(), /configureExtensionActivate\(/u);
  assert.match(readActivateSource(), /d\.configureInlineCompletionActions\(/u);
  assert.match(readActivateSource(), /d\.configureEditorCommandRequest\(/u);
  assert.match(readActivateSource(), /d\.startEditorCommandRequestWatcher\(context\)/u);
});

test("closing TypeMate signals the installed app and waits for the published process to exit", {
  skip: process.platform !== "win32",
}, async (t) => {
  const app = loadModule(path.join(libDir, "typemate-app-lifecycle.js"));
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "TypeMate lifecycle "));
  const original = process.env.APPDATA;
  process.env.APPDATA = root;
  t.after(() => {
    process.env.APPDATA = original;
    fs.rmSync(root, { recursive: true, force: true });
  });
  const executable = path.join(root, "TypeMate.exe");
  fs.writeFileSync(executable, "");
  fs.mkdirSync(path.join(root, "TypeMate"));
  fs.writeFileSync(path.join(root, "TypeMate", "state.json"), JSON.stringify({
    processId: 238, executablePath: executable,
  }));
  let running = true;
  t.mock.method(process, "kill", (pid, signal) => {
    assert.equal(pid, 238);
    assert.equal(signal, 0);
    if (!running) throw Object.assign(new Error("exited"), { code: "ESRCH" });
  });
  const sent = t.mock.method(require("node:child_process"), "execFile", (file, args, options, callback) => {
    assert.equal(file, executable);
    assert.deepEqual(args, ["--shutdown"]);
    callback(null);
    setImmediate(() => { running = false; });
  });
  assert.equal(await app.stopTypeMateApp(), true);
  assert.equal(running, false);
  assert.equal(await app.stopTypeMateApp(), false);
  assert.equal(sent.mock.callCount(), 1);
});
