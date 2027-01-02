import { english, orEnglish } from './i18n.mjs';

const normalize = (value) => String(value).normalize('NFKC').toLocaleLowerCase().replace(/[’'ʼ]/g, '');
const normalizePhrase = value => normalize(value).trim().replace(/\s+/g, ' ');
const queryWords = query => normalizePhrase(query).split(' ');
// Spotlight uses the same normalization and query tokenization as Settings.
export { normalize as normalizeSearchText, queryWords as searchTerms };
const matchesWords = (words, haystack) => words.every(word => haystack.includes(word));

export function matches(query, text) {
    return matchesWords(queryWords(query), normalize(text));
}

const extraWords = (t, id) => typeof t.keywords === 'function' ? t.keywords(id) : [];
const labelForms = (entry, t) => entry?.label === undefined ? [] :
    [english.text(entry.label, entry.labelArgs), t.text(entry.label, entry.labelArgs)];
const keywordForms = (entry, t) => {
    const words = entry?.keywords ?? [];
    return words.concat(words.map(word => t.text(word)));
};
const searchText = words => normalizePhrase(words.join(' '));
// The assistant searches natural phrases, but uses the same catalog forms as Settings.
export { labelForms, keywordForms, extraWords };

const isBarVisibility = hit => hit.pageId === 'bar' && hit.key.startsWith('show-');

export function resultLabel(hit, text) {
    const name = text(hit.label, hit.labelArgs);
    return isBarVisibility(hit) ? text('Show {name} on bar', { name }) : name;
}

function hitFor(page, section, item) {
    const hit = { pageId: page.id, sectionId: section.id, key: item.key, label: item.label };
    if (item.labelArgs !== undefined) hit.labelArgs = item.labelArgs;
    if (section.tab !== undefined) hit.tabId = section.tab;
    return hit;
}

// A search view owns this disposable index while it has a query. Labels and keywords are indexed
// in English and in the active language, with the catalog's extra keywords for pages and items.
export function compileSearch(pages, tr) {
    const t = orEnglish(tr);
    const translate = (label, args) => t.text(label, args);
    const entries = [];
    for (const page of pages) {
        const pageLabels = labelForms(page, t).map(normalizePhrase);
        const pageText = searchText([...labelForms(page, t), ...keywordForms(page, t), ...extraWords(t, 'page:' + page.id)]);
        const tabs = new Map((page.tabs ?? []).map(tab => [tab.id, searchText([...labelForms(tab, t), ...keywordForms(tab, t)])]));
        for (const section of page.sections ?? []) {
            const sectionText = searchText([...labelForms(section, t), ...keywordForms(section, t), tabs.get(section.tab)]);
            for (const item of section.items ?? []) {
                const hit = hitFor(page, section, item);
                const labels = labelForms(item, t);
                const displayLabels = isBarVisibility(hit) ? [resultLabel(hit, english.text), resultLabel(hit, translate)] : labels;
                const labelText = searchText(displayLabels === labels ? labels : labels.concat(displayLabels));
                const ownText = searchText([labelText, ...keywordForms(item, t), ...extraWords(t, 'item:' + item.key)]);
                const contextText = ownText + ' ' + sectionText;
                entries.push({
                    hit, pageLabels, exactLabels: displayLabels.map(normalizePhrase), labelText, ownText, contextText,
                    text: contextText + ' ' + pageText,
                });
            }
        }
    }
    return entries;
}

function rank(entry, phrase, terms) {
    if (entry.exactLabels.includes(phrase)) return 0;
    // A whole page name (Power) should precede partial matches on other pages (Power saver).
    if (entry.pageLabels.includes(phrase)) return 1;
    if (matchesWords(terms, entry.labelText) && !isBarVisibility(entry.hit)) return 2;
    if (matchesWords(terms, entry.ownText)) return 3;
    if (matchesWords(terms, entry.contextText)) return 4;
    return 5;
}

function rankedHits(index, phrase, limit) {
    const terms = phrase.split(' ');
    const buckets = [[], [], [], [], [], []];
    const bounded = Number.isInteger(limit) && limit > 0;
    for (const entry of index) {
        if (!matchesWords(terms, entry.text)) continue;
        const bucket = buckets[rank(entry, phrase, terms)];
        if (!bounded || bucket.length < limit) bucket.push(entry.hit);
        // Scan only until the highest-priority bucket can fill a bounded result on its own.
        if (bounded && buckets[0].length === limit) break;
    }
    return [].concat(...buckets).slice(0, limit).map(hit => Object.assign({}, hit));
}

export function search(pages, query, tr) {
    return bestHits(pages, query, tr, Infinity);
}

export function bestHits(pages, query, tr, limit = 4) {
    const phrase = normalizePhrase(query ?? '');
    return phrase && limit !== 0 ? rankedHits(compileSearch(pages, tr), phrase, limit) : [];
}

export function searchCompiled(index, query) {
    return bestHitsCompiled(index, query, Infinity);
}

export function bestHitsCompiled(index, query, limit = 4) {
    const phrase = normalizePhrase(query ?? '');
    return phrase && limit !== 0 ? rankedHits(index, phrase, limit) : [];
}
