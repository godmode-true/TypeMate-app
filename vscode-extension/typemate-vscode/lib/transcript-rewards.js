const crypto = require("crypto");
const fs = require("fs/promises");
const path = require("path");
const vscode = require("vscode");
const { getTypeMateDataDir } = require("./typemate-paths");
const { editorStatusBarMetrics } = require("./editor-status-bar");

const CHARACTERS_PER_REWARD = 1000;
const TENGE_PER_REWARD = 300;
const BOLD_DIGIT_ZERO = 0x1d7ec;
const TENGE_TENTHS_PER_CHARACTER = (TENGE_PER_REWARD * 10) / CHARACTERS_PER_REWARD;
const TRANSCRIPT_LANGUAGES = new Set(["plaintext", "markdown", "srt"]);
const CHARACTER_COUNT_LANGUAGES = new Set(["plaintext", "markdown", "javascript", "typescript", "python", "html", "css", "json", "text"]);
const CHARACTER_COUNT_SETTING = "characterCountEnabled";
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

function formatRewardAmount(characterCount) {
  const tenths = characterCount * TENGE_TENTHS_PER_CHARACTER;
  const whole = Math.floor(tenths / 10);
  const fraction = tenths % 10;
  return fraction ? `${whole},${fraction}` : String(whole);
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

async function publishReward(dataDir, earned, total, documentTenths, editorStatusBar) {
  const directory = path.join(dataDir, "transcript-reward-events");
  const file = path.join(directory, crypto.randomUUID() + ".signal");
  const temporary = file + ".tmp";
  await fs.mkdir(directory, { recursive: true });
  try {
    await fs.writeFile(temporary, [earned, total, documentTenths, ...editorStatusBar].join("\n"), { encoding: "utf8", flag: "wx" });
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
  countItem.command = TOGGLE_CHARACTER_COUNT_COMMAND;
  const incomeItem = vscode.window.createStatusBarItem("typemate.transcriptReward", vscode.StatusBarAlignment.Left, 5);
  incomeItem.name = "TypeMate · Доход";
  incomeItem.color = new vscode.ThemeColor("charts.green");
  const states = new WeakMap();
  let characterCountEnabled = isCharacterCountEnabled();
  let visibleStatistics;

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
    const hasSelectionCount = showCount && !editor.selection.isEmpty;
    const count = hasSelectionCount ? countRewardCharacters(document.getText(editor.selection)) : documentCount;
    const key = `${showCount ? count : ""}|${showIncome ? documentCount : ""}|${hasSelectionCount}|${supportsCount}`;
    if (key === visibleStatistics) {
      return;
    }
    visibleStatistics = key;

    const amount = showIncome ? formatRewardAmount(documentCount) : "";
    const boldAmount = amount.replace(/\d/g, (digit) => String.fromCodePoint(BOLD_DIGIT_ZERO + Number(digit)));
    const countText = showCount ? `СБП${hasSelectionCount ? " выделения" : ""}: ${count}` : "";
    const incomeText = showIncome ? `+${boldAmount} $(typemate-bold-tenge)${hasSelectionCount ? " за документ" : ""}` : "";
    const countLabel = showCount ? `Символов без пробелов ${hasSelectionCount ? "в выделении" : "в документе"} — ${count}` : "";
    const incomeLabel = showIncome ? `Доход за документ — ${amount} тенге` : "";
    const rate = showIncome ? "Ставка — 0,3 ₸ за символ без пробелов" : "";
    const toggleHint = supportsCount ? `Нажмите, чтобы ${showCount ? "скрыть" : "показать"} счётчик.` : "";

    const tooltip = [countLabel, incomeLabel, rate, toggleHint].filter(Boolean).join("\n");
    if (showCount) {
      countItem.text = countText;
      countItem.tooltip = tooltip;
      countItem.accessibilityInformation = { label: countLabel, role: "button" };
      countItem.show();
    } else {
      countItem.hide();
    }
    if (showIncome) {
      incomeItem.text = incomeText;
      incomeItem.tooltip = tooltip;
      incomeItem.command = supportsCount ? TOGGLE_CHARACTER_COUNT_COMMAND : undefined;
      incomeItem.accessibilityInformation = { label: incomeLabel, role: supportsCount ? "button" : undefined };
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
        await publishReward(dataDir, result.earned * TENGE_PER_REWARD, nextLevel * TENGE_PER_REWARD,
          characterCount * TENGE_TENTHS_PER_CHARACTER, editorStatusBarMetrics(document));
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
      if (event.affectsConfiguration(`typemate.${CHARACTER_COUNT_SETTING}`)
        || event.affectsConfiguration("liveWordCount.enabled")) {
        characterCountEnabled = isCharacterCountEnabled();
        updateStatistics(vscode.window.activeTextEditor);
      }
    }),
    vscode.commands.registerCommand(TOGGLE_CHARACTER_COUNT_COMMAND, () => {
      const configuration = vscode.workspace.getConfiguration("typemate");
      const setting = configuration.inspect(CHARACTER_COUNT_SETTING);
      const target = setting?.workspaceValue === undefined
        ? vscode.ConfigurationTarget.Global
        : vscode.ConfigurationTarget.Workspace;
      return configuration.update(CHARACTER_COUNT_SETTING, !characterCountEnabled, target);
    }),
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
