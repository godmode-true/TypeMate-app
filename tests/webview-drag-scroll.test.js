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

function googlePage({ origin = "https://www.google.com", pathname = "/", frame = false, query = "блогер медет", ai = false } = {}) {
  const script = extractAhkContinuation(read("includes/google_window.ahk"), "SearchScript");
  const window = new FakeRoot();
  const bridge = new FakeRoot();
  const document = new FakeRoot();
  const messages = [];
  const field = { value: "", matches: selector => selector.includes("[name=q]"), focus: () => { document.activeElement = field; } };
  document.body = document.activeElement = {};
  document.hasFocus = () => false;
  document.querySelector = selector => field.matches(selector) ? field : null;
  document.querySelectorAll = () => [];
  window.top = frame ? {} : window;
  window.chrome = { webview: bridge };
  bridge.postMessage = msg => messages.push(msg);
  const timers = new Map();
  let observe, now = 0;
  vm.runInNewContext(script, {
    document, window, location: { origin, pathname, search: "?q=" + encodeURIComponent(query) + (ai ? "&udm=50" : "") }, URL, URLSearchParams,
    performance: { now: () => now }, NodeFilter: { SHOW_TEXT: 4 },
    MutationObserver: class {
      constructor(callback) { observe = callback; }
      observe() {}
      disconnect() { observe = null; }
    },
    setTimeout: (callback, delay) => { timers.set(callback, now + delay); return callback; },
    clearTimeout: id => timers.delete(id),
  });
  function advance(ms) {
    const until = now + ms;
    observe?.();
    while (timers.size) {
      const [callback, due] = [...timers].sort((a, b) => a[1] - b[1])[0];
      if (due > until) break;
      now = due;
      timers.delete(callback);
      callback();
    }
    now = until;
  }
  function enter(options = {}) {
    let prevented = false;
    window.dispatch("keydown", {
      isTrusted: true, key: "Enter", target: field,
      preventDefault() { prevented = true; },
      stopImmediatePropagation() {},
      ...options,
    });
    return prevented;
  }
  return { window, document, field, bridge, messages, enter, advance,
    settle: () => advance(1500), expire: () => advance(ai ? 36000 : 15000) };
}

test("Google focuses search, leaves the mouse native and dispatches one request per Enter", () => {
  const { window, document, field, bridge, messages, enter } = googlePage();
  bridge.dispatch("message", { data: "focus" });
  assert.equal(document.activeElement, field);
  for (const type of ["mousedown", "mousemove", "mouseup", "click", "dblclick", "pointerdown"]) {
    assert.ok(!window.listeners.has(type) && !document.listeners.has(type), type);
  }
  assert.equal(enter(), false);
  field.value = "  Джонсон & Джонсон + C++ | KZ  ";
  for (const event of [{ isComposing: true }, { keyCode: 229 }, { isTrusted: false }, { shiftKey: true },
    { altKey: true }, { metaKey: true }, { target: { matches: () => false } }]) {
    assert.equal(enter(event), false);
  }
  assert.equal(enter(), true);
  assert.equal(enter({ repeat: true }), true);
  assert.equal(enter({ ctrlKey: true }), true);
  assert.deepEqual(messages, ["search|ai|Джонсон & Джонсон + C++ | KZ", "search|web|Джонсон & Джонсон + C++ | KZ"]);
});

test("Google integration stays out of other pages and subframes", () => {
  for (const options of [{ origin: "https://www.google.com.example.org" }, { pathname: "/maps" }, { frame: true }]) {
    const page = googlePage(options);
    page.field.value = "test";
    assert.equal(page.enter(), false);
    assert.deepEqual(page.messages, []);
  }
});

test("Google switches to the unmodified original search and accepts a new query in AI mode", () => {
  const { document, messages, enter } = googlePage({ pathname: "/search", ai: true });
  const followUp = { value: "", matches: s => s.includes("textarea[placeholder]"), closest: () => null };
  assert.ok(enter({ target: document.body, ctrlKey: true }));
  assert.ok(enter({ target: followUp, ctrlKey: true }));
  assert.equal(enter({ target: followUp }), false);
  assert.equal(enter({ target: { ...followUp, value: "Отзыв о поиске", closest: () => ({}) } }), false);
  followUp.value = "маза фест узбекистан";
  assert.ok(enter({ target: followUp }));
  assert.ok(enter({ target: followUp, ctrlKey: true }));
  assert.deepEqual(messages, ["search|original|web", "search|original|web",
    "search|ai|маза фест узбекистан", "search|web|маза фест узбекистан"]);
});

test("Google accepts the editable AI composer and leaves dialogs, attached files and disabled fields alone", () => {
  const page = googlePage({ pathname: "/search", ai: true });
  const field = { isContentEditable: true, innerText: "  город лисаковск  ",
    matches: selector => selector.includes("[contenteditable][role=textbox]") && selector.includes("[aria-label]") };
  const form = { querySelector: () => ({ files: [{}] }) };
  for (const other of [
    { closest: selector => selector.includes("dialog") ? {} : null },
    { closest: selector => selector === "form" ? form : null },
    { getAttribute: attr => attr === "aria-disabled" ? "true" : null },
    { getAttribute: attr => attr === "aria-readonly" ? "true" : null },
    { readOnly: true },
  ]) {
    assert.equal(page.enter({ target: { ...field, ...other } }), false);
  }
  assert.equal(googlePage({ pathname: "/search" }).enter({ target: field }), false);
  assert.equal(page.enter({ target: field }), true);
  assert.equal(page.enter({ target: field, ctrlKey: true }), true);
  assert.deepEqual(page.messages, ["search|ai|город лисаковск", "search|web|город лисаковск"]);
});

function googleResponse(text, { direct = true, ai = direct, query = "блогер медет", urlQuery = query, links = [], label = "Ответ в режиме ИИ" } = {}) {
  const page = googlePage({ pathname: "/search", query: urlQuery, ai });
  const visible = { getClientRects: () => [{}], closest: () => null, matches: () => false };
  const answer = { ...visible, tagName: "DIV", innerText: text, ready: false, getAttribute: () => null,
    closest(selector) { return selector.includes("[aria-busy=true]") && this.getAttribute("aria-busy") === "true" ? this : null; },
    querySelectorAll: () => [], contains: () => false };
  const button = {
    ...visible, get disabled() { return !answer.ready; },
    getAttribute: key => key === "aria-label" ? "Скопировать текст" : null,
  };
  const sources = { ...visible, tagName: "DIV", innerText: "", querySelector: () => null };
  const panel = {
    ...visible, children: [{ tagName: "SCRIPT" }, answer, sources],
    querySelectorAll: selector => selector.includes("button") ? [button] : selector.startsWith("p,") ? [answer] : [],
  };
  answer.parentElement = panel;
  const heading = { ...visible, textContent: label, closest: s => s.includes("section") ? panel : null, parentElement: panel };
  panel.children.unshift(heading);
  const headings = [heading];
  page.document.querySelectorAll = selector => {
    if (selector.startsWith("h1")) return headings;
    if (selector.startsWith("button")) return [button];
    if (selector === "a[href]") return links.map(([innerText, href, kind]) => ({
      ...visible, innerText, href, getClientRects: () => kind === "hidden" ? [] : [{}],
      closest: s => kind === "ad" && s.includes("#tads"),
    }));
    if (!selector.startsWith("a[href]")) return [];
    return links.map(([innerText, href, kind]) => ({
      innerText,
      getClientRects: () => kind === "hidden" ? [] : [{}],
      closest: s => s === "a[href]" ? { href } : s.startsWith("#search") || (kind === "ad" && s.includes("#tads")),
    }));
  };
  page.bridge.dispatch("message", { data: "watch|42|" + (direct ? "ai|" + query : "web") });
  return { ...page, answer, heading, headings, button, sources };
}

function selectableResponse(parts, { bold = [], ...options } = {}) {
  const page = googleResponse(parts.join(""), options);
  page.answer.ready = true;
  const { document, answer } = page;
  const emphasis = bold.map(innerText => ({ ...answer, innerText }));
  answer.querySelectorAll = selector => selector.includes("strong") ? emphasis : [];
  const selection = {
    value: "", get isCollapsed() { return !this.value; },
    setBaseAndExtent(from, i, to, j) {
      this.value = from.parts.join("").slice(from.offset + i, to.offset + j);
    },
    removeAllRanges() { this.value = ""; },
    toString() { return this.value; },
  };
  document.hasFocus = () => true;
  document.getSelection = () => selection;
  document.createTreeWalker = (root, kind) => {
    assert.equal(kind, 4);
    const chunks = root === answer ? parts : [root.innerText];
    const nodes = chunks.map((data, index) => ({
      data, parts: chunks, parentElement: root, offset: chunks.slice(0, index).join("").length,
    }));
    return { nextNode: () => nodes.shift() };
  };
  return { ...page, selection, emphasis };
}

