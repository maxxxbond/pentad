import QtQuick
import Quickshell
import Quickshell.Io
import qs.components
import qs.features.shelf
import qs.features.system
import qs.theme
import '../../logic/drag-drop.mjs' as DropLogic
import '../../logic/shelf.mjs' as ShelfLogic
import '../../logic/phone.mjs' as PhoneLogic

Column {
    id: root
    required property var services
    // The full shell services for the Stash tab: the activity facade carries no Stash, text or tool workspace.
    required property var stashServices
    property string outputId: "default"
    property bool readOnly: true
    property int currentIndex: 0
    property string message: ""
    property string localSendExecutable: 'localsend'
    property int dropTabIndex: -1
    // The bar holds a file over the activity side: the drop zones are awake before the pointer arrives.
    property bool dragAwake: false
    // True for a moment after files were handed to LocalSend: its drop zone shows the check.
    property bool localHandedOff: false
    signal closeRequested()
    readonly property var localSendCommand: launcher.command
    readonly property alias musicCard: card
    // The bar's drag ingress hands drops over the activity side to this.
    readonly property alias shelfGrid: quick
    readonly property alias tabIndicator: tabs.indicator
    // A paired phone in reach through KDE Connect turns the LocalSend tab into the phone's tab: files go
    // straight to it, and LocalSend stays one button away below.
    readonly property var phoneService: stashServices && stashServices.phone ? stashServices.phone : null
    readonly property var phone: phoneService ? phoneService.primary : null
    readonly property string phoneConsumer: "activity-phone:" + outputId
    readonly property bool phoneWanted: visible && !readOnly && !!phoneService
    onPhoneWantedChanged: if (phoneService) { if (phoneWanted) phoneService.acquire(phoneConsumer); else phoneService.release(phoneConsumer); }
    Component.onDestruction: if (phoneService) phoneService.release(phoneConsumer)
    // idle, working, done; the drop zone shows it after a drop on the phone.
    property string phonePhase: "idle"
    readonly property var labels: [tr("Media"), phone ? tr("Phone") : "LocalSend", tr("Stash"), tr("Cloud")]
    readonly property var currentPage: [mediaPage, localPage, quick, cloudPage][currentIndex]
    readonly property bool dragHovered: quick.dragHovered || localDrop.containsDrag || dropTabIndex >= 0
    readonly property bool dragOutActive: quick.exportInProgress
    width: 420
    spacing: Metrics.space3

    // The activity facade has no text(); the full services the Stash tab receives carry the shell language.
    function tr(source, args) { return stashServices.text(source, args); }

    function selectTab(index) {
        if (index < 0 || index >= labels.length || index === currentIndex) return;
        currentIndex = index;
        message = "";
        pageEnter.restart();
    }
    function openLocalSend(uris) {
        if (readOnly || launcher.running) return false;
        let paths = [];
        if (uris && uris.length) {
            const parsed = ShelfLogic.localFilePaths(uris);
            if (!parsed.ok) { message = 'Only local files can be shared.'; return false; }
            paths = parsed.paths;
        }
        launcher.command = [localSendExecutable].concat(paths);
        message = "";
        launcher.started = false;
        launcher.running = true;
        launchCheck.restart();
        return true;
    }
    function sendToPhone(uris) {
        if (readOnly || !phone || !PhoneLogic.can(phone, "share") || phonePhase === "working") return false;
        const checked = PhoneLogic.shareableUris(uris);
        if (!checked.ok) { message = tr('Only files and links can go to the phone.'); return false; }
        message = "";
        phonePhase = "working";
        const name = phone.name;
        phoneService.share(phone.id, checked.uris, function(result) {
            root.phonePhase = result && result.ok ? "done" : "idle";
            if (result && result.ok) phoneDoneShown.restart();
            else root.message = root.tr('Could not send to {name}.', { name: name });
        });
        return true;
    }
    function phoneAction(action) {
        if (!phone || !PhoneLogic.can(phone, action)) return;
        const name = phone.name;
        const done = function(result) {
            if (!result || !result.ok) root.message = root.tr('Could not reach {name}.', { name: name });
        };
        message = "";
        if (action === "ring") phoneService.ring(phone.id, done);
        else if (action === "clipboard") phoneService.sendClipboard(phone.id, done);
    }
    Timer {
        id: phoneDoneShown
        interval: 2600
        onTriggered: root.phonePhase = "idle"
    }
    function receiveLocalDrop(drop) {
        const offer = DropLogic.readOffer(drop, true);
        const parsed = offer.ok ? ShelfLogic.parseUriList(offer.value) : { ok: false };
        if (phone && PhoneLogic.can(phone, "share")) {
            if (parsed.ok && sendToPhone(parsed.uris)) drop.accept(Qt.CopyAction);
            else drop.accepted = false;
            return;
        }
        if (!parsed.ok || !openLocalSend(parsed.uris)) {
            drop.accepted = false;
            if (!readOnly) message = 'Could not hand these files to LocalSend.';
            return;
        }
        drop.accept(Qt.CopyAction);
        localHandedOff = true;
        localHandoffShown.restart();
    }
    Timer {
        id: localHandoffShown
        interval: 2600
        onTriggered: root.localHandedOff = false
    }
    Process {
        id: launcher
        property bool started: false
        command: ["localsend"]
        onStarted: started = true
        onExited: function(code) { if (code !== 0) root.message = "Could not open LocalSend"; }
    }
    Timer {
        id: launchCheck
        interval: 1000
        onTriggered: if (!launcher.started) root.message = "LocalSend is not installed or could not start";
    }

    Item {
        width: parent.width
        height: tabs.height
        PentadSegmented {
            id: tabs
            objectName: "activity-tabs"
            width: parent.width
            fill: Theme.tokens.surfaceRaised
            tabList: true
            activateOnPress: true
            segmentObjectName: "activity-tab-"
            accessibleName: root.tr("Activities")
            options: root.labels.map(function(label, i) { return { value: i, label: label }; })
            value: root.currentIndex
            onActivated: function(v) { root.selectTab(v); }
        }
        Row {
            x: tabs.x + tabs.inset
            y: tabs.y
            height: tabs.height
            layoutDirection: tabs.rtl ? Qt.RightToLeft : Qt.LeftToRight
            Repeater {
                model: root.labels.length
                delegate: DropArea {
                    id: tabDrop
                    required property int index
                    width: tabs.segmentWidth
                    height: tabs.height
                    onEntered: drag => {
                        drag.accepted = !root.readOnly && [1, 2].indexOf(tabDrop.index) >= 0
                            && (tabDrop.index === 2 ? DropLogic.supportsShelfOffer(drag.formats)
                                : !!DropLogic.offerMime(drag.formats, true));
                        if (!drag.accepted) return;
                        drag.accept(Qt.CopyAction);
                        root.dropTabIndex = tabDrop.index;
                        root.selectTab(tabDrop.index);
                    }
                    onExited: if (root.dropTabIndex === tabDrop.index) root.dropTabIndex = -1
                    onDropped: drop => {
                        root.dropTabIndex = -1;
                        if (tabDrop.index === 1) root.receiveLocalDrop(drop);
                        else quick.receiveDrop(drop);
                    }
                }
            }
        }
    }

    Item {
        id: pages
        width: parent.width
        implicitHeight: root.currentPage.implicitHeight
        height: implicitHeight
        clip: true
        NumberAnimation { id: pageEnter; target: pages; property: "opacity"; from: 0; to: 1; duration: Motion.short }
        Column {
            id: mediaPage
            width: parent.width
            visible: root.currentIndex === 0
            spacing: Metrics.space3
            PentadText {
                width: parent.width
                visible: root.services.media.writable === false
                text: root.tr('Preview · playback controls are off')
                role: 'caption'
                color: Theme.tokens.textMuted
            }
            MusicCard {
                id: card
                width: parent.width
                services: root.services
                outputId: root.outputId
                karaokeEnabled: root.services.activity.karaoke
                onKaraokeChanged: function(enabled) { root.services.activity.karaoke = enabled; }
            }
            // The game, voice chat and music, one level each, and where each plays.
            SoundMix {
                id: soundMix
                width: parent.width
                services: root.services
                consumerId: "activity-sound-mix:" + root.outputId
                presented: root.visible && root.currentIndex === 0 && !root.readOnly
            }
            Item {
                width: parent.width; height: 156
                visible: !card.player && !soundMix.visible
                Column {
                    anchors.centerIn: parent
                    spacing: Metrics.space3
                    PentadIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        source: Qt.resolvedUrl("../../assets/icons/material/media/music-note-symbolic.svg")
                        pixelSize: 36
                        color: Theme.tokens.textMuted
                    }
                    PentadText { text: "No media playing"; color: Theme.tokens.textMuted; renderType: Text.NativeRendering }
                }
            }
        }
        Column {
            id: localPage
            width: parent.width
            visible: root.currentIndex === 1
            spacing: Metrics.space3
            Item {
                id: phoneLine
                objectName: "activity-phone-line"
                visible: !!root.phone
                width: parent.width
                height: Metrics.controlLarge
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: Metrics.space2
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - phoneActions.width - Metrics.space4
                    spacing: Metrics.space2
                    PentadIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        source: Qt.resolvedUrl("../../assets/icons/material/media/smartphone-symbolic.svg")
                        pixelSize: Metrics.statusIcon
                        width: Metrics.statusIcon
                        height: Metrics.statusIcon
                        color: Theme.tokens.textStrong
                    }
                    PentadText {
                        objectName: "activity-phone-name"
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - Metrics.statusIcon - phoneBattery.width - 2 * parent.spacing)
                        text: root.phone ? root.phone.name : ""
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                    Row {
                        id: phoneBattery
                        anchors.verticalCenter: parent.verticalCenter
                        visible: PhoneLogic.batteryLabel(root.phone) !== ""
                        spacing: Metrics.space1
                        PentadIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !!root.phone && !!root.phone.battery && root.phone.battery.charging
                            source: Qt.resolvedUrl("../../assets/icons/material/phone/bolt-symbolic.svg")
                            pixelSize: Metrics.panelIcon
                            width: Metrics.panelIcon
                            height: Metrics.panelIcon
                            color: Theme.tokens.success
                        }
                        PentadText {
                            objectName: "activity-phone-battery"
                            anchors.verticalCenter: parent.verticalCenter
                            text: PhoneLogic.batteryLabel(root.phone)
                            role: "caption"
                            wrapMode: Text.NoWrap
                            color: Theme.tokens.textMuted
                            font.features: { "tnum": 1 }
                            renderType: Text.NativeRendering
                        }
                    }
                }
                Row {
                    id: phoneActions
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Metrics.space1
                    PentadButton {
                        objectName: "activity-phone-ring"
                        implicitWidth: implicitHeight
                        visible: PhoneLogic.can(root.phone, "ring")
                        iconSource: Qt.resolvedUrl("../../assets/icons/material/phone/phonelink-ring-symbolic.svg")
                        text: root.tr('Find my phone')
                        accessibleName: text
                        onPressed: root.phoneAction("ring")
                        PentadToolTip { visible: parent.hovered; text: parent.text }
                    }
                    PentadButton {
                        objectName: "activity-phone-clipboard"
                        implicitWidth: implicitHeight
                        visible: PhoneLogic.can(root.phone, "clipboard")
                        iconSource: Qt.resolvedUrl("../../assets/icons/material/phone/content-paste-go-symbolic.svg")
                        text: root.tr('Send clipboard')
                        accessibleName: text
                        onPressed: root.phoneAction("clipboard")
                        PentadToolTip { visible: parent.hovered; text: parent.text }
                    }
                }
            }
            PentadFileDrop {
                objectName: "activity-localsend-drop-zone"
                width: parent.width
                height: 200
                // A drop on the LocalSend tab lands here too, so the tab makes the zone the target.
                readonly property bool dropHere: localDrop.containsDrag || root.dropTabIndex === 1
                awake: root.dragAwake || root.dragHovered
                active: dropHere
                readonly property bool toPhone: !!root.phone && PhoneLogic.can(root.phone, "share")
                phase: toPhone ? root.phonePhase : root.localHandedOff ? "done" : "idle"
                iconSource: Qt.resolvedUrl("../../assets/icons/material/media/smartphone-symbolic.svg")
                title: toPhone ? (root.phonePhase === "done" ? root.tr('Sent to {name}', { name: root.phone.name })
                        : root.phonePhase === "working" ? root.tr('Sending…')
                        : dropHere ? root.tr('Release to send') : root.tr('Drop files here'))
                    : root.localHandedOff ? root.tr('Handed to LocalSend')
                    : dropHere ? root.tr('Release to share')
                    : root.tr('Drop files here')
                hint: toPhone ? root.tr('They go to {name} through KDE Connect', { name: root.phone.name })
                    : root.localHandedOff ? root.tr('Pick the device in LocalSend')
                    : root.tr('You pick the receiving device in LocalSend')
                DropArea {
                    id: localDrop
                    anchors.fill: parent
                    onEntered: drag => {
                        drag.accepted = !root.readOnly && (root.phone ? root.phonePhase !== "working" : !launcher.running)
                            && !!DropLogic.offerMime(drag.formats, true);
                        if (drag.accepted) drag.accept(Qt.CopyAction);
                    }
                    onDropped: drop => root.receiveLocalDrop(drop)
                }
            }
            PentadButton {
                id: localLaunch
                objectName: "activity-open-localsend"
                width: parent.width
                controlHeight: Metrics.controlLarge
                text: root.tr('Open LocalSend')
                requestedEnabled: !root.readOnly && !launcher.running
                onPressed: if (root.openLocalSend()) root.closeRequested()
                contentItem: PentadText {
                    text: localLaunch.text
                    font.weight: Font.DemiBold
                    color: localLaunch.enabled ? Theme.tokens.onAccent : Theme.tokens.textMuted
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: ContinuousSurface {
                    extent: Metrics.radiusBlock
                    fill: localLaunch.enabled ? (localLaunch.down ? Qt.darker(Theme.tokens.accent, 1.15)
                        : localLaunch.hovered ? Qt.lighter(Theme.tokens.accent, 1.1) : Theme.tokens.accent) : Theme.tokens.surfaceRaised
                    edge: localLaunch.visualFocus ? Theme.tokens.text : 'transparent'
                    edgeWidth: Metrics.focusRing
                }
            }
        }

        StashQuick {
            id: quick
            objectName: "stash-quick"
            width: parent.width
            visible: root.currentIndex === 2
            services: root.stashServices
            readOnly: root.readOnly
            dragAwake: root.dragAwake || root.dragHovered
            tabTargeted: root.dropTabIndex === 2
            onCloseRequested: root.closeRequested()
        }
        Column {
            id: cloudPage
            width: parent.width
            visible: root.currentIndex === 3
            ContinuousSurface {
                width: parent.width; height: 190; extent: Metrics.radiusBlock
                fill: Theme.tokens.surfaceRaised
                Column {
                    width: parent.width - 40
                    anchors.centerIn: parent
                    spacing: Metrics.space3
                    PentadIcon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        source: Qt.resolvedUrl("../../assets/icons/material/media/cloud-symbolic.svg")
                        pixelSize: 40
                        color: Theme.tokens.textMuted
                    }
                    Column {
                        width: parent.width
                        PentadText {
                            width: parent.width
                            text: "Cloud folder unavailable"
                            solid: true
                            horizontalAlignment: Text.AlignHCenter
                            renderType: Text.NativeRendering
                        }
                        PentadText {
                            width: parent.width
                            text: root.tr('No synchronized folder connected.')
                            role: 'caption'
                            solid: true
                            color: Theme.tokens.textMuted
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                }
            }
        }
    }
    PentadText {
        width: parent.width
        visible: !!root.message
        text: root.message
        role: "caption"
        color: Theme.tokens.error
        renderType: Text.NativeRendering
    }
}
