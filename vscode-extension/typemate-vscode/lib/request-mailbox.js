const fs = require("fs");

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

module.exports = { takeRequestFile };
