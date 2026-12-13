const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const { existsSync } = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const { test } = require("node:test");
const {
  rememberSubtitleCorrectionOffer,
  clearSubtitleCorrectionOffer,
  reconcileSubtitleCorrectionSelection,
  captureSubtitleCorrection,
  saveSubtitleCorrection,
  createSubtitleTypoCorrectionPlan,
  completeSubtitleWordAfterDifferentPrefix,
} = require("../vscode-extension/typemate-vscode/lib/subtitle-correction-suggestions");
const { createRussianWordFormsLookup } = require("../vscode-extension/typemate-vscode/lib/russian-word-forms");

const label = "Ответ: ";
const recording = { id: "fixture-job", subtitlePath: "" };

function documentAt(filename) {
  const lines = ["", "", ""];
  return {
    uri: { scheme: "file", fsPath: filename },
    fileName: filename,
    version: 1,
    lineCount: lines.length,
    lines,
    lineAt: (line) => ({ text: lines[line] }),
  };
}

function showOffer(document, line, typed = "ва", source = "вайп", job = recording) {
  document.lines[line] = label + typed;
  rememberSubtitleCorrectionOffer(document, {
    completionText: source, typedWord: typed, subtitleSourceKey: "fixture-media",
    line, wordStart: label.length, character: label.length + typed.length,
  }, job);
}

function append(document, line, text, reason = undefined) {
  const start = { line, character: document.lines[line].length };
  document.lines[line] += text;
  document.version++;
  return captureSubtitleCorrection({ document, reason, contentChanges: [{
    text, rangeLength: 0, range: { start, end: start },
  }] });
}

function observe(document, line, job = recording) {
  showOffer(document, line, "ва", "вайп", job);
  assert.equal(append(document, line, "й"), null);
  reconcileSubtitleCorrectionSelection({ textEditor: { document }, selections: [{
    isEmpty: true, active: { line, character: label.length + 3 },
  }] });
  assert.equal(append(document, line, "б"), null);
  const offer = append(document, line, " ");
  assert.equal(offer?.source, "вайп");
  assert.equal(offer.replacement, "вайб");
  return offer;
}

test("learning records completed manual words once per position and checks the final buffer", async () => {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-subtitle-corrections-"));
  try {
    const doc = documentAt(path.join(directory, "Работа.txt"));
    const samePlace = observe(doc, 0);
    await Promise.all([saveSubtitleCorrection(samePlace, directory), saveSubtitleCorrection(samePlace, directory)]);
    await saveSubtitleCorrection(observe(doc, 0), directory);
    await saveSubtitleCorrection(observe(doc, 1), directory);
    const overwritten = observe(doc, 2);
    doc.lines[2] = label + "вайп ";
    assert.equal(await saveSubtitleCorrection(overwritten, directory), false);
    const proposals = await fs.readdir(path.join(directory, "subtitle-correction-suggestions"));
    assert.equal(proposals.length, 2);
    assert.equal(proposals[0].slice(0, 64), proposals[1].slice(0, 64));
  } finally {
    await fs.rm(directory, { recursive: true, force: true });
  }
});

test("learning skips paste, undo, moved carets and uncorrected typos", async () => {
  const doc = documentAt(path.resolve("fixture.txt"));
  showOffer(doc, 0);
  assert.equal(append(doc, 0, "йб"), null);
  assert.equal(append(doc, 0, " "), null);
  showOffer(doc, 0, "вай");
  append(doc, 0, "б");
  assert.equal(append(doc, 0, " ", 1), null);
  showOffer(doc, 0);
  append(doc, 0, "й");
  append(doc, 0, "б");
  reconcileSubtitleCorrectionSelection({ textEditor: { document: doc }, selections: [{
    isEmpty: true, active: { line: 1, character: 0 },
  }] });
  assert.equal(append(doc, 0, " "), null);
  showOffer(doc, 0, "ч", "чтобы");
  for (const character of "отбы") {
    assert.equal(append(doc, 0, character), null);
  }
  const correction = append(doc, 0, " ");
  assert.equal(correction.automaticTypo, true);
  assert.equal(await saveSubtitleCorrection(correction), false);
});

function completeOffer(document, source, typed) {
  showOffer(document, 0, typed[0], source);
  for (const character of typed.slice(1)) append(document, 0, character);
  return append(document, 0, " ");
}

