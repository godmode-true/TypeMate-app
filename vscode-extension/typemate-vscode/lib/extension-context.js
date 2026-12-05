const vscode = require("vscode");

let contextConfig = {
  isAtExpandableLineStart: () => false,
};

let lastActiveLineStartContext = null;
let lastSpeakerRolesEnabledContext = null;

function configureExtensionContext(config = {}) {
  contextConfig = { ...contextConfig, ...config };
}

function updateActiveLineStartContext(options = {}) {
  let isLineStart = false;
  try {
    const editor = vscode.window.activeTextEditor;
    isLineStart =
      !!editor &&
      editor.selections.length === 1 &&
      editor.selection.isEmpty &&
      contextConfig.isAtExpandableLineStart(
        editor.document.lineAt(editor.selection.active.line).text,
        editor.selection.active.character,
      );
  } catch {
    isLineStart = false;
  }
  const force = !!options.force;
  // Skip unchanged values on the hot typing path. Force on focus so a lost
  // setContext cannot leave digit/МРИ keybindings dead after blur.
  if (!force && lastActiveLineStartContext === isLineStart) {
    return;
  }
  lastActiveLineStartContext = isLineStart;
  void vscode.commands.executeCommand("setContext", "typemate.activeLineStart", isLineStart);
}

function updateSpeakerRolesEnabledContext(options = {}) {
  const enabled = vscode.workspace.getConfiguration("typemate").get("expandSpeakerRolesOnBlankLine", true);
  const force = !!options.force;
  if (!force && lastSpeakerRolesEnabledContext === enabled) {
    return;
  }
  lastSpeakerRolesEnabledContext = enabled;
  void vscode.commands.executeCommand("setContext", "typemate.expandSpeakerRolesEnabled", enabled);
}

function updateExtensionContexts(options = {}) {
  updateActiveLineStartContext(options);
  updateSpeakerRolesEnabledContext(options);
}

module.exports = {
  configureExtensionContext,
  updateActiveLineStartContext,
  updateSpeakerRolesEnabledContext,
  updateExtensionContexts,
};
