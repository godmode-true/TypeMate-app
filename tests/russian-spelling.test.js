const { test } = require("node:test");
const { api, assert, config, textDocument } = require("./helpers");
const { loadRussianSpellingDictionary } = require("../vscode-extension/typemate-vscode/lib/russian-spelling-dictionary");
const { RUSSIAN_SPELLING_SOURCE, russianSpellingSuggestions, createRememberedSpellingPlan, createUniqueRussianSpellingPlan } = require("../vscode-extension/typemate-vscode/lib/russian-spelling-problems");
const { RUSSIAN_CASE_GOVERNMENT_SOURCE } = require("../vscode-extension/typemate-vscode/lib/russian-case-government");
const { RUSSIAN_AGREEMENT_SOURCE } = require("../vscode-extension/typemate-vscode/lib/russian-agreement");
const { isSpellingReplacementPair, readSpellingReplacements, saveSpellingReplacement, disposeSpellingReplacements } = require("../vscode-extension/typemate-vscode/lib/spelling-replacements");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

test("personal spelling rules respect token boundaries and preserve case", () => {
  const rules = { нте: "нет", опчеатка: "опечатка" };
  function plan(line, position, delimiter = " ", languageId = "plaintext") {
    const doc = { ...textDocument([line]), languageId, uri: { scheme: "file" } };
    return createRememberedSpellingPlan(doc, 0, position, delimiter, rules);
  }
  assert.equal(plan("Нте ", 3).replacement, "Нет");
  assert.equal(plan("нте,", 3, ",").replacement, "нет");
  assert.equal(plan("НТЕ", 3, "\r\n").replacement, "НЕТ");
  assert.equal(plan("Да, опчеатка ", 12).replacement, "опечатка");
  assert.equal(plan("Нте : реплика", 3), null);
  assert.equal(plan("https://test/нте ", 16), null);
  assert.equal(plan("Нте текст", 3), null);
  assert.equal(plan("Нте ", 3, " ", "javascript"), null);
});

test("spelling rules survive reload and see changes and deletion outside VS Code", async () => {
  const previousAppData = process.env.APPDATA;
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "TypeMate spelling rules "));
  const file = path.join(root, "TypeMate", "spelling-replacements", "нте.txt");
  async function waitForReplacement(value) {
    for (let attempt = 0; attempt < 40; attempt += 1) {
      if (readSpellingReplacements().нте === value) return;
      await new Promise((resolve) => setTimeout(resolve, 25));
    }
    assert.equal(readSpellingReplacements().нте, value);
  }
  process.env.APPDATA = root;
  try {
    assert.equal(readSpellingReplacements().нте, undefined);
    saveSpellingReplacement("Нте", "Нет");
    disposeSpellingReplacements();
    assert.equal(readSpellingReplacements().нте, "нет");
    fs.writeFileSync(file, "неа\n");
    await waitForReplacement("неа");
    fs.unlinkSync(file);
    await waitForReplacement(undefined);
  } finally {
    disposeSpellingReplacements();
    if (previousAppData === undefined) delete process.env.APPDATA;
    else process.env.APPDATA = previousAppData;
    fs.rmSync(root, { recursive: true, force: true });
  }
});

const spellcheck = config({ sageCorrectionEnabled: false });
function spellingProblems(document, settings = spellcheck) {
  return api.getDocumentProblems(document, settings).filter((problem) => problem.source === RUSSIAN_SPELLING_SOURCE);
}