test("Google offers native Ctrl+C on a weak answer without an automatic copy or a second notification", () => {
  for (const [parts, query, bold, expected] of [
    [["Кристофер ", "Нолан", "\nИзвестный кинорежиссёр."], "режиссер нолан", [], "Кристофер Нолан"],
    [["«", "эхо", "»\nОтражённый звук."], "возвращающийся звук", [], "эхо"],
    [["периферический\nСловарное слово."], "переферический", [], "периферический"],
    [["«?»\nЧто сделал: вероятный ответ — Сити Парк."], "сити парк", ["Что сделал", "Сити Парк"], "Сити Парк"],
    [["«?»\nСара Ли и Майя Ким снимались вместе."], "ким актриса", ["Сара Ли", "Майя Ким"], "Майя Ким"],
    [["«?»\nРельеф: Кок-Тобе."], "урочище кок тобе", ["Рельеф", "Кок-Тобе"], "Кок-Тобе"],
    [["Mazza Fest (Mazza Food & Music Fest) — это фестиваль."], "маза фест", ["Mazza Fest"], "Mazza Fest"],
    [["«Лиса", "ковск»\n«Лисаковск» — это город в Казахстане, а не село.\n",
      "Уточните, пожалуйста, область или страну, если имелось в виду другое село."],
      "село лисаковка", ["область или страну"], "Лисаковск"],
    [["«?»\nВозможно, имеется в виду «Северный ", "Берег»."], "название района", [], "Северный Берег"],
    [["«?»\nПисатель «Олжас Сулейменов» был известен."], "ол джас", ["Олжас"], "Олжас Сулейменов"],
    [["«?»\nВ Алматы есть Кок-Тобе, гора и парк."], "кок тобе", ["Кок-Тобе,"], "Кок-Тобе"],
    [["«?»\nНазвание ЖК «Восток»."], "новостройка", ["ЖК «Восток»"], "ЖК «Восток»"],
  ]) {
    const page = selectableResponse(parts, { query, bold });
    page.document.activeElement = { value: "", matches: () => true, blur() { page.document.activeElement = page.document.body; } };
    page.expire();
    assert.deepEqual(page.messages, ["empty|42|selected"], query);
    assert.equal(page.selection.value, expected);
    assert.equal(page.document.activeElement, page.document.body);
  }
});

test("Google fallback respects editing, focus, exclusions, existing selections and an unavailable DOM", () => {
  for (const reason of ["selection", "draft", "editing", "blur", "ad", "link", "hidden", "removed", "pagehide"]) {
    const page = selectableResponse(["«?»\nВозможно, Лев Дан."], { bold: ["Лев Дан"] });
    const { document, selection, emphasis: [item] } = page;
    if (reason === "selection") selection.value = "Мой текст";
    if (reason === "draft") document.activeElement = { value: "следующий запрос" };
    if (reason === "editing") document.dispatch("input", { isTrusted: true });
    if (reason === "blur") document.hasFocus = () => false;
    if (reason === "ad") item.closest = selector => selector.includes("data-text-ad");
    if (reason === "link") item.closest = selector => selector.includes("button");
    if (reason === "hidden") item.getClientRects = () => [];
    if (reason === "removed") selection.setBaseAndExtent = () => { throw new Error("Detached text"); };
    if (reason === "pagehide") page.window.dispatch("pagehide", {});
    page.expire();
    assert.equal(selection.value, reason === "selection" ? "Мой текст" : "", reason);
    assert.deepEqual(page.messages, reason === "pagehide" ? [] : ["empty|42|ambiguous"], reason);
  }
});

test("Google never selects a successful result, a partial name, a field label or a rejected identity", () => {
  const partial = selectableResponse(["«?»\nЛисаковск, Кок-Тобе."], { bold: ["ковск", "Кок", "Тобе"] });
  partial.expire();
  assert.equal(partial.selection.value, "");
  assert.deepEqual(partial.messages, ["empty|42|ambiguous"]);
  for (const [text, expected] of [
    ["«Том Круз»\nТом Круз — актёр.", "answer|42|Том Круз"],
    ["«Том Круз (@tom_", "empty|42|unclear"],
    ["«Что сделал»\nОписание.", "empty|42|unclear"],
    ["Уточните\nПожалуйста.", "empty|42|unclear"],
    ["«Том Круз»\nЭто не Том Круз, а другой актёр.", "empty|42|unclear"],
    ["«Анна Дин» или «Ольга Ли»", "empty|42|unclear"],
    ["«Север»\nИли «Запад»? Нужно уточнение.", "empty|42|unclear"],
  ]) {
    const page = selectableResponse([text]);
    page.expire();
    assert.deepEqual(page.messages, [expected]);
    assert.equal(page.selection.value, "");
  }
});

test("Google waits for the complete first line, never copies a partial handle or a second answer", () => {
  const { answer, settle, messages, bridge, expire } = googleResponse("«Медет Жанатулы (@lifeof");
  settle();
  assert.deepEqual(messages, []);
  answer.innerText = "«Медет Жанатулы (@lifeofmedet)»\nНаиболее вероятный вариант…";
  settle();
  assert.deepEqual(messages, ["answer|42|Медет Жанатулы (@lifeofmedet)"]);
  answer.ready = true;
  answer.innerText = "«Другой вариант»";
  bridge.dispatch("message", { data: "watch|42|ai" });
  settle();
  expire();
  assert.deepEqual(messages, ["answer|42|Медет Жанатулы (@lifeofmedet)"]);
});

test("Google decodes the observed first lines and preserves unfamiliar spellings without a dictionary", () => {
  for (const [text, expected] of [
    ["«Mazza Fest»\nMazza Fest (Mazza Food & Music Fest) — это фестиваль.", "Mazza Fest"],
    ["Mazza Fest\nФестиваль Mazza Fest пройдёт в Ташкенте.", "Mazza Fest"],
    ["«Чарынский каньон»\nРечь идёт о долине замков.", "Чарынский каньон"],
    ["Adidas\nТри параллельные полоски — логотип компании Adidas.", "Adidas"],
    ["«Лея Тавар (@lea.tavar)»", "Лея Тавар (@lea.tavar)"],
    ["Лея Тавар (@lea.tavar)\nЛея Тавар — автор блога.", "Лея Тавар (@lea.tavar)"],
    ["Лея Тавар (@lea.tavar)\nЛея Тавар (@lea.tavar) — автор блога.", "Лея Тавар (@lea.tavar)"],
    ["«Нурен Кайратұлы»", "Нурен Кайратұлы"],
    ["«Mazza Food & Music Fest»", "Mazza Food & Music Fest"],
    ["«Ноэль Д’Ави»", "Ноэль Д’Ави"],
    ["«L’Oréal»", "L’Oréal"],
    ["«Oʻzbekiston»", "Oʻzbekiston"],
    ["«Zorynx»", "Zorynx"],
    ["«Эйфелева башня»", "Эйфелева башня"],
    ["«Тальрей»", "Тальрей"],
    ["«adidas»", "adidas"],
  ]) {
    const { answer, settle, messages } = googleResponse(text);
    answer.ready = true;
    settle();
    assert.deepEqual(messages, ["answer|42|" + expected], text);
  }
});

test("Google confirms a short name against a full name but copies only the first line", () => {
  for (const [name, context] of [
    ["Михаил Пришвин", "Михаил Михайлович Пришвин (1873–1954) — русский и советский писатель."],
    ["Анна Ахматова", "Анна Андреевна Ахматова — поэтесса."],
    ["Фёдор Достоевский", "Федор Михайлович Достоевский (1821–1881) — писатель."],
    ["Иван Тургенев", "Ива́н Серге́евич Турге́нев — писатель."],
    ["Александр Пушкин", "Александр С. Пушкин — поэт."],
    ["Димаш Кудайберген", "Димаш Қанатұлы Кудайберген — певец."],
    ["Mazza Fest", "Mazza Festival иногда путают с Mazza Fest."],
  ]) {
    const page = googleResponse(name + "\n\n" + context, { query: name.split(" ").at(-1).toLowerCase() });
    page.answer.ready = true;
    page.advance(180);
    assert.deepEqual(page.messages, ["answer|42|" + name], context);
    page.expire();
    assert.equal(page.messages.length, 1);
  }
});

test("Google keeps the spelling of places, addresses and titles while comparing source variants", () => {
  for (const [query, first, explanation, source, expected] of [
    ["улица муканова алматы", "ул. Муканова", "Улица в Алматы.", "Улица Муканова, Алматы — карта", "ул. Муканова"],
    ["аль фараби проспект", "проспект Аль-Фараби", "Проспект Аль-Фараби — магистраль города.", "", "проспект Аль-Фараби"],
    ["жк асыл мура", "«ЖК «Asyl Mura»»", "Жилой комплекс.", "", "ЖК «Asyl Mura»"],
    ["жк гринлайн токио", "ЖК «GreenLine Tokyo»", "Квартал в Астане.", "ЖК GreenLine Tokyo — Астана", "ЖК «GreenLine Tokyo»"],
    ["4 мкр", "«4-й микрорайон»", "", "", "4-й микрорайон"],
    ["школа номер 221", "«школа № 221»", "", "", "школа № 221"],
    ["район сырдаринский", "«Сырдарьинский район»", "", "", "Сырдарьинский район"],
    ["село шиели", "«Шиели»", "Село в Казахстане.", "", "Шиели"],
    ["или река", "Или", "Или — река, впадающая в Балхаш.", "", "Или"],
    ["парк 28 панфиловцев", "«парк имени 28 гвардейцев-панфиловцев»",
      "Парк им. 28 гвардейцев-панфиловцев находится в Алматы.", "", "парк имени 28 гвардейцев-панфиловцев"],
    ["фильм ирония судьбы полное название", "«Ирония судьбы, или С лёгким паром!»", "Кинокомедия.",
      "Ирония судьбы, или С лёгким паром! — фильм", "Ирония судьбы, или С лёгким паром!"],
    ["си шарп", "«C#»", "Язык программирования.", "", "C#"],
    ["дот нет", "«.NET»", "", "", ".NET"],
    ["один эс предприятие", "«1С:Предприятие»", "", "", "1С:Предприятие"],
    ["вай фай", "“Wi‑Fi”", "", "", "Wi‑Fi"],
  ]) {
    const page = googleResponse(first + "\n" + explanation, { query });
    page.answer.ready = true;
    page.sources.innerText = source;
    page.sources.querySelector = s => s === "a[href]" && !!source;
    page.settle();
    assert.deepEqual(page.messages, ["answer|42|" + expected], query);
  }
});

