// Backward-compatible re-export facade for problem detection and transcript checks.
const problemShared = require("./problem-shared");
const repeatedWordProblems = require("./repeated-word-problems");
const duplicateSpeakerProblems = require("./duplicate-speaker-problems");
const paragraphPunctuationProblems = require("./paragraph-punctuation-problems");
const speakerMarkupProblems = require("./speaker-markup-problems");
const speakerLabelExceptions = require("./speaker-label-exceptions");
const localTextProblems = require("./local-text-problems");
const transcriptHighlightRanges = require("./transcript-highlight-ranges");
const problemCollection = require("./problem-collection");
const problemKeybindings = require("./problem-keybindings");
const sageCorrectionCategories = require("./sage-correction-categories");
const sageCorrectionExceptions = require("./sage-correction-exceptions");
const sageCorrectionFilters = require("./sage-correction-filters");
const sageCorrectionTargets = require("./sage-correction-targets");
const sageCorrectionProblems = require("./sage-correction-problems");

module.exports = {
  ...problemShared,
  ...repeatedWordProblems,
  ...duplicateSpeakerProblems,
  ...paragraphPunctuationProblems,
  ...speakerMarkupProblems,
  ...speakerLabelExceptions,
  ...localTextProblems,
  ...transcriptHighlightRanges,
  ...problemCollection,
  ...problemKeybindings,
  ...sageCorrectionCategories,
  ...sageCorrectionExceptions,
  ...sageCorrectionFilters,
  ...sageCorrectionTargets,
  ...sageCorrectionProblems,
};
