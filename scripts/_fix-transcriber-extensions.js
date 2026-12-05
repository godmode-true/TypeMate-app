const fs = require("fs");
const path = require("path");

const ej = path.join(
  process.env.APPDATA,
  "Code",
  "User",
  "profiles",
  "1273a635",
  "extensions.json",
);
const bak = `${ej}.typemate-merge.bak`;
const installed = path.join(
  process.env.USERPROFILE,
  ".vscode",
  "extensions",
  "typemate.typemate-vscode-0.3.43",
);

if (!fs.existsSync(installed)) {
  console.error("missing installed extension:", installed);
  process.exit(1);
}
if (!fs.existsSync(bak)) {
  console.error("missing backup:", bak);
  process.exit(1);
}

function load(filePath) {
  let raw = fs.readFileSync(filePath);
  if (raw[0] === 0xef && raw[1] === 0xbb && raw[2] === 0xbf) {
    raw = raw.subarray(3);
  }
  return JSON.parse(raw.toString("utf8"));
}

const current = load(ej);
const backup = load(bak);
const byId = new Map();

for (const entry of backup) {
  const id = entry?.identifier?.id;
  if (id) {
    byId.set(id, entry);
  }
}
for (const entry of current) {
  const id = entry?.identifier?.id;
  if (id && id !== "typemate.typemate-vscode") {
    byId.set(id, entry);
  }
}

const fsPath = installed;
const posixPath = fsPath.replace(/\\/g, "/");
const typemate = {
  identifier: { id: "typemate.typemate-vscode" },
  version: "0.3.43",
  location: {
    $mid: 1,
    fsPath,
    _sep: 1,
    external: `file:///${posixPath}`,
    path: `/${posixPath}`,
    scheme: "file",
  },
  relativeLocation: "typemate.typemate-vscode-0.3.43",
  metadata: {
    isApplicationScoped: false,
    isMachineScoped: false,
    isBuiltin: false,
    installedTimestamp: Date.now(),
    pinned: true,
    source: "vsix",
  },
};

byId.set("typemate.typemate-vscode", typemate);
const merged = Array.from(byId.values());
const stamp = new Date().toISOString().replace(/[:.]/g, "-");
fs.copyFileSync(ej, `${ej}.broken-${stamp}.bak`);
fs.writeFileSync(ej, `${JSON.stringify(merged, null, 4)}\r\n`, "utf8");

console.log(`restored ${ej}`);
console.log(`count ${merged.length} (was current ${current.length}, backup ${backup.length})`);
console.log(`typemate fsPath=${typemate.location.fsPath}`);