test("Google reads the highlighted answer, including highlights inside quotes, without copying accessibility labels", () => {
  const start = "[Начало выделения]";
  const end = "[Конец выделения]";
  const street = "«улица Саина» — крупная городская магистраль в Алматы (часть Малого транспортного кольца), " +
    "названная в честь казахского поэта Жумагали Саина.\n\nУточните, пожалуйста:\n\n" +
    "Интересует конкретный адрес или объект на этой улице\nНужны схема проезда или новости по движению и строительству";
  for (const [query, first, explanation, expected] of [
    ["саина улица", start + "\n«улица Саина»\n" + end, street, "улица Саина"],
    ["абая проспект", "«проспект \n" + start + "\nАбая\n" + end + "\n»", "Проспект Абая — магистраль.", "проспект Абая"],
    ["река или", start + "Или" + end, "Или — река в Азии.", "Или"],
    ["кто написал рассказ", "«\n[Start of highlight]\nМихаил Пришвин\n[End of highlight]\n»",
      "Михаил Михайлович Пришвин — писатель.", "Михаил Пришвин"],
    ["маза фест", start + "\n«Mazza Fest»\n" + end, "Mazza Fest — фестиваль.", "Mazza Fest"],
    ["как пишется акредитация", start + "\n«аккредитация»\n" + end, "Аккредитация — процедура.", "аккредитация"],
  ]) {
    const page = googleResponse(first + "\n" + explanation, { query });
    page.answer.ready = true;
    page.advance(180);
    assert.deepEqual(page.messages, ["answer|42|" + expected], first);
    page.expire();
    assert.equal(page.messages.length, 1);
  }
});

test("Google preserves refusals, conflicting answers and real line breaks around highlights", () => {
  const highlight = value => "[Начало выделения]\n" + value + "\n[Конец выделения]";
  for (const [text, reason] of [
    [highlight("«?»") + "\n«улица Саина» — один из вариантов.", "ambiguous"],
    ["«?»\n" + highlight("«Михаил Пришвин»"), "ambiguous"],
    [highlight("«улица Абая»") + "\n«улица Ауэзова»", "unclear"],
    [highlight("«Майя Бек»") + "\nМайя Бек — певица.\nЕсть несколько вариантов.", "unclear"],
    ["[Реклама]\n" + highlight("«Some Brand»"), "unclear"],
    [highlight("«Что сделал»") + "\nБиография.", "unclear"],
  ]) {
    const page = googleResponse(text);
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, ["empty|42|" + reason], text);
  }

  const page = googleResponse("[Начало выделения]\n«Эля Ко");
  page.answer.ready = true;
  page.advance(1200);
  assert.deepEqual(page.messages, []);
  page.answer.innerText += "това (@ella_k)»\n[Конец выделения]\nЭля Котова — блогер.";
  page.advance(180);
  assert.deepEqual(page.messages, ["answer|42|Эля Котова (@ella_k)"]);
});

test("Google separates follow-up details from requests to disambiguate the answer", () => {
  const street = "«улица Саина»\n«улица Саина» — городская магистраль в Алматы.\n";
  for (const [query, text, expected] of [
    ["саина улица", street + "Уточните номер дома для построения маршрута.", "улица Саина"],
    ["улица", street + "Уточните город.", ""],
    ["саина улица", street + "Уточните контекст, возможны два варианта.", ""],
    ["саина улица", street + "Уточните, какую улицу вы имеете в виду.", ""],
    ["саина улица", "«улица Саина»\nУточните город и название улицы.", ""],
    ["саина улца", "«улица Саина»\nВы имели в виду улицу Саина в Алматы.", "улица Саина"],
  ]) {
    const page = googleResponse(text, { query });
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, [expected ? "answer|42|" + expected : "empty|42|unclear"], text);
  }
});

test("Google distinguishes an optional follow-up after a confirmed identity from unresolved alternatives", () => {
  const query = "блогер узбекистан асхаб тамаев";
  const person = "Асхаб Тамаев (@tamaaev)";
  const bio = "Асхаб Тамаев — известный блогер, поп-ММА-боец и предприниматель, который также снимал видео в Узбекистане.";
  const follow = "Уточните контекст или фрагмент записи, если вы имели в виду другого блогера " +
    "или конкретный выпуск из Узбекистана, чтобы я мог проверить информацию точнее.";
  for (const [accounts, description, tail, expected] of [
    ["Instagram: @tamaaev\nYouTube: @tamaaev", bio, follow, "answer:conflict"],
    ["Instagram: @tamaaev • YouTube: @tamaaev", bio + " " + follow, "", "answer:conflict"],
    ["Instagram: @tamaaev • YouTube: @tamaaev", bio, "Уточните, какого блогера вы имели в виду.", ""],
    ["Instagram: @tamaaev\nYouTube: @other", bio, follow, "answer:instagram"],
    ["YouTube: @tamaaev", bio, "Если вы имели в виду другого автора, уточните контекст.", "answer:youtube"],
    ["", bio, follow, "answer"],
    ["Instagram: @tamaaev", "", follow, ""],
    ["Instagram: @tamaaev", bio, "Уточните контекст, чтобы определить, кого вы имели в виду.", ""],
    ["Instagram: @tamaaev", bio, follow + " Есть несколько кандидатов.", ""],
    ["Instagram: @tamaaev", bio + " Есть два варианта. " + follow, "", ""],
    ["Instagram: @tamaaev", bio, "Уточните, какого именно блогера вы имеете в виду.", ""],
    ["Instagram: @tamaaev", "Артур Тамаев — блогер.", follow, ""],
  ]) {
    const page = googleResponse(["«" + person + "»", accounts, description, tail].join("\n"), { query });
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, [expected ? expected + "|42|" + person : "empty|42|unclear"], tail);
  }
});

test("Google distinguishes evidence for an identity from a follow-up about its details", () => {
  const person = "Ирина Вабищевич";
  const text = "«" + person + "»\n" + person + " — журналистка и корреспондент из Караганды, " +
    "участница городских эфиров и краеведческих программ, в том числе на «Пятом канале» (Караганда).";
  const follow = "Уточните, какой именно сюжет, выпуск или публикация с её участием вас интересуют, " +
    "чтобы я мог найти нужные детали или цитаты.";
  for (const [query, source, question, accept] of [
    ["бабищевич караганда корреспондент", "Интервью против правил. Гость - Ирина Вабищевич", follow, true],
    ["бабищевич караганда корреспондент", "", follow, true],
    ["журналист караганды", "Ирина Вабищевич — интервью", "Уточните год выпуска.", true],
    ["журналист караганды", "", "Уточните год выпуска.", false],
    ["журналист караганды", "Ирина Вабищевич — интервью", "Уточните, кого именно вы имели в виду.", false],
    ["журналист караганды", "Ирина Вабищевич — интервью", "Имя не удалось подтвердить. " + follow, false],
    ["журналист караганды", "Ирина Вабищевич — интервью", "Есть несколько возможных ответов. " + follow, false],
    ["журналист караганды", "Ирина Вабищевич — интервью", "Или это «Дарья Бек».", false],
  ]) {
    for (const separator of ["\n", " "]) {
      const page = googleResponse(text + separator + question, { query });
      page.sources.innerText = source;
      page.sources.querySelector = s => s === "a[href]" && !!source;
      page.answer.ready = true;
      page.advance(180);
      assert.deepEqual(page.messages, [accept ? "answer|42|" + person : "empty|42|unclear"], question);
    }
  }
});

test("Google rechecks incomplete follow-ups and platform labels before settling", () => {
  const person = "Регина Юн (@regina.y)";
  const lead = "«" + person + "»\nInstagram: @regina.y";
  const bio = "\nРегина Юн — видеограф.\nУточните контекст";
  for (const [initial, ready, suffix, expected] of [
    [lead, false, "\nYouTube: @regina.y\nРегина Юн — видеограф.", "answer:conflict|42|" + person],
    [lead, false, bio + ", есть несколько вариантов.", "empty|42|unclear"],
    [lead + bio, true, ", если имели в виду другого автора.", "answer:instagram|42|" + person],
    [lead + bio, false, ", какого автора вы имели в виду.", "empty|42|unclear"],
  ]) {
    const page = googleResponse(initial, { query: "ведущая регина" });
    page.answer.ready = ready;
    page.advance(1650);
    assert.deepEqual(page.messages, []);
    page.answer.innerText += suffix;
    page.answer.ready = true;
    page.advance(180);
    assert.deepEqual(page.messages, [expected]);
    page.expire();
    assert.equal(page.messages.length, 1);
  }
});

