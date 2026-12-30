# Catalog in Settings

## Decision: format, hosting and trust

The catalog is data in `packages/catalog/v1/index.json`, described by
`catalog.schema.json`. Each entry names a widget, game adapter, theme or translation,
its author, summary, SPDX license, HTTPS repository, folder and full reviewed commit.
`spotlight` marks widgets that supply Spotlight sources; it is a filter, not another
package kind. Icons name bundled assets. No code or remote images belong in the index.

A pull request changes the index. `tests/quickshell/catalog.test.mjs` validates the
shipped file in the existing CI suite, including rejecting placeholder commits.
Runtime readers drop malformed, duplicate or unknown entries while preserving good
ones. A newer index version is ignored. Readers bound input to 512 KiB and 1000 entries.

Pentad ships a copy with its runtime and release package. Opening Settings → Catalog
refreshes from
`https://raw.githubusercontent.com/maxxxbond/pentad/main/packages/catalog/v1/index.json`
at most once an hour, including failed attempts. There is no timer, account, rating,
counter, telemetry or startup request. The last valid downloaded copy lives under
`$XDG_CACHE_HOME/pentad/catalog/`; offline the page quietly says it is using a saved
catalog. An invalid refresh never replaces the previous valid copy.
The configured XDG roots may be symlinks. Catalog follows those roots and checks for
links inside its own cache and install directories.

Listing means somebody looked at that commit, not that the package is safe forever.
Install fetches that exact commit with the existing clone helper. It never falls back
to a branch. Before consent, the actual downloaded manifest must have the listed id.
Widgets run as code with your user's rights, without a sandbox. The sheet shows their
capabilities, credential names and required programs. Adapters use their existing
permission list and consent hash. An update is another inspect and consent step,
including the new manifest's permissions. Code is never loaded for inspection.

Widgets still install into `plugins/` through `pentad_widgets.py`; adapters still use
`pentad_game_adapters.py`. Catalog checks the staged files again before publishing
them. Catalog updates and removes packages it installed and whose files still match
its ownership records. From a link continues to manage its own installs.

## Data packages

Themes contain only `pentad-theme.json` (see `packages/theme/v1/README.md`). The
allow-list is `appearance`, `accent`, `palette`, `fontFamily` and `motionStyle`. No
wallpaper paths, commands, app settings, schedules or accessibility overrides are
accepted. Font families are applied only if Qt lists them as installed. Applying
merges the look through Config's normal validation and revision checks, remembers
the previous look and offers Undo. Stored themes in `$XDG_CONFIG_HOME/pentad/themes/`
can be applied again or removed without changing the current look.

Translations contain one `catalogs/<code>.json` in the selected folder; its language
code is the entry id. The helper validates metadata, plural forms and matching
placeholders, then copies only that JSON file to the user's catalogs folder.
Hand-written files are never replaced. A separate ownership record includes a
content hash: edited files cannot be overwritten or removed by the catalog. Installing
offers to switch language, but never does so automatically.

## Page and verification

Search and All, Widgets, Games, Spotlight, Themes and Translations filters drive a
responsive card grid. Details show repository and license before download and actual
permissions before Install. Safe mode and preview allow browsing the bundled index
without downloading or installing. Installed widgets link to the existing placement
flow. Missing git, offline refresh, failed installs, an empty catalog and no search
matches have explicit states and recovery actions.

Node tests cover the index and theme contract. Python fixture repositories exercise
pinned commits, moved branches, id mismatches, links, consent and file ownership;
refresh tests inject a fetcher and clock. Refreshes also share a nonblocking file
lock so two open pages cannot fetch twice. Downloads own and reap their Git process
groups; closing the page cancels its requests. Canceling a folder update during
publication restores the previous folder. A data update records ownership before
publishing, so either complete version remains managed after an interruption.
The `catalog` QML fixture uses fake services and the
real theme controller with a fake Config. Reviewer checks: search/filter,
Get → permissions → Install, failure/retry,
update consent, removal, apply/Undo, optional language switch, add to bar, Escape and
outside dismissal, narrow width, scale 1–2, light/dark and English/Ukrainian.

The example themes live in this repository, so their entries name the commit that added
them. Keep that commit reachable from `main`: do not squash or rebase it away.
