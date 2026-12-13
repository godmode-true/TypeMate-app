const fs = require("fs");
const { randomUUID } = require("node:crypto");
const path = require("path");
const { normalizeWord } = require("./text-normalize");
const { execFile } = require("node:child_process");
const { promisify } = require("node:util");
const { getTypeMateDataDir, getTypeMateRuntimeDir, getSagePythonCommand } = require("./typemate-paths");

const ACCEPTED_WORDS_FILE_NAME = "accepted_words.txt";
const ACCEPTED_WORD_PART_SPLIT_PATTERN = /[,;]+/u;
const ACCEPTED_WORD_TOKEN_PATTERN = /[\p{L}\p{N}]+(?:[’'`-][\p{L}\p{N}]+)*/u;

let lastAddition;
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

function validForms(forms) {
  return Array.isArray(forms) && forms.length > 0 && forms.length <= 32 &&
    forms.every((form) => typeof form === "string" && /^[А-Яа-яЁё]{4,64}$/u.test(form));
}

async function addAcceptedWordWithForms(value) {
  const word = normalizeAcceptedWord(value);
  const python = getSagePythonCommand();
  const cli = path.join(getTypeMateRuntimeDir(), "scripts", "russian-morph-cli.py");
  let forms = [];
  if (/^[А-Яа-яЁё]{4,48}$/u.test(word) && python && fs.existsSync(cli)) {
    try {
      const { stdout } = await promisify(execFile)(python, [cli, "dictionary", word], {
        windowsHide: true, timeout: 4000, maxBuffer: 16384,
      });
      const candidates = JSON.parse(stdout).forms;
      if (validForms(candidates) && candidates[0] === word) {
        forms = candidates.slice(1);
      }
    } catch {
      // An older or unavailable local morphology service still permits an exact addition.
    }
  }
  return addAcceptedWord(word, forms);
}

let familyCache;

async function acceptedWordGroups(words) {
  const python = getSagePythonCommand();
  const cli = path.join(getTypeMateRuntimeDir(), "scripts", "russian-morph-cli.py");
  const input = JSON.stringify(words.filter((word) => /^[А-Яа-яЁё]{4,48}$/u.test(word)));
  if (!python || input === "[]" || !fs.existsSync(cli)) return groupAcceptedWords(words, []);
  if (familyCache?.input === input && familyCache.python === python && familyCache.cli === cli) {
    return groupAcceptedWords(words, familyCache.families);
  }
  try {
    // Never put the personal dictionary on the process command line.
    const task = promisify(execFile)(python, [cli, "dictionary-families"], {
      windowsHide: true, timeout: 5000, maxBuffer: 4 * 1024 * 1024,
    });
    task.child.stdin.on("error", () => task.child.kill());
    task.child.stdin.end(input, "utf8");
    const { stdout } = await task;
    const families = JSON.parse(stdout);
    if (Array.isArray(families) && families.length <= words.length && families.every(validForms)) {
      familyCache = { input, python, cli, families };
      return groupAcceptedWords(words, families);
    }
  } catch {
    // The plain word list remains editable when the analyzer is offline or outdated.
  }
  return groupAcceptedWords(words, []);
}

function groupAcceptedWords(words, families) {
  const saved = new Map(words.map((word) => [acceptedWordKey(word), word]));
  const owners = new Map();
  for (const forms of families) {
    for (const key of new Set(forms.map(acceptedWordKey))) {
      // A shared spelling does not belong to either bulk delete operation.
      owners.set(key, owners.has(key) ? null : forms);
    }
  }
  const groups = [];
  const grouped = new Set();
  for (const family of families) {
    const forms = new Map();
    for (const form of family) {
      const key = acceptedWordKey(form);
      if (owners.get(key) === family) forms.set(key, saved.get(key) || form);
    }
    const members = [...forms.keys()].filter((key) => saved.has(key));
    if (!members.length || forms.size < 2) continue;
    for (const key of members) grouped.add(key);
    const entries = members.map((key) => saved.get(key));
    groups.push({ head: entries[0], words: entries, forms: [...forms.values()] });
  }
  for (const word of words) {
    if (!grouped.has(acceptedWordKey(word))) groups.push({ head: word, words: [word], forms: [word] });
  }
  return groups.sort((a, b) => a.head.localeCompare(b.head, "ru-RU"));
}

function additionSuffix(content, additions) {
  const newline = content.includes("\r\n") ? "\r\n" : "\n";
  const prefix = content && !content.endsWith("\n") ? newline : "";
  return prefix + additions.join(newline) + newline;
}

function addAcceptedWord(value, forms = []) {
  const word = normalizeAcceptedWord(value);
  const key = acceptedWordKey(word);
  if (!word || !key) {
    return { ok: false, word: "", added: false, path: getAcceptedWordsPath(), message: "Не удалось определить слово." };
  }
  // Read the actual file after morphology completes, including changes from other windows.
  const filePath = ensureAcceptedWordsFile();
  const content = fs.readFileSync(filePath, "utf8");
  const keys = new Set(parseAcceptedWords(content).map(acceptedWordKey));
  const additions = [];
  for (const item of [word, ...forms]) {
    const itemKey = acceptedWordKey(item);
    if (itemKey && !keys.has(itemKey)) {
      keys.add(itemKey);
      additions.push(normalizeAcceptedWord(item));
    }
  }
  if (!additions.length) {
    return { ok: true, word, added: false, path: getAcceptedWordsPath(), message: "Слово уже есть в словаре." };
  }
  // Preserve comments, original spelling and existing lines edited outside VS Code.
  const suffix = additionSuffix(content, additions);
  fs.appendFileSync(filePath, suffix, "utf8");
  lastAddition = { filePath, word, count: additions.length, previousLength: content.length, after: content + suffix };
  return { ok: true, word, added: true, additions, path: filePath, message: "Слово добавлено в словарь." };
}

// A menu may remain open while the user edits the file or adds words elsewhere.
function acceptedWordsSnapshot() {
  const filePath = getAcceptedWordsPath();
  let content = "";
  try {
    content = fs.readFileSync(filePath, "utf8");
  } catch (error) {
    if (error.code !== "ENOENT") throw error;
  }
  const undo = lastAddition?.filePath === filePath && lastAddition.after === content ? lastAddition : undefined;
  return { filePath, content, words: parseAcceptedWords(content), undo };
}

function commitAcceptedWords(snapshot, content) {
  const { filePath } = snapshot;
  const temporary = filePath + "." + randomUUID() + ".tmp";
  try {
    fs.writeFileSync(temporary, content, { encoding: "utf8", flag: "wx" });
    if (filePath !== getAcceptedWordsPath() || !fs.lstatSync(filePath).isFile() ||
        !fs.readFileSync(filePath).equals(Buffer.from(snapshot.content, "utf8"))) {
      throw new Error("Словарь изменился. Откройте меню заново.");
    }
    fs.renameSync(temporary, filePath);
    lastAddition = undefined;
    acceptedWordsCache.path = "";
  } finally {
    fs.rmSync(temporary, { force: true });
  }
}

function undoAcceptedAddition(snapshot) {
  if (!snapshot.undo || snapshot.undo !== lastAddition) throw new Error("Добавление уже изменилось.");
  commitAcceptedWords(snapshot, snapshot.content.slice(0, snapshot.undo.previousLength));
}

function changeAcceptedWord(snapshot, word, replacement) {
  const key = acceptedWordKey(word);
  if (!snapshot.words.includes(word) || (replacement !== "" && (!replacement || normalizeAcceptedWord(replacement) !== replacement))) {
    throw new Error("Укажите одно слово.");
  }
  if (replacement && snapshot.words.some((other) => other !== word && acceptedWordKey(other) === acceptedWordKey(replacement))) {
    throw new Error("Такое слово уже есть в словаре.");
  }
  commitAcceptedWords(snapshot, replaceEntries(snapshot.content, new Set([key]), replacement));
}

function saveAcceptedForms(snapshot, group, selected) {
  const keep = new Set(selected);
  if (!group.words.every((word) => snapshot.words.includes(word) && group.forms.includes(word)) ||
      !selected.every((word) => group.forms.includes(word))) throw new Error("Проверьте список словоформ.");
  const remove = group.words.filter((word) => !keep.has(word));
  const add = selected.filter((word) => !group.words.includes(word));
  if (!remove.length && !add.length) return;
  let content = snapshot.content;
  if (remove.length) content = replaceEntries(content, new Set(remove.map(acceptedWordKey)), "");
  if (add.length) content += additionSuffix(content, add);
  commitAcceptedWords(snapshot, content);
  if (!remove.length) {
    lastAddition = { filePath: snapshot.filePath, word: group.head, count: add.length,
      previousLength: snapshot.content.length, after: content };
  }
}

// Keep the original BOM, comments, separators and spelling of adjacent entries.
function replaceEntries(content, keys, replacement) {
  return content.replace(/^(\uFEFF?)([^\r\n]+)(\r?\n|$)/gmu, (line, bom, body, eol) => {
    if (/^\s*[#;]/u.test(body)) return line;
    const parts = body.split(/([,;]+)/u);
    let changed = false;
    for (let i = parts.length - 1; i >= 0; i -= 2) {
      if (!keys.has(acceptedWordKey(parts[i]))) continue;
      changed = true;
      if (replacement) {
        parts[i] = parts[i].replace(ACCEPTED_WORD_TOKEN_PATTERN, replacement);
      } else {
        // The reader accepts the first token even in hand-annotated entries.
        // Never discard a note or a second, unseparated word with that token.
        if (ACCEPTED_WORD_TOKEN_PATTERN.test(parts[i].replace(ACCEPTED_WORD_TOKEN_PATTERN, ""))) {
          throw new Error("В записи есть другой текст. Откройте словарь в редакторе.");
        }
        parts.splice(i ? i - 1 : 0, 2);
      }
    }
    if (!changed) return line;
    return bom + (parts.length ? parts.join("") + eol : "");
  });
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
  acceptedWordsSnapshot,
  acceptedWordGroups,
  saveAcceptedForms,
  changeAcceptedWord,
  undoAcceptedAddition,
  readAcceptedWordKeySet,
  acceptedWordsVersion,
  writeAcceptedWords,
  addAcceptedWord,
  addAcceptedWordWithForms,
  ensureAcceptedWordsFile,
};
