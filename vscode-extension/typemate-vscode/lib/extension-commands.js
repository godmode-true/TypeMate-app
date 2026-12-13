const vscode = require("vscode");
const { rejectSpeakerInput } = require("./speaker-input-guard");
const { DEFAULT_NAMES } = require("./participant-names");
const { exportFinishedTranscript } = require("./typemate-job-actions");
const { listenToNextUnclearMark, listenToTranscriptMarks } = require("./vlc-timecode-links");
const { showTranscriptPreflight } = require("./transcript-preflight");

const PARTICIPANT_COMMAND_PREFIX = "typemate.insertParticipant";

function buildTypeMateCommandRegistrations(handlers) {
  return [
    { command: "typemate.exportFinishedTranscript", handler: exportFinishedTranscript },
    { command: "typemate.listenToTranscriptMarks", handler: listenToTranscriptMarks },
    { command: "typemate.listenToNextUnclearMark", handler: listenToNextUnclearMark },
    { command: "typemate.showTranscriptPreflight", handler: showTranscriptPreflight },
    {
      command: "typemate.insertModeratorRole",
      handler: (typedText) => handlers.handleSpeakerRole(handlers.MODERATOR_LABEL, typedText),
    },
    {
      command: "typemate.insertRespondentRole",
      handler: (typedText) => handlers.handleSpeakerRole(handlers.RESPONDENT_LABEL, typedText),
    },
    {
      command: "typemate.insertInterviewerRole",
      handler: (typedText) => handlers.handleSpeakerRole(handlers.INTERVIEWER_LABEL, typedText),
    },
    {
      command: "typemate.reloadParticipantNames",
      handler: () => handlers.reloadParticipantNames(),
    },
    {
      command: "typemate.refreshDocumentDecorations",
      handler: () => handlers.refreshDocumentDecorations(),
    },
    {
      command: "typemate.rescanCurrentDocument",
      handler: () => handlers.rescanCurrentDocument(),
    },
    {
      command: "typemate.restartSageDocumentScan",
      handler: () => handlers.restartSageDocumentScan(),
    },
    {
      command: "typemate.clearSageDocumentProblems",
      handler: () => handlers.clearCurrentSageProblems(),
    },
    {
      command: "typemate.openCurrentJobActions",
      handler: () => handlers.handleOpenCurrentJobActions(),
    },
    {
      command: "typemate.showParticipantNamesActions",
      handler: () => handlers.handleParticipantNamesActions(),
    },
    {
      command: "typemate.openParticipantNamesFile",
      handler: () => handlers.openParticipantNamesFile(),
    },
    {
      command: "typemate.importParticipantNames",
      handler: () => handlers.importParticipantNames(),
    },
    {
      command: "typemate.exportParticipantNames",
      handler: () => handlers.exportParticipantNames(),
    },
    {
      command: "typemate.resetParticipantNames",
      handler: () => handlers.resetParticipantNames(),
    },
    {
      command: "typemate.clearSpeakerParagraph",
      handler: () => handlers.handleClearSpeakerParagraph(),
    },
    {
      command: "typemate.deleteSpeakerParagraph",
      handler: () => handlers.handleDeleteSpeakerParagraph(),
    },
    {
      command: "typemate.blockSpeakerInput",
      handler: () => rejectSpeakerInput(),
    },
    {
      command: "typemate.speakerDraftBackspace",
      handler: () => handlers.handleSpeakerDraftBackspace(),
    },
    {
      command: "typemate.acceptPreferredInlineCompletion",
      handler: () => handlers.queueAcceptPreferredInlineCompletion(),
    },
    {
      // Existing custom keybindings accept the same suggestion as Tab.
      command: "typemate.acceptInlineCompletionWithComma",
      handler: () => handlers.queueAcceptPreferredInlineCompletion(),
    },
    {
      command: "typemate.acceptSkippedWordInlineCompletion",
      handler: () => handlers.queueAcceptSkippedWordInlineCompletion(),
    },
    {
      command: "typemate.acceptCurrentSubtitleCue",
      handler: () => handlers.queueAcceptCurrentSubtitleCue(),
    },
    {
      command: "typemate.showRepeatedWordHint",
      handler: (details) => {
        vscode.window.showInformationMessage(String(details || "Проверьте возможный повтор слова."));
      },
    },
    {
      command: "typemate.gotoNextProblem",
      handler: () => handlers.navigateToNextProblem(),
    },
    {
      command: "typemate.selectDisplayProblem",
      handler: () => handlers.selectDisplayProblem(),
    },
    {
      command: "typemate.showCurrentProblemActions",
      handler: () => handlers.showCurrentProblemActions(),
    },
    {
      command: "typemate.showProblemStatusMenu",
      handler: () => handlers.showProblemStatusMenu(),
    },
    {
      command: "typemate.gotoPrevProblem",
      handler: () => handlers.navigateToPrevProblem(),
    },
    {
      command: "typemate.fixCurrentProblem",
      handler: () => handlers.fixCurrentProblem(),
    },
    {
      command: "typemate.handleQuickFixTap",
      handler: () => handlers.handleQuickFixTap(),
    },
    {
      command: "typemate.insertVlcTimecode",
      handler: () => handlers.insertVlcTimecode(),
    },
    {
      command: "typemate.fixProblem",
      handler: (...args) => handlers.fixProblem(...args),
    },
    {
      command: "typemate.addWordToDictionary",
      handler: (...args) => handlers.addWordToDictionary(...args),
    },
    {
      command: "typemate.openAcceptedWordsFile",
      handler: () => handlers.openAcceptedWordsFile(),
    },
    {
      command: "typemate.addSpeakerNameToDictionary",
      handler: (...args) => handlers.addSpeakerNameToDictionary(...args),
    },
    {
      command: "typemate.addSpeakerLabelToExceptions",
      handler: (...args) => handlers.addSpeakerLabelToExceptions(...args),
    },
    {
      command: "typemate.addSageCorrectionToExceptions",
      handler: (...args) => handlers.addSageCorrectionToExceptions(...args),
    },
    {
      command: "typemate.openSpeakerLabelExceptionsFile",
      handler: () => handlers.openSpeakerLabelExceptionsFile(),
    },
    {
      command: "typemate.dismissCurrentProblem",
      handler: () => handlers.dismissCurrentProblem(),
    },
    {
      command: "typemate.dismissProblem",
      handler: (...args) => handlers.dismissProblem(...args),
    },
    {
      command: "typemate.restoreDismissedProblems",
      handler: () => handlers.restoreDismissedProblemsForActiveDocument(),
    },
    {
      command: "typemate.showWorkbenchNavMenu",
      handler: () => handlers.showWorkbenchNavMenu(),
    },
    {
      command: "typemate.seekVlcToTimecode",
      handler: (payload) => handlers.handleVlcTimecodeLink(payload),
    },
    {
      command: "typemate.seekVlcToSelection",
      handler: (offer) => handlers.handleSeekVlcToSelection(offer),
    },
  ];
}

function registerCommand(context, command, handler) {
  context.subscriptions.push(vscode.commands.registerCommand(command, handler));
}

function registerTypeMateCommands(context, handlers) {
  for (let index = 1; index <= DEFAULT_NAMES.length; index += 1) {
    registerCommand(context, `${PARTICIPANT_COMMAND_PREFIX}${index}`, () => handlers.handleParticipantDigit(index));
  }
  const registrations = buildTypeMateCommandRegistrations(handlers);
  const seen = new Set();
  for (const { command, handler } of registrations) {
    if (seen.has(command)) {
      throw new Error(`TypeMate command registered twice: ${command}`);
    }
    seen.add(command);
    registerCommand(context, command, handler);
  }
}

module.exports = {
  PARTICIPANT_COMMAND_PREFIX,
  buildTypeMateCommandRegistrations,
  registerTypeMateCommands,
};
