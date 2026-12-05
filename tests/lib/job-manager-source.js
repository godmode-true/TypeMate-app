const fs = require("node:fs");
const path = require("node:path");

const includesDir = path.resolve(__dirname, "../../includes");
const jobsShellPath = path.join(includesDir, "jobs.ahk");

function jobManagerPartNames() {
  const shell = fs.readFileSync(jobsShellPath, "utf8");
  return [...shell.matchAll(/#Include\s+job_manager\\([^\r\n]+)/gi)].map((match) => match[1].trim());
}

function readJobManagerSource() {
  const shell = fs.readFileSync(jobsShellPath, "utf8");
  const fieldsBlock = shell.match(/^class JobManager \{([\s\S]*?)#Include/m)?.[1]?.trimEnd() || "";
  const parts = jobManagerPartNames().map((name) =>
    fs.readFileSync(path.join(includesDir, "job_manager", name), "utf8").trimEnd(),
  );
  return `class JobManager {\n${fieldsBlock}\n\n${parts.join("\n\n")}\n}\n`;
}

module.exports = {
  jobManagerPartNames,
  readJobManagerSource,
};
