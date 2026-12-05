const { normalizeWord } = require("./text-normalize");

const continuationIndexCache = new WeakMap();
const suffixIndexCache = new WeakMap();

const DEFAULT_HYPHEN_SUFFIX_RULES = [
  {
    affix: "либо",
    shortcuts: ["л"],
    forms: [
      "где",
      "докуда",
      "зачем",
      "как",
      "какой",
      "какого",
      "какому",
      "каким",
      "каком",
      "какая",
      "какую",
      "какое",
      "какие",
      "каких",
      "какими",
      "когда",
      "который",
      "которого",
      "которому",
      "которым",
      "котором",
      "которая",
      "которой",
      "которую",
      "которое",
      "которые",
      "которых",
      "которыми",
      "кто",
      "кого",
      "кому",
      "кем",
      "ком",
      "куда",
      "откуда",
      "отчего",
      "почему",
      "сколько",
      "скольких",
      "скольким",
      "сколькими",
      "чей",
      "чьего",
      "чьему",
      "чьим",
      "чья",
      "чьей",
      "чью",
      "чье",
      "чьи",
      "чьих",
      "чьими",
      "что",
      "чего",
      "чему",
      "чем",
    ],
  },
  {
    affix: "нибудь",
    shortcuts: ["н"],
    forms: [
      "где",
      "докуда",
      "зачем",
      "как",
      "какой",
      "какого",
      "какому",
      "каким",
      "каком",
      "какая",
      "какую",
      "какое",
      "какие",
      "каких",
      "какими",
      "когда",
      "кто",
      "кого",
      "кому",
      "кем",
      "ком",
      "куда",
      "откуда",
      "отчего",
      "почему",
      "сколько",
      "скольких",
      "скольким",
      "сколькими",
      "чей",
      "чьего",
      "чьему",
      "чьим",
      "чья",
      "чьей",
      "чью",
      "чье",
      "чьи",
      "чьих",
      "чьими",
      "что",
      "чего",
      "чему",
      "чем",
    ],
  },
  {
    affix: "таки",
    shortcuts: ["т"],
    forms: ["все", "довольно", "наконец", "опять", "прямо"],
  },
];

function hyphenRuleShortcuts(rule) {
  if (Array.isArray(rule?.shortcuts) && rule.shortcuts.length > 0) {
    return rule.shortcuts;
  }

  if (rule?.shortcut) {
    return [rule.shortcut];
  }

  return [];
}

function suffixRulesLookValid(rules) {
  const forms = rules?.[0]?.forms;
  return Array.isArray(forms) && forms.includes("где");
}

function resolveHyphenSuffixRules(rules) {
  return suffixRulesLookValid(rules) ? rules : DEFAULT_HYPHEN_SUFFIX_RULES;
}

function getTrailingHyphenTypingToken(text) {
  const match = /[\p{L}\p{N}_-]+$/u.exec(String(text || ""));
  return match ? match[0] : "";
}

function isCasedLetter(char) {
  const value = String(char || "");
  return /^\p{L}$/u.test(value) && value.toLocaleLowerCase() !== value.toLocaleUpperCase();
}

function isUppercaseLetter(char) {
  const value = String(char || "");
  return isCasedLetter(value) && value === value.toLocaleUpperCase();
}

function applyTypedWordInitialCase(word, replacement) {
  const typedFirst = Array.from(String(word || ""))[0] || "";
  const replacementFirst = Array.from(String(replacement || ""))[0] || "";
  if (!isUppercaseLetter(typedFirst) || !isCasedLetter(replacementFirst)) {
    return replacement;
  }

  const upperFirst = replacementFirst.toLocaleUpperCase("ru-RU");
  if (Array.from(upperFirst).length !== 1) {
    return replacement;
  }

  return `${upperFirst}${String(replacement || "").slice(replacementFirst.length)}`;
}

function buildContinuationIndex(words) {
  const index = new Map();
  for (const [word, replacement] of Object.entries(words || {})) {
    const key = normalizeWord(word);
    if (!key) {
      continue;
    }
    for (let prefixLength = 1; prefixLength < key.length; prefixLength += 1) {
      const prefix = key.slice(0, prefixLength);
      const entries = index.get(prefix) || [];
      entries.push({ key, replacement: String(replacement || "") });
      index.set(prefix, entries);
    }
  }
  return index;
}

