import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {radioControlState,wifiControlState} from '../../quickshell/logic/network.mjs';
import {wifiTileState,actionForTile} from '../../quickshell/logic/quick-settings.mjs';
const t=x=>x;
const snapshot=(value={})=>({kind:'ready',value:{devices:[{type:'wifi',connected:false}],wifiHardwareEnabled:true,wifiEnabled:true,accessPoints:[],primary:'none',connected:false,connectivity:'none',...value}});
const compare=(s,op,expected)=>{
 const wifi=wifiControlState(s,op);const tile=wifiTileState(s,t,op);
 assert.equal(wifi.state,expected); assert.equal(tile.active,wifi.active);assert.equal(tile.available,wifi.available||wifi.pending);
 assert.equal(actionForTile('network',{...tile,pending:wifi.pending})?.enabled,wifi.available ? !wifi.active : undefined);
 return wifi;
};
test('no adapter: Ethernet and global NM radio do not imply active Wi-Fi',()=>{
 const s=snapshot({devices:[{type:'wired',connected:true}],connected:true,primary:'wired',connectivity:'limited'});
 const w=compare(s,null,'unavailable');assert.equal(w.reason,'no-adapter');assert.equal(w.active,false);assert.equal(w.connectivityCaption,'');assert.equal(wifiTileState(s,t).subtitle,'No adapter');
});
test('unknown differs from absent, hardware blocked, and service unavailable',()=>{
 let w=compare(snapshot({devices:null}),null,'unavailable');assert.equal(w.reason,'state-unknown');
 w=compare(snapshot({wifiHardwareEnabled:null}),null,'unavailable');assert.equal(w.reason,'state-unknown');
 w=compare(snapshot({wifiHardwareEnabled:false}),null,'unavailable');assert.equal(w.reason,'hardware-blocked');
 w=compare(snapshot({wifiEnabled:null}),null,'unavailable');assert.equal(w.reason,'state-unknown');
 w=compare({kind:'unavailable',reason:'service-missing'},null,'unavailable');assert.equal(w.reason,'service-unavailable');
});
test('real adapter can switch radio even if only Ethernet is connected',()=>{
 const s=snapshot({devices:[{type:'wifi',connected:false},{type:'wired',connected:true}],connected:true,primary:'wired',connectivity:'limited'});
 let w=compare(s,null,'on');assert.equal(w.active,true);assert.equal(w.connectivityCaption,'');assert.equal(wifiTileState(s,t).subtitle,'Not connected');
 s.value.wifiEnabled=false;w=compare(s,null,'off');assert.equal(w.active,false);assert.equal(wifiTileState(s,t).subtitle,'');
});
test('global limited/portal caption is only scoped to sole connected Wi-Fi',()=>{
 const s=snapshot({devices:[{type:'wifi',connected:true}],connected:true,primary:'wifi',connectivity:'limited',accessPoints:[{connected:true,name:'Studio'}]});
 let w=compare(s,null,'on');assert.equal(w.connectedName,'Studio');assert.equal(w.connectivityCaption,'Connected · limited internet');
 s.value.connectivity='portal';assert.equal(wifiControlState(s).connectivityCaption,'Sign in to the network');
 s.value.devices.push({type:'wired',connected:true});s.value.primary='unknown';assert.equal(wifiControlState(s).connectivityCaption,'');
 s.value.primary='wifi';assert.equal(wifiControlState(s).connectivityCaption,'');
});
test('pending preserves last confirmed state, not target; all actions blocked until confirmation',()=>{
 const s=snapshot({wifiEnabled:null});let op={kind:'wifi',target:false,previousWifiEnabled:true};let w=compare(s,op,'pending');assert.equal(w.active,true);assert.equal(wifiTileState(s,t,op).subtitle,'In progress');assert.equal(w.connectivityCaption,'');
 op={kind:'wifi',target:true,previousWifiEnabled:false};s.value.wifiEnabled=true;w=compare(s,op,'pending');assert.equal(w.active,false);
 compare(s,null,'on');s.value.wifiEnabled=false;compare(s,null,'off');
});
test('failure follows actual readback, not desired target; removal wins over pending',()=>{
 const s=snapshot({wifiEnabled:null});const op={kind:'wifi',target:true,previousWifiEnabled:false};compare(s,op,'pending');compare(s,null,'unavailable');
 s.value.wifiEnabled=false;compare(s,null,'off');s.value.devices=[];const removed=compare(s,op,'unavailable');assert.equal(removed.active,false);assert.equal(removed.pending,false);
});
test('portable state mapping retains different visual shapes',()=>{
 assert.deepEqual(radioControlState(false,true),{state:'off',active:false,available:true,pending:false});
 assert.deepEqual(radioControlState(true,false),{state:'unavailable',active:false,available:false,pending:false});
 assert.deepEqual(radioControlState(null,true,true,true),{state:'pending',active:true,available:false,pending:true});
});
// Regression guard that the actual entrypoint consumers use the shared logic (not native UI execution).
test('Settings switch, drawer, tile and service are wired to state contract and guarded writes',()=>{
 const read=p=>readFileSync(new URL(`../../quickshell/${p}`,import.meta.url),'utf8');
 for(const source of ['features/settings/SettingsDevicePanel.qml','features/system/NetworkControls.qml','features/system/QuickSettingsDetails.qml','features/system/QuickTiles.qml'])assert.match(read(source),/NetworkLogic\.wifiControlState\(/);
 assert.match(read('features/settings/SettingsDevicePanel.qml'),/requestedEnabled:[^\n]*wifiCard\.wifi\.available/);
 assert.match(read('features/system/NetworkControls.qml'),/visible: !root\.instrument && root\.wifi\.connectivityCaption !== ""/);
 assert.match(read('services/Network.qml'),/!nativeBackend\.devices\.values\.some\(device => device\.type === DeviceType\.Wifi\)/);
});
