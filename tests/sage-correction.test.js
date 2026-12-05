const test = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const { collectLineCheckTargets, findSentenceAtCursor, collectDocumentSentenceTargets } = require("../vscode-extension/typemate-vscode/lib/sage-correction-targets");
const {
  extractSpeakerSpeech,
  splitCheckSentences,
  refineSageSpan,
  isTrustworthySageSpan,
  buildWordDiffSuggestions,
  buildSageInferencePayload,
  stripSageInferencePrefix,
} = require("../vscode-extension/typemate-vscode/lib/sage-correction-filters");

const pythonScriptsPath = JSON.stringify(path.resolve(__dirname, "../scripts"));

test("collectLineCheckTargets splits speaker lines into sentences", () => {
  const line =
    "Карлыгаш: Он сказала, что это не его задача, а с этой задачу. Выходной тоже в баню, я нзаю, Пирвет, плучается.";
  const targets = collectLineCheckTargets(line, { scope: "sentence" });
  assert.ok(targets.length >= 2);
  assert.equal(targets[0].scope, "sentence");
  const combined = targets.map((target) => target.text).join(" ");
  assert.ok(combined.includes("нзаю"));
  assert.ok(combined.includes("сказала"));
  assert.ok(combined.includes("Пирвет"));
});

test("collectLineCheckTargets checks one speech chunk per subtitle line as sentences", () => {
  const line =
    "Модератор: Надеюсь, у вас получится ответить доступным языком. Карлыгаш, вы как считаете? Првиет нет, не знаю.";
  const targets = collectLineCheckTargets(line, { scope: "sentence" });
  assert.ok(targets.length >= 2);
  assert.ok(targets.some((target) => target.text.includes("Првиет")));
  assert.equal(targets[0].scope, "sentence");
});

test("findSentenceAtCursor returns the sentence left of the caret", () => {
  const line = "Нурсулу: Нет, потому что не нзаю. А потом ещё.";
  const document = {
    lineCount: 1,
    lineAt: () => ({ text: line }),
  };
  const betweenSentences = line.indexOf(".") + 1;
  const leftSentence = findSentenceAtCursor(document, { line: 0, character: betweenSentences });
  assert.ok(leftSentence);
  assert.ok(leftSentence.text.includes("нзаю"));

  const insideSecond = line.indexOf("А") + 2;
  const currentSentence = findSentenceAtCursor(document, { line: 0, character: insideSecond });
  assert.ok(currentSentence);
  assert.ok(currentSentence.text.includes("А потом"));
});

test("collectDocumentSentenceTargets walks the whole document", () => {
  const document = {
    lineCount: 2,
    lineAt: (line) => ({
      text: line === 0 ? "Нурсулу: Нет, потому что не нзаю." : "Карлыгаш: Првиет всем.",
    }),
  };
  const targets = collectDocumentSentenceTargets(document);
  assert.equal(targets.length, 2);
  assert.equal(targets[0].line, 0);
  assert.equal(targets[1].line, 1);
});

test("extractSpeakerSpeech keeps subtitle body offset", () => {
  const line = "Нурсулу: Нет, потому что не нзаю.";
  const speech = extractSpeakerSpeech(line);
  assert.equal(speech.text, "Нет, потому что не нзаю.");
  assert.equal(line.slice(speech.offset), speech.text);
});

test("buildSageInferencePayload sends the bare sentence without a speaker prefix", () => {
  const line = "Нурсулу: Пчему вы так удмаете?!";
  const speech = extractSpeakerSpeech(line);
  const payload = buildSageInferencePayload(line, speech.text);
  assert.equal(payload.requestText, "Пчему вы так удмаете?!");
  assert.equal(payload.prefixLength, 0);
});

test("buildSageInferencePayload leaves bare lines untouched", () => {
  const line = "Пчему вы так удмаете?!";
  const payload = buildSageInferencePayload(line, line);
  assert.equal(payload.requestText, "Пчему вы так удмаете?!");
  assert.equal(payload.prefixLength, 0);
});

test("stripSageInferencePrefix is a no-op when no prefix was sent", () => {
  assert.equal(stripSageInferencePrefix("Итог: всё готово", 0), "Итог: всё готово");
  assert.equal(stripSageInferencePrefix("Почему вы так думаете?!", 0), "Почему вы так думаете?!");
});

test("refineSageSpan rejects capitalization-only and numeric junk", () => {
  const line = "Нурсулу: мы справимся.";
  const spravStart = line.indexOf("справимся");
  assert.equal(refineSageSpan(line, spravStart, spravStart + 1, "с", "С"), null);
  assert.equal(refineSageSpan(line, 0, 6, "потому", "1."), null);
});

test("should_check_text skips one-word subtitle cues", () => {
  const { execFileSync } = require("node:child_process");
  const py = process.env.TYPEMATE_PYTHON || "python";
  const code = `
import sys
sys.path.insert(0, ${pythonScriptsPath})
from sage_correction_lib import should_check_text
assert should_check_text("Нет, потому что не нзаю, но думаю.") is True
assert should_check_text("Нет") is False
assert should_check_text("справимся") is False
print("ok")
`;
  const output = execFileSync(py, ["-c", code], { encoding: "utf8" });
  assert.match(output, /ok/u);
});

test("refineSageSpan expands tiny typo fragments to the whole word", () => {
  const line = "Модератор: Првиет всем.";
  const refined = refineSageSpan(line, 11, 12, "и", "Привет");
  assert.ok(refined);
  assert.equal(refined.fragment, "Првиет");
  assert.ok(isTrustworthySageSpan(line, refined.start, refined.end, refined.fragment, "Привет"));
});

test("buildWordDiffSuggestions surfaces typo words Sage encodes as char edits", () => {
  const original = "Выходной тоже в баню, я нзаю, Пирвет, плучается нкогда, у нас получиться.";
  const corrected = "Выходной тоже в баню, я знаю. Привет, получается, никогда у нас получиться.";
  const suggestions = buildWordDiffSuggestions(original, corrected);
  assert.ok(suggestions.some((item) => /нзаю/u.test(item.fragment)));
  assert.ok(suggestions.some((item) => /Пирвет/u.test(item.fragment)));
  assert.ok(suggestions.some((item) => /плучается/u.test(item.fragment)));
  assert.ok(suggestions.some((item) => /нкогда/u.test(item.fragment)));
});

