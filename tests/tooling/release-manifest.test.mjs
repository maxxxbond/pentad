import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildReleaseManifest } from '../../scripts/release-manifest.mjs';
const tag='v0.5.1', version='0.5.1', fingerprint='A'.repeat(40), sha='a'.repeat(64);
const url=name=>`https://github.com/maxxxbond/pentad/releases/download/${tag}/${name}`;
function fixture(external=false) {
  const tar=`pentad-${version}.tar.gz`, pkg=`pentad-${version}-1-x86_64.pkg.tar.zst`, iso=`pentad-live-${version}.iso`;
  const names=[tar,`${tar}.sha256`,pkg,`${pkg}.sig`,`${iso}.sha256`,`${iso}.sourceforge.json`,...external?[]:[iso]];
  const sourceCommit='b'.repeat(40);
  return {tag,fingerprint,sourceCommit,installer:{url:`https://raw.githubusercontent.com/maxxxbond/pentad/${sourceCommit}/packaging/pacman/install.sh`,sha256:sha,bytes:100},provenance:{kind:'tagged-release',runId:123,sourceCommit,proofs:'ci-artifacts'},isoContract:{base:'endeavouros',installer:'calamares'},release:{tagName:tag,isDraft:false,isPrerelease:false,publishedAt:'2026-12-29T03:37:34Z',assets:names.map(name=>({name,url:url(name),size:100,digest:`sha256:${sha}`}))},checksums:{[`${tar}.sha256`]:`${sha}  ${tar}\n`,[`${iso}.sha256`]:`${sha}  ${iso}\n`},mirror:{url:`https://sourceforge.net/projects/pentad/files/${iso}/download`,bytes:100,sha256:sha}};
}
test('current complete stable tag yields canonical metadata',()=>{const m=buildReleaseManifest(fixture());assert.equal(m.version,version);assert.equal(m.iso.sha256,sha);assert.equal(m.signing.fingerprint,fingerprint);assert.equal(m.iso.url,url(m.iso.name));});
test('external-only ISO needs exact published mirror marker',()=>{const f=fixture(true);assert.equal(buildReleaseManifest(f).iso.url,f.mirror.url);f.mirror.bytes=0;assert.throws(()=>buildReleaseManifest(f),/mirror marker mismatch/);});
for(const [name,mutate] of [
 ['draft',f=>f.release.isDraft=true],['prerelease',f=>f.release.isPrerelease=true],['wrong tag',f=>f.release.tagName='v0.4.0'],['wrong provenance',f=>f.provenance.sourceCommit='c'.repeat(40)],['mutable installer',f=>f.installer.url='https://maxxxbond.github.io/pentad/install.sh'],['unknown installer',f=>f.isoContract.installer='unknown'],['invalid key',f=>f.fingerprint='unknown'],['missing package signature',f=>f.release.assets=f.release.assets.filter(a=>!a.name.endsWith('.sig'))],['missing ISO',f=>f.release.assets=f.release.assets.filter(a=>!a.name.endsWith('.iso')&&!a.name.endsWith('.sourceforge.json'))],['wrong checksum',f=>f.checksums[`pentad-live-${version}.iso.sha256`]='b'.repeat(64)+`  pentad-live-${version}.iso\n`],['wrong filename',f=>f.checksums[`pentad-${version}.tar.gz.sha256`]=sha+'  wrong.tar.gz\n'],['duplicate asset',f=>f.release.assets.push(f.release.assets[0])],['foreign URL',f=>f.release.assets[0].url='https://invalid.test/x'],['wrong mirror size',f=>f.mirror.bytes=200],['wrong mirror URL',f=>f.mirror.url='https://invalid.test/x']
]) test(`reject ${name}`,()=>{const f=fixture();mutate(f);assert.throws(()=>buildReleaseManifest(f));});

test('legacy mirror with no hash is not preferred and cannot back an external-only ISO',()=>{const f=fixture();delete f.mirror.sha256;assert.equal(buildReleaseManifest(f).iso.mirrorUrl,undefined);const e=fixture(true);delete e.mirror.sha256;assert.throws(()=>buildReleaseManifest(e),/checksum-bound mirror/);});
