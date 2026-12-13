// VS Code lays out right-aligned entries from high to low priority.
// Keep temporary controls to the left of the navigation click targets.
const RIGHT_STATUS_PRIORITY = {
  hotstringHint: -10000,
  autocorrect: -10001,
  vlcSeek: -10002,
  transcriptMedia: -10003,
  dictionary: -10004,

  sageClear: -10005,
  sageRestart: -10006,
  sageScan: -10007,
  otherProblems: -10008,
  problemMenu: -10009,

  problemFragment: -10010,
  problemFix: -10011,
  problemException: -10012,
  problemSkip: -10013,
  problemPrev: -10014,
  problemCount: -10015,
  wordExport: -Number.MAX_VALUE,
};

module.exports = { RIGHT_STATUS_PRIORITY };
