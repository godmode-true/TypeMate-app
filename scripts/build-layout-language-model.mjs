import { createReadStream } from "node:fs";
import { readFile, writeFile } from "node:fs/promises";
import { createInterface } from "node:readline";

const dictionaryDirectory = new URL("../vscode-extension/typemate-vscode/dictionaries/", import.meta.url);

function countSequences(counts, word) {
  const bounded = "^" + word + "$";
  for (let index = 0; index < bounded.length - 1; index += 1) {
    const pair = bounded.slice(index, index + 2);
    counts.pairs.set(pair, (counts.pairs.get(pair) ?? 0) + 1);
    if (index < bounded.length - 2) {
      const triple = bounded.slice(index, index + 3);
      counts.triples.set(triple, (counts.triples.get(triple) ?? 0) + 1);
    }
  }
}

function profile(counts, forms) {
  const common = (sequences, minimum) => [...sequences]
    .filter(([, count]) => count >= Math.max(2, Math.ceil(forms * minimum)))
    .map(([sequence]) => sequence).sort().join(" ");
  return { pairs: common(counts.pairs, 0.00004), triples: common(counts.triples, 0.000025) };
}

const english = { pairs: new Map(), triples: new Map() };
let englishForms = 0;
for (const line of (await readFile(new URL("en-layout-wordfreq.txt", dictionaryDirectory), "utf8")).split(/\r?\n/u)) {
  const word = line.trim();
  if (/^[a-z]{3,32}$/u.test(word)) {
    countSequences(english, word);
    englishForms += 1;
  }
}

const russian = { pairs: new Map(), triples: new Map() };
let russianForms = 0;
const russianSource = new URL("../resources/russian_word_forms.txt", import.meta.url);
for await (const line of createInterface({ input: createReadStream(russianSource), crlfDelay: Infinity })) {
  if (!/^[а-я]{3}\t\|/u.test(line)) continue;
  const prefix = line.slice(0, 3);
  for (const suffix of line.slice(5, -1).split("|")) {
    if (!/^[а-я]{1,29}$/u.test(suffix)) continue;
    countSequences(russian, prefix + suffix);
    russianForms += 1;
  }
}

if (!englishForms || !russianForms) throw new Error("Missing vocabulary for the keyboard layout model.");
const tables = { en: profile(english, englishForms), ru: profile(russian, russianForms) };
await writeFile(new URL("layout-language-model.json", dictionaryDirectory), JSON.stringify(tables, null, 2) + "\n");
