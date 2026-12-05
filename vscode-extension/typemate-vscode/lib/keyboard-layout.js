const childProcess = require("child_process");

const RUSSIAN_KEYBOARD_LANG_ID = 0x419;
const LAYOUT_CACHE_MS = 750;

let layoutCache = {
  value: null,
  checkedAt: 0,
  pending: null,
};

let layoutConfig = {
  forceRussianLayout: null,
};

function configureKeyboardLayout(options = {}) {
  if (typeof options.forceRussianLayout === "boolean") {
    layoutConfig.forceRussianLayout = options.forceRussianLayout;
    layoutCache.value = options.forceRussianLayout;
    layoutCache.checkedAt = Date.now();
  }
}

function clearKeyboardLayoutCache() {
  layoutCache.value = null;
  layoutCache.checkedAt = 0;
  layoutCache.pending = null;
}

function buildRussianKeyboardLayoutScript() {
  return (
    "$ErrorActionPreference='Stop';" +
    "Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class TypeMateKeyboardLayout { [DllImport(\"user32.dll\")] public static extern System.IntPtr GetKeyboardLayout(uint id); }';" +
    `$langId = [int64][TypeMateKeyboardLayout]::GetKeyboardLayout(0) -band 0xFFFF;` +
    `if ($langId -eq ${RUSSIAN_KEYBOARD_LANG_ID}) { exit 0 } else { exit 1 }`
  );
}

function queryRussianKeyboardLayoutWindows() {
  return new Promise((resolve) => {
    childProcess.execFile(
      "powershell.exe",
      ["-NoProfile", "-NonInteractive", "-Command", buildRussianKeyboardLayoutScript()],
      { windowsHide: true, timeout: 1200 },
      (error) => {
        if (error && error.code !== 1) {
          resolve(true);
          return;
        }
        resolve(!error);
      },
    );
  });
}

async function isRussianKeyboardLayoutActive() {
  if (layoutConfig.forceRussianLayout === true) {
    return true;
  }
  if (layoutConfig.forceRussianLayout === false) {
    return false;
  }
  if (process.platform !== "win32") {
    return true;
  }

  const now = Date.now();
  if (layoutCache.value !== null && now - layoutCache.checkedAt < LAYOUT_CACHE_MS) {
    return layoutCache.value;
  }
  if (layoutCache.pending) {
    return layoutCache.pending;
  }

  layoutCache.pending = queryRussianKeyboardLayoutWindows()
    .then((value) => {
      layoutCache.value = value;
      layoutCache.checkedAt = Date.now();
      return value;
    })
    .catch(() => {
      layoutCache.value = true;
      layoutCache.checkedAt = Date.now();
      return true;
    })
    .finally(() => {
      layoutCache.pending = null;
    });

  return layoutCache.pending;
}

function shouldApplyRussianQuoteCorrectionSync() {
  if (layoutConfig.forceRussianLayout === true) {
    return true;
  }
  if (layoutConfig.forceRussianLayout === false) {
    return false;
  }
  if (process.platform !== "win32") {
    return true;
  }
  if (layoutCache.value !== null) {
    return layoutCache.value;
  }
  return true;
}

function refreshRussianKeyboardLayoutCache() {
  if (layoutConfig.forceRussianLayout === true || layoutConfig.forceRussianLayout === false) {
    return;
  }
  if (process.platform !== "win32") {
    layoutCache.value = true;
    layoutCache.checkedAt = Date.now();
    return;
  }
  isRussianKeyboardLayoutActive().catch(() => {});
}

module.exports = {
  RUSSIAN_KEYBOARD_LANG_ID,
  configureKeyboardLayout,
  clearKeyboardLayoutCache,
  buildRussianKeyboardLayoutScript,
  isRussianKeyboardLayoutActive,
  shouldApplyRussianQuoteCorrectionSync,
  refreshRussianKeyboardLayoutCache,
};
