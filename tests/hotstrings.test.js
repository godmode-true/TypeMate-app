const { test } = require("node:test");
const { withMockVscode } = require("./mock-vscode");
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

test("hotstring catalog entries produce editor badge hints", () => {
  const entry = api.parseHotstringCatalogLine("cars||%D1%80%D0%BE%D0%BB%D1%81|Rolls-Royce");

  assert.deepEqual(entry, {
    categoryId: "cars",
    options: "",
    abbr: "ролс",
    replacement: "Rolls-Royce",
    rawReplacement: "Rolls-Royce",
  });

  const suggestions = new Map([
    ["ролс", { categoryId: "cars", options: "", abbr: "ролс", replacement: "Rolls-Royce" }],
  ]);
  const hint = api.findHotstringHintForLinePrefix("Модератор: ролс", "", suggestions);

  assert.deepEqual(
    {
      categoryId: hint.categoryId,
      options: hint.options,
      abbr: hint.abbr,
      replacement: hint.replacement,
      typed: hint.typed,
    },
    {
      categoryId: "cars",
      options: "",
      abbr: "ролс",
      replacement: "Rolls-Royce",
      typed: "ролс",
    },
  );
  assert.equal(hint.matches.length, 1);
  assert.equal(api.formatHotstringHintBadgeText(hint), "→\u2009Rolls-Royce");
  assert.equal(api.findHotstringHintForLinePrefix("Модератор: ролс", " уже есть", suggestions), null);
});

test("hotstring hints keep quoted replacements but hide quotes in display text", () => {
  const rahat = api.parseHotstringCatalogLine("food_drinks||%D1%80%D0%B0%D1%85|%22%D0%A0%D0%B0%D1%85%D0%B0%D1%82%22");
  const bear = api.parseHotstringCatalogLine(
    "beer||%D0%B1%D0%B5%D0%BC|%C2%AB%D0%91%D0%B5%D0%BB%D1%8B%D0%B9%20%D0%BC%D0%B5%D0%B4%D0%B2%D0%B5%D0%B4%D1%8C%C2%BB",
  );
  const suggestions = new Map([
    ["рах", rahat],
    ["бем", bear],
  ]);

  const exact = api.findHotstringHintForLinePrefix("рах", "", suggestions);
  assert.equal(exact.replacement, "«Рахат»");
  assert.equal(api.formatHotstringHintBadgeText(exact), "→\u2009Рахат");

  for (const [typed, replacement] of [
    ["раха", "«Рахата»"],
    ["раху", "«Рахату»"],
    ["рахе", "«Рахате»"],
    ["рахом", "«Рахатом»"],
    ["рахам", "«Рахатам»"],
    ["рахами", "«Рахатами»"],
    ["рахах", "«Рахатах»"],
  ]) {
    const hint = api.findHotstringHintForLinePrefix(typed, "", suggestions);
    assert.equal(hint.abbr, typed);
    assert.equal(hint.replacement, replacement);
    assert.equal(api.formatHotstringHintBadgeText(hint), `→\u2009${replacement.slice(1, -1)}`);
  }

  assert.equal(api.findHotstringHintForLinePrefix("беме", "", suggestions), null);
});