test("Google keeps the whole answer through changes in typography, highlights and invisible wrapping", () => {
  const formats = [
    name => "«" + name + "»",
    name => "\u200b«" + name.replace(" ", "\u00a0") + "»\u200e",
    name => "[Начало выделения]\n“" + name + "”\n[Конец выделения]",
    name => name,
  ];
  for (const [query, name, explanation] of [
    ["кок тобе", "Көк-Төбе", "Көк-Төбе — гора в Алматы."],
    ["городской парк", "парк «Новая Заря»", "Парк «Новая Заря» — городской парк."],
    ["от астаны до алматы", "Астана — Алматы", "Астана — Алматы — железнодорожный маршрут."],
    ["адрес абая 24 дробь 2", "ул. Абая, 24/2", "Улица Абая, 24/2 — адрес здания."],
    ["витамин дэ три", "витамин D₃", "Витамин D₃ — форма витамина D."],
    ["как пишется реинжиниринг", "реинжиниринг", "Реинжиниринг — перестройка процессов."],
  ]) {
    for (const format of formats) {
      const text = format(name) + "\n" + explanation;
      const page = googleResponse(text, { query });
      page.answer.ready = true;
      page.expire();
      assert.deepEqual(page.messages, ["answer|42|" + name], text);
    }
  }
});

test("Google rechecks provisional evidence even when the response toolbar is already visible", () => {
  for (const [first, update, result] of [
    ["«Алия Ким»", "\nАлия Ким (@aliya.k) — блогер.", "answer|42|Алия Ким (@aliya.k)"],
    ["«Алия Ким»\nАлия Ким — это", " один из нескольких вариантов.", "empty|42|unclear"],
    ["«Алия Ким»\nАлия Ким (@aliya", ".k) — блогер.", "answer|42|Алия Ким (@aliya.k)"],
    ["«Алия Ким»\n[@aliya", ".k]\nАлия Ким — блогер.", "answer|42|Алия Ким (@aliya.k)"],
  ]) {
    const page = googleResponse(first);
    page.answer.ready = true;
    page.advance(first.includes("@") ? 1300 : 240);
    assert.deepEqual(page.messages, [], first);
    page.answer.innerText += update;
    page.advance(180);
    assert.deepEqual(page.messages, [result], first);
    page.expire();
    assert.equal(page.messages.length, 1);
  }
});

test("Google waits through a pause after a complete sentence and reacts promptly to completion", () => {
  const lead = "«Зара Тен»\nЗара Тен — актриса.";
  for (const [update, expected] of [
    ["\nЗара Тен (@z.ten) — автор канала.", "answer|42|Зара Тен (@z.ten)"],
    ["\nЕсть несколько актрис с этим именем. Запрос неоднозначен.", "empty|42|unclear"],
    ["", "answer|42|Зара Тен"],
  ]) {
    const page = googleResponse(lead);
    page.advance(1400);
    assert.deepEqual(page.messages, []);
    page.answer.innerText += update;
    page.answer.ready = true;
    page.advance(180);
    assert.deepEqual(page.messages, [expected]);
    page.expire();
    assert.equal(page.messages.length, 1);
  }
});

test("Google waits for the current response even when a source or a copy button is ready early", () => {
  const name = "Роман Белов";
  for (const lead of [name, "«" + name + "»", "«" + name + "»\nЕсть"]) {
    const page = googleResponse(lead);
    page.answer.ready = true;
    page.sources.innerText = name + " — биография";
    page.sources.querySelector = selector => selector === "a[href]";
    page.advance(800);
    assert.deepEqual(page.messages, [], lead);
    page.answer.innerText = "«Роман Белов (@roman_b)»\nРоман Белов — музыкант.";
    page.advance(180);
    assert.deepEqual(page.messages, ["answer|42|Роман Белов (@roman_b)"]);
  }
});

test("Google gives a repeated query time to acquire the actual account", () => {
  for (const query of ["роман белов", "блогер роман белов", "белов роман"]) {
    const page = googleResponse("«Роман Белов»", { query });
    page.answer.ready = true;
    page.advance(1750);
    assert.deepEqual(page.messages, []);
    page.answer.innerText += "\n(@roman_b)\nРоман Белов — музыкант.";
    page.advance(180);
    assert.deepEqual(page.messages, ["answer|42|Роман Белов (@roman_b)"]);
  }
});

test("Google does not commit a draft while a visible generation control is active", () => {
  const page = googleResponse("«Ренат Бек»\nРенат Бек — участник передачи.");
  const stop = { ...page.button, disabled: false, getAttribute: key => key === "aria-label" ? "Остановить генерацию" : null };
  page.answer.ready = true;
  const lookup = page.document.querySelectorAll;
  page.document.querySelectorAll = selector => selector.startsWith("button") ? [stop, page.button] : lookup(selector);
  page.advance(3500);
  assert.deepEqual(page.messages, []);
  stop.getClientRects = () => [];
  page.answer.innerText = "«Ренат Беков»\nРенат Беков — участник передачи.";
  page.advance(180);
  assert.deepEqual(page.messages, ["answer|42|Ренат Беков"]);
});

test("Google keeps distinctive brand punctuation only with support for the entire heading", () => {
  for (const name of ["River & Co.", "A.B.", "Horizon, Inc.", "Yes! Market", "Bingo!", "5àsec", "2you"]) {
    const page = googleResponse("«" + name + "»\n" + name + " — бренд.", { query: "название бренда" });
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, ["answer|42|" + name], name);
  }
  for (const first of ["Уточните!", "Смотрите ниже.", "магазин (страница)", "пример.рф", "120 кг", "a/b", "Нужен контекст!"]) {
    const page = googleResponse("«" + first + "»\nОписание.", { query: "слово из записи" });
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, ["empty|42|unclear"], first);
  }
});

test("Google never reduces a route to its first city when a source confirms the whole heading", () => {
  for (const [query, text, title, expected] of [
    ["поезд на юг", "Караганда — Шымкент", "Караганда — Шымкент — расписание", "Караганда — Шымкент"],
    ["поезд на юг", "Караганда — Шымкент", "Караганда — город", ""],
    ["караганда шымкент", "«Караганда — Шымкент» — маршрут.", "Караганда — Шымкент", "Караганда — Шымкент"],
    ["алматы астана", "«Алматы — Астана»", "", "Алматы — Астана"],
    ["абая 12", "«Абая, 12»", "", "Абая, 12"],
    ["абая 12", "«Абая, 21»", "", ""],
  ]) {
    const page = googleResponse(text, { query });
    page.sources.innerText = title;
    page.sources.querySelector = selector => selector === "a[href]" && !!title;
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, [expected ? "answer|42|" + expected : "empty|42|unclear"], title);
  }
});

test("Google uses a settled single line without a toolbar only with matching query words or a source", () => {
  const street = googleResponse("«улица Ауэзова»", { query: "ауэзова улица" });
  street.advance(400);
  assert.deepEqual(street.messages, []);
  street.advance(400);
  assert.deepEqual(street.messages, ["answer|42|улица Ауэзова"]);

  const changing = googleResponse("«улица Ауэзова»", { query: "ауэзова улица" });
  changing.advance(400);
  changing.answer.innerText += "\nЕсть несколько вариантов написания.";
  changing.expire();
  assert.deepEqual(changing.messages, ["empty|42|unclear"]);

  const author = googleResponse("«Марта Дин»", { query: "марта режиссер" });
  author.settle();
  assert.deepEqual(author.messages, []);
  author.sources.innerText = "Марта Дин — режиссёр";
  author.sources.querySelector = selector => selector === "a[href]";
  author.settle();
  assert.deepEqual(author.messages, ["answer|42|Марта Дин"]);
});

test("Google withholds unsupported prompts, contradictory definitions and multiple proposed answers", () => {
  for (const text of [
    "«Нужен контекст»", "«Не знаю»", "«Сложно сказать»", "«Название»", "«Возможные варианты»",
    "«Артур Ли»\nАртур Павлович Лим — журналист.",
    "«Артур Ли»\n“Артём Ли”", "«Артур Ли»\n«Артём Ли» — писатель.",
    "«Артур Ли»\n1. Артур Ли\n2. Артём Ли",
    "«Артур Ли»\nАртур Ли — актёр.\nInstagram: @actor\nНо есть несколько вариантов.",
    "«Артур Ли»\nТочное написание определить невозможно.",
    "«Артур Ли»\nЯ не уверен в написании фамилии.",
    "«Артур Ли»\nТак зовут несколько человек.",
    "«Артур Ли»\nВторой вариант — Артём Ли.",
    "«улица Центральная»\nВозможно, речь о Центральной или об улице Центра.",
    "«Сергей Данилов»\nОднозначного ответа нет.",
    "«Василий Антонов»\nЭто одна из возможных кандидатур.",
    "«Лариса Ким»\nНе удалось найти подтверждения этому имени.",
    "«Лариса Ким»\nЛариса Ким — это только предположение.",
    "«Алина Бек»\nАлина Бек — не единственный вариант.",
    "«Amy Green»\nThere are multiple possible matches.",
  ]) {
    const page = googleResponse(text);
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, ["empty|42|unclear"], text);
  }
});

