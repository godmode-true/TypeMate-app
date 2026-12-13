const vscode = require("vscode");
const {
  PROBLEM_KIND_REPEATED_WORD,
  comparePositions,
  positionsEqual,
  documentLineText,
} = require("./problem-shared");

const REPEATED_WORD_PROBLEM_COLOR = "rgba(255, 64, 64, 0.95)";
const REPEATED_WORD_PROBLEM_BACKGROUND_COLOR = "rgba(255, 64, 64, 0.14)";
const REPEATED_WORD_DEFAULT_IGNORE_PAIRS = [
  "ха ха",
  "хе хе",
  "хи хи",
  "ha ha",
  "he he",
  "ho ho",
  "bye bye",
  "night night",
  "bora bora",
  "duran duran",
  "mahi mahi",
  "walla walla",
];

function createRepeatedWordFixPlan(document, problem) {
  if (!document || !problem || problem.kind !== PROBLEM_KIND_REPEATED_WORD) {
    return null;
  }

  const start = problem.start || {};
  const end = problem.end || {};
  const startLine = Number(start.line);
  const startCharacter = Number(start.character);
  const endLine = Number(end.line);
  const endCharacter = Number(end.character);
  if (
    !Number.isInteger(startLine) ||
    !Number.isInteger(startCharacter) ||
    !Number.isInteger(endLine) ||
    !Number.isInteger(endCharacter)
  ) {
    return null;
  }

  if (startCharacter === 0 && startLine > 0) {
    return {
      start: { line: startLine - 1, character: documentLineText(document, startLine - 1).length },
      end: { line: endLine, character: endCharacter },
      replacement: "",
    };
  }

  if (startLine === endLine) {
    const lineText = documentLineText(document, startLine);
    let deleteStartCharacter = startCharacter;
    while (deleteStartCharacter > 0 && /\s/u.test(lineText[deleteStartCharacter - 1] || "")) {
      deleteStartCharacter -= 1;
    }

    if (deleteStartCharacter === startCharacter) {
      let deleteEndCharacter = endCharacter;
      while (deleteEndCharacter < lineText.length && /\s/u.test(lineText[deleteEndCharacter] || "")) {
        deleteEndCharacter += 1;
      }
      return {
        start: { line: startLine, character: startCharacter },
        end: { line: endLine, character: deleteEndCharacter },
        replacement: "",
      };
    }

    return {
      start: { line: startLine, character: deleteStartCharacter },
      end: { line: endLine, character: endCharacter },
      replacement: "",
    };
  }

  return {
    start: { line: startLine, character: startCharacter },
    end: { line: endLine, character: endCharacter },
    replacement: "",
  };
}

function createRepeatedWordRange(match) {
  return new vscode.Range(
    new vscode.Position(match.start.line, match.start.character),
    new vscode.Position(match.end.line, match.end.character),
  );
}

function createRepeatedWordHoverMessage(match) {
  return createProblemHoverMessage({
    title: "Возможный повтор слов",
    fragment: createRepeatedWordPairText(match),
  });
}

function createRepeatedWordHoverDetails(match) {
  return createRepeatedWordHoverMessage(match);
}

function createRepeatedWordPairText(match) {
  const previousWord = String((match && match.previousWord) || "");
  const word = String((match && match.word) || "");
  return `${previousWord} ${word}`;
}

function createProblemHoverMessage(problem) {
  const fragment = String((problem && problem.fragment) || "").trim();
  if (fragment) {
    return `«${fragment}»: ${String((problem && problem.title) || "")}.`;
  }

  return `${String((problem && problem.title) || "")}.`;
}

