import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { profileRows, reasonText, iconPath, needsTailscaleSetup } from '../../quickshell/logic/launch-profile-view.mjs';

const t = s => s;
const routes = {
  ok: true, experimental: true,
  profiles: {
    safe: {name: 'Offline',kind: 'sandbox',target:''},
    tunnel: {name: 'VPN',kind: 'wireguard',target:'/trusted/tunnel.conf'},
    proxy: {name: 'Proxy',kind: 'proxy',target:'socks5://127.0.0.1:1080'},
    vm: {name: 'VM',kind: 'vm',target:'linux'},
    unknown: {name: 'Do not show',kind: 'shell',target:'x'}
  },
  profileStatus: {
    safe: {ready:true}, tunnel:{ready:false,reason:'tunnel'},
    proxy:{ready:true,reason:'proxy'}, vm:{ready:true}, unknown:{ready:true}
  }
};
test('profiles require positive readiness, known type, and explicit experiment',()=>{
  const rows=profileRows(routes,t);
  assert.deepEqual(rows.map(x=>x.id),['safe','proxy','vm','tunnel']);
  assert.equal(rows.find(x=>x.id==='proxy').label,'Proxy · app dependent');
  assert.equal(rows.find(x=>x.id==='tunnel').detail,'WireGuard route unavailable.');
  assert(profileRows({...routes,experimental:false},t).every(x=>!x.ready));
  assert(profileRows({...routes,profileStatus:{}},t).every(x=>!x.ready));
  assert.deepEqual(profileRows({ok:false},t),[]);
});
test('existing process never appears as reroutable and VM never masquerades as app launch',()=>{
  const rows=profileRows(routes,t,{appsOnly:true,running:true});
  assert.equal(rows.length,3);
  assert(rows.every(x=>!x.ready && x.detail==='Quit this app before changing its launch profile.'));
  assert.equal(reasonText('profile-stale', t),'Profile changed. Open the menu again.');
});

test('profile types have four distinct in-tree symbols', () => {
  const paths = ['proxy','wireguard','sandbox','vm'].map(iconPath);
  assert.equal(new Set(paths).size,4);
  for (const path of paths) assert(existsSync(new URL('../../quickshell/assets/icons/'+path, import.meta.url)));
});

test('only positively supported browsers can open a fresh separate VPN instance', () => {
  const readyVpn = {...routes, profileStatus: {...routes.profileStatus,tunnel:{ready:true}}};
  const rows = profileRows(readyVpn,t,{appsOnly:true,running:true,separateBrowser:true});
  const vpn = rows.find(row=>row.kind==='wireguard');
  assert(vpn.ready && vpn.freshBrowser && vpn.detail==='New browser profile · no existing cookies');
  assert(rows.filter(row=>row.kind!=='wireguard').every(row=>!row.ready && !row.freshBrowser));
  assert(profileRows(readyVpn,t,{appsOnly:true,running:true}).every(row=>!row.ready));
  assert(profileRows(routes,t,{appsOnly:true,running:true,separateBrowser:true}).every(row=>!row.ready));
  assert(profileRows(readyVpn,t,{separateBrowser:true}).every(row=>!row.freshBrowser));
});

test('blocked Tailscale rows retain specific reason for setup navigation', () => {
  const blocked = {
    ...routes,
    profiles: {tail: {name:'Ukr',kind:'tailscale',target:'100.64.0.2'}},
    profileStatus: {tail:{ready:false,reason:'tailscale-service'}}
  };
  const [row] = profileRows(blocked,t,{appsOnly:true});
  assert.equal(row.reason,'tailscale-service');
  assert.equal(row.detail,'The separate Tailscale service is not running.');
  assert(!row.ready);
  assert(needsTailscaleSetup([row]));
  assert(!needsTailscaleSetup([{...row,ready:true}]));
  assert(!needsTailscaleSetup([{...row,reason:'app-running'}]));
});
