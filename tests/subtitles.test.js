const { test } = require("node:test");
const http = require("node:http");
const {
  SUBTITLE_MAX_CONTEXT_WORDS, getSubtitleWordsAtAcceptedWord, findUniqueAcceptedSubtitleWord,
} = require("../vscode-extension/typemate-vscode/lib/subtitle-word-timing");
const { prepareSubtitleCommasForTyping } = require("../vscode-extension/typemate-vscode/lib/srt-parse");
const { withMockVscode } = require("./mock-vscode");
const {
  api,
  assert,
  config,
  fs,
  os,
  path,
  textDocument,
} = require("./helpers");

test("next unclear mark follows text order, skips action intervals, and wraps", () => {
  withMockVscode(() => {
    const { findTranscriptPlaybackMarks, findNextUnclearMark } = require("../vscode-extension/typemate-vscode/lib/vlc-timecode-links");
    const document = textDocument([
      "(00:00:10 – 00:00:12) — ДЕЙСТВИЕ",
      "Ответ (НРЗБ 00:01:20) и (НРЗБ 00:01:05).",
    ]);
    const marks = findTranscriptPlaybackMarks(document);
    const first = findNextUnclearMark(marks, { line: 0, character: 0 });
    assert.equal(first.mark.seconds, 80);
    assert.equal(first.total, 2);
    const next = findNextUnclearMark(marks, { line: first.mark.line, character: first.mark.end });
    assert.equal(next.mark.seconds, 65);
    assert.equal(next.number, 2);
    const wrapped = findNextUnclearMark(marks, { line: next.mark.line, character: next.mark.end });
    assert.deepEqual(wrapped, { ...first, wrapped: true });
    assert.equal(findNextUnclearMark(marks.slice(0, 1), { line: 0, character: 0 }), null);
  });
});

test("only a cold transcript viewport restores the saved scroll and directional selection", () => {
  const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/transcript-view-state");
  const cached = require.cache[modulePath];
  delete require.cache[modulePath];
  try {
    const { restoreTranscriptView, viewSignature } = withMockVscode(() => require(modulePath));
    const lines = ["Начало", "Первая реплика", "Продолжение", "Последняя реплика"];
    let revealed;
    const editor = { document: textDocument(lines), revealRange: (range) => { revealed = range.start.line; } };
    const origin = { top: [0, 0], selections: [{ anchor: [0, 0], active: [0, 0] }] };
    const saved = { top: [1, 0], selections: [{ anchor: [3, 4], active: [2, 3] }] };
    saved.signature = viewSignature(editor.document, saved);
    assert.equal(restoreTranscriptView(editor, saved, saved), false);
    assert.equal(restoreTranscriptView(editor, origin, { ...saved, signature: "different" }), false);
    for (const damaged of [
      { ...saved, top: [1, -1] },
      { ...saved, selections: [null] },
      { ...saved, selections: [{ ...saved.selections[0], active: [2] }] },
      { ...saved, selections: [{ ...saved.selections[0], active: [2, 999] }] },
      { ...saved, selections: [{ ...saved.selections[0], active: [999, 0] }] },
    ]) {
      assert.equal(restoreTranscriptView(editor, origin, damaged), false);
    }
    editor.document = textDocument(lines.with(2, "Изменённая реплика"));
    assert.equal(restoreTranscriptView(editor, origin, saved), false);
    editor.document = textDocument(lines);
    assert.equal(restoreTranscriptView(editor, origin, saved), true);
    assert.equal(revealed, 1);
    assert.deepEqual([editor.selections[0].anchor.line, editor.selections[0].anchor.character], [3, 4]);
    assert.deepEqual([editor.selections[0].active.line, editor.selections[0].active.character], [2, 3]);
  } finally {
    if (cached) require.cache[modulePath] = cached;
    else delete require.cache[modulePath];
  }
});

test("transcript viewport recovers from old storage and skips an unchanged save", async () => {
  const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/transcript-view-state");
  const cached = require.cache[modulePath];
  delete require.cache[modulePath];
  const key = "file:///example.txt";
  const first = { line: 0, character: 0 };
  const editor = {
    document: { ...textDocument(["Начало", "Конец"]), uri: { scheme: "file", fsPath: "example.txt", toString: () => key } },
    visibleRanges: [{ start: first }],
    selections: [{ anchor: first, active: first }],
  };
  let storage = null;
  let savedCount = 0;
  let scroll;
  const subscription = () => ({ dispose() {} });
  const window = {
    activeTextEditor: editor,
    onDidChangeActiveTextEditor: subscription,
    onDidChangeTextEditorSelection: subscription,
    onDidChangeTextEditorVisibleRanges(listener) { scroll = listener; return subscription(); },
    onDidChangeWindowState: subscription,
  };
  const context = {
    subscriptions: [],
    globalState: {
      get: () => storage,
      async update(_key, value) { storage = value; savedCount += 1; },
    },
  };
  try {
    const { registerTranscriptViewState, flushTranscriptViewState } = withMockVscode(() => require(modulePath), { window });
    registerTranscriptViewState(context);
    await flushTranscriptViewState();
    scroll({ textEditor: editor });
    await flushTranscriptViewState();
    assert.equal(savedCount, 1);
    storage["file:///old.txt"] = null;
    editor.visibleRanges = [{ start: { line: 1, character: 0 } }];
    scroll({ textEditor: editor });
    await flushTranscriptViewState();
    assert.equal(savedCount, 2);
    assert.deepEqual(Object.keys(storage), [key]);
    assert.deepEqual(storage[key].top, [1, 0]);
  } finally {
    for (const item of context.subscriptions) item.dispose();
    if (cached) require.cache[modulePath] = cached;
    else delete require.cache[modulePath];
  }
});

test("cached SRT preparation adds safe commas inside and across cues without joining replies", () => {
  const srt = [
    "То, что они стараются", "чтобы больше людей", "Вы тоже так думаете что ли?", "Не знаю что ли делать.",
    "Возьмём оба предложения", "а потом посмотрим.", "Он ответил коротко", "— а потом?",
    "Было дорого а вкус тот же.", "Буква а не нужна.", "А как это было?", "Это сделали для того чтобы помочь.",
  ].map((cue, index) => `${index + 1}\n01:49:${String(2 * index).padStart(2, "0")},000 --> ` +
    `01:49:${String(2 * index + 2).padStart(2, "0")},000\n${cue}`).join("\n\n");
  const blocks = prepareSubtitleCommasForTyping(api.parseSrt(srt));
  assert.equal(blocks[0].words.at(-1).after, ", ");
  assert.equal(blocks[2].words.find((word) => word.norm === "думаете").after, ", ");
  assert.equal(blocks[3].words.find((word) => word.norm === "знаю").after, " ");
  assert.equal(blocks[4].words.at(-1).after, ", ");
  assert.equal(blocks[6].words.at(-1).after, "");
  assert.equal(blocks[8].words[1].after, ", ");
  assert.equal(blocks[9].words[0].after, " ");
  assert.equal(blocks[10].words[0].after, " ");
  assert.equal(blocks[11].words.find((word) => word.norm === "того").after, " ");
  const disabled = prepareSubtitleCommasForTyping(api.parseSrt(srt), new Set([
    "comma_before_чтобы_subordinate_clause", "comma_before_а_coordinate_clause",
  ]));
  assert.equal(disabled[0].words.at(-1).after, "");
  assert.equal(disabled[8].words[1].after, " ");
});

test("prepared subtitles restore clear commas before чтобы inside and between nearby cues", () => {
  const cues = ["Мы изменили дизайн чтобы было удобнее.", "Я добавил картинку", "чтобы её показать.",
    "Сделай так чтобы было удобно.", "Не то чтобы я согласился.", "Вместо того чтобы уйти он стал спорить.",
    "Я пришёл не чтобы спорить, а чтобы договориться.", "Нас позвали чтобы помочь."];
  const srt = cues.map((text, i) =>
    String(i + 1) + "\n00:00:" + String(i * 2).padStart(2, "0") + ",000 --> 00:00:" +
    String(i * 2 + 2).padStart(2, "0") + ",000\n" + text).join("\n\n");
  const blocks = prepareSubtitleCommasForTyping(api.parseSrt(srt));
  assert.equal(blocks[0].words.find((word) => word.norm === "дизайн").after, ", ");
  assert.equal(blocks[1].words.at(-1).after, ", ");
  assert.equal(blocks[3].words.find((word) => word.norm === "так").after, ", ");
  assert.equal(blocks[4].words.find((word) => word.norm === "то").after, " ");
  assert.equal(blocks[5].words.find((word) => word.norm === "того").after, " ");
  assert.equal(blocks[6].words.find((word) => word.norm === "не").after, " ");
  assert.equal(blocks[7].words.find((word) => word.norm === "позвали").after, ", ");
  const disabled = prepareSubtitleCommasForTyping(api.parseSrt(srt), new Set(["comma_before_чтобы_subordinate_clause"]));
  assert.equal(disabled[1].words.at(-1).after, "");
});

test("native subtitle suggestions keep verified commas and whole decimal numbers", () => {
  withMockVscode(() => {
    const modulePath = require.resolve("../vscode-extension/typemate-vscode/lib/inline-completion-provider");
    const cached = require.cache[modulePath];
    delete require.cache[modulePath];
    try {
      const provider = require(modulePath);
      const makeOffer = (cues, line, disabled = new Set()) => {
        const content = cues.map((text, index) =>
          (index + 1) + "\n00:00:0" + (index * 2) + ",000 --> 00:00:0" + (index * 2 + 2) + ",000\n" + text
        ).join("\n\n");
        const words = api.getSubtitleWordsNearTime(prepareSubtitleCommasForTyping(api.parseSrt(content), disabled), 0.2);
        const document = {
          ...textDocument([line]),
          uri: { scheme: "file", toString: () => "file:///subtitle-punctuation.txt" },
          version: 1,
        };
        const position = { line: 0, character: line.length };
        const subtitleContext = {
          words, mediaIdentity: "playlist:test|path:fixture", subtitleKey: "fixture.srt|original",
          contextStatus: "matched", currentTime: 0.2,
        };
        const completion = provider.createSubtitleInlineCompletionFromContext(
          "text", subtitleContext, document, position, line, [], config(),
        );
        return provider.createTypeMateInlineCompletionItem(document, position, line, completion)?.insertText;
      };

      assert.equal(makeOffer(["Я думаю, что так удобнее."], "Я "), "думаю, ");
      assert.equal(makeOffer(["если про идею, то это молодежь"], "Лала: Если про "), "идею, ");
      assert.equal(makeOffer(["если про идею, то это молодежь"], "Если про ид"), "идею, ");
      assert.equal(makeOffer(["если про идею, то это молодежь"], "Если про идею"), "идею, то ");
      assert.equal(makeOffer(["Берём яблоки, груши, киви."], "Берём "), "яблоки, ");
      assert.equal(makeOffer(["Если он согласен,", "то хорошо."], "Если он "), "согласен, ");
      assert.equal(makeOffer(["Если он согласен", "то хорошо."], "Если он "), "согласен ");
      assert.equal(makeOffer(["Я за то, чтобы продолжить."], "Я за "), "то, ");
      assert.equal(makeOffer(["Не то, чтобы я согласился."], "Не "), "то ");
      assert.equal(makeOffer(["Я думаю,", "что так удобнее."], "Я ду"), "думаю, ");
      assert.equal(makeOffer(["Мы изменили дизайн", "чтобы было удобнее."], "Мы изменили "), "дизайн, ");
      assert.equal(makeOffer(["Мы согласились,", "но сроки остались."], "Мы "), "согласились, ");
      assert.equal(makeOffer(["Мы согласились,", "— но сроки остались."], "Мы "), "согласились ");
      assert.equal(makeOffer(["Тогда поднимите, пожалуйста, руки."], "Тогда "), "поднимите, ");
      assert.equal(makeOffer(["Тогда поднимите, пожалуйста, руки."], "Тогда поднимите, "), "пожалуйста, ");
      assert.equal(makeOffer(["Я сказал, что угодно."], "Я "), "сказал ");
      assert.equal(makeOffer(["Я думаю, что так удобнее."], "Я ", new Set(["comma_before_что_subordinate_clause"])), "думаю ");
      assert.equal(makeOffer(["Цена 12,5 тысячи."], "Цена "), "12,5 ");
      assert.equal(makeOffer(["Цена 12,5 тысячи."], "Цена 12"), "12,5 ");
      assert.equal(makeOffer(["Цена 12,5 тысячи."], "Цена 12,5 "), "тысячи. ");
      assert.equal(makeOffer(["Звонил пять-шесть раз."], "Звонил "), "пять-шесть ");
      assert.equal(makeOffer(["Звонил 9–10 раз."], "Звонил "), "9–10 ");
      assert.equal(makeOffer(["Звонил 9–10 раз."], "Звонил 9"), "9–10 ");
      assert.equal(makeOffer(["Звонил 9–10 раз."], "Звонил 9–10 "), "раз. ");
      const score = ["По шкале, где 10 — это отличный результат."];
      assert.equal(makeOffer(score, "По шкале, где 10"), "10 — это ");
      assert.equal(makeOffer(score, "По шкале, где 10 — "), "это ");
      assert.equal(makeOffer(["Работа – это важно."], "Работа "), "– это ");
      assert.equal(makeOffer(["Прошли 70% пути."], "Прошли 70% "), "пути. ");
      assert.equal(api.getInlineCompletionTriggerKind("Прошли 70% ", []), "text");
      assert.equal(api.getInlineCompletionTriggerKind("Где 10 — ", []), "text");
      assert.equal(makeOffer(["Нужно и так далее."], "Нужно и так "), "далее. ");
    } finally {
      if (cached) require.cache[modulePath] = cached;
      else delete require.cache[modulePath];
    }
  });
});

test("confirmed subtitle acceptance can roll a small context forward while VLC remains paused", () => {
  const blocks = Array.from({ length: 35 }, (_, cue) => ({
    start: cue * 2, end: cue * 2 + 2,
    words: ["этап", String(cue), "строка"].map((text) => ({ text, norm: text, after: " " })),
  }));
  let anchor = { subtitleBlockIndex: 0, subtitleWordIndex: 1, norm: "0" };
  for (let cue = 1; cue < blocks.length; cue += 1) {
    const window = getSubtitleWordsAtAcceptedWord(blocks, anchor);
    assert.ok(window.length <= SUBTITLE_MAX_CONTEXT_WORDS);
    assert.equal(window.find((word) => word.norm === anchor.norm).subtitleBlockIndex, cue - 1);
    anchor = findUniqueAcceptedSubtitleWord(window, ["этап", String(cue)]);
    assert.equal(anchor?.subtitleBlockIndex, cue);
  }
  assert.ok(blocks[anchor.subtitleBlockIndex].start > 60);
  assert.equal(findUniqueAcceptedSubtitleWord([
    { norm: "один" }, { norm: "два" }, { norm: "один" }, { norm: "два" },
  ], ["один", "два"]), null);
});

test("parseSrt extracts normalized words and timing", () => {
  const blocks = api.parseSrt(`
1
00:00:01,000 --> 00:00:03,500
Привет, <i>мир</i>!

2
00:00:04.000 --> 00:00:06.000
{tag} Еще-тест.
`);

  assert.equal(blocks.length, 2);
  assert.equal(blocks[0].start, 1);
  assert.equal(blocks[0].end, 3.5);
  assert.deepEqual(
    blocks[0].words.map((word) => word.text),
    ["Привет", "мир"],
  );
  assert.deepEqual(
    blocks[1].words.map((word) => word.text),
    ["Еще-тест"],
  );
});

test("subtitle lookup returns current words from parsed SRT blocks", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:02,000
Первый

2
00:00:02,000 --> 00:00:06,000
Второй текст.

3
00:00:20,000 --> 00:00:22,000
Далеко
`);

  assert.equal(api.findSubtitleBlockIndex(blocks, 2.5), 1);
  assert.equal(api.findSubtitleBlockIndex(blocks, 30), -1);
  assert.deepEqual(
    api.getSubtitleWordsNearTime(blocks, 2.5).map((word) => word.text),
    ["Второй", "текст"],
  );
});

test("parseSrt skips TypeMate gap placeholder cues for autocomplete", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:02,000
Первый текст.

2
00:00:02,000 --> 00:00:20,000
[TypeMate: нет распознанной речи]

3
00:00:20,000 --> 00:00:22,000
Следующий текст.
`);

  assert.equal(blocks.length, 2);
  assert.deepEqual(
    blocks.flatMap((block) => block.words.map((word) => word.text)),
    ["Первый", "текст", "Следующий", "текст"],
  );
  for (const nearby of [
    api.getSubtitleWordsNearTime,
    api.getSubtitleWordsNearTimeWithPreviousContext,
    api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause,
  ]) {
    assert.deepEqual(nearby(blocks, 5), []);
    assert.equal(nearby(blocks, 19)[0].text, "Следующий");
  }
});

test("findSubtitleBlockIndex keeps exact fallback for non-monotonic blocks", () => {
  const blocks = [
    { start: 0, end: 10, words: [] },
    { start: 1, end: 2, words: [] },
    { start: 11, end: 12, words: [] },
  ];

  assert.equal(api.findSubtitleBlockIndex(blocks, 3), 0);
});

test("parsed overlapping cues select the first cue ending after the playhead", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Длинная реплика.

2
00:00:01,000 --> 00:00:02,000
Короткая реплика.

3
00:00:11,000 --> 00:00:12,000
Следующая реплика.
`);

  const times = [0, 1, 2, 9.9, 10, 11, 12];
  assert.deepEqual(times.map((time) => api.findSubtitleBlockIndex(blocks, time)), [0, 0, 0, 0, 2, 2, -1]);
});

test("parseSrt removes autogenerated speaker bullet dashes before replicas", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
- Так, и чем вы обычно там занимаетесь?
- Весело проводим время.

2
00:00:04,000 --> 00:00:06,000
— Сзади как сзади.
`);

  assert.deepEqual(
    blocks[0].words.map((word) => word.text),
    ["Так", "и", "чем", "вы", "обычно", "там", "занимаетесь", "Весело", "проводим", "время"],
  );
  assert.equal(blocks[0].words[6].after, "? ");
  assert.equal(
    api.createSubtitleCompletionText("Так, и чем вы обычно там занимаетесь? ", blocks[0].words, config()),
    "Весело ",
  );
  assert.deepEqual(
    blocks[1].words.map((word) => word.text),
    ["Сзади", "как", "сзади"],
  );
});

