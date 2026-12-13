const crypto = require("crypto");
const fs = require("fs/promises");
const path = require("path");
const vscode = require("vscode");
const { getTypeMateDataDir } = require("./typemate-paths");
const { editorStatusBarMetrics, sendCharacterCountFeedback } = require("./editor-status-bar");

const CHARACTERS_PER_REWARD = 1000;
const DEFAULT_RATE_TIYN = 30000;
const MAX_RATE_TIYN = 100000000;
const RATE_SETTING = "transcriptRatePerThousand";
const CONFIGURE_RATE_COMMAND = "typemate.configureTranscriptRate";
const BOLD_DIGIT_ZERO = 0x1d7ec;
const TRANSCRIPT_LANGUAGES = new Set(["plaintext", "markdown", "srt"]);
const CHARACTER_COUNT_LANGUAGES = new Set([...TRANSCRIPT_LANGUAGES, "javascript", "typescript", "python", "html", "css", "json", "text"]);
const CHARACTER_COUNT_SETTING = "characterCountEnabled";
const COPY_CHARACTER_COUNT_COMMAND = "typemate.copyCharacterCount";
const TOGGLE_CHARACTER_COUNT_COMMAND = "typemate.toggleCharacterCount";

function countRewardCharacters(text) {
  return text.replace(/\s/g, "").length;
}

function isRewardDocument(document) {
  return document && TRANSCRIPT_LANGUAGES.has(document.languageId)
    && (document.uri.scheme === "file" || document.uri.scheme === "untitled");
}

function indexRewardCharacters(document) {
  const lineCounts = document.getText().split(/\r\n|[\r\n]/u).map(countRewardCharacters);
  return {
    lineCounts,
    count: lineCounts.reduce((sum, length) => sum + length, 0),
    version: document.version,
  };
}

function updateRewardCharacterIndex(index, document, contentChanges) {
  if (!index || index.version + 1 !== document.version || contentChanges.length !== 1) {
    return indexRewardCharacters(document);
  }
  const { range, rangeLength, text } = contentChanges[0];
  const first = range.start.line;
  const oldLineCount = range.end.line - first + 1;
  const newLineCount = document.lineCount - index.lineCounts.length + oldLineCount;
  if (newLineCount < 1 || newLineCount > 256 || oldLineCount > 256) {
    return indexRewardCharacters(document);
  }
  const removed = index.lineCounts.slice(first, first + oldLineCount);
  const added = [];
  if (rangeLength === 0 && newLineCount === 1) {
    added.push(removed[0] + countRewardCharacters(text));
  } else {
    for (let line = first; line < first + newLineCount; line += 1) {
      added.push(countRewardCharacters(document.lineAt(line).text));
    }
  }
  index.lineCounts.splice(first, oldLineCount, ...added);
  index.count += added.reduce((sum, length) => sum + length, 0)
    - removed.reduce((sum, length) => sum + length, 0);
  index.version = document.version;
  return index;
}

function parseRateTiyn(value) {
  const match = /^(\d+|\d{1,3}(?:[ \u00a0\u202f]\d{3})+)(?:[.,](\d{1,2}))?$/u.exec(value.trim());
  if (!match) return;
  const tiyn = Number(match[1].replace(/\s/gu, "")) * 100 + Number((match[2] || "").padEnd(2, "0"));
  return tiyn > 0 && tiyn <= MAX_RATE_TIYN ? tiyn : undefined;
}

function readRateTiyn() {
  const value = vscode.workspace.getConfiguration("typemate").get(RATE_SETTING);
  return (typeof value === "number" && parseRateTiyn(String(value))) || DEFAULT_RATE_TIYN;
}

function amountTiyn(count, rate) {
  // Round once for the entire document. Splitting off complete thousands keeps
  // even large transcripts within safe integer precision before division.
  return Math.floor(count / CHARACTERS_PER_REWARD) * rate
    + Math.round((count % CHARACTERS_PER_REWARD) * rate / CHARACTERS_PER_REWARD);
}

