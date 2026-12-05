import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { withMockVscode } = require("../tests/mock-vscode.js");
const root = path.resolve("vscode-extension/typemate-vscode");
const extensionSource = fs.readFileSync(path.join(root, "extension.js"), "utf8");
const bootstrapSource = fs.readFileSync(path.join(root, "lib/extension-bootstrap.js"), "utf8");
const bootstrapSetupSource = fs.readFileSync(path.join(root, "lib/extension-bootstrap-setup.js"), "utf8");
const wiringSource = `${extensionSource}\n${bootstrapSource}\n${bootstrapSetupSource}`;

const libPaths = {
  subtitleAutocomplete: "./lib/subtitle-autocomplete.js",
  hotstringHints: "./lib/hotstring-hints.js",
  hotstringExpansion: "./lib/hotstring-expansion.js",
  hotstringCatalog: "./lib/hotstring-catalog.js",
  capitalizationCorrection: "./lib/capitalization-correction.js",
  typemateStatus: "./lib/typemate-status.js",
  typemateProcess: "./lib/typemate-process.js",
  participantNames: "./lib/participant-names.js",
  speakerSidecars: "./lib/speaker-sidecars.js",
  typematePaths: "./lib/typemate-paths.js",
  typingCorrections: "./lib/typing-corrections.js",
  inlineCompletionProvider: "./lib/inline-completion-provider.js",
  documentDecorations: "./lib/document-decorations.js",
  inlineCompletionIpc: "./lib/inline-completion-ipc.js",
  doubleSpaceComma: "./lib/double-space-comma.js",
  problems: "./lib/problems.js",
  russianQuotes: "./lib/russian-quotes.js",
  hyphenLogic: "./lib/hyphen-logic.js",
};

function importedFrom(source, moduleName) {
  const marker = `} = ${moduleName};`;
  const end = source.indexOf(marker);
  if (end < 0) {
    return new Set();
  }

  const start = source.lastIndexOf("const {", end);
  const body = source.slice(start + 7, end);
  return new Set(
    body
      .split(",")
      .map((binding) => binding.trim())
      .filter(Boolean),
  );
}

