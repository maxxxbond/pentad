# Releasing

Pentad uses [Semantic Versioning](https://semver.org/) with tags `vX.Y.Z`. Work lands on `main`; the [dev channel](channels.md) can test those changes before a release. A release is a separate, deliberate step that bundles everything merged since the last one. Nothing is published per commit.

## How a release happens

1. Every pull request is squash-merged with a [Conventional Commit](https://www.conventionalcommits.org/) title (the Pull request title workflow checks it). Commits pushed straight to `main` follow the same form.
2. On every push to `main`, the Release workflow runs [release-please](https://github.com/googleapis/release-please). It keeps one open pull request, `chore: release X.Y.Z`, that bumps `version` in `package.json` and adds the new section to `CHANGELOG.md`. Each push updates that pull request; nothing is released yet.
3. When you want to ship, merge the release pull request. release-please then tags `vX.Y.Z` and publishes the GitHub release with the changelog section as its notes.
4. The same workflow run continues:
   - **tarball** builds `pentad-X.Y.Z.tar.gz` (prebuilt runtime, no build tools needed) with `scripts/package-release.mjs` and attaches it and its `.sha256` to the release.
   - **pacman** builds the `pentad` package from the tag in an Arch container, signs it and the repository database, and **pages** publishes the pacman repository `[pentad]` to GitHub Pages and attaches the package to the release. Users get the update with their next `pacman -Syu`. Without the `PACMAN_GPG_PRIVATE_KEY_V2` secret or when its key does not match the public fingerprint, the signing preflight blocks release creation before tagging. See [pacman repository](#pacman-repository).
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

Merge the release pull request when it holds something worth an update for users, not after every merge. Fixes for a serious bug can go out on their own as a patch release; features usually wait until a few have collected. People who want every commit build `pentad-git` from `packaging/arch/`.

## pacman repository

`[pentad]` lives at `https://maxxxbond.github.io/pentad/$arch` and holds the newest release of `pentad` for `x86_64`, signed with the key in `packaging/pacman/pentad.asc`. It also holds `pentad-quickshell`, Quickshell rebuilt for Arch's current Qt: the Pacman repository workflow checks Arch's `qt6-base` every hour and, after a Qt update, rebuilds it and deploys the repository again with the latest release of `pentad`. Users install both with the one-command installer `install.sh` that the site serves. See [packaging](../../packaging/README.md#pentad-quickshell). `packaging/pacman/build-repo.sh` builds it (see [packaging](../../packaging/README.md#pacman-repository)); each release replaces the whole site, and older packages stay attached to their GitHub releases. pacman checks both the package and the database signature, so a site that someone else changed is refused.

The build uses the release package's `PKGBUILD` from the tag itself (`packaging/aur/pentad/PKGBUILD`), so publishing an older tag again builds it the way it shipped. The script refuses to sign with any key other than the one in `packaging/pacman/pentad.asc`.

To replace the key (lost or potentially exposed), create the new key on the maintainer's trusted machine and keep an encrypted offline backup. Stage it in a new Actions secret (for this rotation, `PACMAN_GPG_PRIVATE_KEY_V2`) without replacing the existing secret. Commit only its public half as `packaging/pacman/pentad.asc`, update the fingerprint in the README and installer, and update the two workflows to use the new secret. A cached Quickshell binary signed by the retired key is rebuilt from source; never accept it under the new key. The 0.4.2 refresh is skipped during the 0.5.0 transition. Publish the new release, verify its packages/database and site use the new fingerprint, then retire the previous Actions secret. Existing users must manually trust the new key using an independently verified official fingerprint; do not make an old-key signature a trust anchor for the replacement.

## AUR packages

**Paused.** AUR registration is closed, so Pentad has no AUR account yet. The `aur` job in `release.yml` is switched off with `if: false && …`, and the Packaging workflow runs only by hand. The packages and the publish script stay in `packaging/aur/`. To turn publishing on: create the account and key (steps 5 and 6 of the setup below), remove `false &&` from the `aur` job, put the `pull_request` trigger back in `packaging.yml`, and run the Release workflow by hand with the latest tag.

- `pentad` follows releases and changes on the AUR only when a release is published.
- `pentad-git` follows `main`. Its `pkgver()` computes the version at build time, so AUR helpers rebuild it from the newest commit without any push. The release workflow still pushes it at each release so that dependency changes reach the AUR.

To change dependencies or the build, edit `packaging/arch/PKGBUILD` and both files in `packaging/aur/` together; the next release carries them to the AUR. See [packaging](../../packaging/README.md#aur-packages).

## Publishing an existing release again

Run the Release workflow by hand (Actions → Release → Run workflow) with the tag, for example `v0.1.0`. It attaches the tarball again, rebuilds and republishes the pacman repository, and (once turned back on) republishes both AUR packages; an AUR package that is already current is left alone. Use it after adding the signing key or the AUR key, or when a run failed halfway.

## One-time setup

The maintainer does these once:

1. Repository settings → Actions → General → Workflow permissions: turn on **Allow GitHub Actions to create and approve pull requests**, so release-please can open its pull request.
2. Repository settings → General → Pull Requests: allow **squash merging** and set its default message to the pull request title.
3. The pacman signing key. On your own machine, in a throwaway keyring:

   ```sh
   export GNUPGHOME=$(mktemp -d)
   gpg --batch --passphrase '' --quick-gen-key 'Pentad packages <190284497+maxxxbond@users.noreply.github.com>' ed25519 sign never
   gpg --armor --export-secret-keys | gh secret set PACMAN_GPG_PRIVATE_KEY_V2 -R maxxxbond/pentad
   gpg --armor --export > ~/pentad.asc
   gpg --fingerprint
   ```

   Keep an encrypted offline backup of the private key and revocation material; never commit them or paste them into messages. The authenticated GitHub CLI pipes the key straight to the repository secret. `~/pentad.asc` is the public key: commit it as `packaging/pacman/pentad.asc`, and put the fingerprint (without spaces) into the README's `pacman-key --lsign-key` line.
4. Repository settings → Pages → Build and deployment → Source: **GitHub Actions**.
5. Create an account on [aur.archlinux.org](https://aur.archlinux.org/register) and add an SSH public key under My Account. Use a key made only for this (`ssh-keygen -t ed25519 -f aur -C pentad-release`).
6. Repository settings → Secrets and variables → Actions → New repository secret: `AUR_SSH_PRIVATE_KEY`, the private key's whole contents.

The AUR creates `pentad` and `pentad-git` on the first push. The first release publishes them.

Pull requests that release-please opens are created with the workflow token, so other workflows do not run on them. They only change `package.json`, `CHANGELOG.md` and `.release-please-manifest.json`.

## SourceForge download mirror

The canonical repository is GitHub. [SourceForge](https://sourceforge.net/projects/pentad/files/) mirrors the public `main` branch, release tags, and the smoke-tested live ISO with its SHA-256 checksum. The dedicated `SOURCEFORGE_SSH_KEY` Actions secret is used only in the publishing steps, with SourceForge's published host-key fingerprints pinned. Do not reuse the package signing or personal SSH keys.

For an already published ISO, run **Actions → Live ISO → Run workflow**, select its release tag and enable `mirror_existing`. This downloads the existing ISO and checksum, validates the bytes and uploads them without rebuilding or changing the original release. Future release ISOs at or above 2 GiB are published to SourceForge, with the checksum and an `.iso.sourceforge.json` metadata file on the GitHub release. Smaller release ISOs remain on GitHub as well; their metadata points to SourceForge only after a successful transfer. Test images remain workflow artifacts and are never published to SourceForge. No remote branches, tags or old downloads are automatically deleted.
