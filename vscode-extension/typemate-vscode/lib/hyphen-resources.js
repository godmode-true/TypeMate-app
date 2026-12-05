const fs = require("fs");
const path = require("path");
const {
  DEFAULT_HYPHEN_SUFFIX_RULES,
  resolveHyphenSuffixRules,
} = require("./hyphen-logic");

const HYPHEN_RESOURCE_STAT_TTL_MS = 5000;

let resourcesConfig = {
  getRuntimeDir: () => "",
  getBundledResourcePath: (fileName) => path.join("", fileName),
  resourceStatTtlMs: HYPHEN_RESOURCE_STAT_TTL_MS,
};

let cachedHyphenEngine = null;
let cachedHyphenEnginePath = "";
let cachedHyphenEngineMtimeMs = -1;
let cachedHyphenEngineCheckedAtMs = 0;
let cachedHyphenSuffixRules = null;
let cachedHyphenSuffixRulesPath = "";
let cachedHyphenSuffixRulesMtimeMs = -1;
let cachedHyphenSuffixRulesCheckedAtMs = 0;
let cachedHyphenWords = null;
let cachedProtectedInstantPrefixes = new Set();
let cachedHyphenInstantWords = null;
let cachedHyphenInstantWordsPath = "";
let cachedHyphenInstantWordsMtimeMs = -1;
let cachedHyphenInstantWordsCheckedAtMs = 0;

function configureHyphenResources(config = {}) {
  resourcesConfig = { ...resourcesConfig, ...config };
}

function clearHyphenResourcesCache() {
  cachedHyphenEngine = null;
  cachedHyphenEnginePath = "";
  cachedHyphenEngineMtimeMs = -1;
  cachedHyphenEngineCheckedAtMs = 0;
  cachedHyphenSuffixRules = null;
  cachedHyphenSuffixRulesPath = "";
  cachedHyphenSuffixRulesMtimeMs = -1;
  cachedHyphenSuffixRulesCheckedAtMs = 0;
  cachedHyphenWords = null;
  cachedProtectedInstantPrefixes = new Set();
  cachedHyphenInstantWords = null;
  cachedHyphenInstantWordsPath = "";
  cachedHyphenInstantWordsMtimeMs = -1;
  cachedHyphenInstantWordsCheckedAtMs = 0;
}

function hyphenCacheIsFresh(checkedAtMs, nowMs = Date.now()) {
  const ttlMs = Number(resourcesConfig.resourceStatTtlMs);
  const effectiveTtl = Number.isFinite(ttlMs) ? Math.max(0, ttlMs) : HYPHEN_RESOURCE_STAT_TTL_MS;
  if (effectiveTtl <= 0) {
    return false;
  }
  return checkedAtMs > 0 && nowMs - checkedAtMs < effectiveTtl;
}

function readHyphenSuffixRulesFromDisk() {
  const nowMs = Date.now();
  if (cachedHyphenSuffixRules && hyphenCacheIsFresh(cachedHyphenSuffixRulesCheckedAtMs, nowMs)) {
    return cachedHyphenSuffixRules;
  }

  const candidates = [
    path.join(resourcesConfig.getRuntimeDir(), "hyphen_suffix_rules.json"),
    resourcesConfig.getBundledResourcePath("hyphen_suffix_rules.json"),
  ];
  for (const rulesPath of candidates) {
    try {
      const stat = fs.statSync(rulesPath);
      if (
        cachedHyphenSuffixRules &&
        cachedHyphenSuffixRulesPath === rulesPath &&
        cachedHyphenSuffixRulesMtimeMs === stat.mtimeMs
      ) {
        cachedHyphenSuffixRulesCheckedAtMs = nowMs;
        return cachedHyphenSuffixRules;
      }
      const content = fs.readFileSync(rulesPath, "utf8").replace(/^\uFEFF/, "");
      cachedHyphenSuffixRules = resolveHyphenSuffixRules(JSON.parse(content));
      cachedHyphenSuffixRulesPath = rulesPath;
      cachedHyphenSuffixRulesMtimeMs = stat.mtimeMs;
      cachedHyphenSuffixRulesCheckedAtMs = nowMs;
      return cachedHyphenSuffixRules;
    } catch {
      // Try the next candidate path.
    }
  }
  cachedHyphenSuffixRules = DEFAULT_HYPHEN_SUFFIX_RULES;
  cachedHyphenSuffixRulesPath = "";
  cachedHyphenSuffixRulesMtimeMs = -1;
  cachedHyphenSuffixRulesCheckedAtMs = nowMs;
  return cachedHyphenSuffixRules;
}