test("hotstring runtime loads catalog entries without registering AHK hotstrings", () => {
  const runtimeSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_runtime.ahk"), "utf8");

  assert.match(runtimeSource, /static CatalogEntries\(categoryId := ""\) \{/u);
  assert.match(runtimeSource, /static CanRegisterEntry\(entry\) \{/u);
  assert.match(runtimeSource, /HotstringGuard\.LoadAbbreviations\(\)/u);
  assert.doesNotMatch(runtimeSource, /Hotstring\(|EnableEntry|GeneratedVariantEntries|HandlerOptions|ActivateGeneratedVariants/u);
});

test("hotstring suffix variants yield to exact abbreviation conflicts", () => {
  const suggestions = new Map([
    [
      "рах",
      {
        categoryId: "food_drinks",
        options: "",
        abbr: "рах",
        replacement: "Рахат",
        rawReplacement: '"Рахат"',
      },
    ],
    [
      "раха",
      {
        categoryId: "custom",
        options: "",
        abbr: "раха",
        replacement: "Другая замена",
        rawReplacement: "Другая замена",
      },
    ],
  ]);

  const hint = api.findHotstringHintForLinePrefix("раха", "", suggestions);
  assert.equal(hint.categoryId, "custom");
  assert.equal(hint.replacement, "Другая замена");
});

test("hotstring editor badge hints honor configured prefix length", () => {
  const suggestions = new Map([
    ["ки", { categoryId: "cars", options: "", abbr: "ки", replacement: "Kia" }],
    ["киндер", { categoryId: "kids", options: "", abbr: "киндер", replacement: "Kinder" }],
    ["киткат", { categoryId: "food_drinks", options: "", abbr: "киткат", replacement: "KitKat" }],
  ]);

  const oneLetterHint = api.findHotstringHintForLinePrefix("к", "", suggestions);
  assert.deepEqual(
    oneLetterHint.matches.map((match) => match.abbr),
    ["ки", "киндер", "киткат"],
  );
  assert.equal(
    api.formatHotstringHintBadgeText(oneLetterHint),
    "и\u2009→\u2009Kia\u2009·\u2009индер\u2009→\u2009Kinder\u2009·\u2009+1",
  );
  assert.equal(api.findHotstringHintForLinePrefix("к", "", suggestions, { minPrefixLength: 2 }), null);

  const broadHint = api.findHotstringHintForLinePrefix("ки", "", suggestions);
  assert.deepEqual(
    broadHint.matches.map((match) => match.abbr),
    ["ки", "киндер", "киткат"],
  );
  assert.equal(
    api.formatHotstringHintBadgeText(broadHint),
    "→\u2009Kia\u2009·\u2009ндер\u2009→\u2009Kinder\u2009·\u2009+1",
  );
  assert.equal(api.formatHotstringHintBadgeText(broadHint, { maxMatches: 1 }), "→\u2009Kia\u2009·\u2009+2");
  assert.equal(api.normalizeHotstringHintBadgeMaxMatches(0), 1);
  assert.equal(api.normalizeHotstringHintBadgeMaxMatches(99), 6);
  assert.equal(api.normalizeHotstringHintBadgeMaxMatches("bad"), 2);

  const narrowedHint = api.findHotstringHintForLinePrefix("кин", "", suggestions);
  assert.deepEqual(
    narrowedHint.matches.map((match) => match.abbr),
    ["киндер"],
  );
  assert.equal(api.formatHotstringHintBadgeText(narrowedHint), "дер\u2009→\u2009Kinder");
  assert.deepEqual(
    api.formatHotstringHintBadgeSegments(narrowedHint).parts.map(({ kind, text }) => ({ kind, text })),
    [
      { kind: "secondary", text: "дер" },
      { kind: "primary", text: "→" },
      { kind: "primary", text: "Kinder" },
    ],
  );
});

test("hotstring status bar shows one rightmost replacement as the abbreviation changes", () => {
  const suggestions = new Map([
    ["ки", { categoryId: "cars", options: "", abbr: "ки", replacement: "Kia" }],
    ["киндер", { categoryId: "kids", options: "", abbr: "киндер", replacement: "Kinder" }],
    ["киткат", { categoryId: "food_drinks", options: "", abbr: "киткат", replacement: "KitKat" }],
  ]);

  const ids = [];
  const item = { show() { this.visible = true; }, hide() { this.visible = false; }, dispose() {} };
  const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/hotstring-hint-ui");
  const cached = require.cache[modulePath];
  delete require.cache[modulePath];
  try {
    const ui = withMockVscode(() => require(modulePath), { window: {
      createStatusBarItem(id, alignment, priority) {
        ids.push(id);
        assert.equal(alignment, 2);
        assert.ok(priority < -1000);
        return item;
      },
    } });
    ui.registerHotstringHintStatusBar({ subscriptions: [] });
    assert.deepEqual(ids, ["typemate.hotstringHint"]);
    assert.ok(item.color);
    ui.updateHotstringHintStatusBar(api.findHotstringHintForLinePrefix("ки", "", suggestions));
    assert.equal(item.text, "│\u202fKia\u202f│");
    assert.equal(item.tooltip, "ки → Kia");
    assert.equal(item.visible, true);
    ui.updateHotstringHintStatusBar(api.findHotstringHintForLinePrefix("кин", "", suggestions));
    assert.equal(item.text, "│\u202fKinder\u202f│");
    assert.match(item.tooltip, /Допишите «киндер»/u);
    ui.updateHotstringHintStatusBar(api.findHotstringHintForLinePrefix("киндер", "", suggestions),
      config({ hotstringHintStatusBarEnabled: false }));
    assert.equal(item.visible, false);
    ui.updateHotstringHintStatusBar(null);
    assert.equal(item.visible, false);
    ui.disposeHotstringHintUi();
  } finally {
    require.cache[modulePath] = cached;
  }
});

test("a completed abbreviation is shown on the caret event and cleared when typing continues", (t) => {
  const item = { show() { this.visible = true; }, hide() { this.visible = false; }, dispose() {} };
  let text = "ф";
  const document = { uri: { scheme: "untitled" }, lineAt: () => ({ text }), lineCount: 1, version: 1 };
  const editor = { document };
  function type(word) {
    text = word;
    document.version++;
    editor.selection = { active: { line: 0, character: word.length }, isEmpty: true };
    editor.selections = [editor.selection];
  }
  type("ф");
  const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/hotstring-hint-ui");
  const cached = require.cache[modulePath];
  delete require.cache[modulePath];
  t.after(() => { require.cache[modulePath] = cached; });
  const ui = withMockVscode(() => require(modulePath), { window: {
    activeTextEditor: editor,
    state: { focused: true },
    createStatusBarItem: () => item,
  } });
  try {
    ui.configureHotstringHintUi({ readEnabledHotstringSuggestions: () => new Map([
      ["фл", { abbr: "фл", replacement: "Flash", options: "" }],
    ]) });
    ui.registerHotstringHintStatusBar({ subscriptions: [] });
    assert.equal(item.visible, false);
    type("фл");
    ui.updateHotstringHintUi();
    assert.equal(item.visible, true);
    assert.match(item.text, /Flash/u);
    type("фла");
    ui.updateHotstringHintUi();
    assert.equal(item.visible, false);
  } finally {
    ui.disposeHotstringHintUi();
  }
});

test("hotstring hints show arrow only when typed prefix is a complete abbreviation", () => {
  const suggestions = new Map([
    ["бе", { categoryId: "beer", options: "", abbr: "бе", replacement: "Burn" }],
    ["бер", { categoryId: "words", options: "", abbr: "бер", replacement: "Bereke" }],
    ["банк", { categoryId: "banks", options: "", abbr: "банк", replacement: "Bereke Bank" }],
  ]);

  const hint = api.findHotstringHintForLinePrefix("бе", "", suggestions);
  assert.equal(hint.matches[0].exact, true);
  assert.equal(api.formatHotstringHintBadgeText(hint), "→\u2009Burn\u2009·\u2009р\u2009→\u2009Bereke");
  assert.equal(api.formatHotstringHintBadgeText(hint, { maxMatches: 1 }), "→\u2009Burn\u2009·\u2009+1");
  const badge = api.formatHotstringHintBadgeSegments(hint);
  assert.equal(badge.primary, "→\u2009Burn");
  assert.equal(badge.secondary, "\u2009·\u2009р\u2009→\u2009Bereke");
  assert.deepEqual(
    badge.parts.map((part) => part.kind),
    ["primary", "primary", "separator", "secondary", "secondary", "secondary"],
  );
  assert.deepEqual(api.buildHotstringHintBadgeDecorationParts(badge), [
    { kind: "primary", text: "→", position: "first" },
    { kind: "primary", text: "Burn", position: "primaryAfterLead" },
    { kind: "separator", text: "·", position: "separator" },
    { kind: "secondary", text: "р", position: "middle" },
    { kind: "secondary", text: "→", position: "middle" },
    { kind: "secondary", text: "Bereke", position: "last" },
  ]);
});

test("hotstring exact badge keeps full replacement while budget allows", () => {
  const suggestions = new Map([
    ["квк", { categoryId: "phrases", options: "", abbr: "квк", replacement: "Как вам кажется" }],
  ]);
  const hint = api.findHotstringHintForLinePrefix("Нурсулу: квк", "", suggestions);

  assert.equal(api.formatHotstringHintBadgeText(hint), "→\u2009Как вам кажется");
  assert.equal(api.formatHotstringHintBadgeText(hint, { displayBudget: 32 }), "→\u2009Как вам кажется");
  assert.equal(api.formatHotstringHintBadgeText(hint, { displayBudget: 12 }), "→\u2009Как вам ка…");
});

test("hotstring hints sort abbreviation matches alphabetically", () => {
  const suggestions = new Map([
    ["мерси", { categoryId: "words", options: "", abbr: "мерси", replacement: "Merci" }],
    ["мерседес", { categoryId: "cars", options: "", abbr: "мерседес", replacement: "Mercedes" }],
    ["мерсе", { categoryId: "cars", options: "", abbr: "мерсе", replacement: "Mercedes" }],
  ]);

  const hint = api.findHotstringHintForLinePrefix("мер", "", suggestions);
  assert.deepEqual(
    hint.matches.map((match) => match.abbr),
    ["мерсе", "мерседес", "мерси"],
  );
  assert.equal(
    api.formatHotstringHintBadgeText(hint),
    "се\u2009→\u2009Mercedes\u2009·\u2009седес\u2009→\u2009Mercedes\u2009·\u2009+1",
  );
});

test("dashboard hotstring edits keep category files alphabetically sorted", () => {
  const editorSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_editor.ahk"), "utf8");

  assert.match(editorSource, /static AddEntryToCategoryFile[\s\S]*?this\.SortHotstringFile\(filePath, categoryId\)/u);
  assert.match(
    editorSource,
    /static MoveDashboardEntry[\s\S]*?this\.SortHotstringFile\(sourceFilePath, sourceCategoryId\)[\s\S]*?this\.SortHotstringFile\(targetFilePath, targetCategoryId\)/u,
  );
  assert.match(editorSource, /static UpdateEntryResult[\s\S]*?this\.SortHotstringFile\(filePath, categoryId\)/u);
  assert.match(editorSource, /static DeleteEntryResult[\s\S]*?this\.SortHotstringFile\(filePath, categoryId\)/u);
  assert.match(editorSource, /static SortEntries[\s\S]*?this\.CompareHotstringEntries\(entry, existing\)/u);
  assert.match(
    editorSource,
    /static CompareHotstringEntries[\s\S]*?StrCompare\(this\.HotstringSortKey\(left\.abbr\), this\.HotstringSortKey\(right\.abbr\), "Locale"\)/u,
  );
});

test("hotstring runtime keeps catalog data only for VS Code expansion", () => {
  const runtimeSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_runtime.ahk"), "utf8");
  const guardSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_guard.ahk"), "utf8");
  const hotstringDir = path.resolve(__dirname, "../includes/hotstrings");
  const typeMateSource = fs.readFileSync(path.resolve(__dirname, "../TypeMate.ahk"), "utf8");

  assert.match(runtimeSource, /static CatalogEntries\(/u);
  assert.match(runtimeSource, /HotstringGuard\.LoadAbbreviations\(\)/u);
  assert.doesNotMatch(runtimeSource, /ActivateGeneratedVariants|EnableEntry|WithCategory|Hotstring\(/u);
  assert.doesNotMatch(guardSource, /InputHook|CanExpand|TryExpandEditedWord|OnChar\(/u);
  assert.match(guardSource, /static ClearPostUndoSignal\(/u);
  assert.doesNotMatch(guardSource, /Hotkey\("Space"|HandlePostUndoSpace|SetPostUndoSpaceHotkeyEnabled/u);
  assert.doesNotMatch(typeMateSource, /#Include includes\\hotstrings\\/u);

  for (const fileName of fs.readdirSync(hotstringDir).filter((name) => name.endsWith(".ahk"))) {
    const fileSource = fs.readFileSync(path.join(hotstringDir, fileName), "utf8");
    assert.doesNotMatch(fileSource, /HotstringGuard\.CanExpand|#HotIf/u, `${fileName} should not register AHK hotstrings`);
  }
});

test("hotstring expansion in VS Code replaces abbreviation and boundary atomically", () => {
  const suggestions = new Map([
    [
      "ме",
      {
        categoryId: "shopping",
        options: "",
        abbr: "ме",
        replacement: '"Мечта"',
        rawReplacement: '"Мечта"',
      },
    ],
    [
      "нексия",
      {
        categoryId: "cars",
        options: "",
        abbr: "нексия",
        replacement: "Nexia",
        rawReplacement: "Nexia",
      },
    ],
  ]);

  const mePrefix = "Айсулу: Нет. Он сказал: ";
  const meLine = `${mePrefix}ме`;
  const mePlan = api.createHotstringExpansionPlan(
    textDocument([`${meLine} `]),
    insertionChange(0, meLine.length, " "),
    suggestions,
  );
  assert.deepEqual(mePlan, {
    start: { line: 0, character: mePrefix.length },
    end: { line: 0, character: meLine.length + 1 },
    replacement: "«Мечта» ",
    cursor: { line: 0, character: mePrefix.length + "«Мечта» ".length },
    typed: "ме",
    expectedOriginal: "ме ",
  });

  const nexiaPrefix = "Нурсулу: Я думал, что ";
  const nexiaLine = `${nexiaPrefix}нексия`;
  const tabPlan = api.createHotstringExpansionPlan(
    textDocument([`${nexiaLine}\t`]),
    insertionChange(0, nexiaLine.length, "\t"),
    suggestions,
  );
  assert.equal(tabPlan, null);
});

test("hotstring expansion capitalizes sentence-initial replacements", () => {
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
  ]);

  const sentencePrefix = "Нурсулу: Нет. ";
  const sentenceLine = `${sentencePrefix}квд`;
  const sentencePlan = api.createHotstringExpansionPlan(
    textDocument([`${sentenceLine} `]),
    insertionChange(0, sentenceLine.length, " "),
    suggestions,
    { speakerNames: ["Нурсулу"] },
  );
  assert.equal(sentencePlan.replacement, "Как вы думаете ");

  const midSentencePrefix = "он сказал ";
  const midSentenceLine = `${midSentencePrefix}квд`;
  const midSentencePlan = api.createHotstringExpansionPlan(
    textDocument([`${midSentenceLine} `]),
    insertionChange(0, midSentenceLine.length, " "),
    suggestions,
    { speakerNames: ["Нурсулу"] },
  );
  assert.equal(midSentencePlan.replacement, "как вы думаете ");
});

test("hotstring hint debounce ignores a caret whose document line was replaced", () => {
  let lineAtCalls = 0;
  const editor = {
    document: {
      uri: { scheme: "file" },
      lineCount: 1,
      lineAt() {
        lineAtCalls += 1;
        throw new Error("Illegal value for line");
      },
    },
  };

  assert.equal(api.createHotstringHintForEditorPosition(editor, { line: 1, character: 0 }, new Map()), null);
  assert.equal(lineAtCalls, 0);
});

test("hotstring catalog revision makes dashboard additions available without reloading VS Code", () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-hotstring-revision-"));
  const catalogModulePath = path.resolve(
    __dirname,
    "../vscode-extension/typemate-vscode/lib/hotstring-catalog.js",
  );
  delete require.cache[require.resolve(catalogModulePath)];
  const catalog = require(catalogModulePath);

  try {
    const hotstringsDir = path.join(tempDir, "hotstrings");
    fs.mkdirSync(hotstringsDir, { recursive: true });
    fs.writeFileSync(
      path.join(tempDir, "settings.ini"),
      [
        "[Hotstrings]",
        "__enabled=1",
        "imena=1",
        "[HotstringCategories]",
        "Order=imena",
        "[HotstringCategory.imena]",
        "Name=Имена",
        "Archived=0",
        "",
      ].join(os.EOL),
      "utf8",
    );
    const categoryPath = path.join(hotstringsDir, "imena.ahk");
    fs.writeFileSync(categoryPath, "::стар::Старое\n", "utf8");
    catalog.configureHotstringCatalog({
      getDataDir: () => tempDir,
      getRuntimeDir: () => tempDir,
      getBundledCatalogPath: () => "",
    });

    const before = catalog.readEnabledHotstringSuggestions();
    assert.equal(before.get("стар").replacement, "Старое");
    assert.equal(catalog.readEnabledHotstringAbbreviations().has("стар"), true);
    assert.equal(catalog.readEnabledHotstringTitleWords().has("старое"), true);

    fs.writeFileSync(categoryPath, "::фер::Феруза:\n", "utf8");
    const stillCached = catalog.readEnabledHotstringSuggestions();
    assert.equal(stillCached.has("фер"), false);

    fs.writeFileSync(
      path.join(tempDir, catalog.HOTSTRING_CATALOG_REVISION_FILE),
      "revision-1",
      "utf8",
    );
    const refreshedAbbreviations = catalog.readEnabledHotstringAbbreviations();
    assert.equal(refreshedAbbreviations.has("фер"), true);
    assert.equal(refreshedAbbreviations.has("стар"), false);
    assert.equal(catalog.readEnabledHotstringTitleWords().has("феруза"), true);
    const refreshed = catalog.readEnabledHotstringSuggestions();
    assert.equal(refreshed.get("фер").replacement, "Феруза");
    assert.equal(refreshed.has("стар"), false);
  } finally {
    delete require.cache[require.resolve(catalogModulePath)];
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test("name-category hotstrings add a speaker suffix only at line start", () => {
  const suggestions = new Map([
    [
      "бал",
      {
        categoryId: "imena",
        options: "",
        abbr: "бал",
        replacement: "Балнур:",
        rawReplacement: "Балнур:",
      },
    ],
    [
      "гу",
      {
        categoryId: "imena",
        options: "*",
        abbr: "гу",
        replacement: "Гульнур",
        rawReplacement: "Гульнур",
      },
    ],
    [
      "гул",
      {
        categoryId: "imena",
        options: "",
        abbr: "гул",
        replacement: "Гульнур",
        rawReplacement: "Гульнур",
      },
    ],
  ]);

  const lineStart = api.createHotstringExpansionPlan(
    textDocument(["бал "]),
    insertionChange(0, "бал".length, " "),
    suggestions,
  );
  assert.equal(lineStart.replacement, "Балнур: ");
  assert.deepEqual(lineStart.start, { line: 0, character: 0 });

  const indented = api.createHotstringExpansionPlan(
    textDocument(["  бал "]),
    insertionChange(0, "  бал".length, " "),
    suggestions,
  );
  assert.equal(indented.replacement, "Балнур: ");
  assert.deepEqual(indented.start, { line: 0, character: 2 });

  const sentencePrefix = "Я спросил ";
  const midSentence = api.createHotstringExpansionPlan(
    textDocument([`${sentencePrefix}бал `]),
    insertionChange(0, `${sentencePrefix}бал`.length, " "),
    suggestions,
  );
  assert.equal(midSentence.replacement, "Балнур ");

  const labelPrefix = "Модератор: ";
  const afterLabel = api.createHotstringExpansionPlan(
    textDocument([`${labelPrefix}бал `]),
    insertionChange(0, `${labelPrefix}бал`.length, " "),
    suggestions,
  );
  assert.equal(afterLabel.replacement, "Балнур ");

  const futureCanonical = api.createHotstringExpansionPlan(
    textDocument(["гул "]),
    insertionChange(0, "гул".length, " "),
    suggestions,
  );
  assert.equal(futureCanonical.replacement, "Гульнур: ");

  const futureCanonicalMidLinePrefix = "Я спросил ";
  const futureCanonicalMidLine = api.createHotstringExpansionPlan(
    textDocument([`${futureCanonicalMidLinePrefix}гул `]),
    insertionChange(0, `${futureCanonicalMidLinePrefix}гул`.length, " "),
    suggestions,
  );
  assert.equal(futureCanonicalMidLine.replacement, "Гульнур ");

  const enter = api.createHotstringExpansionPlan(
    textDocument(["бал", ""]),
    insertionChange(0, "бал".length, "\n"),
    suggestions,
  );
  assert.equal(enter.replacement, "Балнур:");
  assert.deepEqual(enter.cursor, { line: 1, character: 0 });

  const punctuation = api.createHotstringExpansionPlan(
    textDocument(["бал,"]),
    insertionChange(0, "бал".length, ","),
    suggestions,
  );
  assert.equal(punctuation.replacement, "Балнур,");

  const instant = api.createHotstringExpansionPlan(
    textDocument(["гу"]),
    insertionChange(0, 1, "у"),
    suggestions,
  );
  assert.equal(instant.replacement, "Гульнур: ");

  const instantMidLine = api.createHotstringExpansionPlan(
    textDocument(["Я гу"]),
    insertionChange(0, "Я г".length, "у"),
    suggestions,
  );
  assert.equal(instantMidLine.replacement, "Гульнур");
});

test("name-category catalog entries normalize legacy label suffixes without changing other categories", () => {
  const legacyName = api.parseHotstringCatalogLine(
    "imena||%D0%B1%D0%B0%D0%BB|%D0%91%D0%B0%D0%BB%D0%BD%D1%83%D1%80%3A%20",
  );
  assert.equal(legacyName.replacement, "Балнур");
  assert.equal(legacyName.rawReplacement, "Балнур");

  const generic = api.parseHotstringCatalogLine("base||label|%D0%A1%D0%BF%D1%80%D0%B0%D0%B2%D0%BA%D0%B0%3A");
  assert.equal(generic.replacement, "Справка:");
  assert.equal(
    api.formatHotstringExpansionReplacement(generic, " ", {
      prefixBeforeAbbr: "",
      typed: "label",
    }),
    "Справка: ",
  );
});

test("single-letter hotstrings preserve replacement casing after sentence auto-capitalization", () => {
  const suggestions = new Map([
    [
      "ч",
      {
        categoryId: "base",
        options: "",
        abbr: "ч",
        replacement: "ChatGPT",
        rawReplacement: "ChatGPT",
      },
    ],
  ]);

  // Capitalization correction has already changed the typed `ч` to `Ч` after
  // the speaker label by the time Space triggers the hotstring expansion.
  const line = "Модератор: Ч";
  const plan = api.createHotstringExpansionPlan(
    textDocument([`${line} `]),
    insertionChange(0, line.length, " "),
    suggestions,
    { speakerNames: ["Модератор"] },
  );

  assert.equal(plan.replacement, "ChatGPT ");
});

test("hotstring expansion follows AHK case conformity for typed abbreviations", () => {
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
  ]);

  const allCapsLine = "Нурсулу: Нет. КВД";
  const allCapsPlan = api.createHotstringExpansionPlan(
    textDocument([`${allCapsLine} `]),
    insertionChange(0, allCapsLine.length, " "),
    suggestions,
    { speakerNames: ["Нурсулу"] },
  );
  assert.equal(allCapsPlan.replacement, "КАК ВЫ ДУМАЕТЕ ");

  const titleCaseLine = "он сказал Квд";
  const titleCasePlan = api.createHotstringExpansionPlan(
    textDocument([`${titleCaseLine} `]),
    insertionChange(0, titleCaseLine.length, " "),
    suggestions,
    { speakerNames: ["Нурсулу"] },
  );
  assert.equal(titleCasePlan.replacement, "Как вы думаете ");

  const c1Suggestions = new Map([
    [
      "квд",
      {
        categoryId: "base",
        options: "C1",
        abbr: "квд",
        replacement: "как вы думаете",
        rawReplacement: "как вы думаете",
      },
    ],
  ]);
  const c1Line = "Нурсулу: Нет. КВД";
  const c1Plan = api.createHotstringExpansionPlan(
    textDocument([`${c1Line} `]),
    insertionChange(0, c1Line.length, " "),
    c1Suggestions,
    { speakerNames: ["Нурсулу"] },
  );
  assert.equal(c1Plan.replacement, "как вы думаете ");
});

test("hotstring exact hint detection stays separate from Tab acceptance", () => {
  const bohem = {
    categoryId: "beer",
    options: "",
    abbr: "богем",
    replacement: "Bohem",
    rawReplacement: "Bohem",
    normalizedAbbr: "богем",
    exact: true,
  };
  const partialHint = {
    ...bohem,
    exact: false,
    typed: "боге",
    matches: [{ ...bohem, exact: false, normalizedAbbr: "богем" }],
  };
  const exactHint = {
    ...bohem,
    typed: "богем",
    matches: [bohem],
  };

  assert.equal(api.isExactHotstringHint(partialHint), false);
  assert.equal(api.isExactHotstringHint(exactHint), true);
});

test("hotstring badge does not render autocomplete replacement preview", () => {
  const hotstringHintUiSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/hotstring-hint-ui.js"),
    "utf8",
  );
  assert.doesNotMatch(hotstringHintUiSource, /AUTOCOMPLETE_REPLACEMENT_PREVIEW/u);
  assert.doesNotMatch(hotstringHintUiSource, /createAutocompleteReplacementPreviewPartForEditor/u);
  assert.doesNotMatch(hotstringHintUiSource, /formatAutocompleteReplacementPreviewText/u);
  assert.doesNotMatch(hotstringHintUiSource, /createPreferredTypeMateReplacementCompletionSync/u);
  assert.match(hotstringHintUiSource, /categoryId: entry\.categoryId \?\? hint\.categoryId/u);
});

test("Tab command does not expand exact hotstring abbreviations in VS Code", () => {
  const actionsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-actions.js"),
    "utf8",
  );

  assert.doesNotMatch(
    actionsSource,
    /actionsConfig\.isHotstringAbbreviation\(currentWord, actionsConfig\.readEnabledHotstringAbbreviations\(\)\)[\s\S]*?actionsConfig\.applyHotstringExpansionAtPosition\(editor, position\)/u,
  );
  assert.match(
    fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"), "utf8"),
    /d\.configureInlineCompletionActions\(/u,
  );
});

test("hotstring expansion ignores Tab in VS Code", () => {
  const guardSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotstring_guard.ahk"), "utf8");
  const hotstringExpansionSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/hotstring-expansion.js"),
    "utf8",
  );

  assert.doesNotMatch(guardSource, /ExpansionEndCharInfo|TryExpandEditedWord/u);
  assert.doesNotMatch(
    hotstringExpansionSource,
    /function normalizeHotstringExpansionBoundary\(text\) \{[\s\S]*?return text === "\\t" \? " " : String\(text \|\| ""\);/u,
  );
  assert.match(hotstringExpansionSource, /if \(value === "\\t"\) \{/u);
  assert.match(guardSource, /ClearPostUndoSignal\(\)/u);
  assert.doesNotMatch(guardSource, /ReadPostUndoSignal|shouldHandlePostUndoSpace|Hotkey\("Space"/u);
});

test("hotstring expansion matches AHK end chars for Space and Enter", () => {
  const suggestions = new Map([
    [
      "вос",
      {
        categoryId: "base",
        options: "",
        abbr: "вос",
        replacement: "в основном",
        rawReplacement: "в основном",
      },
    ],
    [
      "вещв",
      {
        categoryId: "base",
        options: "*",
        abbr: "вещв",
        replacement: "веществ",
        rawReplacement: "веществ",
      },
    ],
  ]);

  const spacePlan = api.createHotstringExpansionPlan(
    textDocument(["тест вос "]),
    insertionChange(0, "тест вос".length, " "),
    suggestions,
  );
  assert.equal(spacePlan.replacement, "в основном ");

  const enterPlan = api.createHotstringExpansionPlan(
    textDocument(["тест вос", ""]),
    insertionChange(0, "тест вос".length, "\n"),
    suggestions,
  );
  assert.deepEqual(enterPlan, {
    start: { line: 0, character: "тест ".length },
    end: { line: 0, character: "тест вос".length },
    replacement: "в основном",
    cursor: { line: 1, character: 0 },
    typed: "вос",
    expectedOriginal: "вос",
  });

  const starPlan = api.createHotstringExpansionPlan(
    textDocument(["тест вещв"]),
    insertionChange(0, "тест вещ".length, "в"),
    suggestions,
  );
  assert.equal(starPlan.replacement, "веществ");
  assert.equal(starPlan.expectedOriginal, "вещв");
});

test("hotstring category defaults match TypeMate settings", () => {
  const defaults = api.createEnabledHotstringCategoriesFromSettings("");
  assert.equal(defaults.has("base"), true);
  assert.equal(defaults.has("cars"), true);

  const disabled = api.createEnabledHotstringCategoriesFromSettings(["[Hotstrings]", "__enabled=0"].join("\n"));
  assert.equal(disabled.size, 0);

  const custom = api.createEnabledHotstringCategoriesFromSettings(
    [
      "[Hotstrings]",
      "cars=0",
      "custom=1",
      "[HotstringCategories]",
      "Order=custom",
      "[HotstringCategory.base]",
      "Archived=1",
    ].join("\n"),
  );

  assert.equal(custom.has("base"), false);
  assert.equal(custom.has("cars"), false);
  assert.equal(custom.has("custom"), true);
  assert.equal(custom.has("kids"), true);
});

test("ordinary Tab stays with VS Code's inline completion, snippets, and indentation", () => {
  const commands = packageJson.contributes.commands;
  const bindings = packageJson.contributes.keybindings;
  const command = commands.find((entry) => entry.command === "typemate.acceptPreferredInlineCompletion");
  const binding = bindings.find((entry) => entry.command === "typemate.acceptPreferredInlineCompletion");

  assert.ok(command);
  assert.equal(binding, undefined);
  assert.ok(bindings.every((entry) => entry.key !== "tab"));
});

test("Ctrl/Cmd+Right navigate words instead of accepting inline ghosts", () => {
  const bindings = packageJson.contributes.keybindings;
  const removals = bindings.filter((entry) => entry.command === "-editor.action.inlineSuggest.acceptNextWord");
  assert.ok(removals.some((entry) => entry.key === "ctrl+right"));
  assert.ok(removals.some((entry) => entry.key === "ctrl+left"));
  assert.ok(removals.some((entry) => entry.key === "cmd+right"));
  assert.ok(removals.some((entry) => entry.key === "cmd+left"));
  assert.ok(
    bindings.some(
      (entry) =>
        entry.key === "ctrl+right" &&
        entry.command === "cursorWordEndRight" &&
        /inlineSuggestionVisible/u.test(String(entry.when || "")),
    ),
  );
  assert.ok(bindings.some((entry) => entry.key === "right" && entry.command === "-editor.action.inlineSuggest.commit"));
});

test("Ctrl+Slash accepts the visible inline ghost with a leading comma", () => {
  const commandId = "typemate.acceptInlineCompletionWithComma";
  const command = packageJson.contributes.commands.find((entry) => entry.command === commandId);
  const binding = packageJson.contributes.keybindings.find((entry) => entry.command === commandId);
  assert.ok(command);
  // Owned by configurable TypeMate Hotkeys, not a fixed VS Code binding.
  assert.equal(binding, undefined);

  const completion = { insertText: "нежели ", prefix: "" };
  const prefix = "врачам не хватает информации ";
  assert.deepEqual(api.resolveCommaPrefixedInlineCompletion(prefix, completion), {
    replaceStartCharacter: prefix.trimEnd().length,
    insertText: ", нежели ",
  });
  assert.deepEqual(api.resolveCommaPrefixedInlineCompletion("информации,  ", completion), {
    replaceStartCharacter: "информации,".length,
    insertText: " нежели ",
  });
  const plan = api.createCommaPrefixedInlineCompletionPlan(
    textDocument([prefix]),
    { line: 0, character: prefix.length },
    completion,
  );
  assert.equal(plan.insertText, ", нежели ");
  assert.equal(plan.replaceFrom.line, 0);
  assert.equal(plan.replaceFrom.character, prefix.trimEnd().length);
  assert.equal(api.resolveCommaPrefixedInlineCompletion("", completion), null);
  assert.equal(api.resolveCommaPrefixedInlineCompletion("информации. ", completion), null);
  assert.equal(api.resolveCommaPrefixedInlineCompletion("информации ", { ...completion, prefix: "неж" }), null);

  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");
  const handlersSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys_handlers.ahk"), "utf8");
  const requestSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/editor-command-request.js"),
    "utf8",
  );
  assert.match(hotkeysSource, /id: "acceptInlineCompletionWithComma"/u);
  assert.match(hotkeysSource, /defaultBinding: "\^vkBF"/u);
  assert.match(
    hotkeysSource,
    /case "typingWithInlineCompletion":[\s\S]*?ReadInlineCompletionFindWord\(\) != ""/u,
  );
  assert.match(handlersSource, /RequestEditorCommand\("typemate\.acceptInlineCompletionWithComma"\)/u);
  assert.match(requestSource, /"typemate\.acceptInlineCompletionWithComma"/u);
});

test("Ctrl+Shift+Space accepts the next word after the current inline ghost", () => {
  const commands = packageJson.contributes.commands;
  const command = commands.find((entry) => entry.command === "typemate.acceptSkippedWordInlineCompletion");
  const binding = packageJson.contributes.keybindings.find(
    (entry) => entry.command === "typemate.acceptSkippedWordInlineCompletion",
  );

  assert.ok(command);
  // Owned by TypeMate Hotkeys (default Ctrl+Shift+Space), not a fixed package.json chord.
  assert.equal(binding, undefined);

  const actionsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-actions.js"),
    "utf8",
  );
  assert.match(actionsSource, /function queueAcceptSkippedWordInlineCompletion\(/u);
  assert.match(actionsSource, /function resolveSkippedWordInlineCompletion\(/u);
  assert.match(actionsSource, /function removeTrailingTabCharacter\(/u);
  assert.match(actionsSource, /secondaryText/u);

  const hotkeysSource = fs.readFileSync(path.resolve(__dirname, "../includes/hotkeys.ahk"), "utf8");
  assert.match(hotkeysSource, /id: "acceptSkippedWordInlineCompletion"/u);
  assert.match(hotkeysSource, /defaultBinding: "\^\+Space"/u);
  assert.doesNotMatch(hotkeysSource, /RegisterCustomComboPrefix|registeredPrefixes|PrefixKeySender/u);
  assert.match(
    hotkeysSource,
    /case "acceptSkippedWordInlineCompletion":[\s\S]*?StrLower\(binding\) = "\+tab"[\s\S]*?StrLower\(binding\) = "space & tab"[\s\S]*?return "\^\+Space"/u,
  );
});

test("skip-word hotkey resolves secondary ghost text and replaces a typed primary prefix", () => {
  const hanging = api.resolveSkippedWordInlineCompletion(
    {
      lineAt(line) {
        assert.equal(line, 0);
        return { text: "сегодня правильный " };
      },
    },
    { line: 0, character: "сегодня ".length },
    {
      insertText: "правильный ",
      ghost: { primaryText: "правильный ", secondaryText: "подвод " },
    },
  );
  assert.equal(hanging.insertText, "подвод ");
  assert.equal(hanging.replaceFrom, null);

  const midWord = api.resolveSkippedWordInlineCompletion(
    {
      lineAt(line) {
        assert.equal(line, 0);
        return { text: "сегодня правиль" };
      },
    },
    { line: 0, character: "сегодня правиль".length },
    {
      insertText: "ный ",
      prefix: "правиль",
      ghost: { primaryText: "ный ", secondaryText: "подвод " },
    },
  );
  assert.equal(midWord.insertText, "подвод ");
  assert.equal(midWord.replaceFrom.line, 0);
  assert.equal(midWord.replaceFrom.character, "сегодня ".length);

  assert.equal(
    api.resolveSkippedWordInlineCompletion(
      {
        lineAt() {
          return { text: "сегодня " };
        },
      },
      { line: 0, character: 0 },
      {
        insertText: "сегодня ",
        ghost: { primaryText: "сегодня ", secondaryText: "" },
      },
    ),
    null,
  );
});

test("inline completion IPC writes and clears AutoHotkey signal files", async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-inline-ipc-"));
  const waitForSignalFlush = () => new Promise((resolve) => setTimeout(resolve, 100));
  try {
    api.configureInlineCompletionIpc({
      getDataDir: () => tmpDir,
      getActiveEditor: () => null,
      getCurrentWordPrefix: api.getCurrentWordPrefix,
      clearScheduledTimer: (timer) => {
        if (timer) {
          clearTimeout(timer);
        }
        return null;
      },
    });
    api.publishInlineCompletionSignal({
      prefix: "ког",
      insertText: "да ",
      completionText: "когда ",
    });
    await waitForSignalFlush();
    const signalPath = api.getInlineCompletionSignalPath();
    assert.ok(fs.existsSync(signalPath));
    const signalContent = fs.readFileSync(signalPath, "utf8");
    assert.match(signalContent, /^когда\r?\nког\r?\nкогда /u);

    api.publishInlineCompletionSignal({
      prefix: "",
      insertText: "инсулино-ресцентность, ",
      completionText: "инсулино-ресцентность, ",
    });
    await waitForSignalFlush();
    const hangingSignal = fs.readFileSync(signalPath, "utf8");
    assert.match(hangingSignal, /^инсулино-ресцентность\r?\n\r?\nинсулино-ресцентность, /u);
    assert.equal(api.extractInlineCompletionFindWord({
      prefix: "",
      insertText: "инсулино-ресцентность, ",
      completionText: "инсулино-ресцентность, ",
    }), "инсулино-ресцентность");

    api.clearInlineCompletionSignal();
    assert.equal(fs.existsSync(signalPath), false);

    const extensionSource = fs.readFileSync(
      path.resolve(__dirname, "../vscode-extension/typemate-vscode/extension.js"),
      "utf8",
    );
    assert.match(
      fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"), "utf8"),
      /d\.configureInlineCompletionIpc\(/u,
    );
    assert.doesNotMatch(extensionSource, /function publishInlineCompletionSignal\(/u);
    assert.match(
      fs.readFileSync(path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-ipc.js"), "utf8"),
      /INLINE_COMPLETION_SIGNAL_WRITE_DEBOUNCE_MS/u,
    );
  } finally {
    api.disposeInlineCompletionIpc();
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test("hotstring hint shows only the untyped remainder of each abbreviation", () => {
  assert.equal(api.formatHotstringAbbrRemainder({ abbr: "нексия" }, "не"), "ксия");
  assert.equal(api.formatHotstringAbbrRemainder({ abbr: "нестле" }, "не"), "стле");
  assert.equal(api.formatHotstringAbbrRemainder({ abbr: "нексия" }, ""), "нексия");
});

test("hotstring ме expands to quoted Mechta in catalog", () => {
  const entry = api.parseHotstringCatalogLine("shopping||%D0%BC%D0%B5|%22%D0%9C%D0%B5%D1%87%D1%82%D0%B0%22");
  assert.equal(entry.abbr, "ме");
  assert.equal(entry.rawReplacement, '"Мечта"');
  assert.equal(entry.replacement, "«Мечта»");

  const suggestions = new Map([["ме", entry]]);
  const hint = api.findHotstringHintForLinePrefix("ме", "", suggestions);
  assert.equal(hint.replacement, "«Мечта»");
  assert.equal(hint.matches[0].exact, true);
});

test("hotstring quoted replacements use guillemets for Cyrillic titles", () => {
  assert.equal(api.normalizeHotstringQuotedReplacement('"Мечта"'), "«Мечта»");
  assert.equal(api.normalizeHotstringQuotedReplacement("«Мечта»"), "«Мечта»");
  assert.equal(api.normalizeHotstringQuotedReplacement('"ВТБ"'), "«ВТБ»");
  assert.equal(api.normalizeHotstringQuotedReplacement('"Nexia"'), '"Nexia"');
});