test("the offered subtitle word fixes likely keyboard mistakes while preserving valid words", async () => {
  const document = documentAt(path.resolve("fixture.txt"));
  const lookup = createRussianWordFormsLookup(() => [path.resolve(__dirname, "../resources/russian_word_forms.txt")]);
  for (const [source, typed, expected] of [
    ["чтобы", "Чотбы", "Чтобы"],
    ["обычно", "Обыно", "Обычно"],
    ["обычно", "Оыбчно", "Обычно"],
    ["эскалатор", "эсаклатор", "эскалатор"],
    ["обсуждение", "обсуждние", "обсуждение"],
    ["больше", "болььше", "больше"],
    ["больше", "большще", "больше"],
    ["больше", "больще", "больше"],
    ["больше", "бльше", "больше"],
    ["больше", "большее", null],
    ["корт", "крот", null],
    ["столбы", "столы", null],
    ["конечно", "кончено", null],
    ["вайп", "вайб", null],
    ["чтобы", "что бы", null],
    ["эскалатор", "эскалато", null],
  ]) {
    const offer = completeOffer(document, source, typed);
    const plan = await createSubtitleTypoCorrectionPlan(offer, () => false, lookup.isKnown);
    assert.equal(plan?.replacement ?? null, expected, `${source} → ${typed}`);
    if (plan) {
      assert.equal(document.lines[0].slice(plan.start.character, plan.end.character), typed);
      assert.equal(document.lines[0][plan.end.character], " ");
    }
  }
  clearSubtitleCorrectionOffer();
  document.lines[0] = label;
  for (const character of "чотбы ") assert.equal(append(document, 0, character), null);
});

test("an offered next word remains the typo reference for the same typed token", async () => {
  const document = documentAt(path.resolve("fixture.txt"));
  showOffer(document, 0, "", "обсуждение");
  for (const character of "босуждение") append(document, 0, character);
  rememberSubtitleCorrectionOffer(document, {
    completionText: "Босуждение",
    typedWord: "босуждение",
    line: 0, wordStart: label.length, character: document.lines[0].length,
  });
  const offer = append(document, 0, "?");
  const lookup = createRussianWordFormsLookup(() => [path.resolve(__dirname, "../resources/russian_word_forms.txt")]);
  const plan = await createSubtitleTypoCorrectionPlan(offer, () => false, lookup.isKnown);
  assert.equal(plan?.replacement, "обсуждение");
});

test("a different typed beginning needs a shared stem and a known completed word", async () => {
  const document = documentAt(path.resolve("fixture.txt"));
  const lookup = createRussianWordFormsLookup(() => [path.resolve(__dirname, "../resources/russian_word_forms.txt")]);
  const atCaret = (isKnown = lookup.isKnown) => completeSubtitleWordAfterDifferentPrefix(
    document, { line: 0, character: document.lines[0].length }, isKnown,
  );
  showOffer(document, 0, "", "призагружается");
  for (const letter of "переза") append(document, 0, letter);
  assert.equal(await atCaret(), null);
  for (const letter of "гру") append(document, 0, letter);
  assert.deepEqual(await atCaret(), {
    insertText: "жается", prefix: "перезагру", completionText: "перезагружается",
    appendOnly: true, subtitleSourceKey: "fixture-media",
  });
  assert.equal(await atCaret(async () => false), null);
  assert.equal(await atCaret(async () => {
    append(document, 0, "з");
    return true;
  }), null);
  assert.equal(await atCaret(), null);
});

test("only the typed spelling is checked and intervening edits are protected", async () => {
  const document = documentAt(path.resolve("fixture.txt"));
  const offer = completeOffer(document, "грантика", "гратника");
  const lookedUp = [];
  const plan = await createSubtitleTypoCorrectionPlan(offer, () => false, async (word) => {
    lookedUp.push(word);
    return false;
  });
  assert.deepEqual(lookedUp, ["гратника"]);
  assert.equal(plan?.replacement, "грантика");

  const protectedOffer = completeOffer(document, "грантика", "гратника");
  assert.equal(await createSubtitleTypoCorrectionPlan(protectedOffer, () => true, () => {
    assert.fail("A protected name or user-approved word should skip dictionary I/O");
  }), null);

  const staleOffer = completeOffer(document, "грантика", "гратника");
  const result = await createSubtitleTypoCorrectionPlan(staleOffer, () => false, async () => {
    document.lines[0] = label + "другое ";
    return false;
  });
  assert.equal(result, null);
  assert.equal(await createSubtitleTypoCorrectionPlan(
    completeOffer(document, "грантика", "гратника"), () => false, async () => null,
  ), null);
});

test("the Russian word-form lookup handles chunk boundaries, ё and a changed file", async () => {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-word-forms-"));
  try {
    const file = path.join(directory, "forms.txt");
    await fs.writeFile(file, `# Curated test dictionary\r\nабв\t|${"х".repeat(270_000)}|г|\r\nело\t|чка|`, "utf8");
    const lookup = createRussianWordFormsLookup(() => [file]);
    assert.equal(await lookup.isKnown("абвг"), true);
    assert.equal(await lookup.isKnown("Ёлочка"), true);
    assert.equal(await lookup.isKnown("ёлочки"), false);
    await fs.writeFile(file, "ело\t|чки|\n", "utf8");
    assert.equal(await lookup.isKnown("ёлочка"), null);
    assert.equal(await lookup.isKnown("ёлочки"), true);
  } finally {
    await fs.rm(directory, { recursive: true, force: true });
  }
});

const ahkExe = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");

