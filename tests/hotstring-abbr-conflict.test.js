const { test } = require("node:test");
const { assert } = require("./helpers");
const {
  hotstringAbbrConflict,
  hotstringInlineSuggestion,
} = require("./lib/hotstring-abbr-conflict");

test("hotstring typing conflict: standard mode matches case-insensitively", () => {
  assert.equal(hotstringAbbrConflict("xe", "", "xe", ""), true);
  assert.equal(hotstringAbbrConflict("xe", "", "XE", ""), true);
  assert.equal(hotstringAbbrConflict("хе", "", "Хе", ""), true);
});

test("hotstring typing conflict: exact case with same letters still conflicts with standard", () => {
  assert.equal(hotstringAbbrConflict("хе", "C", "хе", ""), true);
  assert.equal(hotstringAbbrConflict("xe", "", "xe", "C"), true);
  assert.equal(hotstringAbbrConflict("XE", "C", "xe", ""), true);
  assert.equal(hotstringAbbrConflict("хе", "C", "хе", "*"), true);
});

test("hotstring typing conflict: runtime key ignores register even when both are exact", () => {
  assert.equal(hotstringAbbrConflict("XE", "C", "XE", "C"), true);
  assert.equal(hotstringAbbrConflict("XE", "C", "xe", "C"), true);
  assert.equal(hotstringAbbrConflict("хе", "C", "Хе", "C"), true);
});

test("hotstring typing conflict: different insertion flags still conflict", () => {
  assert.equal(hotstringAbbrConflict("xe", "", "xe", "*"), true);
  assert.equal(hotstringAbbrConflict("xe", "?", "xe", "B0"), true);
  assert.equal(hotstringAbbrConflict("xe", "O", "xe", "C*?B0"), true);
});

test("hotstring typing conflict: different abbreviations do not conflict", () => {
  assert.equal(hotstringAbbrConflict("xe", "", "ye", ""), false);
  assert.equal(hotstringAbbrConflict("Ab", "C", "cd", "C"), false);
  assert.equal(hotstringAbbrConflict("Ab", "C", "cd", ""), false);
});

test("hotstring typing conflict: C1 still shares one VS Code runtime key", () => {
  assert.equal(hotstringAbbrConflict("Ab", "C1", "ab", ""), true);
  assert.equal(hotstringAbbrConflict("Ab", "C1", "Ab", "C1"), true);
  assert.equal(hotstringAbbrConflict("Ab", "C1", "ab", "C1"), true);
});

test("hotstring typing conflict: VS Code runtime treats е and ё as one key", () => {
  assert.equal(hotstringAbbrConflict("ел", "", "ёл", ""), true);
  assert.equal(hotstringAbbrConflict("ЁЛ", "C", "ел", "C"), true);
});

test("hotstring typing conflict: empty abbreviation never conflicts", () => {
  assert.equal(hotstringAbbrConflict("", "", "xe", ""), false);
  assert.equal(hotstringAbbrConflict("xe", "", "", ""), false);
});

test("hotstring inline suggestion shows only the missing suffix and replacement", () => {
  const entries = [
    { abbr: "гуль", replacement: "Гульнара: ", options: "" },
    { abbr: "гу", replacement: "Гульнур: ", options: "" },
  ];

  assert.deepEqual(hotstringInlineSuggestion("г", "", entries), {
    abbr: "гу",
    replacement: "Гульнур:",
    suffix: "у",
    exact: false,
    completion: "у → Гульнур:",
  });
});

test("hotstring inline suggestion marks an exact duplicate but allows a longer new abbreviation", () => {
  const entries = [{ abbr: "гу", replacement: "Гульнур: ", options: "" }];

  assert.deepEqual(hotstringInlineSuggestion("гу", "", entries), {
    abbr: "гу",
    replacement: "Гульнур:",
    suffix: "",
    exact: true,
    completion: " → Гульнур:",
  });
  assert.equal(hotstringInlineSuggestion("гул", "", entries), null);
});

test("hotstring inline suggestion skips disabled entries and uses the shared runtime key", () => {
  const entries = [
    { abbr: "гу", replacement: "Выключено", options: "", disabled: true },
    { abbr: "ГУ", replacement: "Заглавные", options: "C" },
  ];

  assert.equal(hotstringInlineSuggestion("г", "", entries).abbr, "ГУ");
  assert.equal(hotstringInlineSuggestion("гу", "C", entries).exact, true);
  assert.equal(hotstringInlineSuggestion("ГУ", "C", entries).exact, true);
});

test("hotstring inline suggestion completes ё and е prefixes consistently with VS Code", () => {
  const entries = [{ abbr: "ёл", replacement: "Ёлка", options: "" }];

  assert.equal(hotstringInlineSuggestion("е", "", entries).completion, "л → Ёлка");
  assert.equal(hotstringInlineSuggestion("ел", "", entries).exact, true);
});
