const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const {
  normalizeAutocorrectReplacementQuotes,
  normalizeAutocorrectReplacement,
  normalizeAutocorrectLetterCase,
  readTranscriptAutocorrectRules,
  findAutocorrectIssues,
} = require("../vscode-extension/typemate-vscode/lib/transcript-autocorrect-problems");

test("quoted autocorrect replacements become titled guillemets", () => {
  assert.equal(normalizeAutocorrectReplacementQuotes('"гликлазид"'), "«Гликлазид»");
  assert.equal(normalizeAutocorrectReplacement('"гликлазид"'), "«Гликлазид»");
  assert.equal(normalizeAutocorrectReplacement('"еЛоЧкой"'), "«Елочкой»");
  assert.equal(normalizeAutocorrectReplacement("«гликлазид»"), "«Гликлазид»");
});

test("editor suggestions respect saved rule flags and leave topic rules to the subtitle pipeline", (t) => {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-editor-rules-"));
  t.after(() => fs.rmSync(temporary, { recursive: true, force: true }));
  const data = path.join(temporary, "TypeMate");
  fs.mkdirSync(data);
  fs.writeFileSync(path.join(data, "transcript_autocorrect_rules.txt"), [
    "оффлайн => офлайн\t[i,w,p]",
    "ЛЕНОВО => Lenovo\t[c,w,n]",
    "сизо => СИЗО\t[i,w,t]",
    "^ => пусто\t[i,r]",
    ";#group id=scoped lemma=Проба topics=Медицина",
    "проба => Проверка\t[i,w,p]",
    ";#endgroup",
    "фраза => текст\t[i,w,p]\ttopics=Интервью",
  ].join("\n"));
  const rules = readTranscriptAutocorrectRules({ APPDATA: temporary });
  const text = "Оффлайн ЛЕНОВО леново сизо проба фраза.";
  assert.deepEqual(findAutocorrectIssues(text, rules).map(({ fragment, replacement }) => [fragment, replacement]), [
    ["Оффлайн", "Офлайн"], ["ЛЕНОВО", "Lenovo"], ["сизо", "СИЗО"],
  ]);
});

test("erratic autocorrect casing is flattened", () => {
  assert.equal(normalizeAutocorrectLetterCase("еЛоЧкой"), "елочкой");
  assert.equal(normalizeAutocorrectReplacement("еЛоЧкой"), "елочкой");
  assert.equal(normalizeAutocorrectReplacement("Гликлазид"), "Гликлазид");
  assert.equal(normalizeAutocorrectReplacement("ГЛИКЛАЗИД"), "ГЛИКЛАЗИД");
});
