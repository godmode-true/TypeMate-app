const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const root = path.resolve(__dirname, "..");

function read(relativePath) {
  return fs.readFileSync(path.join(root, relativePath), "utf8");
}

function extractAhkContinuation(source, methodName) {
  const escapedName = methodName.replace(/[.*+?^${}()|[\]\\]/gu, "\\$&");
  const pattern = new RegExp(
    `static\\s+${escapedName}\\(\\)\\s*\\{\\s*(?:;[^\\r\\n]*\\r?\\n\\s*)*return\\s+"\\s*\\(\\r?\\n([\\s\\S]*?)\\r?\\n\\s*\\)"\\s*\\}`,
    "u",
  );
  const match = source.match(pattern);
  assert.ok(match, `Missing AHK continuation method ${methodName}`);
  return match[1];
}

class FakeRoot {
  constructor() {
    this.nodeType = 9;
    this.listeners = new Map();
  }

  addEventListener(type, listener) {
    if (!this.listeners.has(type)) {
      this.listeners.set(type, []);
    }
    this.listeners.get(type).push(listener);
  }

  dispatch(type, event) {
    for (const listener of this.listeners.get(type) || []) {
      listener(event);
    }
  }
}

function makeDragFixture() {
  const classes = new Set();
  const element = {
    scrollLeft: 40,
    scrollWidth: 900,
    clientWidth: 300,
    capturedPointer: null,
    classList: {
      add(...names) {
        names.forEach((name) => classes.add(name));
      },
      remove(...names) {
        names.forEach((name) => classes.delete(name));
      },
    },
    contains(target) {
      return target === child;
    },
    setPointerCapture(pointerId) {
      this.capturedPointer = pointerId;
    },
    hasPointerCapture(pointerId) {
      return this.capturedPointer === pointerId;
    },
    releasePointerCapture(pointerId) {
      if (this.capturedPointer === pointerId) {
        this.capturedPointer = null;
      }
    },
  };
  const child = {
    closest(selector) {
      if (selector === "[data-ui-drag-scroll]") {
        return element;
      }
      return null;
    },
  };
  return { classes, element, child };
}

function pointerEvent(target, overrides = {}) {
  return {
    target,
    isPrimary: true,
    button: 0,
    pointerId: 7,
    clientX: 100,
    clientY: 100,
    pointerType: "mouse",
    buttons: 1,
    ctrlKey: false,
    altKey: false,
    metaKey: false,
    shiftKey: false,
    prevented: false,
    preventDefault() {
      this.prevented = true;
    },
    ...overrides,
  };
}

function makePaintFixture(initialChecked = true) {
  const eventRoot = new FakeRoot();
  const classes = new Set();
  const endEvents = [];
  const items = [];
  const checkboxes = [];
  const container = {
    ownerDocument: eventRoot,
    capturedPointer: null,
    classList: {
      add(...names) {
        names.forEach((name) => classes.add(name));
      },
      remove(...names) {
        names.forEach((name) => classes.delete(name));
      },
      contains(name) {
        return classes.has(name);
      },
    },
    contains(target) {
      return target === container || items.includes(target) || checkboxes.includes(target);
    },
    dispatchEvent(event) {
      endEvents.push(event);
      return true;
    },
    setPointerCapture(pointerId) {
      this.capturedPointer = pointerId;
    },
    hasPointerCapture(pointerId) {
      return this.capturedPointer === pointerId;
    },
    releasePointerCapture(pointerId) {
      if (this.capturedPointer === pointerId) {
        this.capturedPointer = null;
      }
    },
  };

  for (let index = 0; index < 3; index += 1) {
    const dispatched = [];
    const checkbox = {
      checked: initialChecked,
      disabled: false,
      dispatchEvent(event) {
        dispatched.push(event.type);
        return true;
      },
    };
    const item = {
      disabled: false,
      matches() {
        return false;
      },
      getAttribute(name) {
        return name === "aria-disabled" ? null : null;
      },
      querySelector(selector) {
        return selector === 'input[type="checkbox"]' ? checkbox : null;
      },
      contains(target) {
        return target === item || target === checkbox;
      },
      closest(selector) {
        if (selector === "[data-ui-paint-toggle]") {
          return container;
        }
        if (selector === "[data-ui-paint-toggle-item]") {
          return item;
        }
        return null;
      },
    };
    checkbox.closest = item.closest;
    checkbox.querySelector = item.querySelector;
    checkbox.getAttribute = item.getAttribute;
    checkbox.matches = () => true;
    checkbox.contains = (target) => target === checkbox;
    items.push(item);
    checkboxes.push(checkbox);
    checkbox.dispatched = dispatched;
  }
  eventRoot.elementFromPoint = (_x, y) => {
    const index = Math.floor(Number(y) / 50);
    return items[index] || null;
  };
  return { eventRoot, classes, container, items, checkboxes, endEvents };
}

