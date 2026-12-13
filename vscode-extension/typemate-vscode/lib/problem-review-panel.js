const path = require("node:path");
const vscode = require("vscode");
const { shouldScanDocument } = require("./problems");
const {
  getSageReviewProblems, getNavigableDocumentProblems, otherReviewProblems, clearDocumentProblemsCache, draftParagraphEnding,
} = require("./problem-document-problems");
const { getNavigationConfig } = require("./problem-navigation-shared");
const { hideProblemInDocument, getProblemSkipUndo, restoreProblemSkip } = require("./problem-review-state");
const {
  getSageScanProgress, getSageProblemsRevision, toggleSageDocumentScan, onDidChangeSageProblems,
} = require("./sage-correction-problems");
const { russianSpellingRevision } = require("./russian-spelling-problems");
const { loadRussianSpellingDictionary } = require("./russian-spelling-dictionary");
const { createReviewItem, applyReviewEdits } = require("./problem-review-items");
const { reviewHtml } = require("./problem-review-view");

function currentResults(document, sage, draftKey) {
  const config = vscode.workspace.getConfiguration("typemate");
  const progress = sage ? getSageScanProgress(document, config) : {};
  return {
    version: document.version,
    revision: sage ? getSageProblemsRevision(document, config) : russianSpellingRevision(document, config),
    progress,
    problems: sage ? getSageReviewProblems(document, config) :
      otherReviewProblems(getNavigableDocumentProblems(document, undefined, config)).filter((problem) => problem.key !== draftKey),
  };
}

