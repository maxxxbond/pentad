# Releasing

Pentad uses [Semantic Versioning](https://semver.org/) with tags `vX.Y.Z`. Work lands on `main` as often as it is ready; a release is a separate, deliberate step that bundles everything merged since the last one. Nothing is published per commit.

## How a release happens

1. Every pull request is squash-merged with a [Conventional Commit](https://www.conventionalcommits.org/) title (the Pull request title workflow checks it). Commits pushed straight to `main` follow the same form.
2. On every push to `main`, the Release workflow runs [release-please](https://github.com/googleapis/release-please). It keeps one open pull request, `chore: release X.Y.Z`, that bumps `version` in `package.json` and adds the new section to `CHANGELOG.md`. Each push updates that pull request; nothing is released yet.
3. When you want to ship, merge the release pull request. release-please then tags `vX.Y.Z` and publishes the GitHub release with the changelog section as its notes.
4. The same workflow run continues:
   - **tarball** builds `pentad-X.Y.Z.tar.gz` (prebuilt runtime, no build tools needed) with `scripts/package-release.mjs` and attaches it and its `.sha256` to the release.
   - **aur** (paused, see below) runs `packaging/aur/publish.sh` for `pentad` and `pentad-git` in an Arch container: it builds each package and pushes the new `PKGBUILD` and `.SRCINFO` to the AUR. Without the `AUR_SSH_PRIVATE_KEY` secret this job only warns.

### Release notes

The changelog lists commits. For a release that deserves a written introduction, add `docs/releases/vX.Y.Z.md` before merging the release pull request, starting with the line `<!-- release-notes -->`. The tarball job puts it above the changelog in the published release. Without the file the release shows the changelog alone.

### Which version comes next

release-please reads the commit types since the last release:

| Commits since the last release | Before 1.0 | From 1.0 |
| --- | --- | --- |
| only `fix:` or `perf:` | patch, 0.1.0 → 0.1.1 | patch |
| at least one `feat:` | minor, 0.1.0 → 0.2.0 | minor |
| a breaking change (`feat!:` or a `BREAKING CHANGE:` footer) | minor, 0.1.0 → 0.2.0 | major |

`docs`, `style`, `refactor`, `test`, `build`, `ci` and `chore` commits do not produce a release on their own and are left out of the changelog. To force a version, add a `Release-As: 1.0.0` footer to a commit on `main`.

### How often

Merge the release pull request when it holds something worth an update for users, not after every merge. Fixes for a serious bug can go out on their own as a patch release; features usually wait until a few have collected. The `pentad-git` AUR package serves people who want every commit.

## AUR packages

**Paused.** AUR registration is closed, so Pentad has no AUR account yet. The `aur` job in `release.yml` is switched off with `if: false && …`, and the Packaging workflow runs only by hand. The packages and the publish script stay in `packaging/aur/`. To turn publishing on: create the account and key (steps 3 and 4 of the setup below), remove `false &&` from the `aur` job, put the `pull_request` trigger back in `packaging.yml`, and run the Release workflow by hand with the latest tag.

- `pentad` follows releases and changes on the AUR only when a release is published.
- `pentad-git` follows `main`. Its `pkgver()` computes the version at build time, so AUR helpers rebuild it from the newest commit without any push. The release workflow still pushes it at each release so that dependency changes reach the AUR.

To change dependencies or the build, edit `packaging/arch/PKGBUILD` and both files in `packaging/aur/` together; the next release carries them to the AUR. See [packaging](../../packaging/README.md#aur-packages).

## Publishing an existing release again

Run the Release workflow by hand (Actions → Release → Run workflow) with the tag, for example `v0.1.0`. It attaches the tarball again and republishes both AUR packages; an AUR package that is already current is left alone. Use it after adding the AUR key, or when a run failed halfway.

## One-time setup

The maintainer does these once:

1. Repository settings → Actions → General → Workflow permissions: turn on **Allow GitHub Actions to create and approve pull requests**, so release-please can open its pull request.
2. Repository settings → General → Pull Requests: allow **squash merging** and set its default message to the pull request title.
3. Create an account on [aur.archlinux.org](https://aur.archlinux.org/register) and add an SSH public key under My Account. Use a key made only for this (`ssh-keygen -t ed25519 -f aur -C pentad-release`).
4. Repository settings → Secrets and variables → Actions → New repository secret: `AUR_SSH_PRIVATE_KEY`, the private key's whole contents.

The AUR creates `pentad` and `pentad-git` on the first push. The first release publishes them.

Pull requests that release-please opens are created with the workflow token, so other workflows do not run on them. They only change `package.json`, `CHANGELOG.md` and `.release-please-manifest.json`.
