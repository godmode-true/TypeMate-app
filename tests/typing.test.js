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

const {
  captureWrongLayoutCandidate,
  createWrongLayoutCorrectionPlan,
} = require("../vscode-extension/typemate-vscode/lib/wrong-layout-correction");
const {
  buildProfileNormalizationEdits,
  compileProfileRules,
} = require("../vscode-extension/typemate-vscode/lib/transcriber-editor-profile");
const { createSaveLineNormalizer } = require("../vscode-extension/typemate-vscode/lib/editor-event-handlers");

function layoutCandidate(line, character = line.length - 1, options = {}) {
  const document = { ...textDocument([line]), languageId: "plaintext", uri: { scheme: "file" }, ...options };
  const event = { document, contentChanges: [insertionChange(0, character, " ")] };
  return { document, candidate: captureWrongLayoutCandidate(event) };
}

test("wrong keyboard layout preserves case and recognizes short words after a previous conversion", () => {
  const first = layoutCandidate("Это Зщцук ");
  const classify = (word) => word.toLowerCase() === "гз" ? "known" : "unknown";
  const options = { russianWordStatus: classify };
  const firstPlan = createWrongLayoutCorrectionPlan(first.document, first.candidate, null, options);
  assert.deepEqual(firstPlan, {
    start: { line: 0, character: 4 },
    end: { line: 0, character: 9 },
    replacement: "Power",
  });

  const second = layoutCandidate("Это Зщцук Гз. ");
  const changedDocument = { ...second.document, lineAt: () => ({ text: "Это Power Гз. " }) };
  const previous = { ...firstPlan.start, word: "Power" };
  assert.equal(createWrongLayoutCorrectionPlan(changedDocument, second.candidate, previous, options).replacement, "Up");
  assert.equal(createWrongLayoutCorrectionPlan(changedDocument, second.candidate, null, options), null);
  assert.equal(createWrongLayoutCorrectionPlan(changedDocument, second.candidate, previous, { russianWordStatus: () => "protected" }), null);
  assert.equal(createWrongLayoutCorrectionPlan(changedDocument, second.candidate, previous, { russianWordStatus: () => "loading" }), null);

  const third = layoutCandidate("Это Power Up фтв ");
  const previousUp = { line: 0, character: 10, word: "Up" };
  assert.equal(createWrongLayoutCorrectionPlan(third.document, third.candidate, previousUp, options).replacement, "and");
});

test("wrong keyboard layout requires a typed word boundary and an unchanged plain-text token", () => {
  assert.equal(layoutCandidate("https://зщцук ").candidate, null);
  assert.equal(layoutCandidate("зщцукрапгщвайлщжэзамгхвапшгнпеыаввпсмукз ").candidate, null);
  assert.equal(layoutCandidate("зщцук ", 5, { languageId: "javascript" }).candidate, null);
  const { document, candidate } = layoutCandidate("зщцук ");
  assert.equal(captureWrongLayoutCandidate({ document, reason: 1, contentChanges: [insertionChange(0, 5, " ")] }), null);
  assert.equal(captureWrongLayoutCandidate({ document, contentChanges: [insertionChange(0, 0, "зщцук гз ")] }), null);
  const unknown = { russianWordStatus: () => "unknown" };
  assert.equal(createWrongLayoutCorrectionPlan({ ...document, lineAt: () => ({ text: "друго слово" }) }, candidate, null, unknown), null);
  assert.equal(createWrongLayoutCorrectionPlan(document, candidate, null, { russianWordStatus: () => "known" }), null);
  const lonely = layoutCandidate("Гз ");
  assert.equal(createWrongLayoutCorrectionPlan(lonely.document, lonely.candidate, null, unknown), null);
});

test("layout correction preserves written punctuation and short Russian abbreviations", () => {
  const options = { russianWordStatus: () => "known" };
  for (const mark of [".", ",", "!", "?", ":", ";", "…", "!»"]) {
    const text = `Game гз${mark} `;
    const { document, candidate } = layoutCandidate(text);
    const plan = createWrongLayoutCorrectionPlan(document, candidate, null, options);
    assert.equal(text.slice(0, plan.start.character) + plan.replacement + text.slice(plan.end.character), `Game up${mark} `);
  }
  for (const text of ["Game ГЗ. ", "Это гз. ", "Game гз "]) {
    const { document, candidate } = layoutCandidate(text);
    assert.equal(createWrongLayoutCorrectionPlan(document, candidate, null, options), null);
  }
});

test("layout correction combines with the comma gesture and recognizes brand and catalog terms", () => {
  const correction = (text, options) => {
    const { document, candidate } = layoutCandidate(text);
    return createWrongLayoutCorrectionPlan(document, candidate, null, options)?.replacement;
  };
  const commaOptions = { allowStandaloneUp: true, russianWordStatus: () => "known" };
  assert.equal(correction("гз ", commaOptions), "up");
  assert.equal(correction("Гз ", commaOptions), "Up");
  assert.equal(correction("ГЗ ", commaOptions), undefined);
  assert.equal(correction("гз ", { ...commaOptions, russianWordStatus: () => "protected" }), undefined);
  const englishOptions = { russianWordStatus: () => "unknown" };
  assert.equal(correction("«Зузыш» ", englishOptions), "Pepsi");
  assert.equal(correction("2ПШЫ ", englishOptions), "2GIS");
  assert.equal(correction("Сщсф-Сщдф ", englishOptions), "Coca-Cola");
  assert.equal(correction("Лфызшюля ", englishOptions), "Kaspi.kz");
  assert.equal(correction("Лщкяштлф ", englishOptions), "Korzinka");
  assert.equal(correction("Лфкфлщд ", englishOptions), "Karakol");
  assert.equal(correction("Кув Игдд ", englishOptions), "Red Bull");
  assert.equal(correction("Кув Игдд ", { russianWordStatus: (word) => word === "Кув" ? "protected" : "unknown" }), "Bull");
  assert.equal(correction("США ", { russianWordStatus: () => "known" }), undefined);
  assert.equal(correction("Ыгзукщвщк ", { ...englishOptions, isCatalogTitleWord: (word) => word === "superodor" }), "Superodor");
});

test("layout correction uses letter sequences for Russian and English words outside the vocabulary", () => {
  const unknown = { russianWordStatus: () => "unknown" };
  for (const [text, replacement] of [
    ["Это j,kfrjvthysq ", "облакомерный"],
    ["Это Ыгзукщвщк ", "Superodor"],
    ["Это зшчудскфае ", "pixelcraft"],
  ]) {
    const { document, candidate } = layoutCandidate(text);
    assert.equal(createWrongLayoutCorrectionPlan(document, candidate, null, unknown)?.replacement, replacement);
  }
  const known = { russianWordStatus: () => "known" };
  const { document, candidate } = layoutCandidate("Она сказала «Ghbdtn!» ");
  const plan = createWrongLayoutCorrectionPlan(document, candidate, null, known);
  const text = document.lineAt(0).text;
  assert.equal(text.slice(0, plan.start.character) + plan.replacement + text.slice(plan.end.character), "Она сказала «Привет!» ");
  for (const text of ["Слово morning ", "Тест quartzmerchant ", "Ссылка https://ghbdtn ", "Ссылка ghbdtn@example.net ", "Код XQJ-123 "]) {
    const { document, candidate } = layoutCandidate(text);
    assert.equal(createWrongLayoutCorrectionPlan(document, candidate, null, known), null);
  }
});


test("em dash correction replaces hyphen only after whitespace", () => {
  assert.equal(
    api.createEmDashCorrectionPlan(textDocument([" -"]), insertionChange(0, 1, "-")).replacement,
    api.EM_DASH,
  );
  assert.equal(
    api.createEmDashCorrectionPlan(textDocument(["текст -"]), insertionChange(0, 6, "-")).replacement,
    api.EM_DASH,
  );
  assert.equal(api.emDashCorrectionReplacement("текст - ", 6), api.EM_DASH);
  assert.equal(api.shouldReplaceHyphenWithEmDash("кто-", 4), false);
  assert.equal(api.createEmDashCorrectionPlan(textDocument(["кто-"]), insertionChange(0, 4, "-")), null);
  assert.equal(api.createEmDashCorrectionPlan(textDocument(["(01:22:56-"]), insertionChange(0, 11, "-")), null);
  assert.equal(api.createEmDashCorrectionPlan(textDocument(["-"]), insertionChange(0, 0, "-")), null);
});

test("ellipsis correction replaces three typed periods with a single ellipsis", () => {
  assert.deepEqual(api.createEllipsisCorrectionPlan(textDocument(["..."]), insertionChange(0, 2, ".")), {
    start: { line: 0, character: 0 },
    end: { line: 0, character: 3 },
    replacement: api.ELLIPSIS,
    cursor: { line: 0, character: 1 },
  });
  assert.deepEqual(api.createEllipsisCorrectionPlan(textDocument(["Привет..."]), insertionChange(0, 8, ".")), {
    start: { line: 0, character: 6 },
    end: { line: 0, character: 9 },
    replacement: api.ELLIPSIS,
    cursor: { line: 0, character: 7 },
  });
  assert.equal(api.createEllipsisCorrectionPlan(textDocument([".."]), insertionChange(0, 1, ".")), null);
  assert.equal(api.createEllipsisCorrectionPlan(textDocument(["..."]), insertionChange(0, 0, ".")), null);
});

test("save ellipsis normalization fixes pasted and mixed punctuation variants", () => {
  const source = "Нет, не всегда. Нет, не всегда... Нет, потому что...? Правда?… Точно...!";
  const expected = "Нет, не всегда. Нет, не всегда… Нет, потому что?.. Правда?.. Точно!..";

  assert.equal(api.normalizeEllipsisPunctuationInText(source), expected);
  assert.equal(api.normalizeEllipsisPunctuationInText("Уже правильно… Вопрос?.. Ответ!.."), "Уже правильно… Вопрос?.. Ответ!..");

  class SaveRange {
    constructor(startLine, startCharacter, endLine, endCharacter) {
      this.start = { line: startLine, character: startCharacter };
      this.end = { line: endLine, character: endCharacter };
    }
  }
  const SaveTextEdit = {
    replace(range, newText) {
      return { range, newText };
    },
  };
  const edits = api.buildEllipsisNormalizationTextEdits(
    textDocument([source]),
    SaveTextEdit,
    SaveRange,
  );

  let applied = source;
  for (const edit of [...edits].reverse()) {
    applied =
      applied.slice(0, edit.range.start.character) +
      edit.newText +
      applied.slice(edit.range.end.character);
  }
  assert.equal(applied, expected);
});

function expectOuterQuote(prefix, suffix, expected, label = "") {
  assert.equal(
    api.resolveRussianQuoteReplacement(prefix, suffix, '"'),
    expected,
    label || `prefix="${prefix}" suffix="${suffix}"`,
  );
}

function expectInnerNormalized(input, expected, label = "") {
  assert.equal(
    api.normalizeInnerRussianQuotesInText(input),
    expected,
    label || `input="${input}"`,
  );
}

test("Russian quotes instantly convert straight quotes to guillemets outside speech", () => {
  expectOuterQuote("Карлыгаш: Он сказал: ", "", "«");
  expectOuterQuote("просто текст ", "", "«");
  expectOuterQuote("Модератор: не работает. Вы сказали, ", "", "«");
  expectOuterQuote("Тербинафил", "", "»");
  expectOuterQuote("препарат Тербинафил", ",", "»");
  expectOuterQuote("препарат Тербинафил", " применяется", "»");
  expectOuterQuote("Айзере: Он сказал: «Нет, потому что я так решил", "", "»");
  expectOuterQuote('Он сказал: "Hello', "ello", null);
});

test("Russian quotes leave straight quotes inside guillemets for post-factum normalization", () => {
  const innerOpen = api.RUSSIAN_INNER_OPENING_QUOTE;
  const innerClose = api.RUSSIAN_INNER_CLOSING_QUOTE;
  expectOuterQuote("Жанара: Он сказал: «Я кушаю только ", "", innerOpen);
  expectOuterQuote('Жанара: Он сказал: «Я кушаю только "Барни', "", innerClose);
  expectOuterQuote("Карлыгаш: «Я ", "Милку", innerOpen);
  expectOuterQuote("Карлыгаш: «Нет, потому что всегда так,", "", innerOpen);
});