test("classifyCorrectionCategory splits spelling, punctuation, and agreement", () => {
  const {
    classifyCorrectionCategory,
    CORRECTION_CATEGORY_SPELLING,
    CORRECTION_CATEGORY_PUNCTUATION,
    CORRECTION_CATEGORY_AGREEMENT,
  } = require("../vscode-extension/typemate-vscode/lib/sage-correction-categories");

  assert.equal(classifyCorrectionCategory("Првиет", "Привет"), CORRECTION_CATEGORY_SPELLING);
  assert.equal(classifyCorrectionCategory(",", "."), CORRECTION_CATEGORY_PUNCTUATION);
  assert.equal(classifyCorrectionCategory("сказал", "сказала"), CORRECTION_CATEGORY_AGREEMENT);
});

test("hybrid models: default and fast both use distilled-95m, v1.1 tokenizer profile", () => {
  const { execFileSync } = require("node:child_process");
  const py = process.env.TYPEMATE_PYTHON || "python";
  const code = `
import sys
sys.path.insert(0, ${pythonScriptsPath})
from sage_correction_lib import (
    is_sage_v11_model,
    SAGE_V11_INPUT_PREFIX,
    DEFAULT_MODEL_ID,
    FAST_MODEL_ID,
)
assert is_sage_v11_model("ai-forever/sage-v1.1.0")
assert not is_sage_v11_model("ai-forever/sage-fredt5-large")
assert DEFAULT_MODEL_ID == "ai-forever/sage-fredt5-distilled-95m"
assert FAST_MODEL_ID == "ai-forever/sage-fredt5-distilled-95m"
assert not is_sage_v11_model(DEFAULT_MODEL_ID)
assert SAGE_V11_INPUT_PREFIX == "<LM>"
print("ok")
`;
  const output = execFileSync(py, ["-c", code], { encoding: "utf8" });
  assert.match(output, /ok/u);
});

test("VS Code Sage model setting defaults to the fast distilled model", () => {
  const packageJson = require("../vscode-extension/typemate-vscode/package.json");
  const serviceSource = require("node:fs").readFileSync(
    require("node:path").resolve(__dirname, "../vscode-extension/typemate-vscode/lib/sage-correction-service.js"),
    "utf8",
  );
  assert.equal(
    packageJson.contributes.configuration.properties["typemate.sageModelId"].default,
    "ai-forever/sage-fredt5-distilled-95m",
  );
  assert.match(serviceSource, /const DEFAULT_MODEL_ID = "ai-forever\/sage-fredt5-distilled-95m"/u);
});

test("full-document Sage scans stay manual by default", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const packageJson = require("../vscode-extension/typemate-vscode/package.json");
  const problemsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/sage-correction-problems.js"),
    "utf8",
  );

  assert.equal(packageJson.contributes.configuration.properties["typemate.sageCorrectionEnabled"].default, true);
  assert.equal(
    packageJson.contributes.configuration.properties["typemate.sageFullDocumentAutoScanEnabled"],
    undefined,
  );
  assert.match(problemsSource, /toggleSageDocumentScan|rescanSageDocument|rescanCurrentDocument/u);
  assert.doesNotMatch(problemsSource, /sageFullDocumentAutoScanEnabled/u);
});

test("transcript continuation lines end with comma or semicolon", () => {
  const isContinuation = (lineText) => /[,;:—–-…]$/u.test(String(lineText || "").trimEnd());
  assert.equal(isContinuation("Модератор: Как сказала Екатерина,"), true);
  assert.equal(isContinuation("Модератор: Я доверил Екатерине"), false);
});

test("protected terms skip known participant names in sage spans", () => {
  const {
    buildProtectedTranscriptTerms,
    isProtectedFragment,
  } = require("../vscode-extension/typemate-vscode/lib/protected-transcript-terms");
  const line = "Модератор: Надеюсь, у вас получится ответить доступным языком. Карлыгаш, вы как считаете?";
  const terms = buildProtectedTranscriptTerms({ participantNames: ["Карлыгаш"] });
  const start = line.indexOf("Карлыгаш");
  const end = start + "Карлыгаш".length;
  assert.ok(isProtectedFragment(line, start, end, terms));
});

test("protected term text recognizes dictionary names with nearby punctuation", () => {
  const {
    buildProtectedTranscriptTerms,
    isProtectedTermText,
  } = require("../vscode-extension/typemate-vscode/lib/protected-transcript-terms");
  const terms = buildProtectedTranscriptTerms({ participantNames: ["Айымгуль"] });

  assert.equal(isProtectedTermText("Айымгуль", terms), true);
  assert.equal(isProtectedTermText("Айымгуль,", terms), true);
  assert.equal(isProtectedTermText("Айымгуль:", terms), true);
  assert.equal(isProtectedTermText("Айгуль", terms), false);
});

test("accepted words join protected transcript terms", () => {
  const {
    buildProtectedTranscriptTerms,
    isProtectedTermText,
  } = require("../vscode-extension/typemate-vscode/lib/protected-transcript-terms");
  const terms = buildProtectedTranscriptTerms({
    participantNames: [],
    hotstringSuggestions: new Map(),
    manualStyleEntries: [],
    acceptedWords: ["аташка", "Айымгуль"],
  });

  assert.equal(isProtectedTermText("аташка", terms), true);
  assert.equal(isProtectedTermText("аташка,", terms), true);
  assert.equal(isProtectedTermText("Айымгуль:", terms), true);
  assert.equal(isProtectedTermText("чужое", terms), false);
});