test("Google accepts corrected terms by query, definition or a delayed dictionary heading", () => {
  for (const [query, text, expected] of [
    ["инжинеринг как пишется", "«инжиниринг»\nСуществительное.", "инжиниринг"],
    ["аппеляция правильно", "«апелляция»", "апелляция"],
    ["как пишется прийти", "«прийти» — нормативное написание.", "прийти"],
    ["зделавший", "Правильно: «сделавший».", "сделавший"],
    ["электро энцефалография", "«электроэнцефалография»", "электроэнцефалография"],
    ["все таки", "«всё-таки»", "всё-таки"],
    ["в течении дня как пишется", "«в течение дня»", "в течение дня"],
    ["иметь ввиду", "«иметь в виду»", "иметь в виду"],
    ["на перегонки", "наперегонки — наречие.", "наперегонки"],
    ["прибор для измерения влажности", "гигрометр\nГигрометр — измерительный прибор.", "гигрометр"],
    ["показатель оттока на английском", "«churn rate»\nChurn rate — доля ушедших клиентов.", "churn rate"],
  ]) {
    const page = googleResponse(text, { query });
    page.answer.ready = true;
    page.settle();
    assert.deepEqual(page.messages, ["answer|42|" + expected], query);
  }
  const late = googleResponse("«акрофобия»\nСтрах высоты.", { query: "как называют боязнь высоты" });
  late.answer.ready = true;
  late.advance(1400);
  assert.deepEqual(late.messages, []);
  late.sources.innerText = "Акрофобия — значение слова";
  late.sources.querySelector = s => s === "a[href]";
  late.advance(180);
  assert.deepEqual(late.messages, ["answer|42|акрофобия"]);
});

test("Google rechecks a streaming definition before accepting a repeated word", () => {
  const page = googleResponse("«замок»\nЗамок — это", { query: "замок" });
  page.advance(190);
  page.answer.innerText += " слово имеет";
  page.advance(220);
  assert.deepEqual(page.messages, []);
  page.answer.innerText += " два значения. Выбор зависит от контекста.";
  page.answer.ready = true;
  page.expire();
  assert.deepEqual(page.messages, ["empty|42|unclear"]);
});

test("Google rejects answers unsupported by the query and does not mistake a refusal or competing spellings for a result", () => {
  for (const [query, text] of [
    ["слово на слух\nВосстанови по слуху выражение", "«выражение»"],
    ["заповедник", "«заповедный»\nВ тексте есть слово заповедный."],
    ["село под городом", "«село»\nНаселённый пункт."],
    ["компания или кампания", "«компания»\nКомпания — группа людей.\nВыбор зависит от контекста."],
    ["улица в центре", "«улица Абая»\nВозможно, это улица Абая или улица Ауэзова."],
    ["жк новый", "«ЖК «Новый»» или «ЖК «Старый»»"],
    ["улица", "«Уточните запрос»"],
    ["ресторан", "«Вариант не найден»"],
    ["имя", "«Данных недостаточно»"],
    ["на слух", "«возможно»\nВозможно, речь о другом слове."],
    ["кто это", "«Что сделал» — описание события."],
    ["вес", "«100 кг»\n100 кг — масса."],
  ]) {
    const page = googleResponse(text, { query });
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, ["empty|42|unclear"], query);
  }
});

test("Google checks the next paragraph when the lead is a separate block", () => {
  for (const tagName of ["P", "DIV"]) {
    const page = googleResponse("Михаил Пришвин", { query: "пришвин" });
    page.answer.tagName = tagName;
    page.answer.nextElementSibling = {
      ...page.answer, querySelector: () => null, innerText: "Михаил Михайлович Пришвин — писатель.",
    };
    page.answer.ready = true;
    page.settle();
    assert.deepEqual(page.messages, ["answer|42|Михаил Пришвин"]);
  }
});

test("Google keeps observing when the copy button arrives before the evidence", () => {
  const page = googleResponse("Михаил Пришвин\nРусский писатель.", { query: "пришвин" });
  page.answer.ready = true;
  page.advance(480);
  assert.deepEqual(page.messages, []);
  page.sources.innerText = "Пришвин, Михаил Михайлович — Википедия";
  page.sources.querySelector = selector => selector === "a[href]";
  page.advance(180);
  assert.deepEqual(page.messages, ["answer|42|Михаил Пришвин"]);
  page.expire();
  assert.equal(page.messages.length, 1);

  const late = googleResponse("Подготовка ответа");
  late.answer.ready = true;
  late.advance(640);
  late.answer.innerText = "«Медет Жанатулы (@lifeof";
  late.advance(580);
  assert.deepEqual(late.messages, []);
  late.answer.innerText = "«Медет Жанатулы (@lifeofmedet)»";
  late.advance(180);
  assert.deepEqual(late.messages, ["answer|42|Медет Жанатулы (@lifeofmedet)"]);

  const closed = googleResponse("Михаил Пришвин");
  closed.answer.ready = true;
  closed.advance(250);
  closed.window.dispatch("pagehide", {});
  closed.answer.innerText += "\nМихаил Михайлович Пришвин — писатель.";
  closed.expire();
  assert.deepEqual(closed.messages, []);
});

test("Google keeps a plausible lead pending through slow evidence, but never copies a fragment", () => {
  for (const kind of ["paragraph", "source", "partial", "word"]) {
    const page = googleResponse({
      paragraph: "Ольга Берг\nБиография писательницы.",
      source: "Ольга Берг",
      partial: "«Ольга Бе",
      word: "Ольга Берг\nОльга Берг",
    }[kind], { query: "писательница берг" });
    page.answer.ready = true;
    page.advance(2200);
    assert.deepEqual(page.messages, [], kind);
    if (kind === "source") {
      page.sources.innerText = "Берг, Ольга Петровна — биография";
      page.sources.querySelector = selector => selector === "a[href]";
    } else if (kind === "word") {
      page.answer.innerText += "ман — другая фамилия.";
    } else {
      page.answer.innerText = "Ольга Берг\nОльга Петровна Берг — писательница.";
    }
    page.advance(180);
    if (kind !== "word") assert.deepEqual(page.messages, ["answer|42|Ольга Берг"], kind);
    page.expire();
    assert.deepEqual(page.messages, [kind === "word" ? "empty|42|unclear" : "answer|42|Ольга Берг"], kind);
  }
});

test("Google withholds a proposed name when the explanation disputes it", () => {
  for (const text of [
    "«Алина Бек»\nЕсть несколько подходящих вариантов.",
    "Алина Бек\nАлина Бек — один из нескольких возможных ответов.",
    "«Феликс Лин»\nОднозначно определить человека не удалось.",
    "«Майя Алим»\nЗапрос неоднозначен. Майя Алим и Майя Алиева — разные люди.",
    "«Саша Ли»\nЭто вымышленный пример, точная личность неизвестна.",
    "«Мира»\nМира — певица или Мира — название студии.",
    "«Сергей Марков»\nЭто может быть как Сергей Марков, так и Сергей Маркин.",
    "«Юлия Тен»\nЭто не Юлия Тен, речь о другом человеке.",
    "«Atlas»\nThis could refer to several different companies.",
  ]) {
    const page = googleResponse(text);
    page.answer.ready = true;
    page.settle();
    assert.deepEqual(page.messages, ["empty|42|unclear"], text);
  }
  const changing = googleResponse("«Алина Бек»\nЕсть");
  changing.answer.ready = true;
  changing.advance(160);
  changing.answer.innerText += " несколько подходящих вариантов.";
  changing.expire();
  assert.deepEqual(changing.messages, ["empty|42|unclear"]);
});

test("Google keeps distinctive spellings and does not treat incidental plurals as ambiguity", () => {
  for (const [first, description] of [
    ["AC/DC", "Австралийская рок-группа."],
    ["Музей Абая", "У музея несколько филиалов в Казахстане."],
    ["Guns N’ Roses", "Американская рок-группа."],
    ["Майя Ли (@maya.li)", "Майя Ли выпустила несколько песен."],
    ["Björk", "Исландская певица."],
  ]) {
    const page = googleResponse("«" + first + "»\n" + description);
    page.answer.ready = true;
    page.settle();
    assert.deepEqual(page.messages, ["answer|42|" + first], first);
  }
});

test("Google rejects a malformed username and does not promote a URL or a path to a name", () => {
  for (const first of ["Майя Ли (@maya..li)", "Майя Ли (@maya.)", "Майя Ли (@.maya)", "https://site.kz", "Maria/Anna", "A/B/C"]) {
    const page = googleResponse("«" + first + "»\nАвтор блога.");
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, ["empty|42|unclear"], first);
  }
});

