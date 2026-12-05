const { normalizeCompletionText, normalizeWord } = require("./text-normalize");
const {
  activeParticipantSuggestionNames,
  dictionarySuggestionNames,
  firstNaturalNameWord,
  startsWithUppercaseLetter,
  getCurrentWordPrefix,
} = require("./subtitle-autocomplete");

function findBestNameCompletionMatch(currentWord, candidates) {
  const normalizedCurrent = normalizeWord(currentWord);
  let bestDisplayName = "";
  let bestNormalizedLength = 0;

  for (const name of candidates) {
    const firstWord = firstNaturalNameWord(name);
    const normalizedName = normalizeWord(firstWord || name);
    if (!normalizedName.startsWith(normalizedCurrent) || normalizedName.length <= normalizedCurrent.length) {
      continue;
    }

    if (normalizedName.length > bestNormalizedLength) {
      bestNormalizedLength = normalizedName.length;
      bestDisplayName = firstWord || name;
    }
  }

  if (!bestDisplayName) {
    return null;
  }

  const insertText = normalizeCompletionText(`${bestDisplayName.slice(currentWord.length)} `);
  return {
    insertText,
    prefix: currentWord,
    completionText: `${currentWord}${insertText}`,
  };
}

function isSingleUppercaseNamePrefix(value) {
  const chars = Array.from(String(value || ""));
  return chars.length === 1 && startsWithUppercaseLetter(chars[0]);
}

function createParticipantNameCompletion(linePrefix, names, config, isHotstring = () => false) {
  const currentWord = getCurrentWordPrefix(linePrefix);
  const singleUppercase = isSingleUppercaseNamePrefix(currentWord);
  if (!singleUppercase && !/^\p{Lu}\p{Ll}+$/u.test(currentWord)) {
    return { insertText: "", prefix: "", completionText: "" };
  }

  const activeMatch = findBestNameCompletionMatch(currentWord, activeParticipantSuggestionNames(names));
  if (activeMatch && isHotstring(currentWord)) {
    return { ...activeMatch, overlapsHotstring: true };
  }
  if (singleUppercase) {
    const match = activeMatch || (config?.get?.("participantDictionaryAutocompleteEnabled", false)
      ? findBestNameCompletionMatch(currentWord, dictionarySuggestionNames(names)) : null);
    if (match) return match;
  }

  return { insertText: "", prefix: "", completionText: "" };
}

module.exports = {
  createParticipantNameCompletion,
  findBestNameCompletionMatch,
  isSingleUppercaseNamePrefix,
};
