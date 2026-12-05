class HotstringBrandSuggestions {
    static PostDictionary(dialog) {
        if !IsObject(dialog)
            return

        static dictionary := ""
        if (dictionary = "")
            try dictionary := FileRead(AppPaths.HotstringBrandNamesPath(), "UTF-8")

        if (dictionary != "") {
            try {
                dialog.PostWebMessageAsJson(dictionary)
                return
            }
        }
        try dialog.PostWebMessageAsJson('{"type":"hotstring-brand-names","entries":[]}')
    }

    static Script() {
        return "
        (
        function hotstringBrandKey(value) {
            return value.normalize('NFKD')
                .replace(/(\p{Script=Latin})\p{M}+/gu, '$1')
                .normalize('NFC')
                .toLowerCase()
                .replace(/ё/g, 'е')
                .replace(/[^\p{L}\p{N}\p{M}]/gu, '');
        }

        function readHotstringBrandQuery(value) {
            const text = value.trim();
            const closing = { '«': '»', '"': '"', '“': '”', '„': '“' }[text[0]] || '';
            const opening = closing ? text[0] : '';
            const hasClosing = closing && text.length > 1 && text.endsWith(closing);
            const term = text.slice(opening.length, hasClosing ? -1 : undefined).trim();
            if (term.length > 90 || !/^[\p{L}\p{N}]/u.test(term) || /[«»"„“”?;]/u.test(term))
                return null;
            const key = hotstringBrandKey(term);
            return key.length >= 2 ? { key, term, opening, closing, hasClosing } : null;
        }

        function indexHotstringBrandNames(entries) {
            const index = [];
            entries.forEach(function (entry) {
                if (!Array.isArray(entry) || !Number.isInteger(entry[0]) || !Array.isArray(entry[1]))
                    return;
                const [priority, names, aliases] = entry;
                const primary = names[0];
                if (typeof primary !== 'string' || !primary)
                    return;
                function add(value, name, isAlias) {
                    if (typeof value !== 'string') return;
                    const key = hotstringBrandKey(value);
                    if (key.length >= 2) index.push({ key, name, priority, isAlias });
                }
                names.forEach(function (name) { add(name, name, false); });
                if (Array.isArray(aliases)) aliases.forEach(function (alias) { add(alias, primary, true); });
            });
            return index.sort(function (left, right) {
                return left.key < right.key ? -1 : left.key > right.key ? 1 : 0;
            });
        }

        function findHotstringBrandCompletion(index, query) {
            let start = 0;
            let end = index.length;
            while (start < end) {
                const middle = Math.floor((start + end) / 2);
                if (index[middle].key < query.key) start = middle + 1;
                else end = middle;
            }
            let best = '';
            let bestScore = Infinity;
            for (let position = start; position < index.length; position += 1) {
                const entry = index[position];
                if (!entry.key.startsWith(query.key)) break;
                if (entry.priority >= 30 && query.key.length < 3 && entry.key !== query.key) continue;
                if (!entry.isAlias && entry.name === query.term && (!query.opening || query.hasClosing))
                    return '';
                const score = (entry.key === query.key && !entry.isAlias ? -50 : 0)
                    + entry.priority + (entry.isAlias ? 2 : 0);
                if (score < bestScore || (score === bestScore && (entry.name.length < best.length ||
                    (entry.name.length === best.length && entry.name.localeCompare(best, 'ru') < 0)))) {
                    best = entry.name;
                    bestScore = score;
                }
            }
            return best ? query.opening + best + query.closing : '';
        }

        function createHotstringBrandSource(request, onReady) {
            let index = null;
            let requested = false;
            if (window.chrome && chrome.webview) {
                chrome.webview.addEventListener('message', function (event) {
                    const data = event.data;
                    if (!data || data.type !== 'hotstring-brand-names' || !Array.isArray(data.entries)) return;
                    index = indexHotstringBrandNames(data.entries);
                    onReady();
                });
            }
            return function (value) {
                const query = readHotstringBrandQuery(value);
                if (!query) return '';
                if (index) return findHotstringBrandCompletion(index, query);
                if (!requested && window.chrome && chrome.webview) {
                    requested = true;
                    chrome.webview.postMessage(request);
                }
                return '';
            };
        }
        )"
    }
}
