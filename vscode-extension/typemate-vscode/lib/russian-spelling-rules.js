const { DEFAULT_HYPHEN_SUFFIX_RULES, hyphenFullSuffixReplacement, applyTypedWordInitialCase } = require("./hyphen-logic");
const { unambiguousProperName } = require("./capitalization-word-rules");

// These transpositions also occur in the dictionaries (e.g. units and abbreviations).
// Never reject a word solely because swapping two letters yields a more frequent one.
const transpositions = new Map(Object.entries({
  атм: "там", вто: "вот", ент: "нет", тэо: "это", тэи: "эти", тэу: "эту", нои: "они", анс: "нас",
  блы: "был", нми: "ним", нхи: "них", инх: "них", тто: "тот", джае: "даже", весм: "всем",
  аткой: "такой", такео: "такое", таике: "такие", такеи: "такие", каике: "какие", аккую: "какую",
  каджый: "каждый", каджое: "каждое", тончо: "точно", скроее: "скорее", сокрее: "скорее",
  превый: "первый", превым: "первым", обчыно: "обычно", метсо: "место", метса: "места",
  однмо: "одном", гоад: "года", гордоа: "города", старна: "страна", старны: "страны",
  старне: "стране", тажке: "также", тертьего: "третьего", ипшет: "пишет", ивдели: "видели",
}));

const corrections = new Map(Object.entries({
  "изза": "из-за", "изпод": "из-под", "потому-что": "потому что", "как-будто": "как будто",
  "то-есть": "то есть", "врядли": "вряд ли", "врятли": "вряд ли", "наврядли": "навряд ли",
  "наврятли": "навряд ли", "всё-равно": "всё равно", "все-равно": "все равно",
  "друг-друга": "друг друга", "друг-другу": "друг другу", "друг-другом": "друг другом",
  "как-раз": "как раз", "в-общем": "в общем", "в-принципе": "в принципе",
  "шол": "шел", "придти": "прийти", "черезчур": "чересчур",
  "здраствуйте": "здравствуйте", "врят-ли": "вряд ли",
}));

const suffixRules = [
  ...DEFAULT_HYPHEN_SUFFIX_RULES,
  { affix: "то", forms: DEFAULT_HYPHEN_SUFFIX_RULES.find((rule) => rule.affix === "либо").forms },
];

// Some forms with a missing letter are accepted by the supplemental lexicon.
// Check the whole inflected result, not just a literal replacement of the stem.
const damagedStems = new Map(Object.entries({
  итересн: "интересн", интресн: "интересн", интерсн: "интересн", кажы: "кажды", кады: "кажды",
  единствены: "единственны", единствено: "единственно", едиственн: "единственн",
  котоы: "которы", котоо: "которо", котоая: "которая", человк: "человек",
  поледн: "последн", следющ: "следующ", настощ: "настоящ", искуств: "искусств",
  преложени: "предложени", луши: "лучши", луше: "лучше", каринк: "картинк",
}));
const damagedStem = new RegExp("^(" + [...damagedStems.keys()].join("|") + ")", "u");
const infinitiveContext = /(?:^|[^\p{L}\p{N}_])(?:нужно|надо|нельзя|пора|стоит|долж(?:ен|на|ны|но)|хоч(?:у|ется|ешь|ет)|хот(?:им|ите|ят)|буд(?:у|ем|ешь|ете|ет|ут)|собира(?:юсь|ешься|ется|емся|етесь|ются))\s+(?:не\s+)?$/iu;
const timeUnit = /^\s+(?:(?:\d+|нескольких|всего|всей|этого|этой|одного|двух|трех|трёх)\s+)?(?:времени|секунды?|минуты?|часа|часов|суток|дня|дней|недели|недель|месяца|месяцев|года|лет|квартала|полугода|вечера|сезона)(?![\p{L}\p{N}])/iu;

