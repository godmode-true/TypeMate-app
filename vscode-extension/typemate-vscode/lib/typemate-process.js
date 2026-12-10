const fs = require("fs");
const path = require("path");

const TYPEMATE_APP_PROCESS_NAMES = ["TypeMate.exe"];
const TYPEMATE_APP_STATE_FRESH_MS = 15000;

function isProcessRunning(pid) {
  if (!Number.isInteger(pid) || pid <= 0 || pid > 0x7fffffff) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return error.code === "EPERM";
  }
}

function parseTasklistHasProcess(output, processNames = TYPEMATE_APP_PROCESS_NAMES) {
  const names = new Set(processNames.map((name) => String(name || "").toLocaleLowerCase("en-US")));
  return String(output || "")
    .split(/\r?\n/u)
    .some((line) => names.has(firstCsvField(line).toLocaleLowerCase("en-US")));
}

function firstCsvField(line) {
  const text = String(line || "").trim();
  if (!text) {
    return "";
  }
  if (text[0] !== '"') {
    return text.split(",")[0].trim();
  }
  let field = "";
  for (let index = 1; index < text.length; index += 1) {
    const char = text[index];
    const next = text[index + 1] || "";
    if (char === '"' && next === '"') {
      field += '"';
      index += 1;
      continue;
    }
    if (char === '"') {
      break;
    }
    field += char;
  }
  return field;
}

function isTypeMateStateFresh(state, now = Date.now()) {
  if (!state || !state.updatedAt) {
    return false;
  }
  const updatedAt = String(state.updatedAt || "")
    .trim()
    .replace(" ", "T");
  const timestamp = Date.parse(updatedAt);
  return Number.isFinite(timestamp) && now - timestamp <= TYPEMATE_APP_STATE_FRESH_MS;
}

function findExistingTypeMateExecutablePath(candidates) {
  for (const candidate of Array.isArray(candidates) ? candidates : []) {
    try {
      if (candidate && fs.existsSync(candidate) && fs.statSync(candidate).isFile()) {
        return candidate;
      }
    } catch {
      // Keep looking through the rest of the launch locations.
    }
  }
  return "";
}

function parseRegQueryValue(output, valueName) {
  const expectedName = String(valueName || "").toLocaleLowerCase("en-US");
  for (const rawLine of String(output || "").split(/\r?\n/u)) {
    const line = rawLine.trim();
    if (!line.toLocaleLowerCase("en-US").startsWith(expectedName)) {
      continue;
    }
    const match = line.match(/^\S+\s+REG_\S+\s+(.+)$/u);
    if (match) {
      return match[1].trim();
    }
  }
  return "";
}

function parseTypeMateStartupCommand(command) {
  const parts = splitWindowsCommandLine(command);
  if (!parts.length) {
    return null;
  }
  const file = parts[0];
  const args = parts.slice(1);
  if (!args.some((arg) => String(arg).toLocaleLowerCase("en-US") === "--background")) {
    args.push("--background");
  }
  return {
    file,
    args,
    cwd: path.dirname(file),
  };
}

function splitWindowsCommandLine(command) {
  const text = String(command || "").trim();
  const parts = [];
  let current = "";
  let inQuotes = false;
  for (let index = 0; index < text.length; index += 1) {
    const char = text[index];
    if (char === '"') {
      inQuotes = !inQuotes;
      continue;
    }
    if (!inQuotes && /\s/u.test(char)) {
      if (current) {
        parts.push(current);
        current = "";
      }
      continue;
    }
    current += char;
  }
  if (current) {
    parts.push(current);
  }
  return parts;
}

function parseVlcState(statusXml) {
  const match = String(statusXml || "").match(/<state>([\s\S]*?)<\/state>/iu);
  return match ? match[1].trim().toLowerCase() : "";
}

function parseVlcStatus(statusXml) {
  const status = {
    time: parseVlcPreciseTime(statusXml),
    filename: parseVlcFilename(statusXml),
    state: parseVlcState(statusXml),
  };
  const playlistId = parseVlcCurrentPlaylistId(statusXml);
  const mediaUri = parseVlcMediaUri(statusXml);
  if (playlistId) {
    status.playlistId = playlistId;
  }
  if (mediaUri) {
    status.mediaUri = mediaUri;
  }
  return status;
}

function parseVlcPreciseTime(statusXml) {
  const length = parseVlcNumericElement(statusXml, "length");
  const position = parseVlcNumericElement(statusXml, "position");
  if (Number.isFinite(length) && length > 0 && Number.isFinite(position) && position >= 0) {
    return length * Math.min(1, position);
  }
  return parseVlcTime(statusXml);
}

