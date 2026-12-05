const ADJACENT_TIMECODES_AT_END = /\((?:(НРЗБ)[ \t]+)?(\d{2}:\d{2}:\d{2})\)\((?:(НРЗБ)[ \t]+)?(\d{2}:\d{2}:\d{2})\)$/iu;
const LEADING_SINGLE_TIMECODE = /^([ \t]*)\((?:НРЗБ[ \t]+)?(\d{2}:\d{2}:\d{2})\)[ \t]*$/iu;
const ACTION_INTERVAL_LINE = /^[ \t]*\((?<first>\d{2}:\d{2}:\d{2})[ \t]*[-–—][ \t]*(?<last>\d{2}:\d{2}:\d{2})\)(?<separator>[ \t]+[-–—][ \t]+)(?<caption>\S.*)$/u;
const BARE_ACTION_INTERVAL = /^([ \t]*)\((\d{2}:\d{2}:\d{2})[ \t]*[-–—][ \t]*\d{2}:\d{2}:\d{2}\)[ \t]*$/u;
const VALID_TIMECODE = /^\d{2}:[0-5]\d:[0-5]\d$/u;
const ACTION_PLACEHOLDER = "ДЕЙСТВИЕ";

function createAdjacentTimecodeIntervalPlan(linePrefix, line, endCharacter) {
  const match = String(linePrefix || "").match(ADJACENT_TIMECODES_AT_END);
  if (!match) {
    return null;
  }
  const [, firstLabel, firstTime, secondLabel, secondTime] = match;
  const prefix = firstLabel || secondLabel ? "НРЗБ " : "";
  const replacement = `(${prefix}${firstTime} – ${secondTime})`;
  const startCharacter = endCharacter - match[0].length;
  return {
    start: {
      line,
      character: startCharacter,
    },
    end: {
      line,
      character: endCharacter,
    },
    replacement,
    cursor: {
      line,
      character: startCharacter + replacement.length,
    },
  };
}

function createVlcTimecodeInsertionPlan(text, line, start, end, timecode, mergeAdjacent = true) {
  if (!VALID_TIMECODE.test(timecode)) {
    return null;
  }
  const position = (character) => ({ line, character });
  const action = text.match(ACTION_INTERVAL_LINE)?.groups;
  if (action) {
    const labelStart = text.length - action.caption.length;
    const placeholderSelected = action.caption.trimEnd() === ACTION_PLACEHOLDER &&
      start === labelStart && end === labelStart + ACTION_PLACEHOLDER.length;
    if (placeholderSelected || (start === end && start >= labelStart)) {
      if (timecode < action.first) {
        return null;
      }
      const cursor = position(text.length);
      if (timecode === action.last) {
        return { cursor };
      }
      const endTime = labelStart - action.separator.length - 1 - action.last.length;
      return {
        start: position(endTime),
        end: position(endTime + action.last.length),
        replacement: timecode,
        cursor,
      };
    }
  }

  if (start !== end) {
    return null;
  }
  const before = text.slice(0, start);
  const after = text.slice(start);
  const leadingMark = mergeAdjacent && (before.match(LEADING_SINGLE_TIMECODE) || before.match(BARE_ACTION_INTERVAL));
  if (leadingMark) {
    const [, indent, first] = leadingMark;
    if (timecode < first) {
      return null;
    }
    const interval = `(${first} – ${timecode})`;
    const caption = after.trimStart();
    if (caption) {
      const replacement = interval + (/^[-–—][ \t]+/u.test(caption) ? " " : " — ");
      return {
        start: position(indent.length),
        end: position(text.length - caption.length),
        replacement,
        cursor: position(indent.length + replacement.length + caption.length),
      };
    }
    const prefix = interval + " — ";
    return {
      start: position(indent.length),
      end: position(start),
      replacement: prefix + ACTION_PLACEHOLDER,
      selection: {
        start: position(indent.length + prefix.length),
        end: position(indent.length + prefix.length + ACTION_PLACEHOLDER.length),
      },
    };
  }

  const atLineStart = before.trim() === "";
  const mark = `(${atLineStart ? "" : "НРЗБ "}${timecode})`;
  if (mergeAdjacent && !atLineStart) {
    const plan = createAdjacentTimecodeIntervalPlan(before + mark, line, start + mark.length);
    if (plan) {
      return { ...plan, end: position(start) };
    }
  }
  return {
    start: position(start),
    end: position(start),
    replacement: mark + (atLineStart && /^\S/u.test(after) ? " " : ""),
    cursor: position(start + mark.length),
  };
}

module.exports = {
  ADJACENT_TIMECODES_AT_END,
  createAdjacentTimecodeIntervalPlan,
  createVlcTimecodeInsertionPlan,
};