test("the local dictionary finds Russian typos and respects names, links and prior edits without Sage", async () => {
  const lines = [
    "Метаимя: Пирвет, Метаимя, и какая-то ёлка.",
    "Адрес https://пример.рф/пирвет и пирвет@example.ru. А также Flash, ООН и Северо‑Запад.",
    "Здесь опчеатка.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1 };
  api.configureProblemNavigation({ readParticipantNames: () => ["Метаимя"] });
  spellingProblems(document);
  await loadRussianSpellingDictionary();

  let spelling = spellingProblems(document);
  assert.deepEqual(spelling.map((problem) => problem.fragment), ["Пирвет", "опчеатка"]);
  assert.equal(lines[0].slice(spelling[0].start.character, spelling[0].end.character), "Пирвет");
  lines[0] = lines[0].replace("Пирвет", "Привет");
  lines.unshift("");
  document.lineCount += 1;
  document.version += 1;

  spelling = spellingProblems(document);
  assert.deepEqual(spelling.map((problem) => [problem.fragment, problem.start.line]), [["опчеатка", 3]]);
  assert.deepEqual(spellingProblems(document, config({ russianSpellingEnabled: false })), []);
  assert.deepEqual(spellingProblems({ ...document, languageId: "javascript" }), []);
});

test("dictionary collisions are checked in context without changing units, names or abbreviations", async () => {
  const lines = [
    "Акмаль: Даже карту там показывают. атм ",
    "Вы атм были? Они джае не заметили.",
    "Давление в атм измеряют прибором. Показание 2,5\u00a0атм.",
    "Сдали ент, обсуждали вступление в вто и разработку тэо проекта.",
    "АТМ, ЕНТ, ВТО, ТЭО. Тут кот, вес, пир и сеть.",
    "Атм: Посмотрите https://пример.рф/атм и атм@example.org.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1, uri: { scheme: "file" } };
  spellingProblems(document);
  await loadRussianSpellingDictionary();
  const problems = spellingProblems(document);
  assert.deepEqual(problems.map(({ fragment, rankedFixes }) => [fragment, rankedFixes[0].replacement]),
    [["атм", "Там"], ["атм", "там"], ["джае", "даже"]]);
  assert.equal(russianSpellingSuggestions("атм")[0].replacement, "там");
  assert.equal(createUniqueRussianSpellingPlan(document, 0, lines[0].length - 1, " "), null);
  api.configureProblemNavigation({ readParticipantNames: () => ["Атм"] });
  try {
    assert.deepEqual(spellingProblems(document).map(({ fragment }) => fragment), ["джае"]);
  } finally {
    api.configureProblemNavigation({ readParticipantNames: () => [] });
  }
});

test("particle and verb checks cover known forms and offer context-dependent edits only on request", async () => {
  const lines = [
    "Это как-будто что‑ли потому-что вряд-ли почему-бы.",
    "Всетаки зачемто ктонибудь какимлибо чьёто изза професионального опыта.",
    "В течении двух часов надо учится. Мне нравиться цвет. Хотим вернутся.",
    "В течении реки есть изменения. Он учится. Они вернутся. Мне будет нравиться цвет.",
    "Где-то всё-таки кое-кто что-нибудь как раз и сделал.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1, uri: { scheme: "file" } };
  spellingProblems(document);
  await loadRussianSpellingDictionary();
  const issues = spellingProblems(document);
  assert.deepEqual(issues.map((problem) => problem.rankedFixes[0].replacement), [
    "как будто", "что ли", "потому что", "вряд ли", "почему бы",
    "Все-таки", "зачем-то", "кто-нибудь", "каким-либо", "чьё-то", "из-за", "профессионального",
    "течение", "учиться", "нравится", "вернуться",
  ]);
  for (const { start, end, fragment, rankedFixes } of issues) {
    assert.equal(lines[start.line].slice(start.character, end.character), fragment);
    assert.ok(rankedFixes[0].requiresSelection);
    assert.equal(createUniqueRussianSpellingPlan(document, end.line, end.character, lines[end.line][end.character]), null);
  }
  assert.equal(russianSpellingSuggestions("Говориш")[0].replacement, "Говоришь");
  assert.equal(russianSpellingSuggestions("боишся")[0].replacement, "боишься");
});

test("missing letters and doubled keys rank ordinary words above rare dictionary collisions", async () => {
  const document = { ...textDocument([
    "Это предложние для итересного разговора. Ты поимаешь его?",
    "Гооворить с ним было трудо. Вопрос о трудо- и энергозатратах.",
  ]), languageId: "plaintext", version: 1 };
  spellingProblems(document);
  await loadRussianSpellingDictionary();
  const corrections = spellingProblems(document).map(({ fragment }) => [fragment, russianSpellingSuggestions(fragment)[0].replacement]);
  assert.deepEqual(corrections, [
    ["предложние", "предложение"], ["итересного", "интересного"], ["поимаешь", "понимаешь"],
    ["Гооворить", "Говорить"], ["трудо", "трудно"],
  ]);
  assert.ok(russianSpellingSuggestions("поимаешь").some((fix) => fix.replacement === "поймаешь"));
});

test("pasted proper names can be reviewed without capitalizing homonyms or URLs", async () => {
  const document = { ...textDocument([
    "Приехала карина из китая. Побывали в алматы и германии.",
    "Есть надежда, вера, любовь, мир и роман. Друзья из Китая.",
    "Ссылка https://пример.рф/казахстан и адрес никита@example.org.",
  ]), languageId: "plaintext", version: 1 };
  spellingProblems(document);
  await loadRussianSpellingDictionary();
  assert.deepEqual(spellingProblems(document).map((p) => p.rankedFixes[0].replacement),
    ["Карина", "Китая", "Алматы", "Германии"]);
});

test("an adjacent-letter swap can be preferred, while an ambiguous spelling needs a choice", () => {
  const exact = russianSpellingSuggestions("Пирвет").filter((fix) => fix.isPreferred);
  assert.deepEqual(exact.map((fix) => fix.replacement), ["Привет"]);
  const ambiguous = russianSpellingSuggestions("карова");
  assert.equal(ambiguous[0].replacement, "корова");
  assert.ok(ambiguous.length > 1 && ambiguous.every((fix) => !fix.isPreferred));
  assert.deepEqual(russianSpellingSuggestions("эат")[0], { replacement: "эта", isPreferred: false });
});

test("short swaps keep genuine alternatives and protect names, acronyms and ambiguous words", async () => {
  const lines = [
    "Тут ыбл ", "Ыбл!", "Вариант ыбл", "Тут ЫБЛ ", "Это тко ", "И дла ", "Тут ырт ",
    "Сайт https://домен.рф/ыбл ", "Мне такого уже понарассказывали. ", "Тут был ",
  ];
  const doc = { ...textDocument(lines), languageId: "srt", version: 1, uri: { scheme: "file" } };
  spellingProblems(doc);
  await loadRussianSpellingDictionary();
  const plan = (i) => i === 2 ? createUniqueRussianSpellingPlan(doc, i, lines[i].length, "\r\n")
    : createUniqueRussianSpellingPlan(doc, i, lines[i].length - 1, lines[i].at(-1));
  assert.deepEqual([0, 1, 2].map((i) => plan(i)?.replacement), ["был", "Был", "был"]);
  for (let i = 3; i < lines.length; i += 1) assert.equal(plan(i), null, lines[i]);
  // A missing double consonant should survive a crowded list of one-letter edits.
  assert.ok(russianSpellingSuggestions("груп").some((fix) => fix.replacement === "групп" && fix.requiresSelection));
  const alternatives = russianSpellingSuggestions("тко").map((fix) => fix.replacement);
  assert.ok(alternatives.includes("кто") && alternatives.includes("ток"));
  assert.ok(!russianSpellingSuggestions("трол").some((fix) => fix.replacement === "троё"));
  assert.ok(!spellingProblems(doc).some(({ fragment }) => fragment === "понарассказывали"));
  api.configureProblemNavigation({ readParticipantNames: () => ["Ыбл"] });
  try {
    assert.equal(plan(0), null);
  } finally {
    api.configureProblemNavigation({ readParticipantNames: () => [] });
  }
});

test("inflected forms are recognized and stem corrections preserve the typed ending", async () => {
  const document = { ...textDocument([
    "Армрестлеры встретились с таргетологами рядом с фудтраками.",
    "Мы беседовали с армреслерами и таргитологами.",
    "Армреслеры пришли вовремя.",
  ]), languageId: "plaintext", version: 1 };
  spellingProblems(document);
  await loadRussianSpellingDictionary();
  const typos = spellingProblems(document);
  assert.deepEqual(typos.map(({ fragment }) => fragment), ["армреслерами", "таргитологами", "Армреслеры"]);
  assert.deepEqual(typos.map(({ fragment }) => russianSpellingSuggestions(fragment)[0].replacement),
    ["армрестлерами", "таргетологами", "Армрестлеры"]);
});

test("local preposition review proposes a unique case form while preserving number and context", async () => {
  const lines = [
    "Респондент: Купила именно из-за рекламу.",
    "Остались дома из‑за сильную непогоду.",
    "Действовали согласно приказа и подошли к организаторов.",
    "Машина остановилась перед сотрудника.",
    "Купила из-за яркой рекламы. Спорили из-за многих слов.",
    "Вышли за ворота и остановились за углом.",
    "Благодаря маму за помощь, он засмеялся.",
    "Хочу слово «из-за», рекламу уберите.",
    "Ссылка https://example.test/из-за рекламу.",
    "Редактор ушёл из-за Новый канал.",
    "Мы готовимся к изменения.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1 };
  const caseProblems = (settings = spellcheck) => api.getDocumentProblems(document, settings)
    .filter((problem) => problem.source === RUSSIAN_CASE_GOVERNMENT_SOURCE);
  caseProblems();
  await loadRussianSpellingDictionary();
  const corrections = caseProblems();
  assert.deepEqual(corrections.map(({ start, fragment, replacement }) => [start.line, fragment, replacement]), [
    [0, "рекламу", "рекламы"],
    [1, "сильную", "сильной"],
    [1, "непогоду", "непогоды"],
    [2, "приказа", "приказу"],
    [2, "организаторов", "организаторам"],
    [3, "сотрудника", "сотрудником"],
  ]);
  for (const { start, end, fragment, correctionCategory } of corrections) {
    assert.equal(lines[start.line].slice(start.character, end.character), fragment);
    assert.equal(correctionCategory, "agreement");
  }
  lines[0] = lines[0].replace("рекламу", "рекламы");
  document.version += 1;
  assert.equal(caseProblems().some(({ start }) => start.line === 0), false);
  assert.deepEqual(caseProblems(config({ russianSpellingEnabled: false, sageCorrectionEnabled: false })), []);
});

test("local agreement review uses unique dictionary forms for adjectives and personal pronouns", async () => {
  const lines = [
    "Модератор: Новый реклама вышла.",
    "Они пришёл на встречу, а она работали дома.",
    "Новая друзья приехали, и они смотрит интервью.",
    "Купили новый рекламу и написали новый письмо.",
    "Они пришли вовремя, а она пришла позже.",
    "Я пришла, а ты пришёл.",
    "Ты пришли мне эти документы.",
    "Я пришли вчера.",
    "Спортсмен, полный сил, победил.",
    "Товар новый рекламы не требует.",
    "Название «Новый реклама» прозвучало в записи.",
    "Он повторил «они пришёл».",
    "Они, пришёл только один человек.",
    "Новую рекламу выпустили из-за сильную непогоду.",
    "Ссылка https://example.test/они пришёл.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1 };
  const agreement = () => api.getDocumentProblems(document, spellcheck)
    .filter((problem) => problem.source === RUSSIAN_AGREEMENT_SOURCE);
  agreement();
  await loadRussianSpellingDictionary();
  const corrections = agreement();
  assert.deepEqual(corrections.map(({ start, fragment, replacement }) => [start.line, fragment, replacement]), [
    [0, "Новый", "Новая"],
    [1, "пришёл", "пришли"],
    [1, "работали", "работала"],
    [2, "Новая", "Новые"],
    [2, "смотрит", "смотрят"],
    [3, "новый", "новую"],
    [3, "новый", "новое"],
  ]);
  for (const { start, end, fragment } of corrections) {
    assert.equal(lines[start.line].slice(start.character, end.character), fragment);
  }
  lines[0] = lines[0].replace("Новый", "Новая");
  document.version += 1;
  assert.equal(agreement().some(({ start }) => start.line === 0), false);
});

test("corpus boundaries and attested verb forms suggest only the missing space", async () => {
  const document = { ...textDocument([
    "Вкус неприторный, цвет неприторного сиропа.",
    "Незнаю, какбудто немогу выбрать.",
    "Я нестирала и всёравно пришла на встречу.",
    "Эта вода несладкая, но бывает невкусная. Непременно попробую.",
    "Он недооценил задачу и недосыпает. Несмотря на это, он придёт.",
    "Незнайка пришёл вовремя, зато мы остались вместе.",
  ]), languageId: "plaintext", version: 1 };
  spellingProblems(document);
  const dictionary = await loadRussianSpellingDictionary();
  assert.equal(dictionary.hasPossibleNegatedAdjective("неприторного"), true);
  assert.equal(dictionary.suggestWordSplit("недопригубить"), "");
  assert.equal(dictionary.suggestWordSplit("вместе"), "");
  assert.equal(dictionary.suggestWordSplit("Всёравно"), "Всё равно");
  const errors = spellingProblems(document);
  assert.deepEqual(errors.map((problem) => problem.fragment), ["Незнаю", "какбудто", "немогу", "нестирала", "всёравно"]);
  assert.deepEqual(errors.map((problem) => russianSpellingSuggestions(problem.fragment)[0]), [
    { replacement: "Не знаю", isPreferred: true },
    { replacement: "как будто", isPreferred: true },
    { replacement: "не могу", isPreferred: true },
    { replacement: "не стирала", isPreferred: true },
    { replacement: "всё равно", isPreferred: true },
  ]);
  assert.equal(isSpellingReplacementPair("незнаю", "не знаю"), false);
});

test("common transpositions in the supplemental dictionary surface without flagging abbreviations or accepted words", async () => {
  const previousAppData = process.env.APPDATA;
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "TypeMate accepted spelling "));
  const dataDir = path.join(root, "TypeMate");
  fs.mkdirSync(dataDir);
  process.env.APPDATA = root;
  const lines = [
    "Модератор: Вы про эот?",
    "Эот мой ответ. Я хочу понять, тко это был.",
    "Тут кот, ток, взгляд, боорсоки и фудтрак. Спросили про ЭОТ и СНД.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1 };
  try {
    spellingProblems(document);
    await loadRussianSpellingDictionary();
    const problems = spellingProblems(document);
    assert.deepEqual(problems.map(({ fragment }) => fragment), ["эот", "Эот", "тко"]);
    assert.equal(russianSpellingSuggestions(problems[0].fragment)[0].replacement, "это");
    assert.equal(russianSpellingSuggestions(problems[1].fragment)[0].replacement, "Это");
    assert.equal(russianSpellingSuggestions(problems[2].fragment)[0].replacement, "кто");

    fs.writeFileSync(path.join(dataDir, "accepted_words.txt"), "эот\n", "utf8");
    assert.deepEqual(spellingProblems(document).map(({ fragment }) => fragment), ["тко"]);
  } finally {
    if (previousAppData === undefined) delete process.env.APPDATA;
    else process.env.APPDATA = previousAppData;
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("spelling suggestions recover a swap across one letter and preserve title casing", async () => {
  const document = { ...textDocument(["Для разных потретибелей.", "Потретибель сказал об этом."]), languageId: "plaintext" };
  spellingProblems(document);
  await loadRussianSpellingDictionary();
  const problems = spellingProblems(document);
  assert.deepEqual(problems.map(({ fragment }) => fragment), ["потретибелей", "Потретибель"]);
  assert.deepEqual(russianSpellingSuggestions(problems[0].fragment)[0], { replacement: "потребителей", isPreferred: false });
  assert.deepEqual(russianSpellingSuggestions(problems[1].fragment)[0], { replacement: "Потребитель", isPreferred: false });
  assert.equal(russianSpellingSuggestions("потребибелей")[0].replacement, "потребителей");
});

test("spelling recovers displaced letters and independent edits without preferring an automatic fix", async () => {
  const examples = new Map([
    ["обязатенльо", "обязательно"],
    ["Обязатенльо", "Обязательно"],
    ["прдлжение", "предложение"],
    ["свпадние", "совпадение"],
  ]);
  const document = { ...textDocument([
    ...[...examples.keys()].map((word) => `Черновик содержит ${word}.`),
    "Обязательно проверьте предложение и совпадение.",
  ]), languageId: "plaintext" };
  spellingProblems(document);
  await loadRussianSpellingDictionary();
  const problems = spellingProblems(document);
  assert.deepEqual(problems.map((problem) => problem.fragment), [...examples.keys()]);
  for (const { fragment } of problems) {
    assert.deepEqual(russianSpellingSuggestions(fragment)[0], {
      replacement: examples.get(fragment), isPreferred: false, requiresSelection: true,
    });
  }
});

test("interview spellcheck accepts local vocabulary and inflected names while reporting real typos", async () => {
  const lines = [
    "На улице Бекхожина в Алматы купили штрудель. Стрёмно, но в донерных и в самсушной было хорошо.",
    "В Дареджани возле Есентая угостили баурсаками, чечилом и бешбармаком.",
    "В селе Тургусун и в посёлке Шолаккорган обсуждали промоакции, кешбэки и рилсы. Кому-то было стремно.",
    "В фокус-группе говорили об аромадиффузорах и о работе медпредставителей.",
    "Какой вкус подошёл бы к дофаминовому бусту?",
    "После Кок-Тобе мы поехали в Усть-Каменогорск. У берега Кескентерек закончили интервью.",
    "Тут штурдель, опчеатка, самсушнйо и Кок-Тбое. Дальше Бекхожинна.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1 };
  spellingProblems(document);
  await loadRussianSpellingDictionary();

  assert.deepEqual(spellingProblems(document).map((problem) => problem.fragment),
    ["штурдель", "опчеатка", "самсушнйо", "Кок-Тбое", "Бекхожинна"]);
  assert.deepEqual(russianSpellingSuggestions("штурдель").filter((fix) => fix.isPreferred)
    .map((fix) => fix.replacement), ["штрудель"]);
});

test("imported place names require title casing and stay out of automatic correction candidates", async () => {
  const dictionary = await loadRussianSpellingDictionary();
  assert.equal(dictionary.hasPlaceName("Бекхожина"), true);
  assert.equal(dictionary.hasPlaceName("бекхожина"), false);
  assert.equal(dictionary.hasWord("бекхожина"), false);
  assert.ok(russianSpellingSuggestions("Бекхожинна")
    .every((fix) => fix.replacement !== "Бекхожина"));
});

test("Kyrgyzstan and Uzbekistan vocabulary is available in Russian interviews", async () => {
  const lines = [
    "В Бишкеке на Дордое расплатились Элкартом и взяли боорсоки с чалапом.",
    "Участница из села Ничке-Сай рассказывала про ашлян-фу и курут.",
    "В Чиланзаре по дороге на Чорсу заказали сумаляк и чучвару и оплатили Узкардом.",
    "В городе Галляарал говорили о махаллях, а в Ташкенте о доставке из Узума.",
    "В черновике остались боорсокмаи, Доррдое, Чилланзаре, махаллямии и сумаляак.",
  ];
  const document = { ...textDocument(lines), languageId: "plaintext", version: 1 };
  spellingProblems(document);
  await loadRussianSpellingDictionary();

  assert.deepEqual(spellingProblems(document).map((problem) => problem.fragment),
    ["боорсокмаи", "Доррдое", "Чилланзаре", "махаллямии", "сумаляак"]);
  assert.deepEqual(russianSpellingSuggestions("боорсокмаи").filter((fix) => fix.isPreferred)
    .map((fix) => fix.replacement), ["боорсоками"]);
});