test("parseSrt removes Unicode replacement characters from subtitle words", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
А какие марки вы покуп\uFFFD Я отвечу.
`);

  assert.deepEqual(
    blocks[0].words.map((word) => word.text),
    ["А", "какие", "марки", "вы", "покуп", "Я", "отвечу"],
  );
  assert.equal(api.createSubtitleCompletionText("А какие марки вы ", blocks[0].words, config()), "покуп ");
});

test("createSubtitleCompletionText completes the next subtitle word", () => {
  const words = [
    { text: "Привет", norm: "привет", after: " " },
    { text: "мир", norm: "мир", after: ". " },
  ];

  assert.equal(api.createSubtitleCompletionText("При", words, config()), "вет ");
  assert.equal(api.createSubtitleCompletionText("Привет ", words, config()), "мир. ");
});

test("subtitle inline completion never inserts more than one word token", () => {
  assert.equal(api.limitSubtitleCompletionToSingleWord("первое второе третье "), "первое ");
  assert.equal(api.limitSubtitleCompletionToSingleWord("«Да, получила» "), "«Да, ");
  assert.equal(api.limitSubtitleCompletionToSingleWord("?» — "), "?» — ");
  assert.equal(api.limitSubtitleCompletionToSingleWord("10 процентов "), "10 ");

  const words = [{ text: "первое", norm: "первое", after: " второе третье " }];
  assert.equal(api.createSubtitleCompletionText("", words, config(), { speakerNames: [] }), "");
  assert.equal(
    api.createSubtitleCompletionText("п", words, config({ minAutocompletePrefixLength: 1 }), {
      allowWeakBlockStartPrefix: true,
    }),
    "ервое ",
  );
});

test("subtitle autocomplete adapts the next word case after manual punctuation changes", () => {
  const sentenceWords = [
    { text: "разные", norm: "разные", after: ". " },
    { text: "Приходится", norm: "приходится", after: " " },
    { text: "им", norm: "им", after: " " },
  ];
  const continuationWords = [
    { text: "Да", norm: "да", after: ", " },
    { text: "тоже", norm: "тоже", after: " " },
  ];

  assert.equal(api.createSubtitleCompletionText("по характеру разные, ", sentenceWords, config()), "приходится ");
  assert.equal(api.createSubtitleCompletionText("по характеру разные; ", sentenceWords, config()), "приходится ");
  assert.equal(api.createSubtitleCompletionText("Да. ", continuationWords, config()), "Тоже ");
});

test("subtitle autocomplete lowercases unfinished next block starts", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:02,000
Родитель проявляет заботу через внимание, поддержку

2
00:00:02,000 --> 00:00:04,000
И создание условий.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 1);

  assert.equal(
    api.createSubtitleCompletionText("Родитель проявляет заботу через внимание, поддержку ", words, config()),
    "и ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Родитель проявляет заботу через внимание, поддержку", words, config()),
    " и ",
  );
});

test("subtitle autocomplete preserves known names and hotstring titles at unfinished block starts", () => {
  const nameBlocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:02,000
я знаю

2
00:00:02,000 --> 00:00:04,000
Малика расскажет.
`);
  const titleBlocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:02,000
мы выбрали

2
00:00:02,000 --> 00:00:04,000
Kia потому что.
`);

  assert.equal(
    api.createSubtitleCompletionText("я знаю ", api.getSubtitleWordsNearTime(nameBlocks, 1), config(), {
      speakerNames: ["Малика"],
    }),
    "Малика ",
  );
  assert.equal(
    api.createSubtitleCompletionText("мы выбрали ", api.getSubtitleWordsNearTime(titleBlocks, 1), config(), {
      hotstringTitleWords: new Set(["kia"]),
    }),
    "Kia ",
  );
});

test("subtitle autocomplete capitalizes a single quoted title word", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
При СРК «мебеверин», «метеоспазмил», «тримебутин».
`)[0].words;
  const unfinishedBlocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:02,000
назначают

2
00:00:02,000 --> 00:00:04,000
«тримебутин» помогает.
`);

  assert.equal(
    api.createSubtitleCompletionText("При СРК «мебеверин», «метеоспазмил», ", words, config()),
    "«Тримебутин». ",
  );
  assert.equal(
    api.createSubtitleCompletionText("При СРК «мебеверин», «метеоспазмил», «", words, config()),
    "Тримебутин». ",
  );
  assert.equal(
    api.createSubtitleCompletionText("назначают ", api.getSubtitleWordsNearTime(unfinishedBlocks, 1), config()),
    "«Тримебутин» ",
  );
  assert.equal(
    api.createSubtitleCompletionText("назначают, ", [{ text: "тримебутин", norm: "тримебутин", before: "«", after: "» " }], config()),
    "«Тримебутин» ",
  );
});

test("subtitle autocomplete keeps known participant names capitalized after manual commas", () => {
  const words = [
    { text: "знаю", norm: "знаю", after: ". " },
    { text: "Малика", norm: "малика", after: " " },
  ];

  assert.equal(api.createSubtitleCompletionText("я знаю, ", words, config(), { speakerNames: ["Малика"] }), "Малика ");
});

test("subtitle completion hard-limits multi-line cues to one word", () => {
  const paragraph = "что психологи очень хорошо помогают пациенту, потому что у них есть какие-то страхи\nи комплексы";
  assert.equal(api.limitSubtitleCompletionToSingleWord(paragraph), "что ");
  assert.equal(api.limitSubtitleCompletionToSingleWord(` ${paragraph}`), " что ");
  assert.equal(api.limitBlankLineInlineCompletion(`Респондент: ${paragraph}`), "Респондент: что ");
  assert.equal(
    api.limitSubtitleCompletionToSingleWord(
      "ся. А те, кто только на таблетках, они не очень помогают, потому что там больше идет обучение по инсулину.",
    ),
    "ся. ",
  );
});

test("subtitle ghost preview exposes current and following words separately", () => {
  const words = [
    { text: "кружки", norm: "кружки", after: " " },
    { text: "кружки", norm: "кружки", after: " " },
    { text: "рисования", norm: "рисования", after: ". " },
  ];
  const completion = {
    insertText: api.createSubtitleCompletionText("Модератор: к", words, config(), { speakerNames: ["Модератор"] }),
    prefix: "к",
    completionText: "кружки ",
  };

  const preview = api.withSubtitleGhostPreview(completion, "Модератор: к", words, config(), {
    speakerNames: ["Модератор"],
  });

  assert.equal(preview.ghost.primaryText, "ружки ");
  assert.equal(preview.ghost.secondaryText, "кружки ");
});

test("subtitle autocomplete peels mid-phrase opening quotes onto the quoted word", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
А почему «Метформин»?
`)[0].words;
  const options = {
    allowWeakBlockStartPrefix: true,
    allowWeakInterruptedPrefix: true,
    speakerNames: ["Модератор", "Татьяна"],
  };

  assert.deepEqual(
    words.map((word) => ({ text: word.text, before: word.before || "", after: word.after })),
    [
      { text: "А", before: "", after: " " },
      { text: "почему", before: "", after: " " },
      { text: "Метформин", before: "«", after: "»?" },
    ],
  );
  assert.equal(api.createSubtitleCompletionText("А почему ", words, config(), options), "«Метформин»? ");
  assert.equal(api.createSubtitleCompletionText("А почему «", words, config(), options), "Метформин»? ");
  assert.equal(api.createSubtitleCompletionText("Модератор: А почему «", words, config(), options), "Метформин»? ");
  assert.equal(api.getInlineCompletionTriggerKind("А почему «", options.speakerNames), "text");

  const preview = api.withSubtitleGhostPreview(
    {
      insertText: api.createSubtitleCompletionText("А почему ", words, config(), options),
      prefix: "",
      completionText: "",
    },
    "А почему ",
    words,
    config(),
    options,
  );
  assert.equal(preview.ghost.primaryText, "«Метформин»? ");
  assert.equal(preview.ghost.secondaryText, "");
  assert.doesNotMatch(`${preview.ghost.primaryText}${preview.ghost.secondaryText}`, /«\s*«/u);
});

test("subtitle ghost preview keeps direct speech opening quotes with the quoted word", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Если им не нравится, они скажут: "Мне не нравится".
`)[0].words;
  const options = {
    allowWeakBlockStartPrefix: true,
    allowWeakInterruptedPrefix: true,
  };
  const completion = {
    insertText: api.createSubtitleCompletionText("если им не нравится, они ", words, config(), options),
    prefix: "",
    completionText: "",
  };

  const preview = api.withSubtitleGhostPreview(completion, "если им не нравится, они ", words, config(), options);

  assert.equal(preview.ghost.primaryText, "скажут: ");
  assert.equal(preview.ghost.secondaryText, '"Мне ');
  assert.equal(api.createSubtitleCompletionText("если им не нравится, они скажут", words, config(), options), ": ");
  assert.equal(
    api.createSubtitleCompletionText("если им не нравится, они скажут: ", words, config(), options),
    '"Мне ',
  );
  assert.equal(
    api.createSubtitleCompletionText('если им не нравится, они скажут: "', words, config(), options),
    "Мне ",
  );
  assert.equal(api.getInlineCompletionTriggerKind('если им не нравится, они скажут: "', []), "text");
});

test("subtitle autocomplete suggests dash between adjacent direct speech quotes", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Потом говорит: «Мама, энергию получила?» — «Да, получила».
`)[0].words;
  const options = {
    allowWeakBlockStartPrefix: true,
    allowWeakInterruptedPrefix: true,
  };

  assert.equal(
    api.createSubtitleCompletionText("Потом говорит: «Мама, энергию получила", words, config(), options),
    "?» — ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Потом говорит: «Мама, энергию получила?» ", words, config(), options),
    "— ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Потом говорит: «Мама, энергию получила?» — ", words, config(), options),
    "«Да, ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Потом говорит: «Мама, энергию получила?» — «", words, config(), options),
    "Да, ",
  );

  const preview = api.withSubtitleGhostPreview(
    {
      insertText: api.createSubtitleCompletionText(
        "Потом говорит: «Мама, энергию получила?» ",
        words,
        config(),
        options,
      ),
      prefix: "",
      completionText: "",
    },
    "Потом говорит: «Мама, энергию получила?» ",
    words,
    config(),
    options,
  );

  assert.equal(preview.ghost.primaryText, "— ");
  assert.equal(preview.ghost.secondaryText, "«Да, ");
});

test("subtitle ghost preview keeps full text instead of adding ellipsis", () => {
  assert.deepEqual(api.compactGhostPreview({ primaryText: "кружки ", secondaryText: "рисования " }, 12), {
    primaryText: "кружки ",
    secondaryText: "рисования ",
  });
  assert.deepEqual(api.compactGhostPreview({ primaryText: "оченьдлинноеслово ", secondaryText: "дальше " }, 10), {
    primaryText: "оченьдлинноеслово ",
    secondaryText: "дальше ",
  });
  assert.deepEqual(api.compactGhostPreview({ primaryText: "кружки ", secondaryText: "рисования " }, 4), {
    primaryText: "кружки ",
    secondaryText: "рисования ",
  });
});

test("subtitle ghost preview display keeps full text when inline budget is exhausted", () => {
  assert.deepEqual(api.compactGhostPreviewForDisplay({ primaryText: "хлебом. ", secondaryText: "следующее " }, 0), {
    primaryText: "хлебом. ",
    secondaryText: "следующее ",
  });
});

test("subtitle ghost preview keeps full text at word boundaries", () => {
  assert.deepEqual(api.compactGhostPreview({ primaryText: "первое второе третье ", secondaryText: "" }, 15), {
    primaryText: "первое второе третье ",
    secondaryText: "",
  });
});

test("subtitle ghost preview budget follows wrap column and font size", () => {
  assert.equal(
    api.estimateGhostPreviewBudget({
      linePrefix: "1234567890",
      wordWrap: "bounded",
      wordWrapColumn: 20,
      fontSize: 22,
    }),
    8,
  );
  assert.equal(
    api.estimateGhostPreviewBudget({
      linePrefix: "123456789012345678",
      wordWrap: "bounded",
      wordWrapColumn: 20,
      fontSize: 22,
    }),
    0,
  );
  assert.ok(
    api.estimateGhostWrapColumn({ wordWrap: "on", fontSize: 12 }) >
      api.estimateGhostWrapColumn({ wordWrap: "on", fontSize: 32 }),
  );
  assert.equal(api.estimateTextColumn("123\t4", 4), 5);
});

test("subtitle autocomplete uses context after speaker labels", () => {
  const words = [
    { text: "Ну", norm: "ну", after: ", " },
    { text: "когда", norm: "когда", after: " " },
    { text: "неожиданно", norm: "неожиданно", after: " " },
    { text: "ко", norm: "ко", after: " " },
    { text: "мне", norm: "мне", after: " " },
  ];

  assert.equal(api.createSubtitleCompletionText("Марина: ", words, config(), { speakerNames: ["Марина"] }), "Ну, ");
  assert.equal(
    api.createSubtitleCompletionText("Марина: когда неожи", words, config(), { speakerNames: ["Марина"] }),
    "данно ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Марина: когда неожиданно ко ", words, config(), { speakerNames: ["Марина"] }),
    "мне ",
  );
});

test("subtitle autocomplete skips matching speaker labels from subtitle text", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Анвар: Мне нравится, что она быстро действует.
`)[0].words;
  const options = { speakerNames: ["Анвар", "Модератор"] };

  assert.equal(api.createSubtitleCompletionText("Анвар: ", words, config(), options), "Мне ");
  // Editorial label may differ from SRT diarization — content chain must continue.
  assert.equal(api.createSubtitleCompletionText("Модератор: ", words, config(), options), "Мне ");
  assert.equal(api.createSubtitleCompletionText("Модератор: Мне ", words, config(), options), "нравится, ");
});

test("typed repeated stems stay in-fragment even when playhead moves ahead", () => {
  const words = api
    .parseSrt(
      `
1
00:00:00,000 --> 00:00:10,000
в тот вечер тот самый момент
`,
    )
    .flatMap((block) => block.words);
  // Attach later timing to the second "тот" so a naive playhead preference would skip "вечер".
  words.forEach((word, index) => {
    word.start = index === 3 || index === 4 ? 8 : index * 0.4;
    word.end = word.start + 0.4;
  });
  const live = words.map((word) => ({ ...word }));
  assert.equal(api.createSubtitleCompletionText("в тот ", live, config()), "вечер ");
  assert.equal(api.createSubtitleCompletionText("в тот вечер ", live, config()), "тот ");
  assert.equal(api.createSubtitleCompletionText("в тот вечер тот ", live, config()), "самый ");
});

test("subtitle autocomplete handles multi-word speaker labels", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Респондент 1: Да, согласен.
`)[0].words;

  assert.equal(api.createSubtitleCompletionText("Респондент 1: ", words, config()), "Да, ");
});

test("subtitle autocomplete keeps repeated common-word ranking off the Extension Host hot path", () => {
  const words = Array.from({ length: 64 }, (_, index) => ({
    text: "и",
    norm: "и",
    after: " ",
    subtitleRelativeBlockIndex: 0,
    subtitleWordIndex: index,
    subtitleEstimatedWordIndex: 32,
  }));
  const speakerNames = Array.from({ length: 23 }, (_, index) => `Имя ${index + 1}`);

  const startedAt = performance.now();
  const completion = api.createSubtitleCompletionText("и ", words, config(), { speakerNames });
  const elapsedMs = performance.now() - startedAt;

  assert.equal(completion, "и ");
  assert.ok(elapsedMs < 250, `common-word completion blocked for ${elapsedMs.toFixed(1)} ms`);
});

test("inline completion drops a stale editor position without reading an invalid line", () => {
  let lineAtCalls = 0;
  const editor = {
    document: {
      uri: { scheme: "file" },
      lineCount: 1,
      lineAt() {
        lineAtCalls += 1;
        throw new Error("Illegal value for line");
      },
    },
    selection: {
      active: { line: 2, character: 0 },
    },
  };

  assert.equal(api.inlineEditorTextSnapshot(editor), null);
  assert.equal(lineAtCalls, 0);
});

test("subtitle autocomplete does not continue through the next explicit speaker label", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:05,000
Модератор: Вопрос? Анвар: Ответ.
`)[0].words;

  assert.equal(
    api.createSubtitleCompletionText("Модератор: Вопрос", words, config(), { speakerNames: ["Анвар"] }),
    "? ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Модератор: Вопрос? ", words, config(), { speakerNames: ["Анвар"] }),
    "",
  );
});

test("subtitle autocomplete narrows duplicate words by accepted context", () => {
  const words = [
    { text: "где-то", norm: "где-то", after: " " },
    { text: "за", norm: "за", after: " " },
    { text: "городом", norm: "городом", after: " " },
    { text: "сделать", norm: "сделать", after: " " },
    { text: "за", norm: "за", after: " " },
    { text: "пределами", norm: "пределами", after: " " },
  ];

  assert.equal(
    api.createSubtitleCompletionText("Светлана: сделать за ", words, config(), { speakerNames: ["Светлана"] }),
    "пределами ",
  );
});

test("subtitle autocomplete respects configured minimum prefix length for weak contextless prefixes", () => {
  const words = [
    { text: "когда", norm: "когда", after: " " },
    { text: "друзья", norm: "друзья", after: " " },
  ];

  assert.equal(api.normalizeMinPrefixLength(undefined), 1);
  assert.equal(api.normalizeMinPrefixLength(""), 1);
  assert.equal(api.createSubtitleCompletionText("к", words, config()), "огда ");
  assert.equal(api.createSubtitleCompletionText("к", words, config({ minAutocompletePrefixLength: 3 })), "");
  assert.equal(api.createSubtitleCompletionText("ког", words, config()), "да ");
});

test("an auto-capitalized reply prefers the live subtitle over a matching participant", async () => {
  const names = ["Лала", "Настя"];
  const words = api.parseSrt("1\n00:00:00,000 --> 00:00:05,000\nНасколько убедительна эта идея?")[0].words;
  let live = words;
  let abbreviations = new Set();
  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => names,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => abbreviations,
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => ({
      words: live, chainWords: live, currentTime: 1, job: null, subtitleKey: "reply.srt",
    }),
  });
  const check = async (line, expected) => {
    api.clearInlineSubtitleContext();
    const document = textDocument([line]);
    const position = { line: 0, character: line.length };
    const settings = config({ minAutocompletePrefixLength: 1 });
    const sync = api.createPreferredTypeMateCompletionSync(document, position, settings, names);
    assert.equal(sync.completion.insertText, expected, line);
    const result = await api.createPreferredTypeMateCompletion(document, position, settings, names, null);
    assert.equal(result.completion.insertText, expected, line);
  };
  try {
    await check("Лала: Н", "асколько ");
    await check("Модератор: Н", "асколько ");
    await check("Н", "астя ");
    await check("Лала: А вот Н", "астя ");
    abbreviations = new Set(["н"]);
    await check("Лала: Н", "асколько ");
    live = [];
    await check("Лала: Н", "астя ");
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => null,
    });
  }
});

test("preferred inline completion honors one-letter prefix fallback", () => {
  const names = ["Нурсулу"];
  const line = "Нурсулу: Нет, к";
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:05,000
Нурсулу: Нет, как вы думаете, это так или нет?
`);
  const words = blocks[0].words;

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => names,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words, chainWords: words, job: null, currentTime: 1 }),
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const result = api.createPreferredTypeMateCompletionSync(
      textDocument([line]),
      { line: 0, character: line.length },
      config({ minAutocompletePrefixLength: undefined }),
      names,
    );

    assert.equal(result.triggerKind, "text");
    assert.equal(result.completion.insertText, "ак ");
    assert.deepEqual(result.completion.ghost, { primaryText: "ак ", secondaryText: "вы " });
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      hasAutocompleteReadyJobs: () => false,
    });
  }
});

