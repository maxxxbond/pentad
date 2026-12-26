# Pentad catalog v1

`index.json` is the shipped index; `catalog.schema.json` describes its shape.
The strict runtime validators are `quickshell/logic/catalog.mjs` and
`tools/pentad_catalog.py`. The whole file is at most 512 KiB, with at most
1000 entries and unique ids. Bad entries are dropped independently.

Every entry has id, kind, name, summary, author, HTTPS git url, relative folder
path (empty for the root), full reviewed 40-hex commit, SPDX license identifier
and a spotlight boolean. Optional minPentad is a three-part minimum version;
optional icon is a bundled icon name. Spotlight is true only for widgets.
Translation ids are their language codes (including tags such as `pt-BR`); themes and widgets have
matching ids in their downloaded manifests. No scripts, HTML or remote pictures.

Send additions as pull requests, with evidence of a compatible license and a
review of the exact commit and its actual permissions. Listing is not a safety
guarantee. Run `node --test tests/quickshell/catalog.test.mjs`; it rejects zero
commits, duplicate ids and any entry the runtime would drop. Zero seed hashes
are deliberate placeholders and must be replaced before release.

Hosting, cache, consent and installation: [Catalog](../../../docs/development/catalog.md).