const locals = new Set([...wiringSource.matchAll(/^(?:async )?function ([A-Za-z_$][\w$]*)\(/gm)].map((match) => match[1]));
const unresolved = [];

withMockVscode(() => {
for (const [moduleName, relativePath] of Object.entries(libPaths)) {
  const mod = require(path.join(root, relativePath));
  const imported = importedFrom(wiringSource, moduleName);
  const directImport = `require("${relativePath.replace(/^\.\/lib\//u, "./").replace(/\.js$/u, "")}")`;
  const directBindings = importedFrom(wiringSource, directImport);

  for (const key of Object.keys(mod)) {
    if (typeof mod[key] !== "function" || !wiringSource.includes(`${key}(`)) {
      continue;
    }

    if (imported.has(key) || directBindings.has(key) || locals.has(key) || wiringSource.includes(`${moduleName}.${key}(`)) {
      continue;
    }

    unresolved.push(`${moduleName}.${key}`);
  }
}

console.log("Unresolved lib function call sites:", unresolved.length ? unresolved.join(", ") : "(none)");

function failSmoke(label) {
  console.log(`${label}: FAIL`);
  process.exitCode = 1;
}

function passSmoke(label) {
  console.log(`${label}: ok`);
}

function textDocument(lines) {
  return {
    uri: { toString: () => "file:///typemate-audit.srt" },
    lineAt: (line) => ({ text: lines[line] || "" }),
  };
}

function insertionChange(line, character, text) {
  return {
    range: { start: { line, character } },
    text,
    rangeLength: 0,
  };
}

try {
  const api = require(path.join(root, "extension.js"))._private;
  api.configureSubtitleAutocomplete({ builtinParticipantDefaults: () => api.DEFAULT_NAMES });
  api.configureRussianQuotes({ forceRussianLayout: true });

  if (api.resolveRussianQuoteReplacement("Нурсулu: «Мне кажется", "", '"') !== "»") {
    failSmoke("Russian quote close smoke test");
  } else {
    passSmoke("Russian quote close smoke test");
  }

  const outerOpen = api.OUTER_OPEN;
  const outerClose = api.OUTER_CLOSE;
  const innerOpen = api.RUSSIAN_INNER_OPENING_QUOTE;
  const innerClose = api.RUSSIAN_INNER_CLOSING_QUOTE;
  const closedBlock = `${outerOpen}${innerOpen}${innerClose}${outerClose}`;

  if (api.resolveRussianQuoteReplacement(`${outerOpen}${innerOpen}${innerClose}`, "", '"') !== outerClose) {
    failSmoke("Russian quote outer close after inner pair smoke test");
  } else {
    passSmoke("Russian quote outer close after inner pair smoke test");
  }

  if (api.resolveRussianQuoteReplacement(`${closedBlock} `, "", '"') !== outerOpen) {
    failSmoke("Russian quote cycle restart after space smoke test");
  } else {
    passSmoke("Russian quote cycle restart after space smoke test");
  }

  const names = ["Карлыгаш", "Нурсулу", "Айзере"];
  const line = "Айзере: К";
  const participantResult = api.createPreferredTypeMateCompletionSync(
    { lineAt: () => ({ text: line }) },
    { line: 0, character: line.length },
    { get: (_key, fallback) => fallback },
    names,
  );

  if (participantResult.completion.insertText !== "арлыгаш " || !participantResult.completion.ghost) {
    failSmoke("Preferred participant completion smoke test");
  } else {
    passSmoke("Preferred participant completion smoke test");
  }

  const suggestions = new Map([
    [
      "квд",
      {
        categoryId: "base",
        options: "",
        abbr: "квд",
        replacement: "как вы думаете",
        rawReplacement: "как вы думаете",
      },
    ],
  ]);
  const singleSpaceExpansion = api.createHotstringExpansionPlan(
    textDocument(["квд "]),
    insertionChange(0, "квд".length, " "),
    suggestions,
  );
  if (!singleSpaceExpansion || singleSpaceExpansion.replacement !== "Как вы думаете ") {
    failSmoke("Hotstring single-space expansion smoke test");
  } else {
    passSmoke("Hotstring single-space expansion smoke test");
  }

  const expanded = "Как вы думаете";
  const armedAfterExpansion = api.createDoubleSpaceCommaCandidateAfterHotstringExpansion(
    textDocument([`${expanded} `]),
    singleSpaceExpansion,
    1000,
  );
  const secondSpace = api.createDoubleSpaceCommaPlan(
    textDocument([`${expanded}  `]),
    insertionChange(0, `${expanded} `.length, " "),
    armedAfterExpansion,
    1120,
    450,
    suggestions,
  );
  if (
    !armedAfterExpansion ||
    secondSpace.kind !== "replace" ||
    secondSpace.replacement !== ", "
  ) {
    failSmoke("Double-space hotstring comma smoke test");
  } else {
    passSmoke("Double-space hotstring comma smoke test");
  }

  const enabledDefaults = api.createEnabledHotstringCategoriesFromSettings("");
  if (!enabledDefaults.has("base") || enabledDefaults.has("__enabled")) {
    failSmoke("Hotstring catalog defaults smoke test");
  } else {
    passSmoke("Hotstring catalog defaults smoke test");
  }

  const resolvedJob = api.resolveAutocompleteJob(
    {
      jobs: [
        {
          id: "job-1",
          hasSubtitle: true,
          subtitlePath: "C:\\work\\clip.srt",
          transcriptPolished: true,
          mediaFileName: "clip.mp4",
        },
      ],
    },
    { filename: "clip.mp4", time: 12 },
  );
  if (!resolvedJob || resolvedJob.id !== "job-1") {
    failSmoke("VLC job resolution smoke test");
  } else {
    passSmoke("VLC job resolution smoke test");
  }
} catch (error) {
  console.error(error);
  process.exitCode = 1;
}
});
