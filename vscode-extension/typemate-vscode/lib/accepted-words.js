const fs = require("fs");
const path = require("path");
const { normalizeWord } = require("./text-normalize");
const { getTypeMateDataDir } = require("./typemate-paths");

const ACCEPTED_WORDS_FILE_NAME = "accepted_words.txt";
const ACCEPTED_WORD_PART_SPLIT_PATTERN = /[,;]+/u;
const ACCEPTED_WORD_TOKEN_PATTERN = /[\p{L}\p{N}]+(?:[’'`-][\p{L}\p{N}]+)*/u;

let acceptedWordsCache = {
  path: "",
  mtimeMs: -1,
  size: -1,
  words: [],
  keys: new Set(),
  version: "missing",
};

function getAcceptedWordsPath() {
  return path.join(getTypeMateDataDir(), ACCEPTED_WORDS_FILE_NAME);
}

function stripAcceptedWord(value) {
  const text = String(value || "").trim();
  const match = text.match(ACCEPTED_WORD_TOKEN_PATTERN);
  return match ? match[0].trim() : "";
}

function acceptedWordKey(value) {
  return normalizeWord(stripAcceptedWord(value));
}

function normalizeAcceptedWord(value) {
  return stripAcceptedWord(value).replace(/\s+/gu, " ");
}

function parseAcceptedWords(content) {
  const seen = new Set();
  const words = [];
  for (const rawLine of String(content || "").split(/\r?\n/u)) {
    const line = rawLine.replace(/^\uFEFF/u, "").trim();
    if (!line || line.startsWith(";") || line.startsWith("#")) {
      continue;
    }
    for (const rawPart of line.split(ACCEPTED_WORD_PART_SPLIT_PATTERN)) {
      const word = normalizeAcceptedWord(rawPart);
      const key = acceptedWordKey(word);
      if (!word || !key || seen.has(key)) {
        continue;
      }
      seen.add(key);
      words.push(word);
    }
  }
  words.sort((left, right) => left.localeCompare(right, "ru-RU"));
  return words;
}

function statAcceptedWordsFile(filePath) {
  try {
    return fs.statSync(filePath);
  } catch {
    return null;
  }
}

function readAcceptedWords() {
  const filePath = getAcceptedWordsPath();
  const stat = statAcceptedWordsFile(filePath);
  const mtimeMs = stat ? stat.mtimeMs : -1;
  const size = stat ? stat.size : -1;
  if (
    acceptedWordsCache.path === filePath
    && acceptedWordsCache.mtimeMs === mtimeMs
    && acceptedWordsCache.size === size
  ) {
    return acceptedWordsCache.words.slice();
  }

  let content = "";
  if (stat) {
    try {
      content = fs.readFileSync(filePath, "utf8");
    } catch {
      content = "";
    }
  }

  const words = parseAcceptedWords(content);
  acceptedWordsCache = {
    path: filePath,
    mtimeMs,
    size,
    words,
    keys: new Set(words.map(acceptedWordKey).filter(Boolean)),
    version: stat ? `${Math.round(mtimeMs)}:${size}` : "missing",
  };
  return words.slice();
}

function readAcceptedWordKeySet() {
  readAcceptedWords();
  return new Set(acceptedWordsCache.keys);
}

function acceptedWordsVersion() {
  readAcceptedWords();
  return acceptedWordsCache.version;
}

function writeAcceptedWords(words) {
  const filePath = getAcceptedWordsPath();
  const normalized = parseAcceptedWords((Array.isArray(words) ? words : []).join("\n"));
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, normalized.join("\n") + (normalized.length ? "\n" : ""), "utf8");
  acceptedWordsCache = {
    path: "",
    mtimeMs: -2,
    size: -2,
    words: [],
    keys: new Set(),
    version: "dirty",
  };
  return normalized;
}

function addAcceptedWord(value) {
  const word = normalizeAcceptedWord(value);
  const key = acceptedWordKey(word);
  if (!word || !key) {
    return { ok: false, word: "", added: false, path: getAcceptedWordsPath(), message: "Не удалось определить слово." };
  }
  const words = readAcceptedWords();
  const keys = readAcceptedWordKeySet();
  if (keys.has(key)) {
    return { ok: true, word, added: false, path: getAcceptedWordsPath(), message: "Слово уже есть в словаре." };
  }
  words.push(word);
  writeAcceptedWords(words);
  return { ok: true, word, added: true, path: getAcceptedWordsPath(), message: "Слово добавлено в словарь." };
}

function ensureAcceptedWordsFile() {
  const filePath = getAcceptedWordsPath();
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  if (!fs.existsSync(filePath)) {
    fs.writeFileSync(filePath, "", "utf8");
  }
  return filePath;
}

module.exports = {
  ACCEPTED_WORDS_FILE_NAME,
  getAcceptedWordsPath,
  normalizeAcceptedWord,
  acceptedWordKey,
  readAcceptedWords,
  readAcceptedWordKeySet,
  acceptedWordsVersion,
  writeAcceptedWords,
  addAcceptedWord,
  ensureAcceptedWordsFile,
};
