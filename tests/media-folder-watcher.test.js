const fs = require("fs");
const os = require("os");
const path = require("path");
const test = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");

const repoRoot = path.resolve(__dirname, "..");
const { readJobManagerSource } = require("./lib/job-manager-source");

function readSource(relativePath) {
  return fs.readFileSync(path.join(repoRoot, relativePath), "utf8");
}

test("media folder watcher auto-starts pipeline for new files", () => {
  const watcherSource = readSource("includes/media_folder_watcher.ahk");
  assert.match(watcherSource, /StartPipelineForFile\(/u);
  assert.match(watcherSource, /JobManager\.CreateFromPath\(path, false, "Найден автоматически"\)/u);
  assert.match(watcherSource, /MediaFolderWatcher_OnScan/u);
  assert.match(watcherSource, /startupSnapshot/u);
  assert.match(watcherSource, /SchedulePending\(0\)/u);
  assert.match(watcherSource, /SetTimer\(this\.pendingCallback, -1\)/u);
  assert.doesNotMatch(watcherSource, /MediaPromptDialog/u);
  assert.doesNotMatch(watcherSource, /scanCallback/u);
});

test("media folder watcher processes files strictly one at a time", () => {
  const watcherSource = readSource("includes/media_folder_watcher.ahk");
  assert.match(watcherSource, /queueOrder/u);
  assert.match(watcherSource, /QueueHeadKey\(/u);
  assert.match(watcherSource, /EvaluateCandidate\(headKey, candidate, now, true\)/u);
  assert.match(watcherSource, /maxPipelineAttempts/u);
  assert.match(watcherSource, /SchedulePipelineRetry\(/u);
  assert.match(watcherSource, /pipelineRetryBaseMs/u);
});

test("media folder watcher ignores pipeline-generated media files", () => {
  const watcherSource = readSource("includes/media_folder_watcher.ahk");
  const appUtilSource = readSource("includes/app_util.ahk");
  assert.match(watcherSource, /IsWatchableMediaFile/u);
  assert.match(appUtilSource, /IsPipelineGeneratedMediaFile/u);
  assert.match(appUtilSource, /"_enhanced"/u);
});

test("media folder watcher supports AVCHD MTS files and queues existing files once after format update", () => {
  const watcherSource = readSource("includes/media_folder_watcher.ahk");
  const appUtilSource = readSource("includes/app_util.ahk");
  assert.match(appUtilSource, /m2t\|m2ts[\s\S]*mts/u);
  assert.match(appUtilSource, /\*\.m2t; \*\.m2ts;[\s\S]*\*\.mts/u);
  assert.match(appUtilSource, /static PlaybackConversionVideoExtensionsPattern\(\)/u);
  assert.match(appUtilSource, /static IsPlaybackConversionVideoFile\(path\)/u);
  assert.match(watcherSource, /supportedFormatsRevision := "mts-video-v1"/u);
  assert.match(watcherSource, /previousFormatsRevision != this\.supportedFormatsRevision/u);
  assert.match(watcherSource, /ShouldQueueExistingAfterFormatUpdate\(A_LoopFileFullPath\)/u);
  assert.match(watcherSource, /AppUtil\.IsPlaybackConversionVideoFile\(path\)/u);
});

test("media folder watcher scans only the selected folder", () => {
  const watcherSource = readSource("includes/media_folder_watcher.ahk");
  assert.match(watcherSource, /WatchFolder\(this\.watchFolder, MediaFolderWatcher_OnFolderChange, false,/u);
  assert.match(watcherSource, /Loop Files this\.watchFolder "\\\*\.\*", "F"/u);
  assert.match(watcherSource, /static IsPathInWatchFolder\(path\)/u);
  assert.match(watcherSource, /SplitPath\(path, , &parentDir\)/u);
  assert.doesNotMatch(watcherSource, /Loop Files this\.watchFolder "\\\*\.\*", "FR"/u);
  assert.doesNotMatch(watcherSource, /IsPathUnderWatchFolder/u);
});

test("auto-detected media uses transcription setup dialog", () => {
  const watcherSource = readSource("includes/media_folder_watcher.ahk");
  const jobsSource = readJobManagerSource();
  assert.match(watcherSource, /CreateFromPath\(path, false, "Найден автоматически"\)/u);
  assert.match(jobsSource, /TranscriptionSetupDialog\.Prompt\(fileName, this\.DefaultTranscriptionSetup\(\), sourcePath, contextNote\)/u);
  assert.doesNotMatch(watcherSource, /StartPipelineForFile[\s\S]*?BeginNativeDialog/u);
});

test("dashboard exposes single media watcher toggle", () => {
  const panelsSource = readSource("includes/dashboard_panels.ahk");
  const bridgeSource = readSource("includes/dashboard_bridge.ahk");
  assert.match(panelsSource, /mediaWatcherEnabled/u);
  assert.match(panelsSource, /без подпапок|без вложенных подпапок/u);
  assert.match(panelsSource, /Сканируется только эта папка/u);
  assert.match(panelsSource, /Расшифровать через ИИ/u);
  assert.doesNotMatch(panelsSource, /mediaWatcherAutoStartPipeline/u);
  assert.doesNotMatch(bridgeSource, /mediaWatcherAutoStartPipeline/u);
});

test("media watcher defaults off and migrates to intent-based entry", () => {
  const watcherSource = readSource("includes/media_folder_watcher.ahk");
  assert.match(watcherSource, /static enabled := false/u);
  assert.match(watcherSource, /ReadBool\("enabled", false\)/u);
  assert.match(watcherSource, /MigrateToIntentEntry/u);
  assert.match(watcherSource, /intentEntryMigration/u);
  assert.match(watcherSource, /stableDelayMs := 800/u);
  assert.match(watcherSource, /FILE_SHARE_READ only/u);
});

test("explorer context menu starts transcription via --transcribe", () => {
  const shellSource = readSource("includes/shell_context_menu.ahk");
  const launchSource = readSource("includes/app_launch.ahk");
  const appSource = readSource("TypeMate.ahk");
  assert.match(appSource, /shell_context_menu\.ahk/u);
  assert.match(shellSource, /Расшифровать через ИИ/u);
  assert.match(shellSource, /static LaunchCommand\(action := "--transcribe"\)/u);
  assert.match(shellSource, / action ' "%1"'/u);
  assert.match(appSource, /--create-text[\s\S]*ShellContextMenu\.CreateCompanionText\(A_Args\[2\]\)/u);
  assert.match(shellSource, /SystemFileAssociations/u);
  assert.match(shellSource, /RegWrite\(icon, "REG_SZ", keyPath, "Icon"\)/u);
  assert.match(shellSource, /static IconPath\(\)/u);
  assert.match(shellSource, /AppPaths\.AppIconPath\(\)/u);
  assert.match(shellSource, /ApplyWin11ContextMenu/u);
  assert.match(shellSource, /register-win11-context-menu\.ps1/u);
  assert.match(shellSource, /-ExternalLocation/u);
  assert.match(launchSource, /LaunchTranscribePath/u);
  assert.match(launchSource, /ScheduleTranscribeLaunch/u);
  const launch = launchSource.slice(launchSource.indexOf("static ScheduleTranscribeLaunch("), launchSource.indexOf("static ScheduleDeleteJob("));
  assert.match(launch, /CreateFromPath\(mediaPath, true\)/u);
  assert.doesNotMatch(launch, /Dashboard\.Open\(\)/u);
  assert.match(launchSource, /backgroundAction := .*this\.transcribePath != ""/u);
  assert.match(launchSource, /this\.openDashboardOnStart := this\.mode = "open" && !backgroundAction/u);
  assert.match(launchSource, /DrainPendingInstanceSignals/u);
  assert.match(launchSource, /FindReceiver\(2000\)/u);
  assert.match(launchSource, /TranscribeSignalPath/u);
});

const ahkExe = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");

test("normalizing a valid media folder keeps the selection instead of falling back to Desktop", {
  skip: process.platform !== "win32" || !fs.existsSync(ahkExe),
}, (t) => {
  const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), "typemate media "));
  t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
  const script = path.join(folder, "folder.ahk");
  fs.writeFileSync(script, "\uFEFF" + String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${path.join(repoRoot, "includes/media_folder_watcher.ahk")}
FileAppend(MediaFolderWatcher.NormalizeWatchFolder(A_ScriptDir), "*", "UTF-8-RAW")
ExitApp()
`);
  const result = spawnSync(ahkExe, ["/ErrorStdOut=UTF-8", script], {
    encoding: "utf8", timeout: 10000, windowsHide: true,
  });
  assert.equal(result.status, 0, result.error?.message || result.stderr);
  // Windows may give the runner a short (8.3) TEMP path. Compare directory identity.
  const expected = fs.statSync(folder, { bigint: true });
  const actual = fs.statSync(result.stdout, { bigint: true });
  assert.deepEqual([actual.dev, actual.ino], [expected.dev, expected.ino]);
});

test("focus group and interview create the matching companion introduction and preserve existing text", {
  skip: process.platform !== "win32" || !fs.existsSync(ahkExe),
}, () => {
  const tempRoot = fs.realpathSync(os.tmpdir());
  const folder = fs.mkdtempSync(path.join(tempRoot, "typemate-companion-text-"));
  const moderator = "Вступление модератора.\r\n\r\n";
  const interviewer = "Вступление интервьюера.\r\n\r\n";
  const cases = [
    ["Запись 17.00_enhanced.mp4", "Запись 17.00.txt", "--create-text", null, moderator],
    ["Фокус-группа_ENCHANCED.wav", "Фокус-группа.txt", "--create-text-interview", moderator, moderator],
    ["Интервью_enhanced_enchanced.mp4", "Интервью.txt", "--create-text-interview", null, interviewer],
    ["Интервью_enhanced на выезде.mp4", "Интервью_enhanced на выезде.txt", "--create-text", null, moderator],
    ["Пустой файл.wav", "Пустой файл.txt", "--create-text-interview", "", ""],
  ];
  try {
    for (const [media, text, command, contents, expected] of cases) {
      const input = path.join(folder, media);
      const output = path.join(folder, text);
      fs.writeFileSync(input, "");
      if (contents !== null) fs.writeFileSync(output, contents);
      const result = spawnSync(ahkExe, ["/ErrorStdOut", path.join(repoRoot, "TypeMate.ahk"), command, input], {
        cwd: repoRoot, encoding: "utf8", timeout: 15000, windowsHide: true,
      });
      assert.equal(result.status, 0, result.error?.message || result.stderr);
      assert.equal(fs.readFileSync(output, "utf8"), expected);
    }
    assert.deepEqual(fs.readdirSync(folder).filter((name) => path.extname(name) === ".txt").sort(),
      cases.map(([, expected]) => expected).sort());
  } finally {
    assert.equal(path.dirname(fs.realpathSync(folder)), tempRoot);
    fs.rmSync(folder, { recursive: true, force: true });
  }
});

test("finished transcripts can be saved separately from the TypeMate recording", () => {
  const jobActionsSource = readSource("vscode-extension/typemate-vscode/lib/typemate-job-actions.js");
  const sageProblemsSource = readSource("vscode-extension/typemate-vscode/lib/sage-correction-problems.js");
  const registrySource = readSource("vscode-extension/typemate-vscode/lib/extension-module-registry.js");

  assert.match(jobActionsSource, /exportFinishedTranscript[\s\S]+showSaveDialog\(/u);
  assert.match(jobActionsSource, /fs\.promises\.open\(output, "wx"\)/u);
  assert.doesNotMatch(sageProblemsSource, /promptDeleteMediaAfterSage|requestTypeMateDeleteJob/u);
  assert.match(registrySource, /"typemate-job-actions"/u);
});

test("vscode status bar can request TypeMate job pause resume and stop", () => {
  const launchSource = readSource("includes/app_launch.ahk");
  const jobActionsSource = readSource("vscode-extension/typemate-vscode/lib/typemate-job-actions.js");
  const activateSource = readSource("vscode-extension/typemate-vscode/lib/extension-activate.js");

  assert.match(launchSource, /ConsumeJobActionSignal/u);
  assert.match(launchSource, /JobActionSignalPath/u);
  assert.match(launchSource, /job-action\.signal/u);
  assert.match(launchSource, /IsAllowedJobActionSignal/u);
  assert.match(launchSource, /pausePolishJob.*polishJobSubtitle.*stopJob.*resumeJob/su);
  assert.match(launchSource, /ScheduleJobAction/u);
  assert.match(launchSource, /DashboardBridge\.HandleActionMessage/u);
  assert.match(launchSource, /wParam = 6/u);
  assert.match(jobActionsSource, /requestTypeMateJobAction/u);
  assert.match(jobActionsSource, /ALLOWED_JOB_ACTIONS/u);
  assert.match(activateSource, /requestTypeMateJobAction:\s*d\.requestTypeMateJobAction/u);
});

test("find-replace hotkey works only in VS Code typing context", () => {
  const launchSource = readSource("includes/hotkeys.ahk");
  const dialogSource = readSource("includes/find_replace_dialog.ahk");
  const cleanupSource = readSource("includes/job_manager/transcript_cleanup.ahk");
  const appSource = readSource("TypeMate.ahk");
  const reloadSource = readSource("vscode-extension/typemate-vscode/lib/subtitle-reload.js");
  const registrySource = readSource("vscode-extension/typemate-vscode/lib/extension-module-registry.js");
  const activateSource = readSource("vscode-extension/typemate-vscode/lib/extension-activate.js");
  const panelsSource = readSource("includes/dashboard_panels.ahk");
  const transcriptScriptSource = readSource("includes/dashboard_script_transcript.ahk");
  const searchInputsSource = readSource("includes/dashboard_script_search_inputs.ahk");
  const bridgeSource = readSource("includes/dashboard_bridge.ahk");
  const nameInputSource = readSource("includes/name_input_dialog.ahk");
  const uiWebViewSource = readSource("includes/ui_webview.ahk");
  const dashboardScriptSource = readSource("includes/dashboard_script.ahk");
  const dashboardRuntimeSource = readSource("includes/dashboard_script_runtime.ahk");

  assert.match(appSource, /find_replace_dialog\.ahk/u);
  assert.match(launchSource, /id: "findReplaceTranscript"/u);
  assert.match(launchSource, /defaultBinding: "\^!F"/u);
  assert.match(launchSource, /context: "typingOrFindReplaceDialog"/u);
  assert.match(dialogSource, /class FindReplaceDialog/u);
  assert.match(dialogSource, /CollectActiveSubtitleSearchText/u);
  assert.match(dialogSource, /findSuggestions/u);
  assert.match(dialogSource, /replaceSuggestions/u);
  assert.match(dialogSource, /search-option/u);
  assert.doesNotMatch(dialogSource, /data-option='wholeWord'/u);
  assert.match(dialogSource, /Quick rules always use whole-word matching[\s\S]*?advanced dashboard editor[\s\S]*?options\.wholeWord = true;/u);
  assert.match(dialogSource, /data-option='preserveCase'/u);
  assert.match(dialogSource, /data-option='exactForm'[\s\S]*?>1<\/button>/u);
  assert.match(dialogSource, /data-option='singleForm'[\s\S]*?>1<\/button>/u);
  assert.doesNotMatch(dialogSource, /data-option='regex'/u);
  assert.match(dialogSource, /Похожие в документе/u);
  assert.match(
    dialogSource,
    /static ApplyMeasuredSize[\s\S]*?anchor :=[\s\S]*?"center"[\s\S]*?NameInputDialog\.ResizeClientAtomic\(/u,
  );
  assert.match(nameInputSource, /static ResizeClientAtomic\(/u);
  assert.match(nameInputSource, /DllCall\("SetWindowPos"[\s\S]*?targetWindowWidth[\s\S]*?targetWindowHeight/u);
  assert.match(dialogSource, /Произвести замену/u);
  assert.match(dialogSource, /Добавить в автозамены/u);
  assert.match(
    dialogSource,
    /NameInputDialog\.ShowPrepared\(dialog, this\.ContentWidth\(\), this\.ContentHeight\(\), referenceHwnd, state/u,
  );
  assert.match(dialogSource, /input-shell--find/u);
  assert.match(dialogSource, /--find-badge-size/u);
  assert.match(dialogSource, /--find-badge-inset:\s*5px/u);
  assert.match(dialogSource, /main button\.search-option/u);
  assert.match(dialogSource, /tabindex='-1'/u);
  assert.match(dialogSource, /static IsOpen\(/u);
  assert.match(dialogSource, /static draft :=/u);
  assert.match(dialogSource, /StoreDraft\("", "", true, "i,w,p"\)/u);
  assert.match(dialogSource, /WindowTitle\(/u);
  assert.match(dialogSource, /Поиск и замена в/u);
  assert.match(dialogSource, /draft\|/u);
  assert.match(dialogSource, /replaceInput\.focus\(\)/u);
  assert.match(dialogSource, /static ReadInlineCompletionFindWord\(/u);
  assert.match(dialogSource, /inline-completion\.txt/u);
  assert.match(dialogSource, /focusReplaceOnOpen/u);
  assert.match(dialogSource, /focusReplaceOnOpen && getFindRaw\(\)\.trim\(\)/u);
  assert.match(dialogSource, /event\.ctrlKey && event\.altKey[\s\S]*?submit\('cancel'\)/u);
  assert.match(dialogSource, /key\(entry\.abbr\)\.startsWith\(typed\)/u);
  assert.match(dialogSource, /attachInlineInputCompletion\(replaceInput/u);
  assert.doesNotMatch(dialogSource, /abbr\.length > typed\.length/u);
  assert.match(dialogSource, /reportLayout/u);
  assert.match(
    dialogSource,
    /NameInputDialog\.ReuseDialog\(this\.shell, html, "", script/u,
  );
  assert.match(dialogSource, /<footer>[\s\S]*?footer-actions--fill[\s\S]*?applyButton[\s\S]*?Произвести замену/u);
  assert.doesNotMatch(dialogSource, /<header>[\s\S]*?<h1>Найти и заменить<\/h1>/u);
  assert.match(dialogSource, /ThemedDialog\.WebViewDesignTokensCss\(\)/u);
  assert.match(dialogSource, /width:\s*100%/u);
  assert.match(dialogSource, /footer\s*\{[\s\S]*?align-items:\s*stretch[\s\S]*?justify-content:\s*stretch/u);
  assert.match(cleanupSource, /static ReplaceInActiveSubtitle\(/u);
  assert.match(cleanupSource, /saveAsAutocorrect := true, flags := "i,w,p"/u);
  assert.match(cleanupSource, /TranscriptAutocorrectFlags\(entry\)/u);
  assert.match(cleanupSource, /ScheduleActiveSubtitleLoad\(true\)/u);
  assert.match(cleanupSource, /static ApplyTranscriptAutocorrectEntryToReadyJobs\(/u);
  assert.match(cleanupSource, /static ApplyTranscriptAutocorrectEntriesToReadyJobs\(/u);
  assert.match(
    cleanupSource,
    /readyEntries, excludedJobId, false/u,
    "find/replace must apply the saved forms to other ready SRT files without overriding the active reload",
  );
  assert.match(
    cleanupSource,
    /replacementCount = 0 && !saveAsAutocorrect[\s\S]*?autocorrectSaved[\s\S]*?Варианты добавлены в автозамены для будущих расшифровок/u,
    "zero matches in the active subtitle must not prevent saving and applying autocorrect forms",
  );
  assert.match(dialogSource, /result\.count = 0 \? "Автозамены добавлены"/u);
  assert.match(cleanupSource, /static ReverseTranscriptAutocorrectEntry\(/u);
  assert.match(cleanupSource, /static CanReverseTranscriptAutocorrectEntry\(/u);
  assert.match(cleanupSource, /AddTranscriptAutocorrectRule\([\s\S]*?applyToReady := true/u);
  assert.match(cleanupSource, /static SetTranscriptAutocorrectGroupTopics\(/u);
  assert.match(cleanupSource, /static SetTranscriptAutocorrectEntryTopics\(/u);
  assert.match(cleanupSource, /static TranscriptAutocorrectAppliesToTopic\(/u);
  assert.match(cleanupSource, /static TranscriptAutocorrectRulesForTopic\(/u);
  assert.match(cleanupSource, /topics=/u);
  assert.match(panelsSource, /TranscriptAutocorrectTopicsHtml\(/u);
  assert.match(panelsSource, /transcript-autocorrect-group-meta[\s\S]*?TranscriptAutocorrectTopicsHtml[\s\S]*?transcript-autocorrect-group-delete/u);
  assert.doesNotMatch(panelsSource, /transcript-autocorrect-group-toolbar[\s\S]*?TranscriptAutocorrectTopicsHtml/u);
  assert.match(panelsSource, /static TranscriptAutocorrectMatrixRows\(/u);
  assert.match(
    panelsSource,
    /transcript-autocorrect-matrix' role='table'[\s\S]*?>Искать<[\s\S]*?Заменять на[\s\S]*?Условия/u,
  );
  assert.doesNotMatch(panelsSource, /transcript-autocorrect-matrix-scroll|<table class='transcript-autocorrect-matrix'|Вариант \d/u);
  assert.match(panelsSource, /mixedOptions:\s*\{[\s\S]*?preserveCase:\s*false[\s\S]*?typedCase:\s*false/u);
  assert.match(
    panelsSource,
    /transcript-autocorrect-matrix-variants[\s\S]*?TranscriptAutocorrectMatrixItemHtml\(entry\)[\s\S]*?transcript-autocorrect-matrix-correct-cell[\s\S]*?aria-label='Сохранить строку словоформ'[\s\S]*?transcript-autocorrect-matrix-settings-cell[\s\S]*?TranscriptAutocorrectOptionsHtml\(row\.options, row\.mixedOptions\)/u,
  );
  assert.match(panelsSource, /pressed := mixed \? "mixed"[\s\S]*?mixedAttr := mixed \? " data-mixed='true'"/u);
  assert.match(panelsSource, /mixedAttr " aria-pressed='" pressed "'/u);
  assert.match(panelsSource, /Сохранить строку \(Enter\); отменить изменения — Esc/u);
  assert.match(transcriptScriptSource, /function transcriptAutocorrectMatrixHtml\(/u);
  assert.match(
    transcriptScriptSource,
    /transcript-autocorrect-matrix\\" role=\\"table\\"[\s\S]*?>Искать<[\s\S]*?Заменять на[\s\S]*?Условия/u,
  );
  assert.match(panelsSource, /sourceWidthCh := Max\(sourceWidthCh, StrLen\(entry\.source\)\)/u);
  assert.match(panelsSource, /replacementWidthCh := Max\(replacementWidthCh, StrLen\(replacement != "" \? replacement : "удалить"\)\)/u);
  assert.match(
    panelsSource,
    /--variant-min-width: max\(112px, calc\(" sourceWidthCh "ch \+ 44px\)\); --matrix-replacement-width: max\(120px, calc\(" replacementWidthCh "ch \+ 46px\)\)/u,
  );
  assert.match(transcriptScriptSource, /sourceWidthCh = Math\.max\(sourceWidthCh, Array\.from\(String\(entry && entry\.source \|\| ''\)\)\.length\)/u);
  assert.match(transcriptScriptSource, /function transcriptAutocorrectRenderedTextWidth\(/u);
  assert.match(transcriptScriptSource, /function syncTranscriptAutocorrectMatrixColumnWidths\(/u);
  assert.match(transcriptScriptSource, /--variant-min-width'\s*,\s*Math\.max\(112, sourceWidthPx \+ 44\) \+ 'px'/u);
  assert.match(transcriptScriptSource, /--matrix-replacement-width'\s*,\s*Math\.max\(120, replacementWidthPx\) \+ 'px'/u);
  assert.match(dashboardRuntimeSource, /syncTranscriptAutocorrectMatrixColumnWidths\(matrixReplacement\.closest\('\.transcript-autocorrect-matrix'\)\)/u);
  assert.match(dashboardRuntimeSource, /syncTranscriptAutocorrectMatrixColumnWidths\(item\.closest\('\.transcript-autocorrect-matrix'\)\)/u);
  assert.doesNotMatch(transcriptScriptSource, /matrix\.maxVariants|transcript-autocorrect-matrix-variant-cell/u);
  assert.match(transcriptScriptSource, /function transcriptAutocorrectOptionsForItem\(/u);
  assert.match(
    transcriptScriptSource,
    /String\(item\.dataset\.originalFlags \|\| ''\)[\s\S]*?transcriptAutocorrectOptionsFromGroup\(container \|\| item, baseFlags\)/u,
  );
  assert.match(transcriptScriptSource, /button\.dataset\.mixed !== 'true'/u);
  assert.match(transcriptScriptSource, /function setTranscriptAutocorrectOptionButtonMixed\(/u);
  assert.match(transcriptScriptSource, /function syncTranscriptAutocorrectMatrixSettings\(/u);
  assert.match(transcriptScriptSource, /transcriptAutocorrect\|updateBatch\|/u);
  assert.match(transcriptScriptSource, /transcriptAutocorrectBatchPayload\(/u);
  assert.match(bridgeSource, /case "updateBatch"[\s\S]*?UpdateTranscriptAutocorrectRulesBatch/u);
  assert.match(cleanupSource, /static UpdateTranscriptAutocorrectRulesBatch\(/u);
  assert.match(
    cleanupSource,
    /UpdateTranscriptAutocorrectRulesBatch[\s\S]*?SaveTranscriptAutocorrectEntries\(updated[\s\S]*?ApplyTranscriptAutocorrectEntriesToReadyJobs/u,
  );
  const settingsCssSource = readSource("includes/dashboard_app_css_settings.ahk");
  const responsiveCssSource = readSource("includes/dashboard_app_css_responsive.ahk");
  assert.match(
    settingsCssSource,
    /\.transcript-autocorrect-matrix-head,[\s\S]*?\.transcript-autocorrect-matrix-row[\s\S]*?grid-template-areas:\s*"variants correct settings"/u,
  );
  assert.match(settingsCssSource, /--matrix-replacement-width:\s*120px/u);
  assert.match(settingsCssSource, /--matrix-settings-width:\s*184px/u);
  assert.match(
    settingsCssSource,
    /--matrix-columns:\s*minmax\(0, 1fr\) var\(--matrix-replacement-width\) var\(--matrix-settings-width\)/u,
  );
  assert.match(
    settingsCssSource,
    /\.transcript-autocorrect-matrix-variants[\s\S]*?display:\s*grid[\s\S]*?repeat\([\s\S]*?auto-fit[\s\S]*?minmax\(min\(100%, var\(--variant-min-width\)\), 1fr\)[\s\S]*?width:\s*100%/u,
  );
  assert.match(
    settingsCssSource,
    /\.transcript-autocorrect-group-items \.transcript-autocorrect-matrix-item[\s\S]*?width:\s*100%[\s\S]*?max-width:\s*none[\s\S]*?min-width:\s*0/u,
  );
  assert.match(
    settingsCssSource,
    /\.transcript-autocorrect-matrix-row:not\(\.is-dirty\) \.transcript-autocorrect-matrix-save[\s\S]*?visibility:\s*hidden/u,
  );
  assert.match(
    settingsCssSource,
    /\.transcript-autocorrect-matrix-save[\s\S]*?position:\s*absolute[\s\S]*?width:\s*24px[\s\S]*?font-size:\s*0/u,
  );
  assert.match(
    settingsCssSource,
    /\.transcript-autocorrect-matrix-item > button\.transcript-autocorrect-delete[\s\S]*?position:\s*absolute[\s\S]*?z-index:\s*2[\s\S]*?border:\s*0[\s\S]*?cursor:\s*pointer[\s\S]*?pointer-events:\s*auto/u,
  );
  assert.match(
    settingsCssSource,
    /button\.transcript-autocorrect-delete:hover[\s\S]*?background:\s*var\(--danger-soft\)[\s\S]*?color:\s*var\(--danger-text\)/u,
  );
  assert.doesNotMatch(settingsCssSource, /\.transcript-autocorrect-matrix-scroll|position:\s*sticky/u);
  assert.match(
    responsiveCssSource,
    /@media \(max-width:\s*1180px\)[\s\S]*?grid-template-columns:\s*minmax\(0, 1fr\) var\(--matrix-replacement-width\)[\s\S]*?grid-template-areas:[\s\S]*?"variants correct"[\s\S]*?"settings settings"/u,
  );
  assert.match(
    responsiveCssSource,
    /@media \(max-width:\s*860px\)[\s\S]*?grid-template-areas:[\s\S]*?"variants"[\s\S]*?"correct"[\s\S]*?"settings"/u,
  );
  assert.match(settingsCssSource, /\.transcript-autocorrect-option\.is-mixed[\s\S]*?var\(--warning-border\)/u);
  assert.match(dialogSource, /find-topics/u);
  assert.match(dialogSource, /replace-field-tools/u);
  assert.match(dialogSource, /draftTopics/u);
  assert.match(dialogSource, /selectedTopicsPayload/u);
  assert.match(
    dialogSource,
    /Default is «Все темы»[\s\S]*?draftTopics := \[\]/u,
  );
  assert.doesNotMatch(
    dialogSource,
    /draftTopics\.Push\([\s\S]*?ResolveTopicCategory/u,
  );
  assert.match(
    dialogSource,
    /aria-label='Параметры поиска'[\s\S]*?data-option='exactForm'[\s\S]*?data-option='matchCase'[\s\S]*?find-topics/u,
  );
  assert.match(
    dialogSource,
    /aria-label='Параметры замены'[\s\S]*?data-option='singleForm'[\s\S]*?data-option='preserveCase'[\s\S]*?data-option='properCase'[\s\S]*?data-option='typedCase'/u,
  );
  assert.match(dialogSource, /--find-topics-min-width:\s*calc\(\(var\(--find-badge-size\) \* 2\) \+ var\(--find-badge-gap\)\)/u);
  assert.match(dialogSource, /--quick-options-width:\s*calc\(\(var\(--quick-option-size\) \* 4\) \+ \(var\(--quick-option-gap\) \* 3\)\)/u);
  assert.match(
    dialogSource,
    /\.input-shell--find \.search-options[\s\S]*?grid-template-columns:\s*repeat\(2, var\(--find-badge-size\)\) var\(--find-topics-min-width\)[\s\S]*?width:\s*var\(--quick-options-width\)[\s\S]*?min-width:\s*var\(--quick-options-width\)[\s\S]*?max-width:\s*var\(--quick-options-width\)/u,
  );
  assert.match(
    dialogSource,
    /\.input-shell--find \.find-topics-summary[\s\S]*?width:\s*100%[\s\S]*?min-width:\s*0[\s\S]*?max-width:\s*100%[\s\S]*?overflow:\s*hidden[\s\S]*?text-overflow:\s*ellipsis/u,
  );
  assert.match(
    dialogSource,
    /function syncFindTopicsSummary\(\)[\s\S]*?findTopicsSummary\.textContent = label[\s\S]*?scheduleLayoutReport\(\)/u,
  );
  assert.match(
    dialogSource,
    /\.input-shell--replace \.replace-field-tools \.search-options[\s\S]*?grid-template-columns:\s*repeat\(4, var\(--replace-badge-size\)\)[\s\S]*?width:\s*100%/u,
  );
  assert.match(dialogSource, /\.input-shell--find\.topics-open[\s\S]*?overflow:\s*visible !important/u);
  assert.match(dialogSource, /const occurrence = countMatches\(pair\.find\)/u);
  assert.match(dialogSource, /const matchCountCache = new Map\(\)/u);
  assert.match(dialogSource, /const rowsByReplacement = new Map\(\)/u);
  assert.match(dialogSource, /document\.createDocumentFragment\(\)/u);
  assert.match(dialogSource, /wordFormsTable\.replaceChildren\(fragment\)/u);
  assert.match(dialogSource, /data-ui-drag-scroll='x'/u);
  assert.doesNotMatch(panelsSource, /transcript-autocorrect-matrix[^>]*data-ui-drag-scroll/u);
  assert.doesNotMatch(transcriptScriptSource, /transcript-autocorrect-matrix[^>]*data-ui-drag-scroll/u);
  assert.match(uiWebViewSource, /static DragScrollScript\(\)/u);
  assert.match(uiWebViewSource, /setPointerCapture/u);
  assert.match(uiWebViewSource, /requestAnimationFrame\(flushDragScroll\)/u);
  assert.match(uiWebViewSource, /suppressedClick/u);
  assert.match(dashboardScriptSource, /UiWebView\.DragScrollScript\(\)/u);
  assert.match(dashboardRuntimeSource, /installUiDragScroll\(document\)/u);
  assert.match(dialogSource, /function syncQuotedProperCase\(/u);
  assert.match(dialogSource, /background-color:\s*rgb\(21, 25, 34\)/u);
  assert.match(dialogSource, /backdrop-filter:\s*none/u);
  assert.match(dialogSource, /findShell\.classList\.toggle\('topics-open', findTopics\.open\)/u);
  assert.match(dialogSource, /function syncApplyButton\([\s\S]*?match\.count === 0[\s\S]*?Добавить в автозамены/u);
  assert.match(dialogSource, /ContentWidth\(\)\s*\{\s*return 460/u);
  assert.match(dialogSource, /function positionFindTopicsMenu/u);
  assert.match(dialogSource, /margin = 12/u);
  assert.match(dialogSource, /overflow-y:\s*auto/u);
  assert.match(dialogSource, /footer-actions/u);
  assert.doesNotMatch(dialogSource, /class='word-forms-head'/u);
  assert.match(uiWebViewSource, /static DialogShellCss\(\)[\s\S]*?main \{[\s\S]*?gap:\s*var\(--space-2\)/u);
  assert.match(dialogSource, /function closeFindTopicsMenu/u);
  assert.match(dialogSource, /pointerdown[\s\S]*?closeFindTopicsMenu/u);
  assert.match(dialogSource, /Escape[\s\S]*?closeFindTopicsMenu\(\)/u);
  assert.match(cleanupSource, /topics := unset/u);
  assert.match(transcriptScriptSource, /positionTranscriptTopicsMenu/u);
  assert.match(
    transcriptScriptSource,
    /transcript-autocorrect-topics-menu[\s\S]*?return;\s*\}[\s\S]*?event\.preventDefault\(\)/u,
  );
  assert.match(readSource("includes/dashboard_script_ui.ahk"), /dashboardTooltipBoundsRect/u);
  assert.match(panelsSource, /transcriptTopicCategoriesJson/u);
  assert.match(cleanupSource, /DeleteTranscriptAutocorrectRule\([\s\S]*?ScheduleApplyTranscriptAutocorrectToReadyJobs/u);
  assert.match(cleanupSource, /DeleteTranscriptAutocorrectGroup\([\s\S]*?ScheduleApplyTranscriptAutocorrectToReadyJobs/u);
  assert.match(cleanupSource, /ScheduleApplyTranscriptAutocorrectToReadyJobs\(/u);
  assert.match(cleanupSource, /RunDeferredApplyTranscriptAutocorrectToReadyJobs\(/u);
  assert.match(cleanupSource, /CacheTranscriptAutocorrectEntries\(/u);
  assert.match(cleanupSource, /InvalidateTranscriptAutocorrectCaches\(/u);
  assert.match(cleanupSource, /omitTranscriptTopicCategories/u);
  assert.match(cleanupSource, /SaveTranscriptAutocorrectEntries\([\s\S]*?regroup/u);
  assert.match(transcriptScriptSource, /ensureTranscriptAutocorrectFilterIndex\(/u);
  assert.match(transcriptScriptSource, /filterTranscriptAutocorrectListNow\(/u);
  assert.match(transcriptScriptSource, /buildTranscriptAutocorrectFilterCss\(/u);
  assert.match(transcriptScriptSource, /setTranscriptSectionFilterCss\(/u);
  assert.match(transcriptScriptSource, /is-filtering/u);
  assert.match(transcriptScriptSource, /scheduleTranscriptAutocorrectGroupOpen\(/u);
  assert.match(transcriptScriptSource, /TRANSCRIPT_FILTER_AUTO_OPEN_MAX/u);
  assert.match(transcriptScriptSource, /requestAnimationFrame/u);
  assert.match(panelsSource, /TranscriptSectionSearchKey\(/u);
  assert.match(panelsSource, /data-search-key=/u);
  assert.match(searchInputsSource, /seedTranscriptAutocorrectSearchSuggestions\(/u);
  assert.match(searchInputsSource, /invalidateSearchInputSuggestionCache\(/u);
  assert.match(cleanupSource, /ResetTranscriptAutocorrectRules\([\s\S]*?ApplyTranscriptAutocorrectEntriesToReadyJobs/u);
  assert.match(transcriptScriptSource, /removeTranscriptFillerItemOptimistic\(/u);
  assert.match(transcriptScriptSource, /removeTranscriptAutocorrectItemOptimistic\(/u);
  assert.match(transcriptScriptSource, /transcriptFillerSkipNextFullRender/u);
  assert.match(transcriptScriptSource, /transcriptAutocorrectSkipNextFullRender/u);
  assert.match(bridgeSource, /case "list"/u);
  assert.match(cleanupSource, /ResetTranscriptAutocorrectSystemRules\(/u);
  assert.match(cleanupSource, /DefaultSystemTranscriptAutocorrectEntries\(/u);
  assert.match(cleanupSource, /TranscriptAutocorrectSystemGroupId\(\)/u);
  assert.match(cleanupSource, /system_group_20260804/u);
  assert.match(cleanupSource, /AttachTranscriptAutocorrectSystemGroups\(/u);
  assert.match(panelsSource, /TranscriptAutocorrectSystemHtml\(/u);
  assert.match(panelsSource, /TranscriptAutocorrectSystemGroupLemma\(\)/u);
  assert.match(cleanupSource, /TranscriptAutocorrectSystemGroupLemma\(\)/u);
  assert.match(cleanupSource, /return "Полезные"/u);
  assert.match(cleanupSource, /TranscriptAutocorrectSystemRuleHelp\(/u);
  assert.match(cleanupSource, /AssignTranscriptAutocorrectReplacementClusters\(/u);
  assert.match(cleanupSource, /replacement_clusters_20260805/u);
  assert.match(cleanupSource, /system_lemma_useful_20260805/u);
  assert.match(cleanupSource, /TranscriptAutocorrectReplacementClusterKey\(/u);
  assert.match(panelsSource, /transcript-autocorrect-rule-help/u);
  assert.match(panelsSource, /visually-hidden'>Фраза/u);
  assert.match(transcriptScriptSource, /transcriptAutocorrectSystemRuleHelp/u);
  assert.match(transcriptScriptSource, /Полезные/u);
  assert.match(transcriptScriptSource, /transcript-autocorrect-group-actions/u);
  assert.match(transcriptScriptSource, /transcript-autocorrect-group-reset/u);
  assert.match(transcriptScriptSource, /transcriptAutocorrect\|resetSystem/u);
  assert.match(bridgeSource, /case "resetSystem"/u);
  assert.match(cleanupSource, /\(\*UCP\)/u);
  assert.ok(cleanupSource.includes("(?<=[^\\p{L}\\p{N}_])"));
  assert.match(cleanupSource, /TextAlreadyHasAutocorrectReplacement\(/u);
  assert.match(cleanupSource, /NormalizeTranscriptAutocorrectReplacementQuotes\(/u);
  assert.match(cleanupSource, /NormalizeTranscriptAutocorrectLetterCase\(/u);
  assert.match(cleanupSource, /Latin CamelCase brands/u);
  assert.match(cleanupSource, /ParseSelectedTranscriptAutocorrectForms\([\s\S]*?flags/u);
  assert.match(cleanupSource, /StrSplit\(find, ",;"\)/u);
  assert.match(dialogSource, /parseFindTerms\(/u);
  assert.match(dialogSource, /paintFindChips\(/u);
  assert.match(dialogSource, /findChips/u);
  assert.match(dialogSource, /find-chip\.is-empty/u);
  assert.match(dialogSource, /\.find-chip\.is-empty button\.find-chip-text/u);
  assert.match(dialogSource, /main button\.find-chip-remove/u);
  assert.match(dialogSource, /#8a93a3/u);
  assert.match(dialogSource, /Нет совпадений в открытом файле — вариант будет добавлен в автозамены/u);
  assert.match(
    dialogSource,
    /function selectedFormsPayload\(\)[\s\S]*?return allFinds\.map\([\s\S]*?wrapLike\(template, bareReplacement, term\)/u,
  );
  assert.match(cleanupSource, /return "«" this\.CapitalizeTranscriptStart\(inner\) "»"/u);
  assert.match(cleanupSource, /NormalizeTranscriptAutocorrectReplacementKeepTyped\(/u);
  assert.match(cleanupSource, /TranscriptAutocorrectPreserveCase\(/u);
  assert.match(cleanupSource, /typedCase: typedCase/u);
  assert.match(cleanupSource, /flags\.Push\("t"\)/u);
  assert.match(dialogSource, /data-option='typedCase'/u);
  assert.match(dialogSource, /Вставлять замену точно в том регистре, как она введена в поле/u);
  assert.match(panelsSource, /transcriptRulesSearch[\s\S]*?transcript-rules-composer/u);
  assert.match(panelsSource, /aria-label='Новое правило'/u);
  assert.match(panelsSource, /TranscriptAutocorrectOptionButton\("regex", "\.\*", "Регулярное выражение"/u);
  assert.match(panelsSource, /TranscriptAutocorrectOptionButton\("wholeWord", "ab", "Искать слово или фразу целиком"/u);
  assert.match(panelsSource, /transcriptAutocorrectRegexHelp/u);
  assert.doesNotMatch(panelsSource, /transcriptAutocorrectSearch|transcriptFillerSearch|punctuationCommaSearch/u);
  assert.match(panelsSource, /id='transcriptStyleList'/u);
  assert.match(panelsSource, /transcript-filler-item[\s\S]*?data-search=/u);
  assert.match(transcriptScriptSource, /function ensureTranscriptSearchKey\(/u);
  assert.match(transcriptScriptSource, /dataset\.searchKey/u);
  assert.match(transcriptScriptSource, /function filterTranscriptRulesNow\(\)/u);
  assert.match(
    transcriptScriptSource,
    /jobTranscriptRulesSection\.classList\.toggle\('is-transcript-rules-searching', !!query\)/u,
  );
  assert.match(transcriptScriptSource, /filterTranscriptStyleListNow\(query\)/u);
  assert.match(transcriptScriptSource, /function syncTranscriptStyleGroupSearchVisibility\(query, visibleCount\)/u);
  assert.match(
    transcriptScriptSource,
    /transcriptStyleGroup\.classList\.toggle\('is-hidden', isSearching && !hasMatches\)/u,
  );
  assert.match(transcriptScriptSource, /syncTranscriptStyleGroupSearchVisibility\(query, visibleCount\)/u);
  assert.match(settingsCssSource, /\.transcript-list-search \.search-input-shell/u);
  assert.match(
    settingsCssSource,
    /#jobTranscriptRulesSection\.is-transcript-rules-searching \.transcript-rules-composer\s*\{\s*display:\s*none/u,
  );
  assert.match(readSource("includes/dashboard_app_css_controls.ahk"), /\.search-input-shell\.has-clear/u);
  assert.match(transcriptScriptSource, /scheduleTranscriptAutocorrectGroupOpen\(/u);
  assert.match(transcriptScriptSource, /group\.open = true/u);
  assert.match(transcriptScriptSource, /typedCase/u);
  assert.match(cleanupSource, /PostTranscriptAutocorrectRefresh\(/u);
  assert.match(cleanupSource, /DeduplicateTranscriptAutocorrectEntries\(/u);
  assert.match(cleanupSource, /TranscriptAutocorrectGroupReplacementKey\(/u);
  assert.match(cleanupSource, /TranscriptAutocorrectEntryPreferenceScore\(/u);
  assert.match(cleanupSource, /EnsureTranscriptAutocorrectUniquenessMigration\(/u);
  assert.match(cleanupSource, /groupId "|" flags "|" sourceKey "|" replacementKey/u);
  assert.match(cleanupSource, /foreign_form_groups_20260804/u);
  assert.match(cleanupSource, /EnsureTranscriptAutocorrectForeignFormGroupsMigration\(/u);
  assert.match(cleanupSource, /Spoiler title = Title-Case Russian find base/u);
  assert.match(cleanupSource, /TranscriptAutocorrectProperCaseReplacement\(/u);
  assert.match(cleanupSource, /properCase: properCase/u);
  assert.match(cleanupSource, /conditional_double_by_20260804/u);
  assert.match(cleanupSource, /\(бы\)\\s\+\(\\p\{L\}\+\)\\s\+бы/u);
  assert.match(cleanupSource, /пропущено \(уже есть\)/u);
  assert.match(cleanupSource, /vscode-subtitle-reload-request\.json/u);
  assert.match(reloadSource, /SUBTITLE_RELOAD_REQUEST_FILE/u);
  assert.match(reloadSource, /notifySubtitleReloadApplied/u);
  assert.match(reloadSource, /clearInlineSubtitleContext/u);
  assert.match(reloadSource, /clearVlcSubtitleFileCaches/u);
  assert.match(reloadSource, /clearInlineCompletionCaches/u);
  assert.match(reloadSource, /scheduleInlineCompletionTrigger/u);
  assert.match(reloadSource, /SUBTITLE_RELOAD_REQUEST_POLL_INTERVAL_MS = 50/u);
  assert.match(reloadSource, /getAllowedSubtitlePaths/u);
  assert.match(reloadSource, /scheduleInlineCompletionTrigger\(undefined, \{ immediate: true \}\)/u);
  assert.doesNotMatch(reloadSource, /showTextDocument/u);
  assert.match(cleanupSource, /typemate\.processSubtitleReload/u);
  assert.match(activateSource, /typemate\.processSubtitleReload/u);
  assert.match(activateSource, /getAllowedSubtitlePaths/u);
  assert.match(activateSource, /processSubtitleReloadRequest/u);
  assert.match(registrySource, /"subtitle-reload"/u);
  assert.match(activateSource, /startSubtitleReloadRequestWatcher\(context\)/u);
  assert.match(activateSource, /clearInlineSubtitleContext:\s*d\.clearInlineSubtitleContext/u);
  assert.match(activateSource, /clearVlcSubtitleFileCaches:\s*d\.clearVlcSubtitleFileCaches/u);
  assert.match(activateSource, /scheduleInlineCompletionTrigger:\s*d\.scheduleInlineCompletionTrigger/u);
});

test("pipeline workers run BelowNormal and prefer progress.json over transcript scans", () => {
  const scriptsSource = readSource("includes/job_manager/transcription_scripts.ahk");
  const hiddenSource = readSource("includes/hidden_process.ahk");
  const processIoSource = readSource("includes/job_manager/process_io.ahk");
  const storageSource = readSource("includes/job_manager/job_storage.ahk");
  const launchSource = readSource("includes/app_launch.ahk");
  const cleanupSource = readSource("includes/job_manager/transcript_cleanup.ahk");

  assert.match(scriptsSource, /function Set-WorkerBelowNormalPriority/u);
  assert.match(scriptsSource, /PriorityClass = 'BelowNormal'/u);
  assert.match(hiddenSource, /static SetBelowNormalPriority\(/u);
  assert.match(hiddenSource, /ProcessSetPriority\("BelowNormal", pid\)/u);
  assert.match(processIoSource, /ShouldInferTranscriptionProgressFromTranscript/u);
  assert.match(storageSource, /ShouldInferTranscriptionProgressFromTranscript\(progress\)/u);
  assert.match(launchSource, /SetTimer\(ObjBindMethod\(this, "ConsumeDashboardSignal"\), 400\)/u);
  assert.match(cleanupSource, /RemoveContextualTranscriptDiscourseMarkers/u);
  assert.match(cleanupSource, /TranscriptFillerEntry\(/u);
  assert.match(cleanupSource, /TranscriptFillerOptionsFromFlags/u);
  assert.match(cleanupSource, /ParseTranscriptFillerLine/u);
  assert.match(cleanupSource, /CopyTranscriptFillerPatterns/u);
  assert.match(cleanupSource, /RemoveTranscriptFillerCommaOccurrences/u);
  const bridgeSource = readSource("includes/dashboard_bridge.ahk");
  const panelsSource = readSource("includes/dashboard_panels.ahk");
  assert.match(bridgeSource, /TranscriptFillerEntriesJson/u);
  assert.match(panelsSource, /TranscriptFillerOptionsHtml/u);
  assert.match(panelsSource, /TranscriptFillerOptionHtml/u);
});