function formatTenge(tiyn) {
  const fraction = String(tiyn % 100).padStart(2, "0").replace(/0+$/u, "");
  return String(Math.floor(tiyn / 100)) + (fraction ? `,${fraction}` : "");
}

function formatRewardAmount(characterCount, rate = DEFAULT_RATE_TIYN) {
  return formatTenge(amountTiyn(characterCount, rate));
}

function setCharacterCountEnabled(enabled) {
  const configuration = vscode.workspace.getConfiguration("typemate");
  const setting = configuration.inspect(CHARACTER_COUNT_SETTING);
  const target = setting?.workspaceValue === undefined
    ? vscode.ConfigurationTarget.Global
    : vscode.ConfigurationTarget.Workspace;
  return configuration.update(CHARACTER_COUNT_SETTING, enabled, target);
}

function configureRate(rate, count, showCounter) {
  const input = vscode.window.createInputBox();
  const reset = { iconPath: new vscode.ThemeIcon("discard"), tooltip: "Вернуть 300 ₸ за 1 000 СБП" };
  const restoreCount = { iconPath: new vscode.ThemeIcon("eye"), tooltip: "Показать счётчик СБП" };
  input.title = "Ставка за 1 000 символов без пробелов, ₸";
  input.placeholder = "Например, 350 или 425,50";
  input.buttons = showCounter ? [restoreCount, reset] : [reset];
  function preview(value) {
    const next = parseRateTiyn(value);
    input.validationMessage = next ? undefined : "Введите ставку от 0,01 до 1 000 000 ₸. До двух знаков после запятой.";
    input.prompt = next && count !== undefined
      ? `За весь документ · ${count.toLocaleString("ru-RU")} СБП → ${formatRewardAmount(count, next)} ₸`
      : "Ставка применяется ко всем расшифровкам в этом профиле.";
  }
  function fill(value) {
    input.value = formatTenge(value);
    input.valueSelection = [0, input.value.length];
    preview(input.value);
  }
  fill(rate);
  return new Promise((resolve) => {
    input.onDidHide(() => {
      input.dispose();
      resolve();
    });
    input.onDidChangeValue(preview);
    input.onDidTriggerButton(async (button) => {
      if (button === reset) fill(DEFAULT_RATE_TIYN);
      if (button === restoreCount) {
        try {
          await setCharacterCountEnabled(true);
          input.buttons = [reset];
        } catch {
          input.validationMessage = "Не удалось показать счётчик. Проверьте настройки VS Code.";
        }
      }
    });
    input.onDidAccept(async () => {
      const next = parseRateTiyn(input.value);
      if (!next || input.busy) return;
      if (next === rate) return input.hide();
      input.enabled = false;
      input.busy = true;
      try {
        await vscode.workspace.getConfiguration("typemate").update(
          RATE_SETTING, next === DEFAULT_RATE_TIYN ? undefined : next / 100, vscode.ConfigurationTarget.Global,
        );
        input.hide();
      } catch {
        input.busy = false;
        input.enabled = true;
        input.validationMessage = "Не удалось сохранить ставку. Проверьте настройки VS Code и повторите попытку.";
      }
    });
    input.show();
  });
}

async function rewardDirectory(dataDir, uri) {
  const filePath = path.normalize(uri.fsPath);
  const fileKey = process.platform === "win32" ? filePath.toLowerCase() : filePath;
  const key = crypto.createHash("sha256").update(fileKey).digest("hex");
  const directory = path.join(dataDir, "transcript-rewards", key);
  // Windows can create a different transcript at a path used by an older recording.
  try {
    const { birthtimeMs } = await fs.stat(filePath);
    if (birthtimeMs > 0) {
      return path.join(directory, `created-${Math.floor(birthtimeMs)}`);
    }
  } catch (error) {
    if (error.code !== "ENOENT") {
      throw error;
    }
  }
  return directory;
}

async function readRewardLevel(directory) {
  try {
    const entries = await fs.readdir(directory, { withFileTypes: true });
    let level = 0;
    for (const entry of entries) {
      const value = Number(entry.name);
      if (entry.isFile() && Number.isSafeInteger(value) && String(value) === entry.name) {
        level = Math.max(level, value);
      }
    }
    return level;
  } catch (error) {
    if (error.code === "ENOENT") {
      return 0;
    }
    throw error;
  }
}

