const path = require("path");
const vscode = require("vscode");

const { loadExtensionLibModules } = require("./extension-module-registry");
const { writeExtensionActiveMarker, clearExtensionActiveMarker } = require("./typemate-paths");
const { createExtensionTestExports } = require("./extension-test-exports");
const { installExtensionBootstrap } = require("./extension-bootstrap-setup");

let bootstrapError = null;
let extensionActivate = null;
let extensionDeactivate = null;
let testExports = null;

try {
  const { byCamel: m } = loadExtensionLibModules();
  installExtensionBootstrap({ m, path, vscode });
  extensionActivate = m.extensionActivate.activate;
  extensionDeactivate = m.extensionActivate.deactivate;
  testExports = createExtensionTestExports(m);
} catch (error) {
  bootstrapError = error;
  console.error("TypeMate: extension bootstrap failed", error);
}

function reportBootstrapFailure(context, error) {
  const channel = vscode.window.createOutputChannel("TypeMate");
  context.subscriptions.push(channel);
  channel.appendLine(`TypeMate extension failed to load: ${error.message}`);
  if (error.stack) {
    channel.appendLine(error.stack);
  }
  channel.show(true);
  void vscode.window.showErrorMessage(`TypeMate: ошибка загрузки расширения — ${error.message}`);
}

function isCursorHost() {
  const appName = String((vscode.env && vscode.env.appName) || "").toLowerCase();
  return appName.includes("cursor");
}

function activate(context) {
  if (bootstrapError) {
    reportBootstrapFailure(context, bootstrapError);
    return;
  }
  // Cursor must stay inert: no VLC polling, Sage, typing pipeline, or active marker.
  if (isCursorHost()) {
    const channel = vscode.window.createOutputChannel("TypeMate");
    context.subscriptions.push(channel);
    channel.appendLine("TypeMate: skipped activation in Cursor (VS Code only).");
    return;
  }
  try {
    extensionActivate(context);
    const extensionVersion = require("../package.json").version || "";
    const publishActiveMarker = (focused) => {
      try {
        writeExtensionActiveMarker(extensionVersion, process.env, undefined, focused);
      } catch (error) {
        console.warn("TypeMate: could not record extension activation", error);
      }
    };
    publishActiveMarker(vscode.window.state?.focused !== false);
    context.subscriptions.push(vscode.window.onDidChangeWindowState(({ focused }) => publishActiveMarker(focused)));
    const channel = vscode.window.createOutputChannel("TypeMate");
    context.subscriptions.push(channel);
    channel.appendLine(`TypeMate extension activated (v${extensionVersion}).`);
  } catch (error) {
    console.error("TypeMate: activate failed", error);
    reportBootstrapFailure(context, error);
  }
}

function deactivate() {
  clearExtensionActiveMarker();
  if (!extensionDeactivate) {
    return;
  }
  try {
    extensionDeactivate();
  } catch (error) {
    console.error("TypeMate: deactivate failed", error);
  }
}

module.exports = {
  activate: activate,
  deactivate: deactivate,
  isCursorHost,
  _private: testExports || {},
};
