const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");

const repoRoot = path.resolve(__dirname, "..");
const cliPath = path.join(repoRoot, "scripts", "russian-morph-cli.py");
const libPath = path.join(repoRoot, "scripts", "russian_morph_lib.py");
const dialogPath = path.join(repoRoot, "includes", "find_replace_dialog.ahk");

function resolvePython() {
  if (process.env.TYPEMATE_PYTHON) {
    return process.env.TYPEMATE_PYTHON;
  }
  const markerPath = process.env.APPDATA
    ? path.join(process.env.APPDATA, "TypeMate", "Sage", "sage.ready")
    : "";
  if (markerPath && fs.existsSync(markerPath)) {
    const match = fs.readFileSync(markerPath, "utf8").replace(/^\uFEFF/u, "").match(/^python=(.+)$/mu);
    if (match && fs.existsSync(match[1].trim())) {
      return match[1].trim();
    }
  }
  return "python";
}

const pythonCommand = resolvePython();

test("dictionary additions expand attested forms without guessing names or acronyms", () => {
  const result = spawnSync(pythonCommand, ["-X", "utf8", "-c", `
import sys
sys.path.insert(0, ${JSON.stringify(path.dirname(libPath))})
import russian_morph_lib as morph
forms = morph.dictionary_forms
for word in ("Сауле", "Мырзайым", "Камила", "Алматы", "ОСМС", "Red Bull", "производетля"):
    assert forms(word) == [word], (word, forms(word))
if morph._dictionary_analyzer() is not None:
    assert {"Шымкенте", "Шымкентом"} <= set(forms("Шымкент"))
    assert {"синяя", "синее", "синими"} <= set(forms("синий"))
    assert {"футболку", "футболками"} <= set(forms("футболка"))
morph._dictionary_analyzer = lambda: None
assert forms("футболка") == ["футболка"]
assert forms("чекает") == ["чекает"]
`], { windowsHide: true, encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
});

test("personal vocabulary expands regular and colloquial verbs and rejects unrelated forms", (t) => {
  const result = spawnSync(pythonCommand, ["-X", "utf8", "-c", `
import sys
sys.path.insert(0, ${JSON.stringify(path.dirname(libPath))})
import russian_morph_lib as m
if m._dictionary_analyzer() is None:
    sys.exit(77)
forms = m.dictionary_forms
expected = set("чекать чекаю чекаешь чекает чекаем чекаете чекают чекал чекала чекало чекали чекай чекайте".split())
for word in expected:
    assert forms(word)[0] == word and set(forms(word)) == expected, (word, forms(word))
assert {"Чекаешь", "Чекать"} <= set(forms("Чекает"))
assert {"лайкать", "лайкаю"} <= set(forms("лайкает"))
assert "лайчу" not in forms("лайкает")
assert "смотрят" in forms("смотрю") and "смотрют" not in forms("смотрю")
assert "пишешь" in forms("пишу") and "писаю" not in forms("пишу")
assert forms("еду") == ["еду"]
assert forms("чекающий") == ["чекающий"]
assert forms("ЧЕКАЕТ") == ["ЧЕКАЕТ"]
assert "чекает" not in forms("чекаются")
`], { windowsHide: true, encoding: "utf8" });
  if (result.status === 77) return t.skip("rumorph is not installed");
  assert.equal(result.status, 0, result.stderr);
  const batch = spawnSync(pythonCommand, [cliPath, "dictionary-families"], {
    input: JSON.stringify(["чекаете", "чекает", "хайкинга", "хайкинг", "ОСМС"]), windowsHide: true, encoding: "utf8",
  });
  assert.equal(batch.status, 0, batch.stderr);
  const groups = JSON.parse(batch.stdout);
  assert.deepEqual(groups.map(([head]) => head).sort(), ["хайкинг", "чекать"]);
  assert.ok(groups.find(([head]) => head === "чекать").includes("чекаю"));
});

function runPropose(find, replacement) {
  const result = spawnSync(pythonCommand, [cliPath, "propose", find, replacement], {
    windowsHide: true,
    cwd: path.join(repoRoot, "scripts"),
    encoding: "utf8",
    timeout: 30000,
  });
  assert.equal(result.status, 0, result.stderr || result.stdout || "morph propose failed");
  return JSON.parse(result.stdout);
}

function runSimilar(findTerms, documentPath, limit = 5) {
  const result = spawnSync(pythonCommand, [cliPath, "similar", findTerms.join("||"), documentPath, String(limit)], {
    windowsHide: true,
    cwd: path.join(repoRoot, "scripts"),
    encoding: "utf8",
    timeout: 30000,
  });
  assert.equal(result.status, 0, result.stderr || result.stdout || "similar-word search failed");
  return JSON.parse(result.stdout);
}

test("find/replace dialog strips quotes and supports multi-find chips", () => {
  const source = fs.readFileSync(dialogPath, "utf8");
  assert.match(source, /function stripWrappingQuotes\(/u);
  assert.match(source, /function isFixedForeignReplacement\(/u);
  assert.match(source, /function canProposeWordForms\(/u);
  assert.doesNotMatch(source, /id='wordFormsAllInput'/u);
  assert.doesNotMatch(source, /wordFormsMeta/u);
  assert.match(source, /sources\.length === 1 \? \(preview\.selectable \? 'Словоформа' : 'Найти'\) : source/u);
  assert.match(source, /function parseFindTerms\(/u);
  assert.match(source, /function paintFindChips\(/u);
  assert.match(source, /function formatFindForm\(/u);
  assert.match(source, /function surfaceProposedWordForms\(/u);
  assert.match(source, /rawWordFormPairs/u);
  assert.match(source, /options\.matchCase[\s\S]*?preserveTypedCase\(template,\s*bare\)/u);
  assert.match(source, /name === 'matchCase' \|\| name === 'preserveCase'/u);
  assert.match(source, /placeholder='Найти'/u);
  assert.match(source, /findTermsPayload\(/u);
  assert.match(source, /split\(\/\[,;\]\+\/\)/u);
  assert.match(source, /StrSplit\(findBlob, "\|\|"\)/u);
  assert.match(source, /similar\|/u);
  assert.match(source, /similarSuggestions/u);
  assert.match(source, /sourceTerm/u);
  assert.match(source, /word-form-grid/u);
  assert.match(source, /word-form-cell/u);
  assert.match(source, /const occurrence = countMatches\(pair\.find\)/u);
  assert.match(source, /occurrence\.count > 0/u);
  assert.match(
    source,
    /encodeURIComponent\(findTermsPayload\(terms\)\)[\s\S]*?encodeURIComponent\(stripWrappingQuotes\(replacement\)\)/u,
  );
});

test("local similarity search ranks likely ASR spellings and skips ordinary inflections", () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-similar-"));
  const documentPath = path.join(tempDir, "sample.srt");
  try {
    fs.writeFileSync(
      documentPath,
      [
        "1",
        "00:00:00,000 --> 00:00:03,000",
        "экзодрил экзодрила экзобирель экзобирель экзодериль",
        "",
        "2",
        "00:00:03,000 --> 00:00:05,000",
        "совершенно другой препарат",
      ].join("\n"),
      "utf8",
    );
    const result = runSimilar(["экзодрил"], documentPath, 5);
    assert.equal(result.ok, true);
    assert.deepEqual(
      result.candidates.map((candidate) => candidate.word),
      ["экзодериль", "экзобирель"],
    );
    assert.equal(result.candidates[1].count, 2);
    assert.equal(result.candidates.some((candidate) => candidate.word === "экзодрила"), false);
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test("russian morph lib strips wrapping quotes before analysis", () => {
  const source = fs.readFileSync(libPath, "utf8");
  assert.match(source, /def strip_wrapping_quotes\(/u);
  assert.match(source, /def is_fixed_foreign_replacement\(/u);
  assert.match(source, /def _propose_fixed_replacement_pairs\(/u);
  assert.match(source, /def _propose_hyphen_compound_pairs\(/u);
  assert.match(source, /def is_cyrillic_compound_word\(/u);
  assert.match(source, /find_raw = strip_wrapping_quotes\(find or ""\)/u);
  assert.match(source, /replacement_raw = strip_wrapping_quotes\(replacement_input\)/u);
  assert.match(source, /def _should_force_technical_noun\(/u);
  assert.match(source, /def _should_use_feminine_a_noun\(/u);
  assert.match(source, /def _looks_like_full_adjective\(/u);
  assert.match(source, /def _feminine_a_noun_lexeme\(/u);
});

test("find/replace dialog keeps exact-form search and a compact word-form table", () => {
  const source = fs.readFileSync(dialogPath, "utf8");
  assert.match(source, /data-option='exactForm'/u);
  assert.match(source, /options\.exactForm/u);
  assert.match(source, /parts\.push\('e'\)/u);
  assert.match(source, /if \(options\.exactForm\)/u);
  assert.doesNotMatch(source, /data-option='regex'/u);
  assert.doesNotMatch(source, /options\.regex/u);
  assert.match(source, /Только введённая форма: не добавлять падежи и другие словоформы/u);
  assert.doesNotMatch(source, /class='word-forms-head'/u);
  assert.match(source, /targetHead\.textContent = 'Заменить на'/u);
  assert.match(source, /function countSelectedMatches\(/u);
  assert.match(source, /static OpenWithSeed\(/u);
  assert.match(source, /static TouchInlineCompletionSignal\(/u);
});

test("find/replace dialog shows the final table for a single non-morph replacement", () => {
  const source = fs.readFileSync(dialogPath, "utf8");
  assert.match(source, /function finalWordFormsPreview\(\)/u);
  assert.match(
    source,
    /const pairs = currentFindTerms\(\)\.map[\s\S]*?replacement: wrapLike\(template, bareReplacement, findForm\)/u,
  );
  assert.match(source, /const displayedWordForms = preview\.pairs/u);
  assert.match(source, /preview\.selectable \? 'Словоформа' : 'Найти'/u);
  assert.match(source, /word-form-cell--final/u);
});

test("find/replace dialog keeps tall word-form tables vertically scrollable", () => {
  const source = fs.readFileSync(dialogPath, "utf8");
  const sharedStyles = fs.readFileSync(path.join(repoRoot, "includes", "ui_webview.ahk"), "utf8");

  assert.match(source, /ThemedDialog\.WebViewDesignTokensCss\(\)/u);
  assert.match(
    sharedStyles,
    /static DialogShellCss\(\)[\s\S]*?html \{[\s\S]*?overflow-x:\s*hidden;[\s\S]*?overflow-y:\s*auto;[\s\S]*?overscroll-behavior:\s*contain;/u,
  );
  assert.match(
    source,
    /footer \{[\s\S]*?position:\s*sticky;[\s\S]*?bottom:\s*0;[\s\S]*?background:\s*var\(--bg\);/u,
  );
  assert.match(
    source,
    /\.word-forms-table \{[\s\S]*?overflow-x:\s*auto;[\s\S]*?overflow-y:\s*visible;/u,
  );
});

test("find/replace dialog has proper-case, typed-case and single-form replace toggles", () => {
  const source = fs.readFileSync(dialogPath, "utf8");
  assert.match(source, /data-option='properCase'/u);
  assert.match(source, /data-option='typedCase'/u);
  assert.match(source, /data-option='singleForm'/u);
  assert.match(source, /options\.properCase/u);
  assert.match(source, /options\.typedCase/u);
  assert.match(source, /parts\.push\('n'\)/u);
  assert.match(source, /parts\.push\('t'\)/u);
  assert.match(source, /parts\.push\('s'\)/u);
  assert.match(source, /function fixedReplacementSurface\(/u);
  assert.match(source, /function preserveTypedCase\(/u);
  assert.match(source, /function syncQuotedProperCase\(/u);
  assert.match(source, /quotedNow && !replacementWasQuoted && !options\.properCase/u);
  assert.match(source, /if \(options\.singleForm\)/u);
  assert.match(source, /Вставлять замену точно в том регистре, как она введена в поле/u);
  assert.match(source, /Одна форма замены: каждую выбранную словоформу/u);
});

test("find/replace dialog keeps ALL CAPS and Latin brand casing in wrapLike", () => {
  const source = fs.readFileSync(dialogPath, "utf8");
  assert.match(source, /function isFixedCasingReplacement\(/u);
  assert.match(source, /if \(isFixedCasingReplacement\(raw\)\)/u);
  assert.match(source, /ALL CAPS abbreviations \(FODMAP, ЖКТ\)/u);
});

test("morph preserve_case keeps internal brand capitals like ГлиДиа", () => {
  const result = runPropose("глидия", "ГлиДиа");
  assert.equal(result.ok, true);
  assert.ok(result.pairs.length >= 1, "expected at least the surface pair");
  assert.equal(result.replaceLemma, "ГлиДиа");
  assert.ok(
    result.pairs.some((pair) => String(pair.replacement) === "ГлиДиа"),
    `expected ГлиДиа in ${result.pairs.map((p) => p.replacement).join(", ")}`,
  );
});

test("cyrillic find to ALL CAPS Latin abbreviation keeps FODMAP casing", () => {
  const result = runPropose("фудмапти", "FODMAP");
  assert.equal(result.ok, true);
  assert.ok(result.pairs.length >= 1, "expected at least the surface pair");
  assert.equal(result.replaceLemma, "FODMAP");
  assert.ok(result.pairs.every((pair) => String(pair.replacement) === "FODMAP"));
  assert.ok(result.pairs.some((pair) => pair.find === "фудмапти"));
});

test("cyrillic find to english replacement maps all forms to the same token", () => {
  const result = runPropose("Астрозенека", "AstraZeneca");
  assert.equal(result.ok, true);
  assert.ok(result.pairs.length >= 5, `expected Russian cases, got ${result.pairs.length}`);
  assert.equal(result.replaceLemma, "AstraZeneca");

  const finds = result.pairs.map((pair) => pair.find);
  const replacements = result.pairs.map((pair) => String(pair.replacement));
  assert.ok(finds.includes("астрозенека"));
  assert.ok(finds.includes("астрозенеку"));
  assert.ok(finds.includes("астрозенекой") || finds.includes("астрозенекою"));
  assert.ok(replacements.every((value) => value === "AstraZeneca"));
});

test("quoted replacement still proposes word forms for autocorrect", () => {
  const bare = runPropose("глюканили", "Глюконил");
  const quoted = runPropose("глюканили", '"Глюконил"');
  const guillemets = runPropose("глюканили", "«Глюконил»");

  assert.equal(bare.ok, true);
  assert.ok(bare.pairs.length > 0, "bare replacement should propose forms");
  assert.equal(quoted.ok, true);
  assert.equal(quoted.pairs.length, bare.pairs.length);
  assert.equal(guillemets.ok, true);
  assert.equal(guillemets.pairs.length, bare.pairs.length);
  assert.equal(quoted.pairs[0].find, bare.pairs[0].find);
  assert.match(String(quoted.pairs[0].replacement), /^Глюконил/u);
});

test("morph propose works under Windows ANSI stdout encoding", () => {
  const env = { ...process.env, PYTHONIOENCODING: "cp1252", PYTHONUTF8: "0" };
  delete env.PYTHONLEGACYWINDOWSSTDIO;
  const result = spawnSync(pythonCommand, [cliPath, "propose", "виктоза", "Виктоза"], {
    windowsHide: true,
    cwd: path.join(repoRoot, "scripts"),
    encoding: "utf8",
    timeout: 30000,
    env,
  });
  assert.equal(result.status, 0, result.stderr || result.stdout || "morph propose failed under cp1252");
  const payload = JSON.parse(result.stdout);
  assert.equal(payload.ok, true);
  assert.ok(payload.pairs.length >= 5, `expected case forms, got ${payload.pairs.length}`);
  assert.ok(
    payload.pairs.every((pair) => !String(pair.label || "").includes("→")),
    "labels must stay ASCII-safe for Windows redirection",
  );
});

test("drug-like OOV replacement stays a noun, not a verb paradigm", () => {
  const result = runPropose("Дапоглифстан", "«Дапаглисан»");
  assert.equal(result.ok, true);
  assert.ok(result.pairs.length >= 5, `expected noun cases, got ${result.pairs.length}`);
  assert.equal(result.replaceLemma, "Дапаглисан");
  assert.equal(result.findLemma, "дапоглифстан");

  const finds = result.pairs.map((pair) => pair.find);
  const replacements = result.pairs.map((pair) => String(pair.replacement));
  assert.ok(finds.includes("дапоглифстан"));
  assert.ok(finds.includes("дапоглифстана"));
  assert.ok(finds.includes("дапоглифстаном"));
  assert.ok(replacements.includes("Дапаглисан"));
  assert.ok(replacements.includes("Дапаглисана"));
  assert.ok(replacements.includes("Дапаглисаном"));

  assert.equal(
    finds.some((form) => /ать$|аю$|аешь$|ает$|ают$|ай$/u.test(form)),
    false,
    `verb-like find forms: ${finds.join(", ")}`,
  );
  assert.equal(
    replacements.some((form) => /ать$|аю$|аешь$|ает$|ают$|ай$/iu.test(form)),
    false,
    `verb-like replacements: ${replacements.join(", ")}`,
  );
});

test("drug-like OOV find keeps typed base stem instead of Name lemma", () => {
  const result = runPropose("дапоглифсан", '"дапаглисан"');
  assert.equal(result.ok, true);
  assert.equal(result.findLemma, "дапоглифсан");
  assert.equal(String(result.replaceLemma).toLowerCase(), "дапаглисан");

  const finds = result.pairs.map((pair) => pair.find);
  const replacements = result.pairs.map((pair) => String(pair.replacement).toLowerCase());
  assert.equal(finds[0], "дапоглифсан");
  assert.ok(finds.includes("дапоглифсан"));
  assert.ok(finds.includes("дапоглифсана"));
  assert.ok(finds.includes("дапоглифсаном"));
  assert.ok(replacements.includes("дапаглисан"));
  assert.ok(replacements.includes("дапаглисана"));
  assert.equal(
    finds.some((form) => /аа|аом$|аы$|аов$|аам$|аами$|аах$/u.test(form)),
    false,
    `doubled-stem find forms: ${finds.join(", ")}`,
  );
});

test("known verbs keep conjugation paradigms", () => {
  const result = runPropose("дилать", "делать");
  assert.equal(result.ok, true);
  const finds = result.pairs.map((pair) => pair.find);
  assert.ok(finds.includes("дилать"));
  assert.ok(finds.includes("дилает"));
  assert.equal(finds.includes("делатя"), false);
  assert.equal(
    result.pairs.some((pair) => pair.find === pair.replacement),
    false,
    "identity pairs must not be proposed",
  );
});

test("same-lemma find/replace keeps only the typed non-identity correction", () => {
  const beds = runPropose("койки", "коек");
  assert.equal(beds.ok, true);
  assert.equal(beds.pairs.length, 1);
  assert.equal(beds.pairs[0].find, "койки");
  assert.equal(beds.pairs[0].replacement, "коек");

  const typo = runPropose("койк", "коек");
  assert.equal(typo.ok, true);
  assert.equal(typo.pairs.length, 1);
  assert.equal(typo.pairs[0].find, "койк");
  assert.equal(typo.pairs[0].replacement, "коек");

  const identity = runPropose("делать", "делать");
  assert.equal(identity.ok, true);
  assert.equal(identity.pairs.length, 0);

  const casing = runPropose("гликизит", "Гликизит");
  assert.equal(casing.ok, true);
  assert.ok(casing.pairs.length >= 5, `expected case forms, got ${casing.pairs.length}`);
  assert.equal(casing.pairs[0].find, "гликизит");
  assert.equal(casing.pairs[0].replacement, "Гликизит");
  assert.equal(
    casing.pairs.some((pair) => pair.find === pair.replacement),
    false,
    "identity pairs must not be proposed",
  );
});

test("feminine -а technical nouns keep feminine instrumental, not masculine -ом", () => {
  const result = runPropose("ластаза", "эластаза");
  assert.equal(result.ok, true);
  assert.equal(String(result.replaceLemma).toLowerCase(), "эластаза");
  assert.equal(String(result.findLemma).toLowerCase(), "ластаза");

  const replacements = result.pairs.map((pair) => String(pair.replacement).toLowerCase());
  const finds = result.pairs.map((pair) => pair.find);
  assert.ok(replacements.includes("эластазой"), `missing эластазой in ${replacements.join(", ")}`);
  assert.ok(finds.includes("ластазой"), `missing ластазой in ${finds.join(", ")}`);
  assert.equal(
    replacements.includes("эластазом"),
    false,
    `masculine instrumental should not appear: ${replacements.join(", ")}`,
  );
  assert.equal(
    finds.includes("ластазом"),
    false,
    `masculine instrumental find should not appear: ${finds.join(", ")}`,
  );
});

test("OOV -а names like Senna use feminine noun paradigm, not hard-masc endings", () => {
  const result = runPropose("сена", '"Сенна"');
  assert.equal(result.ok, true);
  assert.equal(String(result.replaceLemma), "Сенна");
  assert.equal(String(result.findLemma).toLowerCase(), "сена");

  const byFind = Object.fromEntries(result.pairs.map((pair) => [pair.find, String(pair.replacement)]));
  assert.equal(byFind.сена, "Сенна");
  assert.equal(byFind.сену, "Сенну");
  assert.equal(byFind.сены, "Сенны");
  assert.equal(byFind.сене, "Сенне");
  assert.ok(byFind.сеной === "Сенной" || byFind.сеною === "Сенною");

  const finds = result.pairs.map((pair) => pair.find);
  const replacements = result.pairs.map((pair) => String(pair.replacement));
  assert.equal(
    finds.some((form) => /аа|аом$|аы$|аов$|аам$|аами$|аах$|ау$/u.test(form)),
    false,
    `doubled-stem find forms: ${finds.join(", ")}`,
  );
  assert.equal(
    replacements.some((form) => /аа|аом$|аы$|аов$|аам$|аами$|аах$|ау$/iu.test(form)),
    false,
    `doubled-stem replacements: ${replacements.join(", ")}`,
  );
});

test("OOV full adjectives keep ADJF paradigm, not feminine -а noun garbage", () => {
  const result = runPropose("усадозексихоловую", "урсодезоксихолевую");
  assert.equal(result.ok, true);
  assert.equal(String(result.replaceLemma).toLowerCase(), "урсодезоксихолевый");
  assert.equal(String(result.findLemma).toLowerCase(), "усадозексихоловый");

  const byFind = Object.fromEntries(
    result.pairs.map((pair) => [pair.find, String(pair.replacement).toLowerCase()]),
  );
  assert.equal(byFind["усадозексихоловую"], "урсодезоксихолевую");
  assert.equal(byFind["усадозексихоловая"], "урсодезоксихолевая");
  assert.equal(byFind["усадозексихоловой"], "урсодезоксихолевой");
  assert.equal(byFind["усадозексихоловых"], "урсодезоксихолевых");
  assert.equal(byFind["усадозексихоловым"], "урсодезоксихолевым");
  assert.equal(byFind["усадозексихоловыми"], "урсодезоксихолевыми");

  const replacements = result.pairs.map((pair) => String(pair.replacement).toLowerCase());
  assert.equal(
    replacements.some((form) => /холеву(я|и|й|ям|ями)$/u.test(form)),
    false,
    `feminine-noun garbage leaked: ${replacements.join(", ")}`,
  );
});

test("nominative OOV adjective typo still maps document accusative forms", () => {
  const result = runPropose("урсодизоксилохевая", "урсодезоксихолевая");
  assert.equal(result.ok, true);
  const byFind = Object.fromEntries(
    result.pairs.map((pair) => [pair.find, String(pair.replacement).toLowerCase()]),
  );
  assert.equal(byFind["урсодизоксилохевая"], "урсодезоксихолевая");
  assert.equal(byFind["урсодизоксилохевую"], "урсодезоксихолевую");
  assert.equal(byFind["урсодизоксилохевой"], "урсодезоксихолевой");
});

test("OOV -а accusative recovers nominative lemma instead of adjective paradigm", () => {
  const result = runPropose("сену", '"Сенну"');
  assert.equal(result.ok, true);
  assert.equal(String(result.replaceLemma), "Сенна");

  const byFind = Object.fromEntries(result.pairs.map((pair) => [pair.find, String(pair.replacement)]));
  assert.equal(byFind.сена, "Сенна");
  assert.equal(byFind.сену, "Сенну");
  assert.equal(
    result.pairs.some((pair) => /сенн(ый|ого|ому|ым|ом|ая|ую)/iu.test(String(pair.replacement))),
    false,
    `adjective paradigm leaked: ${result.pairs.map((p) => p.replacement).join(", ")}`,
  );
});

test("known short participles still expand through their verb lemma", () => {
  const result = runPropose("написон", "написан");
  assert.equal(result.ok, true);
  assert.equal(result.replaceLemma.toLowerCase(), "написать");
  const finds = result.pairs.map((pair) => pair.find);
  assert.ok(finds.includes("написон") || finds.includes("написоть"));
  assert.ok(finds.some((form) => form.includes("напис")));
  const replacements = result.pairs.map((pair) => String(pair.replacement).toLowerCase());
  assert.ok(replacements.includes("написать"));
  assert.ok(replacements.includes("написал") || replacements.includes("напишу"));
  assert.equal(
    result.pairs.some((pair) => pair.find === pair.replacement),
    false,
    "identity pairs must not be proposed",
  );
});

test("hyphenated find maps declined last segments onto a fixed city name", () => {
  const result = runPropose("алма-ата", "Алматы");
  assert.equal(result.ok, true);
  assert.ok(result.pairs.length >= 3, `expected compound cases, got ${result.pairs.length}`);
  const finds = result.pairs.map((pair) => pair.find);
  assert.ok(finds.includes("алма-ата"));
  assert.ok(finds.includes("алма-ату") || finds.includes("алма-ате") || finds.includes("алма-аты"));
  assert.ok(result.pairs.every((pair) => String(pair.replacement) === "Алматы"));
  assert.equal(
    finds.some((form) => /^алм[аы]-/u.test(form) && !form.startsWith("алма-")),
    false,
    `prefix must stay fixed: ${finds.join(", ")}`,
  );
});

test("hyphenated adjectives inflect only the last segment", () => {
  const result = runPropose("бело-красный", "бело-синий");
  assert.equal(result.ok, true);
  assert.ok(result.pairs.length >= 5, `expected adjective forms, got ${result.pairs.length}`);
  const finds = result.pairs.map((pair) => pair.find);
  const replacements = result.pairs.map((pair) => String(pair.replacement).toLowerCase());
  assert.ok(finds.includes("бело-красный"));
  assert.ok(finds.includes("бело-красного") || finds.includes("бело-красному"));
  assert.ok(replacements.includes("бело-синий"));
  assert.ok(replacements.includes("бело-синего") || replacements.includes("бело-синему"));
  assert.ok(replacements.includes("бело-синяя") || replacements.includes("бело-синюю"));
  assert.equal(
    finds.some((form) => form.startsWith("белая-") || form.startsWith("белой-") || form.startsWith("белого-")),
    false,
    `must not inflect the left segment: ${finds.join(", ")}`,
  );
  assert.equal(
    replacements.some((form) => form.startsWith("белая-") || form.startsWith("белой-") || form.startsWith("синего-")),
    false,
    `must not inflect the left replacement segment: ${replacements.join(", ")}`,
  );
});
