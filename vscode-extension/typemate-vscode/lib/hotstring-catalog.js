const fs = require("fs");
const path = require("path");
const { normalizeWord } = require("./text-normalize");
const {
  splitHotstringCategoryOrder,
  isValidHotstringCategoryId,
  parseHotstringCatalogLine,
  addHotstringSuggestion,
} = require("./hotstring-expansion");

const BUILTIN_HOTSTRING_CATEGORY_IDS = [
  "base",
  "food_drinks",
  "beer",
  "shopping",
  "banks",
  "tobacco",
  "internet",
  "gadgets",
  "kazahstan",
  "kids",
  "cars",
  "typemate_misc",
];
const HOTSTRING_ABBREVIATION_CACHE_MS = 5000;
const HOTSTRING_CATALOG_REVISION_FILE = "hotstrings-revision.txt";

let catalogConfig = {
  getDataDir: () => "",
  getRuntimeDir: () => "",
  getBundledCatalogPath: () => "",
};

let cachedHotstringAbbreviations = null;
let cachedHotstringAbbreviationsAt = 0;
let cachedHotstringTitleWords = null;
let cachedHotstringTitleWordsAt = 0;
let cachedHotstringSuggestions = null;
let cachedHotstringSuggestionsAt = 0;
let cachedHotstringRevision = "";

function configureHotstringCatalog(config = {}) {
  catalogConfig = { ...catalogConfig, ...config };
  clearHotstringCatalogCache();
  cachedHotstringRevision = readHotstringCatalogRevision();
  if (config.subscriptions && typeof config.onCatalogChanged === "function") {
    try {
      const watcher = fs.watch(catalogConfig.getDataDir(), { persistent: false }, (_event, filename) => {
        if ((!filename || filename === HOTSTRING_CATALOG_REVISION_FILE) && refreshHotstringCatalogRevision()) {
          config.onCatalogChanged();
        }
      });
      watcher.on("error", () => watcher.close());
      config.subscriptions.push({ dispose: () => watcher.close() });
    } catch {
      // The profile may not exist yet. Revision checks on the normal read path still apply.
    }
  }
}

function clearHotstringCatalogCache() {
  cachedHotstringAbbreviations = null;
  cachedHotstringAbbreviationsAt = 0;
  cachedHotstringTitleWords = null;
  cachedHotstringTitleWordsAt = 0;
  cachedHotstringSuggestions = null;
  cachedHotstringSuggestionsAt = 0;
}

function readTextFileIfExists(filePath) {
  try {
    const contents = fs.readFileSync(filePath);
    // AutoHotkey's IniWrite creates settings.ini with a UTF-16LE BOM.
    const encoding = contents[0] === 0xff && contents[1] === 0xfe ? "utf16le" : "utf8";
    return contents.toString(encoding);
  } catch {
    return "";
  }
}

function readHotstringCatalogRevision() {
  const dataDir = String(catalogConfig.getDataDir() || "");
  if (!dataDir) {
    return "";
  }
  try {
    const stat = fs.statSync(path.join(dataDir, HOTSTRING_CATALOG_REVISION_FILE));
    return [stat.dev, stat.ino, stat.size, stat.mtimeMs, stat.ctimeMs, stat.birthtimeMs].join(":");
  } catch {
    return "";
  }
}

function refreshHotstringCatalogRevision() {
  const revision = readHotstringCatalogRevision();
  if (revision === cachedHotstringRevision) {
    return false;
  }
  cachedHotstringRevision = revision;
  clearHotstringCatalogCache();
  return true;
}

function parseIniSections(content) {
  const sections = new Map();
  let section = "";
  for (const rawLine of String(content || "").split(/\r?\n/u)) {
    const line = rawLine.replace(/^\uFEFF/u, "").trim();
    if (!line || line.startsWith(";") || line.startsWith("#")) {
      continue;
    }
    const sectionMatch = line.match(/^\[([^\]]+)\]$/u);
    if (sectionMatch) {
      section = sectionMatch[1].trim();
      if (!sections.has(section)) {
        sections.set(section, new Map());
      }
      continue;
    }
    const entryMatch = line.match(/^([^=]+)=(.*)$/u);
    if (!entryMatch || !section) {
      continue;
    }
    if (!sections.has(section)) {
      sections.set(section, new Map());
    }
    sections.get(section).set(entryMatch[1].trim(), entryMatch[2].trim());
  }
  return sections;
}

function readArchivedHotstringCategories(sections) {
  const archived = new Set();
  for (const [section, values] of sections.entries()) {
    const match = String(section || "").match(/^HotstringCategory\.([a-z0-9_]{1,64})$/u);
    if (match && values.get("Archived") === "1") {
      archived.add(match[1]);
    }
  }
  return archived;
}