function continuationEntriesForPrefix(words, prefix) {
  if (!words || typeof words !== "object") {
    return [];
  }
  const normalizedPrefix = normalizeWord(prefix);
  if (!normalizedPrefix) {
    return [];
  }

  let index = continuationIndexCache.get(words);
  if (!index) {
    index = buildContinuationIndex(words);
    continuationIndexCache.set(words, index);
  }
  return index.get(normalizedPrefix) || [];
}

function hyphenSuffixIndex(suffixRules) {
  const rules = resolveHyphenSuffixRules(suffixRules);
  const cached = suffixIndexCache.get(rules);
  if (cached) {
    return cached;
  }

  const full = new Map();
  const compact = new Map();
  const afterDash = new Map();
  function add(index, trigger, replacement, eraseLength) {
    const key = normalizeWord(trigger);
    if (trigger.length > (index.get(key)?.trigger.length ?? 0)) {
      index.set(key, { trigger, replacement, eraseLength });
    }
  }
  for (const rule of rules) {
    const affix = String(rule?.affix || "");
    if (!affix) {
      continue;
    }
    for (const form of rule.forms || []) {
      const replacement = `${form}-${affix}`;
      add(full, `${form}${affix}`, replacement);
    }
    for (const shortcut of hyphenRuleShortcuts(rule)) {
      for (const form of rule.forms || []) {
        add(afterDash, `${form}-${shortcut}`, affix, shortcut.length);
        if (form && affix !== "таки") {
          add(compact, `${form}${shortcut}`, `${form}-${affix}`);
        }
      }
    }
  }
  const index = { full, compact, afterDash };
  suffixIndexCache.set(rules, index);
  return index;
}

function findHyphenFullSuffixMatch(word, suffixRules) {
  return hyphenSuffixIndex(suffixRules).full.get(normalizeWord(word)) || null;
}

function hasLongerSameReplacementSuffixContinuation(word, replacement, suffixRules) {
  const value = normalizeWord(word);
  const target = normalizeWord(replacement);
  if (!value || !target) {
    return false;
  }

  for (const rule of resolveHyphenSuffixRules(suffixRules)) {
    const affix = String(rule?.affix || "");
    if (!affix) {
      continue;
    }
    for (const form of rule.forms || []) {
      const trigger = normalizeWord(`${form}${affix}`);
      const fullReplacement = normalizeWord(`${form}-${affix}`);
      if (trigger !== value && trigger.startsWith(value) && fullReplacement === target) {
        return true;
      }
    }
  }

  return false;
}

function instantHyphenFullSuffixMatch(buffer, suffixRules) {
  const word = getTrailingHyphenTypingToken(buffer);
  const match = findHyphenFullSuffixMatch(word, suffixRules);
  if (!match) {
    return null;
  }

  return {
    eraseLength: word.length,
    replacement: applyTypedWordInitialCase(word, match.replacement),
  };
}

function instantHyphenSuffixMatch(buffer, suffixRules, wordContinuations = null) {
  const word = getTrailingHyphenTypingToken(buffer);
  if (!word) {
    return null;
  }

  const match = hyphenSuffixIndex(suffixRules).compact.get(normalizeWord(word));
  if (!match) {
    return null;
  }

  const { replacement } = match;
  if (
    hasLongerSameReplacementSuffixContinuation(word, replacement, suffixRules) ||
    hasLongerSameReplacementContinuation(word, replacement, wordContinuations)
  ) {
    return null;
  }
  return {
    eraseLength: word.length,
    replacement: applyTypedWordInitialCase(word, replacement),
  };
}

function instantHyphenAfterDashMatch(buffer, suffixRules) {
  const word = getTrailingHyphenTypingToken(buffer);
  const match = word.includes("-") ? hyphenSuffixIndex(suffixRules).afterDash.get(normalizeWord(word)) : null;
  return match ? { eraseLength: match.eraseLength, replacement: match.replacement } : null;
}

