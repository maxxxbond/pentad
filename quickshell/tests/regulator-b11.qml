import QtQuick
import QtTest
import Quickshell
import qs.theme
import qs.features.system

// Actual compact AudioControls / BrightnessControls owner paths; fake in-memory devices and
// replies only, no audio server, brightness hardware, popup manager or configuration writes.
ShellRoot {
    id: root
    property TestEvent pointer: TestEvent {}
    property TestEvent keys: TestEvent {}
    property var checks: []
    property bool rtl: false
    property int audioSerial: 0
    property int brightnessSerial: 0
    property var audioCalls: []
    property var brightnessCalls: []
    readonly property string appearance: Quickshell.env("PENTAD_GALLERY_APPEARANCE") === "light" ? "light" : "dark"
    function check(name, passed) { checks.push({name:name,passed:passed===true}); }
    function findNamed(item,name) {
        if (!item) return null;
        if (item.objectName===name) return item;
        for (const child of item.children || []) { const found=findNamed(child,name); if (found) return found; }
        return null;
    }
    function focusVisible(item, expectedFallback) {
        const marker=findNamed(item,"regulatorMarker"), cue=findNamed(item,"regulatorKeyboardFocusCue");
        return item.visualFocus && marker && cue && (expectedFallback ? !marker.visible && cue.visible : marker.visible && !cue.visible);
    }
    function near(a,b) { return Math.abs(a-b)<0.015; }
    function device(kind,level,muted) { return {id:kind+"-fixture",label:kind==="output"?"Fixture speakers":"Fixture microphone",shortLabel:kind,volume:level,muted:muted}; }
    function audioState(outLevel=.61,inputLevel=.42,outMuted=false) {
        const output=device("output",outLevel,outMuted),input=device("input",inputLevel,false);
        return {kind:"ready",value:{output:output,input:input,outputs:[output],inputs:[input]}};
    }
    property QtObject fakeAudio: QtObject {
        property bool active: true
        property bool safeMode: false
        property var state: root.audioState()
        signal commandFinished(string requestId,var result)
        function setVolume(kind,value) {
            const id="audio-fixture-"+(++root.audioSerial);
            root.audioCalls=root.audioCalls.concat([{id:id,kind:kind,op:"volume",value:value}]);return id;
        }
        function toggleMute(kind) {
            const id="audio-fixture-"+(++root.audioSerial);
            root.audioCalls=root.audioCalls.concat([{id:id,kind:kind,op:"mute"}]);return id;
        }
        function setDefault(kind,id) { return "unused-fixture"; }
    }
    property QtObject fakeConfig: QtObject {
        property var documents: ({layout:{}})
        signal commandFinished(string requestId,var result)
    }
    property QtObject fakeServices: QtObject {
        readonly property var audio: root.fakeAudio
        readonly property var popups: null
        readonly property var config: root.fakeConfig
        function text(source,args) { return source; }
    }
    property QtObject fakeBrightness: QtObject {
        property bool active: true
        property bool safeMode: false
        property var state: ({kind:"ready",value:.5})
        property var operation: null
        signal commandFinished(string requestId,var result)
        function adjust(steps) {
            const id="brightness-fixture-"+(++root.brightnessSerial);
            root.brightnessCalls=root.brightnessCalls.concat([{id:id,steps:steps}]);return id;
        }
    }
    Component.onCompleted: Theme.resolve({appearance:root.appearance, accent:"#869677",fontFamily:"Geist",reducedMotion:true})
    FloatingWindow {
        visible: true
        implicitWidth: 400
        implicitHeight: 220
        minimumSize: Qt.size(400,220)
        maximumSize: minimumSize
        color: Theme.tokens.surface
        Rectangle {
            id: fixtureCanvas
            anchors.fill: parent
            color: Theme.tokens.surface
        Column {
            x:16; y:16; width:368; spacing:8
            AudioControls {
                id: audio
                width: parent.width; height: implicitHeight
                services: root.fakeServices
                compact: true
                layoutManaged: true
                boundedRegulatorPreview: true
                LayoutMirroring.enabled: root.rtl
                LayoutMirroring.childrenInherit: true
            }
            BrightnessControls {
                id: brightness
                width: parent.width; height: implicitHeight
                compact: true; layoutManaged: true
                brightness: root.fakeBrightness
                services: root.fakeServices
                boundedRegulatorPreview: true
                LayoutMirroring.enabled: root.rtl
                LayoutMirroring.childrenInherit: true
            }
        }
        }
    }
    function captureAndFinish() {
        const path=Quickshell.env("PENTAD_ARTIFACT_PATH");
        if (!path) { finish(); return; }
        const started=fixtureCanvas.grabToImage(result=>{
            root.check("native-component-raster-saved",result.saveToFile(path));
            root.finish();
        });
        if (!started) { root.check("native-component-raster-saved",false); root.finish(); }
    }
    function finish() {
        console.log("PENTAD_TEST "+JSON.stringify({status:checks.every(c=>c.passed)?"pass":"fail",checks:checks}));
        Qt.quit();
    }
    Timer {
        interval:200;running:true
        onTriggered: {
            const out=audio.compactOutputSlider,mic=audio.compactInputSlider,bri=brightness.brightnessSlider;
            root.check("actual-output-mic-brightness-use-shared-preview",out.regulatorActive&&mic.regulatorActive&&bri.regulatorActive);
            root.check("audio-48dp-actions-and-224dp-approx-rail",out.regulatorLayout.leading.width===48&&out.regulatorLayout.trailing.width===48
                && out.regulatorLayout.rail.width>=220&&out.regulatorLayout.rail.width<=224&&bri.regulatorLayout.trailing.width===0);
            root.check("requested-native-appearance-and-bundled-font",Theme.config.appearance===root.appearance
                && Theme.geist.status===FontLoader.Ready && Theme.geist.name.indexOf("Geist")>=0);
            out.forceActiveFocus(Qt.TabFocusReason);
            root.check("normal-keyboard-focus-marker-visible",root.focusVisible(out,false));
            root.check("native-font-readout-weight-and-fixed-optical-baseline",out.regulatorValueInkWidth>0&&out.regulatorValueBaseline>0
                && out.regulatorValueBaseline<48);
            const g=out.regulatorLayout;
            const x=g.rail.x+g.rail.width/2;
            root.pointer.mousePress(out,x,24,Qt.LeftButton,Qt.NoModifier,0);
            root.check("relative-press-does-not-jump",root.near(out.value,.61)&&root.audioCalls.length===0);
            root.pointer.mouseMove(out,x+g.travel*.1,24,0,Qt.LeftButton,Qt.NoModifier);
            root.pointer.mouseRelease(out,x+g.travel*.1,24,Qt.LeftButton,Qt.NoModifier,0);
            root.check("relative-drag-uses-bounded-lane",root.near(audio.outputDesired,.71)&&root.near(out.confirmedValue,.61)
                && root.audioCalls.length>0&&root.audioCalls[root.audioCalls.length-1].kind==="output");
            root.fakeAudio.state=root.audioState(.71);
            root.fakeAudio.commandFinished(audio.outputVolumeRequest,{ok:true});
            out.forceActiveFocus(Qt.TabFocusReason);
            root.keys.keyClick(Qt.Key_Home,Qt.NoModifier,0);
            root.check("keyboard-home-requests-real-output-owner",root.near(audio.outputDesired,0)&&out.visualFocus);
            root.fakeAudio.commandFinished(audio.outputVolumeRequest,{ok:false,reason:"fixture-error"});
            root.check("error-status-kept-on-actual-owner",audio.error!==""&&out.label.indexOf("fixture-error")>=0);
            bri.handleWheel({pixelDelta:{y:40},angleDelta:{y:0},accepted:false});
            root.check("brightness-wheel-preserves-5-percent-backend-step",root.brightnessCalls.length===1&&root.brightnessCalls[0].steps===1);
            root.fakeBrightness.state={kind:"ready",value:.55};
            root.fakeBrightness.commandFinished(brightness.pendingRequestId,{ok:true,value:.55});
            root.check("brightness-minimum-not-volume-zero",bri.from===.01&&bri.to===1);
            // Focus the actual long error labels, not a synthetic independent slider.
            out.forceActiveFocus(Qt.TabFocusReason);
            root.check("error-keyboard-focus-survives-covered-marker",root.focusVisible(out,true));
            audio.error="";
            root.fakeAudio.state=root.audioState(.03,.42,true);
            out.forceActiveFocus(Qt.TabFocusReason);
            root.check("muted-keyboard-focus-survives-covered-marker",root.focusVisible(out,true));
            brightness.error="Could not change brightness (fixture-error)";
            root.fakeBrightness.state={kind:"ready",value:.03};
            bri.forceActiveFocus(Qt.TabFocusReason);
            root.check("brightness-label-keyboard-focus-survives-covered-marker",root.focusVisible(bri,true));
            root.rtl=true;
            Qt.callLater(() => {
                root.check("rtl-lane-mirrors-action-slots",out.mirrored&&out.regulatorLayout.leading.x===320
                    && out.regulatorLayout.trailing.x===0&&out.positionAt(out.regulatorLayout.rail.x+3)>.99);
                root.fakeAudio.state={kind:"unavailable",reason:"fixture"};
                root.check("unknown-stays-unknown-and-disabled",!out.valueKnown&&!out.enabled&&out.regulatorFill.solid===0);
                root.check("disabled-no-keyboard-cue",!root.findNamed(out,"regulatorKeyboardFocusCue").visible);
                root.rtl=false;
                root.fakeAudio.state=root.audioState(.03,.42,true);
                bri.forceActiveFocus(Qt.TabFocusReason);
                Qt.callLater(root.captureAndFinish);
            });
        }
    }
}
