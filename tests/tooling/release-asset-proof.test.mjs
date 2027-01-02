import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, rmSync, readFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createProof, verifyProofs } from '../../scripts/release-asset-proof.mjs';
const tag='v1.0.0',sourceCommit='a'.repeat(40),runId=123,sha='b'.repeat(64),bytes=123;
const binary=name=>({name,bytes,sha256:sha});
const m={tag,sourceCommit,provenance:{runId},tarball:{...binary('tar'),checksumBytes:bytes,checksumSha256:sha},package:{...binary('pkg'),signatureBytes:bytes,signatureSha256:sha},iso:{...binary('iso'),checksumBytes:bytes,checksumSha256:sha}};
const p=()=>({schema:1,tag,sourceCommit,runId,assets:['tar','pkg','iso','tar.sha256','pkg.sig','iso.sha256'].map(binary)});
test('hash actual local bytes from the build output',async()=>{const dir=mkdtempSync(join(tmpdir(),'release-proof-'));try{const file=join(dir,'test');writeFileSync(file,'abc');const proof=await createProof('tarball',tag,sourceCommit,runId,[file]);assert.equal(proof.assets[0].sha256,'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');assert.equal(proof.assets[0].bytes,3)}finally{rmSync(dir,{recursive:true,force:true})}});
test('matching immutable provenance covers every required asset',()=>assert.doesNotThrow(()=>verifyProofs(m,[p()])));
for(const [name,mutate] of [['wrong run',p=>p.runId=999],['wrong tag',p=>p.tag='v0.9.0'],['missing checksum',p=>p.assets.pop()],['changed package digest',p=>p.assets[1].sha256='f'.repeat(64)],['changed package signature',p=>p.assets[4].sha256='f'.repeat(64)],['changed ISO size',p=>p.assets[2].bytes=999]])test(name,()=>{const proof=p();mutate(proof);assert.throws(()=>verifyProofs(m,[proof]));});

test('the single reviewed historical bootstrap pins current v0.6.0 and every described release byte',()=>{
 const dir=new URL('../../packaging/release-bootstrap/',import.meta.url);
 const pin=JSON.parse(readFileSync(new URL('v0.6.0.json',dir),'utf8'));
 assert.equal(pin.tag,'v0.6.0');assert.equal(pin.sourceCommit,'975e0d4c42fc2a8064088b74943e611096d48524');assert.equal(pin.runId,53049730817);
 assert.equal(pin.kind,'reviewed-bootstrap');assert.equal(pin.assets.length,6);
 assert.deepEqual(readdirSync(dir).sort(),['v0.6.0.json']);
 const a=Object.fromEntries(pin.assets.map(item=>[item.name,item]));
 const tar=pin.assets[0],pkg=pin.assets[1],iso=pin.assets[2];
 const manifest={tag:pin.tag,sourceCommit:pin.sourceCommit,provenance:{runId:pin.runId,proofs:'reviewed-bootstrap'},installer:{...pin.installer},tarball:{...tar,checksumBytes:a[tar.name+'.sha256'].bytes,checksumSha256:a[tar.name+'.sha256'].sha256},package:{...pkg,signatureBytes:a[pkg.name+'.sig'].bytes,signatureSha256:a[pkg.name+'.sig'].sha256},iso:{...iso,checksumBytes:a[iso.name+'.sha256'].bytes,checksumSha256:a[iso.name+'.sha256'].sha256}};
 assert.doesNotThrow(()=>verifyProofs(manifest,[pin]));
 // A forged script may keep the same signing fingerprint. The actual executable
 // must match the independent pin, including URL, bytes and SHA-256.
 for (const change of [{sha256:'f'.repeat(64)},{bytes:1},{url:'https://example.invalid/replaced.sh'}])
   assert.throws(()=>verifyProofs({...manifest,installer:{...manifest.installer,...change}},[pin]),/Historical installer/);
 const foreign=structuredClone(pin);foreign.installer.url='https://example.invalid/replaced.sh';
 assert.throws(()=>verifyProofs({...manifest,installer:foreign.installer},[foreign]),/Historical installer/);
 const noInstaller=structuredClone(pin);delete noInstaller.installer;
 assert.throws(()=>verifyProofs(manifest,[noInstaller]),/Historical installer/);
 assert.throws(()=>verifyProofs({...manifest,provenance:{...manifest.provenance,proofs:'ci-artifacts'}},[pin]),/Historical bootstrap proof mismatch/);
 const ordinary={...pin,kind:'tarball'};delete ordinary.installer;
 assert.throws(()=>verifyProofs(manifest,[ordinary]),/Historical bootstrap proof mismatch/);
 assert.doesNotThrow(()=>verifyProofs({...manifest,provenance:{...manifest.provenance,proofs:'ci-artifacts'}},[ordinary]));
 for (const asset of pin.assets) {const altered=structuredClone(pin);altered.assets.find(x=>x.name===asset.name).sha256='f'.repeat(64);assert.throws(()=>verifyProofs(manifest,[altered]));}
 assert.equal(pin.sourceforgeChecksum.sha256,a[iso.name+'.sha256'].sha256);
 assert.equal(pin.sourceforgeChecksum.bytes,a[iso.name+'.sha256'].bytes);
 assert.equal(pin.isoSmokeArtifact.name,'live-iso-smoke-test');assert.equal(pin.packageArtifact.name,'pacman-packages');
});
