const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const root = path.resolve(__dirname, "..");

function read(relativePath) {
  return fs.readFileSync(path.join(root, relativePath), "utf8");
}

test("shortcut replacement suggestions prefer useful names in either writing system", () => {
  const source = read("includes/hotstring_brand_suggestions.ahk");
  const script = source.match(/static Script\(\)\s*\{\s*return "\s*\(\s*([\s\S]+?)\r?\n\s*\)"/u)?.[1];
  assert.ok(script);
  const { readHotstringBrandQuery, indexHotstringBrandNames, findHotstringBrandCompletion } = vm.runInNewContext(
    `${script}\n({ readHotstringBrandQuery, indexHotstringBrandNames, findHotstringBrandCompletion })`,
  );
  const dictionary = JSON.parse(read("resources/hotstring-brand-names.json"));
  const index = indexHotstringBrandNames(dictionary.entries);
  function search(value) {
    const query = readHotstringBrandQuery(value);
    return query ? findHotstringBrandCompletion(index, query) : "";
  }
  for (const [input, expected] of [
    ["авиас", "Авиасейлс"],
    ["Aviasa", "Aviasales"],
    ["«Авиас»,", ""],
    ["«Авиас", "«Авиасейлс»"],
    ["«Авиас»", "«Авиасейлс»"],
    ["каспи", "Kaspi.kz"],
    ["флэш ап", "Flash Up Energy"],
    ["узум мар", "Uzum Market"],
    ["irsh", "İrşad"],
    ["Я", ""],
    ["готовая фраза для вставки", ""],
  ]) {
    assert.equal(search(input), expected, input);
  }
  assert.equal(search("Авиасейлс"), "");
  assert.equal(search("«Авиасейлс"), "«Авиасейлс»");
});

test("inline completion shows a suffix or a full replacement and keeps modified Tab for navigation", () => {
  const css = read("includes/ui_webview.ahk");
  const script = css.match(/static InlineCompletionScript\(\)\s*\{\s*return "\s*\(\s*([\s\S]+?)\r?\n\s*\)"/u)?.[1];
  assert.ok(script);
  const { inlineCompletionTail, isInlineCompletionKey } = vm.runInNewContext(
    `${script}\n({ inlineCompletionTail, isInlineCompletionKey })`,
  );
  assert.equal(inlineCompletionTail('"авиа', '"Авиасейлс"'), 'сейлс"');
  assert.equal(inlineCompletionTail("кас", "Kaspi.kz"), " → Kaspi.kz");
  assert.equal(inlineCompletionTail("«Авиа»", "«Авиасейлс»"), " → «Авиасейлс»");
  assert.equal(isInlineCompletionKey({ key: "Tab" }), true);
  assert.equal(isInlineCompletionKey({ key: "Tab", shiftKey: true }), false);
  assert.equal(isInlineCompletionKey({ key: "Tab", isComposing: true }), false);
});

test("dialog height follows the form at display scale and stays stable while scrolling", () => {
  const source = read("includes/ui_webview.ahk");
  const script = source.match(/static ObserveDialogHeightScript\(\)\s*\{\s*return "\s*\(\s*([\s\S]+?)\r?\n\s*\)"/u)?.[1];
  assert.ok(script);
  let formHeight = 167;
  let scroll = 0;
  let report;
  const messages = [];
  const main = { getBoundingClientRect: () => ({ height: formHeight, bottom: formHeight - scroll }) };
  const window = { devicePixelRatio: 2, addEventListener() {} };
  vm.runInNewContext(script, {
    window,
    document: { querySelector: () => main },
    chrome: { webview: { postMessage: message => messages.push(message) } },
    ResizeObserver: class {
      constructor(callback) {
        report = callback;
      }
      observe() {}
    },
  });
  report();
  scroll = 50;
  report();
  formHeight = 218.25;
  report();
  formHeight = 167;
  report();
  assert.deepEqual(messages, ["layout|334", "layout|437", "layout|334"]);
});

test("startup does not instantiate user-facing dialog WebViews", () => {
  const source = read("includes/app_launch.ahk");
  const start = source.indexOf("static CompleteStartupActions()");
  const end = source.indexOf("static ScheduleDashboardOpen", start);

  assert.ok(start >= 0 && end > start);
  const startupActions = source.slice(start, end);
  assert.match(startupActions, /Dashboard\.Preload/u);
  assert.doesNotMatch(
    startupActions,
    /(?:FindReplaceDialog|HotstringCreateDialog|NameInputDialog)\.Prewarm/u,
  );
});

test("the dashboard creation form uses the shared category selector", () => {
  const dashboard = read("includes/dashboard_shell.ahk");
  const dashboardPanels = read("includes/dashboard_panels.ahk");
  const sharedSelect = read("includes/dashboard_script_select.ahk");
  const uiWebView = read("includes/ui_webview.ahk");
  const categorySelect = /<select id='hotstringGlobalCategory'[^>]*>/u;

  assert.match(dashboard, categorySelect);
  assert.doesNotMatch(dashboard, /hotstringGlobalCategory[^>]*data-dashboard-select-skip/u);
  assert.match(dashboard, /__HOTSTRING_CATEGORY_OPTIONS__/u);
  assert.match(dashboardPanels, /<option value='__new__'>/u);
  assert.match(sharedSelect, /class DashboardScriptSelect/u);
  assert.match(sharedSelect, /dashboardSelectFillViewport === '1'/u);
  assert.match(sharedSelect, /viewportHeight - \(viewportInset \* 2\)/u);
  assert.match(sharedSelect, /setDashboardSelectActive\(dashboardSelectState\.activeOptionIndex, true\)/u);
  assert.match(uiWebView, /static SelectButtonCss\(\)/u);
  assert.match(uiWebView, /static StylesForDialog\(\)[\s\S]*?this\.SelectButtonCss\(\)[\s\S]*?this\.SelectLayerCss\(\)/u);
});

const ahkExe = path.join(process.env.ProgramFiles ?? "C:\\Program Files", "AutoHotkey/v2/AutoHotkey64.exe");

test("abbreviations saved without a category work in VS Code and keep existing miscellaneous entries", {
  skip: process.platform !== "win32" || !fs.existsSync(ahkExe),
}, () => {
  const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-default-category-"));
  const script = path.join(scratch, "check.ahk");
  const profile = path.join(scratch, "new");
  const catalog = require("../vscode-extension/typemate-vscode/lib/hotstring-catalog");

  try {
    const source = ["app_util", "hotstring_settings", "hotstring_editor", "hotstring_runtime", "name_input_dialog", "hotstring_create_dialog"]
      .map((file) => `#Include ${path.join(root, "includes", `${file}.ahk`)}`)
      .join("\n");
    fs.writeFileSync(script, `#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
${source}
class AppPaths {
    static UserDataDir() => A_ScriptDir "\\" A_Args[1]
    static UserDataFile(name) => this.UserDataDir() "\\" name
    static HotstringsCatalogPath() => this.UserDataFile("catalog.txt")
}
class DashboardBridge {
    static result := ""
    static PostHotstringEditorResult(json) => this.result := json
}
class AppErrorHandler {
    static Report(context, err) {
      throw err
    }
}
try {
    id := HotstringSettings.DefaultCategoryId()
    expected := A_Args[1] = "new" ? "typemate_misc" : "legacy"
    if (id != expected || HotstringSettings.FindCategory(id).name != "Прочее")
        throw Error("Unexpected default category " id)
    if HotstringSettings.ArchiveUserCategory(id).ok
        throw Error("The default category disappeared into the archive")
    if (A_Args[1] = "archived" && (HotstringSettings.archivedCategories.Length || HotstringSettings.IsEnabled(id)))
        throw Error("Recovering the existing category changed its previous enablement")
    state := { result: "" }
    HotstringCreateDialog.OnMessage(state, "submit|firsttm|Saved%20%7C%20%2B")
    if (state.result != "submit" || !HotstringCreateDialog.Save(state.payload).ok)
        throw Error("Quick creation without a category was rejected")
    if !InStr(DashboardBridge.result, '"ok":true')
        throw Error("The dashboard did not receive the new entry")
    if !InStr(HotstringEditor.AddDashboardEntries("", "secondtm%1Ethirdtm", "Saved", ""), '"ok":true')
        throw Error("Multiple entries without a category were rejected")
    if !InStr(HotstringEditor.AddDashboardEntry("cars", "explicittm", "Car", ""), '"ok":true')
        throw Error("The explicit category was ignored")
    FileAppend(HotstringEditor.BootstrapJson(), AppPaths.UserDataFile("before.json"), "UTF-8-RAW")
    Sleep(30)
    result := HotstringEditor.AddDashboardEntry("cars", "aatm", "Earlier", "")
    FileAppend(result, AppPaths.UserDataFile("after.json"), "UTF-8-RAW")
    for item in HotstringEditor.BootstrapEntries() {
        if item.abbr = "aatm" {
            if !InStr(HotstringEditor.UpdateDashboardEntry("cars", item.id, "zztm", "Renamed", ""), '"ok":true')
                throw Error("Unable to rename an abbreviation after the list changed")
            break
        }
    }
    FileAppend(HotstringEditor.BootstrapJson(), AppPaths.UserDataFile("renamed.json"), "UTF-8-RAW")
    ExitApp(0)
} catch as err {
    FileAppend(err.Message Chr(10) err.Stack, "**", "UTF-8")
    ExitApp(1)
}
`, "utf8");
    for (const mode of ["new", "custom", "archived"]) {
      const dataDir = path.join(scratch, mode);
      const overrides = path.join(dataDir, "hotstrings");
      fs.mkdirSync(overrides, { recursive: true });
      fs.writeFileSync(path.join(overrides, "cars.ahk"), "; Авто\n", "utf8");
      if (mode !== "new") {
        const archived = mode === "archived";
        fs.writeFileSync(path.join(dataDir, "settings.ini"), "\uFEFF" + [
          "[Hotstrings]", `legacy=${archived ? 0 : 1}`, "[HotstringCategories]", "Order=legacy",
          "[HotstringCategory.legacy]", "Name=Прочее", `Archived=${archived ? 1 : 0}`, "WasEnabled=0", "",
        ].join("\r\n"), "utf16le");
        fs.writeFileSync(path.join(overrides, "legacy.ahk"), "::eldertm::Existing\n", "utf8");
      }
      const result = spawnSync(ahkExe, ["/ErrorStdOut", script, mode], { windowsHide: true, cwd: scratch, encoding: "utf8", timeout: 20_000 });
      assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
      const entries = (file) => {
        const data = JSON.parse(fs.readFileSync(path.join(dataDir, file), "utf8"));
        assert.equal(data.ok, true, data.message);
        return Object.fromEntries((data.categoryEntries || data.searchEntries).map((entry) => [entry.abbr, entry]));
      };
      const before = entries("before.json");
      const after = entries("after.json");
      const renamed = entries("renamed.json");
      assert.match(before.firsttm.addedAt, /^\d{17}$/u);
      assert.equal(before.secondtm.addedAt, before.thirdtm.addedAt);
      if (mode !== "new") assert.equal(before.eldertm.addedAt, undefined);
      assert.notEqual(after.explicittm.id, before.explicittm.id);
      assert.equal(after.explicittm.addedAt, before.explicittm.addedAt);
      assert.ok(after.aatm.addedAt > after.explicittm.addedAt);
      assert.equal(renamed.zztm.addedAt, after.aatm.addedAt);
      assert.equal(renamed.aatm, undefined);
      assert.equal(renamed.explicittm.replacement, "Car");
      const misc = fs.readFileSync(path.join(overrides, mode === "new" ? "typemate_misc.ahk" : "legacy.ahk"), "utf8");
      assert.ok(misc.includes("::firsttm::Saved | +"));
      for (const shortcut of ["secondtm", "thirdtm"]) assert.ok(misc.includes(`:${shortcut}::Saved`));
      if (mode !== "new") assert.ok(misc.includes(":eldertm::Existing"));
      assert.ok(fs.readFileSync(path.join(overrides, "cars.ahk"), "utf8").includes(":explicittm::Car"));
    }

    catalog.configureHotstringCatalog({ getDataDir: () => profile, getRuntimeDir: () => profile });
    assert.equal(catalog.readEnabledHotstringSuggestions().get("firsttm")?.replacement, "Saved | +");
  } finally {
    catalog.configureHotstringCatalog({ getDataDir: () => "", getRuntimeDir: () => "" });
    fs.rmSync(scratch, { recursive: true, force: true });
  }
});

test("quick-create window stays centered when feedback changes its height", () => {
  const quickDialog = read("includes/hotstring_create_dialog.ahk");
  const shell = read("includes/name_input_dialog.ahk");
  const resizeSource = shell.match(/static ApplyMeasuredWebViewLayout\([\s\S]*?(?=\n\s*static ResizeClientAtomic)/u)?.[0];

  assert.ok(resizeSource);
  assert.match(quickDialog, /if state\.revealed\s+NameInputDialog\.ApplyMeasuredWebViewLayout/u);
  assert.match(resizeSource, /ResizeClientAtomic\([^\n]+state\.revealed \? "center" : "preserve"/u);
  assert.doesNotMatch(resizeSource, /\? "top"/u);
});

test("Ctrl+Alt+S presents two text inputs and one submit button", () => {
  const source = read("includes/hotstring_create_dialog.ahk");
  const html = source.match(/<main>[\s\S]*?<\/main>/u)?.[0];
  assert.ok(html);
  assert.deepEqual(Array.from(html.matchAll(/<input id='([^']+)' type='text'/gu), (match) => match[1]), [
    "hotstringGlobalAbbr", "hotstringGlobalReplacement",
  ]);
  assert.equal(Array.from(html.matchAll(/<button\b[^>]* type='submit'/gu)).length, 1);
  assert.doesNotMatch(html, /<(select|textarea)\b/u);
});

test("both creation surfaces show prefix hints and block exact duplicate abbreviations", () => {
  const quickDialog = read("includes/hotstring_create_dialog.ahk");
  const dashboard = read("includes/dashboard_script_hotstrings.ahk");
  const dashboardShell = read("includes/dashboard_shell.ahk");

  assert.match(
    quickDialog,
    /static SuggestionEntriesJson\(\)[\s\S]*?HotstringEditor\.AllEntries\(\)[\s\S]*?DashboardEntriesJson/u,
  );
  assert.match(quickDialog, /hotstring-abbr-input-shell[\s\S]*?hotstringGlobalAbbrHint/u);
  assert.match(
    quickDialog,
    /function findHotstringAbbrSuggestion\(\)[\s\S]*?candidateKey\.indexOf\(typedKey\) === 0[\s\S]*?exact:\s*normalizeHotstringAbbrKey\(entry\.abbr\) === typedKey/u,
  );
  assert.match(quickDialog, /completion\.textContent = suffix \+ ' → ' \+ replacement/u);
  assert.match(quickDialog, /hotstringGlobalSave\.disabled = !formIsComplete\(abbrSuggestion\)/u);
  assert.match(quickDialog, /if \(abbrSuggestion && abbrSuggestion\.exact\)[\s\S]*?return;/u);

  assert.match(dashboardShell, /aria-describedby='hotstringGlobalAbbrHintStatus'/u);
  assert.match(dashboardShell, /id='hotstringGlobalAbbrHintStatus'/u);
  assert.match(
    dashboard,
    /function hotstringGlobalAbbrSuggestion\(\)[\s\S]*?currentHotstringSearchEntries\.forEach[\s\S]*?exact:\s*hotstringAbbrConflict/u,
  );
  assert.match(dashboard, /completion\.textContent = suffix \+ ' → ' \+ replacement/u);
  assert.match(dashboard, /function syncHotstringGlobalSaveState[\s\S]*?renderHotstringGlobalAbbrHint\(\)/u);
});

test("backend rejects global duplicate abbreviations before writing files or creating categories", () => {
  const editor = read("includes/hotstring_editor.ahk");
  const validatorStart = editor.indexOf("static ValidateGlobalAbbreviationsAvailable");
  const validatorEnd = editor.indexOf("static AbbrMatches", validatorStart);
  const createStart = editor.indexOf("static CreateCategoryAndAddEntry");
  const createEnd = editor.indexOf("static AddEntry(", createStart);

  assert.ok(validatorStart >= 0 && validatorEnd > validatorStart);
  assert.match(
    editor.slice(validatorStart, validatorEnd),
    /this\.AllEntries\(\)[\s\S]*?excludedCategoryId[\s\S]*?this\.AbbrMatches\(entry\.abbr, entry\.options, abbr, options\)[\s\S]*?ok: false/u,
  );
  assert.match(
    editor,
    /static AddDashboardEntry[\s\S]*?ValidateGlobalAbbreviationsAvailable\(\[abbr\], options\)[\s\S]*?AddEntryToCategoryFile/u,
  );
  assert.match(
    editor,
    /static AddDashboardEntries[\s\S]*?ValidateGlobalAbbreviationsAvailable\(prepared\.abbrs, options\)[\s\S]*?AddEntriesToCategoryFile/u,
  );
  assert.match(
    editor,
    /static AddEntry\([\s\S]*?ValidateGlobalAbbreviationsAvailable\(\[abbr\], options\)[\s\S]*?AddEntryToCategoryFile/u,
  );
  assert.match(
    editor,
    /static AddEntries\([\s\S]*?ValidateGlobalAbbreviationsAvailable\(prepared\.abbrs, options\)[\s\S]*?AddEntriesToCategoryFile/u,
  );
  assert.ok(createStart >= 0 && createEnd > createStart);
  const create = editor.slice(createStart, createEnd);
  assert.match(create, /ValidateGlobalAbbreviationsAvailable\(preparedAbbrs\.abbrs, options\)/u);
  assert.ok(create.indexOf("ValidateGlobalAbbreviationsAvailable") < create.indexOf("DirCreate("));
  assert.match(create, /lines\.Push\(this\.HotstringLine\(options, abbr, replacement\)\)/u);
  assert.ok(create.indexOf("this.WriteLines(filePath, lines)") < create.indexOf("HotstringSettings.AddUserCategory"));
  assert.match(create, /if !added\.ok \{[\s\S]*?FileDelete\(filePath\)/u);
});

test("editing and moving hotstrings preflight global duplicates before mutation", () => {
  const editor = read("includes/hotstring_editor.ahk");
  const method = (name, nextName) => {
    const start = editor.indexOf(`static ${name}`);
    const end = editor.indexOf(`static ${nextName}`, start + 1);
    assert.ok(start >= 0 && end > start, `${name} source range`);
    return editor.slice(start, end);
  };

  const moveGroup = method("MoveDashboardGroup", "MoveDashboardEntry");
  assert.match(moveGroup, /ValidateGlobalAbbreviationsAvailable\(prepared\.abbrs, options, sourceCategoryId, entryIds\)/u);
  assert.ok(moveGroup.indexOf("ValidateGlobalAbbreviationsAvailable") < moveGroup.indexOf("RemoveGroupEntries"));

  const moveEntry = method("MoveDashboardEntry", "UpdateEntryResult");
  assert.match(moveEntry, /ValidateGlobalAbbreviationsAvailable\(\[abbr\], options, sourceCategoryId, \[entryId\]\)/u);
  assert.ok(moveEntry.indexOf("ValidateGlobalAbbreviationsAvailable") < moveEntry.indexOf("sourceLines.RemoveAt"));

  const update = method("UpdateEntryResult", "EntryActionJson");
  assert.match(update, /ValidateGlobalAbbreviationsAvailable\(\[abbr\], options, categoryId, \[entryId\]\)/u);
  assert.ok(update.indexOf("ValidateGlobalAbbreviationsAvailable") < update.indexOf("this.WriteLines"));

  const sync = method("SyncGroupResult", "DeleteGroupResult");
  assert.match(sync, /ValidateGlobalAbbreviationsAvailable\(prepared\.abbrs, options, categoryId, entryIds\)/u);
  assert.ok(sync.indexOf("ValidateGlobalAbbreviationsAvailable") < sync.indexOf("RemoveGroupEntries"));
});

test("duplicate checks use the same case-folded е/ё key as VS Code expansion", () => {
  const editor = read("includes/hotstring_editor.ahk");
  const dashboard = read("includes/dashboard_script_hotstrings.ahk");
  const quickDialog = read("includes/hotstring_create_dialog.ahk");

  assert.match(editor, /static AbbrRuntimeKey\(abbr\)[\s\S]*?StrReplace\(StrLower\(Trim\(abbr\)\), "ё", "е"\)/u);
  assert.match(editor, /static AbbrMatches[\s\S]*?AbbrRuntimeKey\(entryAbbr\)[\s\S]*?AbbrRuntimeKey\(abbr\)/u);
  for (const source of [dashboard, quickDialog]) {
    assert.match(source, /function normalizeHotstringAbbrKey[\s\S]*?toLocaleLowerCase\('ru-RU'\)[\s\S]*?replace\(\/ё\/g, 'е'\)/u);
  }
  assert.match(dashboard, /function hotstringAbbrConflict[\s\S]*?normalizeHotstringAbbrKey/u);
});

test("name-category saves use bare replacements while legacy entries display them without migration", () => {
  const editor = read("includes/hotstring_editor.ahk");
  const method = (name) => {
    const start = editor.indexOf(`static ${name}`);
    const end = editor.indexOf("\n    static ", start + 1);
    assert.ok(start >= 0 && end > start, `${name} source range`);
    return editor.slice(start, end);
  };

  assert.match(
    editor,
    /static IsNamesCategory\(categoryId\)[\s\S]*?"imena"[\s\S]*?static NormalizeReplacementForCategory\(categoryId, replacement\)[\s\S]*?RegExReplace\(Trim\(replacement\), ":\\s\*\$"\)/u,
  );
  for (const name of [
    "AddDashboardEntry",
    "AddDashboardEntries",
    "AddEntry(",
    "AddEntries(",
    "MoveDashboardGroup",
    "MoveDashboardEntry",
    "UpdateEntryResult",
    "SyncGroupResult",
  ]) {
    assert.match(method(name), /NormalizeReplacementForCategory/u, `${name} normalizes replacement`);
  }

  assert.match(
    method("CreateCategoryAndAddEntry"),
    /NormalizeReplacementForCategory\(prepared\.category\.id, replacement\)/u,
  );
  assert.match(
    method("ParseLines"),
    /rawReplacement := replacement[\s\S]*?displayReplacement :=[\s\S]*?NormalizeReplacementForCategory\(categoryId, replacement\)/u,
  );
  assert.doesNotMatch(method("SortHotstringFile"), /NormalizeReplacementForCategory/u);
  assert.match(method("WriteCategoryFile"), /NormalizeReplacementForCategory\(categoryId, entry\.rawReplacement\)/u);
});

test("all hotstring mutations publish the shared catalog revision signal", () => {
  const runtime = read("includes/hotstring_runtime.ahk");
  const guard = read("includes/hotstring_guard.ahk");

  assert.match(runtime, /static catalogRevisionFile := "hotstrings-revision\.txt"/u);
  assert.match(
    runtime,
    /static MarkStyleDataChanged\(\)\s*\{[\s\S]*?this\.NotifyCatalogChanged\(\)[\s\S]*?\}/u,
  );
  assert.match(
    runtime,
    /static NotifyCatalogChanged\(\)\s*\{[\s\S]*?AppUtil\.WriteTextAtomic\(path, token, "UTF-8"\)[\s\S]*?\}/u,
  );
  assert.match(
    guard,
    /static Reset\(\*\)\s*\{[\s\S]*?HotstringRuntime\.NotifyCatalogChanged\(\)[\s\S]*?\}/u,
  );
});

test("transient TypeMate dialogs restore VS Code focus after foreground close", () => {
  const nameDialog = read("includes/name_input_dialog.ahk");
  const quickDialogs = [
    nameDialog,
    read("includes/find_replace_dialog.ahk"),
    read("includes/hotstring_create_dialog.ahk"),
  ];

  assert.match(
    nameDialog,
    /static CaptureEditorFocusTarget\(dialogHwnd, referenceHwnd := 0\)[\s\S]*?IsDialogHotkeyScope\(dialogHwnd\)[\s\S]*?AppController\.IsUsableVscodeWindow\(referenceHwnd\)[\s\S]*?AppController\.ResolveVlcReferenceEditor\(referenceHwnd\)/u,
  );
  assert.match(
    nameDialog,
    /static RestoreEditorFocus\(editorHwnd\)[\s\S]*?AppController\.IsUsableVscodeWindow\(editorHwnd\)[\s\S]*?for delay in \[90, 240\][\s\S]*?RestoreEditorFocusIfTransient/u,
  );
  assert.match(
    nameDialog,
    /static RestoreEditorFocusIfTransient\(editorHwnd, \*\)[\s\S]*?IsTypeMateOwnedWindow\(foregroundHwnd\)[\s\S]*?IsTransientSystemWindow\(foregroundHwnd\)[\s\S]*?IsVlcWindowForeground\(foregroundHwnd\)[\s\S]*?ActivateEditorWindow\(editorHwnd\)/u,
  );
  assert.match(
    nameDialog,
    /static ActivateEditorWindow\(editorHwnd\)[\s\S]*?WinActivate\("ahk_id " editorHwnd\)[\s\S]*?SetForegroundWindow/u,
  );

  assert.match(nameDialog, /static ReleaseDialog\(dialog, state\)[\s\S]*?this\.HideDialog\(dialog\)/u);
  for (const source of quickDialogs) {
    assert.match(
      source,
      /CaptureEditorFocusTarget\(dialogHwnd, referenceHwnd\)[\s\S]*?ReleaseDialog\(dialog, state\)[\s\S]*?RestoreEditorFocus\(restoreEditorHwnd\)/u,
    );
  }
});
