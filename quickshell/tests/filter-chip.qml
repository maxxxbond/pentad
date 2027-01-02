import QtQuick
import QtTest
import Quickshell
import qs.theme
import qs.components

ShellRoot {
    id: root
    property TestEvent pointer: TestEvent {}
    property int requests: 0
    property int fixedRequests: 0
    property int disabledRequests: 0
    property string chosen: "all"
    property bool multiSelected: false
    property string appearance: Quickshell.env("PENTAD_GALLERY_APPEARANCE") === "light" ? "light" : "dark"
    property bool reduced: Quickshell.env("PENTAD_GALLERY_REDUCED_MOTION") === "1"
    Component.onCompleted: Theme.resolve({appearance: appearance, accent: "#869677", fontFamily: "Geist", reducedMotion: reduced})

    FloatingWindow {
        id: window
        visible: true
        screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
        implicitWidth: 420; implicitHeight: 320
        color: Theme.tokens.surface
        Item {
            id: content
            anchors.fill: parent
            Column {
                x: 16; y: 16; width: 320; spacing: 12
                Flow {
                    id: chips
                    width: parent.width; spacing: Metrics.space1
                    PentadFilterChip { id: allChip; text: "All"; count: 1; selected: root.chosen === "all"; onActivated: {root.chosen="all";root.requests++} }
                    PentadFilterChip { id: files; text: "Files"; count: 0; showZeroCount: false; selected: root.chosen === "files"; onActivated: {root.chosen="files";root.requests++} }
                    PentadFilterChip { id: photos; text: "Photos"; count: 0; showZeroCount: false; selected: root.chosen === "photos"; onActivated: {root.chosen="photos";root.requests++} }
                    PentadFilterChip { id: links; text: "Links"; count: 1; selected: root.chosen === "links"; onActivated: {root.chosen="links";root.requests++} }
                    PentadFilterChip { id: notes; text: "Text"; count: 0; showZeroCount: false; selected: root.chosen === "text"; onActivated: {root.chosen="text";root.requests++} }
                }
                Row {
                    spacing: 4
                    PentadFilterChip { id: multi; text: "Photos"; selectionMode: "multi"; selected: root.multiSelected; onActivated: root.multiSelected=!root.multiSelected }
                    PentadFilterChip { id: fixedChip; text: "Pinned"; selected: true; onActivated: root.fixedRequests++ }
                    PentadFilterChip { id: disabled; text: "Disabled"; enabled: false; onActivated: root.disabledRequests++ }
                }
                PentadFilterChip { id: longChip; width: 136; text: "Dateien auf jedem verbundenen Gerät"; count: 15432 }
                PentadFilterChip { id: narrow; width: 24; text: "Long label"; count: 1024 }
                PentadFilterChip { id: rtl; text: "Links"; count: 0; LayoutMirroring.enabled: true; externalFocus: true }
            }
        }
    }
    Timer {
        interval: 100; running: true
        onTriggered: {
            function positions() { return [allChip,files,photos,links,notes].map(chip => [chip.x,chip.y,chip.width]) }
            const before=JSON.stringify(positions());const multiWidth=multi.implicitWidth;
            root.pointer.mouseClick(links, links.width/2, links.height/2, Qt.LeftButton, Qt.NoModifier, 0);
            let checks=[{name:"pointer-activates-once-and-host-selects",passed:root.requests===1&&links.selected&&!allChip.selected},
                {name:"selection-does-not-shift-chip-geometry",passed:before===JSON.stringify(positions())},
                {name:"optional-zero-and-exact-count",passed:!files.countInfo.visible&&rtl.countInfo.visible&&longChip.countInfo.label==="999+"&&longChip.countInfo.exact==="15432"},
                {name:"narrow-badge-does-not-overflow",passed:!narrow.chipLayout.countVisible&&narrow.chipLayout.width<=narrow.availableWidth&&longChip.chipLayout.width<=longChip.availableWidth}];
            photos.forceActiveFocus(Qt.OtherFocusReason);root.pointer.keyClick(Qt.Key_Tab,Qt.NoModifier,0); const tabReached=links.activeFocus&&links.visualFocus; root.pointer.keyClick(Qt.Key_Space,Qt.NoModifier,0);root.pointer.keyClick(Qt.Key_Return,Qt.NoModifier,0);
            checks.push({name:"space-enter-one-request-each-and-keyboard-focus-no-outline",passed:tabReached&&root.requests===3&&links.focusShown&&links.background.border.width===0,detail:JSON.stringify({requests:root.requests,focusShown:links.focusShown,visualFocus:links.visualFocus,activeFocus:links.activeFocus,border:links.background.border.width})});
            multi.clicked();checks.push({name:"gamepad-dispatch-same-click-no-multi-width-change",passed:multi.selected&&multi.implicitWidth===multiWidth});
            fixedChip.requestActivation();checks.push({name:"host-owns-selection",passed:root.fixedRequests===1&&fixedChip.selected});
            disabled.requestActivation();checks.push({name:"disabled-no-activation",passed:root.disabledRequests===0&&!disabled.focusShown});
            // Exactly one painted focus cue; actual RTL label and badge positions in allotted content row.
            const row=rtl.contentItem.children[0]; let label=null,badge=null;
            for(const item of row.children) {if(item.objectName==='filter-chip-label')label=item;else if(item.objectName==='filter-chip-count')badge=item;}
            checks.push({name:"rtl-badge-at-logical-end-and-external-focus-no-outline",passed:rtl.mirrored&&label&&badge&&badge.x<label.x&&rtl.focusShown&&rtl.background.border.width===0});
            console.log("PENTAD_TEST "+JSON.stringify({status:checks.every(x=>x.passed)?"pass":"fail",checks:checks}));
            const out=Quickshell.env("PENTAD_ARTIFACT_PATH");if(out)content.grabToImage(result=>{result.saveToFile(out);Qt.quit()});else Qt.quit();
        }
    }
}
