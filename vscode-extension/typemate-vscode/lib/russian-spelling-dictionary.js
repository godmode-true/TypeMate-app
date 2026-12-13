const fs = require("node:fs/promises");
const path = require("node:path");
const { gunzipSync } = require("node:zlib");

const RUSSIAN_LETTERS = "абвгдеёжзийклмнопрстуфхцчшщъыьэюя";
const RUSSIAN_TRIE_ALPHABET = RUSSIAN_LETTERS + RUSSIAN_LETTERS.toUpperCase() + "-";
const alphabetIndices = new Map([...RUSSIAN_TRIE_ALPHABET].map((letter, index) => [letter, index]));
const lowercaseAlphabet = RUSSIAN_TRIE_ALPHABET.toLowerCase();
const MAX_SPELLING_DISTANCE = 2;
const commonShortWords = [
  "вам", "вас", "вот", "все", "где", "для", "как", "кому", "кто", "куда", "нам", "нас", "она", "они",
  "при", "про", "так", "там", "того", "тому", "тут", "уже", "эта", "эти", "этим", "этих", "это", "этой", "этом", "этот", "эту",
];
const possibleShortWordTypos = new Set();
for (const word of commonShortWords) {
  for (let index = 0; index + 1 < word.length; index += 1) {
    if (word[index] !== word[index + 1]) {
      possibleShortWordTypos.add(swapLetters(word, index, index + 1));
    }
  }
}
const headerSize = 20;
const placeFiles = [
  "typemate-kz-names.txt",
  "typemate-kg-names.txt",
  "typemate-uz-names.txt",
  "kazakhstan-kato-names.txt",
  "kazakhstan-geonames-names.txt",
  "kyrgyzstan-geonames-names.txt",
  "uzbekistan-geonames-names.txt",
  "almaty-osm-names.txt",
];
let dictionaryLoad;
let loadedDictionary;

function swapLetters(word, left, right) {
  return word.slice(0, left) + word[right] + word.slice(left + 1, right) + word[left] + word.slice(right + 1);
}

function readIndexedDictionary(bytes) {
  if (bytes.length < headerSize || bytes.toString("ascii", 0, 4) !== "TMR1") {
    throw new Error("Invalid TypeMate Russian dictionary header");
  }
  const nodes = bytes.readUInt32LE(4);
  const edges = bytes.readUInt32LE(8);
  const exactRoot = bytes.readUInt32LE(12);
  const normalizedRoot = bytes.readUInt32LE(16);
  const edgeTableOffset = headerSize + 4 * (nodes + 1);
  if (exactRoot >= nodes || normalizedRoot >= nodes || bytes.length !== edgeTableOffset + 4 * edges ||
      bytes.readUInt32LE(edgeTableOffset - 4) !== edges) {
    throw new Error("Invalid TypeMate Russian dictionary size");
  }

  function exactWord(word, root) {
    let node = root;
    let nodeValue = bytes.readUInt32LE(headerSize + 4 * node);
    for (const letter of word) {
      const index = alphabetIndices.get(letter);
      if (index === undefined) {
        return false;
      }
      let first = nodeValue & 0x7fffffff;
      let last = (bytes.readUInt32LE(headerSize + 4 * (node + 1)) & 0x7fffffff) - 1;
      node = -1;
      while (first <= last) {
        const middle = (first + last) >>> 1;
        const edge = bytes.readUInt32LE(edgeTableOffset + 4 * middle);
        const symbol = edge & 0xff;
        if (symbol === index) {
          node = edge >>> 8;
          break;
        }
        if (symbol < index) {
          first = middle + 1;
        } else {
          last = middle - 1;
        }
      }
      if (node < 0) {
        return false;
      }
      nodeValue = bytes.readUInt32LE(headerSize + 4 * node);
    }
    return (nodeValue & 0x80000000) !== 0;
  }

  function forEachTwoEditWord(word, accept) {
    const maxLength = word.length + MAX_SPELLING_DISTANCE;
    const rows = Array.from({ length: maxLength + 1 }, () => new Uint8Array(word.length + 1));
    for (let column = 0; column <= word.length; column += 1) {
      rows[0][column] = column;
    }

    function visit(node, prefix) {
      const depth = prefix.length;
      const previous = rows[depth];
      const value = bytes.readUInt32LE(headerSize + 4 * node);
      if ((value & 0x80000000) !== 0 && previous[word.length] === MAX_SPELLING_DISTANCE) {
        accept(prefix);
      }
      if (depth === maxLength) {
        return;
      }

      const current = rows[depth + 1];
      const end = bytes.readUInt32LE(headerSize + 4 * (node + 1)) & 0x7fffffff;
      const lastLetter = prefix[depth - 1];
      for (let index = value & 0x7fffffff; index < end; index += 1) {
        const edge = bytes.readUInt32LE(edgeTableOffset + 4 * index);
        const letter = lowercaseAlphabet[edge & 0xff];
        if (!letter || letter === "-") {
          continue;
        }
        current[0] = depth + 1;
        let minimum = current[0];
        for (let column = 1; column <= word.length; column += 1) {
          let distance = Math.min(
            previous[column] + 1,
            current[column - 1] + 1,
            previous[column - 1] + (letter === word[column - 1] ? 0 : 1),
          );
          if (depth > 0 && column > 1 && lastLetter === word[column - 1] && letter === word[column - 2]) {
            distance = Math.min(distance, rows[depth - 1][column - 2] + 1);
          }
          current[column] = distance;
          minimum = Math.min(minimum, distance);
        }
        // Once every alignment of this prefix costs too much, its descendants
        // cannot turn it into a nearby word.
        if (minimum <= MAX_SPELLING_DISTANCE) {
          visit(edge >>> 8, prefix + letter);
        }
      }
    }

    visit(exactRoot, "");
  }

  return {
    exact: (word) => exactWord(word, exactRoot),
    normalized: (word) => exactWord(word, normalizedRoot),
    forEachTwoEditWord,
  };
}

