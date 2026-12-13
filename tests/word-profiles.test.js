const { test } = require("node:test");
const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const ahk = path.join(process.env.ProgramFiles || "C:\\Program Files", "AutoHotkey", "v2", "AutoHotkey64.exe");

test("Word links the exact copied name and handle across processes and leaves other annotations alone", (t) => {
  if (process.platform !== "win32" || !fs.existsSync(ahk)) return t.skip("AutoHotkey is required");
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-profiles-"));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const includes = path.resolve(__dirname, "../includes");
  function run(body) {
    const input = String.raw`#Requires AutoHotkey v2
#NoTrayIcon
#Warn VarUnset, Off
#Include ${includes}\app_paths.ahk
#Include ${includes}\app_util.ahk
#Include ${includes}\social_profile.ahk
#Include ${includes}\word_export.ahk
AppPaths.selfTestRoot := "${dir}"
OnError(Fail)
Fail(err, *) {
    FileAppend(err.Message " at " err.Line, "**", "UTF-8-RAW")
    ExitApp(1)
}
person := "Алёна Май [@a.may]"
${body}
ExitApp(0)
`;
    const result = spawnSync(ahk, ["/ErrorStdOut", "/CP65001", "*"], {
      input, encoding: "utf8", timeout: 10000, windowsHide: true,
    });
    assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
  }

  run(String.raw`
if !(SocialProfile.Annotate("Алёна Май (@a.may)") == person)
    throw Error("Wrong clipboard format")
plain := "(смех) (@a..b) (@.bad) (@not/valid) name@example.org [@already] (НРЗБ 00:00:03)"
if !(SocialProfile.Annotate(plain) == plain)
    throw Error("Unrelated text changed")
SocialProfile.Remember(person, "instagram")
SocialProfile.Remember("Автор [@other]", "youtube")
SocialProfile.Remember("Автор [@other]", "tiktok")
SocialProfile.Remember("Кто-то [@trial]", "https://example.org")
if RegExMatch(FileRead(SocialProfile.IndexPath(), "UTF-8"), "i)Алёна|a\.may|other|https:")
    throw Error("Personal data or an arbitrary URL in the index")
`);
  run(String.raw`
class Document {
    text := "Ведущий: 🙂 Алёна Май [@a.may], Гость [@a.may], [смех] и Автор [@other]." Chr(13)
        . "Гость: YouTube: [@movie] и Телеграм [@channel_123]. [@trial] [@random] [@a..b]"
    Hyperlinks => this
    added := []
    Range(start, end) => { Text: SubStr(this.text, start + 1, end - start), Font: {} }
    Add(anchor, url) {
        this.added.Push({anchor: anchor, url: url})
        return {Range: anchor}
    }
}
doc := Document()
WordExport.LinkProfiles(doc, doc.text)
if doc.added.Length != 3
    throw Error("Missing or ambiguous hyperlink")
for i, pair in [["@channel_123", "https://t.me/channel_123"], ["@movie", "https://www.youtube.com/@movie"],
    ["@a.may", "https://www.instagram.com/a.may/"]] {
    item := doc.added[i]
    if !(item.anchor.Text == pair[1]) || !(item.url == pair[2]) || !item.anchor.Font.Italic
        throw Error("Wrong link, span, order or italics")
}
`);
});
