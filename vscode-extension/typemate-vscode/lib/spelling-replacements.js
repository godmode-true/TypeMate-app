const fs = require("fs");
const path = require("path");
const { randomUUID } = require("crypto");
const { getTypeMateDataDir } = require("./typemate-paths");

const RUSSIAN_WORD = /^[а-яё]{2,32}(?:-[а-яё]{1,32})*$/iu;
let watchedDirectory;
let watcher;
let rules;

function isSpellingReplacementPair(original, replacement) {
  return typeof original === "string" && typeof replacement === "string" &&
    original.length <= 32 && replacement.length <= 32 &&
    RUSSIAN_WORD.test(original) && RUSSIAN_WORD.test(replacement) && original.toLowerCase() !== replacement.toLowerCase();
}

function replacementsDirectory() {
  return path.join(getTypeMateDataDir(), "spelling-replacements");
}

function readSpellingReplacements() {
  const directory = replacementsDirectory();
  if (watchedDirectory !== directory) disposeSpellingReplacements();
  if (rules) return rules;

  const loaded = Object.create(null);
  try {
    fs.mkdirSync(directory, { recursive: true });
    if (!watcher) {
      watcher = fs.watch(directory, { persistent: false }, () => { rules = undefined; });
      watcher.on("error", disposeSpellingReplacements);
      watchedDirectory = directory;
    }
    for (const file of fs.readdirSync(directory, { withFileTypes: true })) {
      if (!file.isFile() || !file.name.endsWith(".txt")) continue;
      const original = file.name.slice(0, -4);
      let replacement;
      try { replacement = fs.readFileSync(path.join(directory, file.name), "utf8").replace(/^\uFEFF/u, "").trim(); }
      catch { continue; }
      if (isSpellingReplacementPair(original, replacement)) loaded[original.toLowerCase()] = replacement.toLowerCase();
    }
  } catch {
    disposeSpellingReplacements();
    return loaded;
  }
  rules = loaded;
  return rules;
}

function spellingReplacementPath(original) {
  if (typeof original !== "string" || original.length > 32 || !RUSSIAN_WORD.test(original)) {
    throw new Error("Недопустимое слово для автозамены.");
  }
  return path.join(replacementsDirectory(), original.toLowerCase() + ".txt");
}

function changeSpellingReplacement(original, expected, replacement) {
  const filePath = spellingReplacementPath(original);
  if (!isSpellingReplacementPair(original, expected) || !fs.lstatSync(filePath).isFile() ||
      fs.readFileSync(filePath, "utf8").trim().toLowerCase() !== expected) {
    throw new Error("Автозамена изменилась. Откройте меню заново.");
  }
  if (replacement !== "") return saveSpellingReplacement(original, replacement);
  fs.unlinkSync(filePath);
  rules = undefined;
}

function saveSpellingReplacement(original, replacement) {
  if (!isSpellingReplacementPair(original, replacement)) throw new Error("Invalid spelling replacement");
  const directory = replacementsDirectory();
  fs.mkdirSync(directory, { recursive: true });
  const temporary = path.join(directory, `${randomUUID()}.tmp`);
  try {
    fs.writeFileSync(temporary, replacement.toLowerCase() + "\n", { encoding: "utf8", flag: "wx" });
    fs.renameSync(temporary, spellingReplacementPath(original));
    rules = undefined;
  } finally {
    fs.rmSync(temporary, { force: true });
  }
}

function disposeSpellingReplacements() {
  watcher?.close();
  watcher = undefined;
  watchedDirectory = undefined;
  rules = undefined;
}

module.exports = {
  isSpellingReplacementPair, readSpellingReplacements, saveSpellingReplacement, disposeSpellingReplacements,
  spellingReplacementPath, changeSpellingReplacement,
};
