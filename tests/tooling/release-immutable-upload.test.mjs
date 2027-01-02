import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync,writeFileSync,readFileSync,rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
const script=new URL('../../scripts/upload-release-assets.sh',import.meta.url).pathname;
function fixture(assets=[],latest='v1.0.0'){
 const dir=mkdtempSync(join(tmpdir(),'release-upload-test-')); const state=join(dir,'state.json'), log=join(dir,'log'), file=join(dir,'asset.txt');
 writeFileSync(file,'expected'); writeFileSync(state,JSON.stringify({assets,latest})); writeFileSync(log,'');
 writeFileSync(join(dir,'gh'),`#!/usr/bin/env node
const fs=require('fs'),p=require('path'),c=require('crypto'); const s=JSON.parse(fs.readFileSync(process.env.MOCK_STATE));const a=process.argv.slice(2);
if(a[0]==='api'){console.log(s.latest)}else if(a[0]==='release'&&a[1]==='view'){console.log(JSON.stringify({assets:s.assets}))}else if(a[0]==='release'&&a[1]==='upload'){if(a.includes('--clobber'))process.exit(1);fs.appendFileSync(process.env.MOCK_LOG,'upload\\n');for(const f of a.slice(5)){const name=p.basename(f);if(s.assets.some(x=>x.name===name))process.exit(2);s.assets.push({name,digest:'sha256:'+c.createHash('sha256').update(fs.readFileSync(f)).digest('hex')})}fs.writeFileSync(process.env.MOCK_STATE,JSON.stringify(s))}else process.exit(3);`,{mode:0o755});
 return {file,run:(mode='upload')=>spawnSync('bash',[script,mode,'v1.0.0',file],{env:{...process.env,PATH:`${dir}:${process.env.PATH}`,MOCK_STATE:state,MOCK_LOG:log},encoding:'utf8'}),log:()=>readFileSync(log,'utf8'),clean:()=>rmSync(dir,{recursive:true,force:true})};
}
const expected='sha256:'+createHash('sha256').update('expected').digest('hex');
for(const [name,assets,latest,mode,ok,calls] of [
 ['same bytes are idempotent',[{name:'asset.txt',digest:expected}],'v1.0.0','upload',true,0],
 ['different bytes refuse overwrite',[{name:'asset.txt',digest:'sha256:'+'0'.repeat(64)}],'v1.0.0','upload',false,0],
 ['missing asset uploads once',[],'v1.0.0','upload',true,1],
 ['check-only never uploads',[],'v1.0.0','check',true,0],
 ['older tag refused',[],'v2.0.0','upload',false,0],
 ['duplicate asset refused',[{name:'asset.txt',digest:expected},{name:'asset.txt',digest:expected}],'v1.0.0','upload',false,0],
])test(name,()=>{const f=fixture(assets,latest);try{const p=f.run(mode);assert.equal(p.status===0,ok,p.stderr);assert.equal(f.log().trim()?1:0,calls);}finally{f.clean()}});
