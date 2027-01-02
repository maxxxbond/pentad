// Build a documentation manifest from one already published stable release.
// This does not publish or confer trust on a signing key. The caller verifies the
// package, the public repository database and the independently maintained public key.
import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const repo = 'https://github.com/maxxxbond/pentad';
const pages = 'https://maxxxbond.github.io/pentad';
const hash = /^[a-f0-9]{64}$/;
const fingerprintPattern = /^[A-F0-9]{40}$/;
const fail = message => { throw new Error(message); };

export function buildReleaseManifest({ release, tag, fingerprint, checksums, mirror, isoContract, sourceCommit, installer, provenance }) {
  if (!/^v\d+\.\d+\.\d+$/.test(tag) || release.tagName !== tag || release.isDraft !== false || release.isPrerelease !== false)
    fail('Expected one published stable release');
  if (!fingerprintPattern.test(fingerprint)) fail('Invalid independently verified fingerprint');
  if (!/^[a-f0-9]{40}$/.test(sourceCommit)) fail('Invalid exact tag commit');
  if (installer?.url !== `https://raw.githubusercontent.com/maxxxbond/pentad/${sourceCommit}/packaging/pacman/install.sh` || !hash.test(installer.sha256) || !Number.isSafeInteger(installer.bytes) || installer.bytes < 1) fail('Invalid versioned installer');
  if (!provenance || !Number.isSafeInteger(provenance.runId) || provenance.runId < 1 || provenance.sourceCommit !== sourceCommit || provenance.kind !== 'tagged-release' || !['reviewed-bootstrap','ci-artifacts'].includes(provenance.proofs)) fail('Missing verified release provenance');
  if (isoContract?.base !== 'endeavouros' || isoContract?.installer !== 'calamares') fail('Unrecognized ISO installation contract');
  const version = tag.slice(1);
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(release.publishedAt)) fail('Missing publication timestamp');
  const assets = release.assets;
  if (!Array.isArray(assets) || new Set(assets.map(a => a.name)).size !== assets.length) fail('Invalid or duplicate release assets');
  function asset(name, optional = false) {
    const a = assets.find(a => a.name === name);
    if (!a && optional) return null;
    if (!a || a.url !== `${repo}/releases/download/${tag}/${name}` || !Number.isSafeInteger(a.size) || a.size < 1 ||
        typeof a.digest !== 'string' || !a.digest.startsWith('sha256:') || !hash.test(a.digest.slice(7))) fail(`Missing or invalid asset: ${name}`);
    return { name, url: a.url, bytes: a.size, sha256: a.digest.slice(7) };
  }
  function checksummed(name, binary) {
    const sum = asset(`${name}.sha256`);
    const text = checksums[sum.name];
    const matched = typeof text === 'string' && /^([a-f0-9]{64}) [ *]([^\r\n]+)\r?\n?$/.exec(text);
    if (!matched || matched[2] !== name || (binary && matched[1] !== binary.sha256)) fail(`Checksum mismatch: ${name}`);
    return { sha256: matched[1], checksumUrl: sum.url, checksumSha256: sum.sha256, checksumBytes: sum.bytes };
  }
  const tarName = `pentad-${version}.tar.gz`;
  const tarball = { ...asset(tarName), ...checksummed(tarName, asset(tarName)) };
  const pkgNames = assets.filter(a => a.name.startsWith(`pentad-${version}-`) && /^pentad-\d+\.\d+\.\d+-[0-9]+(?:\.[0-9]+)*-x86_64\.pkg\.tar\.zst$/.test(a.name));
  if (pkgNames.length !== 1) fail('Expected exactly one signed Shell package');
  const pkg = asset(pkgNames[0].name);
  const signature = asset(`${pkg.name}.sig`);
  const isoName = `pentad-live-${version}.iso`;
  const githubIso = asset(isoName, true);
  const marker = asset(`${isoName}.sourceforge.json`, true);
  const sourceforge = `https://sourceforge.net/projects/pentad/files/${isoName}/download`;
  if (marker && (!mirror || mirror.url !== sourceforge || !Number.isSafeInteger(mirror.bytes) || mirror.bytes < 1 || mirror.bytes >= 10_000_000_000 ||
    (githubIso && githubIso.bytes !== mirror.bytes) || (mirror.sha256 !== undefined && (!hash.test(mirror.sha256) || (githubIso && mirror.sha256 !== githubIso.sha256))))) fail('ISO mirror marker mismatch');
  if (!githubIso && !marker) fail('No published ISO for release');
  const iso = { name: isoName, url: githubIso?.url ?? sourceforge, bytes: githubIso?.bytes ?? mirror.bytes, ...checksummed(isoName, githubIso), base: isoContract.base, installer: isoContract.installer };
  // Legacy mirror metadata without a hash is not a trusted mirror. Never prefer it.
  if (marker && mirror.sha256 === iso.sha256) { iso.mirrorUrl = `https://downloads.sourceforge.net/project/pentad/${isoName}`; iso.mirrorMarker = marker; }
  if (!githubIso && !iso.mirrorUrl) fail("External-only ISO needs a checksum-bound mirror");
  return { schema: 2, version, tag, sourceCommit, provenance, publishedAt: release.publishedAt, notes: `${repo}/releases/tag/${tag}`,
    signing: { fingerprint, keyUrl: `${pages}/pentad.asc`, verificationUrl: `${repo}/blob/${sourceCommit}/README.md#install` },
    installer, repository: `${pages}/$arch`, tarball, package: { ...pkg, signatureUrl: signature.url, signatureSha256: signature.sha256, signatureBytes: signature.bytes }, iso };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [input, output] = process.argv.slice(2);
  if (!input || !output) fail('Usage: release-manifest.mjs input.json output.json');
  const manifest = buildReleaseManifest(JSON.parse(readFileSync(input, 'utf8')));
  writeFileSync(output, `${JSON.stringify(manifest, null, 2)}\n`, { flag: 'wx' });
}