function literalCorrections(lower, dictionary) {
  const known = transpositions.get(lower) || corrections.get(lower);
  if (known) return [known];
  if (lower === "вообщем") return ["в общем", "вообще"];
  if (lower === "поимаешь") return ["понимаешь", "поймаешь"];
  if (lower === "во-время") return ["вовремя", "во время"];
  if (lower === "будте") return ["будьте", "будет"];
  if (lower === "так-же") return ["так же", "также"];
  if (lower === "то-же") return ["то же", "тоже"];
  if (/^(?:вряд|навряд|едва|что|чуть|можно|есть|надо|нужно|будет|был|были|была|было|так|хорошо)-ли$/u.test(lower) ||
      /^(?:как|что|почему|кто|куда|если|вроде|хотя|лишь|хорошо|надо|можно|нужно|было|был|была|были)-бы$/u.test(lower) ||
      /^(?:все|всё|это|там|тут|он|она|они|как|кто|почему|что|где|когда|какой|сразу|тогда)-же$/u.test(lower)) {
    return [lower.replace("-", " ")];
  }
  if (/(?:то|либо|нибудь|таки)$/u.test(lower)) {
    const hyphenated = hyphenFullSuffixReplacement(lower, suffixRules);
    if (hyphenated) {
      const split = hyphenated.indexOf("-");
      return [lower.slice(0, split) + "-" + lower.slice(split)];
    }
  }
  let repaired = lower.replace(/^професион/u, "профессион").replace(/^здела/u, "сдела")
    .replace(/^выйгр/u, "выигр").replace(/^будующ/u, "будущ");
  const stem = damagedStem.exec(lower)?.[0];
  if ((stem || lower === "имено" || lower === "трудо") &&
      !dictionary.hasCSpellWord(lower) && !dictionary.wordFrequency(lower)) {
    repaired = stem ? damagedStems.get(stem) + lower.slice(stem.length) : lower === "имено" ? "именно" : "трудно";
  }
  return repaired !== lower && dictionary.hasWord(repaired) ? [repaired] : null;
}

function isAbbreviation(word, before, after) {
  switch (word) {
    case "атм":
      return /(?:\d\s*|(?:^|\s)(?:в|бар|паскалях|атмосфер(?:ы|ах)?)\s+)$/iu.test(before) ||
        /(?:давлени[еяию]|манометр|атмосфер|единиц[аы]? измерения)[^.!?]{0,24}$/iu.test(before) ||
        /^\s*(?:\/|[=≈]|давлени|измеря|составля|равн|в паскал)/iu.test(after);
    case "ент":
      return /(?:сда[вт]|сдал|экзамен|балл|результат|подготов|тестирован)[^.!?]{0,22}$/iu.test(before) ||
        /^\s+(?:\d|по |сда|прош)/iu.test(after);
    case "вто":
      return /(?:торгов|вступ|организац|стран|член|правил|рамках|соглашени)[^.!?]{0,22}$/iu.test(before);
    case "тэо":
      return /(?:подготов|разработ|проект|состав|обоснован)[^.!?]{0,22}$/iu.test(before) || /^\s+проекта/iu.test(after);
    default:
      return false;
  }
}

// null delegates to dictionary search. An empty list protects a contextual abbreviation.
function spellingRuleFixes(word, dictionary, match, text) {
  const lower = word.toLowerCase();
  const proper = word === lower && unambiguousProperName(word);
  if (proper) return [{ replacement: proper, isPreferred: true, requiresSelection: true }];
  let forms = literalCorrections(lower, dictionary);
  let initial = word;
  if (match && (forms || lower === "течении" || lower.endsWith("тся") || lower === "нравиться")) {
    const before = text.slice(Math.max(0, match.index - 64), match.index);
    const after = text.slice(match.index + word.length, match.index + word.length + 64);
    if (isAbbreviation(lower, before, after) || (lower === "трудо" && /^[-‐‑]/u.test(after))) return [];
    if (lower === "течении" && /(?:^|[^\p{L}\p{N}_])в\s+$/iu.test(before) && timeUnit.test(after)) {
      forms = ["течение"];
    } else if (lower.endsWith("тся") && infinitiveContext.test(before)) {
      const infinitive = lower.slice(0, -2) + "ься";
      if (dictionary.hasWord(infinitive)) forms = [infinitive];
    } else if (lower === "нравиться" && /(?:^|[.!?…:]\s+)(?:мне|нам|ему|ей|им|вам|тебе)\s+(?:не\s+)?$/iu.test(before)) {
      forms = ["нравится"];
    }
    if (/[.!?…][»”"]?\s+$/u.test(before)) initial = word[0].toUpperCase();
  }
  if (!forms) return null;
  return forms.map((form, index) => ({
    replacement: applyTypedWordInitialCase(initial, form),
    isPreferred: index === 0,
    requiresSelection: true,
  }));
}

module.exports = { spellingRuleFixes };
