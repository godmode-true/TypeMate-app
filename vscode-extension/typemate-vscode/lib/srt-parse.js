const { SUBTITLE_WORD_SOURCE, normalizeCompletionText, normalizeWord } = require("./text-normalize");
const { isClearPurposeClause } = require("./punctuation-spacing");

const SUBTITLE_GAP_PLACEHOLDER_TEXT = "[TypeMate: нет распознанной речи]";
const SUBTITLE_END_INDEX = Symbol("typemate.subtitleEndIndex");
const SUBTITLE_WORDS = new RegExp(SUBTITLE_WORD_SOURCE, "gu");

function removeSubtitleSpeakerBulletDashes(text) {
  return normalizeCompletionText(
    String(text || "")
      .replace(/^\s*(?:[-‐‑‒–—]\s+)+(?=\p{L})/u, "")
      .replace(/([.!?…]["')\]}»”]*)\s+(?:[-‐‑‒–—]\s+)+(?=\p{L})/gu, "$1 ")
      .replace(/([.!?…]["')\]}»”]*)\s+(?:[-‐‑‒–—]\s*)+$/u, "$1"),
  );
}

function normalizeSubtitleText(text) {
  return removeSubtitleSpeakerBulletDashes(normalizeCompletionText(String(text || "")))
    .replace(/\uFFFD/gu, "")
    .replace(/^\s+/u, "")
    .replace(/\s+$/u, "")
    .replace(/(\p{L}{5,}[.!?…])\s*,(?=[»”"')\]}]*$)/u, "$1")
    .replace(/(,\s+кстати)(?=\s+(?:я|мы|ты|вы|он|она|они)\s+\p{L})/giu, "$1,");
}

function stripSubtitleMarkup(text) {
  return String(text || "")
    .replace(/<[^>]+>/gu, " ")
    .replace(/\{[^}]+\}/gu, " ")
    .replace(/\([^)]*\d{2}:\d{2}:\d{2}[^)]*\)/gu, " ");
}

function isSubtitleGapPlaceholderText(text) {
  return (
    String(text || "")
      .replace(/\s+/gu, " ")
      .trim() === SUBTITLE_GAP_PLACEHOLDER_TEXT
  );
}

function splitSubtitleInterWordSeparator(separator) {
  const value = normalizeCompletionText(separator);
  // Always peel a trailing opening quote onto the next word. Otherwise `почему «Метформин»`
  // keeps `«` in the previous word's `after`, and ghosts either drop the opener
  // (`Метформин»?`) or double it once the user/autocorrect already typed `«`.
  const match = value.match(/^(.*?)(\s*)(["«“„])$/u);
  if (!match) {
    return { after: value, before: "" };
  }

  return {
    after: normalizeCompletionText(`${match[1]}${match[2]}`),
    before: match[3],
  };
}

function leadingCompletionPrefixForWord(prefix) {
  const value = normalizeCompletionText(prefix);
  const match = value.match(/^(["«“„])$/u);
  return match ? match[1] : "";
}

function extractWords(text) {
  const source = normalizeSubtitleText(text);
  const matches = Array.from(source.matchAll(SUBTITLE_WORDS));
  const words = [];

  matches.forEach((match, index) => {
    const word = match[0];
    const wordStart = match.index || 0;
    const separatorBefore = source.slice(
      index > 0 ? (matches[index - 1].index || 0) + matches[index - 1][0].length : 0,
      wordStart,
    );
    const splitSeparator = index > 0 ? splitSubtitleInterWordSeparator(separatorBefore) : null;
    const wordBefore = index === 0 ? leadingCompletionPrefixForWord(separatorBefore) : splitSeparator.before;

    if (index > 0 && words.length > 0) {
      words[words.length - 1].after = splitSeparator.after;
    }

    words.push({
      text: word,
      norm: normalizeWord(word),
      before: wordBefore,
      after: "",
    });
  });

  if (words.length > 0 && matches.length > 0) {
    const lastMatch = matches[matches.length - 1];
    const lastWordEnd = (lastMatch.index || 0) + lastMatch[0].length;
    words[words.length - 1].after = normalizeCompletionText(source.slice(lastWordEnd));
  }

  return words;
}

function parseSrtTime(value) {
  const match = String(value || "").match(/^(\d{2}):(\d{2}):(\d{2})[,.](\d{1,3})$/u);
  if (!match) {
    return 0;
  }

  const ms = Number(`${match[4]}000`.slice(0, 3));
  return Number(match[1]) * 3600 + Number(match[2]) * 60 + Number(match[3]) + ms / 1000;
}

function parseSrt(content) {
  const blocks = [];
  const entries = String(content || "").split(/\r?\n\s*\r?\n/u);

  for (const entry of entries) {
    const lines = entry
      .split(/\r?\n/u)
      .map((line) => line.trim())
      .filter(Boolean);
    const timeLineIndex = lines.findIndex((line) => line.includes("-->"));
    if (timeLineIndex < 0) {
      continue;
    }

    const timeMatch = lines[timeLineIndex].match(
      /(\d{2}:\d{2}:\d{2}[,.]\d{1,3})\s*-->\s*(\d{2}:\d{2}:\d{2}[,.]\d{1,3})/u,
    );
    if (!timeMatch) {
      continue;
    }

    const text = stripSubtitleMarkup(lines.slice(timeLineIndex + 1).join(" "));
    if (isSubtitleGapPlaceholderText(text)) {
      continue;
    }

    const words = extractWords(text);
    if (words.length === 0) {
      continue;
    }

    blocks.push({
      start: parseSrtTime(timeMatch[1]),
      end: parseSrtTime(timeMatch[2]),
      words,
      ...(/^\s*[-‐‑‒–—]\s*\p{L}/u.test(text) ? { startsWithSpeakerDash: true } : {}),
    });
  }

  const sortedBlocks = blocks.sort((left, right) => left.start - right.start || left.end - right.end);
  // The first prefix maximum past the playhead is the first cue ending after it,
  // even if subsequent overlapping cues end earlier.
  let latestEnd = -Infinity;
  const endIndex = Float64Array.from(sortedBlocks, (block) => {
    latestEnd = Math.max(latestEnd, block.end);
    return latestEnd;
  });
  Object.defineProperty(sortedBlocks, SUBTITLE_END_INDEX, { value: endIndex });
  return sortedBlocks;
}

const LETTER_LABEL = /^(?:букв\p{L}*|литер\p{L}*|звук\p{L}*|символ\p{L}*|сорт\p{L}*|пункт\p{L}*|план\p{L}*|групп\p{L}*|категори\p{L}*|литр\p{L}*|вариант\p{L}*|класс\p{L}*|витамин\p{L}*|до|от|и|или)$/u;
const CONTRAST_START = /^(?:не|также|то|потом|теперь|там|тут|здесь|вот|я|ты|он|она|оно|мы|вы|они|мне|тебе|вам|нам|им|у)$/u;
const CONTRAST_PREDICATE = /^(?:тот|та|то|те|такой|такая|совсем|другой|другая|остал\p{L}*|стан\p{L}*|стал\p{L}*|буд\p{L}*|был\p{L}*|[а-я]{3,}(?:йте|ется|ются|ли|лся|лась))$/u;
const REPORTING_WORD = /^(?:дума(?:ю|ешь|ет|ем|ете|ют|л[аи]?)|счита(?:ю|ешь|ет|ем|ете|ют|л[аи]?)|понима(?:ю|ешь|ет|ем|ете|ют|л[аи]?)|зна(?:ю|ешь|ет|ем|ете|ют|л[аи]?)|сказал[аи]?|говори(?:т|ли|ла|л)|говорю|надеюсь|кажется|уверен[аы]?)$/u;
const COMPETING_CHTO_CONSTRUCTION = /^(?:ли|же|бы|за|угодно|попало|ни|то|нибудь|либо)$/u;
const POLITE_REQUEST_VERB = /^(?:скажите|подскажите|подскажи|уточните|покажите|покажи|объясните|объясни|повторите|повтори|напомните|подождите|подожди|посмотрите|посмотри|извините|простите|проверьте|проверь|поднимите)$/u;

function prepareSubtitleCommasForTyping(blocks, disabledRules = new Set()) {
  const purposesEnabled = !disabledRules.has("comma_before_чтобы_subordinate_clause");
  const questionEnabled = !disabledRules.has("comma_before_что_ли_question_tag_clause");
  const contrastEnabled = !disabledRules.has("comma_before_а_coordinate_clause");
  const reportingEnabled = !disabledRules.has("comma_before_что_subordinate_clause");
  const adversativeEnabled = !disabledRules.has("comma_before_но_coordinate_clause");
  const reasonEnabled = !disabledRules.has("comma_before_потому_что_subordinate_clause");
  const politeEnabled = !disabledRules.has("comma_before_пожалуйста_polite_request_clause");
  if (!Array.isArray(blocks)) {
    return blocks;
  }

  for (let index = 0; index < blocks.length; index += 1) {
    const cue = blocks[index];
    const next = blocks[index + 1];
    for (let offset = 0; offset < cue.words.length; offset += 1) {
      const word = cue.words[offset];
      const mark = word.after.trim();
      if (mark && mark !== ",") {
        continue;
      }
      const withinCue = offset + 1 < cue.words.length;
      if (!withinCue && (!next || next.startsWithSpeakerDash || next.start < cue.end || next.start - cue.end > 0.65)) {
        continue;
      }
      const right = withinCue ? cue.words : next.words;
      const first = withinCue ? offset + 1 : 0;
      const connector = right[first];
      const purposeConnector = purposesEnabled && connector.norm === "чтобы";
      const questionConnector = questionEnabled && connector.norm === "что";
      const contrastConnector = contrastEnabled && connector.text === "а";
      if (connector.before || !/^[а-яё]+(?:-[а-яё]+)*$/iu.test(word.text)) {
        continue;
      }
      const previous = cue.words[offset - 1];
      if (politeEnabled && mark === "," && (
        (connector.norm === "пожалуйста" && POLITE_REQUEST_VERB.test(word.norm)) ||
        (word.norm === "пожалуйста" && previous?.after.trim() === "," && POLITE_REQUEST_VERB.test(previous.norm))
      )) {
        word.verifiedCommaAfter = true;
        continue;
      }
      const following = right[first + 1];
      if (!following) {
        continue;
      }
      let verified = false;
      if (purposeConnector) {
        const before = cue.words.slice(Math.max(0, offset - 8), offset + 1);
        const after = right.slice(first + 1, first + 9);
        const render = (tokens) => tokens.map((token) => (token.before || "") + token.text + (token.after || "")).join("");
        if (!following.before && following.norm !== "то" &&
            isClearPurposeClause(render(before), render(after), { allowFragment: true })) {
          verified = true;
        }
      } else if (questionConnector && following.norm === "ли" && !connector.after.trim() &&
          /^\s*\?[!?…]*[»”')\]]*\s*$/u.test(following.after)) {
        verified = true;
      } else if (contrastConnector && word.norm.length > 1 && !LETTER_LABEL.test(word.norm) && !connector.after.trim() &&
          !following.before && /[а-я]{2}/u.test(following.norm) &&
          (CONTRAST_START.test(following.norm) ||
            (!following.after.trim() && CONTRAST_PREDICATE.test(right[first + 2]?.norm || "")))) {
        verified = true;
      } else if (mark === "," && !connector.after.trim() && !following.before) {
        // These cases verify an existing ASR comma. A missing comma stays with the SRT preparation pass.
        verified = (reportingEnabled && connector.text === "что" && REPORTING_WORD.test(word.norm) &&
            /^[а-яё]/u.test(following.norm) && !COMPETING_CHTO_CONSTRUCTION.test(following.norm)) ||
          (adversativeEnabled && connector.text === "но" && /^[а-яё]{2}/u.test(following.norm)) ||
          (reasonEnabled && connector.text === "потому" && following.norm === "что" && !following.after.trim() &&
            Boolean(right[first + 2]?.norm));
      }
      if (verified) {
        if (!mark) {
          word.after = ", ";
        }
        word.verifiedCommaAfter = true;
      }
    }
  }
  return blocks;
}

function findSubtitleBlockIndex(blocks, currentTime) {
  if (!Array.isArray(blocks) || blocks.length === 0 || !Number.isFinite(currentTime)) {
    return -1;
  }

  const endIndex = blocks[SUBTITLE_END_INDEX];
  if (!endIndex) {
    return blocks.findIndex((block) => block && block.end > currentTime);
  }

  let left = 0;
  let right = endIndex.length;
  while (left < right) {
    const middle = Math.floor((left + right) / 2);
    if (endIndex[middle] > currentTime) {
      right = middle;
    } else {
      left = middle + 1;
    }
  }

  return left < endIndex.length ? left : -1;
}

module.exports = {
  prepareSubtitleCommasForTyping,
  parseSrt,
  parseSrtTime,
  findSubtitleBlockIndex,
  isSubtitleGapPlaceholderText,
  stripSubtitleMarkup,
};