function installPaintToggleForTest(eventRoot) {
  const source = read("includes/ui_webview.ahk");
  const script = extractAhkContinuation(source, "PaintToggleScript");
  const windowListeners = new Map();
  class FakeEvent {
    constructor(type, options = {}) {
      this.type = type;
      this.bubbles = !!options.bubbles;
    }
  }
  class FakeCustomEvent extends FakeEvent {
    constructor(type, options = {}) {
      super(type, options);
      this.detail = options.detail;
    }
  }
  const sandbox = {
    CustomEvent: FakeCustomEvent,
    Date,
    Event: FakeEvent,
    Math,
    document: eventRoot,
    window: {
      addEventListener(type, listener) {
        windowListeners.set(type, listener);
      },
    },
  };
  vm.runInNewContext(`${script}\nthis.installUiPaintToggleForTest = installUiPaintToggle;`, sandbox);
  sandbox.installUiPaintToggleForTest(eventRoot);
  return { sandbox, windowListeners };
}

test("shared drag-scroll helper pans once per animation frame and suppresses only the drag click", () => {
  const source = read("includes/ui_webview.ahk");
  const script = extractAhkContinuation(source, "DragScrollScript");
  let animationFrame = null;
  const windowListeners = new Map();
  const sandbox = {
    Date,
    Math,
    window: {
      addEventListener(type, listener) {
        windowListeners.set(type, listener);
      },
    },
    requestAnimationFrame(callback) {
      animationFrame = callback;
      return 1;
    },
    cancelAnimationFrame() {
      animationFrame = null;
    },
  };
  vm.runInNewContext(`${script}\nthis.installUiDragScrollForTest = installUiDragScroll;`, sandbox);

  const eventRoot = new FakeRoot();
  const { classes, element, child } = makeDragFixture();
  sandbox.installUiDragScrollForTest(eventRoot);

  eventRoot.dispatch("pointerdown", pointerEvent(child));
  assert.equal(element.capturedPointer, null, "a regular click must stay native until dragging starts");
  assert.equal(classes.has("is-ui-drag-armed"), true);

  const move = pointerEvent(child, { clientX: 70 });
  eventRoot.dispatch("pointermove", move);
  assert.equal(element.capturedPointer, 7);
  assert.equal(move.prevented, true);
  assert.equal(classes.has("is-ui-drag-scrolling"), true);
  assert.equal(element.scrollLeft, 40, "scroll write must wait for the animation frame");
  assert.equal(typeof animationFrame, "function");
  animationFrame();
  assert.equal(element.scrollLeft, 70);

  eventRoot.dispatch("pointerup", pointerEvent(child, { clientX: 70 }));
  assert.equal(classes.has("is-ui-drag-armed"), false);
  assert.equal(classes.has("is-ui-drag-scrolling"), false);

  const dragClick = {
    target: child,
    prevented: false,
    stopped: false,
    preventDefault() {
      this.prevented = true;
    },
    stopImmediatePropagation() {
      this.stopped = true;
    },
  };
  eventRoot.dispatch("click", dragClick);
  assert.equal(dragClick.prevented, true);
  assert.equal(dragClick.stopped, true);

  eventRoot.dispatch("pointerdown", pointerEvent(child));
  eventRoot.dispatch("pointerup", pointerEvent(child));
  const plainClick = {
    target: child,
    prevented: false,
    preventDefault() {
      this.prevented = true;
    },
    stopImmediatePropagation() {},
  };
  eventRoot.dispatch("click", plainClick);
  assert.equal(plainClick.prevented, false, "a normal cell click must remain interactive");

  eventRoot.dispatch("pointerdown", pointerEvent(child));
  eventRoot.dispatch("pointermove", pointerEvent(child, { clientX: 60 }));
  eventRoot.dispatch("pointerup", pointerEvent(child, { clientX: 60 }));
  eventRoot.dispatch("pointerdown", pointerEvent(child));
  eventRoot.dispatch("pointerup", pointerEvent(child));
  const nextClick = {
    target: child,
    prevented: false,
    preventDefault() {
      this.prevented = true;
    },
    stopImmediatePropagation() {},
  };
  eventRoot.dispatch("click", nextClick);
  assert.equal(nextClick.prevented, false, "a missing synthetic drag click must not poison the next click");

  eventRoot.dispatch("pointerdown", pointerEvent(child));
  eventRoot.dispatch("pointermove", pointerEvent(child, { buttons: 0, clientX: 50 }));
  assert.equal(classes.has("is-ui-drag-armed"), false, "a missed pointerup must self-heal on the next move");
});