test("Russian quote inner normalization converts straight quotes inside guillemets", () => {
  const open = api.RUSSIAN_INNER_OPENING_QUOTE;
  const close = api.RUSSIAN_INNER_CLOSING_QUOTE;
  const barneyLine = 'Жанара: Он сказал: «Я кушаю только "Барни"';
  expectInnerNormalized(barneyLine, barneyLine.replace('"Барни"', `${open}Барни${close}`));
  expectInnerNormalized(
    'Интервьюer: Нет, он сказал: «Я не знаю, я люблю "Барни", потому что так»',
    `Интервьюer: Нет, он сказал: «Я не знаю, я люблю ${open}Барни${close}, потому что так»`,
  );
  expectInnerNormalized(
    'сказал: «текст "цитата"',
    `сказал: «текст ${open}цитата${close}`,
  );
  expectInnerNormalized(
    '«Я "Милку" не пробовал»',
    `«Я ${open}Милку${close} не пробовал»`,
  );
  expectInnerNormalized('просто "текст"', "просто «текст»");
});

test("Russian quote normalization fixes mismatched and straight outer titles", () => {
  const open = api.RUSSIAN_INNER_OPENING_QUOTE;
  const close = api.RUSSIAN_INNER_CLOSING_QUOTE;
  assert.equal(api.normalizeRussianQuotesInText('препарат "Джардинс",'), "препарат «Джардинс»,");
  assert.equal(api.normalizeRussianQuotesInText('препарат "Траженту»,'), "препарат «Траженту»,");
  assert.equal(api.normalizeRussianQuotesInText('«Траженту"'), "«Траженту»");
  assert.equal(api.normalizeRussianQuotesInText('Тербинафил"'), "Тербинафил»");
  assert.equal(api.normalizeRussianQuotesInText('Тербинафил" применяется'), "Тербинафил» применяется");
  assert.equal(
    api.normalizeRussianQuotesInText('назначаю часто "Траженту» препарат.'),
    "назначаю часто «Траженту» препарат.",
  );
  assert.equal(
    api.normalizeRussianQuotesInText('Он сказал: «Я люблю "Милку" и "Барни"»'),
    `Он сказал: «Я люблю ${open}Милку${close} и ${open}Барни${close}»`,
  );
  assert.equal(api.normalizeRussianQuotesInText("уже «нормально»"), null);
});

test("save normalization capitalizes sentence starts without changing text offsets", () => {
  const source = 'Acino («Метформин» и «Глюкофаж»). и наши конечно же. еще пример.';
  const expected = 'Acino («Метформин» и «Глюкофаж»). И наши конечно же. Еще пример.';

  assert.equal(api.normalizeSentenceInitialCapitalizationInText(source), expected);

  class SaveRange {
    constructor(startLine, startCharacter, endLine, endCharacter) {
      this.start = { line: startLine, character: startCharacter };
      this.end = { line: endLine, character: endCharacter };
    }
  }
  const SaveTextEdit = {
    replace(range, newText) {
      return { range, newText };
    },
  };
  const edits = api.buildStableSaveNormalizationTextEdits(
    textDocument([source]),
    SaveTextEdit,
    SaveRange,
    { normalizeCapitalization: true },
  );

  assert.ok(edits.length > 0);
  for (const edit of edits) {
    assert.equal(edit.range.end.character - edit.range.start.character, edit.newText.length);
  }

  let applied = source;
  for (const edit of [...edits].reverse()) {
    applied =
      applied.slice(0, edit.range.start.character) +
      edit.newText +
      applied.slice(edit.range.end.character);
  }
  assert.equal(applied, expected);
  assert.equal(applied.length, source.length);
});

test("profile save rules keep CRLF atomic and finish new sentence starts", () => {
  const { findInCurrentFile } = require("../resources/vscode/transcriber-profile.json").settings;
  const eol = "\r\n";
  const firstTimecode = "00:00:00,000 --> 00:00:03,000";
  const secondTimecode = "00:00:03,000 --> 00:00:05,000";
  const source = ["1", firstTimecode, "  Ну,   Нету номер 17.", "", "", "", "2", secondTimecode,
    "  Вот пример.", ""].join(eol);
  const edits = buildProfileNormalizationEdits(
    source, compileProfileRules(findInCurrentFile.srtNormalize), eol,
    createSaveLineNormalizer({ languageId: "srt" }),
  );
  assert.ok(edits.length > 0);
  let result = source;
  for (const { start, end, text } of edits.reverse()) {
    assert.notEqual(source.slice(start - 1, start + 1), eol);
    assert.notEqual(source.slice(end - 1, end + 1), eol);
    assert.ok(!source.slice(start, end).includes("-->"), "timecode ranges stay untouched");
    result = result.slice(0, start) + text + result.slice(end);
  }
  assert.equal(result, ["1", firstTimecode, "Нет №17.", "2", secondTimecode, "Пример."].join(eol));
});

test("a profile save emits no change when an existing inner quote is restored", () => {
  const { findInCurrentFile } = require("../resources/vscode/transcriber-profile.json").settings;
  const source = 'Она сказала: «Мне нравится „Пепси”». Как вам?..';
  const rules = compileProfileRules(findInCurrentFile.textNormalize);
  const normalizeLine = createSaveLineNormalizer({ languageId: "plaintext" });
  assert.deepEqual(buildProfileNormalizationEdits(source, rules, "\n", normalizeLine), []);
});

test("Russian quote outer close still applies instantly inside guillemets", () => {
  expectOuterQuote("Нурсулu: «Мне кажется", "", "»");
  expectOuterQuote("Айсулu: Нет. Он сказал: «Мечта", "", "»");
  const fullLine =
    'Интервьюer: Нет, он сказал: «Я не знаю, я люблю "Барни", потому что так';
  expectOuterQuote(fullLine, "", "»");
});

test("Russian quote closes outer guillemet after balanced inner pair", () => {
  const innerOpen = api.RUSSIAN_INNER_OPENING_QUOTE;
  const innerClose = api.RUSSIAN_INNER_CLOSING_QUOTE;
  expectOuterQuote(`${api.OUTER_OPEN}${innerOpen}${innerClose}`, "", api.OUTER_CLOSE);
  expectInnerNormalized(`${api.OUTER_OPEN}${innerOpen}${innerClose}"`, `${api.OUTER_OPEN}${innerOpen}${innerClose}${api.OUTER_CLOSE}`);
});

test("Russian quote nesting tracks inner quote parity", () => {
  assert.deepEqual(api.scanRussianQuoteState('сказал: «текст "цитата"'), {
    outerDepth: 1,
    innerOpen: false,
  });
  assert.deepEqual(api.scanRussianQuoteState('сказал: «текст "цитата'), {
    outerDepth: 1,
    innerOpen: true,
  });
});

test("Russian quotes support multiple inner titles inside direct speech", () => {
  const innerOpen = api.RUSSIAN_INNER_OPENING_QUOTE;
  const innerClose = api.RUSSIAN_INNER_CLOSING_QUOTE;
  expectOuterQuote(`Карлыгаш: ${api.OUTER_OPEN}Я люблю ${innerOpen}Милку${innerClose} и `, "", innerOpen);
  expectOuterQuote(
    `Карлыгаш: ${api.OUTER_OPEN}Я люблю ${innerOpen}Милку${innerClose} и ${innerOpen}Милкивей`,
    "",
    innerClose,
  );
  expectOuterQuote(
    `Карлыгаш: ${api.OUTER_OPEN}Я люблю ${innerOpen}Милку${innerClose} и ${innerOpen}Милкивей${innerClose}`,
    "",
    api.OUTER_CLOSE,
  );
  expectInnerNormalized(
    `${api.OUTER_OPEN}Я люблю "Милку" и "Милкивей"`,
    `${api.OUTER_OPEN}Я люблю ${innerOpen}Милку${innerClose} и ${innerOpen}Милкивей${innerClose}`,
  );
});

test("Russian quote consecutive direct speech stays instant outside guillemets", () => {
  const firstClose = 'Нурсулu: он сказал: «Я не знаю, "Я люблю", потому что';
  expectOuterQuote(firstClose, "", "»");
  expectOuterQuote("Карлыгаш: : Но что делать мне? ", "", "«");
  expectOuterQuote('Карлыгаш: : Но что делать мне? "Я не думаю', ", —", "»");
});

const {
  buildRussianKeyboardLayoutScript,
  RUSSIAN_KEYBOARD_LANG_ID,
} = require("../vscode-extension/typemate-vscode/lib/keyboard-layout");

test("keyboard layout detection script targets Russian LANGID 0x419", () => {
  assert.equal(RUSSIAN_KEYBOARD_LANG_ID, 0x419);
  const script = buildRussianKeyboardLayoutScript();
  assert.match(script, /-eq 1049\b/u);
  assert.doesNotMatch(script, /-eq 419\b/u);
  assert.match(script, /Add-Type -TypeDefinition/u);
});

const Module = require("node:module");
const typingLibDir = path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib");

function clearLibModule(moduleName) {
  delete require.cache[require.resolve(path.join(typingLibDir, `${moduleName}.js`))];
}

async function runRussianQuoteTypingCorrection(linePrefix) {
  const originalLoad = Module._load;
  const lines = [linePrefix];
  const quoteIndex = linePrefix.length;

  class Position {
    constructor(line, character) {
      this.line = line;
      this.character = character;
    }
  }

  class Range {
    constructor(start, end) {
      this.start = start;
      this.end = end;
    }
  }

  class Selection {
    constructor(anchor, active) {
      this.anchor = anchor;
      this.active = active;
      this.isEmpty = true;
    }
  }

  const document = {
    lineCount: 1,
    lineAt(line) {
      return { text: lines[line] || "" };
    },
    uri: { toString: () => "file:///typemate-quote-smoke.txt" },
  };

  const editor = {
    document,
    selections: [],
    get selection() {
      return this._selection;
    },
    set selection(value) {
      this._selection = value;
      this.selections = [value];
    },
    async edit(callback) {
      const edits = [];
      callback({
        replace(range, replacement) {
          edits.push({ range, replacement });
        },
      });
      if (!edits.length) {
        return false;
      }
      const edit = edits[0];
      const line = lines[edit.range.start.line];
      lines[edit.range.start.line] =
        line.slice(0, edit.range.start.character) + edit.replacement + line.slice(edit.range.end.character);
      if (this._selection && this._selection.active.line === edit.range.start.line) {
        const cursorCharacter =
          this._selection.active.character +
          (edit.replacement.length - (edit.range.end.character - edit.range.start.character));
        this.selection = new Selection(new Position(0, cursorCharacter), new Position(0, cursorCharacter));
      }
      return true;
    },
  };

  lines[0] = `${linePrefix}"`;
  editor.selection = new Selection(new Position(0, quoteIndex + 1), new Position(0, quoteIndex + 1));

  Module._load = function loadWithTypingMock(request, parent, isMain) {
    if (request === "vscode") {
      return {
        Position,
        Range,
        Selection,
        TextEditorRevealType: { Default: 0 },
        window: {
          get activeTextEditor() {
            return editor;
          },
        },
        workspace: {
          getConfiguration() {
            return { get: (_key, fallback) => fallback };
          },
        },
        TextDocumentChangeReason: { Undo: 1 },
      };
    }
    return originalLoad.call(this, request, parent, isMain);
  };

  try {
    clearLibModule("typing-correction-handlers");
    clearLibModule("typing-corrections");
    clearLibModule("russian-quotes");

    const russianQuotes = require(path.join(typingLibDir, "russian-quotes.js"));
    russianQuotes.configureRussianQuotes({ forceRussianLayout: true });

    const typingCorrections = require(path.join(typingLibDir, "typing-corrections.js"));
    const { createTypingCorrectionHandlerMap } = require(path.join(typingLibDir, "typing-correction-handlers.js"));
    const { isSingleTypingChange } = require(path.join(typingLibDir, "text-char-utils.js"));

    typingCorrections.configureTypingCorrections({
      isSingleTypingChange,
      handlers: createTypingCorrectionHandlerMap(),
    });

    await typingCorrections.runTypingCorrectionsOnDocumentChange({
      document,
      contentChanges: [
        {
          text: '"',
          rangeLength: 0,
          range: {
            start: new Position(0, quoteIndex),
            end: new Position(0, quoteIndex),
          },
        },
      ],
    });

    return lines[0];
  } finally {
    Module._load = originalLoad;
  }
}

