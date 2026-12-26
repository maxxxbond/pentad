import { test } from "node:test";
import assert from "node:assert/strict";
import {capacityLayout, blocks, trace, nearestSample, sampleAt, groupColor, idleId, unattributedId, otherId, bytes} from "../../quickshell/logic/resource-inspector-visuals.mjs";

function snapshot(time, total=63.8, rows=[{id:"a", name:"Shotcut",cpu:48.2}, {id:"b",name:"Firefox",cpu:8.1}]) {
    return {time,cpu:{status:"ready",used:total,idle:100-total,unattributed:total-rows.reduce((sum,g)=>sum+g.cpu,0),groups:rows}};
}
test("capacity includes idle and unattributed, with area exact and no overlap", () => {
    const model = blocks(snapshot(1000).cpu);
    const rects = capacityLayout(model,480,264);
    assert.ok(rects.some(rect=>rect.id===idleId));
    assert.ok(rects.some(rect=>rect.id===unattributedId));
    assert.ok(Math.abs(rects.reduce((sum,rect)=>sum+rect.w*rect.h,0)-480*264)<1e-8);
    for(const a of rects) {
        assert.ok(Math.abs(a.w*a.h / (480*264)*100-a.cpu)<1e-9);
        for(const b of rects.filter(b=>b!==a)) {
            const overlap=Math.min(a.x+a.w,b.x+b.w)-Math.max(a.x,b.x);
            const vertical=Math.min(a.y+a.h,b.y+b.h)-Math.max(a.y,b.y);
            assert.ok(overlap<1e-8 || vertical<1e-8);
        }
    }
    assert.equal(capacityLayout([{id:idleId,cpu:100}],10,20)[0].w,10);
    assert.equal(capacityLayout([],10,20).length,0);
});
test("trace uses actual timestamp and splits gaps, retains whole capacity and stable colors", () => {
    const rows=[snapshot(5000),snapshot(6000),{time:7000,cpu:{status:"warming"}},snapshot(8000),snapshot(13000)];
    const data=trace(rows);
    assert.equal(data.start,-47000);
    assert.deepEqual(data.segments.map(s=>s.map(p=>p.time)),[[5000,6000],[8000],[13000]]);
    for(const part of data.segments) for(const sample of part)
        assert.ok(Math.abs(sample.values.reduce((a,b)=>a+b,0)-sample.used)<1e-8);
    assert.ok(data.series.includes(otherId) && data.series.includes(unattributedId));
    assert.equal(groupColor("a","#B6D59D","gray"),groupColor("a","#B6D59D","gray"));
    assert.equal(nearestSample(rows,11000),null);
    assert.equal(nearestSample(rows,7000),null);
    assert.equal(nearestSample(rows,5100).time,5000);
    assert.equal(sampleAt(rows,6000).time,6000);
    assert.equal(sampleAt(rows,999).time,13000);
    assert.equal(bytes(undefined),"—");
    assert.equal(bytes(1024,true),"1.0 KiB/s");
});

test("visible bands have distinct colors and retain the same slot through reordering", async () => {
    const {colorSlots}=await import("../../quickshell/logic/resource-inspector-visuals.mjs");
    const ids=["first","second","third","fourth","fifth","sixth","seventh"];
    const first=colorSlots(ids);
    assert.equal(new Set(first.map(entry=>entry.slot)).size,ids.length);
    const next=colorSlots(["second","first","sixth","fourth","eighth","third","seventh"],first);
    for(const entry of next.filter(entry=>entry.id!=="eighth"))
        assert.equal(entry.slot,first.find(old=>old.id===entry.id).slot);
    assert.equal(new Set(next.map(entry=>entry.slot)).size,ids.length);
});