test("inline trigger guard requires an immediate TypeMate completion", () => {
  const line = "Нурсулу: Нет, к";
  const document = {
    ...textDocument([line]),
    uri: { scheme: "file", toString: () => "file:///trigger-guard.txt" },
  };
  const position = { line: 0, character: line.length };

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => ["Нурсулу"],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    assert.equal(
      api.hasImmediateTypeMateInlineCompletion(document, position, config({ minAutocompletePrefixLength: 1 }), [
        "Нурсулу",
      ]),
      false,
    );

    const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:05,000
Нурсулу: Нет, как вы думаете?
`)[0].words;

    api.configureInlineCompletionProvider({
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words, chainWords: words, job: null, currentTime: 1 }),
    });

    assert.equal(
      api.hasImmediateTypeMateInlineCompletion(document, position, config({ minAutocompletePrefixLength: 1 }), [
        "Нурсулу",
      ]),
      true,
    );
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      hasAutocompleteReadyJobs: () => false,
    });
  }
});

test("subtitle inline completion keeps the same candidate while the typed prefix grows", () => {
  const names = ["Нурсулу"];
  const line = "Нурсулу: Нет, к";
  const nextLine = "Нурсулу: Нет, ка";
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:05,000
Нурсулу: Нет, как вы думаете?
`);
  const words = blocks[0].words;

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => names,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words, chainWords: words, job: null, currentTime: 1 }),
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const result = api.createPreferredTypeMateCompletionSync(
      textDocument([line]),
      { line: 0, character: line.length },
      config({ minAutocompletePrefixLength: 1 }),
      names,
    );
    assert.equal(result.completion.insertText, "ак ");

    assert.deepEqual(
      api.stableSubtitleCompletionForPrefix(
        textDocument([nextLine]),
        { line: 0, character: nextLine.length },
        nextLine,
      ),
      {
        insertText: "к ",
        prefix: "ка",
        completionText: "как ",
        ghost: { primaryText: "к ", secondaryText: "вы " },
      },
    );
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("subtitle autocomplete does not hide current subtitle words by coarse VLC progress", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Ну, когда неожиданно ко мне друзья.
`);

  assert.deepEqual(
    api.getSubtitleWordsNearTime(blocks, 8).map((word) => word.text),
    ["Ну", "когда", "неожиданно", "ко", "мне", "друзья"],
  );
});

test("subtitle autocomplete uses VLC time as a soft tie-breaker", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
раньше когда первое позже когда второе.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 8);

  assert.equal(api.createSubtitleCompletionText("когда ", words, config()), "второе. ");
});

test("subtitle autocomplete continues a matching chain across adjacent blocks", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Не знаю, они просят у бабушки, у тети, да.

2
00:00:10,000 --> 00:00:15,000
Но у меня во второй раз не просят.
`);
  const words = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 10.1);

  assert.deepEqual(
    api.getSubtitleWordsNearTime(blocks, 10.1).map((word) => word.text),
    ["Но", "у", "меня", "во", "второй", "раз", "не", "просят"],
  );
  assert.equal(
    api.createSubtitleCompletionText("Не знаю, они просят у бабушки, у тети, ", words, config(), {
      allowWeakBlockStartPrefix: true,
    }),
    "да. ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Не знаю, они просят у бабушки, у тети, да. ", words, config(), {
      allowWeakBlockStartPrefix: true,
    }),
    "Но ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Не знаю, они просят у бабушки, у тети, нет. н", words, config(), {
      allowWeakBlockStartPrefix: true,
    }),
    "о ",
  );
});

test("subtitle autocomplete keeps chaining into following adjacent blocks", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Самое главное.

2
00:00:04,000 --> 00:00:08,000
Что человек понимает.

3
00:00:08,000 --> 00:00:12,000
Да, я знаю.
`);
  const currentWords = api.getSubtitleWordsNearTime(blocks, 1);
  const chainWords = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 1);

  assert.deepEqual(
    currentWords.map((word) => word.text),
    ["Самое", "главное"],
  );
  assert.deepEqual(
    chainWords.map((word) => word.text),
    ["Самое", "главное", "Что", "человек", "понимает", "Да", "я", "знаю"],
  );
  assert.equal(
    api.createSubtitleCompletionText("Самое главное. ", chainWords, config(), {
      allowWeakBlockStartPrefix: true,
    }),
    "Что ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Самое главное. Что человек понимает. ", chainWords, config(), {
      allowWeakBlockStartPrefix: true,
    }),
    "Да, ",
  );
});

test("a full subtitle chain keeps its final word and does not reach into the next cue", () => {
  const firstCue = Array(SUBTITLE_MAX_CONTEXT_WORDS).fill("слово").join(" ") + ".";
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
${firstCue}

2
00:00:04,000 --> 00:00:08,000
Другая реплика.
`);
  const currentWords = api.getSubtitleWordsNearTime(blocks, 1);
  const chainWords = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 1);

  assert.equal(currentWords.length, SUBTITLE_MAX_CONTEXT_WORDS);
  assert.deepEqual(chainWords, currentWords);
});

test("subtitle autocomplete restarts after a manually interrupted chain", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Но у меня во второй раз не просят.

2
00:00:10,000 --> 00:00:15,000
Я помню, у вас же отправлял за хлебом.
`);
  const words = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 10.1);
  const linePrefix = "Но у меня во второй раз не просят. И п";

  assert.equal(
    api.createSubtitleCompletionText(linePrefix, words, config(), {
      allowWeakBlockStartPrefix: true,
      allowWeakInterruptedPrefix: true,
    }),
    "омню, ",
  );
  assert.equal(api.createSubtitleCompletionText(linePrefix, words, config(), { allowWeakBlockStartPrefix: true }), "");
});

test("subtitle autocomplete keeps flowing after a manually typed replacement word", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
подстильным управления, потому что-то я услышала.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 1);

  assert.equal(
    api.createSubtitleCompletionText("Модератор: Что имеется в виду под ", words, config(), {
      speakerNames: ["Модератор"],
    }),
    "управления, ",
  );
});

test("subtitle autocomplete continues after a near-match ASR correction", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Профилактика осложнений, коррекция лечения, правильный подвод препаратов.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 4);

  assert.equal(
    api.createSubtitleCompletionText("Профилактика осложнений, коррекция лечения, правильный подбор ", words, config()),
    "препаратов. ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Профилактика осложнений, коррекция лечения, правильный подвод ", words, config()),
    "препаратов. ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Профилактика осложнений, коррекция лечения, правильный машины ", words, config()),
    "препаратов. ",
  );
  assert.equal(api.createSubtitleCompletionText("совсем другой контекст подбор ", words, config()), "");
});

test("subtitle autocomplete prefers an exact completed word over an ASR near-match", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
правильный подвод препаратов и правильный подбор решений.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 4);

  assert.equal(api.createSubtitleCompletionText("правильный подбор ", words, config()), "решений. ");
});

test("subtitle autocomplete can continue from live timing when typed context is manual", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
мусорная подсказка нужная фраза.
`);

  assert.equal(
    api.createSubtitleCompletionText("Надя: да ", api.getSubtitleWordsNearTime(blocks, 0.2), config()),
    "мусорная ",
  );
  assert.equal(
    api.createSubtitleCompletionText("Надя: да ", api.getSubtitleWordsNearTime(blocks, 5.2), config()),
    "нужная ",
  );
});

test("subtitle autocomplete does not replace unmatched multiword context with live-timing words", () => {
  const names = ["Модератор"];
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Маленькие люди, приходящие, они еще не понимают этот плюшков.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 5);

  assert.equal(
    api.createSubtitleCompletionText("Модератор: Это воспринимается ", words, config(), { speakerNames: names }),
    "",
  );
  assert.equal(
    api.createSubtitleCompletionText("Модератор: Это воспринимается как некий х", words, config(), {
      speakerNames: names,
      allowWeakBlockStartPrefix: true,
      allowWeakInterruptedPrefix: true,
    }),
    "",
  );

  const line = "Модератор: Это воспринимается как некий х";
  const document = {
    ...textDocument([line]),
    uri: { scheme: "file", toString: () => "file:///video-regression.txt" },
  };

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => names,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words, chainWords: words, job: null, currentTime: 5 }),
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const result = api.createPreferredTypeMateCompletionSync(
      document,
      { line: 0, character: line.length },
      config({ minAutocompletePrefixLength: 1 }),
      names,
    );

    assert.equal(result.triggerKind, "text");
    assert.equal(result.completion.insertText, "");
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("subtitle autocomplete uses one current block-start word for manual lead-in text", () => {
  const names = ["Модератор"];
  const line = "Модератор: То есть глобально ";
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
компания усиливает внимание к этическим моментам, к тому, как люди общаются между собой.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 0.2);
  const document = {
    ...textDocument([line]),
    uri: { scheme: "file", toString: () => "file:///block-start-regression.txt" },
  };

  assert.equal(
    api.createSubtitleCompletionText(line, words, config(), {
      speakerNames: names,
      allowWeakBlockStartPrefix: true,
      allowWeakInterruptedPrefix: true,
    }),
    "компания ",
  );

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => names,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words, chainWords: words, job: null, currentTime: 0.2 }),
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const result = api.createPreferredTypeMateCompletionSync(
      document,
      { line: 0, character: line.length },
      config(),
      names,
    );

    assert.equal(result.triggerKind, "text");
    assert.equal(result.completion.insertText, "компания ");
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("preferred inline completion refreshes a next-word offer when live subtitle context advances", () => {
  const line = "Надя: да ";
  const document = {
    ...textDocument([line]),
    uri: { scheme: "file", toString: () => "file:///test.txt" },
  };
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
мусорная подсказка нужная фраза.
`);
  let liveContext = { words: api.getSubtitleWordsNearTime(blocks, 0.2), job: null, currentTime: 0.2 };

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => ["Надя"],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => liveContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    assert.equal(
      api.createPreferredTypeMateCompletionSync(document, { line: 0, character: line.length }, config(), ["Надя"])
        .completion.insertText,
      "мусорная ",
    );

    liveContext = { words: api.getSubtitleWordsNearTime(blocks, 5.2), job: null, currentTime: 5.2 };
    api.observeInlineSubtitleContext(document, {
      ...liveContext,
      mediaIdentity: "path:c:\\media\\a.mp4",
      subtitleKey: "C:\\media\\A.srt|1",
      contextStatus: "matched",
      observationRevision: 2,
    });
    api.rememberInlineSubtitleContext(document, {
      ...liveContext,
      mediaIdentity: "path:c:\\media\\a.mp4",
      subtitleKey: "C:\\media\\A.srt|1",
      contextStatus: "matched",
      observationRevision: 2,
    });
    assert.equal(
      api.createPreferredTypeMateCompletionSync(document, { line: 0, character: line.length }, config(), ["Надя"])
        .completion.insertText,
      "нужная ",
    );
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("subtitle lookup keeps all words from the current subtitle block", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Первое предложение. Второе предложение.

2
00:00:10,000 --> 00:00:15,000
Следующий блок.
`);

  assert.deepEqual(
    api.getSubtitleWordsNearTime(blocks, 1).map((word) => word.text),
    ["Первое", "предложение", "Второе", "предложение"],
  );
});

test("subtitle autocomplete yields to exact active hotstring abbreviations", () => {
  const words = [{ text: "действительно", norm: "действительно", after: " " }];
  const hotstringAbbreviations = new Set(["дей"]);

  assert.equal(
    api.createSubtitleCompletionText("дей", words, config({ hotstringHintEditorBadgeEnabled: true }), {
      hotstringAbbreviations,
    }),
    "",
  );
  assert.equal(
    api.createSubtitleCompletionText("дейс", words, config({ hotstringHintEditorBadgeEnabled: true }), {
      hotstringAbbreviations,
    }),
    "твительно ",
  );
  // Status-bar-only hints (default) must not hide SRT ghosts for the same prefix.
  assert.equal(api.createSubtitleCompletionText("дей", words, config(), { hotstringAbbreviations }), "ствительно ");
});

test("subtitle autocomplete keeps priority before exact hotstring abbreviation matches", () => {
  const words = [
    { text: "Я", norm: "я", after: " " },
    { text: "киндер", norm: "киндер", after: " " },
  ];
  const hotstringAbbreviations = new Set(["киндер"]);

  assert.equal(api.createSubtitleCompletionText("Я ки", words, config(), {}), "ндер ");
  assert.equal(api.createSubtitleCompletionText("Я ки", words, config(), { hotstringAbbreviations }), "ндер ");
  assert.equal(api.createSubtitleCompletionText("кин", words, config(), {}), "дер ");
  assert.equal(api.createSubtitleCompletionText("кин", words, config(), { hotstringAbbreviations }), "дер ");
  assert.equal(
    api.createSubtitleCompletionText("киндер", words, config({ hotstringHintEditorBadgeEnabled: true }), {
      hotstringAbbreviations,
    }),
    "",
  );
  assert.equal(
    api.createSubtitleCompletionText("киндер", words, config({ hotstringHintEditorBadgeEnabled: false }), {
      hotstringAbbreviations,
    }),
    " ",
  );
});

test("status-bar hotstring hints do not suppress subtitle autocomplete", () => {
  const source = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/subtitle-completion.js"),
    "utf8",
  );
  assert.match(source, /hotstringHintEditorBadgeEnabled[\s\S]*?isHotstringAbbreviation\(context\.currentWord/u);
  assert.doesNotMatch(
    source,
    /if \(\s*isHotstringAbbreviation\(context\.currentWord, options\.hotstringAbbreviations\)\s*\)/u,
  );
});

test("subtitle inline completion stays visible while a hotstring hint is active", () => {
  const document = {
    ...textDocument(["дей"]),
    uri: { scheme: "file", toString: () => "file:///test.txt" },
  };
  const position = { line: 0, character: 3 };

  const subtitleContext = {
    words: [{ text: "действительно", norm: "действительно", after: " " }],
    chainWords: [{ text: "действительно", norm: "действительно", after: " " }],
    currentTime: -1,
    mediaIdentity: "path:c:\\media\\hotstring.mp4",
    subtitleKey: "C:\\media\\hotstring.srt|1|1",
    contextStatus: "matched",
    observationRevision: 1,
  };

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => subtitleContext,
    hasAutocompleteReadyJobs: () => false,
  });
  api.rememberInlineSubtitleContext(document, subtitleContext);

  try {
    assert.equal(
      api.createPreferredTypeMateCompletionSync(document, position, config(), []).completion.insertText,
      "ствительно ",
    );

    const inlineProviderSource = fs.readFileSync(
      path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-provider.js"),
      "utf8",
    );
    assert.doesNotMatch(inlineProviderSource, /suppressSubtitleCompletion/u);
    assert.doesNotMatch(inlineProviderSource, /hasActiveHotstringHintForPosition/u);
    assert.doesNotMatch(inlineProviderSource, /createPreferredTypeMateReplacementCompletionSync/u);
    assert.match(inlineProviderSource, /function getVisibleInlineCompletionIfValid\(/u);
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      hasAutocompleteReadyJobs: () => false,
    });
  }
});

