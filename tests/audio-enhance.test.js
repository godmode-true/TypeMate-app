const { test } = require("node:test");
const fs = require("node:fs");
const path = require("node:path");
const { assert } = require("./helpers");

test("audio enhance modules define auto plan and deep-filter setup", () => {
  const includesDir = path.resolve(__dirname, "../includes");
  const pipelineSource = fs.readFileSync(path.join(includesDir, "pipeline_settings.ahk"), "utf8");
  const deepFilterSource = fs.readFileSync(path.join(includesDir, "deepfilter_setup.ahk"), "utf8");
  const audioEnhanceSource = fs.readFileSync(path.join(includesDir, "audio_enhance.ahk"), "utf8");

  assert.match(pipelineSource, /static IsEnhanceAudioEnabled\(\)/u);
  assert.match(deepFilterSource, /deep-filter-0\.5\.6-x86_64-pc-windows-msvc/u);
  assert.match(deepFilterSource, /DownloadProgressPath\(\)/u);
  assert.match(deepFilterSource, /Write-TypeMateProgress/u);
  assert.match(audioEnhanceSource, /static PlanFromLevelsForListening\(levels\)/u);
  assert.match(audioEnhanceSource, /static PlanFromLevelsForAsr\(levels\)/u);
  assert.match(audioEnhanceSource, /static BuildStandalonePlan\(mediaPath, ffmpegPath, workDir\)/u);
  assert.match(audioEnhanceSource, /ProfileListening/u);
  assert.match(audioEnhanceSource, /ProfileAsr/u);
  assert.match(audioEnhanceSource, /static AnalyzeLevels\(mediaPath, ffmpegPath, jobDir\)/u);
  assert.match(audioEnhanceSource, /useDeepFilter/u);
});

test("audio enhance ASR plan skips clean and light recordings", () => {
  const audioEnhanceSource = fs.readFileSync(
    path.resolve(__dirname, "../includes/audio_enhance.ahk"),
    "utf8",
  );

  assert.doesNotMatch(audioEnhanceSource, /attenLimDb := 78/u);
  assert.doesNotMatch(audioEnhanceSource, /attenLimDb := 65/u);
  assert.doesNotMatch(audioEnhanceSource, /attenLimDb := 52/u);
  assert.match(audioEnhanceSource, /static PlanFromLevelsForAsr\(levels\)[\s\S]*?enabled: false/u);
  assert.match(audioEnhanceSource, /case "light":[\s\S]*?оставляю оригинал/u);
  assert.match(audioEnhanceSource, /case "heavy":[\s\S]*?plan\.attenLimDb := 18/u);
  assert.doesNotMatch(audioEnhanceSource, /dynamicRange >= 22/u);
});