async function runHyphenTypingCorrection(lineText, eventStartCharacter, eventText, selectionCharacter, options = {}) {
  const originalLoad = Module._load;
  const originalSetTimeout = global.setTimeout;
  const runtimeDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-hyphen-handler-"));
  const lines = [lineText];
  let typedDuringApply = false;

  class Position {
    constructor(line, character) {
      this.line = line;
      this.character = character;
    }
  }

  class Range {
    constructor(start, end) {
      this.start = start;
      this.end = end;
    }
  }

  class Selection {
    constructor(anchor, active) {
      this.anchor = anchor;
      this.active = active;
      this.isEmpty = true;
    }
  }

  const document = {
    lineCount: 1,
    lineAt(line) {
      return { text: lines[line] || "" };
    },
    uri: { toString: () => "file:///typemate-hyphen-smoke.txt" },
  };

  const editor = {
    document,
    selections: [],
    get selection() {
      return this._selection;
    },
    set selection(value) {
      this._selection = value;
      this.selections = [value];
    },
    async edit(callback) {
      const edits = [];
      callback({
        replace(range, replacement) {
          edits.push({ range, replacement });
        },
      });
      if (!edits.length) {
        return false;
      }
      const edit = edits[0];
      const line = lines[edit.range.start.line];
      lines[edit.range.start.line] =
        line.slice(0, edit.range.start.character) + edit.replacement + line.slice(edit.range.end.character);
      if (this._selection && this._selection.active.line === edit.range.start.line) {
        const cursorCharacter =
          this._selection.active.character +
          (edit.replacement.length - (edit.range.end.character - edit.range.start.character));
        this.selection = new Selection(new Position(0, cursorCharacter), new Position(0, cursorCharacter));
      }
      if (options.typeDuringApply && !typedDuringApply) {
        typedDuringApply = true;
        insertAtCaret(options.typeDuringApply);
      }
      return true;
    },
  };

  editor.selection = new Selection(
    new Position(0, selectionCharacter),
    new Position(0, selectionCharacter),
  );

  function insertAtCaret(text) {
    const start = editor.selection.active;
    const line = lines[start.line];
    lines[start.line] = line.slice(0, start.character) + text + line.slice(start.character);
    const end = new Position(start.line, start.character + text.length);
    editor.selection = new Selection(end, end);
    return { text, rangeLength: 0, range: { start, end: start } };
  }

  if (options.injectSpaceDuringDefer) {
    global.setTimeout = (fn, ms, ...args) => {
      const delay = Number(ms) || 0;
      return originalSetTimeout(() => {
        if (delay > 0 && !String(lines[0] || "").endsWith(" ")) {
          lines[0] = `${lines[0]} `;
          const end = lines[0].length;
          editor.selection = new Selection(new Position(0, end), new Position(0, end));
        }
        fn(...args);
      }, delay);
    };
  }

  Module._load = function loadWithHyphenTypingMock(request, parent, isMain) {
    if (request === "vscode") {
      return {
        Position,
        Range,
        Selection,
        TextEditorRevealType: { Default: 0 },
        window: {
          get activeTextEditor() {
            return editor;
          },
        },
        workspace: {
          getConfiguration() {
            return { get: (_key, fallback) => fallback };
          },
        },
        TextDocumentChangeReason: { Undo: 1 },
      };
    }
    return originalLoad.call(this, request, parent, isMain);
  };

  try {
    clearLibModule("typing-correction-handlers");
    clearLibModule("typing-corrections");
    clearLibModule("hyphen-correction");
    clearLibModule("hyphen-resources");
    clearLibModule("hotstring-catalog");

    const typingCorrections = require(path.join(typingLibDir, "typing-corrections.js"));
    const { createTypingCorrectionHandlerMap } = require(path.join(typingLibDir, "typing-correction-handlers.js"));
    const { configureHyphenResources } = require(path.join(typingLibDir, "hyphen-resources.js"));
    const { configureHotstringCatalog } = require(path.join(typingLibDir, "hotstring-catalog.js"));
    const { isSingleTypingChange } = require(path.join(typingLibDir, "text-char-utils.js"));

    configureHotstringCatalog({
      getDataDir: () => runtimeDir,
      getRuntimeDir: () => runtimeDir,
      getBundledCatalogPath: () => path.join(runtimeDir, "missing-hotstrings.txt"),
    });
    configureHyphenResources({
      getRuntimeDir: () => runtimeDir,
      getBundledResourcePath: (fileName) => path.resolve(__dirname, "../resources", fileName),
    });
    typingCorrections.configureTypingCorrections({
      isSingleTypingChange,
      handlers: createTypingCorrectionHandlerMap(),
    });

    const first = typingCorrections.runTypingCorrectionsOnDocumentChange({
      document,
      contentChanges: [
        {
          text: eventText,
          rangeLength: 0,
          range: {
            start: new Position(0, eventStartCharacter),
            end: new Position(0, eventStartCharacter),
          },
        },
      ],
    });

    let second = null;
    if (options.queueSpaceDocumentChange) {
      const spaceAt = String(lines[0] || "").length;
      lines[0] = `${lines[0]} `;
      editor.selection = new Selection(new Position(0, spaceAt + 1), new Position(0, spaceAt + 1));
      second = typingCorrections.runTypingCorrectionsOnDocumentChange({
        document,
        contentChanges: [
          {
            text: " ",
            rangeLength: 0,
            range: {
              start: new Position(0, spaceAt),
              end: new Position(0, spaceAt),
            },
          },
        ],
      });
    }

    await first;
    if (second) {
      await second;
    }
    // Instant hyphen matches flush off-chain after the trailing-input delay.
    await new Promise((resolve) => originalSetTimeout(resolve, 50));
    await typingCorrections.flushTypingCorrectionChain();
    if (options.typeAfterApply) {
      await typingCorrections.runTypingCorrectionsOnDocumentChange({
        document,
        contentChanges: [insertAtCaret(options.typeAfterApply)],
      });
    }

    return { line: lines[0], cursor: editor.selection.active.character };
  } finally {
    global.setTimeout = originalSetTimeout;
    Module._load = originalLoad;
    fs.rmSync(runtimeDir, { recursive: true, force: true });
  }
}

test("Russian quote typing smoke test applies handler through mock document change", async () => {
  assert.equal(await runRussianQuoteTypingCorrection("Нурсулu: «Мне кажется"), "Нурсулu: «Мне кажется»");
  assert.equal(await runRussianQuoteTypingCorrection("Айсулu: Нет. Он сказал: «Мечта"), "Айсулu: Нет. Он сказал: «Мечта»");
  assert.equal(await runRussianQuoteTypingCorrection("Карлыгаш: Он сказал: "), "Карлыгаш: Он сказал: «");
  assert.equal(await runRussianQuoteTypingCorrection("Тербинафил"), "Тербинафил»");
  assert.equal(await runRussianQuoteTypingCorrection("Нурсулu: «Мне кажется,"), "Нурсулu: «Мне кажется,„");
});

async function runRussianQuoteTypingSequence(options = {}) {
  const originalLoad = Module._load;
  const lines = [""];

  class Position {
    constructor(line, character) {
      this.line = line;
      this.character = character;
    }
  }

  class Range {
    constructor(start, end) {
      this.start = start;
      this.end = end;
    }
  }

  class Selection {
    constructor(anchor, active) {
      this.anchor = anchor;
      this.active = active;
      this.isEmpty = true;
    }
  }

  const document = {
    lineCount: 1,
    lineAt(line) {
      return { text: lines[line] || "" };
    },
    uri: { toString: () => "file:///typemate-quote-sequence.txt" },
  };

  const editor = {
    document,
    selections: [],
    get selection() {
      return this._selection;
    },
    set selection(value) {
      this._selection = value;
      this.selections = [value];
    },
    async edit(callback) {
      const edits = [];
      callback({
        replace(range, replacement) {
          edits.push({ range, replacement });
        },
      });
      if (!edits.length) {
        return false;
      }
      const edit = edits[0];
      const line = lines[edit.range.start.line];
      lines[edit.range.start.line] =
        line.slice(0, edit.range.start.character) + edit.replacement + line.slice(edit.range.end.character);
      if (this._selection && this._selection.active.line === edit.range.start.line) {
        const cursorCharacter =
          this._selection.active.character +
          (edit.replacement.length - (edit.range.end.character - edit.range.start.character));
        this.selection = new Selection(new Position(0, cursorCharacter), new Position(0, cursorCharacter));
      }
      return true;
    },
  };

  editor.selection = new Selection(new Position(0, 0), new Position(0, 0));

  Module._load = function loadWithTypingMock(request, parent, isMain) {
    if (request === "vscode") {
      return {
        Position,
        Range,
        Selection,
        TextEditorRevealType: { Default: 0 },
        window: {
          get activeTextEditor() {
            return editor;
          },
        },
        workspace: {
          getConfiguration() {
            return { get: (_key, fallback) => fallback };
          },
        },
        TextDocumentChangeReason: { Undo: 1 },
      };
    }
    return originalLoad.call(this, request, parent, isMain);
  };

  try {
    clearLibModule("typing-correction-handlers");
    clearLibModule("typing-corrections");
    clearLibModule("russian-quotes");

    const russianQuotes = require(path.join(typingLibDir, "russian-quotes.js"));
    russianQuotes.configureRussianQuotes({ forceRussianLayout: true });

    const typingCorrections = require(path.join(typingLibDir, "typing-corrections.js"));
    const { createTypingCorrectionHandlerMap } = require(path.join(typingLibDir, "typing-correction-handlers.js"));
    const { isSingleTypingChange } = require(path.join(typingLibDir, "text-char-utils.js"));

    typingCorrections.configureTypingCorrections({
      isSingleTypingChange,
      handlers: createTypingCorrectionHandlerMap(),
    });

    for (let cycle = 0; cycle < (options.repeatAfterSpace ? 2 : 1); cycle += 1) {
      if (cycle > 0) {
        const spaceIndex = lines[0].length;
        lines[0] += " ";
        editor.selection = new Selection(new Position(0, spaceIndex + 1), new Position(0, spaceIndex + 1));
        await typingCorrections.runTypingCorrectionsOnDocumentChange({
          document,
          contentChanges: [
            {
              text: " ",
              rangeLength: 0,
              range: {
                start: new Position(0, spaceIndex),
                end: new Position(0, spaceIndex),
              },
            },
          ],
        });
      }

      for (let step = 0; step < 4; step += 1) {
        const quoteIndex = lines[0].length;
        lines[0] += '"';
        editor.selection = new Selection(new Position(0, quoteIndex + 1), new Position(0, quoteIndex + 1));
        await typingCorrections.runTypingCorrectionsOnDocumentChange({
          document,
          contentChanges: [
            {
              text: '"',
              rangeLength: 0,
              range: {
                start: new Position(0, quoteIndex),
                end: new Position(0, quoteIndex),
              },
            },
          ],
        });
      }
    }

    return lines[0];
  } finally {
    Module._load = originalLoad;
  }
}

test("Russian quote opens new cycle after closed guillemet and space", () => {
  const innerOpen = api.RUSSIAN_INNER_OPENING_QUOTE;
  const innerClose = api.RUSSIAN_INNER_CLOSING_QUOTE;
  expectOuterQuote(`${api.OUTER_OPEN}${innerOpen}${innerClose}${api.OUTER_CLOSE} `, "", api.OUTER_OPEN);
  expectOuterQuote(`${api.OUTER_OPEN}${innerOpen}${innerClose}${api.OUTER_CLOSE}`, "", api.OUTER_OPEN);
});

test("Russian quote typing sequence closes outer guillemet after inner pair", async () => {
  const innerOpen = api.RUSSIAN_INNER_OPENING_QUOTE;
  const innerClose = api.RUSSIAN_INNER_CLOSING_QUOTE;
  assert.equal(await runRussianQuoteTypingSequence(), `${api.OUTER_OPEN}${innerOpen}${innerClose}${api.OUTER_CLOSE}`);
});

test("Russian quote typing sequence repeats after space", async () => {
  const innerOpen = api.RUSSIAN_INNER_OPENING_QUOTE;
  const innerClose = api.RUSSIAN_INNER_CLOSING_QUOTE;
  assert.equal(
    await runRussianQuoteTypingSequence({ repeatAfterSpace: true }),
    `${api.OUTER_OPEN}${innerOpen}${innerClose}${api.OUTER_CLOSE} ${api.OUTER_OPEN}${innerOpen}${innerClose}${api.OUTER_CLOSE}`,
  );
});