test("shared paint-toggle helper paints every crossed checkbox while preserving normal clicks", () => {
  const fixture = makePaintFixture(true);
  installPaintToggleForTest(fixture.eventRoot);

  fixture.eventRoot.dispatch("pointerdown", pointerEvent(fixture.items[0], { clientX: 40, clientY: 20 }));
  fixture.eventRoot.dispatch("pointerup", pointerEvent(fixture.items[0], { clientX: 40, clientY: 20 }));
  assert.deepEqual(fixture.checkboxes.map((box) => box.checked), [true, true, true]);

  const plainClick = {
    target: fixture.items[0],
    prevented: false,
    preventDefault() {
      this.prevented = true;
    },
    stopImmediatePropagation() {},
  };
  fixture.eventRoot.dispatch("click", plainClick);
  assert.equal(plainClick.prevented, false, "a click without a drag must keep native checkbox behavior");

  fixture.eventRoot.dispatch("pointerdown", pointerEvent(fixture.items[0], { clientX: 40, clientY: 20 }));
  const moveDown = pointerEvent(fixture.items[2], { clientX: 40, clientY: 130 });
  fixture.eventRoot.dispatch("pointermove", moveDown);
  assert.equal(moveDown.prevented, true);
  assert.deepEqual(fixture.checkboxes.map((box) => box.checked), [false, false, false]);
  assert.equal(fixture.container.capturedPointer, 7);

  fixture.eventRoot.dispatch("pointermove", pointerEvent(fixture.items[0], { clientX: 40, clientY: 20 }));
  assert.deepEqual(
    fixture.checkboxes.map((box) => box.dispatched),
    [["input", "change"], ["input", "change"], ["input", "change"]],
    "re-entering a painted row must not toggle it twice",
  );
  fixture.eventRoot.dispatch("pointerup", pointerEvent(fixture.items[0], { clientX: 40, clientY: 20 }));
  assert.equal(fixture.endEvents.length, 1);
  assert.equal(fixture.endEvents[0].type, "ui-paint-toggle-end");
  assert.equal(fixture.classes.has("is-ui-paint-toggling"), false);

  const dragClick = {
    target: fixture.items[0],
    prevented: false,
    stopped: false,
    preventDefault() {
      this.prevented = true;
    },
    stopImmediatePropagation() {
      this.stopped = true;
    },
  };
  fixture.eventRoot.dispatch("click", dragClick);
  assert.equal(dragClick.prevented, true);
  assert.equal(dragClick.stopped, true);
});

test("paint-toggle enables unchecked rows, ignores touch, and yields horizontal gestures to scrolling", () => {
  const fixture = makePaintFixture(false);
  installPaintToggleForTest(fixture.eventRoot);

  fixture.eventRoot.dispatch("pointerdown", pointerEvent(fixture.items[0], {
    clientX: 40,
    clientY: 20,
    pointerType: "touch",
  }));
  fixture.eventRoot.dispatch("pointermove", pointerEvent(fixture.items[2], {
    clientX: 40,
    clientY: 130,
    pointerType: "touch",
  }));
  assert.deepEqual(fixture.checkboxes.map((box) => box.checked), [false, false, false]);

  fixture.eventRoot.dispatch("pointerdown", pointerEvent(fixture.items[0], { clientX: 40, clientY: 20 }));
  fixture.eventRoot.dispatch("pointermove", pointerEvent(fixture.items[0], { clientX: 100, clientY: 24 }));
  assert.deepEqual(
    fixture.checkboxes.map((box) => box.checked),
    [false, false, false],
    "a horizontal gesture must not toggle rows",
  );

  fixture.eventRoot.dispatch("pointerdown", pointerEvent(fixture.items[0], { clientX: 40, clientY: 20 }));
  fixture.eventRoot.dispatch("pointermove", pointerEvent(fixture.items[2], { clientX: 40, clientY: 130 }));
  fixture.eventRoot.dispatch("pointerup", pointerEvent(fixture.items[2], { clientX: 40, clientY: 130 }));
  assert.deepEqual(fixture.checkboxes.map((box) => box.checked), [true, true, true]);
});

