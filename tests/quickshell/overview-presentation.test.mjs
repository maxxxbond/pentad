import test from 'node:test';
import assert from 'node:assert/strict';
import { boardSpaces, isGameWindow, isPlaySpace, overviewCaptureIds, overviewWindowIds, overviewWorkspaceIds, retainCaptureIds, workspaceGame } from '../../quickshell/logic/overview-presentation.mjs';

test('delegate keys depend only on valid unique window lifetimes, not mutable geometry or address alone', () => {
    assert.deepEqual(overviewWindowIds([{instanceId:'old',address:'0x1',x:0},{instanceId:'two',x:1}]),['old','two']);
    assert.deepEqual(overviewWindowIds([{instanceId:'old',address:'0x1',x:500},{instanceId:'two',x:2}]),['old','two']);
    assert.deepEqual(overviewWindowIds([{instanceId:'new',address:'0x1'},{instanceId:'new'},{}]),['new']);
});

test('game spaces use existing game recognition, retain their names and remain reachable outside the page', () => {
    const game={instanceId:'game',workspaceId:'9000',title:'ASTRONEER',appClass:'steam_app_361420'};
    assert.deepEqual(workspaceGame({id:'9000'},[game]),{title:'ASTRONEER',instanceId:'game'});
    assert.equal(workspaceGame({id:'9000'},[{...game,pinned:true}]),null);
    assert.equal(workspaceGame({id:'2'},[{appClass:'steam',title:'Steam',fullscreen:true}]),null);
    assert.equal(workspaceGame({id:'3'},[{appClass:'firefox',fullscreen:true}]),null);
    assert.equal(workspaceGame({id:'4'},[{appClass:'vlc',fullscreen:true}]),null);
    assert.equal(workspaceGame({game:true,displayName:'CS2'},[]).title,'CS2');
    const spaces=[{id:'1'},{id:'9000'},{id:'special:music'}];
    assert.deepEqual(overviewWorkspaceIds(['1','2'],spaces,[game]),['1','2','9000','special:music']);
    assert.deepEqual(overviewWorkspaceIds(['9000'],spaces,[game]),['9000','special:music']);
});

test('capture budget covers rail screenshots, prioritizes dragged and selected windows, excludes pins', () => {
    const clients=Array.from({length:30},(_,i)=>({instanceId:'w'+i,workspaceId:String(i%4+1)}));
    clients.push({instanceId:'pin',workspaceId:'1',pinned:true});
    const ids=overviewCaptureIds(clients,'1',['1','2','3','4'],'w28','w29');
    assert.equal(ids.length,20);
    assert.deepEqual(ids.slice(0,2),['w29','w28']);
    for(const id of ['1','2','3','4']) assert.ok(ids.some(key=>clients.find(c=>c.instanceId===key).workspaceId===id));
    assert.equal(ids.includes('pin'),false);
    assert.equal(new Set(ids).size,ids.length);
    assert.deepEqual(overviewCaptureIds([],'1',['1'],null,null),[]);
});

test('session cache retains previous page stills and never reuses an old window lifetime', () => {
    assert.deepEqual(retainCaptureIds(['next'],['old'],['next','old']),['next','old']);
    assert.deepEqual(retainCaptureIds(['next'],['old','next'],['next']),['next']);
    assert.deepEqual(retainCaptureIds(['address-reused-new'],['address-reused-old'],['address-reused-new']),['address-reused-new']);
    assert.deepEqual(retainCaptureIds(['a','b'],['c'],['a','b','c'],2),['a','b']);
});

test('the board shows occupied and on-screen workspaces in order and sets Play spaces apart', () => {
    const game={instanceId:'game',workspaceId:'9000',appClass:'steam_app_361420',fullscreen:true};
    const clients=[{instanceId:'a',workspaceId:'3'},{instanceId:'b',workspaceId:'1'},game,
        {instanceId:'pin',workspaceId:'7',pinned:true},{instanceId:'m',workspaceId:'special:music'},
        {instanceId:'lost',workspaceId:'named:gone'}];
    const workspaces=[{id:'1'},{id:'2'},{id:'3'},{id:'5',active:true},{id:'9000'},{id:'special:music'}];
    assert.deepEqual(boardSpaces(workspaces,clients,['2']),
        {spaces:['1','2','3','5','special:music'],games:['9000'],newId:'4',newPlayId:'9001'});
    assert.deepEqual(boardSpaces([],[],[]),{spaces:[],games:[],newId:'1',newPlayId:'9000'});
    assert.deepEqual(boardSpaces([{id:'1'}],[],['1']),{spaces:['1'],games:[],newId:'2',newPlayId:'9000'});
});

test('a workspace is a Play space only when a game owns it', () => {
    const game={appClass:'steam_app_1',fullscreen:false};
    assert.equal(isPlaySpace({id:'4'},[game]),true,'a workspace of games only');
    assert.equal(isPlaySpace({id:'4'},[game,{appClass:'firefox'}]),false,'a windowed game beside other windows');
    assert.equal(isPlaySpace({id:'4'},[{...game,fullscreen:true},{appClass:'firefox'}]),true,'a fullscreen game');
    assert.equal(isPlaySpace({id:'4'},[{appClass:'vlc',fullscreen:true}]),false,'fullscreen alone is not a game');
    assert.equal(isPlaySpace({id:'4'},[{...game,pinned:true}]),false);
    assert.equal(isPlaySpace({game:true},[]),true);
    assert.equal(isPlaySpace({id:'9003'},[{appClass:'firefox'}]),true,'a Play space keeps its column whatever was dropped on it');
    assert.equal(isPlaySpace({id:'9003',special:true},[]),false);
});

test('the dragged window is offered a Play space only when it is a game', () => {
    assert.equal(isGameWindow({appClass:'steam_app_1'}),true);
    assert.equal(isGameWindow({appClass:'firefox'}),false);
    assert.equal(isGameWindow(null),false);
});
