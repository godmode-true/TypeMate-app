const vscode = require("vscode");

const CENTERED_LAYOUT_STARTUP_APPLIED_KEY = "typemate.centeredLayoutOnStartupApplied";

function shouldRequestCenteredLayoutOnStartup(configuration, workspaceState) {
  if (!configuration.get("centeredLayoutOnStartup", true)) {
    return false;
  }
  return workspaceState.get(CENTERED_LAYOUT_STARTUP_APPLIED_KEY) !== true;
}

async function requestCenteredLayoutOnStartup(context) {
  const configuration = vscode.workspace.getConfiguration("typemate");
  if (!shouldRequestCenteredLayoutOnStartup(configuration, context.workspaceState)) {
    return false;
  }
  try {
    await vscode.commands.executeCommand("workbench.action.toggleCenteredLayout");
    await context.workspaceState.update(CENTERED_LAYOUT_STARTUP_APPLIED_KEY, true);
    return true;
  } catch (error) {
    console.warn("TypeMate: failed to request VS Code centered layout", error);
    return false;
  }
}

function scheduleCenteredLayoutOnStartup(context) {
  void requestCenteredLayoutOnStartup(context);
}

module.exports = {
  CENTERED_LAYOUT_STARTUP_APPLIED_KEY,
  shouldRequestCenteredLayoutOnStartup,
  requestCenteredLayoutOnStartup,
  scheduleCenteredLayoutOnStartup,
};
