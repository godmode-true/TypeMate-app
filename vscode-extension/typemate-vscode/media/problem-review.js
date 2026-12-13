(() => {
  const vscode = acquireVsCodeApi();
  const find = (selector) => document.querySelector(selector);
  const list = find("ol");
  const main = find("main");
  const all = find("#all");
  const apply = find("#apply");
  const status = find("#message");
  const state = vscode.getState();
  const checked = new Set(state?.checked);
  const choices = new Map(state?.choices);
  let model;
  let busy = false;

  function element(tag, text, className) {
    const node = document.createElement(tag);
    if (text) node.textContent = text;
    if (className) node.className = className;
    return node;
  }

  function button(text, run, className, title) {
    const node = element("button", text, className);
    node.onclick = run;
    if (title) node.title = title;
    return node;
  }

  function send(action, ids, extra) {
    if (busy) return;
    busy = true;
    document.body.setAttribute("aria-busy", "true");
    vscode.postMessage({ action, ids, choices: Object.fromEntries(choices), revision: model.revision, ...extra });
  }

  function updateChecks() {
    const boxes = list.querySelectorAll('input[type="checkbox"]:enabled');
    for (const box of boxes) {
      box.checked = checked.has(Number(box.value));
      box.closest("li").classList.toggle("checked", box.checked);
    }
    const count = checked.size;
    all.checked = count > 0 && count === boxes.length;
    all.indeterminate = count > 0 && !all.checked;
    all.disabled = !boxes.length;
    find("#choiceLabel").textContent = boxes.length === model.rows.length
      ? "Выбрать все" : `Выбрать доступные (${boxes.length} из ${model.rows.length})`;
    apply.disabled = !count;
    apply.textContent = all.checked && count === model.rows.length
      ? `Применить все (${count})` : "Применить выбранные" + (count ? ` (${count})` : "");
    vscode.setState({ version: model.version, checked: [...checked], choices: [...choices], scroll: main.scrollTop });
  }

  function editRow(row, actions, trigger) {
    const area = element("div", "", "edit");
    const input = element("input");
    input.type = "text";
    input.value = row.custom;
    input.placeholder = row.customLabel;
    input.setAttribute("aria-label", `${row.customLabel}, строка ${row.line}`);
    const save = button("Применить", () => send("custom", [row.id], { text: input.value }), "primary");
    const others = document.querySelectorAll("button:enabled, input:enabled, select:enabled");
    const cancel = () => {
      area.remove();
      actions.hidden = false;
      for (const item of others) item.disabled = false;
      trigger.focus();
    };
    save.disabled = true;
    input.oninput = () => { save.disabled = !input.value.trim() || input.value === row.custom; };
    input.onkeydown = (event) => {
      if (event.isComposing) return;
      if (event.key === "Escape") cancel();
      if (event.key === "Enter" && !save.disabled) save.click();
    };
    for (const item of others) item.disabled = true;
    actions.hidden = true;
    area.append(input, save, button("Отмена", cancel));
    actions.after(area);
    input.focus();
    input.select();
  }

  function showDiff(diff, row, fix) {
    diff.replaceChildren();
    if (!fix) {
      diff.textContent = row.changed ? "Фрагмент изменён" : row.fragment || "Нет подписи";
      return;
    }
    if (fix.original) diff.append(element("del", fix.original.trim() || "Пробел"), "  →  ");
    else diff.append("Добавить ");
    diff.append(element("ins", fix.replacement || "Удалить"));
  }

  function makeRow(row) {
    const item = element("li");
    const heading = element("div", "", "change");
    const label = element("label");
    const diff = element("span", "", "diff");
    const editable = !row.changed && !model.active;
    const action = (name) => () => send(name, [row.id]);
    const actions = element("div", "", "actions");
    const accept = button("Принять", action("apply"), "secondary");
    if (editable && row.choices.length) {
      const box = element("input");
      box.type = "checkbox";
      box.value = row.id;
      const choose = (fix) => {
        box.disabled = accept.disabled = !fix;
        const operation = !fix ? "Сначала выберите исправление" : !fix.original ? `Добавить «${fix.replacement}»` :
          fix.replacement ? `Заменить «${fix.original}» на «${fix.replacement}»` : `Удалить «${fix.original}»`;
        box.setAttribute("aria-label", `${operation}, строка ${row.line}`);
        showDiff(diff, row, fix);
      };
      box.onchange = () => {
        if (box.checked) checked.add(row.id);
        else checked.delete(row.id);
        updateChecks();
      };
      label.append(box);
      if (!row.automatic) {
        const select = element("select");
        select.setAttribute("aria-label", `Замена для «${row.fragment}», строка ${row.line}`);
        select.add(new Option("Выберите исправление…", ""));
        row.choices.forEach((fix, index) => select.add(new Option(fix.replacement || "Удалить", String(index))));
        select.value = String(choices.get(row.id) ?? "");
        select.onchange = () => {
          const index = select.value === "" ? undefined : Number(select.value);
          if (index === undefined) {
            choices.delete(row.id);
            checked.delete(row.id);
          } else {
            choices.set(row.id, index);
            checked.add(row.id);
          }
          choose(row.choices[index]);
          updateChecks();
        };
        actions.append(select);
      }
      choose(row.choices[row.automatic ? 0 : choices.get(row.id)]);
      actions.append(accept);
    } else {
      showDiff(diff, row);
    }
    label.append(diff);
    const locate = button(`Строка ${row.line} ↗`, action("locate"), "link", "Перейти к фрагменту в тексте");
    locate.disabled = Boolean(model.active);
    heading.append(label, element("small", row.title), locate);
    const context = element("p");
    context.append(row.before, element("mark", row.fragment || "…"), row.after);
    item.append(heading, context);
    if (editable) {
      if (typeof row.custom === "string") {
        const custom = button(row.customLabel, () => editRow(row, actions, custom));
        actions.append(custom);
      }
      actions.append(button("Пропустить в файле", action("skip"), "", "Скрыть такие же замечания в этом файле"));
      row.dictionaries.forEach(({ label, title }, index) => {
        actions.append(button(label, () => send("dictionary", [row.id], { index }), "", title));
      });
      item.append(actions);
    }
    return item;
  }

  all.onchange = () => {
    checked.clear();
    if (all.checked) {
      for (const box of list.querySelectorAll('input[type="checkbox"]:enabled')) checked.add(Number(box.value));
    }
    updateChecks();
  };
  apply.onclick = () => send("apply", [...checked]);
  find("#scan").onclick = () => send(model.sage ? "scan" : "refresh");
  find("#switch").onclick = () => send("switch");
  find("#back").onclick = () => send("return");
  find("#restore").onclick = () => send("restore");

  function explain(data) {
    if (data.message) return data.message;
    if (data.waiting) return "Загружаем словарь орфографии…";
    if (data.active) return "Идёт ИИ-проверка. Список обновится после завершения.";
    if (data.partial) return "Проверка завершилась частично. Можно разобрать готовые замечания или продолжить проверку.";
    if (data.paused) return "Проверка приостановлена. Показаны готовые замечания.";
    if (data.rows.some((row) => row.changed)) return "Изменённые фрагменты не входят в выбор. Проверьте изменения ещё раз.";
    if (data.rows.some((row) => !row.automatic)) return "В общий выбор входят только доступные правки. Сначала выберите вариант для спорных случаев.";
    return data.rows.length ? "Принимайте по одной правке или отметьте несколько." : "";
  }

  window.addEventListener("message", ({ data }) => {
    const last = model || state;
    const oldIndex = [...list.children].indexOf(document.activeElement?.closest("li"));
    const scroll = model ? main.scrollTop : state?.scroll || 0;
    if (data.reset || (!busy && last && last.version !== data.version)) {
      checked.clear();
      choices.clear();
    }
    model = data;
    busy = false;
    document.body.removeAttribute("aria-busy");
    const { rows, title, file, sage, active, error, paused, canRestore } = data;
    const available = new Set();
    for (const row of rows) {
      if (active || row.changed || !row.choices.length) continue;
      available.add(row.id);
      if (!row.automatic && !row.choices[choices.get(row.id)]) checked.delete(row.id);
    }
    for (const id of checked) if (!available.has(id)) checked.delete(id);
    for (const id of choices.keys()) if (!available.has(id)) choices.delete(id);
    find("#title").textContent = title;
    find("#count").textContent = rows.length;
    find("#file").textContent = find("#file").title = file;
    find("#switch").disabled = false;
    find("#switch").textContent = sage ? "Остальные замечания ↗" : "ИИ-замечания ↗";
    find("#select").hidden = !available.size;
    find("#scan").hidden = sage && !data.enabled;
    find("#scan").disabled = Boolean(active);
    find("#scan").textContent = !sage ? "Обновить список" : active ? "Идёт проверка…" : paused || data.partial
      ? "Продолжить проверку" : data.started ? "Проверить изменения" : "Запустить ИИ-проверку";
    find("#restore").hidden = !canRestore;
    find("#restore").disabled = find("#back").disabled = false;
    find("#empty").hidden = rows.length > 0;
    find("#empty strong").textContent = !sage ? data.waiting ? "Проверяем орфографию…" : "Других замечаний нет" :
      !data.enabled ? "ИИ-проверка отключена" : data.checked ? "Открытых ИИ-замечаний нет" :
      data.started ? "Проверка ещё не завершена" : "ИИ-проверка ещё не запускалась";
    find("#empty span").textContent = !sage ? "Здесь отображаются результаты проверки без ИИ." :
      active ? "Ход проверки виден в строке состояния документа." : data.checked ? "Можно вернуться к тексту или проверить изменения." : "";
    apply.hidden = !available.size;
    status.classList.toggle("error", error);
    status.textContent = explain(data);
    list.replaceChildren(...rows.map(makeRow));
    main.scrollTop = scroll;
    updateChecks();
    if (oldIndex >= 0) {
      const next = list.children[Math.min(oldIndex, rows.length - 1)];
      (next?.querySelector("input:enabled, select, button:enabled") || find("#back")).focus({ preventScroll: true });
    }
  });
  vscode.postMessage({ action: "ready" });
})();