test("double-space comma replaces a quick second space after a word", () => {
  const first = api.createDoubleSpaceCommaPlan(
    textDocument(["привет "]),
    insertionChange(0, "привет".length, " "),
    null,
    1000,
  );
  const second = api.createDoubleSpaceCommaPlan(
    textDocument(["привет  "]),
    insertionChange(0, "привет ".length, " "),
    first.candidate,
    1120,
  );

  assert.equal(first.kind, "arm");
  assert.equal(first.candidate.contextBeforeSpace, "привет");
  assert.equal(first.candidate.spaceStartCharacter, "привет".length);
  assert.equal(api.shouldConsumeTypingChangeForDoubleSpaceCommaPlan(first), false);
  assert.deepEqual(second, {
    kind: "replace",
    start: { line: 0, character: "привет".length },
    end: { line: 0, character: "привет  ".length },
    replacement: ", ",
    cursor: { line: 0, character: "привет  ".length },
  });
});

test("double-space comma cursor keeps typing that raced past the planned landing spot", () => {
  const plan = {
    kind: "replace",
    start: { line: 0, character: "помочь".length },
    end: { line: 0, character: "помочь  ".length },
    replacement: ", ",
    cursor: { line: 0, character: "помочь, ".length },
  };
  assert.deepEqual(api.resolveTypingCorrectionCursorAfterApply({ line: 0, character: "помочь, ".length }, plan), {
    line: 0,
    character: "помочь, ".length,
  });
  assert.deepEqual(
    api.resolveTypingCorrectionCursorAfterApply({ line: 0, character: "помочь, да".length }, plan, {
      preserveCaretIfAhead: true,
    }),
    { line: 0, character: "помочь, да".length },
  );
  assert.deepEqual(
    api.resolveTypingCorrectionCursorAfterApply({ line: 0, character: "помочь, да".length }, plan),
    { line: 0, character: "помочь, ".length },
  );
  assert.deepEqual(
    api.resolveTypingCorrectionCursorAfterApply({ line: 0, character: "помочь".length }, plan, {
      preserveCaretIfAhead: true,
    }),
    { line: 0, character: "помочь, ".length },
  );
});

test("double-space comma apply preserves caret when text is typed during the replace", async () => {
  const originalLoad = Module._load;
  const prefix = "могут помочь";
  const lines = [`${prefix} `];

  class Position {
    constructor(line, character) {
      this.line = line;
      this.character = character;
    }
  }

  class Range {
    constructor(start, end) {
      this.start = start;
      this.end = end;
    }
  }

  class Selection {
    constructor(anchor, active) {
      this.anchor = anchor;
      this.active = active;
      this.isEmpty = true;
    }
  }

  const document = {
    lineCount: 1,
    lineAt(line) {
      return { text: lines[line] || "" };
    },
    uri: { toString: () => "file:///typemate-double-space-race.txt" },
  };

  const editor = {
    document,
    selections: [],
    get selection() {
      return this._selection;
    },
    set selection(value) {
      this._selection = value;
      this.selections = [value];
    },
    async edit(callback) {
      // Simulate the user typing "да" after the second Space before the replace lands.
      lines[0] = `${prefix}  да`;
      this.selection = new Selection(
        new Position(0, lines[0].length),
        new Position(0, lines[0].length),
      );

      const edits = [];
      callback({
        replace(range, replacement) {
          edits.push({ range, replacement });
        },
      });
      if (!edits.length) {
        return false;
      }
      const edit = edits[0];
      const line = lines[edit.range.start.line];
      lines[edit.range.start.line] =
        line.slice(0, edit.range.start.character) + edit.replacement + line.slice(edit.range.end.character);
      if (this._selection && this._selection.active.line === edit.range.start.line) {
        const cursorCharacter =
          this._selection.active.character +
          (edit.replacement.length - (edit.range.end.character - edit.range.start.character));
        this.selection = new Selection(new Position(0, cursorCharacter), new Position(0, cursorCharacter));
      }
      return true;
    },
  };

  editor.selection = new Selection(new Position(0, `${prefix} `.length), new Position(0, `${prefix} `.length));

  Module._load = function loadWithTypingMock(request, parent, isMain) {
    if (request === "vscode") {
      return {
        Position,
        Range,
        Selection,
        TextEditorRevealType: { Default: 0 },
        window: {
          get activeTextEditor() {
            return editor;
          },
        },
        workspace: {
          getConfiguration() {
            return {
              get(key, fallback) {
                if (key === "doubleSpaceCommaEnabled") {
                  return true;
                }
                return fallback;
              },
            };
          },
        },
        TextDocumentChangeReason: { Undo: 1 },
      };
    }
    return originalLoad.call(this, request, parent, isMain);
  };

  try {
    clearLibModule("typing-correction-handlers");
    clearLibModule("typing-corrections");
    clearLibModule("double-space-comma");
    clearLibModule("hotstring-catalog");
    const handlers = require("../vscode-extension/typemate-vscode/lib/typing-correction-handlers");
    handlers.configureTypingCorrectionHandlers({
      clearInlineCompletionSignal() {},
      clearVisibleInlineCompletion() {},
      clearTypeMateGhostSuggestion() {},
    });
    const map = handlers.createTypingCorrectionHandlerMap();
    handlers.resetDoubleSpaceCommaCandidate();

    const armed = await map.applyDoubleSpaceComma({
      document,
      contentChanges: [
        {
          text: " ",
          rangeLength: 0,
          range: {
            start: new Position(0, prefix.length),
            end: new Position(0, prefix.length),
          },
        },
      ],
    });
    assert.equal(armed, false);

    lines[0] = `${prefix}  `;
    editor.selection = new Selection(new Position(0, `${prefix}  `.length), new Position(0, `${prefix}  `.length));
    const applied = await map.applyDoubleSpaceComma({
      document,
      contentChanges: [
        {
          text: " ",
          rangeLength: 0,
          range: {
            start: new Position(0, `${prefix} `.length),
            end: new Position(0, `${prefix} `.length),
          },
        },
      ],
    });
    assert.equal(applied, true);
    assert.equal(lines[0], `${prefix}, да`);
    assert.equal(editor.selection.active.character, `${prefix}, да`.length);
  } finally {
    Module._load = originalLoad;
  }
});

test("double-space comma replaces exact two spaces even without a prior arm", () => {
  const plan = api.createDoubleSpaceCommaPlan(
    textDocument(["привет  "]),
    insertionChange(0, "привет ".length, " "),
    null,
    1120,
  );
  assert.deepEqual(plan, {
    kind: "replace",
    start: { line: 0, character: "привет".length },
    end: { line: 0, character: "привет  ".length },
    replacement: ", ",
    cursor: { line: 0, character: "привет, ".length },
  });
});

test("double-space comma works after a percentage", () => {
  for (const prefix of ["5%", "12,5%", "5 %", "«5%»"]) {
    const first = api.createDoubleSpaceCommaPlan(
      textDocument([`${prefix} `]),
      insertionChange(0, prefix.length, " "),
      null,
      1000,
    );
    const second = api.createDoubleSpaceCommaPlan(
      textDocument([`${prefix}  `]),
      insertionChange(0, `${prefix} `.length, " "),
      first.candidate,
      1120,
    );

    assert.equal(first.kind, "arm", prefix);
    assert.equal(second.kind, "replace", prefix);
    assert.equal(second.replacement, ", ", prefix);
  }
});

test("synthetic trailing space leaves the typed Space and does not insert a comma", () => {
  const document = textDocument(["что-то  "]);
  const synthetic = api.createSyntheticTrailingSpaceMarker(document, 0, "что-то".length, "что-то ".length);
  const cleared = api.createDoubleSpaceCommaPlan(
    document,
    insertionChange(0, "что-то ".length, " "),
    null,
    1120,
    650,
    { syntheticTrailingSpace: synthetic },
  );
  assert.deepEqual(cleared, { kind: "clear-synthetic" });

  // After the marker is gone, a real double Space still becomes a comma.
  const comma = api.createDoubleSpaceCommaPlan(
    textDocument(["что-то  "]),
    insertionChange(0, "что-то ".length, " "),
    null,
    1200,
  );
  assert.equal(comma.kind, "replace");
  assert.equal(comma.replacement, ", ");
});

test("double-space comma works after a closing parenthesis including bracketed timecodes", () => {
  const first = api.createDoubleSpaceCommaPlan(
    textDocument(["(01:33:01) "]),
    insertionChange(0, "(01:33:01)".length, " "),
    null,
    1000,
  );
  const second = api.createDoubleSpaceCommaPlan(
    textDocument(["(01:33:01)  "]),
    insertionChange(0, "(01:33:01) ".length, " "),
    first.candidate,
    1120,
  );

  assert.equal(first.kind, "arm");
  assert.equal(first.candidate.contextBeforeSpace, "(01:33:01)");
  assert.deepEqual(second, {
    kind: "replace",
    start: { line: 0, character: "(01:33:01)".length },
    end: { line: 0, character: "(01:33:01)  ".length },
    replacement: ", ",
    cursor: { line: 0, character: "(01:33:01), ".length },
  });
});

test("double-space comma expands hotstring abbreviations before adding comma", () => {
  const suggestions = new Map([
    [
      "квд",
      {
        categoryId: "base",
        options: "",
        abbr: "квд",
        replacement: "как вы думаете",
        rawReplacement: "как вы думаете",
      },
    ],
    [
      "итд",
      {
        categoryId: "base",
        options: "",
        abbr: "итд",
        replacement: "и так далее,",
        rawReplacement: "и так далее,",
      },
    ],
  ]);
  const first = api.createDoubleSpaceCommaPlan(
    textDocument(["квд "]),
    insertionChange(0, "квд".length, " "),
    null,
    1000,
    450,
    suggestions,
  );
  const second = api.createDoubleSpaceCommaPlan(
    textDocument(["квд  "]),
    insertionChange(0, "квд ".length, " "),
    first.candidate,
    1120,
    450,
    suggestions,
  );
  const expanded = "как вы думаете";
  const replacement = `${expanded}, `;

  assert.equal(first.kind, "arm");
  assert.equal(first.candidate.hotstringReplacement, expanded);
  assert.deepEqual(second, {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: "квд  ".length },
    replacement,
    cursor: { line: 0, character: replacement.length },
  });

  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument([`${expanded} `]),
      insertionChange(0, 0, expanded),
      first.candidate,
      1060,
      450,
      suggestions,
    ),
    { kind: "keep" },
  );

  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument([`${expanded}  `]),
      insertionChange(0, `${expanded} `.length, " "),
      first.candidate,
      1120,
      450,
      suggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: expanded.length },
      end: { line: 0, character: expanded.length + 2 },
      replacement: ", ",
      cursor: { line: 0, character: expanded.length + 2 },
    },
  );

  const punctuatedFirst = api.createDoubleSpaceCommaPlan(
    textDocument(["итд "]),
    insertionChange(0, "итд".length, " "),
    null,
    2000,
    450,
    suggestions,
  );
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument(["итд  "]),
      insertionChange(0, "итд ".length, " "),
      punctuatedFirst.candidate,
      2120,
      450,
      suggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: "итд  ".length },
      replacement: "и так далее, ",
      cursor: { line: 0, character: "и так далее, ".length },
    },
  );
});

