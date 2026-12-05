import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { createInterface } from 'node:readline';
import { gzipSync } from 'node:zlib';
import { loadRussianSpellingDictionary } from '../vscode-extension/typemate-vscode/lib/russian-spelling-dictionary.js';

const [archive] = process.argv.slice(2);
if (!archive) {
  throw new Error('Usage: node scripts/build-russian-inflected-forms.mjs <ru-wiktionary-20261001.jsonl.xz>');
}

const digest = createHash('sha256').update(await readFile(archive)).digest('hex');
if (digest !== '0ff28409baca56faf67d83fdfc47e967dd6e61b30e5d9afc32c65af80a5a62c5') {
  throw new Error('Unexpected Wiktionary snapshot. Update the pinned source and attribution before importing.');
}

const dictionary = await loadRussianSpellingDictionary();
const words = new Set();
const russianWord = /^[а-яё]{5,32}$/u;
const cases = new Set(['nominative', 'genitive', 'dative', 'accusative', 'instrumental', 'prepositional']);
const standardTags = new Set([...cases, 'singular', 'plural', 'masculine', 'feminine', 'neuter', 'animate', 'inanimate']);
const reader = spawn(process.platform === 'win32' ? 'python' : 'python3', [
  '-c', 'import lzma, shutil, sys; shutil.copyfileobj(lzma.open(sys.argv[1]), sys.stdout.buffer)', archive,
], { stdio: ['ignore', 'pipe', 'inherit'], windowsHide: true });
const finished = new Promise((resolve, reject) => {
  reader.once('error', reject);
  reader.once('close', (code) => {
    if (code === 0) resolve();
    else reject(new Error(`Unable to decompress Wiktionary snapshot (${code})`));
  });
});

await Promise.all([finished, (async () => {
  for await (const line of createInterface({ input: reader.stdout, crlfDelay: Infinity })) {
    const { word: lemma, pos, forms } = JSON.parse(line);
    if ((pos !== 'noun' && pos !== 'adj') || !russianWord.test(lemma) || !dictionary.hasBaseWord(lemma)) {
      continue;
    }
    const standardForms = new Set();
    for (const [form, tags, notes] of forms) {
      if (notes.length || !tags.every((tag) => standardTags.has(tag)) || !tags.some((tag) => cases.has(tag)) ||
          (!tags.includes('singular') && !tags.includes('plural'))) {
        continue;
      }
      const word = form.normalize('NFC').replace(/[\u0300\u0301]/gu, '');
      if (russianWord.test(word)) standardForms.add(word);
    }
    // Require the current dictionary to corroborate the lemma and another
    // form, so a new lexeme or an isolated variant cannot seed a paradigm.
    if (!standardForms.has(lemma) || ![...standardForms].some((word) => word !== lemma && dictionary.hasBaseWord(word))) {
      continue;
    }
    for (const word of standardForms) {
      if (!dictionary.hasBaseWord(word)) words.add(word);
    }
  }
})()]);

const output = new URL('../vscode-extension/typemate-vscode/dictionaries/ru-inflected-forms.bin', import.meta.url);
await writeFile(output, gzipSync([...words].sort().join('\n') + '\n'));
console.log(`Indexed ${words.size.toLocaleString('en-US')} missing Russian word forms.`);