async function claimRewardLevel(directory, level) {
  try {
    // Exclusive creation makes each threshold earnable once across editor windows.
    await fs.writeFile(path.join(directory, String(level)), "", { flag: "wx" });
    return true;
  } catch (error) {
    if (error.code === "EEXIST") {
      return false;
    }
    throw error;
  }
}

async function recordRewardLevels(directory, nextLevel, announce) {
  const previousLevel = await readRewardLevel(directory);
  if (nextLevel <= previousLevel) {
    return { level: previousLevel, earned: 0 };
  }

  await fs.mkdir(directory, { recursive: true });
  if (!announce) {
    // Opening a document is a silent baseline and needs only the highest marker.
    await claimRewardLevel(directory, nextLevel);
    return { level: nextLevel, earned: 0 };
  }

  let earned = 0;
  for (let level = previousLevel + 1; level <= nextLevel; level += 1) {
    if (await claimRewardLevel(directory, level)) {
      earned += 1;
    }
  }
  return { level: nextLevel, earned };
}

async function publishReward(dataDir, levels, characterCount, rate, editorStatusBar) {
  const directory = path.join(dataDir, "transcript-reward-events");
  const file = path.join(directory, crypto.randomUUID() + ".signal");
  const temporary = file + ".tmp";
  const documentTiyn = amountTiyn(characterCount, rate);
  // Older desktop builds accept only 300 ₸ milestones and tenths of a tenge.
  const amounts = rate === DEFAULT_RATE_TIYN
    ? [levels * rate / 100, Math.floor(characterCount / CHARACTERS_PER_REWARD) * rate / 100, documentTiyn / 10]
    : ["v2", rate, levels, documentTiyn];
  await fs.mkdir(directory, { recursive: true });
  try {
    await fs.writeFile(temporary, [...amounts, ...editorStatusBar].join("\n"), { encoding: "utf8", flag: "wx" });
    await fs.rename(temporary, file);
  } finally {
    await fs.rm(temporary, { force: true });
  }
}

function isCharacterCountEnabled() {
  const setting = vscode.workspace.getConfiguration("typemate").inspect(CHARACTER_COUNT_SETTING);
  // Preserve the previous preference when the bundled Live Word Count is replaced.
  return setting?.workspaceValue ?? setting?.globalValue
    ?? vscode.workspace.getConfiguration("liveWordCount").get("enabled", setting?.defaultValue ?? true);
}