test("hotstring expands on single space and double-space comma follows expansion", () => {
  const suggestions = new Map([
    [
      "квд",
      {
        categoryId: "base",
        options: "",
        abbr: "квд",
        replacement: "как вы думаете",
        rawReplacement: "как вы думаете",
      },
    ],
    [
      "итд",
      {
        categoryId: "base",
        options: "",
        abbr: "итд",
        replacement: "и так далее,",
        rawReplacement: "и так далее,",
      },
    ],
  ]);
  const expanded = "Как вы думаете";
  const spaceChange = insertionChange(0, "квд".length, " ");
  const expansion = api.createHotstringExpansionPlan(textDocument(["квд "]), spaceChange, suggestions);

  assert.ok(expansion);
  assert.equal(expansion.replacement, `${expanded} `);

  const armed = api.createDoubleSpaceCommaCandidateAfterHotstringExpansion(
    textDocument([`${expanded} `]),
    expansion,
    1000,
  );
  assert.equal(armed.hotstringReplacement, expanded);
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument([`${expanded}  `]),
      insertionChange(0, `${expanded} `.length, " "),
      armed,
      1120,
      450,
      suggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: expanded.length },
      end: { line: 0, character: expanded.length + 2 },
      replacement: ", ",
      cursor: { line: 0, character: expanded.length + 2 },
    },
  );

  const punctuatedExpansion = api.createHotstringExpansionPlan(
    textDocument(["итд "]),
    insertionChange(0, "итд".length, " "),
    suggestions,
  );
  assert.ok(punctuatedExpansion);
  assert.equal(punctuatedExpansion.replacement, "И так далее, ");
  const punctuatedArmed = api.createDoubleSpaceCommaCandidateAfterHotstringExpansion(
    textDocument(["И так далее, "]),
    punctuatedExpansion,
    2000,
  );
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument(["И так далее,  "]),
      insertionChange(0, "И так далее, ".length, " "),
      punctuatedArmed,
      2120,
      450,
      suggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: "И так далее,".length },
      end: { line: 0, character: "И так далее,  ".length },
      replacement: " ",
      cursor: { line: 0, character: "И так далее, ".length },
    },
  );

  const extensionSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/extension.js"),
    "utf8",
  );
  const typingCorrectionsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/typing-corrections.js"),
    "utf8",
  );
  const handlersSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/typing-correction-handlers.js"),
    "utf8",
  );
  const activateSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"),
    "utf8",
  );
  assert.match(activateSource, /d\.configureTypingCorrections\(/u);
  assert.match(
    typingCorrectionsSource,
    /TYPING_CORRECTION_PIPELINE[\s\S]*?"applyHotstringExpansion"[\s\S]*?"applyDoubleSpaceComma"/u,
  );
  assert.match(
    handlersSource,
    /createDoubleSpaceCommaCandidateAfterHotstringExpansion\(editor\.document, plan\)/u,
  );
  assert.match(handlersSource, /keepPlan && keepPlan\.kind === "keep"/u);
  assert.equal(armed.hotstringTyped, "квд");
  assert.equal(api.createExtraSpaceCollapsePlan, undefined);
  assert.doesNotMatch(handlersSource, /createExtraSpaceCollapsePlan/u);
});

test("double-space comma expands abbreviation when candidate was cleared after hotstring edit", () => {
  const suggestions = new Map([
    [
      "св",
      {
        categoryId: "base",
        options: "",
        abbr: "св",
        replacement: "скорее всего",
        rawReplacement: "скорее всего",
      },
    ],
  ]);
  const expanded = "скорее всего";
  const replacement = `${expanded}, `;

  // Simulates: first space expanded the hotstring (pipeline broke before arm),
  // then the expansion document-change cleared the afterApplied candidate.
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument(["св  "]),
      insertionChange(0, "св ".length, " "),
      null,
      1120,
      450,
      suggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: "св  ".length },
      replacement,
      cursor: { line: 0, character: replacement.length },
    },
  );

  const nameSuggestions = new Map([
    [
      "бал",
      {
        categoryId: "imena",
        options: "",
        abbr: "бал",
        replacement: "Балнур",
        rawReplacement: "Балнур",
      },
    ],
  ]);
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument(["бал  "]),
      insertionChange(0, "бал ".length, " "),
      null,
      1120,
      450,
      nameSuggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: "бал  ".length },
      replacement: "Балнур: ",
      cursor: { line: 0, character: "Балнур: ".length },
    },
  );

  const midLinePrefix = "Я спросил ";
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument([`${midLinePrefix}бал  `]),
      insertionChange(0, `${midLinePrefix}бал `.length, " "),
      null,
      1120,
      450,
      nameSuggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: midLinePrefix.length },
      end: { line: 0, character: `${midLinePrefix}бал  `.length },
      replacement: "Балнур, ",
      cursor: { line: 0, character: `${midLinePrefix}Балнур, `.length },
    },
  );

  const expansionChange = {
    text: `${expanded} `,
    rangeLength: "св ".length,
    range: {
      start: { line: 0, character: 0 },
      end: { line: 0, character: "св ".length },
    },
  };
  const armedAfterExpansion = api.createDoubleSpaceCommaCandidateAfterHotstringExpansion(
    textDocument([`${expanded} `]),
    {
      typed: "св",
      expectedOriginal: "св ",
      replacement: `${expanded} `,
      cursor: { line: 0, character: `${expanded} `.length },
    },
    1000,
  );
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument([`${expanded} `]),
      expansionChange,
      armedAfterExpansion,
      1060,
      450,
      suggestions,
    ),
    { kind: "keep" },
  );
  assert.deepEqual(
    api.createDoubleSpaceCommaPlan(
      textDocument([`${expanded}  `]),
      insertionChange(0, `${expanded} `.length, " "),
      armedAfterExpansion,
      1120,
      450,
      suggestions,
    ),
    {
      kind: "replace",
      start: { line: 0, character: expanded.length },
      end: { line: 0, character: expanded.length + 2 },
      replacement: ", ",
      cursor: { line: 0, character: expanded.length + 2 },
    },
  );
});

test("double-space comma handles quoted punctuation and replaces a quick space run", () => {
  const quote = "«А что ты нам купишь?»";
  const quotedFirst = api.createDoubleSpaceCommaPlan(
    textDocument([`${quote} `]),
    insertionChange(0, quote.length, " "),
    null,
    1000,
  );
  const quotedSecond = api.createDoubleSpaceCommaPlan(
    textDocument([`${quote}  `]),
    insertionChange(0, quote.length + 1, " "),
    quotedFirst.candidate,
    1120,
  );

  assert.equal(quotedFirst.kind, "arm");
  assert.deepEqual(quotedSecond, {
    kind: "replace",
    start: { line: 0, character: quote.length },
    end: { line: 0, character: quote.length + 2 },
    replacement: ", ",
    cursor: { line: 0, character: quote.length + 2 },
  });

  const word = "привет";
  const paddedFirst = api.createDoubleSpaceCommaPlan(
    textDocument([`${word}    `]),
    insertionChange(0, word.length + 3, " "),
    null,
    2000,
  );
  const paddedSecond = api.createDoubleSpaceCommaPlan(
    textDocument([`${word}     `]),
    insertionChange(0, word.length + 4, " "),
    paddedFirst.candidate,
    2120,
  );

  assert.equal(paddedFirst.kind, "arm");
  assert.equal(paddedFirst.candidate.spaceStartCharacter, word.length);
  assert.deepEqual(paddedSecond, {
    kind: "replace",
    start: { line: 0, character: word.length },
    end: { line: 0, character: word.length + 5 },
    replacement: ", ",
    cursor: { line: 0, character: word.length + 2 },
  });

  const speakerLine = "Айша: Я помню";
  const speakerFirstLine = `${speakerLine}      `;
  const speakerFirst = api.createDoubleSpaceCommaPlan(
    textDocument([speakerFirstLine]),
    insertionChange(0, speakerFirstLine.length - 1, " "),
    null,
    3000,
  );
  const speakerSecondLine = `${speakerLine}       `;
  const speakerSecond = api.createDoubleSpaceCommaPlan(
    textDocument([speakerSecondLine]),
    insertionChange(0, speakerSecondLine.length - 1, " "),
    speakerFirst.candidate,
    3120,
  );

  assert.equal(speakerFirst.kind, "arm");
  assert.deepEqual(speakerSecond, {
    kind: "replace",
    start: { line: 0, character: speakerLine.length },
    end: { line: 0, character: speakerSecondLine.length },
    replacement: ", ",
    cursor: { line: 0, character: speakerLine.length + 2 },
  });

  const tabbedLine = `${word}\t  `;
  assert.equal(
    api.createDoubleSpaceCommaPlan(
      textDocument([`${tabbedLine} `]),
      insertionChange(0, tabbedLine.length, " "),
      null,
      4000,
    ),
    null,
  );

  assert.deepEqual(api.doubleSpaceCommaSpaceRange(`${word}   `, 2), {
    startCharacter: word.length,
    endCharacter: word.length + 3,
    spaceCount: 3,
    contextBeforeSpaces: word,
  });
  assert.equal(api.doubleSpaceCommaSpaceRange(`${word}\t  `, 2), null);
});

test("double-space comma always inserts comma after closed direct speech", () => {
  const line = "Карлыгаш: : Он не знает. «Я не хочу думать»";
  const first = api.createDoubleSpaceCommaPlan(
    textDocument([`${line} `]),
    insertionChange(0, line.length, " "),
    null,
    1000,
  );
  const second = api.createDoubleSpaceCommaPlan(
    textDocument([`${line}  `]),
    insertionChange(0, line.length + 1, " "),
    first.candidate,
    1120,
  );

  assert.equal(first.kind, "arm");
  assert.equal(api.endsWithClosedDirectSpeechQuote(line), true);
  assert.equal(api.doubleSpaceCommaReplacementForContext(line), ", ");
  assert.deepEqual(second, {
    kind: "replace",
    start: { line: 0, character: line.length },
    end: { line: 0, character: line.length + 2 },
    replacement: ", ",
    cursor: { line: 0, character: line.length + 2 },
  });

  assert.equal(api.doubleSpaceCommaReplacementForContext("привет"), ", ");
  assert.equal(api.endsWithClosedDirectSpeechQuote('сказал "да"'), true);

  const nestedInnerClose = 'Он сказал: «Я люблю „Подмосковные вечера"';
  assert.equal(api.hasUnclosedOuterGuillemet(nestedInnerClose), true);
  assert.equal(api.endsWithClosedDirectSpeechQuote(nestedInnerClose), false);
  assert.equal(api.doubleSpaceCommaReplacementForContext(nestedInnerClose), ", ");

  const nestedOuterClose = 'Он сказал: «Я люблю „Подмосковные вечера"»';
  assert.equal(api.endsWithClosedDirectSpeechQuote(nestedOuterClose), true);
  assert.equal(api.doubleSpaceCommaReplacementForContext(nestedOuterClose), ", ");

  const straightQuotedTitle = 'Айсулу: Нет. "Мечта"';
  assert.equal(api.endsWithClosedDirectSpeechQuote(straightQuotedTitle), true);
  assert.equal(api.doubleSpaceCommaReplacementForContext(straightQuotedTitle), ", ");
});

test("double-space comma skips punctuation and slow repeated spaces", () => {
  const first = api.createDoubleSpaceCommaPlan(
    textDocument(["привет "]),
    insertionChange(0, "привет".length, " "),
    null,
    1000,
  );

  assert.equal(
    api.createDoubleSpaceCommaPlan(
      textDocument(["привет  "]),
      insertionChange(0, "привет ".length, " "),
      first.candidate,
      1800,
    ),
    null,
  );
  assert.equal(
    api.createDoubleSpaceCommaPlan(textDocument(["привет, "]), insertionChange(0, "привет,".length, " "), null, 1000),
    null,
  );
  assert.equal(
    api.createDoubleSpaceCommaPlan(textDocument(["привет,  "]), insertionChange(0, "привет, ".length, " "), null, 1120),
    null,
  );

  assert.equal(
    api.createDoubleSpaceCommaPlan(
      textDocument(["другое  "]),
      insertionChange(0, "другое ".length, " "),
      first.candidate,
      1120,
    ),
    null,
  );

  // Bare timecode / url / email stay blocked…
  assert.equal(
    api.createDoubleSpaceCommaPlan(
      textDocument(["01:22:56 "]),
      insertionChange(0, "01:22:56".length, " "),
      null,
      1000,
    ),
    null,
  );
  assert.equal(
    api.createDoubleSpaceCommaPlan(
      textDocument(["example.com "]),
      insertionChange(0, "example.com".length, " "),
      null,
      1000,
    ),
    null,
  );
  assert.equal(
    api.createDoubleSpaceCommaPlan(
      textDocument(["name@example.com "]),
      insertionChange(0, "name@example.com".length, " "),
      null,
      1000,
    ),
    null,
  );
});

