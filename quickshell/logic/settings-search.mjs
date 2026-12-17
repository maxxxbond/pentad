import { orEnglish } from './i18n.mjs';

const normalize = (value) => String(value).normalize('NFKC').toLocaleLowerCase().replace(/[’'ʼ]/g, '');

export function matches(query, text) {
    const haystack = normalize(text);
    return normalize(query).trim().split(/\s+/).every((word) => haystack.includes(word));
}

// Matches the English label and keywords, their translation by `tr` (services.i18n) and the
// catalog's extra keywords. Hits carry the English label; the view translates it.
export function search(pages, query, tr) {
    const trimmed = String(query ?? '').trim();
    if (trimmed === '') return [];
    const t = orEnglish(tr);
    const extra = id => (typeof t.keywords === 'function' ? t.keywords(id) : []);
    const words = (label, args, list) => [label, label === undefined ? '' : t.text(label, args), ...(list ?? []),
        ...(list ?? []).map(word => t.text(word))];
    const results = [];
    for (const page of pages) {
        const pageText = [...words(page.label, page.labelArgs, page.keywords), ...extra('page:' + page.id)];
        for (const section of page.sections ?? []) {
            for (const item of section.items ?? []) {
                const text = [...pageText, ...words(item.label, item.labelArgs, item.keywords), ...extra('item:' + item.key)].join(' ');
                if (matches(trimmed, text)) {
                    const hit = {
                        pageId: page.id,
                        sectionId: section.id,
                        key: item.key,
                        label: item.label
                    };
                    if (item.labelArgs !== undefined) hit.labelArgs = item.labelArgs;
                    if (section.tab !== undefined) hit.tabId = section.tab;
                    results.push(hit);
                }
            }
        }
    }
    return results;
}

// The few hits worth showing outside Settings (the left panel's search): settings whose own name or
// keywords match come first, then those found only through their page or section, in catalog order.
export function bestHits(pages, query, tr, limit = 4) {
    const t = orEnglish(tr);
    const items = new Map();
    for (const page of pages)
        for (const section of page.sections ?? [])
            for (const item of section.items ?? []) items.set(item.key, item);
    const own = hit => {
        const item = items.get(hit.key);
        if (!item) return 1;
        const words = [item.label, t.text(item.label, item.labelArgs), ...(item.keywords ?? []),
            ...(item.keywords ?? []).map(word => t.text(word)),
            ...(typeof t.keywords === 'function' ? t.keywords('item:' + item.key) : [])];
        return matches(String(query ?? ''), words.join(' ')) ? 0 : 1;
    };
    return search(pages, query, tr)
        .map((hit, index) => ({ hit, index, rank: own(hit) }))
        .sort((a, b) => a.rank - b.rank || a.index - b.index)
        .slice(0, limit)
        .map(entry => entry.hit);
}