test("paint-toggle drives aria-pressed word-form buttons through their native click handlers", () => {
  const eventRoot = new FakeRoot();
  const classes = new Set();
  let pressed = true;
  let clickCount = 0;
  const container = {
    ownerDocument: eventRoot,
    classList: {
      add(...names) {
        names.forEach((name) => classes.add(name));
      },
      remove(...names) {
        names.forEach((name) => classes.delete(name));
      },
      contains(name) {
        return classes.has(name);
      },
    },
    contains(target) {
      return target === container || target === item;
    },
    dispatchEvent() {
      return true;
    },
    setPointerCapture() {},
    hasPointerCapture() {
      return false;
    },
    releasePointerCapture() {},
  };
  const item = {
    disabled: false,
    getAttribute(name) {
      if (name === "aria-pressed") {
        return pressed ? "true" : "false";
      }
      return null;
    },
    querySelector() {
      return null;
    },
    contains(target) {
      return target === item;
    },
    closest(selector) {
      if (selector === "[data-ui-paint-toggle]") {
        return container;
      }
      if (selector === "[data-ui-paint-toggle-item]") {
        return item;
      }
      return null;
    },
    click() {
      clickCount += 1;
      pressed = !pressed;
    },
  };
  eventRoot.elementFromPoint = () => item;
  installPaintToggleForTest(eventRoot);

  eventRoot.dispatch("pointerdown", pointerEvent(item, { clientX: 30, clientY: 20 }));
  eventRoot.dispatch("pointermove", pointerEvent(item, { clientX: 30, clientY: 40 }));
  eventRoot.dispatch("pointerup", pointerEvent(item, { clientX: 30, clientY: 40 }));
  assert.equal(pressed, false);
  assert.equal(clickCount, 1, "the existing button handler must remain the single source of state changes");
});

test("Google click-to-copy leaves keyboard search alone after a mouse drag", () => {
  const script = extractAhkContinuation(read("includes/google_window.ahk"), "ClickToCopyScript");
  const document = new FakeRoot();
  vm.runInNewContext(script, {
    document,
    window: { getSelection: () => "" },
    requestAnimationFrame: (handler) => handler(),
  });
  const pageText = { nodeType: 1, closest: () => null };
  const searchButton = { nodeType: 1, closest: () => searchButton };
  document.dispatch("mousedown", pointerEvent(pageText));
  document.dispatch("mousemove", pointerEvent(pageText, { clientX: 145 }));
  document.dispatch("mouseup", pointerEvent(pageText, { clientX: 145, buttons: 0 }));

  const dragClick = pointerEvent(pageText, { detail: 1, stopPropagation() {} });
  document.dispatch("click", dragClick);
  assert.equal(dragClick.prevented, true);

  // A form converts Enter in its text field into a click without a pointer press.
  const submit = pointerEvent(searchButton, { detail: 0, buttons: 0, stopPropagation() {} });
  document.dispatch("click", submit);
  assert.equal(submit.prevented, false);

  document.dispatch("mousedown", pointerEvent(searchButton));
  const mouseSubmit = pointerEvent(searchButton, { detail: 1, buttons: 0 });
  document.dispatch("click", mouseSubmit);
  assert.equal(mouseSubmit.prevented, false);
});