test("punctuation spacing moves spaces after typed closing punctuation", () => {
  assert.deepEqual(
    api.createPunctuationSpacingCorrectionPlan(
      textDocument(["может быть ?"]),
      insertionChange(0, "может быть ".length, "?"),
    ),
    {
      kind: "replace",
      start: { line: 0, character: "может быть".length },
      end: { line: 0, character: "может быть ?".length },
      replacement: "? ",
      cursor: { line: 0, character: "может быть? ".length },
    },
  );

  assert.deepEqual(
    api.createPunctuationSpacingCorrectionPlan(
      textDocument(["может быть    ;"]),
      insertionChange(0, "может быть    ".length, ";"),
    ),
    {
      kind: "replace",
      start: { line: 0, character: "может быть".length },
      end: { line: 0, character: "может быть    ;".length },
      replacement: "; ",
      cursor: { line: 0, character: "может быть; ".length },
    },
  );

  assert.equal(
    api.createPunctuationSpacingCorrectionPlan(textDocument(["  ?"]), insertionChange(0, "  ".length, "?")),
    null,
  );
  assert.equal(
    api.createPunctuationSpacingCorrectionPlan(
      textDocument(["может быть .5"]),
      insertionChange(0, "может быть ".length, "."),
    ),
    null,
  );
});

test("punctuation spacing does not rewrite earlier text on space or Enter", () => {
  assert.equal(
    api.createPunctuationSpacingCorrectionPlan(
      textDocument(["может быть ? "]),
      insertionChange(0, "может быть ?".length, " "),
    ),
    null,
  );

  assert.equal(
    api.createPunctuationSpacingCorrectionPlan(
      textDocument(["может быть ?", ""]),
      insertionChange(0, "может быть ?".length, "\n"),
    ),
    null,
  );

  assert.equal(
    api.createPunctuationSpacingCorrectionPlan(
      textDocument(["может быть?  "]),
      insertionChange(0, "может быть? ".length, " "),
    ),
    null,
  );
});

test("typing a closing mark removes the misplaced separator and leaves the caret after the mark", () => {
  for (const [input, expected] of [
    ["Да, правильно,.", "Да, правильно."],
    ["Да, правильно, .", "Да, правильно."],
    ["Ты уверен,?", "Ты уверен?"],
    ["Он приостановился;…", "Он приостановился…"],
    ["Ты уверен?!", "Ты уверен?!"],
    ["Оценка 4,5.", "Оценка 4,5."],
    ["Ссылка https://example.org/test,.", "Ссылка https://example.org/test,."],
  ]) {
    const change = insertionChange(0, input.length - 1, input.at(-1));
    const plan = api.createPunctuationSpacingCorrectionPlan(textDocument([input]), change, { repairSentenceEnd: true });
    const actual = plan
      ? input.slice(0, plan.start.character) + plan.replacement + input.slice(plan.end.character)
      : input;
    assert.equal(actual, expected, input);
    if (plan) assert.deepEqual(plan.cursor, { line: 0, character: expected.length });
  }
  assert.equal(api.createPunctuationSpacingCorrectionPlan(textDocument(["Да,."]), insertionChange(0, 3, ".")), null);
});

test("typing normalizes prose punctuation while leaving URLs, numbers and compounds intact", () => {
  const cases = [
    ["Да,м", "Да, м"],
    ["Речь —т", "Речь — т"],
    ["Модератор:Д", "Модератор: Д"],
    ["Правда?..Д", "Правда?.. Д"],
    ["Думаю, уже ", "Думаю, уже "],
    ["Я думаю что это ", "Я думаю, что это "],
    ["Я думаю что это, ", "Я думаю, что это, "],
    ["Как вы считаете что можно ", "Как вы считаете, что можно "],
    ["Что можно сделать в такой коммуникации чтобы узнаваемо ", "Что можно сделать в такой коммуникации, чтобы узнаваемо "],
    ["Позвони чтобы узнать ", "Позвони, чтобы узнать "],
    ["Модератор: Помните, по-моему говорили ", "Модератор: Помните, по-моему, говорили "],
    ["Помнишь, по‑моему обсуждали ", "Помнишь, по‑моему, обсуждали "],
    ["Помните, по-моему ", "Помните, по-моему "],
    ["Помните, по-моему, говорили ", "Помните, по-моему, говорили "],
    ["Помните, по-моему говоривший ", "Помните, по-моему говоривший "],
    ["Хочешь, по-моему сделаем ", "Хочешь, по-моему сделаем "],
    ["Запишите «Помните, по-моему говорили ", "Запишите «Помните, по-моему говорили "],
    ["Сказал что угодно ", "Сказал что угодно "],
    ["Я не то что не ", "Я не то что не "],
    ["Потому что это ", "Потому что это "],
    ["Я знаю что-то ", "Я знаю что-то "],
    ["Я думаю Что это ", "Я думаю Что это "],
    ["Я думаю что это  ", "Я думаю что это  "],
    ["https://example.ru/да?н", "https://example.ru/да?н"],
    ["3,1", "3,1"],
    ["12:30", "12:30"],
    ["файл:т", "файл:т"],
    ["отчёт.д", "отчёт.д"],
  ];
  for (const [input, expected] of cases) {
    const plan = api.createTypedPunctuationPlan(
      textDocument([input]), insertionChange(0, input.length - 1, input.at(-1)),
    );
    const output = plan
      ? input.slice(0, plan.start.character) + plan.replacement + input.slice(plan.end.character)
      : input;
    assert.equal(output, expected, input);
  }
  assert.equal(
    api.normalizeSentenceInitialCapitalizationInText("Ссылка https://example.ru/да?нет. затем текст."),
    "Ссылка https://example.ru/да?нет. Затем текст.",
  );
});

test("mixed ellipsis punctuation is normalized during typing with the same spelling as on save", () => {
  for (const input of ["Правда…?", "Правда?…", "Правда?..."]) {
    const plan = api.createEllipsisCorrectionPlan(
      textDocument([input]), insertionChange(0, input.length - 1, input.at(-1)),
    );
    assert.equal(input.slice(0, plan.start.character) + plan.replacement, "Правда?..");
  }
  assert.equal(api.createEllipsisCorrectionPlan(
    textDocument(["Правда…?"]), insertionChange(0, "Правда…".length, "?"), false,
  ), null);
});

test("hyphen correction keeps ambiguous suffix shortcuts until a boundary", () => {
  assert.equal(hyphenPlan("кто", "кто".length, "л", { suffixRules: hyphenSuffixRules }), null);
  assert.equal(hyphenPlan("кто", "кто".length, "н", { suffixRules: hyphenSuffixRules }), null);

  assert.deepEqual(
    hyphenPlan("ктон", "ктон".length, " ", {
      suffixRules: hyphenSuffixRules,
      words: { ктон: "кто-нибудь", ктонибудь: "кто-нибудь" },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 4 },
      replacement: "кто-нибудь",
      cursor: { line: 0, character: 11 },
    },
  );

  assert.equal(hyphenPlan("все", "все".length, "т", { suffixRules: hyphenSuffixRules }), null);

  assert.equal(hyphenPlan("кт", "кт".length, "о", { suffixRules: hyphenSuffixRules }), null);
});

test("hyphen correction expands full suffix forms from rules while typing", () => {
  assert.deepEqual(hyphenPlan("ктонибуд", "ктонибуд".length, "ь", { suffixRules: hyphenSuffixRules }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 9 },
    replacement: "кто-нибудь",
    cursor: { line: 0, character: 10 },
  });

  assert.deepEqual(hyphenPlan("Какнибуд", "Какнибуд".length, "ь", { suffixRules: hyphenSuffixRules }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 9 },
    replacement: "Как-нибудь",
    cursor: { line: 0, character: 10 },
  });

  assert.deepEqual(hyphenPlan("всетак", "всетак".length, "и", { suffixRules: hyphenSuffixRules }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 7 },
    replacement: "все-таки",
    cursor: { line: 0, character: 8 },
  });

  assert.equal(
    hyphenPlan("кто", "кто".length, "н", {
      suffixRules: hyphenSuffixRules,
      instantWords: { ктон: "кто-нибудь" },
    }),
    null,
  );
});

test("hyphen correction expands instant-safe compact words while typing", () => {
  const instantWords = {
    ктото: "кто-то",
    почемуот: "почему-то",
    какимто: "каким-то",
    какимито: "какими-то",
    всетаки: "все-таки",
  };

  assert.equal(hyphenPlan("кто", "кто".length, "т", { instantWords }), null);

  assert.deepEqual(hyphenPlan("ктот", "ктот".length, "о", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 5 },
    replacement: "кто-то",
    cursor: { line: 0, character: 6 },
  });

  assert.deepEqual(hyphenPlan("почему", "почему".length, "о", { instantWords }), null);
  assert.deepEqual(hyphenPlan("почемуо", "почемуо".length, "т", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 8 },
    replacement: "почему-то",
    cursor: { line: 0, character: 9 },
  });

  assert.deepEqual(hyphenPlan("какимт", "какимт".length, "о", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 7 },
    replacement: "каким-то",
    cursor: { line: 0, character: 8 },
  });

  assert.deepEqual(hyphenPlan("всетак", "всетак".length, "и", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 7 },
    replacement: "все-таки",
    cursor: { line: 0, character: 8 },
  });
});

test("hyphen correction edits only the word once the typed separator is present", () => {
  const word = "чтото";
  const words = { чтото: "что-то" };
  for (const boundary of [" ", "\t", ",", "\n", "\r\n"]) {
    const document = textDocument(boundary.includes("\n") ? [word, "дальше"] : [`${word}${boundary}дальше`]);
    const plan = api.createHyphenCorrectionPlan(document, insertionChange(0, word.length, boundary), { words });
    const ready = api.prepareHyphenCorrectionPlanForCurrentDocument(document, plan);
    assert.equal(ready?.end.character, word.length);
    assert.equal(ready.replacement, "что-то");
    assert.equal(api.prepareHyphenCorrectionPlanForCurrentDocument(textDocument([word]), plan), null);
  }
  const document = textDocument([`${word}  `]);
  const instantPlan = api.createHyphenCorrectionPlan(document, insertionChange(0, word.length - 1, "о"), {
    instantWords: words,
  });
  const ready = api.prepareHyphenCorrectionPlanForCurrentDocument(document, instantPlan);
  assert.equal(ready?.end.character, word.length);
  assert.equal(ready.replacement, "что-то");
  assert.equal(api.prepareHyphenCorrectionPlanForCurrentDocument(textDocument([`${word}е`]), instantPlan), null);
});

test("hyphen correction keeps queued suffix after instant compact word expansion", async () => {
  const queuedSpace = await runHyphenTypingCorrection("мы чтото ", "мы чтот".length, "о", "мы чтото ".length);
  assert.deepEqual(queuedSpace, {
    line: "мы что-то ",
    cursor: "мы что-то ".length,
  });

  const queuedWord = await runHyphenTypingCorrection(
    "мы чтото дальше",
    "мы чтот".length,
    "о",
    "мы чтото дальше".length,
  );
  assert.deepEqual(queuedWord, {
    line: "мы что-то дальше",
    cursor: "мы что-то дальше".length,
  });

  const middleEdit = await runHyphenTypingCorrection(
    "мы чтото дальше",
    "мы чтот".length,
    "о",
    "мы чтото".length,
  );
  assert.deepEqual(middleEdit, {
    line: "мы что-то дальше",
    cursor: "мы что-то ".length,
  });

  const sentenceStart = await runHyphenTypingCorrection("чтото ", "чтот".length, "о", "чтото ".length);
  assert.deepEqual(sentenceStart, {
    line: "Что-то ",
    cursor: "Что-то ".length,
  });

  const suffixQueuedSpace = await runHyphenTypingCorrection(
    "мы ктонибудь ",
    "мы ктонибуд".length,
    "ь",
    "мы ктонибудь".length,
  );
  assert.deepEqual(suffixQueuedSpace, {
    line: "мы кто-нибудь ",
    cursor: "мы кто-нибудь ".length,
  });
});

test("hyphen instant correction does not invent trailing space; keeps a typed one", async () => {
  const withoutTypedSpace = await runHyphenTypingCorrection("чтото", "чтот".length, "о", "чтото".length);
  assert.deepEqual(withoutTypedSpace, {
    line: "Что-то",
    cursor: "Что-то".length,
  });

  const withTypedSpace = await runHyphenTypingCorrection("чтото", "чтот".length, "о", "чтото".length, {
    injectSpaceDuringDefer: true,
  });
  assert.deepEqual(withTypedSpace, {
    line: "Что-то ",
    cursor: "Что-то ".length,
  });
});

