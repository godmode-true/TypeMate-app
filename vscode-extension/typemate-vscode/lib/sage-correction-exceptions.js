const fs = require("fs");
const path = require("path");
const { normalizeWord } = require("./text-normalize");
const { getTypeMateDataDir } = require("./typemate-paths");

const SAGE_CORRECTION_IGNORE_WORDS_FILE = "vscode-sage-correction-ignore-words.txt";
const SAGE_CORRECTION_IGNORE_CACHE_MS = 1000;
const WORD_PATTERN = /[\p{L}]+(?:[’'`-][\p{L}]+)*/gu;

let cachedFilePath = "";
let cachedFileText = "";
let cachedFileReadAt = 0;

function getSageCorrectionIgnoreWordsPath(env = process.env, homeDir) {
  return path.join(getTypeMateDataDir(env, homeDir), SAGE_CORRECTION_IGNORE_WORDS_FILE);
}

function normalizeSageCorrectionIgnoreEntry(value) {
  return String(value || "")
    .replace(/\s+/gu, " ")
    .trim();
}

function sageCorrectionIgnoreKey(value) {
  return normalizeWord(normalizeSageCorrectionIgnoreEntry(value));
}

function parseSageCorrectionIgnoreWords(content) {
  const result = [];
  const seen = new Set();
  for (const rawLine of String(content || "").replace(/\r/gu, "\n").split(/\n/u)) {
    for (const rawValue of rawLine.split(",")) {
      const value = normalizeSageCorrectionIgnoreEntry(rawValue);
      const key = sageCorrectionIgnoreKey(value);
      if (!value || !key || seen.has(key)) {
        continue;
      }
      seen.add(key);
      result.push(value);
    }
  }
  return result;
}

function readSageCorrectionIgnoreWordsFile(env = process.env, homeDir) {
  const filePath = getSageCorrectionIgnoreWordsPath(env, homeDir);
  const now = Date.now();
  if (cachedFilePath === filePath && now - cachedFileReadAt < SAGE_CORRECTION_IGNORE_CACHE_MS) {
    return cachedFileText;
  }
  cachedFilePath = filePath;
  cachedFileReadAt = now;
  try {
    cachedFileText = fs.readFileSync(filePath, "utf8");
  } catch {
    cachedFileText = "";
  }
  return cachedFileText;
}

function configGet(config, key, fallback) {
  if (config && typeof config.get === "function") {
    return config.get(key, fallback);
  }
  if (config && Object.prototype.hasOwnProperty.call(config, key)) {
    return config[key];
  }
  return fallback;
}

function readSageCorrectionIgnoreWords(config, env = process.env, homeDir) {
  const result = [];
  const seen = new Set();
  const configured = configGet(config, "sageCorrectionIgnoreWords", []);
  const values = [
    ...(Array.isArray(configured) ? configured : parseSageCorrectionIgnoreWords(configured)),
    ...parseSageCorrectionIgnoreWords(readSageCorrectionIgnoreWordsFile(env, homeDir)),
  ];
  for (const value of values) {
    const entry = normalizeSageCorrectionIgnoreEntry(value);
    const key = sageCorrectionIgnoreKey(entry);
    if (!entry || !key || seen.has(key)) {
      continue;
    }
    seen.add(key);
    result.push(entry);
  }
  return result;
}

function createSageCorrectionIgnoreKeySet(config, extraEntries = []) {
  const keys = new Set();
  for (const value of [...readSageCorrectionIgnoreWords(config), ...(Array.isArray(extraEntries) ? extraEntries : [])]) {
    const key = sageCorrectionIgnoreKey(value);
    if (key) {
      keys.add(key);
    }
  }
  return keys;
}

function sageCorrectionTextMatchesIgnore(text, ignoreKeys) {
  if (!ignoreKeys || !ignoreKeys.size) {
    return false;
  }
  const fullKey = sageCorrectionIgnoreKey(text);
  if (fullKey && ignoreKeys.has(fullKey)) {
    return true;
  }
  for (const match of String(text || "").matchAll(WORD_PATTERN)) {
    const key = sageCorrectionIgnoreKey(match[0]);
    if (key && ignoreKeys.has(key)) {
      return true;
    }
  }
  return false;
}

function clearSageCorrectionIgnoreWordsCache() {
  cachedFilePath = "";
  cachedFileText = "";
  cachedFileReadAt = 0;
}

function writeSageCorrectionIgnoreWords(entries, env = process.env, homeDir) {
  const filePath = getSageCorrectionIgnoreWordsPath(env, homeDir);
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, entries.join("\n"), "utf8");
  clearSageCorrectionIgnoreWordsCache();
}

function addSageCorrectionIgnoreWord(value, env = process.env, homeDir) {
  const entry = normalizeSageCorrectionIgnoreEntry(value);
  const key = sageCorrectionIgnoreKey(entry);
  if (!entry || !key) {
    return { ok: false, added: false, value: "", message: "Пустое исключение Sage." };
  }
  const entries = readSageCorrectionIgnoreWords(null, env, homeDir);
  const existingKeys = new Set(entries.map((item) => sageCorrectionIgnoreKey(item)).filter(Boolean));
  if (existingKeys.has(key)) {
    return { ok: true, added: false, value: entry, entries, message: `Уже есть в исключениях Sage: ${entry}` };
  }
  const nextEntries = [...entries, entry];
  try {
    writeSageCorrectionIgnoreWords(nextEntries, env, homeDir);
  } catch (error) {
    const message = error && error.message ? error.message : String(error || "");
    return { ok: false, added: false, value: entry, entries, message: `Не удалось сохранить исключение Sage: ${message}` };
  }
  return { ok: true, added: true, value: entry, entries: nextEntries, message: `Добавлено в исключения Sage: ${entry}` };
}

module.exports = {
  SAGE_CORRECTION_IGNORE_WORDS_FILE,
  getSageCorrectionIgnoreWordsPath,
  normalizeSageCorrectionIgnoreEntry,
  sageCorrectionIgnoreKey,
  parseSageCorrectionIgnoreWords,
  readSageCorrectionIgnoreWords,
  createSageCorrectionIgnoreKeySet,
  sageCorrectionTextMatchesIgnore,
  clearSageCorrectionIgnoreWordsCache,
  writeSageCorrectionIgnoreWords,
  addSageCorrectionIgnoreWord,
};