function createEnabledHotstringCategoriesFromSettings(content) {
  const sections = parseIniSections(content);
  const hotstrings = sections.get("Hotstrings") || new Map();
  if (hotstrings.get("__enabled") === "0") {
    return new Set();
  }
  const archivedCategories = readArchivedHotstringCategories(sections);
  const enabled = new Set();
  for (const categoryId of BUILTIN_HOTSTRING_CATEGORY_IDS) {
    if (archivedCategories.has(categoryId) || hotstrings.get(categoryId) === "0") {
      continue;
    }
    enabled.add(categoryId);
  }
  const userCategories = sections.get("HotstringCategories") || new Map();
  for (const categoryId of splitHotstringCategoryOrder(userCategories.get("Order") || "")) {
    if (archivedCategories.has(categoryId) || hotstrings.get(categoryId) === "0") {
      continue;
    }
    enabled.add(categoryId);
  }
  for (const [categoryId, value] of hotstrings.entries()) {
    if (
      categoryId === "__enabled" ||
      value !== "1" ||
      archivedCategories.has(categoryId) ||
      !isValidHotstringCategoryId(categoryId)
    ) {
      continue;
    }
    enabled.add(categoryId);
  }
  return enabled;
}

function readEnabledHotstringCategories() {
  const content = readTextFileIfExists(path.join(catalogConfig.getDataDir(), "settings.ini"));
  return createEnabledHotstringCategoriesFromSettings(content);
}

function areHotstringsFeatureEnabled() {
  const content = readTextFileIfExists(path.join(catalogConfig.getDataDir(), "settings.ini"));
  const sections = parseIniSections(content);
  const hotstrings = sections.get("Hotstrings") || new Map();
  return hotstrings.get("__enabled") !== "0";
}

function readUserHotstringFiles(dirPath) {
  let entries;
  try {
    entries = fs.readdirSync(dirPath, { withFileTypes: true });
  } catch {
    return [];
  }
  return entries
    .filter((entry) => entry.isFile() && path.extname(entry.name).toLocaleLowerCase("ru-RU") === ".ahk")
    .map((entry) => ({
      filePath: path.join(dirPath, entry.name),
      categoryId: path.basename(entry.name, path.extname(entry.name)),
    }))
    .filter((entry) => isValidHotstringCategoryId(entry.categoryId));
}

function readUserHotstringOverrideCategories(dirPath, enabledCategories) {
  const categories = new Set();
  for (const file of readUserHotstringFiles(dirPath)) {
    if (enabledCategories.has(file.categoryId)) {
      categories.add(file.categoryId);
    }
  }
  return categories;
}

function addHotstringCatalogFileSuggestions(filePath, enabledCategories, suggestions, skippedCategories = new Set()) {
  const content = readTextFileIfExists(filePath);
  if (!content) {
    return;
  }
  for (const rawLine of content.split(/\r?\n/u)) {
    const entry = parseHotstringCatalogLine(rawLine);
    if (
      !entry ||
      !enabledCategories.has(entry.categoryId) ||
      skippedCategories.has(entry.categoryId) ||
      entry.options.includes("?")
    ) {
      continue;
    }
    addHotstringSuggestion(suggestions, entry);
  }
}

function addUserHotstringFileSuggestions(dirPath, enabledCategories, suggestions) {
  for (const file of readUserHotstringFiles(dirPath)) {
    if (!enabledCategories.has(file.categoryId)) {
      continue;
    }
    let categoryId = file.categoryId;
    for (const rawLine of readTextFileIfExists(file.filePath).split(/\r?\n/u)) {
      const line = rawLine.replace(/^\uFEFF/u, "").trim();
      if (!line || line.startsWith(";")) {
        continue;
      }
      const categoryMatch = line.match(/HotstringGuard\.CanExpand\("([^"]+)"\)/u);
      if (categoryMatch) {
        categoryId = categoryMatch[1];
        continue;
      }
      if (/^#HotIf\b/u.test(line)) {
        categoryId = file.categoryId;
        continue;
      }
      if (!enabledCategories.has(categoryId)) {
        continue;
      }
      const hotstringMatch = line.match(/^:([^:]*):([^:]*)::(.*)$/u);
      if (!hotstringMatch || hotstringMatch[1].includes("?") || !hotstringMatch[2] || !hotstringMatch[3]) {
        continue;
      }
      addHotstringSuggestion(
        suggestions,
        {
          categoryId,
          options: hotstringMatch[1],
          abbr: hotstringMatch[2],
          replacement: hotstringMatch[3],
          rawReplacement: hotstringMatch[3],
        },
        true,
      );
    }
  }
}

