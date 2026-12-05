const test = require("node:test");
const assert = require("node:assert/strict");
const {
  normalizeAutocorrectReplacementQuotes,
  normalizeAutocorrectReplacement,
  normalizeAutocorrectLetterCase,
} = require("../vscode-extension/typemate-vscode/lib/transcript-autocorrect-problems");

test("quoted autocorrect replacements become titled guillemets", () => {
  assert.equal(normalizeAutocorrectReplacementQuotes('"гликлазид"'), "«Гликлазид»");
  assert.equal(normalizeAutocorrectReplacement('"гликлазид"'), "«Гликлазид»");
  assert.equal(normalizeAutocorrectReplacement('"еЛоЧкой"'), "«Елочкой»");
  assert.equal(normalizeAutocorrectReplacement("«гликлазид»"), "«Гликлазид»");
});

test("erratic autocorrect casing is flattened", () => {
  assert.equal(normalizeAutocorrectLetterCase("еЛоЧкой"), "елочкой");
  assert.equal(normalizeAutocorrectReplacement("еЛоЧкой"), "елочкой");
  assert.equal(normalizeAutocorrectReplacement("Гликлазид"), "Гликлазид");
  assert.equal(normalizeAutocorrectReplacement("ГЛИКЛАЗИД"), "ГЛИКЛАЗИД");
});