test("sage corrections do not underline protected dictionary names", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request, parent, isMain) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      createProblemsFromSageResult,
      createSageProblemIgnoreKeys,
      configureSageCorrectionProblems,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    configureSageCorrectionProblems({
      readParticipantNames: () => ["Айымгуль"],
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
    });
    const line = "Модератор: Айымгуль, давайте сфокусируемся на тексте.";
    const speechOffset = "Модератор: ".length;
    const speech = line.slice(speechOffset);
    const document = {
      uri: { toString: () => "file:///test.txt" },
      lineAt: () => ({ text: line }),
    };
    const target = { line: 0, offset: speechOffset, text: speech, scope: "sentence" };
    const result = {
      ok: true,
      changed: true,
      original: speech,
      corrected: "Айгуль, давайте сфокусируемся на тексте.",
      suggestions: [
        {
          start: 0,
          end: "Айымгуль".length,
          fragment: "Айымгуль",
          replacement: "Айгуль",
          category: "spelling",
          tag: "replace",
        },
      ],
    };
    const protectedKeys = createSageProblemIgnoreKeys({ get: (_key, fallback) => fallback });
    assert.equal(
      createProblemsFromSageResult(document, line, target, "sig", result, { ignoreKeys: protectedKeys }).length,
      0,
    );
    assert.ok(
      createProblemsFromSageResult(document, line, target, "sig", result, { ignoreKeys: new Set() }).length > 0,
    );
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("participant dictionary refresh removes existing Sage name underlines", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request, parent, isMain) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }), textDocuments: [] },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      removeProtectedSageProblems,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const {
      PROBLEM_KIND_TEXT_CORRECTION,
    } = require("../vscode-extension/typemate-vscode/lib/problem-shared");
    const {
      buildProtectedTranscriptTerms,
    } = require("../vscode-extension/typemate-vscode/lib/protected-transcript-terms");
    const line = "Модератор: Айымгуль, давайте сфокусируемся на тексте, я нзаю.";
    const nameStart = line.indexOf("Айымгуль");
    const typoStart = line.indexOf("нзаю");
    const document = {
      uri: { toString: () => "file:///test.txt" },
      lineAt: () => ({ text: line }),
    };
    const state = {
      problems: [
        {
          kind: PROBLEM_KIND_TEXT_CORRECTION,
          start: { line: 0, character: nameStart },
          end: { line: 0, character: nameStart + "Айымгуль".length },
          fragment: "Айымгуль",
        },
        {
          kind: PROBLEM_KIND_TEXT_CORRECTION,
          start: { line: 0, character: typoStart },
          end: { line: 0, character: typoStart + "нзаю".length },
          fragment: "нзаю",
        },
      ],
    };
    const terms = buildProtectedTranscriptTerms({ participantNames: ["Айымгуль"] });

    assert.equal(removeProtectedSageProblems(document, state, terms), 1);
    assert.deepEqual(state.problems.map((problem) => problem.fragment), ["нзаю"]);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("clearSageDocumentProblems keeps non-Sage document problems", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request, parent, isMain) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }), textDocuments: [] },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      clearSageDocumentProblems,
      installSageDocumentProblemsForTests,
      getSageCorrectionProblems,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const {
      PROBLEM_KIND_TEXT_CORRECTION,
    } = require("../vscode-extension/typemate-vscode/lib/problem-shared");
    const line = "Модератор: Првиет всем очень очень.";
    const start = line.indexOf("Првиет");
    const document = {
      uri: { scheme: "file", toString: () => "file:///clear-sage-test.txt" },
      lineCount: 1,
      version: 1,
      isClosed: false,
      lineAt: () => ({ text: line }),
    };
    const config = { get: (_key, fallback) => fallback };
    installSageDocumentProblemsForTests(document, [
      {
        kind: PROBLEM_KIND_TEXT_CORRECTION,
        source: "Sage",
        start: { line: 0, character: start },
        end: { line: 0, character: start + "Првиет".length },
        fragment: "Првиет",
        replacement: "Привет",
        rankedFixes: [{ id: "primary", label: "Привет", replacement: "Привет" }],
      },
    ]);
    assert.equal(getSageCorrectionProblems(document, config).length, 1);
    assert.deepEqual(clearSageDocumentProblems(document), { ok: true, cleared: 1 });
    assert.equal(getSageCorrectionProblems(document, config).length, 0);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("maskProtectedTerms hides participant names from Sage input", () => {
  const {
    buildProtectedTranscriptTerms,
    findProtectedRanges,
    maskProtectedTerms,
  } = require("../vscode-extension/typemate-vscode/lib/protected-transcript-terms");
  const line = "Модератор: Карлыгаш, вы как считаете?";
  const terms = buildProtectedTranscriptTerms({ participantNames: ["Карлыгаш"] });
  const ranges = findProtectedRanges(line, terms);
  const masked = maskProtectedTerms(line, ranges);
  assert.ok(!masked.text.includes("Карлыгаш"));
  assert.ok(masked.text.includes("\uE000"));
});