test("Tab accepts the visible inline completion instead of a recomputed replacement", () => {
  const names = ["Айдана"];
  const line = "Айдана: потому что Ploom там нет, но ай";
  const document = {
    ...textDocument([line]),
    uri: { scheme: "file", toString: () => "file:///visible-tab.txt" },
    version: 3,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.rememberVisibleInlineCompletion(document, { line: 0, character: line.length }, line, {
    insertText: "IQOS ",
    prefix: "ай",
    completionText: "айIQOS ",
  });

  try {
    const visible = api.getVisibleInlineCompletionIfValid(document, { line: 0, character: line.length });
    assert.equal(visible.insertText, "IQOS ");
    assert.equal(
      api.createPreferredTypeMateCompletionSync(
        document,
        { line: 0, character: line.length },
        config({ minAutocompletePrefixLength: 1 }),
        names,
      ).completion.insertText,
      "",
    );
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
  }

  const actionsSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-actions.js"),
    "utf8",
  );
  assert.match(actionsSource, /getTabArmedInlineCompletionIfValid/u);
  assert.match(actionsSource, /prearmNextVisibleInlineCompletionAfterAccept/u);
  assert.doesNotMatch(actionsSource, /validateVisibleInlineCompletionForCurrentMedia/u);
  assert.doesNotMatch(actionsSource, /acceptanceSnapshot = editorSnapshot\(editor\)/u);
  // Tab still inserts only the armed/presented ghost; sync is used only to pre-arm the next one after accept.
  assert.doesNotMatch(actionsSource, /createPreferredTypeMateCompletionSync/u);
  assert.doesNotMatch(actionsSource, /createPreferredTypeMateCompletion\(/u);
  assert.doesNotMatch(actionsSource, /TYPEMATE_TAB_ASYNC_WAIT_MS/u);
});

test("Tab inserts the armed presented ghost even if a newer recompute is ready", () => {
  const words = api
    .parseSrt(
      `
1
00:00:00,000 --> 00:00:10,000
правильный подвод препаратов сегодня
`,
    )
    .flatMap((block) => block.words);
  const linePrefix = "правильный подвод ";
  const document = {
    ...textDocument([linePrefix]),
    uri: { scheme: "file", toString: () => "file:///tab-armed.txt" },
    version: 1,
  };
  const position = { line: 0, character: linePrefix.length };
  const earlyContext = {
    words: words.slice(0, 3),
    chainWords: words.slice(0, 3),
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };
  const laterContext = {
    words: words.slice(3),
    chainWords: words.slice(3),
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 7,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1",
    contextStatus: "matched",
    observationRevision: 2,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => earlyContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const first = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(first.completion.insertText || ""), /^препаратов/u);
    api.rememberVisibleInlineCompletion(document, position, linePrefix, first.completion);
    api.armTabInlineCompletion(document, position, linePrefix, first.completion);

    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: api.createParticipantNameCompletion,
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => laterContext,
      hasAutocompleteReadyJobs: () => false,
    });
    api.observeInlineSubtitleContext(document, laterContext);
    api.rememberInlineSubtitleContext(document, laterContext);

    // Typed fragment chain stays sticky across a small live-cue jump (3A).
    const recomputed = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(recomputed.completion.insertText || ""), /^препаратов/u);
    const armed = api.getTabArmedInlineCompletionIfValid(document, position);
    assert.equal(armed.insertText, first.completion.insertText);
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("Tab warms a next cue without making it eligible for insertion before display", () => {
  const words = api.getSubtitleWordsNearTime(
    api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
правильный подвод препаратов сегодня.
`),
    2,
  );
  const lineAfterAccept = "правильный подвод ";
  const document = {
    ...textDocument([lineAfterAccept]),
    uri: { scheme: "file", toString: () => "file:///tab-chain.txt" },
    version: 4,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words, chainWords: words, job: null, currentTime: 2 }),
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    assert.equal(
      api.prearmNextVisibleInlineCompletionAfterAccept(
        document,
        {
          line: 0,
          character: lineAfterAccept.length,
        },
        config(),
        [],
      ),
      true,
    );
    const visible = api.getVisibleInlineCompletionIfValid(document, {
      line: 0,
      character: lineAfterAccept.length,
    });
    assert.equal(visible, null);
    assert.equal(api.getTabArmedInlineCompletionIfValid(document, { line: 0, character: lineAfterAccept.length }), null);
    assert.match(
      String(
        api.stableSubtitleCompletionForPrefix(document, { line: 0, character: lineAfterAccept.length }, lineAfterAccept)
          ?.insertText || "",
      ),
      /^препаратов/u,
    );
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("next-word ghost after Space stays sticky when typed chain exists and VLC cue changes", () => {
  const earlyWords = api.getSubtitleWordsNearTime(
    api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
правильный подвод препаратов

2
00:00:05,000 --> 00:00:10,000
сегодня утром снова
`),
    1,
  );
  const laterWords = api.getSubtitleWordsNearTime(
    api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
правильный подвод препаратов

2
00:00:05,000 --> 00:00:10,000
сегодня утром снова
`),
    5.2,
  );
  const linePrefix = "правильный подвод ";
  const document = {
    ...textDocument([linePrefix]),
    uri: { scheme: "file", toString: () => "file:///sticky-next-word.txt" },
    version: 2,
  };
  const position = { line: 0, character: linePrefix.length };
  const earlyContext = {
    words: earlyWords,
    chainWords: earlyWords,
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };
  const laterContext = {
    words: laterWords,
    chainWords: laterWords,
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 5.2,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1",
    contextStatus: "matched",
    observationRevision: 2,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => earlyContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const first = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(first.completion.insertText || ""), /^препаратов/u);
    api.rememberVisibleInlineCompletion(document, position, linePrefix, first.completion);
    api.armTabInlineCompletion(document, position, linePrefix, first.completion);

    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: api.createParticipantNameCompletion,
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => laterContext,
      hasAutocompleteReadyJobs: () => false,
    });
    api.observeInlineSubtitleContext(document, laterContext);
    api.rememberInlineSubtitleContext(document, laterContext);

    // With typed words on the line, keep the fragment hang across cue drift (3A).
    const hanging = api.getVisibleInlineCompletionIfValid(document, position);
    assert.ok(hanging);
    assert.match(String(hanging.insertText || ""), /^препаратов/u);
    assert.match(
      String(api.createPreferredTypeMateCompletionSync(document, position, config(), []).completion.insertText || ""),
      /^препаратов/u,
    );
    assert.match(String(api.getTabArmedInlineCompletionIfValid(document, position)?.insertText || ""), /^препаратов/u);
    assert.notEqual(api.subtitleCueSignature(earlyContext), api.subtitleCueSignature(laterContext));
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("after speaker label prefers live cue over lookbehind previous words", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
У этих трех узких специалистов, да?

2
00:00:05,000 --> 00:00:10,000
То есть это совместное должно быть ведение.
`);
  const liveWords = api.getSubtitleWordsNearTime(blocks, 6);
  const chainWords = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 6);
  const speakerNames = ["Модератор", "Респондент"];
  const options = {
    speakerNames,
    allowWeakBlockStartPrefix: true,
    allowWeakInterruptedPrefix: true,
  };

  assert.ok(chainWords.some((word) => word.subtitleLookbehindBlock && word.norm === "у"));
  assert.equal(api.createSubtitleCompletionText("Модератор: ", liveWords, config(), options), "То ");
  assert.equal(api.createSubtitleCompletionText("Модератор: ", chainWords, config(), options), "То ");
  // Short false restart must not resurrect previous "У этих…" or jump to mid-cue "есть".
  assert.equal(api.createSubtitleCompletionText("Модератор: У ", chainWords, config(), options), "");
  assert.equal(api.createSubtitleCompletionText("Модератор: Т ", chainWords, config(), options), "о ");
  assert.equal(api.createSubtitleCompletionText("Модератор: То ", chainWords, config(), options), "есть ");
});

test("the same cue returns after Enter and speaker-label expansion without appearing on the empty line", () => {
  const words = api.getSubtitleWordsNearTime(
    api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Теоретически, если опыт врача есть
`),
    1,
  );
  const subtitleContext = {
    words,
    chainWords: words,
    activeCueWords: words,
    job: { subtitlePath: "C:\\media\\carry-hang.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\carry-hang.mp4",
    subtitleKey: "C:\\media\\carry-hang.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };
  const speakerNames = ["Модератор", "Респондент", "Анвар"];
  const firstLine = "Модератор: ";
  const document = {
    ...textDocument([firstLine, ""]),
    uri: { scheme: "file", toString: () => "file:///carry-hang.txt" },
    version: 3,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => speakerNames,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => subtitleContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const origin = { line: 0, character: firstLine.length };
    api.observeInlineSubtitleContext(document, subtitleContext);
    api.rememberInlineSubtitleContext(document, subtitleContext);
    const first = api.createPreferredTypeMateCompletionSync(document, origin, config(), speakerNames);
    assert.match(String(first.completion.insertText || ""), /^Теоретически/u);
    api.rememberVisibleInlineCompletion(document, origin, firstLine, first.completion);
    api.armTabInlineCompletion(document, origin, firstLine, first.completion);
    assert.equal(
      api.resolveCurrentSubtitleCueCompletion(document, origin, first.completion),
      "Теоретически, если опыт врача есть",
    );

    // Enter keeps the context warm without presenting or arming an offer on the empty line.
    const blankPosition = { line: 1, character: 0 };
    const afterEnter = api.createPreferredTypeMateCompletionSync(document, blankPosition, config(), speakerNames);
    assert.match(String(afterEnter.completion.insertText || ""), /^Теоретически/u);
    assert.equal(api.getVisibleInlineCompletionIfValid(document, blankPosition), null);
    assert.equal(api.getTabArmedInlineCompletionIfValid(document, blankPosition), null);

    // Transient label-expansion triggers (roles + participant digits) must keep the hang.
    for (const trigger of ["Р", "М", "И", "1", "0", "-"]) {
      document.lineAt = (line) => ({ text: line === 0 ? firstLine : trigger });
      const triggerPosition = { line: 1, character: trigger.length };
      const duringTrigger = api.createPreferredTypeMateCompletionSync(
        document,
        triggerPosition,
        config(),
        speakerNames,
      );
      assert.equal(String(duringTrigger.completion.insertText || ""), "", `trigger ${trigger} must not recompute`);
      assert.equal(api.getVisibleInlineCompletionIfValid(document, triggerPosition), null);
    }

    // Expanding any speaker/participant label must keep Теоретически for Tab.
    for (const labeledPrefix of ["Респондент: ", "Модератор: ", "Интервьюер: ", "Анвар: "]) {
      document.lineAt = (line) => ({ text: line === 0 ? firstLine : labeledPrefix });
      const labeledPosition = { line: 1, character: labeledPrefix.length };
      const afterLabel = api.createPreferredTypeMateCompletionSync(document, labeledPosition, config(), speakerNames);
      assert.match(String(afterLabel.completion.insertText || ""), /^Теоретически/u, labeledPrefix);
      assert.match(
        String(api.getVisibleInlineCompletionIfValid(document, labeledPosition)?.insertText || ""),
        /^Теоретически/u,
        labeledPrefix,
      );
      assert.match(
        String(api.getTabArmedInlineCompletionIfValid(document, labeledPosition)?.insertText || ""),
        /^Теоретически/u,
        labeledPrefix,
      );
    }
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("subtitle punctuation repairs the reported cue artifacts without changing compound parentheticals", () => {
  const blocks = api.parseSrt([
    "1\n00:00:00,000 --> 00:00:02,000\nНа, кушай.,",
    "2\n00:00:02,000 --> 00:00:04,000\nДа, кстати я там был.",
    "3\n00:00:04,000 --> 00:00:06,000\nДа, кстати говоря, я там был.",
  ].join("\n\n"));
  assert.equal(blocks[0].words[1].after, ".");
  assert.equal(blocks[1].words[1].after, ", ");
  assert.equal(blocks[2].words[1].after, " ");
});

test("after speaker label prefers live Давайте over stale hang С", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Сейчас посмотрим дальше

2
00:00:05,000 --> 00:00:10,000
Давайте тогда пожалуйста
`);
  const staleWords = api.getSubtitleWordsNearTime(blocks, 1);
  const liveWords = api.getSubtitleWordsNearTime(blocks, 6);
  const staleContext = {
    words: staleWords,
    chainWords: staleWords,
    job: { subtitlePath: "C:\\media\\davayte.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\davayte.mp4",
    subtitleKey: "C:\\media\\davayte.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };
  const liveContext = {
    words: liveWords,
    chainWords: liveWords,
    job: { subtitlePath: "C:\\media\\davayte.srt" },
    currentTime: 6,
    mediaIdentity: "path:c:\\media\\davayte.mp4",
    subtitleKey: "C:\\media\\davayte.srt|6",
    contextStatus: "matched",
    observationRevision: 2,
  };
  const speakerNames = ["Модератор", "Респондент"];
  const labeled = "Модератор: ";
  const document = {
    ...textDocument([labeled]),
    uri: { scheme: "file", toString: () => "file:///davayte-hang.txt" },
    version: 5,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => speakerNames,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => staleContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const position = { line: 0, character: labeled.length };
    api.observeInlineSubtitleContext(document, staleContext);
    api.rememberInlineSubtitleContext(document, staleContext);
    const staleOffer = api.createPreferredTypeMateCompletionSync(
      document,
      position,
      config(),
      speakerNames,
    );
    assert.match(String(staleOffer.completion.insertText || ""), /^Сейчас/u);
    api.rememberVisibleInlineCompletion(document, position, labeled, staleOffer.completion);
    api.armTabInlineCompletion(document, position, labeled, staleOffer.completion);

    // Cue advanced to "Давайте…"; after speaker label must follow live, not stale "С…".
    api.configureInlineCompletionProvider({
      readParticipantNames: () => speakerNames,
      createParticipantNameCompletion: api.createParticipantNameCompletion,
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => liveContext,
      hasAutocompleteReadyJobs: () => false,
    });
    api.observeInlineSubtitleContext(document, liveContext);
    api.rememberInlineSubtitleContext(document, liveContext);
    const afterLive = api.createPreferredTypeMateCompletionSync(
      document,
      position,
      config(),
      speakerNames,
    );
    assert.match(String(afterLive.completion.insertText || ""), /^Давайте/u);
    api.rememberVisibleInlineCompletion(document, position, labeled, afterLive.completion);
    api.armTabInlineCompletion(document, position, labeled, afterLive.completion);

    const presented = api.getVisibleInlineCompletionIfValid(document, position);
    const armed = api.getTabArmedInlineCompletionIfValid(document, position);
    assert.match(String(presented?.insertText || ""), /^Давайте/u);
    assert.equal(String(armed?.insertText || ""), String(presented?.insertText || ""));
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("Tab arm must not substitute a different word than the presented ghost", () => {
  const words = api.getSubtitleWordsNearTime(
    api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Давайте тогда пожалуйста
`),
    1,
  );
  const subtitleContext = {
    words,
    chainWords: words,
    job: { subtitlePath: "C:\\media\\tab-sync.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\tab-sync.mp4",
    subtitleKey: "C:\\media\\tab-sync.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };
  const speakerNames = ["Модератор"];
  const linePrefix = "Модератор: ";
  const document = {
    ...textDocument([linePrefix]),
    uri: { scheme: "file", toString: () => "file:///tab-sync.txt" },
    version: 2,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => speakerNames,
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => subtitleContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    api.observeInlineSubtitleContext(document, subtitleContext);
    api.rememberInlineSubtitleContext(document, subtitleContext);
    const position = { line: 0, character: linePrefix.length };
    const offer = api.createPreferredTypeMateCompletionSync(document, position, config(), speakerNames);
    assert.match(String(offer.completion.insertText || ""), /^Давайте/u);
    api.rememberVisibleInlineCompletion(document, position, linePrefix, offer.completion);
    // Intentionally arm a mismatched insertText (simulates stale stable peek).
    api.armTabInlineCompletion(document, position, linePrefix, {
      ...offer.completion,
      insertText: "Сейчас ",
      completionText: "Сейчас ",
    });
    const presented = api.getVisibleInlineCompletionIfValid(document, position);
    const armed = api.getTabArmedInlineCompletionIfValid(document, position);
    assert.match(String(presented?.insertText || ""), /^Давайте/u);
    // Accept path must prefer presented when arm differs.
    const acceptedInsert = String((presented || armed)?.insertText || "");
    assert.match(acceptedInsert, /^Давайте/u);
    assert.notEqual(String(armed?.insertText || ""), acceptedInsert);
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("repeated stem next-word prefers the live timed occurrence", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
вес, рост, объем талии,

2
00:00:05,000 --> 00:00:09,000
вот объем живота
`);
  const chainWords = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 6.5);
  assert.equal(api.createSubtitleCompletionText("вес, рост, объем талии, объем ", chainWords, config()), "живота ");
});

test("repeated stem next-word prefers the later typed occurrence", () => {
  const words = api
    .parseSrt(
      `
1
00:00:00,000 --> 00:00:10,000
в тот вечер тот человек пришел
`,
    )
    .flatMap((block) => block.words);
  assert.equal(api.createSubtitleCompletionText("в тот вечер тот ", words, config()), "человек ");
});

test("the first word of a new speaker turn anchors to the start of the live cue", () => {
  const blocks = api.parseSrt(`
1
02:11:04,000 --> 02:11:07,080
Модератор: Это было очень интересно.

2
02:11:07,080 --> 02:11:14,306
Улугбек: очень связано с моим считаю очень для меня понятно, потому что утром работаю до
`);
  const options = { speakerNames: ["Улугбек", "Модератор"] };
  const builders = [api.getSubtitleWordsNearTimeWithPreviousContext, api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause];
  for (const buildWords of builders) {
    const words = buildWords(blocks, 7871);
    assert.equal(api.createSubtitleCompletionText("Улугбек: Очень", words, config(), options), " связано ");
    assert.equal(api.createSubtitleCompletionText("Улугбек: Очень ", words, config(), options), "связано ");
    assert.equal(api.createSubtitleCompletionText("Улугбек: Очень связано ", words, config(), options), "с ");
    assert.equal(api.createSubtitleCompletionText("Улугбек: Очень связано с моим считаю очень ", words, config(), options), "для ");
    assert.equal(api.createSubtitleCompletionText("Очень ", words, config(), options), "для ");
  }
});

test("a partial first word after a speaker label stays on the current cue even near its end", () => {
  const blocks = api.parseSrt('1\n00:00:00,000 --> 00:00:02,000\nНет.\n\n' +
    '2\n00:00:02,000 --> 00:00:07,200\nНасколько убедительна для вас эта концепция вызывает ли она желание купить напиток?\n\n' +
    '3\n00:00:08,100 --> 00:00:12,000\nЧисто ради интереса. На последний вопрос какую оценку поставили?');
  const options = { speakerNames: ["Лала", "Настя"] };
  for (const build of [api.getSubtitleWordsNearTimeWithPreviousContext, api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause]) {
    const words = build(blocks, 5.1);
    assert.equal(api.createSubtitleCompletionText("Лала: Н", words, config(), options), "асколько ");
    assert.equal(api.createSubtitleCompletionText("Лала: На", words, config(), options), "сколько ");
    assert.equal(api.createSubtitleCompletionText("Лала: На ", words, config(), options), "последний ");
  }
});

test("a matching preceding transcript line can anchor a later repeat at a new speaker label", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Очень связано с моим считаю очень для меня понятно.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 0.2);
  const subtitleContext = { words, chainWords: words, currentTime: 0.2 };
  const speakers = ["Анвар", "Модератор"];
  function offer(previous, prefix) {
    const document = textDocument([previous, "", prefix]);
    const position = { line: 2, character: prefix.length };
    return api.createSubtitleInlineCompletionFromContext("text", subtitleContext, document, position,
      prefix, speakers, config()).insertText;
  }

  assert.equal(offer("Модератор: Я сравнил это с моим считаю.", "Анвар: Очень"), " для ");
  assert.equal(offer("Модератор: Я сравнил это с моим считаю.", "Анвар: Очень "), "для ");
  assert.equal(offer("Модератор: Моим считаю.", "Анвар: Очень "), "связано ");
  assert.equal(offer("Модератор: Другой разговор.", "Анвар: Очень "), "связано ");
});

test("repeated conjunction prefers typed left-context over a later playhead hit", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
препарат или будет нужен или просто другой
`);
  const early = api.getSubtitleWordsNearTime(blocks, 2);
  const live = api.getSubtitleWordsNearTime(blocks, 7);
  // "препарат" pins the early "или" even when VLC is already on the later one (3A).
  assert.equal(api.createSubtitleCompletionText("препарат. Или ", early, config()), "будет ");
  assert.equal(api.createSubtitleCompletionText("препарат. Или ", live, config()), "будет ");
  // Equal/weak left-context still follows the live playhead occurrence.
  assert.equal(api.createSubtitleCompletionText("Или ", early, config()), "будет ");
  assert.equal(api.createSubtitleCompletionText("Или ", live, config()), "просто ");
});

test("one-letter prefix recovers onto live playhead after garbage left-context", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
раньше был другой текст

2
00:00:04,000 --> 00:00:10,000
Не принимаю такие условия
`);
  const chainWords = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 6.5);
  const tight = {
    allowWeakBlockStartPrefix: false,
    allowWeakInterruptedPrefix: false,
  };
  // Without clean chain context, the first letter of the live stem must re-latch.
  assert.equal(api.createSubtitleCompletionText("что-то абракадабра п", chainWords, config(), tight), "ринимаю ");
  assert.equal(api.createSubtitleCompletionText("что-то п", chainWords, config(), tight), "ринимаю ");
  assert.equal(
    api.createSubtitleCompletionText("что-то абракадабра п", chainWords, config(), {
      ...tight,
      allowPlayheadPrefixRecovery: false,
    }),
    "",
  );
});

