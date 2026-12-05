const fs = require("node:fs/promises");
const path = require("node:path");
const { getTypeMateRuntimeDir } = require("./typemate-paths");

const FILE_NAME = "russian_word_forms.txt";
const RETRY_MS = 5000;
const WORD = /^[а-я]{4,32}$/u;

function wordKey(word) {
  return word.toLowerCase().replaceAll("ё", "е");
}

function fileRevision(stat) {
  return `${stat.size}:${stat.mtimeMs}`;
}

async function indexWordForms(file) {
  const handle = await fs.open(file, "r");
  try {
    const revision = fileRevision(await handle.stat());
    const buckets = new Map();
    // The existing format stores six UTF-8 bytes of Cyrillic prefix, then a tab.
    // Index byte ranges in the background and keep only the seven-byte header
    // of each row while walking the file, even for its largest buckets.
    const header = Buffer.alloc(7);
    let headerLength = 0;
    let lineStart = 0;
    let offset = 0;
    function addBucket(lineEnd) {
      if (headerLength === 0 || header[0] === 35 || (headerLength === 1 && header[0] === 13)) return;
      const key = header.toString("utf8", 0, 6);
      if (headerLength !== 7 || header[6] !== 9 || !/^[а-я]{3}$/u.test(key) || buckets.has(key)) {
        throw new Error("Invalid Russian word-form bucket");
      }
      buckets.set(key, { offset: lineStart, length: lineEnd - lineStart });
    }
    for await (const chunk of handle.createReadStream({ autoClose: false, highWaterMark: 256 * 1024 })) {
      let start = 0;
      while (start < chunk.length) {
        const newline = chunk.indexOf(10, start);
        const end = newline === -1 ? chunk.length : newline;
        const copyLength = Math.min(header.length - headerLength, end - start);
        chunk.copy(header, headerLength, start, start + copyLength);
        headerLength += copyLength;
        if (newline === -1) break;
        addBucket(offset + end);
        headerLength = 0;
        start = end + 1;
        lineStart = offset + start;
      }
      offset += chunk.length;
    }
    if (headerLength) addBucket(offset);
    if (!buckets.size || fileRevision(await handle.stat()) !== revision) return null;
    return { file, revision, buckets };
  } finally {
    await handle.close();
  }
}

function createRussianWordFormsLookup(getPaths) {
  let pending = null;
  let retryAt = 0;

  function prepare() {
    if (pending) return pending;
    if (Date.now() < retryAt) return Promise.resolve(null);
    pending = (async () => {
      for (const file of getPaths()) {
        try {
          const index = await indexWordForms(file);
          if (index) return index;
        } catch {
          // Try the bundled dictionary. With neither available, preserve input.
        }
      }
      pending = null;
      retryAt = Date.now() + RETRY_MS;
      return null;
    })();
    return pending;
  }

  async function isKnown(word) {
    const value = wordKey(word);
    if (!WORD.test(value)) return null;
    const index = await prepare();
    if (!index) return null;

    let handle;
    try {
      handle = await fs.open(index.file, "r");
      if (fileRevision(await handle.stat()) !== index.revision) {
        pending = null;
        return null;
      }
      const key = value.slice(0, 3);
      const range = index.buckets.get(key);
      if (!range) return false;
      const buffer = Buffer.alloc(range.length);
      const { bytesRead } = await handle.read(buffer, 0, range.length, range.offset);
      if (bytesRead !== range.length || buffer.toString("utf8", 0, 8) !== `${key}\t|`) return null;
      if (fileRevision(await handle.stat()) !== index.revision) return null;
      return buffer.subarray(7).includes(`|${value.slice(3)}|`);
    } catch {
      pending = null;
      retryAt = Date.now() + RETRY_MS;
      return null;
    } finally {
      if (handle) await handle.close();
    }
  }

  return { prepare, isKnown };
}

const russianWordForms = createRussianWordFormsLookup(() => [
  path.join(getTypeMateRuntimeDir(), FILE_NAME),
  path.resolve(__dirname, "../../../resources", FILE_NAME),
]);

module.exports = { createRussianWordFormsLookup, russianWordForms, wordKey };