test("Google preserves an account attached to the confirmed person, never borrowing another account", () => {
  const name = "Эльдана Форайс";
  const full = name + " (@eldana_foureyes)";
  const bio = "На слух «форайс» соответствует псевдониму блогера Эльданы Форайс. " +
    "Посмотреть её ролики можно на канале Eldana FourEyes / Эльдана Форайс на YouTube.";
  for (const [lead, explanation, expected] of [
    [full, bio, full],
    ["«" + name + "» (@eldana_foureyes)", bio, full],
    [name + " @eldana_foureyes", bio, full],
    [name + "\n(@eldana_foureyes)", bio, full],
    [name, full + " — автор канала.", full],
    [full, name + " совместно с Алиной Фокс (@fox).", full],
    [full, name + " (@another.account) — автор канала.", name],
    [name, name + " снимает видео с Алиной Фокс (@fox).", name],
    [name, name + " и Анна-" + name + " (@another).", name],
    [name, name + " — певица. Источник: @someone.", name],
    ["«" + name + "»", "Видео у другой певицы (@another).", name],
    [full, "Видео у другой певицы (@another).", ""],
  ]) {
    const page = googleResponse(lead + "\n" + explanation, { query: "форайс как то так" });
    page.answer.ready = true;
    page.sources.innerText = "Чужой канал (@another)";
    page.sources.querySelector = selector => selector === "a[href]";
    page.expire();
    assert.deepEqual(page.messages, [expected ? "answer|42|" + expected : "empty|42|unclear"], lead + explanation);
  }
  const fromSource = googleResponse("Дильназ Арман (@dil.naz_7)\nПевица.");
  fromSource.answer.ready = true;
  fromSource.sources.innerText = "Дильназ Арман — интервью с редакцией (@editor)";
  fromSource.sources.querySelector = selector => selector === "a[href]";
  fromSource.advance(180);
  assert.deepEqual(fromSource.messages, ["answer|42|Дильназ Арман (@dil.naz_7)"]);
});

test("Google waits for a streaming account even when the name and the toolbar are ready", () => {
  for (const first of ["Эля Котова (@ella_", "«Эля Котова» (@ella_", "«Эля Котова»\n(@ella_"]) {
    const page = googleResponse(first);
    page.answer.ready = true;
    page.advance(1700);
    assert.deepEqual(page.messages, [], first);
    page.answer.innerText += "k)\nЭля Котова — автор блога.";
    page.advance(180);
    assert.deepEqual(page.messages, ["answer|42|Эля Котова (@ella_k)"], first);
  }
  const page = googleResponse("Эля Котова");
  const bio = { ...page.answer, tagName: "P", innerText: "Эля Котова — автор блога." };
  page.answer.nextElementSibling = { ...bio, innerText: "(@ella_k)", nextElementSibling: bio };
  page.answer.ready = true;
  page.settle();
  assert.deepEqual(page.messages, ["answer|42|Эля Котова (@ella_k)"]);
});

test("Google matches a public account across scripts without copying the source badge or alias", () => {
  const person = "Эльдана Эльмурза (@eldana_foureyes)";
  const badge = "Instagram · eldana_foureyes";
  const bio = "Блогер и автор контента из Казахстана, известная также под псевдонимом Эльдана Форайс " +
    "(FourEyes). Найти её можно на странице Eldana Elmurza в Instagram.";
  const card = "Eldana Elmurza (@eldana_foureyes) • Instagram photos and videos";
  for (const [lead, source] of [
    [person, card],
    [person, badge],
    [person + " " + badge, ""],
    [person + badge + " +3", ""],
    [person + "\n" + badge, ""],
    ["«" + person + "» " + badge, card],
  ]) {
    const page = googleResponse(lead + "\n" + bio, { query: "форайс блогерша" });
    page.answer.ready = true;
    page.sources.innerText = source;
    page.sources.querySelector = selector => selector === "a[href]" && !!source;
    page.advance(180);
    assert.deepEqual(page.messages, ["answer:instagram|42|" + person], lead);
    page.expire();
    assert.equal(page.messages.length, 1);
  }
});

test("Google only uses exact account matches as independent evidence for a proposed name", () => {
  const lead = "Айша Нур (@aisha.kz)";
  const title = "Aisha Nur (@AISHA.KZ) • Instagram";
  for (const [source, kind, accept] of [
    [title, "card", true],
    ["Aisha Nur (@aisha.kz2)", "card", false],
    ["Aisha Nur (@aisha.kz.news)", "card", false],
    ["Aisha Nur (@aisha_kz)", "card", false],
    ["Фото у @aisha.kz в сторис", "card", false],
    [title, "ad", false],
    [title, "hidden", false],
    [title, "plain", false],
  ]) {
    const page = googleResponse(lead + "\nВедущая из Алматы.");
    page.answer.ready = true;
    page.advance(1500);
    assert.deepEqual(page.messages, []);
    page.sources.innerText = source;
    page.sources.querySelector = selector => selector === "a[href]" && kind !== "plain";
    page.sources.getClientRects = () => kind === "hidden" ? [] : [{}];
    page.sources.matches = selector => kind === "ad" && selector.includes("[data-ad-slot]");
    page.expire();
    assert.deepEqual(page.messages, [accept ? "answer:instagram|42|" + lead : "empty|42|unclear"], source);
  }
  for (const text of [
    lead + "\nInstagram · aisha.kz\nЗапрос неоднозначен, есть несколько вариантов.",
    lead + " Instagram · aisha.kz2\nВедущая из Алматы.",
    lead + " или Асия Нур (@asiya)\nInstagram · aisha.kz",
    "Айша Нур\nInstagram · aisha.kz\nВедущая из Алматы.",
  ]) {
    const page = googleResponse(text);
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, ["empty|42|unclear"], text);
  }
});

test("Google validates an exact public profile outside the response even when its badge has only a site name", () => {
  const who = "Алия Саид (@alya.s)";
  for (const [url, kind, site] of [
    ["https://www.instagram.com/alya.s/?hl=en", "", "instagram"],
    ["https://m.youtube.com/@Alya.S", "", "youtube"],
    ["https://www.tiktok.com/@alya.s", "", "tiktok"],
    ["https://www.instagram.com/alya.s/reels/", "", false],
    ["https://www.instagram.com/alya.s/", "ad", false],
    ["https://www.instagram.com/alya.s/", "hidden", false],
    ["https://instagram.com.invalid.example/alya.s/", "", false],
    ["https://www.instagram.com/alya.s_", "", false],
    ["https://www.instagram.com/p/123?user=alya.s", "", false],
  ]) {
    const page = googleResponse(who + " Instagram\nПоэтесса.", { links: [["Alya Said", url, kind]] });
    page.answer.ready = true;
    page.answer.querySelectorAll = () => [{ ...page.button, innerText: "Instagram" }];
    page.expire();
    assert.deepEqual(page.messages, [site ? "answer:" + site + "|42|" + who : "empty|42|unclear"], url);
  }
});

test("Google supplies only an unambiguous network for the exact handle, independent of the copied label", () => {
  const lead = "Алия Саид (@alya_s)";
  for (const [line, links, expected] of [
    ["Instagram: @alya_s", [], "answer:instagram"],
    ["YouTube · alya_s", [], "answer:youtube"],
    ["Twitter @alya_s", [], "answer:x"],
    ["Telegram: @another", [], "answer"],
    ["Блогер в Instagram и TikTok.", [], "answer"],
    ["Ведущая.", [["Профиль", "https://t.me/alya_s"]], "answer:telegram"],
    ["Ведущая.", [["Страница", "https://vk.com/alya_s"]], "answer:vk"],
    ["Ведущая.", [["Ведущая", "https://x.com/alya_s/status/123"]], "answer"],
    ["Instagram: @alya_s", [["Видео", "https://www.youtube.com/@alya_s"]], "answer:conflict"],
    ["Ведущая.", [["Профиль", "https://instagram.com.invalid/alya_s"], ["Другой", "https://t.me/alya_s", "hidden"]], "answer"],
  ]) {
    const page = googleResponse("«Алия Саид [@alya_s]»\n" + line, { links });
    page.answer.ready = true;
    page.expire();
    assert.deepEqual(page.messages, [expected + "|42|" + lead], line);
  }
});

test("Google never joins unrelated names, ordinary words, partial surnames or hidden paragraphs", () => {
  for (const context of [
    "Михаил и Пришвин — разные люди.", "Михаил встретил Пришвина.", "Михаил был там. Пришвин тоже.",
    "Михаил Михайлович Пришвинский", "Михаил Михайлович Пришвин-Иванов", "Пришвин, Михаилович",
    "Михаил Петрович Сидоров, Александр Пришвин", "Михаил Пётр Пришвин",
    "Среди них Иван Пришвин, Михаил Булгаков и другие.", "Пришвин, Михаил Булгаков и другие авторы.",
    "Михаил Михайлович Пришвин или Михаил Сергеевич Пришвин — два возможных ответа.",
  ]) {
    const page = googleResponse("Михаил Пришвин\n" + context, { query: "пришвин" });
    page.answer.ready = true;
    page.advance(3200);
    assert.deepEqual(page.messages, ["empty|42|unclear"], context);
  }
  const hidden = googleResponse("Михаил Пришвин");
  hidden.answer.nextElementSibling = { ...hidden.answer, tagName: "P", innerText: "Михаил Михайлович Пришвин", getClientRects: () => [] };
  hidden.answer.ready = true;
  hidden.advance(3200);
  assert.deepEqual(hidden.messages, ["empty|42|unclear"]);
});