test("next-word recovers from garbage bridge onto live playhead", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Не принимаю такие условия
`);
  const words = api.getSubtitleWordsNearTime(blocks, 5);
  assert.equal(api.createSubtitleCompletionText("абсолютнонесуществующееслово ", words, config()), "такие ");
});

test("soft diverge replaces a wrong hang with another live prefix match", () => {
  const words = api
    .parseSrt(
      `
1
00:00:00,000 --> 00:00:10,000
правильный подвод препаратов сегодня таблетки рядом
`,
    )
    .flatMap((block) => block.words);
  const linePrefix = "правильный подвод ";
  const document = {
    ...textDocument([linePrefix]),
    uri: { scheme: "file", toString: () => "file:///soft-diverge.txt" },
    version: 1,
  };
  const position = { line: 0, character: linePrefix.length };
  const subtitleContext = {
    words,
    chainWords: words,
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => subtitleContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const first = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(first.completion.insertText || ""), /^препаратов/u);
    api.rememberVisibleInlineCompletion(document, position, linePrefix, first.completion);

    const alternatePrefix = `${linePrefix}таб`;
    const alternateDocument = {
      ...textDocument([alternatePrefix]),
      uri: document.uri,
      version: 2,
    };
    const alternatePosition = { line: 0, character: alternatePrefix.length };
    assert.equal(api.getVisibleInlineCompletionIfValid(alternateDocument, alternatePosition), null);
    assert.match(
      String(
        api.createPreferredTypeMateCompletionSync(alternateDocument, alternatePosition, config(), []).completion
          .insertText || "",
      ),
      /^летки/u,
    );
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("mid-word sticky yields when live playhead matches a different stem", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
пожалуйста принимаю такие
`);
  const words = api.getSubtitleWordsNearTime(blocks, 1).map((word) => ({ ...word }));
  // Pin playhead on "пожалуйста".
  words.forEach((word) => {
    word.subtitleEstimatedWordIndex = 0;
  });
  const linePrefix = "п";
  const document = {
    ...textDocument([linePrefix]),
    uri: { scheme: "file", toString: () => "file:///sticky-playhead.txt" },
    version: 1,
  };
  const position = { line: 0, character: linePrefix.length };
  const subtitleContext = {
    words,
    chainWords: words,
    job: { subtitlePath: "C:\\media\\sticky.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\sticky.mp4",
    subtitleKey: "C:\\media\\sticky.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => subtitleContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const first = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(first.completion.insertText || ""), /^ожалуйста/u);

    // VLC moved onto "принимаю" while the user is still on the same typed "п".
    words.forEach((word) => {
      word.subtitleEstimatedWordIndex = 1;
    });
    subtitleContext.observationRevision = 2;
    const second = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(second.completion.insertText || ""), /^ринимаю/u);
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("diverging from a hanging next-word silences until the word boundary", () => {
  const words = api
    .parseSrt(
      `
1
00:00:00,000 --> 00:00:10,000
правильный подвод препаратов сегодня
`,
    )
    .flatMap((block) => block.words);
  const linePrefix = "правильный подвод ";
  const document = {
    ...textDocument([linePrefix]),
    uri: { scheme: "file", toString: () => "file:///suppress-midword.txt" },
    version: 1,
  };
  const position = { line: 0, character: linePrefix.length };
  const subtitleContext = {
    words,
    chainWords: words,
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => subtitleContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const first = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(first.completion.insertText || ""), /^препаратов/u);
    api.rememberVisibleInlineCompletion(document, position, linePrefix, first.completion);

    const divergedPrefix = `${linePrefix}ъъъ`;
    const divergedDocument = {
      ...textDocument([divergedPrefix]),
      uri: document.uri,
      version: 2,
    };
    const divergedPosition = { line: 0, character: divergedPrefix.length };
    assert.equal(api.getVisibleInlineCompletionIfValid(divergedDocument, divergedPosition), null);
    assert.equal(
      api.createPreferredTypeMateCompletionSync(divergedDocument, divergedPosition, config(), []).completion.insertText,
      "",
    );

    const typedLivePrefix = `${linePrefix}сег`;
    const typedLiveDocument = {
      ...textDocument([typedLivePrefix]),
      uri: document.uri,
      version: 3,
    };
    const typedLivePosition = { line: 0, character: typedLivePrefix.length };
    assert.match(
      String(
        api.createPreferredTypeMateCompletionSync(typedLiveDocument, typedLivePosition, config(), []).completion
          .insertText || "",
      ),
      /^одня/u,
    );

    const finishedPrefix = `${linePrefix}свой, `;
    const finishedDocument = {
      ...textDocument([finishedPrefix]),
      uri: document.uri,
      version: 4,
    };
    const finishedPosition = { line: 0, character: finishedPrefix.length };
    assert.match(
      String(
        api.createPreferredTypeMateCompletionSync(finishedDocument, finishedPosition, config(), []).completion
          .insertText || "",
      ),
      /^сегодня/u,
    );
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("prefix match after rejecting a hang still offers the live subtitle word", () => {
  const words = api
    .parseSrt(
      `
1
00:00:00,000 --> 00:00:10,000
есть возможность докупить дополнительный препарат
`,
    )
    .flatMap((block) => block.words);
  const hangPrefix = "докупить ";
  const document = {
    ...textDocument([hangPrefix]),
    uri: { scheme: "file", toString: () => "file:///dopo-prefix.txt" },
    version: 1,
  };
  const position = { line: 0, character: hangPrefix.length };
  const subtitleContext = {
    words,
    chainWords: words,
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 4,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1",
    contextStatus: "matched",
    observationRevision: 1,
  };

  api.clearInlineSubtitleContext();
  api.clearVisibleInlineCompletion();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: api.createParticipantNameCompletion,
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => subtitleContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const hang = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.match(String(hang.completion.insertText || ""), /^дополнительный/u);
    api.rememberVisibleInlineCompletion(document, position, hangPrefix, hang.completion);

    const rejected = `${hangPrefix}х`;
    assert.equal(
      api.getVisibleInlineCompletionIfValid(
        { ...textDocument([rejected]), uri: document.uri, version: 2 },
        { line: 0, character: rejected.length },
      ),
      null,
    );

    const typed = `${hangPrefix}допо`;
    const typedDocument = { ...textDocument([typed]), uri: document.uri, version: 3 };
    const typedPosition = { line: 0, character: typed.length };
    assert.equal(
      api.createPreferredTypeMateCompletionSync(typedDocument, typedPosition, config(), []).completion.insertText,
      "лнительный ",
    );
  } finally {
    api.clearVisibleInlineCompletion();
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({});
  }
});

test("native subtitle acceptance only updates the next suggestion", () => {
  const source = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-provider.js"),
    "utf8",
  );
  const provideStart = source.indexOf("async function provideSubtitleInlineCompletionItems");
  const validateStart = source.indexOf("function onAcceptedSubtitleCompletion", provideStart);
  const validateEnd = source.indexOf("async function validateVisibleInlineCompletionForCurrentMedia", validateStart);
  const provideBody = source.slice(provideStart, validateStart);
  const validateBody = source.slice(validateStart, validateEnd);

  assert.ok(provideStart >= 0 && validateStart > provideStart && validateEnd > validateStart);
  assert.match(
    source,
    /registerCommand\(\s*"typemate\.onAcceptedSubtitleCompletion",\s*onAcceptedSubtitleCompletion/u,
  );
  assert.match(provideBody, /createTypeMateInlineCompletionItem\(document, position, linePrefix, completion\)/u);
  assert.match(
    source,
    /function createTypeMateInlineCompletionItem[\s\S]*?command: "typemate\.onAcceptedSubtitleCompletion"[\s\S]*?documentKey: documentInlineCompletionCacheKey\(document\)[\s\S]*?documentVersion: document\.version[\s\S]*?subtitleSourceKey: completion\.subtitleSourceKey/u,
  );
  assert.match(provideBody, /suppressSuggestions:\s*true/u);
  assert.match(provideBody, /clampInlineCompletionToSingleOffer\(/u);
  assert.match(source, /function clampInlineCompletionToSingleOffer[\s\S]*?limitSubtitleCompletionToSingleWord\(/u);
  assert.match(
    source,
    /function clampInlineCompletionToSingleOffer[\s\S]*?TYPEMATE_INLINE_OFFER_MAX_CHARS[\s\S]*?lexicalWords\.length > maxWords/u,
  );
  const activateSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"),
    "utf8",
  );
  assert.match(activateSource, /chat[\s\S]*?disableAIFeatures/u);
  assert.match(activateSource, /inlineSuggest\.syntaxHighlightingEnabled/u);
  assert.doesNotMatch(activateSource, /cursor\.(?:general|cpp)|github\.copilot/u);
  const completionSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/subtitle-completion.js"),
    "utf8",
  );
  assert.match(
    completionSource,
    /function limitSubtitleCompletionToSingleWord[\s\S]*?replace\(\/\[\\r\\n\\u2028\\u2029\]\+\/gu,\s*" "\)/u,
  );

  assert.doesNotMatch(validateBody, /editor\.edit|workspace\.applyEdit|\bawait\b|inlineSuggest\.hide/u);
  assert.match(validateBody, /editor\.document\.version !== offer\.documentVersion \+ 1/u);
  assert.match(validateBody, /getText\(new vscode\.Range\(start, end\)\) !== offer\.insertText/u);
  assert.match(validateBody, /scheduleInlineCompletionTrigger\(editor\.document, \{ immediate: true \}\)/u);
});

test("the playhead cannot jump over words after an exact match in the same cue", () => {
  const blocks = api.parseSrt([
    "1\n01:54:45,080 --> 01:54:45,640\nДа.",
    "2\n01:54:45,640 --> 01:54:49,280\nКак будто это концепт под нас пострадал",
    "3\n01:54:49,280 --> 01:54:51,260\nлюдей, которые всё время работают",
  ].join("\n\n"));
  const words = api.getSubtitleWordsNearTimeWithPreviousContext(blocks, 6887.2);
  const options = { speakerNames: ["Мырзайым", "Алимбек"] };
  for (const [typed, next] of [["Как ", "будто "], ["Как будто ", "это "], ["Как будто это ", "концепт "]]) {
    assert.equal(api.createSubtitleCompletionText(`Мырзайым: ${typed}`, words, config(), options), next);
  }
});

test("visible inline completion stays on the same candidate while its prefix grows", () => {
  const uri = { scheme: "file", toString: () => "file:///version-bound-tab.txt" };
  const line = "а";
  const document = {
    ...textDocument([line]),
    uri,
    version: 7,
  };
  const position = { line: 0, character: 1 };

  api.clearVisibleInlineCompletion();
  api.rememberVisibleInlineCompletion(document, position, line, {
    insertText: "льфа ",
    prefix: "а",
    completionText: "альфа ",
  });

  try {
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position).insertText, "льфа ");

    const typedSecondLetter = {
      ...textDocument(["ал"]),
      uri,
      version: 8,
    };
    assert.deepEqual(api.getVisibleInlineCompletionIfValid(typedSecondLetter, { line: 0, character: 2 }), {
      insertText: "ьфа ",
      prefix: "ал",
      completionText: "альфа ",
      ghost: { primaryText: "ьфа ", secondaryText: "" },
    });

    const typedThirdLetter = {
      ...textDocument(["аль"]),
      uri,
      version: 9,
    };
    assert.deepEqual(api.getVisibleInlineCompletionIfValid(typedThirdLetter, { line: 0, character: 3 }), {
      insertText: "фа ",
      prefix: "аль",
      completionText: "альфа ",
      ghost: { primaryText: "фа ", secondaryText: "" },
    });
  } finally {
    api.clearVisibleInlineCompletion();
  }
});

test("visible inline completion retires on incompatible typing but survives selection-before-version races", () => {
  const uri = { scheme: "file", toString: () => "file:///strict-version-bound-tab.txt" };
  const document = {
    ...textDocument(["а"]),
    uri,
    version: 7,
  };
  const position = { line: 0, character: 1 };

  api.clearVisibleInlineCompletion();
  try {
    api.rememberVisibleInlineCompletion(document, position, "а", {
      insertText: "льфа ",
      prefix: "а",
      completionText: "альфа ",
    });
    // Selection often advances before document.version. Same text at a newer
    // version (or same version with a longer matching prefix) must keep the ghost.
    const sameTextNewerVersion = { ...document, version: 8 };
    assert.equal(api.getVisibleInlineCompletionIfValid(sameTextNewerVersion, position).insertText, "льфа ");

    const typedBeforeVersionBump = {
      ...textDocument(["ал"]),
      uri,
      version: 7,
    };
    assert.equal(
      api.getVisibleInlineCompletionIfValid(typedBeforeVersionBump, { line: 0, character: 2 }).insertText,
      "ьфа ",
    );

    api.rememberVisibleInlineCompletion(document, position, "а", {
      insertText: "льфа ",
      prefix: "а",
      completionText: "альфа ",
    });
    const incompatibleTyping = {
      ...textDocument(["аб"]),
      uri,
      version: 8,
    };
    assert.equal(api.getVisibleInlineCompletionIfValid(incompatibleTyping, { line: 0, character: 2 }), null);
  } finally {
    api.clearVisibleInlineCompletion();
  }
});

test("visible inline completion rebases within the same word and retires on mismatch", () => {
  const line = "аль";
  const uri = { scheme: "file", toString: () => "file:///exact-visible-tab.txt" };
  const document = {
    ...textDocument([line]),
    uri,
    version: 4,
  };
  const position = { line: 0, character: line.length };
  const completion = {
    insertText: "фа ",
    prefix: line,
    completionText: "альфа ",
  };

  api.clearVisibleInlineCompletion();
  try {
    api.rememberVisibleInlineCompletion(document, position, line, completion);
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position).insertText, "фа ");

    // Cursor motion inside the same matching word keeps/rebases the ghost.
    assert.equal(api.getVisibleInlineCompletionIfValid(document, { line: 0, character: 2 }).insertText, "ьфа ");

    api.rememberVisibleInlineCompletion(document, position, line, completion);
    const changedPrefixDocument = {
      ...textDocument(["арб"]),
      uri,
      version: 4,
    };
    assert.equal(api.getVisibleInlineCompletionIfValid(changedPrefixDocument, position), null);
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position), null);
  } finally {
    api.clearVisibleInlineCompletion();
  }

  const source = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-provider.js"),
    "utf8",
  );
  assert.match(source, /function rebaseVisibleInlineCompletion\(/u);
  assert.match(source, /const wantsImmediate =/u);
  assert.match(source, /const delayMs = wantsImmediate/u);
  assert.match(source, /midWordWithCachedGhost/u);
  assert.match(
    source,
    /livePlayheadPrefixShouldReplaceStable[\s\S]*?stableSubtitleCompletionForPrefix/u,
  );
  assert.match(source, /isTransientSubtitleContextStatus/u);
});

test("clearVisibleInlineCompletion hides the native suggestion by default", () => {
  const source = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-provider.js"),
    "utf8",
  );
  assert.match(
    source,
    /function clearVisibleInlineCompletion\(options = \{\}\)[\s\S]*?hideSuggestion !== false[\s\S]*?hideStaleInlineSuggestion\(\)/u,
  );
});

test("skip-word accept prefers presented ghost over tab arm like Tab does", () => {
  const source = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-actions.js"),
    "utf8",
  );
  const skipStart = source.indexOf("async function handleAcceptSkippedWordInlineCompletion");
  const skipBody = source.slice(skipStart, skipStart + 1200);
  assert.match(
    skipBody,
    /const presented = actionsConfig\.getVisibleInlineCompletionIfValid[\s\S]*?const armed = actionsConfig\.getTabArmedInlineCompletionIfValid[\s\S]*?const visibleCompletion = presented \|\| armed/u,
  );
});

test("after speaker label weak prefix matching is tightened for the first typed word", () => {
  const source = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/inline-completion-provider.js"),
    "utf8",
  );
  assert.match(source, /tightenAfterSpeaker = prepared\.afterSpeakerLabel && typed\.completedWords\.length <= 1/u);
  assert.match(source, /allowWeakBlockStartPrefix: !tightenAfterSpeaker/u);
  assert.match(source, /allowWeakInterruptedPrefix: !tightenAfterSpeaker/u);
});