function hasBlockingSameReplacementExtension(word, replacement, words) {
  const value = normalizeWord(word);
  const target = normalizeWord(replacement);
  if (!value || !target || !words) {
    return false;
  }

  const lastChar = value.slice(-1);
  for (const { key: otherKey, replacement: otherReplacement } of continuationEntriesForPrefix(words, value)) {
    if (otherKey === value || !otherKey.startsWith(value) || normalizeWord(otherReplacement) !== target) {
      continue;
    }

    const extensionLength = otherKey.length - value.length;
    if (extensionLength === 1) {
      const addedChar = otherKey.slice(value.length, value.length + 1);
      if (addedChar !== lastChar) {
        return true;
      }
      continue;
    }

    if (extensionLength > 1) {
      return true;
    }
  }

  return false;
}

function instantSafeWordMatch(buffer, instantWords, wordContinuations, suffixRules = null) {
  const text = String(buffer || "");
  if (!text || !instantWords) {
    return null;
  }

  const match = /[\p{L}\p{N}_]+$/u.exec(text);
  if (!match) {
    return null;
  }

  const word = match[0];
  const lookupWord = normalizeWord(word);
  if (!Object.prototype.hasOwnProperty.call(instantWords, lookupWord)) {
    return null;
  }

  const replacement = String(instantWords[lookupWord] || "");
  if (!replacement || replacement === word) {
    return null;
  }
  if (suffixRules && hasLongerSameReplacementSuffixContinuation(word, replacement, suffixRules)) {
    return null;
  }

  const continuations = wordContinuations || {};
  const nextO = `${lookupWord}\u043E`;
  if (
    Object.prototype.hasOwnProperty.call(continuations, nextO) &&
    normalizeWord(continuations[nextO]) === normalizeWord(replacement)
  ) {
    return null;
  }

  if (hasBlockingSameReplacementExtension(word, replacement, continuations)) {
    return null;
  }

  return {
    eraseLength: word.length,
    replacement: applyTypedWordInitialCase(word, replacement),
  };
}

function hasLongerSameReplacementContinuation(word, replacement, words) {
  const value = normalizeWord(word);
  const target = normalizeWord(replacement);
  if (!value || !target || !words) {
    return false;
  }

  for (const { key: otherKey, replacement: otherReplacement } of continuationEntriesForPrefix(words, value)) {
    if (otherKey === value || !otherKey.startsWith(value)) {
      continue;
    }
    if (normalizeWord(otherReplacement) === target) {
      return true;
    }
  }
  return false;
}

function instantHyphenTypingMatch(buffer, suffixRules, instantWords, wordContinuations) {
  return (
    instantHyphenAfterDashMatch(buffer, suffixRules) ||
    instantHyphenFullSuffixMatch(buffer, suffixRules) ||
    instantHyphenSuffixMatch(buffer, suffixRules, wordContinuations) ||
    instantSafeWordMatch(buffer, instantWords, wordContinuations, suffixRules)
  );
}

function hyphenFullSuffixReplacement(word, suffixRules) {
  const match = findHyphenFullSuffixMatch(word, suffixRules);
  return match ? applyTypedWordInitialCase(word, match.replacement) : "";
}

function hyphenWordReplacement(word, words) {
  const value = String(word || "");
  if (!value || !words) {
    return "";
  }

  const lookupWord = normalizeWord(value);
  if (!Object.prototype.hasOwnProperty.call(words, lookupWord)) {
    return "";
  }

  return applyTypedWordInitialCase(value, String(words[lookupWord] || ""));
}

module.exports = {
  DEFAULT_HYPHEN_SUFFIX_RULES,
  hyphenRuleShortcuts,
  suffixRulesLookValid,
  resolveHyphenSuffixRules,
  getTrailingHyphenTypingToken,
  instantHyphenSuffixMatch,
  instantHyphenFullSuffixMatch,
  instantHyphenAfterDashMatch,
  hasBlockingSameReplacementExtension,
  hasLongerSameReplacementContinuation,
  hasLongerSameReplacementSuffixContinuation,
  applyTypedWordInitialCase,
  instantSafeWordMatch,
  instantHyphenTypingMatch,
  hyphenFullSuffixReplacement,
  hyphenWordReplacement,
};
