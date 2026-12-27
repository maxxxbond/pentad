pragma ComponentBehavior: Bound
import QtQml
import Quickshell.Io
import "../logic/greeter-appearance.mjs" as Rules

// No general command interface: an explicit Settings confirmation freezes a fixed
// appearance request; the separate module invokes the distro administrator challenge.
QtObject {
    id: root
    property bool preview: false
    property bool safeMode: false
    property bool installed: preview
    property bool checking: false
    property bool busy: false
    property string status: ""
    property var plan: null
    property string operation: ""
    readonly property bool confirming: plan !== null
    function probe() {
        if (preview || safeMode || checking || busy) return;
        checking=true;
        probeProcess.running=true;
    }
    function prepare(tokens,path,fill,timeFormat) {
        if (!installed || safeMode || busy || confirming) return false;
        const next=Rules.publishPlan(tokens,path,fill,timeFormat);
        if (!next) {status="invalid";return false;}
        plan=next;operation="publish";status="";return true;
    }
    function prepareRollback() {
        if (!installed || safeMode || busy || confirming) return false;
        plan=Rules.rollbackPlan();operation="rollback";status="";return true;
    }
    function cancel() {
        plan=null;operation="";
    }
    function confirm() {
        if (!confirming || busy || safeMode) return false;
        const argv=plan.argv;
        cancel();
        if (preview) { status="preview";return true; }
        busy=true;status="";
        publishProcess.command=argv;
        publishProcess.running=true;
        return true;
    }
    property Process probeProcess: Process {
        command:["/usr/bin/test","-x","/usr/bin/pentad-greeter-sync"]
        onExited:function(code) { root.checking=false;root.installed=code===0; }
    }
    property Process publishProcess: Process {
        onExited:function(code) {
            root.busy=false;
            root.status=code===0?"success":code===126||code===130?"cancelled":code===3?"uncertain":"failed";
        }
        onRunningChanged: if(!running && root.busy) Qt.callLater(function() {
            if(!root.publishProcess.running && root.busy){root.busy=false;root.status="failed";}
        })
    }
}