test("document changes trigger inline ghosts only after typing corrections settle", () => {
  const handlersSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/editor-event-handlers.js"),
    "utf8",
  );
  assert.match(
    handlersSource,
    /runDocumentChangeTask\("apply typing corrections then trigger inline"/u,
  );
  assert.doesNotMatch(handlersSource, /runDocumentChangeTask\("trigger inline completion"/u);
  assert.doesNotMatch(handlersSource, /runDocumentChangeTask\("update inline completion prefetch"/u);
  assert.match(handlersSource, /function isTypingDrivenSelectionChange\(/u);
  assert.match(
    handlersSource,
    /const selfEdit = handlersConfig\.observeTypingCorrectionChange\(event\)[\s\S]*?if \(selfEdit\) \{[\s\S]*?return;\s*\}\s*const immediateDecorations/u,
  );
  assert.match(
    handlersSource,
    /await handlersConfig\.runTypingCorrectionsOnDocumentChange\(event, subtitleCorrection\)[\s\S]*?scheduleInlineCompletionTrigger/u,
  );
});

test("active editor changes clear visible completion while typing selections reconcile it", () => {
  const handlersSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/editor-event-handlers.js"),
    "utf8",
  );
  const activateSource = fs.readFileSync(
    path.resolve(__dirname, "../vscode-extension/typemate-vscode/lib/extension-activate.js"),
    "utf8",
  );
  const activeStart = handlersSource.indexOf("vscode.window.onDidChangeActiveTextEditor");
  const activeEnd = handlersSource.indexOf("vscode.window.onDidChangeVisibleTextEditors", activeStart);
  const selectionStart = handlersSource.indexOf("vscode.window.onDidChangeTextEditorSelection");
  const selectionEnd = handlersSource.indexOf("vscode.workspace.onDidChangeTextDocument", selectionStart);
  const activeBody = handlersSource.slice(activeStart, activeEnd);
  const selectionBody = handlersSource.slice(selectionStart, selectionEnd);

  assert.ok(activeStart >= 0 && activeEnd > activeStart && selectionStart >= 0 && selectionEnd > selectionStart);
  assert.match(handlersSource, /reconcileVisibleInlineCompletionForSelection: \(\) => false/u);
  assert.match(activeBody, /handlersConfig\.clearVisibleInlineCompletion\(\)/u);
  assert.match(selectionBody, /handlersConfig\.reconcileVisibleInlineCompletionForSelection\(event\)/u);
  assert.match(selectionBody, /rearm inline completion on caret move/u);
  assert.match(
    selectionBody,
    /handlersConfig\.clearVisibleInlineCompletion\(\)[\s\S]*?scheduleInlineCompletionTrigger\(document,\s*\{\s*immediate:\s*true\s*\}\)/u,
  );
  assert.match(selectionBody, /isTypingDrivenSelectionChange\(event\)/u);
  assert.match(
    activateSource,
    /d\.configureEditorEventHandlers\(\{[\s\S]*?reconcileVisibleInlineCompletionForSelection: d\.reconcileVisibleInlineCompletionForSelection/u,
  );
});

test("stable subtitle completion remainder keeps the shown word casing", () => {
  assert.equal(api.remainderAfterMatchingPrefix("Эрбинол ", "эрб"), "инол ");
  assert.equal(api.remainderAfterMatchingPrefix("Эрбинол ", "Эрб"), "инол ");
  assert.equal(api.remainderAfterMatchingPrefix("Эрбинол ", "foo"), "");
});

test("subtitle context ordering prefers newer live words and retains cached fallback", () => {
  const cached = {
    words: [{ text: "старое", norm: "старое" }],
    currentTime: 1,
  };
  const live = {
    words: [{ text: "новое", norm: "новое" }],
    currentTime: 2,
  };
  const emptyLive = { words: [], currentTime: 3 };

  assert.equal(api.isLiveSubtitleContextNewer(live, cached), true);
  assert.deepEqual(
    api.orderedSubtitleContexts(cached, live).map(({ subtitleContext, remember }) => ({
      subtitleContext,
      remember,
    })),
    [
      { subtitleContext: live, remember: true },
      { subtitleContext: cached, remember: false },
    ],
  );
  assert.equal(api.isLiveSubtitleContextNewer(emptyLive, cached), false);
  assert.deepEqual(api.orderedSubtitleContexts(cached, emptyLive), [{ subtitleContext: cached, remember: false }]);
});

test("subtitle cache reloads a replaced SRT when size changes under the same mtime", () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-subtitle-cache-"));
  const subtitlePath = path.join(tempDir, "current.srt");
  const fixedTime = new Date("2026-01-01T00:00:00.000Z");

  try {
    api.configureVlcSubtitleContext({ parseSrt: api.parseSrt });
    api.clearVlcSubtitleFileCaches();
    fs.writeFileSync(subtitlePath, "1\n00:00:00,000 --> 00:00:01,000\nОдин\n", "utf8");
    fs.utimesSync(subtitlePath, fixedTime, fixedTime);
    const firstMtime = fs.statSync(subtitlePath).mtimeMs;
    assert.deepEqual(
      api.readSubtitle(subtitlePath).blocks[0].words.map((word) => word.text),
      ["Один"],
    );

    fs.writeFileSync(subtitlePath, "1\n00:00:00,000 --> 00:00:01,000\nСовсем другой текст\n", "utf8");
    fs.utimesSync(subtitlePath, fixedTime, fixedTime);
    assert.equal(fs.statSync(subtitlePath).mtimeMs, firstMtime);
    assert.deepEqual(
      api.readSubtitle(subtitlePath).blocks[0].words.map((word) => word.text),
      ["Совсем", "другой", "текст"],
    );
  } finally {
    api.clearVlcSubtitleFileCaches();
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test("subtitle/state caches trust equal mtime+size and skip re-read/rehash on the typing hot path", () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "typemate-mtime-trust-"));
  const subtitlePath = path.join(tempDir, "current.srt");
  const statePath = path.join(tempDir, "state.json");
  const fixedTime = new Date("2026-01-01T00:00:00.000Z");
  const firstSubtitle = "1\n00:00:00,000 --> 00:00:01,000\nОдин\n";
  const secondSubtitle = "1\n00:00:00,000 --> 00:00:01,000\nДвое\n";
  const firstState = '{"activeJobId":"one"}';
  const secondState = '{"activeJobId":"two"}';

  try {
    assert.equal(Buffer.byteLength(firstSubtitle), Buffer.byteLength(secondSubtitle));
    assert.equal(Buffer.byteLength(firstState), Buffer.byteLength(secondState));
    api.configureVlcSubtitleContext({ parseSrt: api.parseSrt });
    api.clearVlcSubtitleFileCaches();

    fs.writeFileSync(subtitlePath, firstSubtitle, "utf8");
    fs.utimesSync(subtitlePath, fixedTime, fixedTime);
    const firstSubtitleStat = fs.statSync(subtitlePath);
    assert.equal(api.readSubtitle(subtitlePath, "sha256:stale").blocks[0].words[0].text, "Один");
    fs.writeFileSync(subtitlePath, secondSubtitle, "utf8");
    fs.utimesSync(subtitlePath, fixedTime, fixedTime);
    const secondSubtitleStat = fs.statSync(subtitlePath);
    assert.equal(secondSubtitleStat.size, firstSubtitleStat.size);
    assert.equal(secondSubtitleStat.mtimeMs, firstSubtitleStat.mtimeMs);
    // Typing peeks must not re-hash identical mtime+size; rare same-stamp replaces stay stale until mtime moves.
    assert.equal(api.readSubtitle(subtitlePath, "sha256:stale").blocks[0].words[0].text, "Один");

    fs.writeFileSync(statePath, firstState, "utf8");
    fs.utimesSync(statePath, fixedTime, fixedTime);
    assert.equal(api.readTypeMateStateFromPath(statePath).activeJobId, "one");
    fs.writeFileSync(statePath, secondState, "utf8");
    fs.utimesSync(statePath, fixedTime, fixedTime);
    assert.equal(api.readTypeMateStateFromPath(statePath).activeJobId, "one");

    const laterTime = new Date("2026-01-01T00:00:01.000Z");
    fs.utimesSync(subtitlePath, laterTime, laterTime);
    fs.utimesSync(statePath, laterTime, laterTime);
    assert.equal(api.readSubtitle(subtitlePath).blocks[0].words[0].text, "Двое");
    assert.equal(api.readTypeMateStateFromPath(statePath).activeJobId, "two");
  } finally {
    api.clearVlcSubtitleFileCaches();
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test("Tab cue identity ignores playback drift but rejects a seek to another cue", () => {
  const source = {
    mediaIdentity: "path:c:\\media\\same.mp4",
    subtitleKey: "C:\\media\\same.srt|1|1",
    contextStatus: "matched",
  };
  const cueAtStart = {
    ...source,
    currentTime: 1.1,
    words: [
      { text: "первое", norm: "первое", subtitleBlockIndex: 2, subtitleEstimatedWordIndex: 0 },
      { text: "слово", norm: "слово", subtitleBlockIndex: 2, subtitleEstimatedWordIndex: 0 },
    ],
  };
  const cueLater = {
    ...source,
    currentTime: 3.4,
    words: cueAtStart.words.map((word) => ({ ...word, subtitleEstimatedWordIndex: 1 })),
  };
  const anotherCue = {
    ...source,
    currentTime: 20,
    words: [
      { text: "другое", norm: "другое", subtitleBlockIndex: 3, subtitleEstimatedWordIndex: 0 },
      { text: "слово", norm: "слово", subtitleBlockIndex: 3, subtitleEstimatedWordIndex: 0 },
    ],
  };
  const completion = {
    subtitleSourceKey: api.subtitleContextSourceKey(cueAtStart),
    subtitleCueSignature: api.subtitleCueSignature(cueAtStart),
  };

  assert.equal(api.subtitleCueSignature(cueAtStart), api.subtitleCueSignature(cueLater));
  assert.notEqual(api.inlineSubtitleContextSignature(cueAtStart), api.inlineSubtitleContextSignature(cueLater));
  assert.equal(api.completionMatchesSubtitleContextCue(completion, cueLater), true);
  assert.equal(api.completionMatchesSubtitleContextCue(completion, anotherCue), false);
});

test("Tab rejects a matching cue from a superseded subtitle observation", () => {
  const document = {
    ...textDocument(["а"]),
    uri: { scheme: "file", toString: () => "file:///superseded-tab.txt" },
  };
  const staleContext = {
    words: [{ text: "альфа", norm: "альфа", subtitleBlockIndex: 2 }],
    chainWords: [{ text: "альфа", norm: "альфа", subtitleBlockIndex: 2 }],
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|sha256:a",
    contextStatus: "matched",
    observationRevision: 40,
  };
  const newerContext = {
    words: [{ text: "бета", norm: "бета", subtitleBlockIndex: 3 }],
    chainWords: [{ text: "бета", norm: "бета", subtitleBlockIndex: 3 }],
    currentTime: 1,
    mediaIdentity: "path:c:\\media\\b.mp4",
    subtitleKey: "C:\\media\\B.srt|sha256:b",
    contextStatus: "matched",
    observationRevision: 41,
  };
  const staleCompletion = {
    insertText: "льфа ",
    subtitleSourceKey: api.subtitleContextSourceKey(staleContext),
    subtitleCueSignature: api.subtitleCueSignature(staleContext),
  };

  api.clearInlineSubtitleContext();
  try {
    assert.equal(api.observeInlineSubtitleContext(document, newerContext).accepted, true);
    assert.equal(api.completionMatchesSubtitleContextCue(staleCompletion, staleContext), true);
    assert.equal(api.completionMatchesAcceptedSubtitleObservation(document, staleCompletion, staleContext), false);
  } finally {
    api.clearInlineSubtitleContext();
  }
});

test("authoritative media switch invalidates cached, stable, and visible subtitle completions", () => {
  const document = {
    ...textDocument(["а"]),
    uri: { scheme: "file", toString: () => "file:///media-switch.txt" },
  };
  const position = { line: 0, character: 1 };
  const sourceA = {
    words: [{ text: "альфа", norm: "альфа", after: " " }],
    chainWords: [{ text: "альфа", norm: "альфа", after: " " }],
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 400,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1|1",
    contextStatus: "matched",
    observationRevision: 10,
  };
  const sourceBUnmatched = {
    words: [],
    chainWords: [],
    job: null,
    currentTime: 0,
    mediaIdentity: "path:c:\\media\\b.mp4",
    subtitleKey: "",
    contextStatus: "unmatched",
    observationRevision: 11,
  };

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => sourceA,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const result = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.equal(result.completion.insertText, "льфа ");
    api.rememberVisibleInlineCompletion(document, position, "а", result.completion);
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position).insertText, "льфа ");

    const observation = api.observeInlineSubtitleContext(document, sourceBUnmatched);
    assert.equal(observation.invalidated, true);
    assert.equal(api.getCachedInlineSubtitleContext(document), null);
    assert.equal(api.stableSubtitleCompletionForPrefix(document, position, "а"), null);
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position), null);
    assert.equal(api.createPreferredTypeMateCompletionSync(document, position, config(), []).completion.insertText, "");
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      hasAutocompleteReadyJobs: () => false,
    });
  }
});

test("empty, unmatched, and transient observations preserve the last good subtitle completion", () => {
  const document = {
    ...textDocument(["а"]),
    uri: { scheme: "file", toString: () => "file:///sticky-observation.txt" },
  };
  const position = { line: 0, character: 1 };
  const matched = {
    words: [{ text: "альфа", norm: "альфа", after: " " }],
    chainWords: [{ text: "альфа", norm: "альфа", after: " " }],
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 10,
    mediaIdentity: "playlist:1|path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|rev-a",
    contextStatus: "matched",
    observationRevision: 30,
  };

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => matched,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    const result = api.createPreferredTypeMateCompletionSync(document, position, config(), []);
    assert.equal(result.completion.insertText, "льфа ");
    api.rememberVisibleInlineCompletion(document, position, "а", result.completion);

    const matchedEmpty = {
      ...matched,
      words: [],
      chainWords: [],
      currentTime: 12,
      mediaIdentity: "playlist:2|path:c:\\media\\b.mp4",
      subtitleKey: "C:\\media\\B.srt|rev-b",
      contextStatus: "matched-empty",
      observationRevision: 31,
    };
    assert.equal(api.observeInlineSubtitleContext(document, matchedEmpty).invalidated, false);
    assert.notEqual(api.getCachedInlineSubtitleContext(document), null);
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position).insertText, "льфа ");

    const transient = {
      ...matchedEmpty,
      mediaIdentity: "",
      subtitleKey: "",
      contextStatus: "unverified",
      observationRevision: 32,
    };
    assert.equal(api.observeInlineSubtitleContext(document, transient).accepted, false);
    assert.notEqual(api.getCachedInlineSubtitleContext(document), null);

    const unmatchedSameMedia = {
      ...matched,
      words: [],
      chainWords: [],
      subtitleKey: "",
      contextStatus: "unmatched",
      observationRevision: 33,
    };
    assert.equal(api.observeInlineSubtitleContext(document, unmatchedSameMedia).invalidated, false);
    assert.notEqual(api.getCachedInlineSubtitleContext(document), null);
    assert.equal(api.stableSubtitleCompletionForPrefix(document, position, "а").insertText, "льфа ");
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position).insertText, "льфа ");

    const gap = { ...matched, currentTime: 45, words: [], chainWords: [], contextStatus: "subtitle-gap" };
    assert.equal(api.observeInlineSubtitleContext(document, { ...gap, observationRevision: 29 }).accepted, false);
    assert.notEqual(api.getCachedInlineSubtitleContext(document), null);
    assert.equal(api.observeInlineSubtitleContext(document, { ...gap, observationRevision: 34 }).invalidated, true);
    assert.equal(api.getCachedInlineSubtitleContext(document), null);
    assert.equal(api.stableSubtitleCompletionForPrefix(document, position, "а"), null);
    assert.equal(api.getVisibleInlineCompletionIfValid(document, position), null);
    assert.equal(api.observeInlineSubtitleContext(document, { ...gap, observationRevision: 35 }).invalidated, false);
    api.observeInlineSubtitleContext(document, { ...matched, observationRevision: 36 });
    assert.notEqual(api.getCachedInlineSubtitleContext(document), null);
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      hasAutocompleteReadyJobs: () => false,
    });
  }
});

test("async inline completion uses the warm cache and only fetches VLC when sync has no candidate", async () => {
  const document = {
    ...textDocument(["а"]),
    uri: { scheme: "file", toString: () => "file:///fresh-vlc-validation.txt" },
  };
  const position = { line: 0, character: 1 };
  const sourceA = {
    words: [{ text: "альфа", norm: "альфа", after: " " }],
    chainWords: [{ text: "альфа", norm: "альфа", after: " " }],
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 10,
    mediaIdentity: "playlist:1|path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|rev-a",
    contextStatus: "matched",
    observationRevision: 30,
  };
  const sourceB = {
    words: [{ text: "арбуз", norm: "арбуз", after: " " }],
    chainWords: [{ text: "арбуз", norm: "арбуз", after: " " }],
    job: { subtitlePath: "C:\\media\\B.srt" },
    currentTime: 0.2,
    mediaIdentity: "playlist:2|path:c:\\media\\b.mp4",
    subtitleKey: "C:\\media\\B.srt|rev-b",
    contextStatus: "matched",
    observationRevision: 31,
  };
  let fetchCount = 0;

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => sourceA,
    getCurrentSubtitleContextForAutocomplete: async () => {
      fetchCount += 1;
      return sourceB;
    },
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    assert.equal(
      api.createPreferredTypeMateCompletionSync(document, position, config(), []).completion.insertText,
      "льфа ",
    );
    const cachedResult = await api.createPreferredTypeMateCompletion(document, position, config(), [], null);
    assert.equal(fetchCount, 0);
    assert.equal(cachedResult.completion.insertText, "льфа ");

    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      getCurrentSubtitleContextForAutocomplete: async () => {
        fetchCount += 1;
        return sourceB;
      },
      hasAutocompleteReadyJobs: () => false,
    });
    const fetchedResult = await api.createPreferredTypeMateCompletion(document, position, config(), [], null);
    assert.equal(fetchCount, 1);
    assert.equal(fetchedResult.completion.insertText, "рбуз ");
    assert.equal(fetchedResult.completion.subtitleSourceKey.includes("playlist:2|path:c:\\media\\b.mp4"), true);
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextForAutocomplete: async () => ({ words: [], job: null, currentTime: -1 }),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      hasAutocompleteReadyJobs: () => false,
    });
  }
});

test("new media observation replaces old completion even when its timeline position is lower", () => {
  let line = "а";
  const document = {
    lineCount: 1,
    lineAt: () => ({ text: line }),
    uri: { scheme: "file", toString: () => "file:///timeline-reset.txt" },
  };
  let liveContext = {
    words: [{ text: "альфа", norm: "альфа", after: " " }],
    chainWords: [{ text: "альфа", norm: "альфа", after: " " }],
    job: { subtitlePath: "C:\\media\\A.srt" },
    currentTime: 500,
    mediaIdentity: "path:c:\\media\\a.mp4",
    subtitleKey: "C:\\media\\A.srt|1|1",
    contextStatus: "matched",
    observationRevision: 20,
  };

  api.clearInlineSubtitleContext();
  api.configureInlineCompletionProvider({
    readParticipantNames: () => [],
    createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
    readEnabledHotstringAbbreviations: () => new Set(),
    readEnabledHotstringTitleWords: () => new Set(),
    getCurrentSubtitleContextFromCachedVlcStatus: () => liveContext,
    hasAutocompleteReadyJobs: () => false,
  });

  try {
    assert.equal(
      api.createPreferredTypeMateCompletionSync(document, { line: 0, character: 1 }, config(), []).completion
        .insertText,
      "льфа ",
    );
    line = "б";
    liveContext = {
      words: [{ text: "бета", norm: "бета", after: " " }],
      chainWords: [{ text: "бета", norm: "бета", after: " " }],
      job: { subtitlePath: "C:\\media\\B.srt" },
      currentTime: 0.1,
      mediaIdentity: "path:c:\\media\\b.mp4",
      subtitleKey: "C:\\media\\B.srt|1|1",
      contextStatus: "matched",
      observationRevision: 21,
    };
    assert.equal(
      api.createPreferredTypeMateCompletionSync(document, { line: 0, character: 1 }, config(), []).completion
        .insertText,
      "ета ",
    );
  } finally {
    api.clearInlineSubtitleContext();
    api.configureInlineCompletionProvider({
      readParticipantNames: () => [],
      createParticipantNameCompletion: () => ({ insertText: "", prefix: "", completionText: "" }),
      readEnabledHotstringAbbreviations: () => new Set(),
      readEnabledHotstringTitleWords: () => new Set(),
      getCurrentSubtitleContextFromCachedVlcStatus: () => ({ words: [], chainWords: [], job: null, currentTime: -1 }),
      hasAutocompleteReadyJobs: () => false,
    });
  }
});

test("inline subtitle trigger stays quiet on blank lines but keeps useful chains", () => {
  assert.equal(api.shouldTriggerTypeMateInlineCompletion("", ["Анвар"]), false);
  assert.equal(api.shouldTriggerTypeMateInlineCompletion("   ", ["Анвар"]), false);
  assert.equal(api.getInlineCompletionTriggerKind("", ["Анвар"]), "blank");
  assert.equal(api.getInlineCompletionTriggerKind("", ["Анвар"], "existing text"), "none");
  assert.equal(api.shouldTriggerTypeMateInlineCompletion("Анвар: ", ["Анвар"]), true);
  assert.equal(api.shouldTriggerTypeMateInlineCompletion("Анвар: Мне ", ["Анвар"]), true);
  assert.equal(api.shouldTriggerTypeMateInlineCompletion("ког", ["Анвар"]), true);
  assert.equal(api.shouldTriggerTypeMateInlineCompletion("когда ", ["Анвар"]), true);
});

test("blank line autocomplete uses explicit subtitle speaker labels", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Анвар: Мне нравится, что она быстро действует.
`)[0].words;

  assert.equal(
    api.createBlankLineSubtitleCompletion(words, ["Анвар"], { document: textDocument([""]), line: 0 }).insertText,
    "Анвар: Мне ",
  );
});

test("blank line autocomplete does not guess moderator from questions", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Что вам нравится в водке?
`)[0].words;

  assert.equal(
    api.createBlankLineSubtitleCompletion(words, ["Анвар"], { document: textDocument([""]), line: 0 }).insertText,
    "",
  );
});