function readEnabledHotstringSuggestions() {
  refreshHotstringCatalogRevision();
  const now = Date.now();
  if (cachedHotstringSuggestions && now - cachedHotstringSuggestionsAt < HOTSTRING_ABBREVIATION_CACHE_MS) {
    return cachedHotstringSuggestions;
  }
  const enabledCategories = readEnabledHotstringCategories();
  const suggestions = new Map();
  if (enabledCategories.size > 0) {
    const userHotstringDir = path.join(catalogConfig.getDataDir(), "hotstrings");
    const overriddenCategories = readUserHotstringOverrideCategories(userHotstringDir, enabledCategories);
    addHotstringCatalogFileSuggestions(
      path.join(catalogConfig.getRuntimeDir(), "hotstrings_catalog.txt"),
      enabledCategories,
      suggestions,
      overriddenCategories,
    );
    const bundledCatalogPath = catalogConfig.getBundledCatalogPath();
    if (bundledCatalogPath) {
      addHotstringCatalogFileSuggestions(bundledCatalogPath, enabledCategories, suggestions, overriddenCategories);
    }
    addUserHotstringFileSuggestions(userHotstringDir, enabledCategories, suggestions);
  }
  cachedHotstringSuggestions = suggestions;
  cachedHotstringSuggestionsAt = now;
  cachedHotstringAbbreviations = null;
  cachedHotstringAbbreviationsAt = 0;
  cachedHotstringTitleWords = null;
  cachedHotstringTitleWordsAt = 0;
  return cachedHotstringSuggestions;
}

function readEnabledHotstringAbbreviations() {
  refreshHotstringCatalogRevision();
  const now = Date.now();
  if (cachedHotstringAbbreviations && now - cachedHotstringAbbreviationsAt < HOTSTRING_ABBREVIATION_CACHE_MS) {
    return cachedHotstringAbbreviations;
  }
  const abbreviations = new Set(readEnabledHotstringSuggestions().keys());
  cachedHotstringAbbreviations = abbreviations;
  cachedHotstringAbbreviationsAt = now;
  return cachedHotstringAbbreviations;
}

function isTitleLikeHotstringWord(word) {
  const chars = Array.from(String(word || ""));
  if (!chars.length) {
    return false;
  }
  const value = chars[0];
  return /\p{L}/u.test(value) && value === value.toLocaleUpperCase();
}

function addHotstringTitleWords(result, replacement) {
  if (!result) {
    return;
  }
  const text = String(replacement || "");
  for (const match of text.matchAll(/[\p{L}]+(?:[’'`-][\p{L}]+)*/gu)) {
    const word = match[0];
    if (isTitleLikeHotstringWord(word)) {
      result.add(normalizeWord(word));
    }
  }
}

function createHotstringTitleWordSet(suggestions) {
  const result = new Set();
  const values =
    suggestions instanceof Map ? Array.from(suggestions.values()) : Array.isArray(suggestions) ? suggestions : [];
  for (const entry of values) {
    addHotstringTitleWords(result, entry && entry.replacement);
    addHotstringTitleWords(result, entry && entry.rawReplacement);
  }
  return result;
}

function readEnabledHotstringTitleWords() {
  refreshHotstringCatalogRevision();
  const now = Date.now();
  if (cachedHotstringTitleWords && now - cachedHotstringTitleWordsAt < HOTSTRING_ABBREVIATION_CACHE_MS) {
    return cachedHotstringTitleWords;
  }
  cachedHotstringTitleWords = createHotstringTitleWordSet(readEnabledHotstringSuggestions());
  cachedHotstringTitleWordsAt = now;
  return cachedHotstringTitleWords;
}

function isHotstringAbbreviation(currentWord, hotstringAbbreviations) {
  if (!currentWord || !hotstringAbbreviations) {
    return false;
  }
  const normalized = normalizeWord(currentWord);
  if (hotstringAbbreviations instanceof Set) {
    return hotstringAbbreviations.has(normalized);
  }
  if (Array.isArray(hotstringAbbreviations)) {
    return hotstringAbbreviations.some((abbr) => normalizeWord(abbr) === normalized);
  }
  return false;
}

module.exports = {
  BUILTIN_HOTSTRING_CATEGORY_IDS,
  HOTSTRING_ABBREVIATION_CACHE_MS,
  HOTSTRING_CATALOG_REVISION_FILE,
  configureHotstringCatalog,
  clearHotstringCatalogCache,
  readTextFileIfExists,
  readHotstringCatalogRevision,
  refreshHotstringCatalogRevision,
  parseIniSections,
  readArchivedHotstringCategories,
  createEnabledHotstringCategoriesFromSettings,
  readEnabledHotstringCategories,
  areHotstringsFeatureEnabled,
  readEnabledHotstringSuggestions,
  readEnabledHotstringAbbreviations,
  readEnabledHotstringTitleWords,
  createHotstringTitleWordSet,
  addHotstringTitleWords,
  isHotstringAbbreviation,
};
