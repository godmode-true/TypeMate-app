const {
  CAPITALIZATION_SUPPRESSION_TTL_MS,
  createCapitalizationCorrectionSuppressionKey,
} = require("./capitalization-correction");

const CAPITALIZATION_SUPPRESSION_MAX = 200;

let capitalizationCorrectionSuppressions = new Map();

function capitalizationDocumentKey(document) {
  if (!document || !document.uri || typeof document.uri.toString !== "function") {
    return "";
  }
  return document.uri.toString();
}

function pruneCapitalizationCorrectionSuppressions(now = Date.now()) {
  for (const [key, expiresAt] of capitalizationCorrectionSuppressions) {
    if (expiresAt <= now) {
      capitalizationCorrectionSuppressions.delete(key);
    }
  }
  while (capitalizationCorrectionSuppressions.size > CAPITALIZATION_SUPPRESSION_MAX) {
    const oldestKey = capitalizationCorrectionSuppressions.keys().next().value;
    if (oldestKey === undefined) {
      break;
    }
    capitalizationCorrectionSuppressions.delete(oldestKey);
  }
}

function isCapitalizationCorrectionSuppressed(documentKey, plan, originalText, lineText, now = Date.now()) {
  pruneCapitalizationCorrectionSuppressions(now);
  const key = createCapitalizationCorrectionSuppressionKey(documentKey, plan, originalText, lineText);
  return Boolean(key && capitalizationCorrectionSuppressions.has(key));
}

function rememberCapitalizationCorrectionSuppression(documentKey, plan, originalText, lineText, now = Date.now()) {
  const key = createCapitalizationCorrectionSuppressionKey(documentKey, plan, originalText, lineText);
  if (!key) {
    return;
  }
  capitalizationCorrectionSuppressions.set(key, now + CAPITALIZATION_SUPPRESSION_TTL_MS);
  pruneCapitalizationCorrectionSuppressions(now);
}

function clearCapitalizationCorrectionSuppressions() {
  capitalizationCorrectionSuppressions.clear();
}

module.exports = {
  capitalizationDocumentKey,
  pruneCapitalizationCorrectionSuppressions,
  isCapitalizationCorrectionSuppressed,
  rememberCapitalizationCorrectionSuppression,
  clearCapitalizationCorrectionSuppressions,
};