test("blank line autocomplete suggests respondent addressed in previous question", () => {
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Мне кажется, это про вкус.
`)[0].words;
  const document = textDocument(["Модератор: Анастасия, как вы думаете?", ""]);

  assert.equal(
    api.createBlankLineSubtitleCompletion(words, ["Анастасия", "Анвар"], { document, line: 1 }).insertText,
    "Анастасия: Мне ",
  );
});

test("blank line autocomplete suggests addressee label without vlc words", () => {
  const document = textDocument(["Модератор: Ксения, как вы считаете, что нужно сделать для этого?", ""]);

  assert.equal(api.createBlankLineSubtitleCompletion([], ["Ксения"], { document, line: 1 }).insertText, "Ксения: ");
});

test("question addressee uses only the last question in preceding paragraph", () => {
  const names = ["Карлыгаш", "Нурсулу"];
  const document = textDocument(["Модератор: Карлыгаш, как вы считаете?", "А как в целом?", ""]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 2, names), "");
});

test("question addressee ignores names mentioned without direct comma address", () => {
  const names = ["Карлыгаш", "Нурсулу"];
  const document = textDocument(["Модератор: Нурсулу уже ответила. Не знаю, что можно смотреть в выходные?", ""]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 1, names), "");
  assert.equal(api.createBlankLineSubtitleCompletion([], names, { document, line: 1 }).insertText, "");
});

test("question addressee scans preceding paragraph across line breaks", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument([
    "Модератор: Надеюсь, у вас получится ответить доступным языком.",
    "Карлыгаш, вы как считаете?",
    "",
  ]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 2, names), "Карлыгаш");
  assert.equal(api.createBlankLineSubtitleCompletion([], names, { document, line: 2 }).insertText, "Карлыгаш: ");
});

test("question addressee recognizes name at end of question without comma", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument(["Модератор: А как считает Айзере?", ""]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 1, names), "Айзере");
  assert.equal(api.createBlankLineSubtitleCompletion([], names, { document, line: 1 }).insertText, "Айзере: ");
});

test("question addressee recognizes standalone name question from staff speaker", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument(["Модератор: Как вы думаете, почему это так? Айзере?", ""]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 1, names), "Айзере");
  assert.equal(api.createBlankLineSubtitleCompletion([], names, { document, line: 1 }).insertText, "Айзере: ");
});

test("question addressee ignores earlier moderator question after another speaker replied", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument(["Модератор: А как считает Айзере?", "Нурсулу: Айзере сказала.", ""]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 2, names), "");
  assert.equal(api.createBlankLineSubtitleCompletion([], names, { document, line: 2 }).insertText, "");
});

test("question addressee ignores respondent turns after a staff question", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument(["Модератор: Нет. Жанара?", "Жанара: Да. Жанара.", ""]);
  const words = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
Жанара: Да.
`)[0].words;

  assert.equal(api.findQuestionAddresseeFromDocument(document, 2, names), "");
  assert.equal(api.createBlankLineSubtitleCompletion(words, names, { document, line: 2 }).insertText, "");
});

test("question addressee ignores respondent standalone name question", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument(["Нурсулу: Как вы думаете, почему это так? Айзере?", ""]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 1, names), "");
  assert.equal(api.createBlankLineSubtitleCompletion([], names, { document, line: 1 }).insertText, "");
});

test("question addressee accepts interviewer speaker label", () => {
  const names = ["Карлыгаш", "Нурсулу", "Айзере", "Жанара", "Айсулу", "Айша"];
  const document = textDocument(["Интервьюер: Айзере, как вы считаете?", ""]);

  assert.equal(api.findQuestionAddresseeFromDocument(document, 1, names), "Айзере");
  assert.equal(api.createBlankLineSubtitleCompletion([], names, { document, line: 1 }).insertText, "Айзере: ");
});

test("blank line autocomplete uses mapped voice sidecar speaker labels", () => {
  const blocks = api.parseSrt(`
1
00:01:00,000 --> 00:01:04,000
Мне кажется, это про вкус.
`);
  const words = api.getSubtitleWordsNearTime(blocks, 61);

  assert.equal(
    api.dominantSpeakerIdForWords(
      [
        { start: 60.1, end: 63.8, speakerId: "2" },
        { start: 63.9, end: 64.1, speakerId: "1" },
      ],
      61,
      words,
    ),
    "2",
  );
  assert.equal(
    api.createBlankLineSubtitleCompletion(words, ["Светлана"], {
      speakerLabel: "Светлана",
      document: textDocument([""]),
      line: 0,
    }).insertText,
    "Светлана: Мне ",
  );
});

test("speaker sidecar parsers accept sona diarization and mapped labels", () => {
  assert.deepEqual(
    api.parseSpeakerSegments([
      { start: 1, end: 2.5, speaker_id: 0 },
      { start: 3, end: 3, speaker_id: 1 },
      { start: 4, end: 5, speaker: "SPEAKER_02" },
    ]),
    [
      { start: 1, end: 2.5, speakerId: "0" },
      { start: 4, end: 5, speakerId: "2" },
    ],
  );
  assert.equal(api.parseSpeakerMap({ speakers: { 0: "Модератор", SPEAKER_02: "Светлана" } }).get("0"), "Модератор");
  assert.equal(api.parseSpeakerMap({ speakers: { 0: "Модератор", SPEAKER_02: "Светлана" } }).get("2"), "Светлана");
});

test("blank line autocomplete rejects low-confidence speaker guesses", () => {
  const statementWords = api.parseSrt(`
1
00:00:00,000 --> 00:00:04,000
То есть, у вас всё и частота, и количество, и градусы.
`)[0].words;
  const shortQuestionWords = api.parseSrt(`
1
00:00:00,000 --> 00:00:02,000
Да?
`)[0].words;
  const ambiguousDocument = textDocument(["Модератор: Анастасия, Анвар, что думаете?", ""]);

  assert.equal(
    api.createBlankLineSubtitleCompletion(statementWords, ["Анастасия", "Анвар", "Мейржан"], {
      document: textDocument(["Модератор: а по градусам?", "Мейржан: по градусам тоже.", ""]),
      line: 2,
    }).insertText,
    "",
  );
  assert.equal(
    api.createBlankLineSubtitleCompletion(shortQuestionWords, ["Анастасия"], { document: textDocument([""]), line: 0 })
      .insertText,
    "",
  );
  assert.equal(
    api.createBlankLineSubtitleCompletion(statementWords, ["Анастасия", "Анвар"], {
      document: ambiguousDocument,
      line: 1,
    }).insertText,
    "",
  );
});

test("centered layout startup is requested only before the workspace marker is set", () => {
  assert.equal(api.shouldRequestCenteredLayoutOnStartup(config(), { get: () => undefined }), true);
  assert.equal(
    api.shouldRequestCenteredLayoutOnStartup(config({ centeredLayoutOnStartup: false }), { get: () => undefined }),
    false,
  );
  assert.equal(
    api.shouldRequestCenteredLayoutOnStartup(config(), {
      get(key) {
        assert.equal(key, api.CENTERED_LAYOUT_STARTUP_APPLIED_KEY);
        return true;
      },
    }),
    false,
  );
});

test("VLC media matching fails closed for basename-only and suffix-only observations", () => {
  const job = { mediaPath: "C:\\jobs\\Interview-vlc-video.mp4", mediaBaseName: "Interview-vlc-video" };

  assert.equal(api.jobMatchesVlcFilename(job, "Interview-vlc-video.mp4"), false);
  assert.equal(api.jobMatchesVlcFilename(job, { playlistId: "7", filename: "Interview-vlc-video.mp4" }), false);
  assert.equal(
    api.jobMatchesVlcFilename(job, {
      playlistId: "7",
      mediaUri: "file:///C:/jobs/Interview-vlc-video.mp4",
    }),
    true,
  );
});

test("VLC full media path is authoritative and mediaAliases participate in exact matching", () => {
  const job = {
    id: "exact",
    mediaFileName: "Interview_enhanced.mp4",
    mediaAliases: ["C:\\exports\\Interview_enhanced.mp4"],
  };

  assert.equal(
    api.findUniqueJobByVlcFilename([job], {
      playlistId: "7",
      mediaUri: "file:///C:/exports/Interview_enhanced.mp4",
    }),
    job,
  );
  assert.equal(
    api.findUniqueJobByVlcFilename([job], {
      playlistId: "7",
      mediaUri: "file:///C:/other/Interview_enhanced.mp4",
      filename: "Interview_enhanced.mp4",
    }),
    null,
  );
  assert.equal(
    api.jobMatchesVlcFilename(job, { playlistId: "7", mediaUri: "file:///C:/other/Interview_enhanced.mp4" }),
    false,
  );
});

test("VLC autocomplete never treats historical vlcLastPlaybackPath as authoritative", () => {
  const job = {
    id: "current-job",
    mediaPath: "C:\\current\\Interview.mp4",
    vlcLastPlaybackPath: "C:\\reused\\Interview.mp4",
    subtitlePath: "C:\\current\\Interview.srt",
    transcriptPolished: true,
  };
  const historicalMedia = {
    playlistId: "7",
    mediaUri: "file:///C:/reused/Interview.mp4",
  };

  assert.equal(api.jobMediaPathCandidates(job).includes(job.vlcLastPlaybackPath), false);
  assert.equal(api.resolveAutocompleteJob({ activeJobId: job.id, jobs: [job] }, historicalMedia), null);
});

test("VLC file URIs are percent-decoded exactly once", () => {
  assert.equal(api.normalizeMediaPath("file:///C:/media/Literal%2520Name.mp4"), "c:\\media\\literal%20name.mp4");
  assert.equal(api.fileNameFromPath("file:///C:/media/Literal%2520Name.mp4"), "Literal%20Name.mp4");
  assert.equal(api.normalizeMediaPath("file:///C:/media/Encoded%20Name.mp4"), "c:\\media\\encoded name.mp4");
});

test("VLC exact media identity requires both current playlist id and absolute path", () => {
  const exact = { playlistId: "12", mediaUri: "file:///C:/media/Current.mp4" };

  assert.equal(api.hasExactVlcMediaIdentity(exact), true);
  assert.equal(api.mediaIdentityForVlcStatus(exact), "playlist:12|path:c:\\media\\current.mp4");
  assert.equal(api.hasExactVlcMediaIdentity({ mediaUri: exact.mediaUri }), false);
  assert.equal(api.hasExactVlcMediaIdentity({ playlistId: "12", filename: "Current.mp4" }), false);
  assert.equal(api.mediaIdentityForVlcStatus({ playlistId: "12", filename: "Current.mp4" }), "");
  assert.equal(
    api.subtitleContextEnvelope({ available: true, playlistId: "12", filename: "Current.mp4", time: 3 }).vlcAvailable,
    false,
  );
});

test("a newly observed VLC media session settles before it can replace subtitle context", () => {
  const status = (playlistId, folder, time, state = "playing") => ({
    available: true,
    mediaIdentityExact: true,
    observationCurrent: true,
    playlistId,
    mediaUri: `file:///C:/${folder}/Same.mp4`,
    mediaIdentity: `playlist:${playlistId}|path:c:\\${folder}\\same.mp4`,
    time,
    state,
  });

  api.clearVlcStatusCache();
  try {
    const firstSession = status("7", "first", 10);
    assert.equal(api.observeVlcSessionStability(firstSession, 1000), false);
    assert.equal(api.observeVlcSessionStability({ ...firstSession, time: 12.4 }, 3400), false);
    assert.equal(api.observeVlcSessionStability({ ...firstSession, time: 12.601 }, 3601), true);

    const replacement = status("8", "second", 5);
    assert.equal(api.observeVlcSessionStability(replacement, 3700), false);
    // Exact identity is enough for autocomplete even while continuity is settling.
    assert.deepEqual(
      {
        available: api.subtitleContextEnvelope({ ...replacement, sessionStable: false }).vlcAvailable,
        status: api.subtitleContextEnvelope({ ...replacement, sessionStable: false }).contextStatus,
      },
      { available: true, status: "unmatched" },
    );

    // Reaching the total settle window is insufficient after a seek/state jump;
    // the replacement must remain coherent for a fresh continuity window too.
    assert.equal(api.observeVlcSessionStability({ ...replacement, time: 50 }, 6200), false);
    assert.equal(api.observeVlcSessionStability({ ...replacement, time: 50.301 }, 6501), true);
    assert.equal(
      api.subtitleContextEnvelope({ ...replacement, time: 50.301, sessionStable: true }).contextStatus,
      "unmatched",
    );
  } finally {
    api.clearVlcStatusCache();
  }
});

test("filename fallback considers only jobs with subtitles", () => {
  const ready = {
    id: "ready",
    sourcePath: "C:\\one\\Same.mp4",
    mediaFileName: "Same.mp4",
    subtitlePath: "C:\\one\\Same.srt",
    hasSubtitle: true,
  };
  const unready = {
    id: "unready",
    sourcePath: "C:\\two\\Same.mp4",
    mediaFileName: "Same.mp4",
    subtitlePath: "",
    hasSubtitle: false,
  };

  assert.equal(
    api.resolveAutocompleteJob({ activeJobId: "ready", jobs: [ready, unready] }, { filename: "Same.mp4" }),
    ready,
  );
  assert.equal(
    api.resolveAutocompleteJob(
      { activeJobId: "ready", jobs: [ready, unready] },
      { playlistId: "7", mediaUri: "file:///C:/one/Same.mp4", filename: "Same.mp4" },
    ),
    ready,
  );
});

test("subtitle autocomplete uses transcribed current-file jobs without Sage polish", () => {
  const unpolishedCurrent = {
    id: "current",
    mediaPath: "C:\\jobs\\Current.mp4",
    mediaBaseName: "Current",
    subtitlePath: "C:\\jobs\\Current.srt",
    hasSubtitle: true,
    status: "ready",
    transcriptPolished: false,
  };
  const polishedOther = {
    id: "other",
    mediaPath: "C:\\jobs\\Other.mp4",
    mediaBaseName: "Other",
    subtitlePath: "C:\\jobs\\Other.srt",
    hasSubtitle: true,
    status: "ready",
    transcriptPolished: true,
  };

  assert.equal(
    api.resolveAutocompleteJob(
      { activeJobId: "current", jobs: [unpolishedCurrent, polishedOther] },
      { filename: "Current.mp4", time: 10 },
    ),
    unpolishedCurrent,
  );
  assert.equal(
    api.resolveAutocompleteJob(
      { activeJobId: "current", jobs: [unpolishedCurrent, polishedOther] },
      { filename: "Other.mp4", time: 10 },
    ),
    polishedOther,
  );
  assert.equal(
    api.resolveAutocompleteJob(
      { activeJobId: "current", jobs: [unpolishedCurrent, polishedOther] },
      { filename: "", time: 10 },
    ),
    unpolishedCurrent,
  );
  assert.equal(
    api.resolveAutocompleteJob(
      { activeJobId: "current", jobs: [unpolishedCurrent, polishedOther] },
      { playlistId: "8", mediaUri: "file:///C:/jobs/Other.mp4", filename: "Other.mp4", time: 10 },
    ),
    polishedOther,
  );
});

test("subtitle autocomplete works for a single job without Sage polish", () => {
  const job = {
    id: "job",
    mediaPath: "C:\\jobs\\Interview.mp4",
    mediaBaseName: "Interview",
    subtitlePath: "C:\\jobs\\Interview.srt",
    hasSubtitle: true,
    status: "ready",
    transcriptPolishedAt: "",
  };

  assert.equal(api.isAutocompleteReadyJob(job), true);
  assert.equal(api.resolveAutocompleteJob({ activeJobId: "job", jobs: [job] }, { filename: "", time: 10 }), job);
});

test("VLC XML parser decodes filename entities", () => {
  assert.deepEqual(api.parseVlcStatus("<root><time>42</time><info name='filename'>A&amp;B.mp4</info></root>"), {
    time: 42,
    filename: "A&B.mp4",
    state: "",
  });
  assert.equal(api.parseVlcState("<root><state>paused</state></root>"), "paused");
  assert.equal(
    api.parseVlcStatus("<root><time>12</time><length>100</length><position>0.12345</position></root>").time,
    12.345,
  );
});

test("VLC status identity comes only from meta, never a subtitle or stream track URI", () => {
  const status = api.parseVlcStatus(`
    <root>
      <time>7</time>
      <currentplid>12</currentplid>
      <information>
        <category name="Stream 0">
          <info name="uri">file:///C:/tracks/wrong-subtitle.srt</info>
          <info name="filename">wrong-subtitle.srt</info>
        </category>
        <category name="meta">
          <info name="filename">Right &amp; Current.mp4</info>
          <info name="uri">file:///C:/media/Right%20%26%20Current.mp4</info>
        </category>
      </information>
    </root>
  `);

  assert.equal(status.filename, "Right & Current.mp4");
  assert.equal(status.mediaUri, "file:///C:/media/Right%20%26%20Current.mp4");
  assert.equal(status.playlistId, "12");
  assert.equal(
    api.parseVlcFilename(
      '<root><information><category name="Stream 0"><info name="filename">track.srt</info></category></information></root>',
    ),
    "",
  );
});

test("VLC playlist parsing fails closed when requested id is not the current leaf", () => {
  assert.deepEqual(
    api.parseVlcPlaylistCurrentItem(
      '<node><leaf id="13" current="current" name="Other.mp4" uri="file:///C:/other/Other.mp4" /></node>',
      "12",
    ),
    { playlistId: "12", filename: "", mediaUri: "" },
  );
  assert.deepEqual(
    api.parseVlcPlaylistCurrentItem(
      '<node><leaf id="13" current="current" name="Other.mp4" uri="file:///C:/other/Other.mp4" /></node>',
    ),
    { playlistId: "13", filename: "Other.mp4", mediaUri: "file:///C:/other/Other.mp4" },
  );
  assert.deepEqual(
    api.parseVlcPlaylistCurrentItem(
      '<node><leaf id="12" name="Stale.mp4" uri="file:///C:/stale/Stale.mp4" /><leaf id="13" current="current" name="Other.mp4" uri="file:///C:/other/Other.mp4" /></node>',
      "12",
    ),
    { playlistId: "12", filename: "", mediaUri: "" },
  );
});