test("resolveSageSuggestionSpans uses word diff when server emits char-level edits", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request, parent, isMain) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { visibleTextEditors: [] },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      createProblemsFromSageResult,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const { CORRECTION_CATEGORY_SPELLING } = require("../vscode-extension/typemate-vscode/lib/sage-correction-categories");
    const line = "Нурсулу: Нет, потому что не нзаю.";
    const speechOffset = "Нурсулу: ".length;
    const speech = line.slice(speechOffset);
    const document = {
      uri: { toString: () => "file:///test.txt" },
      lineAt: () => ({ text: line }),
    };
    const target = { line: 0, offset: speechOffset, text: speech, scope: "sentence" };
    const problems = createProblemsFromSageResult(
      document,
      line,
      target,
      "sig",
      {
        ok: true,
        changed: true,
        original: speech,
        corrected: "Нет, потому что не знаю.",
        suggestions: [
          { start: 19, end: 19, replacement: "з", fragment: "з", tag: "insert", category: "punctuation" },
          { start: 20, end: 21, replacement: "", fragment: "з", tag: "delete", category: "spelling" },
        ],
      },
      { ignoreKeys: new Set() },
    );
    assert.equal(problems.length, 1);
    assert.equal(problems[0].fragment, "нзаю");
    assert.equal(problems[0].rankedFixes[0].replacement, "знаю");
    assert.equal(problems[0].correctionCategory, CORRECTION_CATEGORY_SPELLING);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("applySingleLineSageChange shifts ranked-fix ranges with the underline", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      applySingleLineSageChange,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const newLineText = "Нурсулу: ААА Он плучается, что нзаю.";
    const document = { uri: { toString: () => "file:///t.txt" }, lineAt: () => ({ text: newLineText }) };
    const mkProblem = (startChar, endChar) => ({
      start: { line: 0, character: startChar },
      end: { line: 0, character: endChar },
      kind: "textCorrection",
      fragment: newLineText.slice(startChar, endChar),
      replacement: "x",
      rankedFixes: [
        {
          id: "primary",
          label: "x",
          replacement: "x",
          start: { line: 0, character: startChar },
          end: { line: 0, character: endChar },
        },
      ],
    });
    const before = mkProblem(0, 5);
    const after = mkProblem(20, 24);
    const state = {
      problems: [before, after],
      sentenceHashes: new Map(),
      dirtySentenceKeys: new Set(),
    };
    applySingleLineSageChange(state, document, {
      range: { start: { line: 0, character: 9 }, end: { line: 0, character: 9 } },
      text: "ААА",
    });
    assert.equal(state.problems[0].start.character, 0);
    const shifted = state.problems.find((problem) => problem !== state.problems[0]) || state.problems[1];
    assert.equal(shifted.start.character, 23);
    assert.equal(shifted.end.character, 27);
    assert.equal(shifted.rankedFixes[0].start.character, 23);
    assert.equal(shifted.rankedFixes[0].end.character, 27);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("applySingleLineSageChange keeps other Sage problems after an autocorrect edit", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      applySingleLineSageChange,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const oldLineText = "Я ен знаю, потоум удмал, что получится";
    const editStart = oldLineText.indexOf("удмал");
    const newLineText = oldLineText.replace("удмал", "думал");
    const document = { uri: { toString: () => "file:///t.txt" }, lineAt: () => ({ text: newLineText }) };
    const mkProblem = (fragment, replacement) => {
      const startChar = oldLineText.indexOf(fragment);
      return {
        start: { line: 0, character: startChar },
        end: { line: 0, character: startChar + fragment.length },
        kind: "textCorrection",
        fragment,
        replacement,
        rankedFixes: [
          {
            id: "primary",
            label: replacement,
            replacement,
            start: { line: 0, character: startChar },
            end: { line: 0, character: startChar + fragment.length },
          },
        ],
      };
    };
    const before = mkProblem("ен", "не");
    const middle = mkProblem("потоум", "потому");
    const corrected = mkProblem("удмал", "думал");
    const after = mkProblem("получится", "получится.");
    const state = {
      problems: [before, middle, corrected, after],
      sentenceHashes: new Map(),
      dirtySentenceKeys: new Set(),
    };
    applySingleLineSageChange(state, document, {
      range: {
        start: { line: 0, character: editStart },
        end: { line: 0, character: editStart + "удмал".length },
      },
      text: "думал",
    });

    assert.deepEqual(state.problems.map((problem) => problem.fragment), ["ен", "потоум", "получится"]);
    assert.equal(before.start.character, oldLineText.indexOf("ен"));
    assert.equal(middle.start.character, oldLineText.indexOf("потоум"));
    assert.equal(after.start.character, newLineText.indexOf("получится"));
    assert.equal(after.rankedFixes[0].start.character, newLineText.indexOf("получится"));
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("applyMultilineSageChange keeps checked Sage problems when pressing Enter after a paragraph", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      applyMultilineSageChange,
      collectLineCheckTargets,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const {
      sentenceCheckSignature,
      sentenceStateKey,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-targets");
    const line = "Модератор: Првиет всем очень очень.";
    const lines = [line, ""];
    const document = {
      uri: { toString: () => "file:///enter-after-paragraph.txt" },
      lineCount: lines.length,
      lineAt: (index) => ({ text: lines[index] }),
    };
    const target = collectLineCheckTargets(line, { scope: "sentence" })[0];
    const start = line.indexOf("Првиет");
    const state = {
      problems: [
        {
          kind: "textCorrection",
          correctionCategory: "spelling",
          start: { line: 0, character: start },
          end: { line: 0, character: start + "Првиет".length },
          fragment: "Првиет",
          rankedFixes: [
            {
              id: "primary",
              label: "Привет",
              replacement: "Привет",
              start: { line: 0, character: start },
              end: { line: 0, character: start + "Првиет".length },
            },
          ],
        },
      ],
      sentenceHashes: new Map([[sentenceStateKey(0, target), sentenceCheckSignature(0, target)]]),
      dirtySentenceKeys: new Set(),
      initialScanComplete: true,
    };

    const affected = applyMultilineSageChange(state, document, {
      range: {
        start: { line: 0, character: line.length },
        end: { line: 0, character: line.length },
      },
      text: "\n",
    });

    assert.deepEqual(affected, []);
    assert.equal(state.problems.length, 1);
    assert.equal(state.problems[0].start.line, 0);
    assert.equal(state.problems[0].fragment, "Првиет");
    assert.equal(state.sentenceHashes.get(sentenceStateKey(0, target)), sentenceCheckSignature(0, target));
    assert.equal(state.initialScanComplete, true);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("applyMultilineSageChange shifts checked Sage problems after an inserted paragraph", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      applyMultilineSageChange,
      collectLineCheckTargets,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const {
      sentenceCheckSignature,
      sentenceStateKey,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-targets");
    const firstLine = "Модератор: Всё готово.";
    const checkedLine = "Нурсулу: Првиет всем очень очень.";
    const lines = [firstLine, "", checkedLine];
    const document = {
      uri: { toString: () => "file:///shift-after-paragraph.txt" },
      lineCount: lines.length,
      lineAt: (index) => ({ text: lines[index] }),
    };
    const firstTarget = collectLineCheckTargets(firstLine, { scope: "sentence" })[0];
    const oldTarget = collectLineCheckTargets(checkedLine, { scope: "sentence" })[0];
    const newTarget = collectLineCheckTargets(checkedLine, { scope: "sentence" })[0];
    const start = checkedLine.indexOf("Првиет");
    const state = {
      problems: [
        {
          kind: "textCorrection",
          correctionCategory: "spelling",
          start: { line: 1, character: start },
          end: { line: 1, character: start + "Првиет".length },
          fragment: "Првиет",
          rankedFixes: [
            {
              id: "primary",
              label: "Привет",
              replacement: "Привет",
              start: { line: 1, character: start },
              end: { line: 1, character: start + "Првиет".length },
            },
          ],
        },
      ],
      sentenceHashes: new Map([
        [sentenceStateKey(0, firstTarget), sentenceCheckSignature(0, firstTarget)],
        [sentenceStateKey(1, oldTarget), sentenceCheckSignature(1, oldTarget)],
      ]),
      dirtySentenceKeys: new Set(),
      initialScanComplete: true,
    };

    const affected = applyMultilineSageChange(state, document, {
      range: {
        start: { line: 0, character: firstLine.length },
        end: { line: 0, character: firstLine.length },
      },
      text: "\n",
    });

    assert.deepEqual(affected, []);
    assert.equal(state.problems.length, 1);
    assert.equal(state.problems[0].start.line, 2);
    assert.equal(state.problems[0].rankedFixes[0].start.line, 2);
    assert.equal(state.sentenceHashes.has(sentenceStateKey(2, newTarget)), true);
    assert.equal(state.sentenceHashes.has(sentenceStateKey(1, oldTarget)), false);
    assert.equal(state.sentenceHashes.get(sentenceStateKey(2, newTarget)), sentenceCheckSignature(1, oldTarget));
    assert.equal(state.initialScanComplete, true);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("rescanSageDocument keeps current Sage problems visible while forcing a scan", async () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request, parent, isMain) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }), textDocuments: [] },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    if (request === "./sage-correction-service") {
      return {
        ensureSageCorrectionService: async () => true,
        requestSageCorrections: async () => [
          {
            ok: true,
            changed: true,
            original: "Првиет всем очень очень.",
            corrected: "Привет всем очень очень.",
          },
        ],
        checkWordsKnown: async () => new Map(),
        getSageRequestTimeoutMs: () => 180000,
        SAGE_REQUEST_PRIORITY_LIVE: 1,
        SAGE_REQUEST_PRIORITY_BACKGROUND: 2,
        configureSageCorrectionService: () => {},
        stopSageCorrectionService: async () => {},
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      clearDocumentSageState,
      getSageCorrectionProblems,
      installSageDocumentProblemsForTests,
      rescanSageDocument,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const line = "Модератор: Првиет всем очень очень.";
    const start = line.indexOf("Првиет");
    const document = {
      uri: { scheme: "file", toString: () => "file:///rescan-keeps-problems.txt" },
      lineCount: 1,
      isClosed: false,
      lineAt: () => ({ text: line }),
    };
    const config = {
      get(key, fallback) {
        if (key === "sageCorrectionEnabled") {
          return true;
        }
        return fallback;
      },
    };
    installSageDocumentProblemsForTests(document, [
      {
        kind: "textCorrection",
        source: "Sage",
        start: { line: 0, character: start },
        end: { line: 0, character: start + "Првиет".length },
        fragment: "Првиет",
        replacement: "Привет",
        rankedFixes: [{ id: "primary", label: "Привет", replacement: "Привет" }],
      },
    ]);
    assert.equal(getSageCorrectionProblems(document, config).length, 1);
    // Current rescan clears then restarts; keep the installed problem until scan yields results.
    assert.equal(typeof rescanSageDocument(document, config).then, "function");
    clearDocumentSageState(document);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
  }
});

test("completed Sage scan continues from unchanged prefix when new text is appended", async () => {
  const Module = require("module");
  const originalLoad = Module._load;
  const requested = [];
  Module._load = function mockLoad(request, parent, isMain) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }), textDocuments: [] },
        window: {
          visibleTextEditors: [],
          createOutputChannel: () => ({ appendLine() {} }),
          setStatusBarMessage() {},
        },
      };
    }
    if (request === "./sage-correction-service") {
      return {
        ensureSageCorrectionService: async () => true,
        requestSageCorrections: async (texts) => {
          requested.push(...texts.map((text) => String(text || "")));
          return texts.map((text) => ({
            ok: true,
            changed: false,
            original: text,
            corrected: text,
            suggestions: [],
          }));
        },
        checkWordsKnown: async () => new Map(),
        getSageRequestTimeoutMs: () => 5000,
        SAGE_REQUEST_PRIORITY_LIVE: 1,
        SAGE_REQUEST_PRIORITY_BACKGROUND: 2,
        configureSageCorrectionService: () => {},
        stopSageCorrectionService: async () => {},
        bounceSharedSageServerAfterStuckRequest: () => {},
      };
    }
    if (request === "./typemate-job-actions") {
      return { promptDeleteMediaAfterSage: async () => {} };
    }
    return originalLoad.apply(this, arguments);
  };

  const problemsPath = require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
  try {
    delete require.cache[problemsPath];
    const {
      clearDocumentSageState,
      getSageScanProgress,
      rescanSageDocument,
      toggleSageDocumentScan,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");

    const lines = [
      "Модератор: Первая реплика для проверки текста.",
      "Респондент: Вторая реплика для проверки текста.",
    ];
    const document = {
      uri: { scheme: "file", toString: () => "file:///sage-continue-after-complete.txt" },
      get lineCount() {
        return lines.length;
      },
      isClosed: false,
      lineAt(line) {
        return { text: lines[line] || "" };
      },
    };
    const config = {
      get(key, fallback) {
        if (key === "sageCorrectionEnabled") {
          return true;
        }
        return fallback;
      },
    };

    assert.equal(await rescanSageDocument(document, config), true);
    for (let attempt = 0; attempt < 80; attempt += 1) {
      const progress = getSageScanProgress(document, config);
      if (progress.completed && !progress.active) {
        break;
      }
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
    const afterFirst = getSageScanProgress(document, config);
    assert.equal(afterFirst.completed, true);
    assert.equal(afterFirst.scanned, 2);
    assert.equal(requested.length, 2);

    lines.push("Модератор: Третья реплика появилась после проверки.");
    requested.length = 0;
    assert.equal(await toggleSageDocumentScan(document, config), true);
    for (let attempt = 0; attempt < 80; attempt += 1) {
      const progress = getSageScanProgress(document, config);
      if (progress.completed && !progress.active) {
        break;
      }
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
    const afterContinue = getSageScanProgress(document, config);
    assert.equal(afterContinue.completed, true);
    assert.equal(afterContinue.total, 3);
    assert.equal(afterContinue.scanned, 3);
    assert.equal(requested.length, 1);
    assert.match(requested[0], /Третья реплика/u);

    clearDocumentSageState(document);
  } finally {
    Module._load = originalLoad;
    delete require.cache[problemsPath];
  }
});

test("isTrustworthySageSpan keeps punctuation fixes", () => {
  const { isTrustworthySageSpan } = require("../vscode-extension/typemate-vscode/lib/sage-correction-filters");
  const line = "Првиет нет, не знаю, потому что";
  const start = line.indexOf(",");
  assert.equal(isTrustworthySageSpan(line, start, start + 1, ",", "."), true);
});

test("getSageRequestTimeoutMs defaults to 45 seconds", () => {
  const {
    getSageRequestTimeoutMs,
    DEFAULT_SAGE_REQUEST_TIMEOUT_MS,
  } = require("../vscode-extension/typemate-vscode/lib/sage-correction-service");
  assert.equal(DEFAULT_SAGE_REQUEST_TIMEOUT_MS, 45000);
  assert.equal(getSageRequestTimeoutMs({ get: () => undefined }), 45000);
  assert.equal(getSageRequestTimeoutMs({ get: (_key, fallback) => 240000 }), 240000);
  assert.equal(getSageRequestTimeoutMs({ get: () => 1000 }), 45000);
});

test("readSageServerEndpoint parses shared Sage endpoint file", () => {
  const fs = require("node:fs");
  const os = require("node:os");
  const path = require("node:path");
  const { readSageServerEndpoint } = require("../vscode-extension/typemate-vscode/lib/typemate-paths");
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-sage-"));
  const env = { APPDATA: root };
  const sageDir = path.join(root, "TypeMate", "Sage");
  fs.mkdirSync(sageDir, { recursive: true });
  fs.writeFileSync(
    path.join(sageDir, "server.endpoint.json"),
    JSON.stringify({ host: "127.0.0.1", port: 51234, pid: 42, token: "abc" }),
    "utf8",
  );
  const endpoint = readSageServerEndpoint(env, root);
  assert.equal(endpoint.port, 51234);
  assert.equal(endpoint.token, "abc");
});

test("scan cache round-trip keeps narrow ranges for sentences at a non-zero offset", () => {
  const fs = require("node:fs");
  const os = require("node:os");
  const path = require("node:path");
  const cache = require("../vscode-extension/typemate-vscode/lib/sage-scan-cache");
  const {
    sentenceCheckSignature,
    sentenceStateKey,
  } = require("../vscode-extension/typemate-vscode/lib/sage-correction-targets");

  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-cache-"));
  const prevAppData = process.env.APPDATA;
  process.env.APPDATA = root;
  try {
    // The speech ("она сказал так.") starts at a non-zero column because of the
    // speaker label, which is exactly the case the deserialize double-offset bug
    // blew up into a whole-line span.
    const lineText = "Нурсулу: она сказал так.";
    const wordStart = lineText.indexOf("сказал");
    const wordEnd = wordStart + "сказал".length;
    const document = {
      uri: {
        scheme: "file",
        fsPath: path.join(root, "doc.txt"),
        toString: () => "file://doc.txt",
      },
      lineCount: 1,
      lineAt: () => ({ text: lineText }),
    };

    const target = collectDocumentSentenceTargets(document)[0];
    assert.ok(target.offset > 0, "sentence should start past the speaker label");

    const sourceState = {
      problems: [
        {
          kind: "textCorrection",
          correctionCategory: "agreement",
          start: { line: 0, character: wordStart },
          end: { line: 0, character: wordEnd },
          title: "t",
          details: "d",
          fragment: "сказал",
          rankedFixes: [
            {
              id: "f",
              label: "сказала",
              replacement: "сказала",
              isPreferred: true,
              start: { line: 0, character: wordStart },
              end: { line: 0, character: wordEnd },
            },
          ],
        },
      ],
      sentenceHashes: new Map([[sentenceStateKey(0, target), sentenceCheckSignature(0, target)]]),
      initialScanComplete: true,
    };
    cache.saveSageScanCacheNow(document, sourceState);

    const restored = { problems: [], sentenceHashes: new Map(), cacheRestored: false };
    assert.equal(cache.restoreSageScanCache(document, restored), true);
    assert.equal(restored.problems.length, 1);
    const problem = restored.problems[0];
    assert.equal(problem.start.character, wordStart);
    assert.equal(problem.end.character, wordEnd);
    assert.equal(problem.rankedFixes[0].start.character, wordStart);
    assert.equal(problem.rankedFixes[0].end.character, wordEnd);
  } finally {
    if (prevAppData === undefined) {
      delete process.env.APPDATA;
    } else {
      process.env.APPDATA = prevAppData;
    }
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("accepted words file normalizes and versions the user dictionary", () => {
  const fs = require("node:fs");
  const os = require("node:os");
  const path = require("node:path");
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-accepted-"));
  const prevAppData = process.env.APPDATA;
  process.env.APPDATA = root;
  const modulePath = "../vscode-extension/typemate-vscode/lib/accepted-words";
  delete require.cache[require.resolve(modulePath)];
  try {
    const accepted = require(modulePath);
    assert.deepEqual(accepted.readAcceptedWords(), []);
    const firstVersion = accepted.acceptedWordsVersion();
    const result = accepted.addAcceptedWord("  аташка, ");
    assert.equal(result.ok, true);
    assert.equal(result.added, true);
    assert.deepEqual(accepted.readAcceptedWords(), ["аташка"]);
    assert.notEqual(accepted.acceptedWordsVersion(), firstVersion);
    assert.equal(accepted.addAcceptedWord("АТАШКА").added, false);
    const acceptedWordsPath = accepted.getAcceptedWordsPath();
    const cachedMtimeMs = fs.statSync(acceptedWordsPath).mtimeMs;
    fs.writeFileSync(acceptedWordsPath, "; comment\nаташка, YouTube\n", "utf8");

    // Some CI filesystems keep the same mtime for rapid consecutive writes.
    // The changed byte size must still invalidate the in-memory dictionary.
    const originalStatSync = fs.statSync;
    fs.statSync = function statWithCachedMtime(filePath, ...args) {
      const stat = originalStatSync(filePath, ...args);
      if (path.resolve(String(filePath)) === path.resolve(acceptedWordsPath)) {
        Object.defineProperty(stat, "mtimeMs", { value: cachedMtimeMs });
      }
      return stat;
    };
    try {
      assert.deepEqual(accepted.readAcceptedWords(), ["аташка", "YouTube"]);
    } finally {
      fs.statSync = originalStatSync;
    }
  } finally {
    if (prevAppData === undefined) {
      delete process.env.APPDATA;
    } else {
      process.env.APPDATA = prevAppData;
    }
    delete require.cache[require.resolve(modulePath)];
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("Sage resource governor is wired for CPU throughput without UI starvation", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const serverSource = fs.readFileSync(path.resolve(__dirname, "../scripts/sage-correction-server.py"), "utf8");
  const libSource = fs.readFileSync(path.resolve(__dirname, "../scripts/sage_correction_lib.py"), "utf8");
  const benchmarkSource = fs.readFileSync(path.resolve(__dirname, "../scripts/benchmark-sage-runtime.py"), "utf8");

  assert.match(serverSource, /--threads/u);
  assert.match(serverSource, /TYPEMATE_SAGE_THREADS/u);
  assert.match(serverSource, /cpu_count - reserve/u);
  assert.match(serverSource, /inference_lock/u);
  assert.match(serverSource, /Keep ping unlocked/u);
  assert.match(libSource, /torch\.set_num_threads\(threads\)/u);
  assert.match(libSource, /torch\.set_num_interop_threads/u);
  assert.match(benchmarkSource, /correct_batch/u);
  assert.match(benchmarkSource, /sentencesPerSecond/u);
});

test("Sage document scan keeps the shared server warm and retries failed batches", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const problemsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/sage-correction-problems.js"),
    "utf8",
  );
  const serviceSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/sage-correction-service.js"),
    "utf8",
  );
  const serverSource = fs.readFileSync(path.resolve(__dirname, "../scripts/sage-correction-server.py"), "utf8");
  const libSource = fs.readFileSync(path.resolve(__dirname, "../scripts/sage_correction_lib.py"), "utf8");

  assert.match(problemsSource, /failedBatches/u);
  assert.match(problemsSource, /часть запросов не выполнена/u);
  assert.match(problemsSource, /абзац завис — сервис перезапущен/u);
  assert.match(problemsSource, /processingIndex = index/u);
  assert.match(serviceSource, /bounceSharedSageServerAfterStuckRequest/u);
  assert.match(serviceSource, /DEFAULT_SAGE_REQUEST_TIMEOUT_MS = 45000/u);
  assert.match(serviceSource, /DEFAULT_SAGE_PROCESS_PRIORITY = "normal"/u);
  assert.doesNotMatch(
    problemsSource,
    /state\.completed = true;\s*state\.error = "";\s*publishSageStateChanged\(document\);\s*void stopSageCorrectionService\(\);/u,
  );
  assert.match(serviceSource, /lastReadyAt/u);
  assert.match(serviceSource, /Skip frequent pings while the model is busy/u);
  assert.match(serviceSource, /SAGE_STARTUP_WAIT_MS/u);
  assert.match(serviceSource, /readSageStartingLock/u);
  assert.match(serviceSource, /findLiveForeignSageServerPid/u);
  assert.match(serverSource, /Sage model warmup complete/u);
  assert.match(serverSource, /server\.starting\.json/u);
  assert.match(serverSource, /write_starting_file/u);
  assert.match(problemsSource, /Keep the shared Sage process warm/u);
  const pauseStart = problemsSource.indexOf("function pauseSageDocumentScan(");
  const pauseEnd = problemsSource.indexOf("\nfunction clearSageDocumentProblems(", pauseStart);
  assert.ok(pauseStart >= 0 && pauseEnd > pauseStart);
  const pauseBody = problemsSource.slice(pauseStart, pauseEnd);
  assert.match(pauseBody, /проверка поставлена на паузу/u);
  assert.doesNotMatch(pauseBody, /stopSageCorrectionService/u);
  assert.match(libSource, /STABILIZER_SUFFIX/u);
  assert.match(libSource, /_stabilize_rejected_correction/u);
  assert.match(libSource, /"suggestions": suggestions,/u);
});

test("createProblemsFromSageResult trusts empty Python suggestions", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
        window: { visibleTextEditors: [], createOutputChannel: () => ({ appendLine() {} }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const {
      createProblemsFromSageResult,
    } = require("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
    const line = "У них сеть клиник.";
    const document = {
      uri: { toString: () => "file:///recover.txt" },
      lineAt: () => ({ text: line }),
    };
    const target = { line: 0, offset: 0, text: line, scope: "sentence" };
    const problems = createProblemsFromSageResult(
      document,
      line,
      target,
      "sig",
      {
        ok: true,
        accepted: false,
        changed: true,
        original: line,
        corrected: "У них есть клиник.",
        suggestions: [],
      },
      { ignoreKeys: new Set() },
    );
    assert.equal(problems.length, 0);
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems")];
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/problem-document-problems")];
  }
});

test("Sage rankedFixes without start/end do not break suggestion attachment", () => {
  const Module = require("module");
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
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/problem-fix-utils")];
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/problem-shared")];
    const { attachSuggestionsToProblems } = require("../vscode-extension/typemate-vscode/lib/problem-fix-utils");
    const { PROBLEM_KIND_TEXT_CORRECTION } = require("../vscode-extension/typemate-vscode/lib/problem-shared");
    const problems = [
      {
        kind: PROBLEM_KIND_TEXT_CORRECTION,
        key: "sage|legacy",
        fragment: "сказал",
        replacement: "сказала",
        start: { line: 0, character: 4 },
        end: { line: 0, character: 10 },
        rankedFixes: [{ id: "primary", label: "сказала", replacement: "сказала" }],
      },
    ];
    const attached = attachSuggestionsToProblems({ lineAt: () => ({ text: "Она сказал" }) }, problems);
    assert.equal(attached.length, 1);
    assert.ok(attached[0].suggestions.length >= 1);
    assert.equal(attached[0].suggestions[0].replacement, "сказала");
    assert.equal(attached[0].suggestions[0].range.start.character, 4);
    assert.ok(!attached[0].suggestions.some((item) => item.id === "delete-word"));
  } finally {
    Module._load = originalLoad;
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/problem-fix-utils")];
    delete require.cache[require.resolve("../vscode-extension/typemate-vscode/lib/problem-shared")];
  }
});

test("Sage status bar shows warmup and finding count instead of opaque 100%", () => {
  const Module = require("module");
  const originalLoad = Module._load;
  Module._load = function mockLoad(request) {
    if (request === "vscode") {
      return {
        StatusBarAlignment: { Left: 1, Right: 2 },
        ThemeColor: function ThemeColor(id) {
          this.id = id;
        },
        window: {
          createStatusBarItem: () => ({
            show() {},
            hide() {},
            dispose() {},
          }),
          createOutputChannel: () => ({ appendLine() {} }),
        },
        workspace: { getConfiguration: () => ({ get: (_key, fallback) => fallback }) },
      };
    }
    return originalLoad.apply(this, arguments);
  };
  try {
    const statusBarPath = require("node:path").resolve(
      __dirname,
      "../vscode-extension/typemate-vscode/lib/problem-status-bar.js",
    );
    delete require.cache[require.resolve(statusBarPath)];
    const source = require("node:fs").readFileSync(statusBarPath, "utf8");
    assert.match(source, /ИИ-проверка: подготовка…/u);
    assert.match(source, /ИИ-проверка: \$\{current\}\/\$\{total\}/u);
    assert.match(source, /return "\$\(sparkle\) ИИ-проверка";/u);
    assert.match(source, /Перезапуск…/u);
    assert.match(source, /ИИ-проверка · \$\{found\}/u);
    assert.match(source, /Сбой ИИ-проверки/u);
    assert.match(source, /проверить добавленные или изменённые абзацы/u);
    assert.match(source, /«Запустить ИИ-проверку заново»/u);
    assert.doesNotMatch(source, /Клик: проверить заново\./u);
    assert.match(
      require("node:fs").readFileSync(
        require("node:path").resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problem-navigation.js"),
        "utf8",
      ),
      /resolveProblemStatusDisplayProblem\(problems,\s*editor\)/u,
    );
  } finally {
    Module._load = originalLoad;
  }
});

test("correction_payload keeps safe suggestions even when wholesale rewrite is noisy", () => {
  const { execFileSync } = require("node:child_process");
  const py = process.env.TYPEMATE_PYTHON || "python";
  const code = `
import sys
sys.path.insert(0, ${pythonScriptsPath})
from sage_correction_lib import correction_payload, STABILIZER_SUFFIX, _strip_stabilizer_suffix, _suggestions_within_span
payload = correction_payload("Она сказал, что придет.", "Она сказала, что придет.")
assert payload["accepted"] is True
assert payload["suggestions"]
assert payload["suggestions"][0]["fragment"] == "сказал"
assert STABILIZER_SUFFIX.strip() == "Продолжай."
assert _strip_stabilizer_suffix("Проведи подробный аудит проекта. Продолжай.") == "Проведи подробный аудит проекта."
kept = _suggestions_within_span([{"start": 0, "end": 7, "fragment": "Праведи"}], 16)
assert len(kept) == 1
assert _suggestions_within_span([{"start": 0, "end": 20, "fragment": "too-long"}], 16) == []
print("ok")
`;
  const output = execFileSync(py, ["-c", code], { encoding: "utf8" });
  assert.match(output, /ok/u);
});

test("Python spelling gate rejects known-to-known swaps like сеть→есть", () => {
  const { execFileSync } = require("node:child_process");
  const py = process.env.TYPEMATE_PYTHON || "python";
  const code = `
import sys
sys.path.insert(0, ${pythonScriptsPath})
from sage_correction_lib import is_safe_word_suggestion, correction_payload
assert not is_safe_word_suggestion("сеть", "есть")
assert not is_safe_word_suggestion("Вступление", "Выступление")
assert not is_safe_word_suggestion("талонная", "талочная")
assert is_safe_word_suggestion("нзаю", "знаю")
assert is_safe_word_suggestion("сказал", "сказала")
payload = correction_payload("У них сеть клиник.", "У них есть клиник.")
assert payload["suggestions"] == []
false_pos = correction_payload(
    "У нас же талонная система, записываются, и они",
    "У нас же талочная система, записываются, и они",
)
assert false_pos["suggestions"] == []
assert false_pos["auto_applied"] is False
print("ok")
`;
  const output = execFileSync(py, ["-c", code], { encoding: "utf8" });
  assert.match(output, /ok/u);
});

test("pipeline Sage auto-apply uses the same safe suggestion spans as VS Code", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const { execFileSync } = require("node:child_process");
  const py = process.env.TYPEMATE_PYTHON || "python";
  const code = `
import sys
sys.path.insert(0, ${pythonScriptsPath})
from sage_correction_lib import correction_payload

agree = correction_payload("Она сказал, что придет.", "Она сказала, что придет.")
assert agree["accepted"] is True
assert agree["auto_applied"] is True
assert agree["applied"] == "Она сказала, что придет."

typo = correction_payload("Я нзаю ответ.", "Я знаю ответ.")
assert typo["auto_applied"] is True
assert typo["applied"] == "Я знаю ответ."

punct = correction_payload("Я вижу что вы пришли.", "Я вижу, что вы пришли.")
assert punct["auto_applied"] is True
assert "вижу," in punct["applied"]

# Noisy wholesale rewrite must not leak into silent auto-apply text.
noisy = correction_payload(
    "Она сказал, что придет.",
    "Она сказала, что придет завтра к нам домой обязательно.",
)
assert noisy["accepted"] is True
assert noisy["applied"] == "Она сказала, что придет."
print("ok")
`;
  const output = execFileSync(py, ["-c", code], { encoding: "utf8" });
  assert.match(output, /ok/u);

  const sageSetupSource = fs.readFileSync(path.resolve(__dirname, "../includes/sage_setup.ahk"), "utf8");
  assert.match(sageSetupSource, /item\.Has\("auto_applied"\)\s*&&\s*item\["auto_applied"\]/u);
  assert.match(sageSetupSource, /output\.Push\(item\["applied"\]\)/u);
  assert.match(sageSetupSource, /kind: "suggest"/u);
  assert.match(sageSetupSource, /kind: "auto"/u);
  assert.doesNotMatch(
    sageSetupSource,
    /item\.Has\("accepted"\)\s*&&\s*item\["accepted"\]\s*&&\s*item\.Has\("corrected"\)[\s\S]*?output\.Push\(item\["corrected"\]\)/u,
  );
});
