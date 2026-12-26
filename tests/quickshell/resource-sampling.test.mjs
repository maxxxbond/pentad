import test from 'node:test';
import assert from 'node:assert/strict';
import { appendReport, decodeReport, streamKey, knownCards } from '../../quickshell/logic/resource-sampling.mjs';

const sample = {version:1,time:0,cpu:{status:'warming',groups:[]},ram:{status:'ready',processes:[]},network:{status:'warming',interfaces:[]}};
test('only an exact card can start a GPU reader; other gauges share one system reader', () => {
    for (const route of ['cpu','ram','network']) assert.equal(streamKey(route), 'system');
    for (const route of ['gpu','gpu:1','gpu:card0/driver','gpu:card1-DP-1','','pid','network:eth0']) assert.equal(streamKey(route),'');
    assert.equal(streamKey('gpu:card17'),'card17');
});
test('never route GPU B reports to A or accept incompatible, corrupt or unbounded reports', () => {
    const gpu = {version:1,time:2,deviceId:'card1',status:'unavailable',rows:[]};
    assert.deepEqual(decodeReport(JSON.stringify(gpu),'card1'),gpu);
    assert.deepEqual(decodeReport(JSON.stringify(sample),'system'),sample);
    for(const [msg,key] of [[gpu,'card0'],[gpu,'system'],[sample,'card1'],[{...gpu,version:2},'card1'],[{...sample,time:-1},'system'],
        [{...sample,cpu:{status:'ready',groups:Array(17).fill({})}},'system']])
        assert.equal(decodeReport(JSON.stringify(msg),key),null);
    assert.equal(decodeReport('{','system'),null);
    assert.equal(decodeReport('a'.repeat(512 * 1024 + 1),'system'),null);
});
test('history bounded by both time and count; pause gaps and backward clock do not invent samples', () => {
    let rows = [];
    for(let i=0;i<200;++i) rows = appendReport(rows,{time:i});
    assert.equal(rows.length,61);
    assert.equal(appendReport(rows,{time:199}),rows);
    rows=appendReport(rows,{time:33000});
    assert.equal(rows.length,61);
    rows=appendReport(rows,{time:70000});
    assert.deepEqual(rows,[{time:33000},{time:70000}]);
    assert.deepEqual(appendReport(rows,{time:50}),[{time:50}]);
});

test('separate card inventory preserves exact fdinfo-only devices and does not resurrect unplugged cards', () => {
    const measured = [{id:'card9',load:.12},{id:'card3',load:.40}];
    assert.deepEqual(knownCards(['card3','card3','card7','card9-DP-1'],measured),
        [measured[1],{id:'card7',load:null,memory:null}]);
    assert.deepEqual(knownCards([],measured),[]);
    assert.deepEqual(knownCards(null,measured),measured);
});
