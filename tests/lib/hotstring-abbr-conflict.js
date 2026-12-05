// Keep in sync with includes/dashboard_script_hotstrings.ahk and includes/hotstring_editor.ahk.

function normalizeHotstringAbbrKey(value) {
  return String(value == null ? "" : value)
    .trim()
    .toLocaleLowerCase("ru-RU")
    .replace(/ё/gu, "е");
}

function hotstringAbbrConflict(abbrA, optionsA, abbrB, optionsB) {
  abbrA = String(abbrA || "");
  abbrB = String(abbrB || "");
  if (!abbrA || !abbrB) {
    return false;
  }

  return normalizeHotstringAbbrKey(abbrA) === normalizeHotstringAbbrKey(abbrB);
}

function hotstringInlineSuggestion(rawValue, options, entries) {
  const raw = String(rawValue || "");
  const typed = raw.trim();
  if (!typed || typed !== raw || /[,;\n]/u.test(raw)) {
    return null;
  }

  const typedKey = normalizeHotstringAbbrKey(typed);
  const matches = (Array.isArray(entries) ? entries : [])
    .filter((entry) => {
      if (!entry || entry.disabled) {
        return false;
      }
      const candidateKey = normalizeHotstringAbbrKey(String(entry.abbr || "").trim());
      return candidateKey.startsWith(typedKey) && candidateKey.length >= typedKey.length;
    })
    .map((entry) => ({
      entry,
      exact: hotstringAbbrConflict(typed, options, entry.abbr, entry.options || ""),
    }))
    .sort((left, right) => {
      if (left.exact !== right.exact) {
        return left.exact ? -1 : 1;
      }
      const lengthDiff = String(left.entry.abbr || "").length - String(right.entry.abbr || "").length;
      if (lengthDiff) {
        return lengthDiff;
      }
      return String(left.entry.abbr || "").localeCompare(String(right.entry.abbr || ""), "ru");
    });

  if (!matches.length) {
    return null;
  }
  const match = matches[0];
  const suffix = String(match.entry.abbr || "").slice(raw.length);
  const replacement = String(match.entry.replacement || "").replace(/\s+/gu, " ").trim();
  return {
    abbr: match.entry.abbr,
    replacement,
    suffix,
    exact: match.exact,
    completion: `${suffix} → ${replacement}`,
  };
}

module.exports = {
  normalizeHotstringAbbrKey,
  hotstringAbbrConflict,
  hotstringInlineSuggestion,
};
