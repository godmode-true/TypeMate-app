const fs = require("fs");
const path = require("path");

function takeRequestFile(requestPath, readRequest) {
  if (!requestPath || !fs.existsSync(requestPath)) {
    return null;
  }

  // Claim this file before running the command. The writer can post the next
  // request at the original path while this extension host handles the current one.
  const claimedPath = `${requestPath}.${process.pid}.processing`;
  try {
    fs.renameSync(requestPath, claimedPath);
  } catch (error) {
    if (["ENOENT", "EPERM", "EACCES", "EBUSY"].includes(error.code)) {
      return null;
    }
    throw error;
  }

  try {
    return readRequest(claimedPath);
  } finally {
    try {
      fs.unlinkSync(claimedPath);
    } catch {
      // A transient file lock may delay cleanup. This path is never polled.
    }
  }
}

function takeNextRequest(requestPath, readRequest) {
  if (!requestPath) return null;
  const legacy = takeRequestFile(requestPath, readRequest);
  if (legacy) return legacy;
  const queue = requestPath + ".queue";
  if (!fs.existsSync(queue)) return null;
  let files;
  try {
    files = fs.readdirSync(queue);
  } catch (error) {
    if (["ENOENT", "EPERM", "EACCES", "EBUSY"].includes(error.code)) return null;
    throw error;
  }
  const receiver = "-" + process.pid + ".request";
  const discardBefore = Date.now() - 60000;
  for (const file of files.filter((name) => /^\d{13}-\d{10}-\d{10}-[1-9]\d*\.request$/u.test(name)).sort()) {
    const filePath = path.join(queue, file);
    if (Number(file.slice(0, 13)) < discardBefore) {
      try { fs.unlinkSync(filePath); } catch {}
    } else if (file.endsWith(receiver)) {
      const request = takeRequestFile(filePath, readRequest);
      if (request) return request;
    }
  }
  return null;
}

module.exports = { takeRequestFile, takeNextRequest };