test("hyphen instant correction preserves space typed during defer window", async () => {
  const result = await runHyphenTypingCorrection("чтото", "чтот".length, "о", "чтото".length, {
    injectSpaceDuringDefer: true,
  });
  assert.deepEqual(result, {
    line: "Что-то ",
    cursor: "Что-то ".length,
  });
});

test("hyphen instant correction serializes overlapping space document change", async () => {
  const result = await runHyphenTypingCorrection("чтото", "чтот".length, "о", "чтото".length, {
    injectSpaceDuringDefer: true,
    queueSpaceDocumentChange: true,
  });
  assert.deepEqual(result, {
    line: "Что-то ",
    cursor: "Что-то ".length,
  });
});

test("hyphen correction leaves the caret with continued typing in the middle of a line", async () => {
  const result = await runHyphenTypingCorrection(
    "мы чтото дальше",
    "мы чтото".length,
    " ",
    "мы чтото ".length,
    { typeDuringApply: "и ", typeAfterApply: "н" },
  );
  assert.deepEqual(result, {
    line: "мы что-то и ндальше",
    cursor: "мы что-то и н".length,
  });
});

test("hyphen correction leaves a changed separator alone when a queued Space is stale", async () => {
  const result = await runHyphenTypingCorrection(
    "мы чтото\tдальше",
    "мы чтото".length,
    " ",
    "мы чтото\t".length,
  );
  assert.deepEqual(result, {
    line: "мы чтото\tдальше",
    cursor: "мы чтото\t".length,
  });
});

test("hyphen instant correction preserves a Space and continued typing during the edit", async () => {
  const result = await runHyphenTypingCorrection(
    "мы чтото. Дальше",
    "мы чтот".length,
    "о",
    "мы чтото".length,
    { typeDuringApply: " не", typeAfterApply: "т" },
  );
  assert.deepEqual(result, {
    line: "мы что-то нет. Дальше",
    cursor: "мы что-то нет".length,
  });
});

test("double-space comma still works after a boundary-triggered hyphen correction", async () => {
  const result = await runHyphenTypingCorrection(
    "мы чтото ",
    "мы чтото".length,
    " ",
    "мы чтото ".length,
    { typeAfterApply: " " },
  );
  assert.deepEqual(result, {
    line: "мы что-то, ",
    cursor: "мы что-то, ".length,
  });
});

test("hotstring expansion keeps typed boundary space in replacement", () => {
  const suggestions = new Map([
    [
      "кфс",
      {
        abbr: "кфс",
        replacement: "KFC",
        rawReplacement: "KFC",
        options: "*",
      },
    ],
  ]);
  assert.deepEqual(
    api.createHotstringExpansionPlan(textDocument(["кфс "]), insertionChange(0, 3, " "), suggestions),
    {
      start: { line: 0, character: 0 },
      end: { line: 0, character: 4 },
      replacement: "KFC ",
      cursor: { line: 0, character: 4 },
      typed: "кфс",
      expectedOriginal: "кфс ",
    },
  );
});

test("hyphen correction preserves sentence-initial capitalization after compact word expansion", () => {
  const instantWords = {
    чтото: "что-то",
    помоему: "по-моему",
  };

  assert.deepEqual(hyphenPlan("Чтот", "Чтот".length, "о", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 5 },
    replacement: "Что-то",
    cursor: { line: 0, character: 6 },
  });

  assert.deepEqual(hyphenPlan("Помоем", "Помоем".length, "у", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 7 },
    replacement: "По-моему",
    cursor: { line: 0, character: 8 },
  });
});

test("hyphen instant words exclude incomplete typo prefixes", () => {
  const fs = require("node:fs");
  const path = require("node:path");
  const instantPath = path.resolve(__dirname, "../resources/hyphen_instant_words.tsv");
  const instantWords = new Map();
  for (const line of fs.readFileSync(instantPath, "utf8").split(/\r?\n/u)) {
    if (!line.trim() || line.startsWith("#")) {
      continue;
    }
    const tab = line.indexOf("\t");
    if (tab <= 0) {
      continue;
    }
    instantWords.set(line.slice(0, tab), line.slice(tab + 1));
  }

  assert.equal(instantWords.has("ктот"), false);
  assert.equal(instantWords.has("котл"), false);
  assert.equal(instantWords.get("чтото"), "что-то");
  assert.equal(instantWords.get("когдато"), "когда-то");
  assert.equal(instantWords.get("ктото"), "кто-то");
  assert.equal(instantWords.get("какаято"), "какая-то");
  assert.equal(instantWords.get("какимто"), "каким-то");
  assert.equal(instantWords.get("какимито"), "какими-то");
  assert.equal(instantWords.has("ктоот"), false);
  assert.equal(instantWords.has("чегоот"), false);
  assert.equal(instantWords.get("почемуот"), "почему-то");
  assert.equal(instantWords.get("помоему"), "по-моему");
  assert.equal(instantWords.get("повашему"), "по-вашему");
  assert.equal(instantWords.has("повашем"), false);
  assert.equal(instantWords.has("всеот"), false);
  assert.equal(instantWords.has("всет"), false);
  assert.equal(instantWords.get("всетаки"), "все-таки");
  assert.equal(instantWords.get("ктон"), "кто-нибудь");
  assert.equal(instantWords.has("ктонибудь"), false);
  assert.equal(instantWords.get("какн"), "как-нибудь");
  assert.equal(instantWords.has("какнибудь"), false);
  assert.equal(instantWords.has("когданибудь"), false);
});

test("hyphen disk resources refresh after runtime files change", () => {
  const fs = require("node:fs");
  const os = require("node:os");
  const path = require("node:path");
  const runtimeDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-hyphen-"));
  const enginePath = path.join(runtimeDir, "hyphen_engine.json");
  const instantPath = path.join(runtimeDir, "hyphen_instant_words.tsv");

  try {
    api.clearHyphenResourcesCache();
    api.configureHyphenResources({
      getRuntimeDir: () => runtimeDir,
      getBundledResourcePath: (fileName) => path.join(runtimeDir, "missing", fileName),
      resourceStatTtlMs: 0,
    });

    fs.writeFileSync(enginePath, JSON.stringify({ words: { какимто: "какими-то" } }), "utf8");
    fs.writeFileSync(instantPath, "какимто\tкакими-то\n", "utf8");
    assert.equal(api.readHyphenWordsFromDisk().какимто, "какими-то");
    assert.equal(api.readHyphenInstantWordsFromDisk().какимто, "какими-то");

    fs.writeFileSync(enginePath, JSON.stringify({ words: { какимто: "каким-то" } }), "utf8");
    fs.writeFileSync(instantPath, "какимто\tкаким-то\n", "utf8");
    const changedAt = new Date(Date.now() + 2000);
    fs.utimesSync(enginePath, changedAt, changedAt);
    fs.utimesSync(instantPath, changedAt, changedAt);

    assert.equal(api.readHyphenWordsFromDisk().какимто, "каким-то");
    assert.equal(api.readHyphenInstantWordsFromDisk().какимто, "каким-то");
  } finally {
    api.clearHyphenResourcesCache();
    api.configureHyphenResources({
      getRuntimeDir: () => "",
      getBundledResourcePath: (fileName) => path.join("", fileName),
      resourceStatTtlMs: 1000,
    });
    fs.rmSync(runtimeDir, { recursive: true, force: true });
  }
});

test("hyphen correction expands по-моему and по-вашему compact forms while typing", () => {
  const instantWords = { помоему: "по-моему", повашему: "по-вашему" };

  assert.deepEqual(hyphenPlan("помоем", "помоем".length, "у", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 7 },
    replacement: "по-моему",
    cursor: { line: 0, character: 8 },
  });

  assert.deepEqual(hyphenPlan("повашем", "повашем".length, "у", { instantWords }), {
    kind: "replace",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 8 },
    replacement: "по-вашему",
    cursor: { line: 0, character: 9 },
  });
});

test("hasBlockingSameReplacementExtension keeps incomplete compact prefixes", () => {
  const words = { повашем: "по-вашему", повашему: "по-вашему", помоему: "по-моему", помоемuu: "по-моему" };

  assert.equal(api.hasBlockingSameReplacementExtension("повашем", "по-вашему", words), true);
  assert.equal(api.hasBlockingSameReplacementExtension("помоему", "по-моему", words), false);
  assert.equal(api.hasBlockingSameReplacementExtension("ктот", "кто-то", { ктот: "кто-то", ктото: "кто-то" }), true);
});

test("hyphen correction does not expand partial compact typos before the final letter", () => {
  assert.equal(hyphenPlan("кто", "кто".length, "т", { instantWords: { ктото: "кто-то" } }), null);
});

test("hyphen correction keeps ambiguous ot prefixes on boundary only", () => {
  assert.equal(hyphenPlan("всео", "всео".length, "т", { instantWords: {} }), null);

  assert.deepEqual(
    hyphenPlan("всеот", "всеот".length, " ", {
      words: { всеот: "все-то", всеото: "всего-то" },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 5 },
      replacement: "все-то",
      cursor: { line: 0, character: 7 },
    },
  );
});

test("instant safe word match uses the trailing word only", () => {
  assert.deepEqual(api.instantSafeWordMatch("привет ктото", { ктото: "кто-то" }), {
    eraseLength: 5,
    replacement: "кто-то",
  });

  assert.equal(api.instantSafeWordMatch("ктот", { ктото: "кто-то" }), null);
});

test("hyphen correction replaces compact words at word boundaries", () => {
  assert.deepEqual(
    hyphenPlan("какнибудь", "какнибудь".length, " ", {
      words: { какнибудь: "как-нибудь" },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 9 },
      replacement: "как-нибудь",
      cursor: { line: 0, character: 11 },
    },
  );

  assert.deepEqual(
    hyphenPlan("Какнибудь", "Какнибудь".length, " ", {
      words: { какнибудь: "как-нибудь" },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 9 },
      replacement: "Как-нибудь",
      cursor: { line: 0, character: 11 },
    },
  );

  assert.deepEqual(
    hyphenPlan("ктото", "ктото".length, " ", {
      words: { ктото: "кто-то" },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 5 },
      replacement: "кто-то",
      cursor: { line: 0, character: 7 },
    },
  );

  assert.deepEqual(
    hyphenPlan("какаято", "какаято".length, " ", {
      words: { какаято: "какая-то" },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 7 },
      replacement: "какая-то",
      cursor: { line: 0, character: 9 },
    },
  );

  assert.deepEqual(
    hyphenPlan("какимто", "какимто".length, " ", {
      words: { какимто: "каким-то", какимито: "какими-то" },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 7 },
      replacement: "каким-то",
      cursor: { line: 0, character: 9 },
    },
  );

  assert.equal(
    hyphenPlan("как-нибудь", "как-нибудь".length, " ", {
      words: { какнибудь: "как-нибудь" },
    }),
    null,
  );

  assert.equal(
    hyphenPlan("кто-либо", "кто-либо".length, " ", {
      words: { ктол: "кто-либо" },
    }),
    null,
  );
});

test("instant hyphen suffix match only expands unambiguous shortcuts", () => {
  assert.equal(api.instantHyphenSuffixMatch("какойн", hyphenSuffixRules), null);
  assert.equal(api.instantHyphenSuffixMatch("ктол", hyphenSuffixRules), null);
  assert.equal(api.instantHyphenSuffixMatch("Ктон", hyphenSuffixRules), null);
  assert.equal(api.hasLongerSameReplacementSuffixContinuation("ктон", "кто-нибудь", hyphenSuffixRules), true);

  const customRules = [{ affix: "бар", shortcuts: ["x"], forms: ["где", "фу"] }];
  assert.deepEqual(api.instantHyphenSuffixMatch("фуx", customRules), {
    eraseLength: 3,
    replacement: "фу-бар",
  });
});

test("instant hyphen suffix match only applies to the trailing word", () => {
  assert.equal(api.instantHyphenSuffixMatch("ктогдан", hyphenSuffixRules), null);
  assert.equal(api.instantHyphenSuffixMatch("ктокогдан", hyphenSuffixRules), null);
  assert.equal(api.instantHyphenSuffixMatch("приветкогдан", hyphenSuffixRules), null);
  assert.equal(api.instantHyphenSuffixMatch("когдан", hyphenSuffixRules), null);
  assert.equal(api.instantHyphenSuffixMatch("привет когдан", hyphenSuffixRules), null);
});

