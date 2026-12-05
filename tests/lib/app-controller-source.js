const fs = require("node:fs");
const path = require("node:path");

const includesDir = path.resolve(__dirname, "../../includes");
const appControllerShellPath = path.join(includesDir, "app_controller.ahk");

function appControllerPartNames() {
  const shell = fs.readFileSync(appControllerShellPath, "utf8");
  return [...shell.matchAll(/#Include\s+app_controller\\([^\r\n]+)/gi)].map((match) => match[1].trim());
}

function readAppControllerSource() {
  const shell = fs.readFileSync(appControllerShellPath, "utf8");
  return shell.replace(/^[ \t]*#Include\s+app_controller\\([^\r\n]+)\r?\n?/gim, (_, name) => {
    const part = fs.readFileSync(path.join(includesDir, "app_controller", name.trim()), "utf8").trimEnd();
    return `${part}\n\n`;
  });
}

module.exports = {
  appControllerPartNames,
  readAppControllerSource,
};