function createProblemReview(context, actions) {
  const groups = { sage: new Map(), other: new Map() };
  const drafts = new WeakMap();
  context.subscriptions.push({ dispose() {
    for (const panels of Object.values(groups)) for (const panel of panels.values()) panel.dispose();
  } });

  function open(scope, document = vscode.window.activeTextEditor?.document, column = vscode.window.activeTextEditor?.viewColumn) {
    if (!shouldScanDocument(document)) {
      vscode.window.setStatusBarMessage("Откройте расшифровку для вычитки.", 1800);
      return;
    }
    // The webview takes focus before its first render. Keep the same omission
    // as the counter without retaining a closed editor or an old caret line.
    const editor = vscode.window.activeTextEditor;
    if (editor?.document === document) {
      const all = getNavigableDocumentProblems(document, undefined, vscode.workspace.getConfiguration("typemate"));
      drafts.set(document, draftParagraphEnding(document, editor, all)?.key);
    }
    const panels = groups[scope];
    const existing = panels.get(document);
    if (existing) return existing.reveal();
    let html;
    try {
      html = reviewHtml();
    } catch (error) {
      console.warn("TypeMate: cannot load the review panel", error);
      void vscode.window.showErrorMessage("Не удалось загрузить панель вычитки. Повторите установку TypeMate и перезапустите VS Code.");
      return;
    }
    const sage = scope === "sage";
    const title = sage ? "ИИ-замечания" : "Остальные замечания";
    const file = path.basename(document.fileName);
    const panel = vscode.window.createWebviewPanel(`typemate.${scope}Review`, `${title} · ${file}`, column, {
      enableScripts: true, enableForms: false, localResourceRoots: [],
    });
    panels.set(document, panel);
    let nextId = 0;
    let revision = 0;
    let snapshot;
    let busy = false;
    let lastSkip;
    let loading;
    let ids = new Map();

    function render(message = "", error = false, reset = false) {
      if (document.isClosed || panels.get(document) !== panel || !panel.visible) return;
      const results = currentResults(document, sage, drafts.get(document));
      const { problems, progress } = results;
      const items = new Map();
      const nextIds = new Map();
      for (const problem of problems) {
        const id = ids.get(problem.key) ?? ++nextId;
        nextIds.set(problem.key, id);
        items.set(id, createReviewItem(document, problem, id, actions.dictionaryActions));
      }
      ids = nextIds;
      snapshot = { ...results, items };
      const waiting = !sage && results.revision === "loading";
      if (waiting && !loading) {
        loading = loadRussianSpellingDictionary().then(
          () => { if (!busy) render(); },
          () => { if (!busy) render("Словарь орфографии недоступен. Показаны остальные проверки.", true); },
        );
      }
      void panel.webview.postMessage({
        revision: ++revision, file, title, sage, rows: [...items.values()].map((item) => item.row),
        message, error, reset, version: results.version, waiting,
        active: progress.active, enabled: progress.visible, started: progress.started, paused: progress.paused,
        checked: !sage || (progress.completed && !progress.error), partial: Boolean(progress.error),
        canRestore: Boolean(lastSkip && lastSkip === getProblemSkipUndo(document)),
      });
    }

    function isCurrent(token) {
      if (!snapshot || token !== revision || !panel.active || panels.get(document) !== panel ||
          !shouldScanDocument(document)) return false;
      const current = currentResults(document, sage, drafts.get(document));
      return !current.progress.active && current.version === snapshot.version && current.revision === snapshot.revision &&
        current.problems.length === snapshot.problems.length &&
        current.problems.every((problem, index) => problem.key === snapshot.problems[index].key);
    }

    function stale() {
      render("Текст или результаты изменились. Список обновлён, выберите правки ещё раз.", true, true);
    }

    async function handle(message) {
      if (!message || busy) return;
      const { action, revision: token } = message;
      if (action === "ready") return render();
      if (!panel.active || document.isClosed || panels.get(document) !== panel) return;
      busy = true;
      try {
        const showText = () => vscode.window.showTextDocument(document, { viewColumn: column, preview: false });
        if (action === "return") return await showText();
        if (action === "switch") return open(sage ? "other" : "sage", document, column);
        if (action === "refresh" && !sage) return render();
        if (!isCurrent(token)) return stale();
        if (action === "scan" && sage && snapshot.progress.visible) {
          await showText();
          const config = vscode.workspace.getConfiguration("typemate");
          if (vscode.window.activeTextEditor?.document === document && !getSageScanProgress(document, config).active) {
            await toggleSageDocumentScan(document, config);
          }
          return;
        }
        if (action === "restore" && lastSkip && lastSkip === getProblemSkipUndo(document)) {
          if (!await restoreProblemSkip(document, lastSkip.signature, lastSkip)) return stale();
          lastSkip = undefined;
          return refresh("Пропуск отменён.");
        }
        const { ids: selected } = message;
        if (!Array.isArray(selected) || !selected.length || selected.length > snapshot.items.size ||
            (selected.length !== 1 && action !== "apply")) return stale();
        const items = [...new Set(selected)].map((id) => snapshot.items.get(id));
        if (items.length !== selected.length || items.some((item) => !item)) return stale();
        const [{ problem, dictionaries }] = items;
        if (action === "locate") {
          const target = await showText();
          if (target === vscode.window.activeTextEditor && document.version === snapshot.version) actions.select(target, problem);
          return;
        }
        if (items.some(({ row }) => row.changed)) return stale();
        if (action === "skip") {
          if (!await hideProblemInDocument(document, problem)) return stale();
          lastSkip = getProblemSkipUndo(document);
          return refresh("Совпадающие замечания скрыты в этом файле.");
        }
        if (action === "dictionary") {
          const option = Number.isInteger(message.index) && dictionaries[message.index];
          if (!option) return stale();
          const confirm = "Добавить";
          const answer = await vscode.window.showWarningMessage(option.title,
            { modal: true, detail: "Это повлияет на следующие проверки во всех файлах." }, confirm);
          if (answer !== confirm) return render();
          if (!isCurrent(token)) return stale();
          const result = await option.save();
          if (!result.ok) return render(result.message || "Не удалось сохранить запись.", true);
          clearDocumentProblemsCache();
          return refresh(result.message || "Запись добавлена в словарь.");
        }
        if (action !== "apply" && action !== "custom") return stale();
        const failure = await applyReviewEdits(document, items, message);
        if (failure) return render(failure, true);
        refresh(`Применено правок: ${items.length}. Для отмены нажмите Ctrl+Z в тексте.`);
      } catch (error) {
        console.warn("TypeMate: unable to complete the review action", error);
        render("Не удалось выполнить действие. Проверьте текст и повторите попытку.", true);
      } finally {
        busy = false;
      }
    }

    function refresh(message) {
      if (document.isClosed) return;
      getNavigationConfig().scheduleDocumentDecorationsUpdate(document, { immediate: true });
      actions.refresh();
      render(message);
    }

    const subscriptions = [
      panel.webview.onDidReceiveMessage(handle),
      panel.onDidChangeViewState(() => {
        if (panel.active && !busy) render();
      }),
      onDidChangeSageProblems(document, () => {
        if (!busy && panel.visible && snapshot?.version === document.version && !getSageScanProgress(document).active) {
          render();
        }
      }),
      vscode.workspace.onDidChangeTextDocument((event) => {
        if (event.document === document && event.contentChanges.length && !busy && panel.visible) {
          render("Текст изменился. Проверьте оставшиеся правки.", false, true);
        }
      }),
      vscode.workspace.onDidCloseTextDocument((closed) => {
        if (closed === document) panel.dispose();
      }),
    ];
    panel.onDidDispose(() => {
      panels.delete(document);
      subscriptions.forEach((sub) => sub.dispose());
    });
    panel.webview.html = html;
  }
  return open;
}

module.exports = { createProblemReview };