test("wide find matrices keep drag-scroll while autocorrect rows remain responsive", () => {
  const uiSource = read("includes/ui_webview.ahk");
  const findSource = read("includes/find_replace_dialog.ahk");
  const panelsSource = read("includes/dashboard_panels.ahk");
  const transcriptSource = read("includes/dashboard_script_transcript.ahk");
  const nameInputSource = read("includes/name_input_dialog.ahk");

  assert.match(uiSource, /\[data-ui-drag-scroll\][\s\S]*?cursor:\s*grab/u);
  assert.match(uiSource, /is-ui-drag-scrolling[\s\S]*?cursor:\s*grabbing/u);
  assert.match(findSource, /wordFormsTable[^>]*data-ui-drag-scroll='x'/u);
  assert.match(findSource, /const matchCountCache = new Map\(\)/u);
  assert.match(findSource, /const rowsByReplacement = new Map\(\)/u);
  assert.match(findSource, /document\.createDocumentFragment\(\)[\s\S]*?wordFormsTable\.replaceChildren\(fragment\)/u);
  assert.doesNotMatch(panelsSource, /transcript-autocorrect-matrix[^>]*data-ui-drag-scroll/u);
  assert.doesNotMatch(transcriptSource, /transcript-autocorrect-matrix[^>]*data-ui-drag-scroll/u);
  assert.match(nameInputSource, /static ApplyMeasuredWebViewLayout\(/u);
  assert.match(nameInputSource, /static ResizeClientAtomic\(/u);
  assert.match(nameInputSource, /SWP_NOZORDER \| SWP_NOACTIVATE/u);
  assert.match(nameInputSource, /ShowPrepared[\s\S]*?SetCloaked\(hwnd, true\)[\s\S]*?WaitForInitialLayout[\s\S]*?SetCloaked\(hwnd, false\)/u);

  for (const relativePath of [
    "includes/find_replace_dialog.ahk",
    "includes/hotstring_create_dialog.ahk",
    "includes/themed_dialog.ahk",
    "includes/names_confirm_dialog.ahk",
    "includes/transcription_setup_dialog.ahk",
  ]) {
    assert.match(read(relativePath), /NameInputDialog\.(?:ApplyMeasuredWebViewLayout|ResizeClientAtomic)/u);
  }
});

test("paint-toggle is wired only to dense independent choice lists", () => {
  const uiSource = read("includes/ui_webview.ahk");
  const dashboardSource = read("includes/dashboard_script.ahk");
  const runtimeSource = read("includes/dashboard_script_runtime.ahk");
  const findSource = read("includes/find_replace_dialog.ahk");
  const panelsSource = read("includes/dashboard_panels.ahk");
  const transcriptSource = read("includes/dashboard_script_transcript.ahk");

  assert.match(uiSource, /static PaintToggleCss\(\)/u);
  assert.match(uiSource, /function installUiPaintToggle\(root\)/u);
  assert.match(uiSource, /Math\.abs\(deltaY\) <= Math\.abs\(deltaX\)/u);
  assert.match(uiSource, /paintItemsAlongPath/u);
  assert.match(uiSource, /new CustomEvent\('ui-paint-toggle-end'/u);
  assert.match(dashboardSource, /UiWebView\.PaintToggleScript\(\)/u);
  assert.match(runtimeSource, /installUiPaintToggle\(document\)/u);

  assert.match(findSource, /findTopicsMenu' data-ui-paint-toggle/u);
  assert.match(findSource, /wordFormsTable[^>]*data-ui-drag-scroll='x' data-ui-paint-toggle/u);
  assert.match(findSource, /label\.setAttribute\('data-ui-paint-toggle-item'/u);
  assert.match(findSource, /cell\.setAttribute\('data-ui-paint-toggle-item'/u);

  assert.match(panelsSource, /punctuationCommaList' data-ui-paint-toggle/u);
  assert.match(panelsSource, /punctuation-comma-row[\s\S]*?data-ui-paint-toggle-item/u);
  assert.match(panelsSource, /transcript-autocorrect-topics-menu' data-ui-paint-toggle/u);
  assert.match(transcriptSource, /transcript-autocorrect-topics-menu\\" data-ui-paint-toggle/u);
  assert.match(transcriptSource, /uiPaintToggleDirty = 'true'[\s\S]*?onTranscriptAutocorrectTopicsPaintEnd/u);
  assert.match(runtimeSource, /ui-paint-toggle-end', onTranscriptAutocorrectTopicsPaintEnd/u);

  assert.doesNotMatch(panelsSource, /settings-list[^>]*data-ui-paint-toggle/u);
  assert.doesNotMatch(panelsSource, /transcript-autocorrect-item[^>]*data-ui-paint-toggle-item/u);
});
