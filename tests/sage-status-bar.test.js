const test = require("node:test");
const assert = require("node:assert/strict");
const { withMockVscode } = require("./mock-vscode");
const service = require("../vscode-extension/typemate-vscode/lib/sage-correction-service");

function transcript(fileName, lines) {
  return {
    fileName, lineCount: lines.length,
    uri: { scheme: "file", fsPath: fileName, toString: () => fileName },
    lineAt: (line) => ({ text: lines[line] }),
  };
}

test("Sage has one status per scan, including tab switches, pause, recovery and close", async (t) => {
  const items = {};
  const messages = [];
  const window = {
    setStatusBarMessage: (message) => messages.push(message),
    createStatusBarItem(id) {
      return items[id] = {
        visible: false,
        show() { this.visible = true; },
        hide() { this.visible = false; },
        dispose() {},
      };
    },
  };
  const requests = [];
  let ready = true;
  t.mock.method(service, "configureSageCorrectionService", () => {});
  t.mock.method(service, "ensureSageCorrectionService", async () => ready);
  const restart = t.mock.method(service, "bounceSharedSageServerAfterStuckRequest", () => {});
  t.mock.method(service, "requestSageCorrections", (texts) => new Promise((resolve) => {
    requests.push(() => resolve(texts.map((original) => ({ ok: true, original, suggestions: [] }))));
  }));
  const { scan, bars, tasks, review } = withMockVscode(() => {
    const { configureProblemNavigation } = require("../vscode-extension/typemate-vscode/lib/problem-navigation-shared");
    const { createStatusBarItem } = require("../vscode-extension/typemate-vscode/lib/typemate-status-bar");
    configureProblemNavigation({ createStatusBarItem });
    return {
      scan: require("../vscode-extension/typemate-vscode/lib/sage-correction-problems"),
      review: require("../vscode-extension/typemate-vscode/lib/problem-review-state"),
      bars: require("../vscode-extension/typemate-vscode/lib/problem-status-bar"),
      tasks: require("../vscode-extension/typemate-vscode/lib/background-tasks"),
    };
  }, { window });
  const context = { subscriptions: [] };
  tasks.registerBackgroundTasksStatusBar(context);
  bars.registerProblemStatusBars(context);
  scan.configureSageCorrectionProblems({ updateSageScanStatusBar: bars.updateSageScanStatusBar });
  t.after(() => {
    bars.disposeProblemStatusBars();
    context.subscriptions.forEach((sub) => sub.dispose());
  });
  const left = items["typemate.backgroundTasks"];
  const right = items["typemate.sageScan"];
  const again = items["typemate.sageRestart"];
  const clear = items["typemate.sageClear"];
  const a = transcript("first.txt", ["Модератор: Доброе утро.", "Респондент: Здравствуйте."]);
  const b = transcript("second.txt", ["Модератор: Как дела?"]);
  const focus = (document) => {
    window.activeTextEditor = document ? { document } : undefined;
    if (document) bars.updateSageScanStatusBar(window.activeTextEditor);
    else bars.updateProblemStatusBars();
  };
  const tick = () => new Promise((resolve) => setImmediate(resolve));
  t.mock.timers.enable({ apis: ["setInterval", "Date"], now: 1000 });
  focus(a);
  assert.equal(right.text, "$(sparkle) ИИ-проверка");
  const starting = scan.toggleSageDocumentScan(a);
  assert.match(right.text, /\$\(sync~spin\).*подготовка/u);
  assert.match(right.accessibilityInformation.label, /локальную модель/u);
  assert.equal(left.visible, false);
  assert.equal(again.visible || clear.visible, false);
  await starting;
  assert.match(right.text, /0\/2/u);
  assert.match(right.tooltip, /приостановить/u);
  t.mock.timers.tick(16000);
  assert.match(right.text, /ожидание/u);
  assert.equal(restart.mock.callCount(), 0);

  focus(b);
  assert.match(left.tooltip, /first\.txt/u);
  assert.equal(left.visible, true);
  assert.equal(right.text, "$(sparkle) ИИ-проверка");
  await scan.toggleSageDocumentScan(b);
  tasks.setEditorBackgroundTask("word-export", { title: "Экспорт в Word" });
  assert.match(left.text, /\+1$/u);
  assert.doesNotMatch(left.accessibilityInformation.label, /second\.txt/u);
  focus(a);
  assert.match(left.tooltip, /second\.txt/u);
  assert.doesNotMatch(left.tooltip, /first\.txt/u);
  b.isClosed = true;
  scan.clearDocumentSageState(b);
  requests[1]();
  await tick();
  assert.match(left.text, /Экспорт в Word$/u);
  tasks.setEditorBackgroundTask("word-export");
  assert.equal(left.visible, false);

  await scan.toggleSageDocumentScan(a);
  assert.match(right.text, /\$\(debug-pause\).*0\/2/u);
  assert.match(right.accessibilityInformation.label, /ИИ-проверка на паузе.*продолжить/u);
  assert.ok(again.visible && clear.visible);
  await scan.toggleSageDocumentScan(a);
  requests[0]();
  await tick();
  assert.match(right.text, /0\/2/u);
  assert.equal(left.visible, false);
  focus();
  assert.ok(left.visible && !right.visible);
  focus(a);
  assert.ok(!left.visible && right.visible);
  requests[2]();
  await tick();
  assert.match(right.text, /ИИ: готово/u);
  assert.match(right.tooltip, /проверить добавленные или изменённые/u);
  assert.match(right.tooltip, /Запустить ИИ-проверку заново/u);
  await scan.toggleSageDocumentScan(a);
  assert.equal(requests.length, 3);
  const [problem] = scan.installSageDocumentProblemsForTests(a, [{
    key: "one", kind: "textCorrection", source: "Sage", fragment: "утро", replacement: "вечер",
    start: { line: 0, character: 18 }, end: { line: 0, character: 22 },
  }]);
  focus(a);
  assert.match(right.text, /ИИ-замечаний: 1/u);
  assert.equal(right.command, "typemate.reviewSageCorrections");
  await review.setProblemSignatureHidden(a, review.problemReviewSignature(a, problem), true);
  focus(a);
  assert.doesNotMatch(right.text, /ИИ-замечаний/u);
  assert.equal(right.command, "typemate.rescanCurrentDocument");
  scan.clearSageDocumentProblems(a);
  assert.equal(right.text, "$(sparkle) ИИ-проверка");
  assert.ok(!again.visible && !clear.visible);

  ready = false;
  await scan.toggleSageDocumentScan(a);
  assert.match(right.text, /Сбой ИИ/u);
  assert.match(right.tooltip, /недоступна/u);
  ready = true;
  await scan.toggleSageDocumentScan(a);
  let recovered;
  ready = new Promise((resolve) => { recovered = resolve; });
  t.mock.timers.tick(60000);
  await tick();
  assert.equal(restart.mock.callCount(), 1);
  assert.match(right.text, /восстановление/u);
  requests[3]();
  await tick();
  assert.equal(scan.getSageScanProgress(a).scanned, 0);
  recovered(true);
  await tick();
  assert.match(right.text, /Сбой ИИ/u);
  const empty = transcript("empty.txt", [""]);
  focus(empty);
  await scan.toggleSageDocumentScan(empty);
  assert.match(right.text, /нет текста/u);
  assert.ok(!left.visible && !again.visible && !clear.visible);
  assert.deepEqual(messages, []);
});

test("Sage status distinguishes findings from an incomplete scan", () => {
  const bars = withMockVscode(() => require("../vscode-extension/typemate-vscode/lib/problem-status-bar"));
  const result = { completed: true, total: 4, scanned: 4, problemCount: 2 };
  assert.match(bars.formatSageScanStatusText(result), /ИИ-замечаний: 2/u);
  assert.match(bars.formatSageScanTooltip(result), /Замечаний: 2[\s\S]*выбрать нужные и применить/u);
  const partial = { ...result, scanned: 3, error: "Неполный ответ." };
  assert.match(bars.formatSageScanStatusText(partial), /\$\(error\).*3\/4/u);
  assert.match(bars.formatSageScanTooltip(partial), /частично.*Неполный ответ[\s\S]*пропущенные/u);
});
