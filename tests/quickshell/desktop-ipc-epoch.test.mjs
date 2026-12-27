import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFileSync } from 'node:fs';
import * as CompositorLogic from '../../quickshell/logic/compositor.mjs';
import * as Sway from '../../quickshell/logic/compositor-sway.mjs';
import * as Mango from '../../quickshell/logic/compositor-mango.mjs';

const source = readFileSync(new URL('../../quickshell/services/CompositorIpc.qml', import.meta.url), 'utf8');
const methods = source.match(/^    function \w+\(.*?\{(?:[^\n]*\}$|[\s\S]*?^    \}$)/gm).join('\n');
const ready = source.match(/readonly property bool activationReady: ([\s\S]*?)\n\n/)[1];
const tree = pid => ({ type: 'root', nodes: [{ type: 'output', name: 'DP-1', active: true,
    current_workspace: '1', nodes: [{ type: 'workspace', num: 1, name: '1', nodes: [
        { type: 'con', id: 22, pid, app_id: 'editor', name: 'project', nodes: [] }] }] }] });
const monitors = [{name:'DP-1',active:true,tags:[{index:1,is_active:true}]}];
const clients = pid => [{id:22,pid,appid:'editor',title:'project',monitor:'DP-1',tags:[1]}];

// Run the actual service methods, not a second implementation of the generation/queue policy.
// tests/tooling/workspace_activation_qt.py also drives the real QML signal wiring.
function fixture(kind) {
    const timer = {start(){},restart(){},stop(){}};
    const c = vm.createContext({ CompositorLogic, Sway, Mango, kind, active:true, safeMode:false,
        sway:kind==='sway',mango:kind==='mango',niri:false,swayPhase:'offline',mangoPhase:'offline',
        ipcGeneration:0,swayRevision:0,mangoMonitorStarted:false,mangoClientStarted:false,mangoSerial:0,
        mangoMonitors:null,mangoClients:null,mangoFocus:{},signature:'',queue:[],
        model:CompositorLogic.createDesktopModel(),monitors:{values:[]},workspaces:{values:[]},
        toplevels:{values:[]},runner:{running:false},mangoMonitorsNow:{which:'monitors'},
        mangoClientsNow:{which:'clients'},swayTree:{running:false},swayRetry:timer,swaySettle:timer,
        mangoRetry:timer,restart:timer,Qt:{callLater(){}},rawEvent(){} });
    c.root=c;
    vm.runInContext(methods,c);
    Object.defineProperty(c,'activationReady',{get:()=>vm.runInContext(ready,c)});
    const start = () => kind === 'sway' ? c.beginSwayStream() : (c.beginMangoStream('monitors'),c.beginMangoStream('clients'));
    const end = () => kind === 'sway' ? c.endSwayStream() : c.endMangoStream();
    function publish(generation,pid) {
        if (kind === 'sway') return c.acceptSwayTree(generation,c.swayRevision,JSON.stringify(tree(pid)));
        c.acceptMangoInitial('monitors',generation,JSON.stringify(monitors));
        c.acceptMangoInitial('clients',generation,JSON.stringify(clients(pid))); c.flushPublish();
    }
    return {c,start,end,publish};
}

for (const kind of ['sway','mango']) {
    test(kind + ': retain the visual desktop but reject stale snapshots, recycled IDs and pending focus', () => {
        const {c,start,end,publish}=fixture(kind);
        start(); const first=c.ipcGeneration; publish(first,40);
        const old=c.findToplevel('0x16'); assert.equal(old.lastIpcObject.pid,40);
        c.runner.running=true; assert.equal(c.focusWindow('0x16'),true);
        end(); start(); const second=c.ipcGeneration; assert.ok(second>first);
        publish(first,40); assert.equal(c.activationReady,false);
        assert.equal(c.findToplevel('0x16'),old,'old desktop is still paintable');
        assert.equal(c.focusWindow('0x16'),false);
        publish(second,942); assert.equal(c.activationReady,true);
        const fresh=c.findToplevel('0x16'); assert.notEqual(fresh,old); assert.equal(fresh.lastIpcObject.pid,942);
        c.runner.running=false; c.runNext(); assert.equal(c.runner.command,undefined);
        assert.equal(c.focusWindow('0x16'),true);
        assert.deepEqual(c.runner.command,(kind==='sway'?Sway:Mango).focusWindowCommands('0x16')[0]);
    });
}
