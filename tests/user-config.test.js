const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");

const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");
const options = { skip: process.platform !== "win32" || !fs.existsSync(ahk) };
const includes = path.resolve(__dirname, "../includes");

function prepare(t) {
  const temp = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(temp, "typemate-config-test-"));
  t.after(() => {
    assert.equal(path.dirname(fs.realpathSync(root)), temp);
    fs.rmSync(root, { recursive: true, force: true, maxRetries: 10 });
  });
  fs.mkdirSync(path.join(root, "includes", "hotstrings"), { recursive: true });
  fs.mkdirSync(path.join(root, "data", "hotstrings"), { recursive: true });
  fs.writeFileSync(path.join(root, "includes", "hotstrings", "base.ahk"),
    "::stock::Stock default\n::retained::Retained default\n::edited::Original default\n");
  fs.writeFileSync(path.join(root, "data", "hotstrings", "base.ahk"),
    "::stock::Stock default\n::retained::Retained default\n::edited::Local personal shortcut\n");
  return root;
}

function runAhk(root, body) {
  const script = path.join(root, "fixture.ahk");
  const modules = ["app_paths", "app_util", "app_error_handler", "hotstring_settings", "hotstring_runtime",
    "hotstring_editor", "hotstring_guard", "spelling_replacement_manager", "user_config"];
  fs.writeFileSync(script, `\uFEFF#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
${modules.map((module) => `#Include ${path.join(includes, `${module}.ahk`)}`).join("\n")}
class AppUpdate {
    static IsManaged() => false
}
Assert(value, detail) {
    if !value
        throw Error(detail)
}
try {
    AppPaths.selfTestRoot := A_ScriptDir
    ${body}
} catch as err {
    FileAppend(err.Message " at line " err.Line Chr(10), "*", "UTF-8")
    ExitApp(1)
}
ExitApp(0)
`, "utf8");
  const result = spawnSync(ahk, ["/ErrorStdOut=UTF-8", script], { encoding: "utf8", timeout: 15000, windowsHide: true });
  assert.ifError(result.error);
  assert.equal(result.status, 0, result.stderr || result.stdout);
}

function writePortable(root, name, rows) {
  fs.writeFileSync(path.join(root, `${name}.typemate-config`), `TypeMateConfig\t1\n${rows.map((row) => row.join("\t")).join("\n")}\n`);
}

test("portable settings merge personal rules, retain conflicts, and give imported shortcuts precedence over stock", options, (t) => {
  const root = prepare(t);
  const literal = "Личное {Enter} % 🎶";
  const encode = encodeURIComponent;
  writePortable(root, "incoming", [
    ["category", "portable_personal", encode("Личная тема"), encode("Перенесённые правила"), "1"],
    ["shortcut", "portable_personal", "", "stock", encode(literal), "1"],
    ["shortcut", "portable_personal", "", "edited", encode("Incoming conflicting rule"), "1"],
    ["shortcut", "portable_personal", "", "inactive", encode("Disabled rule"), "0"],
    ["category", "disabled_topic", encode("Отключённая тема"), "", "0"],
    ["shortcut", "disabled_topic", "", "disabledCategory", encode("Disabled category rule"), "1"],
    ["spelling", encode("собако"), encode("собака")],
    ["spelling", encode("кагда"), encode("когда")],
  ]);
  runAhk(root, String.raw`
    HotstringSettings.Init()
    SpellingReplacementManager.Change("add", "кагда", "кугда")
    base := HotstringRuntime.UserCategoryFile("base")
    unchanged := FileRead(base, "UTF-8")
    parsed := UserConfig.Parse(UserConfig.ReadPortableFile(A_ScriptDir "\incoming.typemate-config"))
    plan := UserConfig.PlanImport(parsed)
    Assert(plan.categories.Length = 2 && plan.shortcuts = 3 && plan.spelling = 1 && plan.conflicts.Length = 2, "Wrong merge preview")
    Assert(FileRead(base, "UTF-8") = unchanged, "Preview changed files")
    UserConfig.Apply(plan)

    again := UserConfig.PlanImport(parsed)
    Assert(again.changes.Length = 0, "The same import wrote duplicate settings")
    Assert(HotstringSettings.HasCategoryName("Личная тема"), "Imported category not available immediately")
    Assert(SpellingReplacementManager.List().Length = 2, "Spelling rule count changed unexpectedly")
    exported := UserConfig.ExportText()
    Assert(!InStr(exported, "Retained%20default"), "A stock shortcut was exported as a personal rule")
    Assert(InStr(exported, "Local%20personal%20shortcut"), "An edited built-in shortcut was omitted from the export")
    copy := UserConfig.Parse(exported)
    Assert(copy.spelling.Length = 2, "Spelling rules did not round trip")
  `);

  const catalog = require("../vscode-extension/typemate-vscode/lib/hotstring-catalog");
  catalog.configureHotstringCatalog({ getDataDir: () => path.join(root, "data"), getRuntimeDir: () => root });
  const suggestions = catalog.readEnabledHotstringSuggestions();
  assert.equal(suggestions.get("stock")?.rawReplacement, literal);
  assert.equal(suggestions.get("retained")?.rawReplacement, "Retained default");
  assert.equal(suggestions.get("edited")?.rawReplacement, "Local personal shortcut");
  assert.equal(suggestions.has("inactive"), false);
  assert.equal(suggestions.has("disabledcategory"), false);
});

test("portable settings reject malformed input and restore published files after a concurrent change", options, (t) => {
  const root = prepare(t);
  const title = ["category", "personal", "Title", "", "1"];
  const invalidRows = [
    [["category", "../../escape", "Title", "", "1"]],
    [["category", "personal", "Title", "", "2"]],
    [["category", "personal", "%00", "", "1"]],
    [["shortcut", "missing", "", "name", "Replacement", "1"]],
    [title, ["shortcut", "personal", "X", "name", "Replacement", "1"]],
    [title, ["shortcut", "personal", "", "name", "Run%0Aanything", "1"]],
  ];
  invalidRows.forEach((rows, index) => writePortable(root, `invalid-${index + 1}`, rows));
  writePortable(root, "incoming", [
    ["category", "stock_topic", encodeURIComponent("Основные"), "", "1"],
    ["shortcut", "stock_topic", "", "stock", "Replacement", "1"],
    ["category", "personal", "New%20topic", "", "1"],
    ["shortcut", "personal", "", "newShortcut", "Replacement", "1"],
    ["spelling", encodeURIComponent("собако"), encodeURIComponent("собака")],
  ]);
  runAhk(root, String.raw`
    HotstringSettings.Init()
    original := FileRead(HotstringRuntime.UserCategoryFile("base"), "UTF-8")
    Loop ${invalidRows.length} {
        rejected := false
        try UserConfig.Parse(UserConfig.ReadPortableFile(A_ScriptDir "\invalid-" A_Index ".typemate-config"))
        catch
            rejected := true
        Assert(rejected, "Malformed portable configuration accepted")
    }
    Assert(FileRead(HotstringRuntime.UserCategoryFile("base"), "UTF-8") = original, "Invalid input modified a shortcut file")
    incoming := UserConfig.ReadPortableFile(A_ScriptDir "\incoming.typemate-config")
    plan := UserConfig.PlanImport(UserConfig.Parse(incoming))
    Assert(SpellingReplacementManager.Change("add", "собако", "собаку").ok, "Fixture failed to write concurrent data")
    rejected := false
    try UserConfig.Apply(plan)
    catch
        rejected := true
    Assert(rejected, "Import ignored a newer user edit")
    Assert(FileRead(HotstringRuntime.UserCategoryFile("base"), "UTF-8") = original, "Earlier publish was not rolled back")
    Assert(!FileExist(HotstringRuntime.UserCategoryFile(plan.categories[1].id)), "New category file was not rolled back")
    Assert(!HotstringSettings.HasCategoryName("New topic"), "New category leaked into settings after rollback")
    Assert(SpellingReplacementManager.List()[1].replacement = "собаку", "Concurrent spelling rule was overwritten")
  `);
});