test("Google can confirm an unquoted first line with the visible sources, without copying from them", () => {
  for (const [first, citation, kind, expected] of [
    ["Mazza Fest", "Фестиваль Mazza Fest — Афиша Ташкента\nMazza Fest 2026", "card", "Mazza Fest"],
    ["Mazza Fest", "Mazza Festival 2026", "card", ""],
    ["Михаил Пришвин", "Пришвин, Михаил Булгаков и другие", "card", ""],
    ["Михаил Пришвин", "Михаил\nПришвин", "card", ""],
    ["Mazza Fest", "Mazza Fest", "hidden", ""],
    ["Mazza Fest", "Mazza Fest", "ad", ""],
    ["Mazza Fest", "Mazza Fest", "label", ""],
    ["Что сделал", "Что сделал Азамат Макулбеков", "card", ""],
  ]) {
    const page = googleResponse(first + "\nЭто фестиваль еды и музыки в Узбекистане.");
    page.sources.innerText = citation;
    page.sources.querySelector = s => s === "a[href]" && kind !== "label";
    page.sources.getClientRects = () => kind === "hidden" ? [] : [{}];
    page.sources.matches = s => kind === "ad" && s.includes("[data-ad-slot]");
    page.answer.ready = true;
    page.advance(expected ? 180 : 3200);
    assert.deepEqual(page.messages, [expected ? "answer|42|" + expected : "empty|42|unclear"], citation);
  }
});

test("Google supports a hidden placeholder, a plain paragraph and a changed heading with a copy toolbar", () => {
  for (const variant of ["placeholder", "paragraph", "toolbar", "highlighted toolbar"]) {
    const { answer, heading, headings, button, settle, messages } = googleResponse("«Мирза Нуров»\nАвтор блога.");
    if (variant === "placeholder") {
      headings.unshift({ ...heading, parentElement: { children: [{ ...answer, innerText: "«Скрыто»", getClientRects: () => [] }] } });
    } else if (variant === "paragraph") {
      heading.textContent = "Обзор от ИИ";
      answer.tagName = "P";
    } else {
      heading.textContent = "Новая разметка Google";
      button.parentElement = answer;
      if (variant === "highlighted toolbar") {
        answer.innerText = "[Начало выделения]\n«Мирза Нуров»\n[Конец выделения]\nАвтор блога.";
      }
    }
    answer.ready = true;
    settle();
    assert.deepEqual(messages, ["answer|42|Мирза Нуров"], variant);
  }
});

test("Google finds answers after a wrapped heading, status or accessible label across localized layouts", () => {
  for (const label of ["Ответ в режиме ИИ", "Ответ от ИИ", "AI Mode answer", "ЖИ режиміндегі жауап"]) {
    const page = googleResponse("«Лисаковск»\nЛисаковск — город в Казахстане.", { label: "" });
    const panel = page.heading.parentElement;
    const header = { parentElement: panel, children: [page.heading] };
    page.heading.parentElement = header;
    page.heading.getAttribute = name => name === "aria-label" ? label : null;
    const status = { ...page.answer, innerText: "Поиск информации",
      closest: selector => selector.includes("[role=status]") ? status : null };
    panel.children = [{ ...page.answer, innerText: "«Старый ответ»" }, header, status, page.answer];
    page.button.getAttribute = name => name === "title" ? "Копировать ответ" : null;
    page.answer.ready = true;
    page.advance(180);
    assert.deepEqual(page.messages, ["answer|42|Лисаковск"], label);
  }
});

test("Google only splits a collapsed quote and definition when both name the same subject", () => {
  for (const [text, expected] of [
    ["«Лисаковск» Лисаковск — город в Казахстане.", "answer|42|Лисаковск"],
    ["“Алматы”. Алматы — город в Казахстане.", "answer|42|Алматы"],
    ["«Лисаковск» Лисаковский — другой вариант.", "empty|42|unclear"],
    ["«Лисаковск» Рудный — город в Казахстане.", "empty|42|unclear"],
    ["«Лисаковск» Лисаковск — это не Лисаковск, а другой город.", "empty|42|unclear"],
  ]) {
    const page = googleResponse(text);
    page.answer.ready = true;
    page.advance(3200);
    assert.deepEqual(page.messages, [expected], text);
  }
});

test("Google stays with the newest answer until it is ready, including after a slow load", () => {
  const page = googleResponse("");
  const old = googleResponse("«Другой город»\nДругой город — предыдущий результат.");
  old.answer.ready = true;
  page.headings.unshift(old.heading);
  page.advance(18000);
  assert.deepEqual(page.messages, []);
  page.answer.innerText = "«Лисаковск»\nЛисаковск — город в Казахстане.";
  page.answer.ready = true;
  page.advance(180);
  assert.deepEqual(page.messages, ["answer|42|Лисаковск"]);
  page.expire();
  assert.equal(page.messages.length, 1);
});

test("Google can use an unlabelled live answer only for one isolated repeated definition", () => {
  const text = "«Лисаковск»\nЛисаковск — город в Казахстане.";
  for (const variant of ["complete", "unrelated", "ambiguous", "link", "several", "status", "ordinary"]) {
    const page = googleResponse(text, { label: "Другой язык", direct: variant !== "ordinary" });
    const lookup = page.document.querySelectorAll;
    page.document.querySelectorAll = selector => selector.includes("[aria-live=polite]")
      ? (variant === "several" ? [page.answer, { ...page.answer }] : [page.answer]) : lookup(selector);
    page.answer.querySelector = selector => variant === "link" && selector.includes("a,") ? {} : null;
    if (variant === "unrelated") page.answer.innerText = "«Лисаковск»\nРудный — город в Казахстане.";
    if (variant === "ambiguous") page.answer.innerText += "\nИли «Рудный»? Нужно уточнение.";
    if (variant === "status") page.answer.closest = selector => selector.includes("[role=status]") ? {} : null;
    page.advance(1500);
    assert.deepEqual(page.messages, [], variant);
    page.expire();
    if (variant === "complete") assert.deepEqual(page.messages, ["answer|42|Лисаковск"]);
    else assert.ok(page.messages.length === 1 && page.messages[0].startsWith("empty|42|"), variant);
  }
});

test("Google ignores the folded instruction when checking a spelling against the original query", () => {
  const query = "периферический";
  const page = googleResponse("«периферический»", { query, urlQuery: query + " Приведи слово в кавычках." });
  page.settle();
  assert.deepEqual(page.messages, ["answer|42|периферический"]);
});

test("Google recognizes the response copy action without accepting a code sample or a generic page button", () => {
  for (const [title, code, expected] of [
    ["Скопировать ответ", false, true], ["Copy response", false, true], ["Жауапты көшіру", false, true],
    ["Copy", false, false], ["Скопировать ответ", true, false],
  ]) {
    const page = googleResponse("«Лисаковск»\nЛисаковск — город в Казахстане.", { label: "Новая разметка" });
    page.answer.ready = true;
    page.button.getAttribute = name => name === "title" ? title : null;
    page.button.parentElement = page.answer;
    page.button.closest = selector => code && selector.includes("pre") ? {} : null;
    page.expire();
    assert.deepEqual(page.messages, [expected ? "answer|42|Лисаковск" : "empty|42|missing"], title);
  }
});

test("Google never reads an ad, hidden text or a busy region through the copy toolbar", () => {
  for (const kind of ["ad", "busy", "hidden", "nested busy", "linked source", "linked toolbar"]) {
    const page = googleResponse("«Неверное имя»\nПока загружается.");
    page.answer.ready = true;
    page.button.parentElement = page.answer;
    const selector = kind === "ad" ? "[data-text-ad]" : "[aria-busy=true]";
    page.answer.closest = s => ["ad", "busy"].includes(kind) && s.includes(selector) ? page.answer : null;
    if (kind === "linked toolbar") page.heading.textContent = "Новая разметка";
    page.answer.querySelector = s => {
      if (kind === "nested busy" && s.includes("[aria-busy=true]")) return {};
      if (kind.startsWith("linked") && s.includes("a[href]")) return { innerText: page.answer.innerText };
      return null;
    };
    page.answer.checkVisibility = () => kind !== "hidden";
    page.advance(1600);
    assert.deepEqual(page.messages, [], kind);
    page.answer.closest = () => null;
    page.answer.querySelector = () => null;
    page.answer.checkVisibility = () => true;
    page.answer.innerText = "«Верное имя»\nПояснение.";
    page.settle();
    assert.deepEqual(page.messages, ["answer|42|Верное имя"], kind);
  }
});

test("Google cancels observation on page exit and refuses an unexpected redirect or missing answer", () => {
  const page = googleResponse("");
  page.window.dispatch("pagehide", {});
  page.answer.innerText = "«Mazza Fest»\nОтвет";
  page.settle();
  page.expire();
  assert.deepEqual(page.messages, []);
  for (const options of [{ ai: false }, { label: "Результаты поиска" }]) {
    const missing = googleResponse("«Apple»\nApple", options);
    missing.expire();
    assert.deepEqual(missing.messages, ["empty|42|missing"]);
  }
});