function readWordList(bytes, words = new Set()) {
  for (const line of bytes.toString("utf8").split(/\r?\n/u)) {
    for (const word of line.split("#", 1)[0].trim().split(/\s+/u)) {
      if (word) {
        const lower = word.toLowerCase();
        words.add(lower);
        if (lower.includes("ё")) {
          words.add(lower.replace(/ё/gu, "е"));
        }
      }
    }
  }
  return words;
}

function readWordSpacing(bytes) {
  const data = JSON.parse(gunzipSync(bytes).toString("utf8"));
  if (data.version !== 1 || typeof data.qualitativeAdjectives !== "string" || !data.splits) {
    throw new Error("Invalid TypeMate Russian word spacing index");
  }
  return {
    qualitativeAdjectives: new Set(data.qualitativeAdjectives.split(" ")),
    splitOffsets: data.splits,
    frequencies: data.frequencies,
  };
}

function spellingKey(word) {
  return word.toLowerCase().replace(/ё/gu, "е");
}

function readCaseGovernment(bytes) {
  const data = JSON.parse(gunzipSync(bytes).toString("utf8"));
  if (data.version !== 1 || !data.entries) {
    throw new Error("Invalid TypeMate Russian case index");
  }
  return data.entries;
}

function readAgreement(bytes) {
  const data = JSON.parse(gunzipSync(bytes).toString("utf8"));
  if (data.version !== 1 || !data.nouns || !data.adjectives || !data.subjects || !data.verbs || !data.prepositions) {
    throw new Error("Invalid TypeMate Russian agreement index");
  }
  return data;
}