test("VLC playlist identity is never reused from only id and basename", async () => {
  let mediaUri = "file:///C:/first/Same.mp4";
  let requestCount = 0;
  const server = http.createServer((_request, response) => {
    requestCount += 1;
    response.writeHead(200, { "Content-Type": "application/xml" });
    response.end(`<node><leaf id="7" current="current" name="Same.mp4" uri="${mediaUri}" /></node>`);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  const statusUrl = `http://127.0.0.1:${address.port}/requests/status.xml`;
  const status = { playlistId: "7", filename: "Same.mp4" };

  api.clearVlcStatusCache();
  try {
    const first = await api.readVlcPlaylistIdentity(statusUrl, "", status);
    assert.equal(first.mediaUri, "file:///C:/first/Same.mp4");

    mediaUri = "file:///C:/second/Same.mp4";
    const second = await api.readVlcPlaylistIdentity(statusUrl, "", status);
    assert.equal(second.mediaUri, "file:///C:/second/Same.mp4");

    mediaUri = "file:///C:/third/Same.mp4";
    const refreshed = await api.readVlcPlaylistIdentity(statusUrl, "", status, { forceRefresh: true });
    assert.equal(refreshed.mediaUri, "file:///C:/third/Same.mp4");
    assert.equal(requestCount, 3);
  } finally {
    api.clearVlcStatusCache();
    await new Promise((resolve) => server.close(resolve));
  }
});

test("VLC status fallback resolves the exact current playlist leaf on every observation", async () => {
  let mediaUri = "file:///C:/first/Same.mp4";
  const server = http.createServer((request, response) => {
    response.writeHead(200, { "Content-Type": "application/xml" });
    if (request.url.endsWith("/status.xml")) {
      response.end(`
        <root><time>1</time><state>playing</state><currentplid>7</currentplid>
          <information><category name="meta"><info name="filename">Same.mp4</info></category></information>
        </root>
      `);
      return;
    }
    response.end(`<node><leaf id="7" current="current" name="Same.mp4" uri="${mediaUri}" /></node>`);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  const statusUrl = `http://127.0.0.1:${address.port}/requests/status.xml`;

  try {
    const first = await api.fetchVlcStatus(statusUrl, "");
    assert.equal(first.mediaUri, "file:///C:/first/Same.mp4");
    assert.equal(first.mediaIdentityExact, true);

    mediaUri = "file:///C:/second/Same.mp4";
    const second = await api.fetchVlcStatus(statusUrl, "");
    assert.equal(second.mediaUri, "file:///C:/second/Same.mp4");
    assert.equal(second.mediaIdentityExact, true);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test("VLC status with a file URI but no current playlist id is unavailable", async () => {
  const server = http.createServer((_request, response) => {
    response.writeHead(200, { "Content-Type": "application/xml" });
    response.end(`
      <root><time>1</time><state>playing</state><information><category name="meta">
        <info name="filename">Same.mp4</info><info name="uri">file:///C:/media/Same.mp4</info>
      </category></information></root>
    `);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();

  try {
    const status = await api.fetchVlcStatus(`http://127.0.0.1:${address.port}/requests/status.xml`, "");
    assert.equal(status.available, false);
    assert.equal(status.mediaIdentityExact, false);
    assert.equal(api.mediaIdentityForVlcStatus(status), "");
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test("aborted VLC HTTP responses settle and release the forced-read pipeline", async () => {
  let abortResponse = true;
  const server = http.createServer((_request, response) => {
    response.writeHead(200, { "Content-Type": "application/xml" });
    if (abortResponse) {
      response.write("<root><time>1</time>");
      setTimeout(() => response.destroy(), 10);
      return;
    }
    response.end(`
      <root><time>1</time><state>paused</state><currentplid>9</currentplid><information><category name="meta">
        <info name="filename">Current.mp4</info>
        <info name="uri">file:///C:/media/Current.mp4</info>
      </category></information></root>
    `);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  const vlcConfig = config({
    vlcStatusUrl: `http://127.0.0.1:${address.port}/requests/status.xml`,
    vlcHttpAuthHeader: "",
  });

  api.clearVlcStatusCache();
  try {
    const aborted = await Promise.race([
      api.readVlcStatus(vlcConfig, { forceRefresh: true }),
      new Promise((_, reject) => setTimeout(() => reject(new Error("aborted VLC response stayed pending")), 800)),
    ]);
    assert.equal(aborted.available, false);

    abortResponse = false;
    const recovered = await api.readVlcStatus(vlcConfig, { forceRefresh: true });
    assert.equal(recovered.available, true);
    assert.equal(recovered.mediaIdentity, "playlist:9|path:c:\\media\\current.mp4");
  } finally {
    api.clearVlcStatusCache();
    await new Promise((resolve) => server.close(resolve));
  }
});

test("new VLC request wins when an older configuration response finishes later", async () => {
  const requestCounts = { slow: 0, fast: 0 };
  const server = http.createServer((request, response) => {
    const isSlow = request.url.includes("slow");
    requestCounts[isSlow ? "slow" : "fast"] += 1;
    const folder = isSlow ? "old" : "new";
    const delay = isSlow ? 60 : 5;
    setTimeout(() => {
      response.writeHead(200, { "Content-Type": "application/xml" });
      response.end(`
        <root>
          <time>${isSlow ? 400 : 1}</time>
          <state>playing</state>
          <currentplid>7</currentplid>
          <information><category name="meta">
            <info name="filename">Same.mp4</info>
            <info name="uri">file:///C:/${folder}/Same.mp4</info>
          </category></information>
        </root>
      `);
    }, delay);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  const slowConfig = config({
    vlcStatusUrl: `http://127.0.0.1:${address.port}/slow/status.xml`,
    vlcHttpAuthHeader: "",
  });
  const fastConfig = config({
    vlcStatusUrl: `http://127.0.0.1:${address.port}/fast/status.xml`,
    vlcHttpAuthHeader: "",
  });

  api.clearVlcStatusCache();
  try {
    const slowPromise = api.readVlcStatus(slowConfig);
    const fastPromise = api.readVlcStatus(fastConfig);
    const fastStatus = await fastPromise;
    const slowStatus = await slowPromise;

    assert.equal(fastStatus.mediaIdentity, "playlist:7|path:c:\\new\\same.mp4");
    assert.equal(slowStatus.mediaIdentity, "playlist:7|path:c:\\old\\same.mp4");
    assert.ok(fastStatus.observationRevision > slowStatus.observationRevision);

    const cachedFastStatus = await api.readVlcStatus(fastConfig);
    assert.equal(cachedFastStatus.mediaIdentity, "playlist:7|path:c:\\new\\same.mp4");
    assert.deepEqual(requestCounts, { slow: 1, fast: 1 });
  } finally {
    api.clearVlcStatusCache();
    await new Promise((resolve) => server.close(resolve));
  }
});

test("concurrent forced VLC reads mark an out-of-order response as superseded", async () => {
  let requestCount = 0;
  const server = http.createServer((_request, response) => {
    requestCount += 1;
    const requestIndex = requestCount;
    const folder = requestIndex === 1 ? "base" : requestIndex === 2 ? "stale" : "current";
    const delay = requestIndex === 1 ? 30 : requestIndex === 2 ? 70 : 5;
    setTimeout(() => {
      response.writeHead(200, { "Content-Type": "application/xml" });
      response.end(`
        <root><time>1</time><state>playing</state><currentplid>7</currentplid><information><category name="meta">
          <info name="filename">Same.mp4</info>
          <info name="uri">file:///C:/${folder}/Same.mp4</info>
        </category></information></root>
      `);
    }, delay);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  const vlcConfig = config({
    vlcStatusUrl: `http://127.0.0.1:${address.port}/requests/status.xml`,
    vlcHttpAuthHeader: "",
  });

  api.clearVlcStatusCache();
  try {
    const initialRead = api.readVlcStatus(vlcConfig);
    const firstForcedRead = api.readVlcStatus(vlcConfig, { forceRefresh: true });
    const secondForcedRead = api.readVlcStatus(vlcConfig, { forceRefresh: true });
    await initialRead;
    const forcedStatuses = await Promise.all([firstForcedRead, secondForcedRead]);
    const superseded = forcedStatuses.find((status) => status.observationCurrent === false);
    const current = forcedStatuses.find((status) => status.observationCurrent === true);

    assert.equal(requestCount, 3);
    assert.equal(superseded.mediaIdentity, "playlist:7|path:c:\\stale\\same.mp4");
    assert.equal(current.mediaIdentity, "playlist:7|path:c:\\current\\same.mp4");
    assert.equal(api.subtitleContextEnvelope(superseded).contextStatus, "superseded");
    assert.equal(api.subtitleContextEnvelope(superseded).vlcAvailable, false);
    assert.equal((await api.readVlcStatus(vlcConfig)).mediaIdentity, current.mediaIdentity);
  } finally {
    api.clearVlcStatusCache();
    await new Promise((resolve) => server.close(resolve));
  }
});

test("forced VLC refresh waiting on an old configuration cannot restart it after a config switch", async () => {
  const requestCounts = { old: 0, current: 0 };
  const server = http.createServer((request, response) => {
    const isOld = request.url.includes("old");
    requestCounts[isOld ? "old" : "current"] += 1;
    setTimeout(
      () => {
        response.writeHead(200, { "Content-Type": "application/xml" });
        response.end(`
        <root><time>1</time><state>playing</state><currentplid>7</currentplid><information><category name="meta">
          <info name="filename">Same.mp4</info>
          <info name="uri">file:///C:/${isOld ? "old" : "current"}/Same.mp4</info>
        </category></information></root>
      `);
      },
      isOld ? 60 : 5,
    );
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const address = server.address();
  const oldConfig = config({ vlcStatusUrl: `http://127.0.0.1:${address.port}/old/status.xml`, vlcHttpAuthHeader: "" });
  const currentConfig = config({
    vlcStatusUrl: `http://127.0.0.1:${address.port}/current/status.xml`,
    vlcHttpAuthHeader: "",
  });

  api.clearVlcStatusCache();
  try {
    const oldRequest = api.readVlcStatus(oldConfig);
    const waitingOldRefresh = api.readVlcStatus(oldConfig, { forceRefresh: true });
    const currentStatus = await api.readVlcStatus(currentConfig, { forceRefresh: true });
    await oldRequest;
    const staleStatus = await waitingOldRefresh;

    assert.equal(currentStatus.mediaIdentity, "playlist:7|path:c:\\current\\same.mp4");
    assert.equal(staleStatus.available, false);
    assert.equal((await api.readVlcStatus(currentConfig)).mediaIdentity, "playlist:7|path:c:\\current\\same.mp4");
    assert.deepEqual(requestCounts, { old: 1, current: 1 });
  } finally {
    api.clearVlcStatusCache();
    await new Promise((resolve) => server.close(resolve));
  }
});

test("window focus keeps subtitle context while VLC configuration changes force a clean observation", () => {
  const calls = [];
  api.configureEditorEventHandlers({
    clearVlcStatusCache: () => calls.push("status"),
    clearInlineSubtitleContext: () => calls.push("inline"),
    updateTypeMateGhostSuggestion: () => calls.push("ghost"),
    refreshRussianKeyboardLayoutCache: () => calls.push("layout"),
    updateInlineCompletionPrefetch: (options) => calls.push(["prefetch", options || null]),
    scheduleInlineCompletionTrigger: (_document, options) =>
      calls.push(["rearm", options || null]),
  });

  api.handleWindowStateChange({ focused: false });
  assert.deepEqual(calls, ["layout"]);

  calls.length = 0;
  api.handleWindowStateChange({ focused: true });
  assert.deepEqual(calls, ["layout", ["prefetch", null], ["rearm", { immediate: true }]]);
  api.handleWindowStateChange({ focused: true, active: true });
  assert.deepEqual(calls, ["layout", ["prefetch", null], ["rearm", { immediate: true }]]);

  calls.length = 0;
  api.handleConfigurationChange({
    affectsConfiguration: (key) => key === "typemate.vlcStatusUrl",
  });
  assert.deepEqual(calls, ["status", "inline", "ghost", ["prefetch", { forceRefresh: true }]]);
});

test("subtitle autocomplete expands to adjacent blocks when VLC is paused", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:10,000
Первый блок целиком.

2
00:00:10,000 --> 00:00:15,000
Второй блок для печати.

3
00:00:15,000 --> 00:00:20,000
Третий блок целиком.
`);

  assert.deepEqual(
    api.getSubtitleWordsNearTime(blocks, 12).map((word) => word.text),
    ["Второй", "блок", "для", "печати"],
  );
  assert.deepEqual(
    api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause(blocks, 12).map((word) => word.text),
    ["Первый", "блок", "целиком", "Второй", "блок", "для", "печати", "Третий", "блок", "целиком"],
  );
  assert.equal(
    api.createSubtitleCompletionText(
      "Первый блок ",
      api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause(blocks, 12),
      config(),
      {
        allowWeakBlockStartPrefix: true,
      },
    ),
    "целиком. ",
  );
  assert.equal(
    api.createSubtitleCompletionText(
      "Второй блок для ",
      api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause(blocks, 12),
      config(),
      {
        allowWeakBlockStartPrefix: true,
      },
    ),
    "печати. ",
  );
  assert.equal(
    api.createSubtitleCompletionText(
      "Третий ",
      api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause(blocks, 12),
      config(),
      {
        allowWeakBlockStartPrefix: true,
      },
    ),
    "блок ",
  );
});

test("paused Tab uses a typed phrase across a short tail without changing live playback", () => {
  const blocks = api.parseSrt(`
1
00:00:00,000 --> 00:00:05,000
Этой зимой мы решили купить

2
00:00:05,000 --> 00:00:06,500
новый большой стол.

3
00:00:06,500 --> 00:00:10,000
Что вы хотите купить?
`);
  const before = JSON.stringify(blocks);
  const offer = (phrase, paused, time = 6.8) => {
    const words = paused
      ? api.getSubtitleWordsNearTimeWithAdjacentBlocksOnPause(blocks, time)
      : api.getSubtitleWordsNearTime(blocks, time);
    const line = "Модератор: " + phrase;
    const context = {
      words, chainWords: words, currentTime: time, subtitleBlocks: blocks,
      vlcState: paused ? "paused" : "playing", contextStatus: "matched", subtitleKey: "fixture",
    };
    return api.createSubtitleInlineCompletionFromContext(
      "text", context, textDocument([line]), { line: 0, character: line.length },
      line, ["Модератор", "Респондент"], config({ minAutocompletePrefixLength: 1 }),
    ).insertText;
  };
  assert.equal(offer("мы решили ", true), "купить ");
  assert.equal(offer("мы решили ", false), "Что ");
  assert.ok(!offer("решили купить ", true));
  assert.equal(offer("мы решили ", true, 9), "");
  assert.equal(JSON.stringify(blocks), before);
  blocks[0].end = 3;
  assert.equal(offer("мы решили ", true), "Что ");
});

test("adjacent timecodes are rewritten into one interval", () => {
  const text = "(01:02:03)(01:02:09)";
  const plan = api.createAdjacentTimecodeIntervalPlan(text, 4, text.length);

  assert.deepEqual(plan, {
    start: { line: 4, character: 0 },
    end: { line: 4, character: text.length },
    replacement: "(01:02:03 – 01:02:09)",
    cursor: { line: 4, character: "(01:02:03 – 01:02:09)".length },
  });
  assert.equal(api.createAdjacentTimecodeIntervalPlan("(01:02:03) text", 0, 16), null);
});

test("two adjacent timecodes share one НРЗБ marking and retain both VLC targets", () => {
  const before = "Роман: Пример ";
  for (const pair of [
    "(НРЗБ 00:05:36)(НРЗБ 00:05:36)",
    "(00:05:36)(НРЗБ 00:05:36)",
    "(нрзб 00:05:36)(00:05:36)",
  ]) {
    const plan = api.createAdjacentTimecodeIntervalPlan(before + pair, 0, before.length + pair.length);
    assert.equal(plan.replacement, "(НРЗБ 00:05:36 – 00:05:36)");
    assert.equal(plan.start.character, before.length);
    assert.equal(plan.cursor.character, before.length + plan.replacement.length);
    const { intervals, singles } = api.findTimecodeHighlightRangesInText(before + plan.replacement);
    assert.equal(intervals.length, 1);
    assert.equal(singles.length, 0);
    assert.deepEqual(intervals[0].tokens.map((token) => token.token), ["00:05:36", "00:05:36"]);
    const links = api.findVlcTimecodeLinkRangesInText(before + plan.replacement);
    assert.equal(links.length, 2);
    assert.ok(links[0].end < links[1].start);
    assert.deepEqual(links.map((link) => link.seconds), [336, 336]);
  }
  const separated = "(НРЗБ 00:05:36) пример (НРЗБ 00:05:42)";
  assert.equal(api.createAdjacentTimecodeIntervalPlan(separated, 0, separated.length), null);
  assert.ok(api.hasValidParagraphEnding("Фраза (НРЗБ 00:05:36)"));
});

test("a blank line inserts one plain mark and the next mark makes an editable action", () => {
  const makePlan = (text, start, end, stamp) => api.createVlcTimecodeInsertionPlan(text, 0, start, end, stamp);
  const first = makePlan("", 0, 0, "00:33:02");
  assert.equal(first.replacement, "(00:33:02)");
  assert.deepEqual(first.cursor, { line: 0, character: first.replacement.length });
  const plan = makePlan(first.replacement, first.cursor.character, first.cursor.character, "00:33:02");
  assert.equal(plan.replacement, "(00:33:02 – 00:33:02) — ДЕЙСТВИЕ");
  const { start, end } = plan.selection;
  assert.equal(plan.replacement.slice(start.character, end.character), "ДЕЙСТВИЕ");

  const caption = "Прощание с респондентами.";
  const edited = plan.replacement.replace("ДЕЙСТВИЕ", caption);
  const finish = makePlan(edited, start.character + 3, start.character + 3, "00:34:56");
  assert.equal(edited.slice(0, finish.start.character) + finish.replacement + edited.slice(finish.end.character),
    `(00:33:02 – 00:34:56) — ${caption}`);
  assert.deepEqual(finish.cursor, { line: 0, character: edited.length });
  assert.deepEqual(makePlan(edited, start.character, start.character, "00:33:02"), {
    cursor: { line: 0, character: edited.length },
  });
  assert.equal(makePlan(edited, edited.length, edited.length, "00:32:55"), null);
  assert.equal(makePlan(edited, 0, edited.length, "00:35:00"), null);
  assert.equal(makePlan("Обычный текст", 7, 8, "00:35:00"), null);

  const existingCaption = "Прощание.";
  const prefixed = makePlan(existingCaption, 0, 0, "00:33:02");
  assert.equal(prefixed.replacement, "(00:33:02) ");
  const merged = makePlan(prefixed.replacement + existingCaption, prefixed.cursor.character, prefixed.cursor.character,
    "00:34:56");
  assert.equal(merged.replacement + existingCaption, "(00:33:02 – 00:34:56) — Прощание.");
  assert.equal(merged.end.character, prefixed.replacement.length);
  const fallbackMark = "  (НРЗБ 00:33:02)";
  const recovered = makePlan(fallbackMark, fallbackMark.length, fallbackMark.length, "00:34:56");
  assert.equal(recovered.start.character, 2);
  assert.equal(recovered.replacement, "(00:33:02 – 00:34:56) — ДЕЙСТВИЕ");
  const bareInterval = "(01:51:58 – 01:51:58)";
  const repaired = makePlan(bareInterval, bareInterval.length, bareInterval.length, "01:51:58");
  assert.equal(repaired.replacement, bareInterval + " — ДЕЙСТВИЕ");
  assert.equal(repaired.replacement.slice(repaired.selection.start.character, repaired.selection.end.character), "ДЕЙСТВИЕ");
  assert.equal(makePlan("После реплики ", 14, 14, "00:35:00").replacement, "(НРЗБ 00:35:00)");
  assert.equal(api.findSpeakerLabelHighlightRanges(textDocument(["(НРЗБ 00:00:09)", edited])).respondents.length, 0);
  assert.deepEqual(api.findUnknownSpeakerNameRanges(textDocument(["(НРЗБ 00:00:09)", edited])), []);
});