const mixedOverview = "Запрос «Азамат Медеу» чаще всего связан с рекордом силача Азамата Макулбекова " +
  "на высокогорном катке «Медеу» или с новостями вокруг реконструкции комплекса. " +
  "1. Азамат Макулбеков — рекорд на лестнице «Медеу» • Что сделал: поднял 100 кг.";

test("Google reports its explicit refusal promptly, even with plausible names and links below it", () => {
  for (const text of [
    "«?»\nЗапрос «азамат медеу» звучит двусмысленно. 1. Азамат Макулбеков",
    "?\n\nЕсть несколько блогеров с таким именем.",
  ]) {
    const page = googleResponse(text);
    page.sources.innerText = "Mazza Fest 2026";
    page.sources.querySelector = selector => selector === "a[href]";
    page.answer.ready = true;
    page.advance(180);
    assert.deepEqual(page.messages, ["empty|42|ambiguous"]);
    page.expire();
    assert.equal(page.messages.length, 1);
  }
});

test("Google refuses ambiguous names, incidental text, captions, invalid handles and unconfirmed bare lines", () => {
  for (const text of [
    mixedOverview, "Что сделал:\nПоднял 100 кг за 34 минуты.", "«Что сделал»\nЭто подпись.",
    "«Азамат Медеу» или «Азамат Макулбеков»", "«Лея Тавар или Нина Вилле»", "«ответ»", "Ad\nЭто Adidas.",
    "«Маза»\n\n«Mazza Fest»", "«Иван Петров»\nили Иван Сидоров",
    "Главное достижение: Популярный Блогер.", "По запросу «Медет Жанатулы» нет подтверждения.",
    "Нет однозначного ответа. В качестве примера — Париж.", "Место действия: Туркестанская область.",
    "Речь может идти о певице Лея Тавар или о Нине Вилле.", "Что известно: есть 12 вариантов.",
    "Результаты поиска: поиск продолжается.", "Instagram. Другие профили.", "Подробнее о нём можно прочитать в интернете.",
    "В фильме снималось несколько актёров, например Иван Иванов.", "«https://example.com»", "«100 кг»", "Adidas\nНет доказательств.",
    "«Медет Жанатулы (@lifeof»", "«Имя Фамилия (@bad/handle)»", "«Имя Фамилия (@user)» — один из вариантов.",
    "«Имя Фамилия»",
    "«Иван Петров»\u0000", "«Иван Петров|заголовок»", "«Неизвестно»", "«Нет ответа»",
  ]) {
    const { answer, settle, expire, messages } = googleResponse(text);
    answer.ready = true;
    settle();
    expire();
    assert.deepEqual(messages, ["empty|42|unclear"], text);
  }
});

test("ordinary Google requires an organic title corroborating the overview lead", () => {
  const title = ["Mazza Fest 2026 — концерт · проект ProLight", "https://prolight.uz/mazza"];
  const wrapped = [title[0], "https://www.google.com/goto?url=first"];
  const video = ["Mazza Fest 2026 — День 1!", "https://www.google.com/goto?url=second"];
  const overview = "Mazza Fest (Mazza Food & Music Fest) — это гастрономический и музыкальный фестиваль.";
  const highlighted = "Mazza Fest (полное название — Mazza Food & Music Fest) — \n[Начало выделения]\nкрупный фестиваль в Ташкенте";
  for (const [text, links, expected] of [
    [overview, [title], "answer|42|Mazza Fest"],
    ["Малика Рой (@malika.roy) — блогер.", [["Малика Рой — интервью", "https://example.org/interview"]],
      "answer|42|Малика Рой (@malika.roy)"],
    ["Малика Рой (@malika.roy) — блогер.", [], ""],
    [overview, [wrapped, video], "answer|42|Mazza Fest"],
    ["Семей — Алматы — маршрут поезда.", [["Семей — Алматы — билеты", "https://example.org/rail"]], "answer|42|Семей — Алматы"],
    ["Семей — Алматы — маршрут поезда.", [["Семей — город", "https://example.org/city"]], ""],
    [highlighted, [wrapped, video], "answer|42|Mazza Fest"],
    ["[Начало выделения]\nMazza Fest\n[Конец выделения]\n— фестиваль.", [title], "answer|42|Mazza Fest"],
    [overview, [wrapped], ""],
    [overview, [wrapped, [wrapped[0], video[1]]], ""],
    [overview, [wrapped, [video[0], "https://www.google.com/search?q=mazza"]], ""],
    [overview, [], ""],
    [overview, [[...title, "ad"]], ""],
    [overview, [["Mazza Festival — другое мероприятие", title[1]]], ""],
    [mixedOverview, [["Что сделал — обзор", title[1]]], ""],
  ]) {
    const page = googleResponse(text, { query: "маза фест узбекистан", direct: false, links });
    page.answer.ready = true;
    page.settle();
    assert.deepEqual(page.messages, [expected || "empty|42|unclear"]);
  }
});

test("ordinary Google only uses consistent dictionary headwords for an explicit spelling question", () => {
  const wiki = ["инжиниринг — Викисловарь", "https://ru.wiktionary.org/wiki/инжиниринг"];
  const spelling = ["инжиниринг — Орфографический словарь", "https://gufo.me/dict/orthography"];
  const query = "как пишется инжинеринг";
  for (const [input, links, expected] of [
    [query, [wiki, spelling], "инжиниринг"],
    ["инжениринг как правильно пишется?", [spelling, wiki], "инжиниринг"],
    [query, [wiki, [spelling[0], "https://wiktionary.org/another"]], ""],
    [query, [wiki, [spelling[0], spelling[1], "ad"]], ""],
    [query, [wiki, [spelling[0], "https://www.google.com/url?other"]], ""],
    [query, [wiki, ["инжиниринг — реальные примеры", spelling[1]]], ""],
    [query, [wiki, spelling, ["«инжинеринг» в словарях", "https://example.org/term"]], ""],
    ["как пишется абракадабра", [wiki, spelling], ""],
    ["инжинеринг", [wiki, spelling], ""],
    ["как пишется а или б", [wiki, spelling], ""],
  ]) {
    const page = googleResponse("", { direct: false, links, query: input, label: "Результаты поиска" });
    page.expire();
    assert.deepEqual(page.messages, [expected ? "answer|42|" + expected : "empty|42|missing"], input);
  }
  const unclear = googleResponse("Есть два варианта написания.", { direct: false, links: [wiki, spelling], query });
  unclear.answer.ready = true;
  unclear.expire();
  assert.deepEqual(unclear.messages, ["empty|42|unclear"]);
  const overview = googleResponse("«инжиниринг» — термин.", { direct: false, links: [wiki], query });
  overview.answer.ready = true;
  overview.settle();
  assert.deepEqual(overview.messages, ["answer|42|инжиниринг"]);
});

test("Google requires exact profile, address and independent confirmation for a fallback", () => {
  const instagram = ["Азамат Медеу (@azamatmedeu) • Instagram", "https://www.instagram.com/azamatmedeu/"];
  const other = ["Азамат Медеу (azamatakinjan0108) - Profile", "https://www.pinterest.com/azamatakinjan0108/"];
  const correct = "profile|42|Азамат Медеу (@azamatmedeu)";
  for (const [links, expected] of [
    [[instagram, other], correct],
    [[instagram], ""],
    [[instagram, [other[0], "https://m.instagram.com/azamatmedeu/"]], ""],
    [[instagram, [other[0], "https://help.instagram.com/azamatmedeu/"]], ""],
    [[instagram, [other[0], "https://www.google.com/goto?url=second"]], ""],
    [[[instagram[0], "https://www.instagram.com/p/123/"], other], ""],
    [[[instagram[0], "https://www.instagram.com/anothername/"], other], ""],
    [[[instagram[0], "https://instagram.com.example.net/azamatmedeu/"], other], ""],
    [[instagram, ["Азамат Макулбеков — новости", other[1]]], ""],
    [[instagram, [other[0], other[1], "ad"]], ""],
    [[instagram, [other[0], other[1], "hidden"]], ""],
    [[instagram, other, ["Азамат Медеу (@azamat.other)", "https://instagram.com/azamat.other/"]], ""],
  ]) {
    const opts = { direct: false, links, query: "азамат медеу" };
    const page = googleResponse("", { ...opts, label: "Результаты поиска" });
    page.expire();
    assert.deepEqual(page.messages, [expected || "empty|42|missing"], JSON.stringify(links));
    if (expected) {
      const ambiguous = googleResponse(mixedOverview, opts);
      ambiguous.answer.ready = true;
      ambiguous.settle();
      assert.deepEqual(ambiguous.messages, ["empty|42|unclear"]);
      const pending = googleResponse("Подготовка ответа", opts);
      pending.answer.getAttribute = name => name === "aria-busy" ? "true" : null;
      pending.expire();
      assert.deepEqual(pending.messages, ["empty|42|missing"]);
    }
  }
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