function registerTranscriptRewards(context) {
  const dataDir = getTypeMateDataDir();
  const countItem = vscode.window.createStatusBarItem("typemate.transcriptCharacterCount", vscode.StatusBarAlignment.Left, 5.1);
  countItem.name = "TypeMate · СБП";
  countItem.command = COPY_CHARACTER_COUNT_COMMAND;
  const incomeItem = vscode.window.createStatusBarItem("typemate.transcriptReward", vscode.StatusBarAlignment.Left, 5);
  incomeItem.name = "TypeMate · Доход";
  incomeItem.color = new vscode.ThemeColor("charts.green");
  incomeItem.command = CONFIGURE_RATE_COMMAND;
  const states = new WeakMap();
  let characterCountEnabled = isCharacterCountEnabled();
  let rateTiyn = readRateTiyn();
  let visibleStatistics;
  let copyTimer;

  function showCountFeedback(copied) {
    clearTimeout(copyTimer);
    if (visibleStatistics?.count === undefined) return;
    const { countLabel } = visibleStatistics;
    const hint = copied
      ? "Количество СБП скопировано в буфер обмена."
      : "Нажмите, чтобы скопировать количество СБП в буфер обмена.";
    countItem.color = copied ? incomeItem.color : undefined;
    countItem.tooltip = `${countLabel}\n${hint}`;
    countItem.accessibilityInformation = { label: `${countLabel}. ${hint}`, role: "button" };
    if (copied) copyTimer = setTimeout(() => showCountFeedback(false), 1100);
  }

  async function copyCharacterCount() {
    // Copy the same snapshot the user clicked, including a zero or a sum of selections.
    const snapshot = visibleStatistics;
    if (snapshot?.count === undefined) return;
    const document = vscode.window.activeTextEditor?.document;
    try {
      await vscode.env.clipboard.writeText(String(snapshot.count));
    } catch {
      if (snapshot === visibleStatistics) showCountFeedback(false);
      vscode.window.setStatusBarMessage("Не удалось скопировать число СБП. Повторите попытку.", 2400);
      return;
    }
    if (snapshot === visibleStatistics && document === vscode.window.activeTextEditor?.document) {
      showCountFeedback(true);
      void sendCharacterCountFeedback(document, snapshot.count);
    }
  }

  function getState(document) {
    let state = states.get(document);
    if (!state) {
      state = { index: indexRewardCharacters(document), level: 0, queuedLevel: -1, work: Promise.resolve() };
      states.set(document, state);
    }
    return state;
  }

  function getCurrentState(document) {
    const state = getState(document);
    if (state.index.version !== document.version) {
      state.index = indexRewardCharacters(document);
    }
    return state;
  }

  function supportsCharacterCount(document) {
    return CHARACTER_COUNT_LANGUAGES.has(document?.languageId);
  }

  function updateStatistics(editor) {
    const document = editor?.document;
    const supportsCount = supportsCharacterCount(document);
    const showCount = characterCountEnabled && supportsCount;
    const showIncome = isRewardDocument(document);
    if (!showCount && !showIncome) {
      countItem.hide();
      incomeItem.hide();
      visibleStatistics = undefined;
      return;
    }

    const documentCount = getCurrentState(document).index.count;
    const selections = showCount ? (editor.selections || [editor.selection]).filter((range) => !range.isEmpty) : [];
    const hasSelectionCount = selections.length > 0;
    const count = hasSelectionCount
      ? selections.reduce((sum, range) => sum + countRewardCharacters(document.getText(range)), 0)
      : documentCount;
    const key = `${showCount ? count : ""}|${showIncome ? documentCount : ""}|${selections.length}|${supportsCount}|${rateTiyn}`;
    if (key === visibleStatistics?.key) {
      return;
    }

    const amount = showIncome ? formatRewardAmount(documentCount, rateTiyn) : "";
    const boldAmount = amount.replace(/\d/g, (digit) => String.fromCodePoint(BOLD_DIGIT_ZERO + Number(digit)));
    const scope = selections.length > 1 ? " выделений" : hasSelectionCount ? " выделения" : "";
    const countText = showCount ? `СБП${scope}: ${count}` : "";
    const incomeText = showIncome ? `+${boldAmount} $(typemate-bold-tenge)${hasSelectionCount ? " за документ" : ""}` : "";
    const countScope = selections.length > 1 ? "в выделенных фрагментах" : hasSelectionCount ? "в выделении" : "в документе";
    const countLabel = showCount ? `Символов без пробелов ${countScope} — ${count}` : "";
    const incomeLabel = showIncome ? `Доход за документ — ${amount} тенге` : "";
    visibleStatistics = { key, count: showCount ? count : undefined, countLabel };
    if (showCount) {
      countItem.text = countText;
      showCountFeedback(false);
      countItem.show();
    } else {
      countItem.hide();
    }
    if (showIncome) {
      const rate = `Ставка — ${formatTenge(rateTiyn)} ₸ за 1 000 СБП`;
      const hint = showCount ? "Нажмите, чтобы изменить ставку." : "Нажмите, чтобы изменить ставку или показать счётчик.";
      incomeItem.text = incomeText;
      incomeItem.tooltip = `${incomeLabel}\nСимволов без пробелов в документе — ${documentCount}\n${rate}\n${hint}`;
      incomeItem.accessibilityInformation = { label: `${incomeLabel}. ${rate}. Изменить ставку`, role: "button" };
      incomeItem.show();
    } else {
      incomeItem.hide();
    }
  }

  function queueRewardUpdate(document, state, announce) {
    const characterCount = state.index.count;
    const nextLevel = Math.floor(characterCount / CHARACTERS_PER_REWARD);
    if (nextLevel <= state.queuedLevel) {
      return;
    }
    state.queuedLevel = nextLevel;
    state.work = state.work.then(async () => {
      const directory = document.uri.scheme === "file"
        ? (state.directory ??= await rewardDirectory(dataDir, document.uri))
        : null;
      const result = directory
        ? await recordRewardLevels(directory, nextLevel, announce)
        : { level: Math.max(state.level, nextLevel), earned: announce ? Math.max(0, nextLevel - state.level) : 0 };
      state.level = Math.max(state.level, result.level);
      state.queuedLevel = Math.max(state.level, state.queuedLevel);
      if (result.earned > 0) {
        await publishReward(dataDir, result.earned, characterCount, rateTiyn, editorStatusBarMetrics(document));
      }
    }).catch((error) => {
      if (state.queuedLevel === nextLevel) {
        state.queuedLevel = state.level;
      }
      console.warn("TypeMate: could not update document rewards", error);
    });
  }

  function onActiveEditor(editor) {
    const document = editor?.document;
    if (isRewardDocument(document)) {
      queueRewardUpdate(document, getCurrentState(document), false);
    }
    updateStatistics(editor);
  }

  context.subscriptions.push(
    vscode.window.onDidChangeActiveTextEditor(onActiveEditor),
    vscode.workspace.onDidOpenTextDocument((document) => {
      const editor = vscode.window.activeTextEditor;
      if (editor?.document === document) {
        onActiveEditor(editor);
      }
    }),
    vscode.workspace.onDidChangeTextDocument((event) => {
      const { document, contentChanges } = event;
      const editor = vscode.window.activeTextEditor;
      if (!contentChanges.length || document !== editor?.document) {
        return;
      }
      const rewardDocument = isRewardDocument(document);
      if (!rewardDocument && !(characterCountEnabled && supportsCharacterCount(document))) {
        return;
      }
      const state = getState(document);
      if (state.index.version !== document.version) {
        state.index = updateRewardCharacterIndex(state.index, document, contentChanges);
      }
      if (rewardDocument) {
        queueRewardUpdate(document, state, vscode.window.state.focused && event.reason === undefined);
      }
      updateStatistics(editor);
    }),
    vscode.window.onDidChangeTextEditorSelection(({ textEditor }) => {
      if (textEditor === vscode.window.activeTextEditor) {
        updateStatistics(textEditor);
      }
    }),
    vscode.workspace.onDidChangeConfiguration((event) => {
      if (event.affectsConfiguration(`typemate.${RATE_SETTING}`)
        || event.affectsConfiguration(`typemate.${CHARACTER_COUNT_SETTING}`)
        || event.affectsConfiguration("liveWordCount.enabled")) {
        characterCountEnabled = isCharacterCountEnabled();
        rateTiyn = readRateTiyn();
        updateStatistics(vscode.window.activeTextEditor);
      }
    }),
    vscode.commands.registerCommand(COPY_CHARACTER_COUNT_COMMAND, copyCharacterCount),
    vscode.commands.registerCommand(TOGGLE_CHARACTER_COUNT_COMMAND, () => setCharacterCountEnabled(!characterCountEnabled)),
    vscode.commands.registerCommand(CONFIGURE_RATE_COMMAND, () => {
      const document = vscode.window.activeTextEditor?.document;
      const count = isRewardDocument(document) ? getCurrentState(document).index.count : undefined;
      return configureRate(rateTiyn, count, !characterCountEnabled);
    }),
    { dispose() { visibleStatistics = undefined; clearTimeout(copyTimer); } },
    countItem,
    incomeItem,
  );
  onActiveEditor(vscode.window.activeTextEditor);
}

module.exports = {
  countRewardCharacters,
  formatRewardAmount,
  indexRewardCharacters,
  updateRewardCharacterIndex,
  rewardDirectory,
  recordRewardLevels,
  registerTranscriptRewards,
};
