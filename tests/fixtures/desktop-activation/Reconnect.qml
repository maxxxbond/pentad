import QtQuick
import "services" as Services
import "logic/window-activation.mjs" as Activation

// Real Compositor/CompositorIpc/Hyprland and JS identity tracker, with deterministic
// snapshots and a fake Quickshell.Io.Process at the IPC boundary (no live desktop).
QtObject {
    id: root
    property Services.Compositor desktop: Services.Compositor { preview: false }
    property Services.Hyprland service: Services.Hyprland { preview: false; compositor: root.desktop }
    readonly property var ipc: desktop.ipc
    function check(ok, why) { if (!ok) throw new Error(why) }
    function finish(proc, data) {
        check(proc.running, 'unexpected snapshot reply')
        proc.stdout.text = JSON.stringify(data)
        proc.exited(0, 0)
        proc.running = false
    }
    function picked() {
        const windows = Activation.liveWindows(service.activationSnapshot())
        return windows && windows.find(w => w.address === '0x16')
    }
    function sent() { return ipc.runner.history.filter(cmd => cmd[0] !== 'fixture') }
    function hold() {
        check(ipc.run([['fixture', 'busy']]), 'hold runner')
        check(ipc.runner.running, 'runner is busy')
    }
    function release() { ipc.runner.running = false; ipc.runNext() }
    function tree(title, pid) {
        return {type:'root', nodes:[{type:'output',name:'DP-1',active:true,current_workspace:'7',
            rect:{x:0,y:0,width:1920,height:1080}, nodes:[{type:'workspace',id:10,num:7,name:'7',
                nodes:[{id:22,type:'con',app_id:'editor',pid:pid,name:title,nodes:[]}],floating_nodes:[]}]}]}
    }
    function sway() {
        const sub = ipc.swayStream, read = ipc.swayTree
        sub.started()
        finish(read, tree('old project', 40))
        const old = picked()
        check(old && old.workspace === '7', 'old project identity')
        hold()
        check(service.activateWindow(old) && ipc.queue.length === 1, 'focus waiting for runner')
        ipc.readSwayTree()
        sub.running = false
        check(!picked() && !service.activateWindow(old), 'old desktop denied on disconnect')
        ipc.restart.stop(); sub.running = true; sub.started()
        check(!desktop.activationReady && !service.activateWindow(old), 'new subscription without a tree')
        finish(read, tree('retired reply', 40))
        check(!desktop.activationReady && !picked(), 'late previous-generation tree discarded')
        ipc.swayTreeIdle()
        finish(read, tree('new project', 942))
        const fresh = picked()
        check(fresh && fresh.instanceId !== old.instanceId, 'reused con_id gets a new identity')
        check(!service.activateWindow(old), 'stale reference denied after fresh publication')
        release()
        check(sent().length === 0, 'old queued focus did not reach new con_id')
        check(service.activateWindow(fresh), 'fresh reference accepted')
        release()
        check(JSON.stringify(sent()) === JSON.stringify([['swaymsg','--','[con_id=22] focus']]), 'one direct command')

        // No reconnect. Close/open events coalesce, even with identical title/PID and row data.
        hold()
        check(service.activateWindow(fresh), 'queue current focus')
        ipc.readSwayTree()
        sub.stdout.read(JSON.stringify({change:'close',container:{id:22}}))
        sub.stdout.read(JSON.stringify({change:'new',container:{id:22}}))
        release()
        check(!desktop.activationReady && sent().length === 1, 'block while changes await a new tree')
        finish(read, tree('new project', 942))
        check(!desktop.activationReady, 'pre-close reply cannot satisfy a post-close revision')
        ipc.readSwayTree()
        finish(read, tree('new project', 942))
        ipc.runNext()
        check(picked().instanceId !== fresh.instanceId && sent().length === 1, 'coalesced id reuse drops old focus')
        // Missing close event but an observed different owner still retires the original.
        const newOwner = picked()
        hold(); check(service.activateWindow(newOwner), 'queue before process replacement')
        sub.stdout.read(JSON.stringify({change:'new',container:{id:22}}))
        ipc.readSwayTree(); finish(read, tree('same container, new owner', 401))
        release()
        check(picked().instanceId !== newOwner.instanceId && sent().length === 1, 'PID replacement dropped')
    }
    function mango() {
        const ms = ipc.mangoMonitorStream, cs = ipc.mangoClientStream
        const mr = ipc.mangoMonitorsNow, cr = ipc.mangoClientsNow
        const monitors = [{name:'DP-1',active:true,width:1920,height:1080,tags:[{index:7,is_active:true,client_count:1}]}]
        const clients = pid => [{id:22,appid:'editor',title:'Doc',pid:pid,monitor:'DP-1',tags:[7]}]
        ms.started(); cs.started()
        // The watches may supply both snapshots before either initial read completes.
        ms.stdout.read(JSON.stringify(monitors)); cs.stdout.read(JSON.stringify(clients(40)))
        ipc.flushPublish()
        const old = picked(); check(old && old.workspace === '7', 'live Mango reference')
        hold(); check(service.activateWindow(old), 'queue Mango focus')
        cs.running = false
        check(!picked(), 'one ended stream invalidates both')
        ipc.restart.stop(); ms.running = true; cs.running = true; ms.started(); cs.started()
        finish(mr, monitors); finish(cr, clients(40))
        check(!desktop.activationReady && !service.activateWindow(old), 'late initial reads cannot satisfy new epoch')
        ipc.readMangoInitial()
        cs.stdout.read(JSON.stringify(clients(942)))
        finish(cr, clients(40)) // older one-shot within this epoch cannot overwrite a watch result
        ipc.flushPublish(); check(!desktop.activationReady, 'need both fresh streams')
        finish(mr, monitors); ipc.flushPublish()
        const fresh = picked()
        check(fresh && fresh.instanceId !== old.instanceId && ipc.findToplevel('0x16').lastIpcObject.pid === 942, 'new Mango instance')
        release(); check(sent().length === 0 && !service.activateWindow(old), 'never send retired focus')
        check(service.activateWindow(fresh), 'fresh Mango focus accepted')
        release()
        check(JSON.stringify(sent()) === JSON.stringify([['mmsg','dispatch','focusid','client,22']]), 'single Mango command')
        hold(); check(service.activateWindow(fresh), 'enqueue')
        cs.stdout.read('[]'); cs.stdout.read(JSON.stringify(clients(942)))
        release(); check(!desktop.activationReady && sent().length === 1, 'pending coalesced watch')
        ipc.flushPublish(); ipc.runNext()
        check(picked().instanceId !== fresh.instanceId && sent().length === 1, 'same PID and ID after close is a new window')
    }
    function valuesChanged() {
        const old = picked()
        const previous = ipc.findToplevel('0x16')
        // Simulate native ObjectModel.valuesChanged without a raw compositor event or desktop
        // change. Cache is populated and not otherwise dirty; activation happens in this turn.
        ipc.toplevels.values = [Object.assign({}, previous)]
        check(service.overviewCache.identityQueued && !service.overviewCache.dirty, 'native notice before deferred sync')
        const count = sent().length
        check(!service.activateWindow(old) && sent().length === count, 'reject cached native reference immediately')
        check(picked().instanceId !== old.instanceId, 'native reference regenerated')
    }
    function verify(which) {
        try {
            if (which === 'sway') sway()
            else mango()
            valuesChanged()
            return 'ok'
        } catch (error) { return String(error) + '\n' + error.stack }
    }
}