function findRepeatedWordRanges(document, options = {}) {
  if (!document || typeof document.lineCount !== "number") {
    return [];
  }

  const ignorePairs =
    options.ignorePairs instanceof Set ? options.ignorePairs : createRepeatedWordIgnoreSet(options.ignorePairs || []);
  const result = [];
  let previousToken = null;

  for (let line = 0; line < document.lineCount; line += 1) {
    // A repeat can cross any number of blank lines. Only a word followed
    // entirely by whitespace can affect the first match on the next line.
    const incoming = previousToken?.word;
    const cached = options.lineCache?.[line];
    if (cached?.repeats && cached.incoming === incoming) {
      for (const match of cached.repeats) result.push(match);
      previousToken = cached.outgoing;
      continue;
    }
    const first = result.length;
    const lineText = cached?.text ?? String(document.lineAt(line).text || "");
    let separator = line ? "\n" : "";
    const tokenPattern = /[\p{L}]+(?:[’'`-][\p{L}]+)*/gu;
    let cursor = 0;
    let match;

    while ((match = tokenPattern.exec(lineText)) !== null) {
      const word = match[0];
      const startCharacter = match.index;
      const endCharacter = startCharacter + word.length;
      const normalized = normalizeRepeatedWord(word);

      separator += lineText.slice(cursor, startCharacter);
      if (
        previousToken &&
        normalized === previousToken.normalized &&
        isRepeatedWordSeparator(separator) &&
        !ignorePairs.has(`${previousToken.normalized} ${normalized}`) &&
        !shouldIgnoreRepeatedWordDueToCasing(previousToken.word, word)
      ) {
        result.push({
          start: {
            line,
            character: startCharacter,
          },
          end: {
            line,
            character: endCharacter,
          },
          word,
          previousWord: previousToken.word,
        });
      }

      previousToken = {
        word,
        normalized,
      };
      separator = "";
      cursor = endCharacter;
    }

    if (lineText.slice(cursor).trim()) previousToken = null;
    if (cached) {
      cached.incoming = incoming;
      cached.outgoing = previousToken;
      cached.repeats = result.slice(first);
    }
  }

  return result;
}

function findRepeatedWordMatchAtPosition(document, position, options = {}) {
  const matches = findRepeatedWordRanges(document, options);
  return matches.find((match) => positionIsInsideRepeatedWordMatch(position, match)) || null;
}

function findRepeatedWordMatchForRange(document, range, options = {}) {
  const matches = findRepeatedWordRanges(document, options);
  return matches.find((match) => repeatedWordMatchIntersectsRange(match, range)) || null;
}

function repeatedWordMatchIntersectsRange(match, range) {
  if (!range || !match || !match.start || !match.end) {
    return false;
  }

  const start = range.start || range;
  const end = range.end || start;
  if (positionsEqual(start, end)) {
    return positionIsInsideRepeatedWordMatch(start, match);
  }

  return comparePositions(start, match.end) < 0 && comparePositions(end, match.start) > 0;
}

function positionIsInsideRepeatedWordMatch(position, match) {
  if (!position || !match || !match.start || !match.end) {
    return false;
  }

  if (position.line < match.start.line || position.line > match.end.line) {
    return false;
  }
  if (position.line === match.start.line && position.character < match.start.character) {
    return false;
  }
  if (position.line === match.end.line && position.character >= match.end.character) {
    return false;
  }
  return true;
}

function createRepeatedWordIgnoreSet(configuredPairs = []) {
  const result = new Set();
  [...REPEATED_WORD_DEFAULT_IGNORE_PAIRS, ...normalizeConfiguredRepeatedWordPairs(configuredPairs)].forEach((pair) => {
    const key = normalizeRepeatedWordPair(pair);
    if (key) {
      result.add(key);
    }
  });
  return result;
}

function normalizeConfiguredRepeatedWordPairs(value) {
  return Array.isArray(value) ? value : [];
}

function normalizeRepeatedWordPair(pair) {
  const words = String(pair || "").match(/[\p{L}]+(?:[’'`-][\p{L}]+)*/gu) || [];
  if (words.length === 1) {
    const word = normalizeRepeatedWord(words[0]);
    return `${word} ${word}`;
  }
  if (words.length >= 2) {
    return `${normalizeRepeatedWord(words[0])} ${normalizeRepeatedWord(words[1])}`;
  }
  return "";
}

function normalizeRepeatedWord(word) {
  return String(word || "")
    .normalize("NFC")
    .toLocaleLowerCase()
    .replace(/[’`]/g, "'");
}

function startsWithUppercaseLetter(word) {
  const match = String(word || "")
    .normalize("NFC")
    .match(/^\p{L}/u);
  if (!match) {
    return false;
  }

  const letter = match[0];
  return letter !== letter.toLocaleLowerCase();
}

function isAllLowercaseWord(word) {
  const text = String(word || "").normalize("NFC");
  if (!text) {
    return false;
  }

  return text === text.toLocaleLowerCase();
}

function shouldIgnoreRepeatedWordDueToCasing(previousWord, word) {
  if (!previousWord || !word) {
    return false;
  }

  if (normalizeRepeatedWord(previousWord) !== normalizeRepeatedWord(word)) {
    return false;
  }

  if (isAllLowercaseWord(previousWord) && startsWithUppercaseLetter(word)) {
    return true;
  }

  if (startsWithUppercaseLetter(previousWord) && startsWithUppercaseLetter(word)) {
    return true;
  }

  return false;
}

function isRepeatedWordSeparator(value) {
  return /^[\s\u00A0]+$/u.test(String(value || ""));
}

module.exports = {
  REPEATED_WORD_PROBLEM_COLOR,
  REPEATED_WORD_PROBLEM_BACKGROUND_COLOR,
  REPEATED_WORD_DEFAULT_IGNORE_PAIRS,
  createRepeatedWordFixPlan,
  createRepeatedWordRange,
  createRepeatedWordHoverDetails,
  createRepeatedWordHoverMessage,
  createRepeatedWordPairText,
  createRepeatedWordIgnoreSet,
  findRepeatedWordRanges,
  findRepeatedWordMatchAtPosition,
  findRepeatedWordMatchForRange,
  shouldIgnoreRepeatedWordDueToCasing,
  startsWithUppercaseLetter,
  isAllLowercaseWord,
  normalizeRepeatedWord,
};