function readHyphenWordsFromDisk() {
  const nowMs = Date.now();
  if (cachedHyphenWords && hyphenCacheIsFresh(cachedHyphenEngineCheckedAtMs, nowMs)) {
    return cachedHyphenWords;
  }

  const candidates = [
    path.join(resourcesConfig.getRuntimeDir(), "hyphen_engine.json"),
    resourcesConfig.getBundledResourcePath("hyphen_engine.json"),
  ];
  for (const enginePath of candidates) {
    try {
      const stat = fs.statSync(enginePath);
      if (cachedHyphenEngine && cachedHyphenEnginePath === enginePath && cachedHyphenEngineMtimeMs === stat.mtimeMs) {
        cachedHyphenWords = cachedHyphenEngine.words || {};
        cachedHyphenEngineCheckedAtMs = nowMs;
        return cachedHyphenWords;
      }
      const content = fs.readFileSync(enginePath, "utf8").replace(/^\uFEFF/, "");
      const parsed = JSON.parse(content);
      cachedHyphenEngine = parsed;
      cachedHyphenEnginePath = enginePath;
      cachedHyphenEngineMtimeMs = stat.mtimeMs;
      cachedHyphenEngineCheckedAtMs = nowMs;
      cachedHyphenWords = parsed.words || {};
      cachedProtectedInstantPrefixes = new Set(parsed.protectedInstantPrefixes || []);
      return cachedHyphenWords;
    } catch {
      // Try the next candidate path.
    }
  }
  cachedHyphenWords = {};
  cachedProtectedInstantPrefixes = new Set();
  cachedHyphenEngineCheckedAtMs = nowMs;
  return cachedHyphenWords;
}

function readProtectedInstantHyphenPrefixes() {
  readHyphenWordsFromDisk();
  return cachedProtectedInstantPrefixes;
}

function readHyphenInstantWordsFromDisk() {
  const nowMs = Date.now();
  if (cachedHyphenInstantWords && hyphenCacheIsFresh(cachedHyphenInstantWordsCheckedAtMs, nowMs)) {
    return cachedHyphenInstantWords;
  }

  const candidates = [
    path.join(resourcesConfig.getRuntimeDir(), "hyphen_instant_words.tsv"),
    resourcesConfig.getBundledResourcePath("hyphen_instant_words.tsv"),
  ];
  for (const wordsPath of candidates) {
    try {
      const stat = fs.statSync(wordsPath);
      if (
        cachedHyphenInstantWords &&
        cachedHyphenInstantWordsPath === wordsPath &&
        cachedHyphenInstantWordsMtimeMs === stat.mtimeMs
      ) {
        cachedHyphenInstantWordsCheckedAtMs = nowMs;
        return cachedHyphenInstantWords;
      }
      const content = fs.readFileSync(wordsPath, "utf8").replace(/^\uFEFF/, "");
      const words = {};
      for (const rawLine of content.split(/\r?\n/u)) {
        const line = rawLine.trim();
        if (!line || line.startsWith("#")) {
          continue;
        }
        const tabPos = line.indexOf("\t");
        if (tabPos <= 0) {
          continue;
        }
        const trigger = line.slice(0, tabPos);
        const replacement = line.slice(tabPos + 1);
        if (trigger && replacement) {
          words[trigger] = replacement;
        }
      }
      cachedHyphenInstantWords = words;
      cachedHyphenInstantWordsPath = wordsPath;
      cachedHyphenInstantWordsMtimeMs = stat.mtimeMs;
      cachedHyphenInstantWordsCheckedAtMs = nowMs;
      return cachedHyphenInstantWords;
    } catch {
      // Try the next candidate path.
    }
  }
  cachedHyphenInstantWords = {};
  cachedHyphenInstantWordsCheckedAtMs = nowMs;
  return cachedHyphenInstantWords;
}

function readHyphenEngine() {
  return {
    suffixRules: readHyphenSuffixRulesFromDisk(),
    words: readHyphenWordsFromDisk(),
    instantWords: readHyphenInstantWordsFromDisk(),
  };
}

module.exports = {
  configureHyphenResources,
  clearHyphenResourcesCache,
  readHyphenSuffixRulesFromDisk,
  readHyphenWordsFromDisk,
  readHyphenInstantWordsFromDisk,
  readProtectedInstantHyphenPrefixes,
  readHyphenEngine,
};