function createDictionary(cspell, russpell, transcriptWords, placeNames, spacing, inflectedForms, caseGovernment, agreement) {
  const words = new Map();
  function hasCSpellWord(word, lower = word.toLowerCase()) {
    return (word !== lower && cspell.exact(word)) || cspell.exact(lower) ||
      cspell.exact(lower[0].toUpperCase() + lower.slice(1)) ||
      // Omitted dots are common. Explicit ё must be attested in that position.
      (!lower.includes("ё") && cspell.normalized(lower));
  }

  function hasBaseWord(word, lower = word.toLowerCase()) {
    // RusSpell contains forms such as «эот». A lone supplemental entry does
    // not confirm a common transposition, except when written as an acronym.
    const checkSupplement = !possibleShortWordTypos.has(lower) || word === word.toUpperCase();
    return transcriptWords?.has(lower) || (checkSupplement && (russpell?.exact(lower) ||
      (lower.includes("е") && !lower.includes("ё") && russpell?.normalized(lower)))) || hasCSpellWord(word, lower);
  }

  function hasWord(word) {
    if (!word) {
      return false;
    }
    if (words.has(word)) {
      return words.get(word);
    }
    const lower = word.toLowerCase();
    const exists = inflectedForms?.has(lower) || hasBaseWord(word, lower);
    if (words.size >= 12000) {
      words.delete(words.keys().next().value);
    }
    words.set(word, exists);
    return exists;
  }

  // Gazetteers may contain uncommon proper names that resemble misspellings.
  // Recognize them in text with name casing without using them as replacements.
  function hasPlaceName(word) {
    if (!/(?:^|-)[А-ЯЁ]/u.test(word)) {
      return false;
    }
    return placeNames.has(word.toLowerCase());
  }

  function hasPossibleNegatedAdjective(word) {
    if (!spacing || !/^не/iu.test(word)) {
      return false;
    }
    const lower = spellingKey(word);
    return spacing.qualitativeAdjectives.has(lower.slice(2));
  }

  function suggestWordSplit(word) {
    const key = spellingKey(word);
    const offset = spacing?.splitOffsets[key];
    if (!Number.isInteger(offset) || offset <= 0 || offset >= word.length ||
        hasCSpellWord(word) || transcriptWords?.has(key) || inflectedForms?.has(key) ||
        hasPlaceName(word) || hasPossibleNegatedAdjective(word)) {
      return "";
    }
    return word.slice(0, offset) + " " + word.slice(offset);
  }

  function wordFrequency(word) {
    return spacing?.frequencies?.[spellingKey(word)] ?? 0;
  }

  return {
    hasWord, hasBaseWord, hasCSpellWord, hasPlaceName, hasPossibleNegatedAdjective, suggestWordSplit,
    caseGovernmentForm: (word) => caseGovernment?.[spellingKey(word)],
    agreementForm: (kind, word) => agreement?.[kind][spellingKey(word)],
    isShortSuggestion: (word) => !spacing?.frequencies || wordFrequency(word) > 0 || transcriptWords?.has(word),
    wordFrequency, forEachTwoEditWord: cspell.forEachTwoEditWord,
  };
}

function loadRussianSpellingDictionary() {
  dictionaryLoad ??= Promise.all([
    loadDictionaryFile("ru_RU.bin", readIndexedDictionary),
    loadOptionalDictionaryFile("ru_RU-russpell.bin", readIndexedDictionary),
    loadOptionalDictionaryFile("typemate-ru.txt", readWordList),
    loadPlaceNames(),
    loadOptionalDictionaryFile("ru-spacing.bin", readWordSpacing),
    loadOptionalDictionaryFile("ru-inflected-forms.bin", (bytes) => readWordList(gunzipSync(bytes))),
    loadOptionalDictionaryFile("ru-case-government.bin", readCaseGovernment),
    loadOptionalDictionaryFile("ru-agreement.bin", readAgreement),
  ]).then(([cspell, russpell, transcriptWords, placeNames, spacing, inflectedForms, caseGovernment, agreement]) =>
    loadedDictionary = createDictionary(cspell, russpell, transcriptWords, placeNames, spacing, inflectedForms, caseGovernment, agreement),
  );
  return dictionaryLoad;
}

function hasLoadedRussianPlaceName(word) {
  return loadedDictionary?.hasPlaceName(word) === true;
}

function hasLoadedRussianSpellingWord(word) {
  return loadedDictionary?.hasWord(word) === true || hasLoadedRussianPlaceName(word);
}

async function loadPlaceNames() {
  const names = new Set();
  await Promise.all(placeFiles.map((filename) =>
    loadOptionalDictionaryFile(filename, (bytes) => readWordList(bytes, names)),
  ));
  return names;
}

function loadDictionaryFile(filename, parse) {
  return fs.readFile(path.join(__dirname, "../dictionaries", filename)).then(parse);
}

function loadOptionalDictionaryFile(filename, parse) {
  return loadDictionaryFile(filename, parse).catch((error) => {
    console.warn(`TypeMate: unable to load ${filename}`, error);
    return undefined;
  });
}

module.exports = {
  RUSSIAN_LETTERS, RUSSIAN_TRIE_ALPHABET, swapLetters, loadRussianSpellingDictionary,
  hasLoadedRussianPlaceName, hasLoadedRussianSpellingWord,
};
