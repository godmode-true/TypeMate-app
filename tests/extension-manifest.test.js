const { test } = require("node:test");
const {
  packageJson,
  assert,
  duplicates,
} = require("./helpers");


test("extension manifest keeps command and keybinding ids unique", () => {
  const commandIds = packageJson.contributes.commands.map((entry) => entry.command);
  const keybindingIds = packageJson.contributes.keybindings.map(
    (entry) => `${entry.key}|${entry.when}|${entry.command}`,
  );

  assert.deepEqual(duplicates(commandIds), []);
  assert.deepEqual(duplicates(keybindingIds), []);
});