function parseVlcNumericElement(statusXml, elementName) {
  const safeName = String(elementName || "").replace(/[^a-z0-9_-]/giu, "");
  if (!safeName) {
    return Number.NaN;
  }
  const match = String(statusXml || "").match(
    new RegExp(`<${safeName}>\\s*([+-]?(?:\\d+(?:\\.\\d*)?|\\.\\d+)(?:[eE][+-]?\\d+)?)\\s*</${safeName}>`, "iu"),
  );
  return match ? Number(match[1]) : Number.NaN;
}

function parseVlcTime(statusXml) {
  const match = String(statusXml || "").match(/<time>(\d+)<\/time>/u);
  return match ? Number(match[1]) : -1;
}

function parseVlcFilename(statusXml) {
  const metaFilename = parseVlcMetaInfoValue(statusXml, ["filename"]);
  if (metaFilename || /<category\b/iu.test(String(statusXml || ""))) {
    return metaFilename;
  }
  return parseVlcInfoValue(statusXml, ["filename"]);
}

function parseVlcCurrentPlaylistId(statusXml) {
  const match = String(statusXml || "").match(/<currentplid>\s*([^<]*?)\s*<\/currentplid>/iu);
  return match ? decodeXmlEntities(match[1]).trim() : "";
}

function parseVlcMediaUri(statusXml) {
  return parseVlcMetaInfoValue(statusXml, ["uri", "url", "location", "filenameurl"]);
}

function parseVlcMetaInfoValue(statusXml, names) {
  const source = String(statusXml || "");
  for (const match of source.matchAll(/<category\b([^>]*)>([\s\S]*?)<\/category>/giu)) {
    const attributes = parseXmlAttributes(match[1]);
    if (String(attributes.name || "").trim().toLowerCase() === "meta") {
      return parseVlcInfoValue(match[2], names);
    }
  }
  return "";
}

function parseVlcInfoValue(statusXml, names) {
  const wanted = new Set((Array.isArray(names) ? names : [names]).map((name) => String(name || "").toLowerCase()));
  const source = String(statusXml || "");
  const pattern = /<info\b([^>]*)>([\s\S]*?)<\/info>/giu;
  for (const match of source.matchAll(pattern)) {
    const attributes = parseXmlAttributes(match[1]);
    if (wanted.has(String(attributes.name || "").toLowerCase())) {
      return decodeXmlEntities(match[2]).trim();
    }
  }
  return "";
}

function parseVlcPlaylistCurrentItem(playlistXml, playlistId = "") {
  const requestedId = String(playlistId || "").trim();
  let currentItem = null;
  const source = String(playlistXml || "");
  for (const match of source.matchAll(/<leaf\b([^>]*?)(?:\/?>)/giu)) {
    const attributes = parseXmlAttributes(match[1]);
    const id = String(attributes.id || "").trim();
    const isCurrent = String(attributes.current || "").toLowerCase() === "current";
    const isRequested = !!requestedId && id === requestedId && isCurrent;
    if (requestedId ? !isRequested : !isCurrent) {
      continue;
    }
    const item = {
      playlistId: id || requestedId,
      filename: String(attributes.name || "").trim(),
      mediaUri: String(attributes.uri || "").trim(),
    };
    if (requestedId) {
      return item;
    }
    currentItem = item;
  }
  return currentItem || { playlistId: requestedId, filename: "", mediaUri: "" };
}

function parseXmlAttributes(value) {
  const attributes = {};
  for (const match of String(value || "").matchAll(/([\w:-]+)\s*=\s*(["'])([\s\S]*?)\2/gu)) {
    attributes[String(match[1]).toLowerCase()] = decodeXmlEntities(match[3]).trim();
  }
  return attributes;
}

function decodeXmlEntities(value) {
  return String(value || "")
    .replace(/<!\[CDATA\[([\s\S]*?)\]\]>/gu, "$1")
    .replace(/&quot;/gu, '"')
    .replace(/&apos;/gu, "'")
    .replace(/&lt;/gu, "<")
    .replace(/&gt;/gu, ">")
    .replace(/&amp;/gu, "&");
}

module.exports = {
  TYPEMATE_APP_PROCESS_NAMES,
  TYPEMATE_APP_STATE_FRESH_MS,
  isProcessRunning,
  parseTasklistHasProcess,
  firstCsvField,
  isTypeMateStateFresh,
  findExistingTypeMateExecutablePath,
  parseRegQueryValue,
  parseTypeMateStartupCommand,
  splitWindowsCommandLine,
  parseVlcStatus,
  parseVlcState,
  parseVlcTime,
  parseVlcPreciseTime,
  parseVlcNumericElement,
  parseVlcFilename,
  parseVlcCurrentPlaylistId,
  parseVlcMediaUri,
  parseVlcMetaInfoValue,
  parseVlcInfoValue,
  parseVlcPlaylistCurrentItem,
  parseXmlAttributes,
  decodeXmlEntities,
};
