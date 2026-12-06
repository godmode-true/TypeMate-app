const { isCaseGovernmentPreposition } = require("./russian-case-government");

const RUSSIAN_AGREEMENT_SOURCE = "russianAgreement";
const GRAMMAR_WORD = /^(?:[А-ЯЁ]?[а-яё]+|[А-ЯЁ])$/u;
const LOWERCASE_WORD = /^[а-яё]+$/u;
const WORD_GAP = /^[\t \u00a0\u202f]+$/u;
const QUOTED_TEXT = /«[^»]*»|„[^“]*“|“[^”]*”|"[^"]*"/gu;

function adjacentWords(text, first, second) {
  return WORD_GAP.test(text.slice(first.index + first[0].length, second.index));
}

function adjectiveReplacement(head, modifier) {
  if (!head || !modifier) return "";
  const [shape, cases] = head;
  const [possibleShapes, tables] = modifier;
  if (possibleShapes & (1 << shape)) return "";
  const forms = cases.map((slot) => tables[slot]).filter(Boolean).map((table) => table[shape]);
  return forms[0] && forms.every((form) => form === forms[0]) ? forms[0] : "";
}

function verbReplacement(subject, verb) {
  if (!subject || !verb) return "";
  const [number, person, gender] = subject;
  const [past, forms] = verb;
  const shape = past ? (number === "plur" ? number : gender) : number + person;
  return forms[shape] || "";
}

function findRussianAgreementIssues(text, tokens, labelEnd, dictionary) {
  const issues = [];
  const quoted = [...text.matchAll(QUOTED_TEXT)];

  function addIssue(word, relatedWord, candidate, details) {
    const [fragment] = word;
    let replacement = fragment.includes("ё") ? candidate : candidate.replace(/ё/gu, "е");
    if (/^[А-ЯЁ]/u.test(fragment)) replacement = replacement[0].toUpperCase() + replacement.slice(1);
    if (replacement !== fragment && dictionary.hasWord(fragment) && dictionary.hasWord(relatedWord) && dictionary.hasWord(replacement)) {
      issues.push({ fragment, offset: word.index, replacement, relatedWord, details, source: RUSSIAN_AGREEMENT_SOURCE });
    }
  }

  for (let index = 0; index + 1 < tokens.length; index += 1) {
    const first = tokens[index];
    const second = tokens[index + 1];
    if (first.index < labelEnd || !GRAMMAR_WORD.test(first[0]) || !GRAMMAR_WORD.test(second[0]) ||
        !adjacentWords(text, first, second)) continue;
    if (quoted.some((match) => first.index > match.index && second.index < match.index + match[0].length)) continue;

    const previous = tokens[index - 1];
    const precedingWord = previous && previous.index >= labelEnd && adjacentWords(text, previous, first) ? previous[0] : "";
    const subject = dictionary.agreementForm("subjects", first[0]);
    if (subject && LOWERCASE_WORD.test(second[0])) {
      if (precedingWord && dictionary.agreementForm("verbs", precedingWord)) continue;
      const replacement = verbReplacement(subject, dictionary.agreementForm("verbs", second[0]));
      if (replacement) addIssue(second, first[0], replacement, `Согласуйте глагол с местоимением «${first[0]}».`);
      continue;
    }

    if (!LOWERCASE_WORD.test(second[0])) continue;
    const modifier = dictionary.agreementForm("adjectives", first[0]);
    if (!modifier) continue;
    // A preceding nominal can own the modifier. Leave case-governed phrases
    // to the rules that know the required case.
    if (precedingWord && (dictionary.caseGovernmentForm(precedingWord) ||
        dictionary.agreementForm("prepositions", precedingWord) || isCaseGovernmentPreposition(precedingWord))) continue;
    const replacement = adjectiveReplacement(dictionary.agreementForm("nouns", second[0]), modifier);
    if (replacement) addIssue(first, second[0], replacement, `Согласуйте прилагательное с существительным «${second[0]}».`);
  }
  return issues;
}

module.exports = { RUSSIAN_AGREEMENT_SOURCE, findRussianAgreementIssues };
