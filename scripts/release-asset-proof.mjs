// Hash actual build outputs before upload. The workflow retains this immutable
// artifact on the exact source run, independent of mutable Release assets.
import { createHash } from 'node:crypto';
import { createReadStream, statSync, writeFileSync, readFileSync } from 'node:fs';
import { basename, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
export async function createProof(kind,tag,sourceCommit,runId,files){
  if(!['tarball','package','iso','mirror'].includes(kind)||!/^v\d+\.\d+\.\d+$/.test(tag)||!/^[a-f0-9]{40}$/.test(sourceCommit)||!Number.isSafeInteger(runId)||runId<1||!files.length)throw Error('Invalid release proof');
  const assets=[];for(const file of files){const name=basename(file);if(!/^[a-zA-Z0-9._+-]+$/.test(name)||assets.some(a=>a.name===name))throw Error('Invalid duplicate asset');const bytes=statSync(file).size;const h=createHash('sha256');for await(const chunk of createReadStream(file))h.update(chunk);assets.push({name,bytes,sha256:h.digest('hex')});}
  return {schema:1,kind,tag,sourceCommit,runId,assets};
}
export function verifyProofs(manifest,proofs){
  const expected=manifest.provenance.runId;
  const all=new Map();
  for(const p of proofs){
    if(p.schema!==1||p.tag!==manifest.tag||p.sourceCommit!==manifest.sourceCommit||p.runId!==expected||!Array.isArray(p.assets))throw Error('Proof provenance mismatch');
    for(const a of p.assets){if(!/^[a-zA-Z0-9._+-]+$/.test(a.name)||!Number.isSafeInteger(a.bytes)||a.bytes<1||!/^[a-f0-9]{64}$/.test(a.sha256))throw Error('Invalid proof asset');const old=all.get(a.name);if(old&&(old.bytes!==a.bytes||old.sha256!==a.sha256))throw Error('Conflicting proof asset');all.set(a.name,a);}
  }
  // A historical allowlist covers more than the six downloadable release
  // assets: the immutable installer is itself executed by users. Bind all
  // three reviewed facts; a same-fingerprint script is not equivalent.
  const reviewed=proofs.filter(p=>p.kind==='reviewed-bootstrap');
  if(manifest.provenance.proofs==='reviewed-bootstrap'||reviewed.length){
    if(manifest.provenance.proofs!=='reviewed-bootstrap'||reviewed.length!==1||proofs.length!==1)throw Error('Historical bootstrap proof mismatch');
    const pin=reviewed[0].installer, installer=manifest.installer;
    if(!pin||!installer||pin.url!==`https://raw.githubusercontent.com/maxxxbond/pentad/${manifest.sourceCommit}/packaging/pacman/install.sh`||!/^[a-f0-9]{64}$/.test(pin.sha256)||!Number.isSafeInteger(pin.bytes)||pin.bytes<1||installer.url!==pin.url||installer.sha256!==pin.sha256||installer.bytes!==pin.bytes)throw Error('Historical installer does not match reviewed pin');
  }
  const fields=[manifest.tarball,manifest.package,manifest.iso,{name:`${manifest.tarball.name}.sha256`,bytes:manifest.tarball.checksumBytes,sha256:manifest.tarball.checksumSha256},{name:`${manifest.package.name}.sig`,bytes:manifest.package.signatureBytes,sha256:manifest.package.signatureSha256},{name:`${manifest.iso.name}.sha256`,bytes:manifest.iso.checksumBytes,sha256:manifest.iso.checksumSha256}];
  if(manifest.iso.mirrorMarker)fields.push(manifest.iso.mirrorMarker);
  for(const a of fields){const proof=all.get(a.name);if(!proof||proof.bytes!==a.bytes||proof.sha256!==a.sha256)throw Error(`Published asset does not match verified build output: ${a.name}`);}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 const [mode,...args]=process.argv.slice(2);
 if(mode==='create'){const [kind,tag,commit,runId,output,...files]=args;const proof=await createProof(kind,tag,commit,Number(runId),files);writeFileSync(output,JSON.stringify(proof,null,2)+'\n',{flag:'wx'});}
 else if(mode==='verify'){const [manifest,...paths]=args;verifyProofs(JSON.parse(readFileSync(manifest,'utf8')),paths.map(p=>JSON.parse(readFileSync(p,'utf8'))));}
 else throw Error('Expected create or verify');
}
