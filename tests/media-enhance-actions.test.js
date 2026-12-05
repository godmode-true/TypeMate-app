const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const { assert } = require("./helpers");

test("media processing exposes deepfilter cleanup actions", () => {
  const includesDir = path.resolve(__dirname, "../includes");
  const mediaSource = fs.readFileSync(path.join(includesDir, "media_actions.ahk"), "utf8");
  const bridgeSource = fs.readFileSync(path.join(includesDir, "dashboard_bridge.ahk"), "utf8");
  const panelsSource = fs.readFileSync(path.join(includesDir, "dashboard_panels.ahk"), "utf8");

  assert.match(mediaSource, /static CleanAudio\(\)/u);
  assert.match(mediaSource, /case "cleanAudioMp4"/u);
  assert.match(mediaSource, /DeepFilterSetup/u);
  assert.match(bridgeSource, /case "mediaCleanAudio"/u);
  assert.match(bridgeSource, /case "mediaCleanVideo"/u);
  assert.match(panelsSource, /mediaCleanAudioMp4/u);
  assert.match(panelsSource, /Очистить аудиозапись/u);
  assert.match(mediaSource, /WriteEnhanceParams/u);
  assert.match(mediaSource, /-ParamsPath/u);
});