test("instant hyphen full suffix match only applies to the trailing word", () => {
  assert.equal(api.instantHyphenFullSuffixMatch("ктокогданибудь", hyphenSuffixRules), null);

  assert.deepEqual(api.instantHyphenFullSuffixMatch("когданибудь", hyphenSuffixRules), {
    eraseLength: 11,
    replacement: "когда-нибудь",
  });

  assert.deepEqual(api.instantHyphenFullSuffixMatch("привет когданибудь", hyphenSuffixRules), {
    eraseLength: 11,
    replacement: "когда-нибудь",
  });
});

test("instant hyphen after-dash match only applies to the trailing word", () => {
  assert.equal(api.instantHyphenAfterDashMatch("ктокогда-н", hyphenSuffixRules), null);
  assert.equal(api.instantHyphenAfterDashMatch("prefixкто-л", hyphenSuffixRules), null);

  assert.deepEqual(api.instantHyphenAfterDashMatch("когда-н", hyphenSuffixRules), {
    eraseLength: 1,
    replacement: "нибудь",
  });

  assert.deepEqual(api.instantHyphenAfterDashMatch("привет когда-н", hyphenSuffixRules), {
    eraseLength: 1,
    replacement: "нибудь",
  });
});

test("instant hyphen expands safe suffix typos ending in n or l", () => {
  const instantWords = {
    кгодан: "когда-нибудь",
    ктол: "кто-либо",
    какойл: "какой-либо",
  };

  assert.deepEqual(api.instantSafeWordMatch("кгодан", instantWords), {
    eraseLength: 6,
    replacement: "когда-нибудь",
  });

  assert.deepEqual(
    hyphenPlan("кгода", "кгода".length, "н", {
      instantWords,
      words: { ...instantWords },
    }),
    {
      kind: "replace",
      start: { line: 0, character: 0 },
      end: { line: 0, character: 6 },
      replacement: "когда-нибудь",
      cursor: { line: 0, character: 12 },
    },
  );

  assert.deepEqual(api.instantSafeWordMatch("какойл", instantWords), {
    eraseLength: 6,
    replacement: "какой-либо",
  });
});

test("hyphen correction expands typed shortcuts after an explicit hyphen", () => {
  assert.deepEqual(hyphenPlan("когда-", "когда-".length, "н", { suffixRules: hyphenSuffixRules }), {
    kind: "replace",
    start: { line: 0, character: 6 },
    end: { line: 0, character: 7 },
    replacement: "нибудь",
    cursor: { line: 0, character: 12 },
  });

  assert.deepEqual(hyphenPlan("кто-", "кто-".length, "л", { suffixRules: hyphenSuffixRules }), {
    kind: "replace",
    start: { line: 0, character: 4 },
    end: { line: 0, character: 5 },
    replacement: "либо",
    cursor: { line: 0, character: 8 },
  });

  assert.deepEqual(hyphenPlan("все-", "все-".length, "т", { suffixRules: hyphenSuffixRules }), {
    kind: "replace",
    start: { line: 0, character: 4 },
    end: { line: 0, character: 5 },
    replacement: "таки",
    cursor: { line: 0, character: 8 },
  });

  assert.equal(hyphenPlan("когда-", "когда-".length, "о", { suffixRules: hyphenSuffixRules }), null);
});

test("capitalization correction fixes two initial caps after the first lowercase letter", () => {
  assertCapPlan("THe", 2, "e", {
    reason: "twoInitialCaps",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 3 },
    replacement: "The",
    expectedOriginal: "THe",
  });

  assertCapPlan("ПРи", 2, "и", {
    reason: "twoInitialCaps",
    start: { line: 0, character: 0 },
    end: { line: 0, character: 3 },
    replacement: "При",
    expectedOriginal: "ПРи",
  });

  assert.equal(capitalizationPlan("USAi", 3, "i"), null);
});

test("capitalization correction fixes lowercase contractions with accidental caps", () => {
  assertCapPlan("don'T", 4, "T", {
    reason: "apostropheCaps",
    start: { line: 0, character: 4 },
    end: { line: 0, character: 5 },
    replacement: "t",
    expectedOriginal: "T",
  });

  assert.equal(capitalizationPlan("O'N", 2, "N"), null);
  assert.equal(capitalizationPlan("l'I", 2, "I"), null);
});

test("capitalization correction raises safe sentence starts after word completion", () => {
  assertCapPlan("привет ", "привет".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: 0 },
    end: { line: 0, character: "привет".length },
    replacement: "Привет",
    expectedOriginal: "привет",
  });

  const afterPeriod = "Привет. как ";
  assertCapPlan(afterPeriod, "Привет. как".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "Привет. ".length },
    end: { line: 0, character: "Привет. как".length },
    replacement: "Как",
    expectedOriginal: "как",
  });

  const afterSpeaker = "Марина: привет ";
  assertCapPlan(afterSpeaker, "Марина: привет".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "Марина: ".length },
    end: { line: 0, character: "Марина: привет".length },
    replacement: "Привет",
    expectedOriginal: "привет",
  }, { speakerNames: ["Марина"] });

  assertCapPlan("Карлыгаш: н", "Карлыгаш: ".length, "н", {
    reason: "sentenceInitialTyping",
    start: { line: 0, character: "Карлыгаш: ".length },
    end: { line: 0, character: "Карлыгаш: ".length + 1 },
    replacement: "Н",
    expectedOriginal: "н",
  }, { speakerNames: ["Карлыгаш"] });

  assertCapPlan("Карлыгаш: не ", "Карлыгаш: не".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "Карлыгаш: ".length },
    end: { line: 0, character: "Карлыгаш: не".length },
    replacement: "Не",
    expectedOriginal: "не",
  }, { speakerNames: ["Карлыгаш"] });

  assert.equal(capitalizationPlan("он сказал как ", "он сказал как".length, " "), null);
  assert.equal(capitalizationPlan("Марина: привет ", "Марина: привет".length, " "), null);
  assert.equal(capitalizationPlan("iPhone ", "iPhone".length, " "), null);
  assertCapPlan("Модератор: Iphone ", "Модератор: Iphone".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "Модератор: ".length },
    end: { line: 0, character: "Модератор: Iphone".length },
    replacement: "iPhone",
    expectedOriginal: "Iphone",
  });
  assert.equal(capitalizationPlan("Привет, потому ", "Привет, потому".length, " "), null);
  assert.equal(capitalizationPlan("Привет , потому ", "Привет , потому".length, " "), null);

  const afterSpeakerIphone = "Марина: iphone ";
  assertCapPlan(afterSpeakerIphone, "Марина: iphone".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "Марина: ".length },
    end: { line: 0, character: "Марина: iphone".length },
    replacement: "iPhone",
    expectedOriginal: "iphone",
  }, { speakerNames: ["Марина"] });

  const afterSpeakerIos = "Марина: ios ";
  assertCapPlan(afterSpeakerIos, "Марина: ios".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "Марина: ".length },
    end: { line: 0, character: "Марина: ios".length },
    replacement: "iOS",
    expectedOriginal: "ios",
  }, { speakerNames: ["Марина"] });

  assertCapPlan("я купил iphone ", "я купил iphone".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "я купил ".length },
    end: { line: 0, character: "я купил iphone".length },
    replacement: "iPhone",
    expectedOriginal: "iphone",
  });

  assertCapPlan("Марина: ozon ", "Марина: ozon".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "Марина: ".length },
    end: { line: 0, character: "Марина: ozon".length },
    replacement: "Ozon",
    expectedOriginal: "ozon",
  }, {
    speakerNames: ["Марина"],
    capitalizationExceptions: api.createCapitalizationExceptionMap(["Ozon"]),
  });

  const afterStraightQuote = 'Он сказал: "я ';
  assert.equal(capitalizationPlan(afterStraightQuote, 'Он сказал: "я'.length, " ")?.replacement, "Я");

  const afterRussianQuote = "Он сказал: «я ";
  assert.equal(capitalizationPlan(afterRussianQuote, "Он сказал: «я".length, " ")?.replacement, "Я");

  assert.equal(capitalizationPlan("Он сказал: я ", "Он сказал: я".length, " "), null);
});

test("capitalization correction raises known names from collection", () => {
  assertCapPlan("это малика ", "это малика".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "это ".length },
    end: { line: 0, character: "это малика".length },
    replacement: "Малика",
    expectedOriginal: "малика",
  }, { nameCandidates: ["Малика"] });

  assertCapPlan("это екатерина, ", "это екатерина,".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: "это ".length },
    end: { line: 0, character: "это екатерина,".length },
    replacement: "Екатерина,",
    expectedOriginal: "екатерина,",
  }, { nameCandidates: ["Екатерина"] });

  assert.equal(
    capitalizationPlan("это малика ", "это малика".length, " ", {
      nameCandidates: ["Малика"],
      correctionOptions: { names: false },
    }),
    null,
  );
});

test("capitalization correction suppression remembers rejected same-context correction", () => {
  const lineText = "не давай. привет ";
  const plan = capitalizationPlan(lineText, "не давай. привет".length, " ");
  const documentKey = "file:///subtitle.srt";
  const originalText = "привет";

  api.clearCapitalizationCorrectionSuppressions();
  assert.equal(api.isCapitalizationCorrectionSuppressed(documentKey, plan, originalText, lineText, 1000), false);

  api.rememberCapitalizationCorrectionSuppression(documentKey, plan, originalText, lineText, 1000);
  assert.equal(api.isCapitalizationCorrectionSuppressed(documentKey, plan, originalText, lineText, 1001), true);
  assert.equal(
    api.isCapitalizationCorrectionSuppressed(documentKey, plan, originalText, "мы давай. привет ", 1001),
    false,
  );
  assert.equal(
    api.isCapitalizationCorrectionSuppressed(
      documentKey,
      plan,
      originalText,
      lineText,
      1000 + api.CAPITALIZATION_SUPPRESSION_TTL_MS + 1,
    ),
    false,
  );
});

test("word boundary capitalization distinguishes names and brands from ordinary words", () => {
  for (const [text, expected] of [
    ["поехали в казахстан", "Казахстан"], ["долго жили в казахстане", "Казахстане"],
    ["выбрали казахстанский", undefined], ["читаю роман", undefined], ["его зовут роман", "Роман"],
    ["сходили в магазин магнит", "Магнит"], ["нашли новый магнит", undefined],
  ]) {
    assert.equal(capitalizationPlan(text + " ", text.length, " ")?.replacement, expected, text);
  }
});

test("capitalization correction lowers accidental Russian uppercase before commas", () => {
  assertCapPlan("ТакоЙ, ", "ТакоЙ,".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: 0 },
    end: { line: 0, character: "ТакоЙ,".length },
    replacement: "Такой,",
    expectedOriginal: "ТакоЙ,",
  });

  assertCapPlan("такОЙ, ", "такОЙ,".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: 0 },
    end: { line: 0, character: "такОЙ,".length },
    replacement: "Такой,",
    expectedOriginal: "такОЙ,",
  });

  assert.equal(capitalizationPlan("США, ", "США,".length, " "), null);
  assert.equal(capitalizationPlan("iOS, ", "iOS,".length, " "), null);
  assert.equal(capitalizationPlan("ТакоЙ. ", "ТакоЙ.".length, " "), null);
});

test("capitalization correction skips hotstring abbreviations before expansion", () => {
  const hotstringAbbreviations = new Set(["ме", "оз"]);

  assert.equal(
    capitalizationPlan("ме", "ме".length, " ", { hotstringAbbreviations }),
    null,
  );
  assert.equal(
    capitalizationPlan("оз", "оз".length, " ", { hotstringAbbreviations }),
    null,
  );
  assertCapPlan("меня", "меня".length, " ", {
    reason: "wordBoundary",
    start: { line: 0, character: 0 },
    end: { line: 0, character: "меня".length },
    replacement: "Меня",
    expectedOriginal: "меня",
  });
});

test("capitalization correction plans carry expectedOriginal for stale document guard", () => {
  const plan = capitalizationPlan("ме", "ме".length, " ", {
    hotstringAbbreviations: new Set(["оз"]),
  });
  assert.ok(plan);
  assert.equal(plan.expectedOriginal, "ме");
});
