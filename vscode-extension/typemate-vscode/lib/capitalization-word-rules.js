const { normalizeWord } = require("./text-normalize");
const { hasLoadedRussianPlaceName } = require("./russian-spelling-dictionary");
const {
  participantSuggestionNames,
  firstNaturalNameWord,
  createSpeakerLabelMatcher,
} = require("./subtitle-autocomplete");
const {
  isLowercaseLetter,
  isUppercaseLetter,
  lastCodePoint,
} = require("./capitalization-text-utils");

const NATURAL_WORD_PATTERN = /^[\p{L}]+(?:[’'`-][\p{L}]+)*$/u;
const NATURAL_WORD_SCAN_PATTERN = /[\p{L}]+(?:[’'`-][\p{L}]+)*/gu;
const CYRILLIC_WORD_PATTERN = /^[\u0400-\u04FF]+$/u;
const NAME_CAPITALIZATION_TYPED_MIN_LENGTH = 3;
const UNAMBIGUOUS_PLACE_FORMS = new Set([
  "казахстан казахстана казахстану казахстаном казахстане",
  "кыргызстан кыргызстана кыргызстану кыргызстаном кыргызстане киргизия киргизии киргизию киргизией",
  "узбекистан узбекистана узбекистану узбекистаном узбекистане таджикистан таджикистана таджикистану таджикистаном таджикистане",
  "туркменистан туркменистана туркменистану туркменистаном туркменистане",
  "россия россии россию россией беларусь беларуси беларусью украина украины украине украину украиной",
  "грузия грузии грузию грузией азербайджан азербайджана азербайджану азербайджаном азербайджане армения армении армению арменией",
  "китай китая китаю китаем китае монголия монголии монголию монголией индия индии индию индией",
  "турция турции турцию турцией иран ирана ирану ираном иране япония японии японию японией",
  "европа европы европе европу европой азия азии азию азией америка америки америке америку америкой",
  "голландия голландии голландию голландией нидерланды нидерландов нидерландам нидерландами нидерландах",
  "германия германии германию германией франция франции францию францией италия италии италию италией",
  "англия англии англию англией испания испании испанию испанией австралия австралии австралию австралией",
  "алматы алма-ата алма-аты алма-ате алма-ату алма-атой астана астаны астане астану астаной",
  "шымкент шымкента шымкенту шымкентом шымкенте караганда караганды караганде караганду карагандой",
  "актау актобе атырау кокшетау кызылорда кызылорды кызылорде кызылорду кызылордой",
  "павлодар павлодара павлодару павлодаром павлодаре тараз тараза таразу таразом таразе",
  "бишкек бишкека бишкеку бишкеком бишкеке ташкент ташкента ташкенту ташкентом ташкенте",
  "москва москвы москве москву москвой петербург петербурга петербургу петербургом петербурге",
].join(" ").split(" "));
const GEOGRAPHIC_DESIGNATOR = /(?:^|[^\p{L}\p{N}_-])(?:в\s+городе|из\s+города|до\s+города|около\s+города|село|деревня|пос[её]лок|река|озеро|микрорайон|станция\s+метро)\s+[«„“"]?$/iu;
const AMBIGUOUS_GEOGRAPHIC_ADJECTIVE = /(?:ск|цк|н)(?:ий|ый|ая|ое|ие|ого|ой|ому|ых|им|ом|ими|ую|ей|ее|яя|их)$/u;
const PERSONAL_NAME_CONTEXT = /(?:^|[^\p{L}\p{N}_-])(?:зовут|по\s+имени|представился|представилась|привет,|здравствуйте,|спасибо,)\s+$/iu;
const AMBIGUOUS_PERSONAL_NAMES = new Set(["вера", "роман", "любовь", "надежда", "слава", "лев", "роза", "мир", "май"]);
const COMMON_PERSONAL_NAMES = new Set(("владимир александр александра алексей андрей анна антон дмитрий елена " +
  "екатерина иван ирина ксения мария михаил наталья николай ольга павел сергей татьяна " +
  "егор карина никита нэнси светлана юлия юрий зарина тимур айдана диана " +
  "айгуль айжан алимбек асема бегаим бегайым бермет жанабек жибек нурислам нурсултан мирзайым мырзайым улугбек абдулазиз").split(" "));
const ORGANIZATION_CONTEXT = /(?:^|[^\p{L}\p{N}_-])(?:компания|компании|компанию|банк|банка|банке|марка|марки|бренд|бренда|сеть|сети|магазин|магазина|магазине|напиток|энергетик)\s+[«„“"]?$/iu;
const CONTEXTUAL_ORGANIZATION_FORMS = new Map([
  ["мир", "Мир"], ["лента", "Лента"], ["ленты", "Ленты"], ["ленте", "Ленте"], ["ленту", "Ленту"],
  ["магнит", "Магнит"], ["магните", "Магните"], ["магнита", "Магнита"], ["метро", "Метро"],
  ["пятерочка", "Пятёрочка"], ["пятерочке", "Пятёрочке"], ["пятерочки", "Пятёрочки"],
]);
const ORGANIZATION_PHRASES = ["Air Astana", "Kaspi Bank", "Halyk Bank", "Freedom Bank", "Red Bull", "Lit Energy", "Flash Up", "Power Up"]
  .map((name) => ({ name, pattern: new RegExp(`(?<![\\p{L}\\p{N}_/@#-])(${name.replaceAll(" ", "[ \\t]+")})$`, "iu") }));

const DEFAULT_CAPITALIZATION_EXCEPTIONS = [
  "AirPods",
  "AirTag",
  "Android",
  "App Store",
  "ChatGPT",
  "Coca-Cola",
  "eBay",
  "Facebook",
  "GitHub",
  "Gmail",
  "Google",
  "Airbnb",
  "Microsoft",
  "Netflix",
  "OpenAI",
  "HomePod",
  "iCloud",
  "iMac",
  "Instagram",
  "iOS",
  "iPad",
  "iPhone",
  "iPod",
  "iTunes",
  "LinkedIn",
  "MacBook",
  "macOS",
  "Ozon",
  "PayPal",
  "PlayStation",
  "QR",
  "SIM",
  "SMS",
  "Telegram",
  "TikTok",
  "TypeMate",
  "USB",
  "VPN",
  "WhatsApp",
  "Wi-Fi",
  "Wildberries",
  "Windows",
  "Xbox",
  "YouTube",
  "Яндекс",
  "Яндекса",
  "Яндексе",
  "Каспи",
  "Сбербанк",
  "Сбербанка",
];

function correctTrailingUppercaseBeforeComma(word, suffix) {
  if (!String(suffix || "").includes(",") || !CYRILLIC_WORD_PATTERN.test(word)) {
    return word;
  }

  const chars = Array.from(word);
  let uppercaseRunLength = 0;
  for (let index = chars.length - 1; index >= 0; index -= 1) {
    if (!isUppercaseLetter(chars[index])) {
      break;
    }
    uppercaseRunLength += 1;
  }

  if (uppercaseRunLength < 1 || uppercaseRunLength > 2 || uppercaseRunLength >= chars.length) {
    return word;
  }

  const beforeRun = chars.slice(0, chars.length - uppercaseRunLength);
  if (!isLowercaseLetter(beforeRun[beforeRun.length - 1])) {
    return word;
  }

  const corrected = [
    ...beforeRun,
    ...chars.slice(chars.length - uppercaseRunLength).map((char) => char.toLocaleLowerCase()),
  ].join("");
  return corrected.length === word.length ? corrected : word;
}

function createCapitalizationExceptionMap(configuredExceptions = []) {
  const result = new Map();

  DEFAULT_CAPITALIZATION_EXCEPTIONS.forEach((entry) => {
    const canonical = String(entry || "").trim();
    const key = normalizeWord(canonical);
    if (canonical && key) {
      result.set(key, canonical);
    }
  });

  normalizeConfiguredCapitalizationExceptions(configuredExceptions).forEach((entry) => {
    const canonical = String(entry || "").trim();
    const key = normalizeWord(canonical);
    if (canonical && key) {
      result.set(key, canonical);
    }
  });

  return result;
}

function normalizeConfiguredCapitalizationExceptions(value) {
  return Array.isArray(value) ? value : [];
}

function correctKnownCapitalizationException(word, exceptionMap) {
  if (!NATURAL_WORD_PATTERN.test(word) || !(exceptionMap instanceof Map) || exceptionMap.size === 0) {
    return word;
  }

  const chars = Array.from(word);
  if (!chars.length || chars.slice(1).some(isUppercaseLetter)) {
    return word;
  }

  const canonical = exceptionMap.get(normalizeWord(word));
  if (!canonical || canonical === word) {
    return word;
  }

  return canonical.length === word.length ? canonical : word;
}

function correctSentenceInitialWord(word, prefix, speakerNames) {
  if (!NATURAL_WORD_PATTERN.test(word) || !isSentenceStartContext(prefix, speakerNames)) {
    return word;
  }

  const chars = Array.from(word);
  if (!chars.length || !isLowercaseLetter(chars[0]) || chars.slice(1).some(isUppercaseLetter)) {
    return word;
  }

  const firstUpper = chars[0].toLocaleUpperCase();
  if (Array.from(firstUpper).length !== 1) {
    return word;
  }

  const corrected = `${firstUpper}${word.slice(chars[0].length)}`;
  return corrected.length === word.length ? corrected : word;
}

function normalizeSentenceInitialCapitalizationInText(value, speakerNames = []) {
  const text = String(value || "");
  return text.replace(NATURAL_WORD_SCAN_PATTERN, (word, offset) =>
    correctSentenceInitialWord(word, text.slice(0, offset), speakerNames),
  );
}

function correctKnownNameCapitalization(word, names, prefix = "") {
  if (!NATURAL_WORD_PATTERN.test(word)) {
    return word;
  }

  const chars = Array.from(word);
  if (
    chars.length < NAME_CAPITALIZATION_TYPED_MIN_LENGTH ||
    !isLowercaseLetter(chars[0]) ||
    chars.slice(1).some(isUppercaseLetter)
  ) {
    return word;
  }

  const normalized = normalizeWord(word);
  const clearlyPersonal = PERSONAL_NAME_CONTEXT.test(prefix);
  if (AMBIGUOUS_PERSONAL_NAMES.has(normalized) && !clearlyPersonal) {
    return word;
  }
  for (const name of participantSuggestionNames(names)) {
    const candidate = firstNaturalNameWord(name);
    if (!candidate || normalizeWord(candidate) !== normalized || candidate === word) {
      continue;
    }

    return candidate.length === word.length ? candidate : word;
  }

  return clearlyPersonal && (COMMON_PERSONAL_NAMES.has(normalized) || AMBIGUOUS_PERSONAL_NAMES.has(normalized))
    ? chars[0].toLocaleUpperCase("ru") + word.slice(chars[0].length) : word;
}

// The checker also sees pasted text. Only use the unambiguous subset without context.
function unambiguousProperName(word) {
  if (COMMON_PERSONAL_NAMES.has(word)) return word[0].toUpperCase() + word.slice(1);
  return UNAMBIGUOUS_PLACE_FORMS.has(word) ? correctGeographicNameCapitalization(word) : "";
}

function correctGeographicNameCapitalization(word, prefix = "") {
  if (!/^[а-яё]+(?:-[а-яё]+)*$/u.test(word) || /[\p{L}\p{N}_/@#\\-]$/u.test(prefix) ||
      /(?:^|\s)(?:[a-z][\w+.-]*:\/\/|www\.)\S*$/iu.test(prefix)) {
    return word;
  }
  if (UNAMBIGUOUS_PLACE_FORMS.has(word)) {
    return word.replace(/(^|-)[а-яё]/gu, (part) => part.toLocaleUpperCase("ru"));
  }
  if (!GEOGRAPHIC_DESIGNATOR.test(prefix) || AMBIGUOUS_GEOGRAPHIC_ADJECTIVE.test(word)) {
    return word;
  }
  const candidate = word[0].toLocaleUpperCase("ru") + word.slice(1);
  return hasLoadedRussianPlaceName(candidate) ? candidate : word;
}

function correctContextualOrganizationName(word, prefix) {
  if (!ORGANIZATION_CONTEXT.test(prefix) || !/^[а-яё]+$/u.test(word)) {
    return word;
  }
  return CONTEXTUAL_ORGANIZATION_FORMS.get(normalizeWord(word)) || word;
}

function getOrganizationPhraseCorrection(text) {
  for (const { name, pattern } of ORGANIZATION_PHRASES) {
    const match = pattern.exec(text);
    if (!match || !ORGANIZATION_CONTEXT.test(text.slice(0, match.index))) {
      continue;
    }
    const words = name.split(" ");
    const replacement = match[0].replace(/[A-Za-z]+/gu, () => words.shift());
    if (replacement !== match[0]) {
      return { start: match.index, expectedOriginal: match[0], replacement };
    }
  }
  return null;
}

function isSentenceStartContext(prefix, speakerNames) {
  const text = String(prefix || "");
  if (/^[\s"'“„«([{—–-]*$/u.test(text)) {
    return true;
  }

  if (/(?:^|[\s"'“„«([])(?:[a-z][\w+.-]*:\/\/|www\.)\S*$/iu.test(text)) {
    return false;
  }
  if (/:\s*[«„“"]\s*$/u.test(text) || (/:\s*$/u.test(text) && isKnownSpeakerLabelPrefix(text, speakerNames))) {
    return true;
  }

  // Opening quotes are not sentence starts: keep the typed case after « " “ „.
  return /[.!?…]$/u.test(stripCapitalizationBoundaryPadding(text));
}

function isKnownSpeakerLabelPrefix(prefix, speakerNames) {
  const text = String(prefix || "");
  if (text.trim() === "") {
    return false;
  }

  const match = text.match(createSpeakerLabelMatcher(speakerNames));
  return !!match && match[0].length === text.length;
}

function stripCapitalizationBoundaryPadding(value) {
  let text = String(value || "").trimEnd();
  while (text) {
    const char = lastCodePoint(text);
    if (!/^[\s"'“”„«»()[\]{}—–-]$/u.test(char)) {
      break;
    }
    text = text.slice(0, text.length - char.length).trimEnd();
  }
  return text;
}

module.exports = {
  DEFAULT_CAPITALIZATION_EXCEPTIONS,
  correctTrailingUppercaseBeforeComma,
  createCapitalizationExceptionMap,
  correctKnownCapitalizationException,
  correctSentenceInitialWord,
  normalizeSentenceInitialCapitalizationInText,
  correctKnownNameCapitalization,
  unambiguousProperName,
  correctGeographicNameCapitalization,
  correctContextualOrganizationName,
  getOrganizationPhraseCorrection,
};