test("approval needs two observations in one document and changes only the linked SRT", {
  skip: process.platform !== "win32" || !existsSync(ahkExe),
}, async () => {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "typemate-subtitle-approval-"));
  try {
    const job = { ...recording, subtitlePath: path.join(directory, "linked.srt") };
    const doc = documentAt(path.join(directory, "Работа.txt"));
    const otherDoc = documentAt(path.join(directory, "Другая.txt"));
    await saveSubtitleCorrection(observe(doc, 0, job), directory);
    await saveSubtitleCorrection(observe(doc, 1, job), directory);
    await saveSubtitleCorrection(observe(otherDoc, 0, job), directory);
    const srt = "1\r\n00:00:00,000 --> 00:00:02,200\r\nВайп и вайпа. ВАЙП!\r\n\r\n";
    await fs.writeFile(job.subtitlePath, srt, "utf8");
    await fs.writeFile(path.join(directory, "other.srt"), srt, "utf8");
    const script = String.raw`#Requires AutoHotkey v2
#Warn VarUnset, Off
#Include ${path.resolve(__dirname, "../includes/app_util.ahk")}
#Include ${path.resolve(__dirname, "../includes/subtitle_correction_suggestions.ahk")}

class BaseRules {
    #Include ${path.resolve(__dirname, "../includes/job_manager/transcript_cleanup.ahk")}
}

class JobManager extends BaseRules {
    static confirmed := []
    static reloadPath := ""
    static reloadContent := ""
    static TranscriptAutocorrectEntries() => this.confirmed
    static AddTranscriptAutocorrectRule(source, replacement, flags, applyToReady) {
        if applyToReady
            Fail("Approval must not use the all-jobs operation")
        this.confirmed.Push(this.TranscriptAutocorrectEntry(source, replacement))
        return { ok: true, message: "Сохранено" }
    }
    static Jobs() => [{ id: "fixture-job", file: A_Args[1] "\linked.srt" },
        { id: "other-job", file: A_Args[1] "\other.srt" }]
    static ActiveJob() => this.Jobs()[1]
    static SubtitlePathForJob(job) => job.file
    static UniqueBackupPath(file, label) => file ".backup"
    static WriteTextAtomic(file, text) => AppUtil.WriteTextAtomic(file, text)
    static SyncSubtitleSidecars(job, file) => true
    static PublishState() => true
    static WriteVSCodeSubtitleReloadRequest(file, content) {
        this.reloadPath := file
        this.reloadContent := content
    }
    static JoinText(values, separator := ", ") => AppUtil.JoinText(values, separator)
}

class AppPaths {
    static PersistentUserDataDir() => A_Args[1]
}
class HotstringEditor {
    static UrlDecode(value) => value
}
class AppController {
    static scheduled := false
    static ScheduleActiveSubtitleLoad(allowFallback) => this.scheduled := true
}
class AppErrorHandler {
    static Report(location, err) => Fail(location " " err.Message)
}
Fail(message) {
    FileAppend(message, "*")
    ExitApp(1)
}

list := SubtitleCorrectionSuggestions.Read()
if (list.Length != 1 || list[1].source != "вайп" || list[1].replacement != "вайб" || list[1].count != 2)
    Fail("Expected two occurrences for one document only")
if SubtitleCorrectionSuggestions.Approve(list[1].documentKey, "вайп", "другой").ok
    Fail("Approval must match the stored pair")
if (JobManager.confirmed.Length != 0)
    Fail("No rule may be written before approval")
result := SubtitleCorrectionSuggestions.Approve(list[1].documentKey, "вайп", "вайб")
if (!result.ok || JobManager.confirmed.Length != 1 || SubtitleCorrectionSuggestions.Read().Length != 0)
    Fail("The approved rule should remove the proposal")
if !AppController.scheduled
    Fail("Approval must schedule the VLC subtitle reload. " result.message)
linkedPath := A_Args[1] "\linked.srt"
if (JobManager.reloadPath != linkedPath || JobManager.reloadContent != FileRead(linkedPath, "UTF-8"))
    Fail("Approval must send VS Code the linked track and its updated contents. " result.message)
ExitApp(0)
`;
    const scriptPath = path.join(directory, "approve.ahk");
    await fs.writeFile(scriptPath, "\uFEFF" + script, "utf8");
    const result = spawnSync(ahkExe, ["/ErrorStdOut", scriptPath, directory], { windowsHide: true, encoding: "utf8", timeout: 15000 });
    assert.equal(result.status, 0, result.stderr || result.stdout || String(result.error || "Approval failed"));
    const updated = (await fs.readFile(job.subtitlePath, "utf8")).replace(/^\uFEFF/u, "");
    assert.equal(updated, srt.replace("Вайп", "Вайб").replace("ВАЙП", "ВАЙБ"));
    assert.equal(await fs.readFile(job.subtitlePath + ".backup", "utf8"), srt);
    assert.equal(await fs.readFile(path.join(directory, "other.srt"), "utf8"), srt);
  } finally {
    await fs.rm(directory, { recursive: true, force: true });
  }
});
