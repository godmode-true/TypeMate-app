import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { gunzipSync } from 'node:zlib';
import { RUSSIAN_TRIE_ALPHABET as alphabet } from '../vscode-extension/typemate-vscode/lib/russian-spelling-dictionary.js';

const [inputFile, trieLibEntry, dictionary = 'cspell'] = process.argv.slice(2);
const sources = {
  cspell: {
    digest: 'f673fe56fd4c6d9fae1388e276bd18ff0cfd48d080f27d8e107e2f9008d4944b',
    output: 'ru_RU.bin',
  },
  russpell: {
    digest: '8ac7fbc26204d437d3e8be8609ba6a6e2a0afae17548cdfa0ff01c13de55e3fa',
    output: 'ru_RU-russpell.bin',
  },
};
if (!inputFile || !trieLibEntry) {
  throw new Error('Usage: node scripts/build-russian-spelling-dictionary.mjs <input.gz> <cspell-trie-lib/dist/index.js> [cspell|russpell]');
}

const compressed = readFileSync(inputFile);
const selected = sources[dictionary];
if (createHash('sha256').update(compressed).digest('hex') !== selected?.digest) {
  throw new Error('Unexpected source. Update the version and licenses before indexing a new dictionary.');
}

const { importTrie, buildTrie } = await import(pathToFileURL(resolve(trieLibEntry)));
const lines = gunzipSync(compressed).toString('utf8').split(/\r?\n/u);
const source = dictionary === 'russpell' ? buildRusSpellTrie(lines) : importTrie(lines);
const ids = new Map();
const nodes = [];

function buildRusSpellTrie(lines) {
  const words = new Set();
  for (const line of lines) {
    if (!/^[а-яё]+(?:-[а-яё]+)*$/iu.test(line)) {
      continue;
    }
    const word = line.toLowerCase();
    words.add(word);
    if (word.includes('ё')) {
      words.add('~' + word.replace(/ё/gu, 'е'));
    }
  }
  return buildTrie([...words].sort()).root;
}

// Retain shared suffix nodes. Each node stores the start of its outgoing
// edges and one terminal bit. Each edge packs its alphabet index and target ID.
function indexNode(node) {
  if (ids.has(node)) {
    return ids.get(node);
  }
  const id = nodes.length;
  ids.set(node, id);
  const children = [];
  nodes.push({ terminal: !!node.f, children });
  for (let index = 0; index < alphabet.length; index += 1) {
    const child = node.c?.[alphabet[index]];
    if (child) {
      children.push(indexNode(child) * 256 + index);
    }
  }
  return id;
}

const exactRoot = indexNode(source);
const normalizedRoot = indexNode(source.c['~']);
const edgeCount = nodes.reduce((sum, node) => sum + node.children.length, 0);
const headerSize = 20;
if (nodes.length >= 0x1000000 || edgeCount >= 0x80000000) {
  throw new Error('Dictionary index exceeds its format limits.');
}
const output = Buffer.alloc(headerSize + 4 * (nodes.length + 1 + edgeCount));
output.write('TMR1', 0, 'ascii');
output.writeUInt32LE(nodes.length, 4);
output.writeUInt32LE(edgeCount, 8);
output.writeUInt32LE(exactRoot, 12);
output.writeUInt32LE(normalizedRoot, 16);
let edgeOffset = 0;
const edgeTableOffset = headerSize + 4 * (nodes.length + 1);
for (let id = 0; id < nodes.length; id += 1) {
  const { terminal, children } = nodes[id];
  output.writeUInt32LE(edgeOffset + (terminal ? 0x80000000 : 0), headerSize + 4 * id);
  for (const edge of children) {
    output.writeUInt32LE(edge, edgeTableOffset + 4 * edgeOffset);
    edgeOffset += 1;
  }
}
output.writeUInt32LE(edgeCount, headerSize + 4 * nodes.length);
writeFileSync(new URL(`../vscode-extension/typemate-vscode/dictionaries/${selected.output}`, import.meta.url), output);
console.log(`Indexed ${nodes.length} nodes, ${edgeCount} edges and ${output.length} bytes.`);
