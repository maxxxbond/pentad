pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import QtQuick.Shapes
import qs.components
import qs.features.bar
import qs.theme
import "../../logic/center-panel.mjs" as CenterLogic
import "../../logic/island-activities.mjs" as IslandLogic
import "../../logic/continuous-corners.mjs" as CornerGeometry

// The row at the top of the notch: everything that runs now, the music first, then the processes most
// urgent first (logic/center-panel.mjs notchTabs). It stands on the bar; the one shown below is lit and
// is the top of a tab whose card hangs under the bar, so the
// notch grows out of what it shows (continuous-corners.mjs notchGeometry). A click switches the scene in
// place and nothing closes.
Item {
    id: root
    property var tabs: []
    property string current: ""
    // The player's track for the music tab: its cover (a url or "") and title.
    property url musicCover: ""
    // While the screen is shared the important light is neutral (logic/important.mjs sheetRowsFor).
    property bool sharing: false
    property string musicTitle: ""
    property var text: function (source) {
        return source;
    }
    property var plural: function (count, one, other) {
        return (count === 1 ? one : other).replace("{count}", count);
    }
    // The notch's colour. The tab, its joins and the card's top are drawn here as far as this item's
    // parent shows them (to the bar's edge); the panel draws the same outline from there down.
    property color tabFill: Theme.tokens.surfaceRaised
    // The room between items, and between an item's foot and the card: one gap, so the tab's joins are
    // concentric with the next item's corners.
    readonly property real gap: CenterLogic.NOTCH_GAP
    // Under a transparent bar there is no strip to hang from (CenterPanel floatsFree): two layers flow
    // instead, the island's capsule into an outer card (`outerPath`, drawn here as far as the bar shows
    // it) and the lit item into the inner card inside it, `cardGap` under the item's foot.
    property bool floating: false
    // The items' height: under a transparent bar they sit inside the island's capsule one layer
    // padding (4 px) in from its edge, as every inner capsule on that bar does.
    property real tabHeight: CenterLogic.TAB_HEIGHT
    property real cardGap: gap
    property string outerPath: ""
    property point outerOrigin: Qt.point(0, 0)
    property color outerFill: Theme.tokens.surface
    readonly property real rowX: row.x
    readonly property real rowWidth: row.width
    // How far in from the notch's sides the row starts, so the outermost tab keeps whole joins.
    readonly property real rowInset: floating ? 0 : CornerGeometry.notchRowInset(Metrics.radiusBlock, CenterLogic.TAB_HEIGHT, gap)
    signal picked(string key)

    // Counted up whenever the row gains or loses an item: the count alone changes before the item is
    // there, and a scene that was already current would never find its item.
    property int itemsRevision: 0
    readonly property Item litItem: litTab(root.keys, root.current, tabsRepeater.count, root.itemsRevision)
    function litTab(keys, current, count) {
        for (let i = 0; i < Math.min(count, keys.length); i++) {
            if (keys[i] === current)
                return tabsRepeater.itemAt(i);
        }
        return null;
    }
    // The row's items by key. The list changes only when an item comes or goes: the tabs themselves are
    // a new array on every change of their data, and a model made of them would rebuild every item.
    property var keys: []
    function syncKeys() {
        const next = (Array.isArray(tabs) ? tabs : []).map(tab => tab.key);
        if (next.length !== keys.length || next.some((key, index) => key !== keys[index]))
            keys = next;
    }
    onTabsChanged: syncKeys()
    Component.onCompleted: syncKeys()
    function entryFor(key, tabs) {
        const list = Array.isArray(tabs) ? tabs : [];
        for (let i = 0; i < list.length; i++)
            if (list[i].key === key)
                return list[i];
        return ({ key: key, kind: "", activity: null });
    }
    readonly property real litX: litXEase.value
    readonly property real litWidth: litWidthEase.value
    PentadEasedValue {
        id: litXEase
        speed: "fast"
        animated: root.switching
        to: root.litItem ? row.x + root.litItem.x : 0
    }
    PentadEasedValue {
        id: litWidthEase
        speed: "fast"
        animated: root.switching
        to: root.litItem ? root.litItem.width : 0
    }
    // The tab rises from the item that was pressed and stays under it while the notch widens; it
    // glides only from one item to another while the notch is open, never in from elsewhere.
    // Compared by key: the row's items are rebuilt whenever the list of what runs changes.
    property string shownKey: ""
    property bool switching: false
    onLitItemChanged: {
        const key = litItem ? current : "";
        // Closed, the row still lights its first item; a press on another one opens on that one.
        switching = enabled && shownKey !== "" && key !== "" && shownKey !== key;
        shownKey = key;
        if (switching)
            switchDone.restart();
    }
    Timer {
        id: switchDone
        interval: Motion.fastSpatial
        onTriggered: root.switching = false
    }
    readonly property var tabShape: CornerGeometry.notchGeometry(width, root.tabHeight + cardGap + 2 * Metrics.radiusBlock + 1,
        Metrics.radiusBlock, litX, Math.max(0, litWidth), root.tabHeight, cardGap)

    objectName: "center-notch-tabs"
    implicitHeight: tabHeight
    // The row and the room the outermost tabs' joins need; the notch is at least this wide.
    implicitWidth: row.implicitWidth + 2 * rowInset

    // How much of the tab shows, from its top down, in px (-1: all): the notch unrolls from the tab's
    // top through its foot into the card, in one move.
    property real wipe: -1
    // How far the other items have come in (0..1), after the island's own face has gone.
    property real rowShown: 1
    // How far the row has taken over from the island's own face (0..1).
    property real faceShown: 1
    Item {
        id: unrolled
        opacity: root.faceShown
        width: root.width
        height: root.wipe < 0 ? tabFace.height : Math.min(tabFace.height, root.wipe)
        clip: root.wipe >= 0
        Shape {
            id: tabFace
            objectName: "center-notch-tab-shape"
            visible: !!root.litItem
            width: root.width
            height: root.tabHeight + root.cardGap + 2 * Metrics.radiusBlock + 1
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: root.tabFill
                strokeColor: "transparent"
                PathSvg {
                    path: root.tabShape.path || "M 0 0"
                }
            }
        }
    }
    Shape {
        objectName: "center-notch-outer"
        visible: root.floating && root.outerPath !== ""
        z: -1
        x: root.outerOrigin.x
        y: root.outerOrigin.y
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: root.outerFill
            strokeColor: "transparent"
            PathSvg { path: root.outerPath || "M 0 0" }
        }
    }
    Row {
        id: row
        // The items are unrolled with the tab, so nothing of the row stands outside it.
        parent: unrolled
        // In the middle of the notch, never nearer its sides than the joins need.
        x: Math.round(Math.max(root.rowInset, (root.width - implicitWidth) / 2))
        spacing: root.gap
        Repeater {
            id: tabsRepeater
            model: root.keys
            onItemAdded: root.itemsRevision++
            onItemRemoved: root.itemsRevision++
            delegate: AbstractButton {
                id: tab
                // The item's key; what it shows is read from the row's current tabs, so new data (a
                // notification, a second of the timer) changes the item in place instead of rebuilding it.
                required property string modelData
                readonly property var entry: root.entryFor(modelData, root.tabs)
                readonly property bool music: entry.kind === "music"
                // The light of important notifications: always the last item, its disc alone.
                readonly property bool important: entry.kind === "important"
                // Something the row can start (logic/center-panel.mjs withStarters): its icon and name, quiet.
                readonly property bool starter: entry.kind === "start"
                readonly property bool lit: modelData === root.current
                readonly property var view: music || important || starter ? null : IslandLogic.activityPresentation(entry.activity, root.text, root.plural)
                // A process says only its number (time, share done); one without (a game) is its disc alone,
                // so the row stays as narrow as the scene below. Its name is in the accessible name.
                readonly property string label: music ? (root.musicTitle || root.text("Music")) : starter ? root.text(entry.label) : important || !view ? "" : view.progress !== null && view.progress !== undefined ? Math.round(view.progress * 100) + "%" : view.value || ""
                readonly property real stateLayer: down ? Metrics.statePressed : hovered ? Metrics.stateHover : 0
                objectName: "center-notch-tab"
                // The row comes in with the tab: the island's own face gives way first (LiveIsland).
                opacity: lit ? 1 : Math.max(0, Math.min(1, root.rowShown))
                implicitHeight: tabHeight
                implicitWidth: leftPadding + rightPadding + lead.width + (label ? Metrics.space2 + Math.min(Math.ceil(name.implicitWidth), 140) : 0)
                leftPadding: Metrics.space1 + 2
                rightPadding: label ? Metrics.space3 : Metrics.space1 + 2
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                Accessible.role: starter ? Accessible.Button : Accessible.PageTab
                Accessible.name: music || starter ? label : important ? root.plural(entry.light ? entry.light.count : 0, "{count} important notification", "{count} important notifications") : view ? [view.title, view.value].filter(Boolean).join(", ") : ""
                Accessible.checked: lit
                onClicked: root.picked(modelData)
                background: Rectangle {
                    radius: height / 2
                    // The lit tab is the notch itself (the shape behind the row); the rest only answer the pointer.
                    color: tab.lit ? "transparent" : Qt.alpha(Theme.tokens.text, tab.stateLayer)
                    Behavior on color { PentadColorAnimation {} }
                    // The keyboard's place in the row (Tab, then Space picks).
                    border.width: tab.visualFocus ? Metrics.focusRing : 0
                    border.color: Theme.tokens.accent
                }
                contentItem: Item {
                    Item {
                        id: lead
                        width: tab.important ? importantLight.width : Metrics.space5
                        height: Metrics.space5
                        anchors.verticalCenter: parent.verticalCenter
                        // The music tab leads with the cover, round like the island's.
                        Rectangle {
                            id: coverMask
                            anchors.fill: parent
                            radius: width / 2
                            visible: false
                            layer.enabled: true
                        }
                        Item {
                            id: coverSource
                            anchors.fill: parent
                            layer.enabled: true
                            visible: false
                            Image {
                                id: cover
                                anchors.fill: parent
                                source: tab.music ? root.musicCover : ""
                                sourceSize: Qt.size(64, 64)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                        }
                        MultiEffect {
                            anchors.fill: coverSource
                            source: coverSource
                            maskEnabled: true
                            maskSource: coverMask
                            visible: tab.music && cover.status === Image.Ready
                        }
                        PentadIcon {
                            anchors.centerIn: parent
                            visible: tab.music && cover.status !== Image.Ready
                            source: Qt.resolvedUrl("../../assets/icons/material/media/music-note-symbolic.svg")
                            pixelSize: Metrics.space4
                            color: tab.lit ? Theme.tokens.text : Theme.tokens.textMuted
                        }
                        ImportantLight {
                            id: importantLight
                            anchors.centerIn: parent
                            visible: tab.important
                            light: tab.important ? tab.entry.light || null : null
                            hidden: root.sharing
                        }
                        PentadIcon {
                            anchors.centerIn: parent
                            visible: tab.starter
                            source: tab.starter ? Qt.resolvedUrl("../../assets/icons/material/" + tab.entry.icon + "-symbolic.svg") : ""
                            pixelSize: Metrics.space4
                            color: tab.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                        }
                        IslandBadge {
                            anchors.centerIn: parent
                            visible: !tab.music && !tab.important && !tab.starter
                            size: Metrics.space5
                            presentation: tab.view
                        }
                    }
                    PentadText {
                        id: name
                        anchors.left: lead.right
                        anchors.leftMargin: Metrics.space2
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.label
                        color: tab.lit || tab.hovered ? Theme.tokens.text : Theme.tokens.textMuted
                        font.features: ({
                                "tnum": 1
                            })
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                }
            }
        }
    }
}
