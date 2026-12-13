const test = require("node:test");
const assert = require("node:assert/strict");
const path = require("node:path");
const { collectLineCheckTargets, findSentenceAtCursor, collectDocumentSentenceTargets } = require("../vscode-extension/typemate-vscode/lib/sage-correction-targets");
const {
  extractSpeakerSpeech,
  refineSageSpan,
  isTrustworthySageSpan,
  buildWordDiffSuggestions,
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

test("Sage sends bare speech and maps Python offsets after emoji to editor columns", async () => {
  const lines = ["Нурсулу: Итог: всё готово.", "🙂 Пчему вы так думаете?!"];
  const scan = sageScanFixture(lines, async (texts) => {
    assert.deepEqual(texts, ["Итог: всё готово.", "🙂 Пчему вы так думаете?!"]);
    return [correction(texts[0]), {
      ok: true, original: texts[1], corrected: "🙂 Почему вы так думаете?!", changed: true,
      suggestions: [{ start: 2, end: 7, fragment: "Пчему", replacement: "Почему" }],
    }];
  }, { sageBatchSize: 2 });
  await scan.start();
  assert.equal((await scan.complete()).error, "");
  const [problem] = scan.problems();
  assert.equal(problem.start.character, lines[1].indexOf("Пчему"));
  assert.equal(lines[1].slice(problem.start.character, problem.end.character), "Пчему");
  scan.clear();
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
  const output = execFileSync(py, ["-c", code], { windowsHide: true, encoding: "utf8" });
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

test("Sage uses the installed 95M checkpoint and v1.1 keeps its own tokenizer profile", () => {
  const { execFileSync } = require("node:child_process");
  const py = process.env.TYPEMATE_PYTHON || "python";
  const code = `
import sys
sys.path.insert(0, ${pythonScriptsPath})
from sage_correction_lib import (
    is_sage_v11_model,
    SAGE_V11_INPUT_PREFIX,
    DEFAULT_MODEL_ID,
)
assert is_sage_v11_model("ai-forever/sage-v1.1.0")
assert not is_sage_v11_model("ai-forever/sage-fredt5-large")
assert DEFAULT_MODEL_ID == "ai-forever/sage-fredt5-distilled-95m"
from sage_correction_lib import resolve_thread_count
from unittest.mock import patch
with patch("os.cpu_count", return_value=16):
    assert resolve_thread_count("auto") == 4
    assert resolve_thread_count("max") == 16
    assert resolve_thread_count("7") == 7
with patch("os.cpu_count", return_value=1):
    assert resolve_thread_count("auto") == 1
assert not is_sage_v11_model(DEFAULT_MODEL_ID)
assert SAGE_V11_INPUT_PREFIX == "<LM>"
print("ok")
`;
  const output = execFileSync(py, ["-c", code], { windowsHide: true, encoding: "utf8" });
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

function sageScanFixture(lines, request, settings = {}) {
  const Module = require("node:module");
  const originalLoad = Module._load;
  const service = require("../vscode-extension/typemate-vscode/lib/sage-correction-service");
  const problemsPath = require.resolve("../vscode-extension/typemate-vscode/lib/sage-correction-problems");
  const config = { get: (key, fallback) => settings[key] ?? fallback };
  const document = {
    uri: { scheme: "file", toString: () => "file:///sage-scan.txt" },
    get lineCount() { return lines.length; },
    lineAt: (line) => ({ text: lines[line] || "" }),
  };
  let api;
  try {
    Module._load = function mockLoad(name) {
      if (name === "vscode") return require("./mock-vscode").createMockVscode();
      if (name === "./sage-correction-service") {
        return {
          ...service,
          configureSageCorrectionService() {},
          ensureSageCorrectionService: async () => true,
          requestSageCorrections: request,
        };
      }
      return originalLoad.apply(this, arguments);
    };
    delete require.cache[problemsPath];
    api = require(problemsPath);
  } finally {
    Module._load = originalLoad;
    delete require.cache[problemsPath];
  }
  const problems = () => api.getSageCorrectionProblems(document, config);
  const progress = () => api.getSageScanProgress(document, config);
  async function complete() {
    for (let i = 0; i < 100 && progress().active; i++) {
      await new Promise((resolve) => setTimeout(resolve, 10));
    }
    assert.equal(progress().completed, true);
    return progress();
  }
  function edit(line, start, end, text) {
    const range = { start: { line, character: start }, end: { line, character: end } };
    lines.splice(line, 1, ...(lines[line].slice(0, start) + text + lines[line].slice(end)).split("\n"));
    api.syncSageProblemsForDocumentChange({ document, contentChanges: [{ range, text }] });
  }
  return {
    problems, progress, complete, edit,
    start: () => api.rescanSageDocument(document, config),
    toggle: () => api.toggleSageDocumentScan(document, config),
    clear: () => api.clearDocumentSageState(document),
  };
}

function correction(original) {
  const fixes = [["Првиет", "Привет"], ["ошбика", "ошибка"], ["нзаю", "знаю"]];
  const suggestions = [];
  let corrected = original;
  for (const [fragment, replacement] of fixes) {
    const start = original.indexOf(fragment);
    if (start < 0) continue;
    corrected = corrected.replace(fragment, replacement);
    suggestions.push({ start, end: start + fragment.length, fragment, replacement });
  }
  return { ok: true, original, corrected, changed: !!suggestions.length, suggestions };
}

test("Sage keeps precise underline and fix ranges through edits, newlines and resume", async () => {
  const lines = ["Модератор: Всё готово.", "Нурсулу: Првиет, я нзаю, где ошбика."];
  const scan = sageScanFixture(lines, async (texts) => texts.map(correction), { sageBatchSize: 4 });
  await scan.start();
  await scan.complete();
  function checkRanges(line, fragments) {
    assert.deepEqual(scan.problems().map((p) => p.fragment), fragments);
    for (const p of scan.problems()) {
      assert.equal(p.start.line, line);
      assert.equal(p.start.character, lines[line].indexOf(p.fragment));
      assert.equal(p.end.character, p.start.character + p.fragment.length);
      assert.deepEqual(p.rankedFixes[0].start, p.start);
      assert.deepEqual(p.rankedFixes[0].end, p.end);
    }
  }
  checkRanges(1, ["Првиет", "нзаю", "ошбика"]);
  scan.edit(1, lines[1].length, lines[1].length, "\n");
  checkRanges(1, ["Првиет", "нзаю", "ошбика"]);
  scan.edit(0, lines[0].length, lines[0].length, "\n");
  checkRanges(2, ["Првиет", "нзаю", "ошбика"]);
  const middle = lines[2].indexOf("нзаю");
  scan.edit(2, middle, middle + 4, "знаю");
  scan.edit(2, middle - 2, middle - 2, "вот ");
  checkRanges(2, ["Првиет", "ошбика"]);
  await scan.toggle();
  await scan.complete();
  checkRanges(2, ["Првиет", "ошбика"]);
  scan.clear();
});

test("Sage batches in document order, resumes an unchanged prefix and supports forced restart", async () => {
  const lines = ["Модератор: Первая реплика.", "Респондент: Вторая реплика.", "Модератор: Третья реплика."];
  const requests = [];
  const scan = sageScanFixture(lines, async (texts) => {
    requests.push(texts);
    return texts.map(correction);
  }, { sageBatchSize: 2 });
  await scan.start();
  assert.equal((await scan.complete()).scanned, 3);
  assert.deepEqual(requests, [["Первая реплика.", "Вторая реплика."], ["Третья реплика."]]);
  lines.push("Респондент: Првиет всем.");
  requests.length = 0;
  await scan.toggle();
  assert.equal((await scan.complete()).scanned, 4);
  assert.deepEqual(requests, [["Првиет всем."]]);
  assert.equal(scan.problems().length, 1);
  requests.length = 0;
  await scan.start();
  await scan.complete();
  assert.deepEqual(requests.map((items) => items.length), [2, 2]);
  scan.clear();
});

test("Sage ignores paused and stale responses and retries missing results on resume", async () => {
  const lines = ["Модератор: Првиет всем.", "Респондент: Я нзаю ответа.", "Модератор: Это ошбика."];
  const requests = [];
  let release;
  const scan = sageScanFixture(lines, async (texts) => {
    requests.push(texts);
    if (requests.length === 1) await new Promise((resolve) => { release = resolve; });
    if (requests.length === 2) {
      lines[2] = "Модератор: Уже исправлено.";
      return [correction(texts[0]), { ok: false, error: "failed" }, correction(texts[2])];
    }
    return texts.map(correction);
  }, { sageBatchSize: 3 });
  await scan.start();
  await scan.toggle();
  release();
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(scan.progress().paused, true);
  assert.equal(scan.progress().scanned, 0);
  assert.deepEqual(scan.problems(), []);
  await scan.toggle();
  const partial = await scan.complete();
  assert.ok(partial.error);
  assert.equal(partial.scanned, 1);
  assert.equal(partial.total, 3);
  assert.deepEqual(scan.problems().map((p) => p.fragment), ["Првиет"]);
  await scan.toggle();
  assert.equal((await scan.complete()).error, "");
  assert.deepEqual(requests.at(-1), ["Я нзаю ответа.", "Уже исправлено."]);
  assert.deepEqual(scan.problems().map((p) => p.fragment), ["Првиет", "нзаю"]);
  scan.clear();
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

test("Sage and morphology read the Python path from a Windows UTF-8 marker", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const root = fs.mkdtempSync(path.join(require("node:os").tmpdir(), "typemate-ready-"));
  const sage = path.join(root, "TypeMate", "Sage");
  const { getSagePythonCommand } = require("../vscode-extension/typemate-vscode/lib/typemate-paths");
  try {
    fs.mkdirSync(sage, { recursive: true });
    for (const bom of ["", "\uFEFF"]) {
      fs.writeFileSync(path.join(sage, "sage.ready"), bom + "python=C:\\Local Tools\\python.exe\r\nmodel=test\r\n");
      assert.equal(getSagePythonCommand({ APPDATA: root }), "C:\\Local Tools\\python.exe");
    }
  } finally {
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
      const added = accepted.addAcceptedWord("Шымкент", ["Шымкента", "Шымкенте", "шымкента"]);
      assert.deepEqual(added.additions, ["Шымкент", "Шымкента", "Шымкенте"]);
      assert.ok(fs.readFileSync(acceptedWordsPath, "utf8").startsWith("; comment\nаташка, YouTube\n"));
      assert.ok(accepted.readAcceptedWordKeySet().has("шымкенте"));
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

test("Sage verifies draft tokens, preserves long-reply offsets and isolates model failures", () => {
  const { execFileSync } = require("node:child_process");
  const py = process.env.TYPEMATE_PYTHON || "python";
  const code = `
import sys
from unittest.mock import patch
sys.path.insert(0, ${pythonScriptsPath})
import sage_correction_lib as sage

# A disagreement invalidates every later prediction, including an early EOS.
assert sage._verify_draft([5, 6, 7], [5, 9, 2, 4], 2, 32) == ([5, 9, 6, 7], False)
assert sage._verify_draft([5, 9, 6, 7], [5, 9, 7, 2], 2, 32) == ([5, 9, 7], False)
assert sage._verify_draft([5, 9, 7], [5, 9, 7, 2], 2, 32) == ([5, 9, 7], True)
assert sage._verify_draft([5, 9, 7], [5, 2, 7, 2], 2, 32) == ([5], True)

class Tokenizer:
    def encode(self, text):
        return text.split()

tokenizer = Tokenizer()
tail = "Сегодня я нзаю ответ."
long = "Сейчас мы говорим о поездке.  " * 110 + tail
def infer(tokenizer, model, texts, device, model_id):
    assert all(len(tokenizer.encode(t)) <= sage.MAX_INPUT_TOKENS for t in texts)
    if any("Сбой" in t for t in texts):
        raise RuntimeError("model failed")
    return [t.replace("нзаю", "знаю") for t in texts]

with patch.object(sage, "_generate_correction_batch", infer):
    rows = sage.correct_texts(tokenizer, None, [long, "Да.", tail, tail])
    assert rows[0]["applied"] == long.replace("нзаю", "знаю")
    assert rows[0]["suggestions"][0]["start"] == long.index("нзаю")
    assert rows[1]["applied"] == "Да." and rows[1]["ok"]
    assert rows[2] == rows[3] and rows[2]["applied"] == "Сегодня я знаю ответ."
    broken = "Сбой проверки текста."
    first, failed = sage.correct_texts(tokenizer, None, [tail, broken])
    assert first["applied"] == "Сегодня я знаю ответ."
    assert failed["ok"] is False and failed["applied"] == broken and not failed["suggestions"]

calls = []
def limited(tokenizer, model, texts, device, model_id):
    calls.append(texts)
    if len(texts) > 1:
        raise RuntimeError("CUDA out of memory")
    return texts
with patch.object(sage, "_generate_correction_batch", limited), patch.object(sage, "_clear_torch_device_cache"):
    source = ["Первый пример", "Второй пример", "Последний пример"]
    assert sage.generate_corrections(tokenizer, None, source) == source
    assert calls[0] == source and calls[-1] == source[-1:]
`;
  execFileSync(py, ["-c", code], { windowsHide: true, encoding: "utf8" });
});

test("Sage resource governor is wired for CPU throughput without UI starvation", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const serverSource = fs.readFileSync(path.resolve(__dirname, "../scripts/sage-correction-server.py"), "utf8");
  const libSource = fs.readFileSync(path.resolve(__dirname, "../scripts/sage_correction_lib.py"), "utf8");
  const benchmarkSource = fs.readFileSync(path.resolve(__dirname, "../scripts/benchmark-sage-runtime.py"), "utf8");

  assert.match(serverSource, /--threads/u);
  assert.match(serverSource, /TYPEMATE_SAGE_THREADS/u);
  assert.match(libSource, /cpu_count - reserve/u);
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

test("problem navigation resolves the problem displayed by the status bar", () => {
  const source = require("node:fs").readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/problem-navigation.js"), "utf8",
  );
  assert.match(source, /resolveProblemStatusDisplayProblem\(problems,\s*editor\)/u);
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
  const output = execFileSync(py, ["-c", code], { windowsHide: true, encoding: "utf8" });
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
for before, after in [
    ("Это горила на банке.", "Это говорила на банке."),
    ("В Достык Плазе сегодня.", "В Достык Плане сегодня."),
]:
    assert correction_payload(before, after)["applied"] == before
print("ok")
`;
  const output = execFileSync(py, ["-c", code], { windowsHide: true, encoding: "utf8" });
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
  const output = execFileSync(py, ["-c", code], { windowsHide: true, encoding: "utf8" });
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
