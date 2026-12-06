const RUSSIAN_CASE_GOVERNMENT_SOURCE = "russianCaseGovernment";
const PREPOSITIONS_BY_CASE = [
  { name: "родительный", words: "без безо возле вне внутри вокруг вдоль для до из из-за из-под изо кроме мимо от ото после против ради среди" },
  { name: "дательный", words: "вопреки к ко наперекор согласно" },
  { name: "творительный", words: "над перед передо" },
];
// The index stores word class and the agreement mask before the three cases.
const PREPOSITION_CASES = new Map(PREPOSITIONS_BY_CASE.flatMap(({ name, words }, index) =>
  words.split(" ").map((word) => [word, { name, column: index + 2 }]),
));

function normalizedPreposition(word) {
  return word.toLowerCase().replace(/[‐‑]/gu, "-");
}

function isCaseGovernmentPreposition(word) {
  return PREPOSITION_CASES.has(normalizedPreposition(word));
}

function findRussianCaseGovernmentIssues(text, tokens, labelEnd, dictionary) {
  const issues = [];

  function nominalAfter(previous, token) {
    if (!token || !/^[а-яё]+$/u.test(token[0]) ||
        !/^[\t \u00a0\u202f]+$/u.test(text.slice(previous.index + previous[0].length, token.index))) {
      return null;
    }
    const info = dictionary.caseGovernmentForm(token[0]);
    return info && dictionary.hasWord(token[0]) ? { token, info } : null;
  }

  function addIssue(nominal, preposition, expected) {
    const [fragment] = nominal.token;
    let replacement = nominal.info[expected.column];
    if (replacement && !fragment.includes("ё")) replacement = replacement.replace(/ё/gu, "е");
    if (replacement && replacement !== fragment && dictionary.hasWord(replacement)) {
      issues.push({ fragment, offset: nominal.token.index, replacement, preposition, caseName: expected.name });
    }
  }

  for (let index = 0; index + 1 < tokens.length; index += 1) {
    const prepositionToken = tokens[index];
    const preposition = normalizedPreposition(prepositionToken[0]);
    const expected = PREPOSITION_CASES.get(preposition);
    if (!expected || prepositionToken.index < labelEnd) continue;
    const nominal = nominalAfter(prepositionToken, tokens[index + 1]);
    if (!nominal) continue;
    const [wordClass, agreement] = nominal.info;
    if (wordClass === "a") {
      const noun = nominalAfter(nominal.token, tokens[index + 2]);
      if (!noun || noun.info[0] !== "n" || !(noun.info[1] & agreement)) continue;
      addIssue(noun, preposition, expected);
    }
    addIssue(nominal, preposition, expected);
  }
  return issues;
}

module.exports = { RUSSIAN_CASE_GOVERNMENT_SOURCE, findRussianCaseGovernmentIssues, isCaseGovernmentPreposition };
