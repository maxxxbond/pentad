pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/updates.mjs" as UpdatesLogic

// Pending system updates as a bar status icon: hidden while the system is up to date (or is not Arch),
// tinted as a warning while Arch news since the last upgrade waits to be read. A click opens the list:
// that news first, then the packages, and a button that upgrades in a terminal. Pentad never upgrades
// on its own.
Item {
    id: root
    objectName: "bar-updates-indicator"
    required property var services
    readonly property var updates: services.updates || null
    readonly property var updatesState: updates ? updates.state : null
    readonly property var counts: UpdatesLogic.counts(updatesState)
    readonly property string tone: UpdatesLogic.indicatorTone(updatesState)
    readonly property var listed: UpdatesLogic.visiblePackages(updatesState)
    property string feedback: ""
    readonly property Item barItem: {
        let item = parent;
        while (item) {
            if (item.objectName === "pentad-bar-face") return item;
            item = item.parent;
        }
        return null;
    }
    readonly property string hint: counts.total > 0
        ? plural(counts.total, "{count} update", "{count} updates") : text("Arch news")

    function text(source, args) { return typeof services.text === "function" ? services.text(source, args) : source; }
    function plural(count, one, other) {
        return typeof services.plural === "function" ? services.plural(count, one, other)
            : (count === 1 ? one : other).replace("{count}", count);
    }
    function sourceLine() {
        const parts = [];
        if (counts.repo > 0) parts.push(text("{count} official", { count: counts.repo }));
        if (counts.aur > 0) parts.push(text("{count} AUR", { count: counts.aur }));
        if (counts.flatpak > 0) parts.push(text("{count} Flatpak", { count: counts.flatpak }));
        return parts.join(" · ");
    }
    function upgrade() {
        feedback = "";
        updates.upgrade(function(reply) {
            if (reply.ok === true) { menu.close(); return; }
            feedback = reply.reason === "no-terminal" ? text("No terminal found. Set $TERMINAL or install one.")
                : text("Could not open a terminal.");
        });
    }

    implicitWidth: Metrics.statusIcon
    implicitHeight: Metrics.statusIcon
    visible: UpdatesLogic.hasAttention(updatesState)

    PentadIcon {
        objectName: "bar-updates-icon"
        anchors.fill: parent
        pixelSize: Metrics.statusIcon
        color: root.tone === "warning" ? Theme.tokens.warning : Theme.tokens.textStrong
        accessibleName: root.hint
        source: Qt.resolvedUrl("../../assets/icons/material/updates/system-update-alt-symbolic.svg")
    }
    MouseArea {
        id: pointer
        objectName: "bar-updates-pointer"
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: true
        onClicked: { root.feedback = ""; menu.toggle(); }
    }
    PentadToolTip {
        objectName: "updates-tooltip"
        visible: pointer.containsMouse && !menu.opened
        sizeMode: "status"
        text: root.hint
        detail: root.counts.news > 0 ? root.text("Read the Arch news before upgrading") : root.sourceLine()
    }
    AttachedPopover {
        id: menu
        objectName: "updates-menu"
        anchorItem: root
        barItem: root.barItem
        manager: root.services.popups || null
        contentItem: Item {
            implicitHeight: content.height
            implicitWidth: 340
            width: implicitWidth
            Column {
                id: content
                width: parent.width
                spacing: Metrics.space1
                PentadText {
                    width: parent.width
                    role: "title"
                    solid: true
                    text: root.counts.total > 0 ? root.plural(root.counts.total, "{count} update", "{count} updates") : root.text("Up to date")
                }
                PentadText {
                    width: parent.width
                    visible: text !== ""
                    role: "caption"
                    solid: true
                    color: Theme.tokens.textMuted
                    text: root.sourceLine()
                }
                // News published since the last full upgrade can ask for manual steps before it.
                PentadText {
                    width: parent.width
                    topPadding: Metrics.space2
                    visible: root.counts.news > 0
                    role: "caption"
                    solid: true
                    color: Theme.tokens.warning
                    text: root.text("Arch news since your last upgrade")
                }
                Repeater {
                    model: root.updatesState && root.updatesState.kind === "ready" ? root.updatesState.news : []
                    delegate: PentadListRow {
                        required property var modelData
                        objectName: "updates-news-row"
                        width: content.width
                        iconSource: Qt.resolvedUrl("../../assets/icons/material/updates/newspaper-symbolic.svg")
                        title: modelData.title
                        subtitle: modelData.date > 0 ? new Date(modelData.date).toLocaleDateString(Qt.locale(), "d MMMM yyyy") : ""
                        onActivated: { Qt.openUrlExternally(modelData.link); menu.close(); }
                        PentadIcon {
                            width: Metrics.panelIcon
                            height: Metrics.panelIcon
                            pixelSize: Metrics.panelIcon
                            color: Theme.tokens.textMuted
                            source: Qt.resolvedUrl("../../assets/icons/material/updates/open-in-new-symbolic.svg")
                            accessibleName: root.text("Open in browser")
                        }
                    }
                }
                PentadText {
                    width: parent.width
                    topPadding: Metrics.space2
                    visible: root.counts.total > 0
                    role: "caption"
                    solid: true
                    color: Theme.tokens.textMuted
                    text: root.text("Packages")
                }
                Repeater {
                    model: root.listed.items
                    delegate: Item {
                        id: packageRow
                        required property var modelData
                        objectName: "updates-package-row"
                        width: content.width
                        height: packageName.implicitHeight + Metrics.space2
                        PentadText {
                            id: packageName
                            anchors.left: parent.left
                            anchors.leftMargin: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, parent.width / 2)
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            text: packageRow.modelData.name
                        }
                        PentadText {
                            anchors.left: packageName.right
                            anchors.leftMargin: Metrics.space2
                            anchors.right: parent.right
                            anchors.rightMargin: Metrics.space3
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignRight
                            wrapMode: Text.NoWrap
                            elide: Text.ElideLeft
                            role: "caption"
                            color: Theme.tokens.textMuted
                            font.features: { "tnum": 1 }
                            text: UpdatesLogic.versionLabel(packageRow.modelData)
                        }
                    }
                }
                PentadText {
                    width: parent.width
                    leftPadding: Metrics.space3
                    visible: root.listed.more > 0
                    role: "caption"
                    color: Theme.tokens.textMuted
                    text: root.plural(root.listed.more, "and {count} more", "and {count} more")
                }
                PentadText {
                    width: parent.width
                    topPadding: Metrics.space2
                    visible: root.feedback !== "" || (!!root.updatesState && root.updatesState.error !== "")
                    role: "caption"
                    color: Theme.tokens.error
                    text: root.feedback || root.text("Could not check for updates. This list may be out of date.")
                }
                Item { width: 1; height: Metrics.space2 }
                Row {
                    width: parent.width
                    spacing: Metrics.space2
                    PentadButton {
                        objectName: "updates-upgrade"
                        width: parent.width - check.width - parent.spacing
                        controlHeight: Metrics.controlLarge
                        visible: root.counts.total > 0
                        text: root.text("Update in terminal")
                        onClicked: root.upgrade()
                    }
                    PentadButton {
                        id: check
                        objectName: "updates-check"
                        controlHeight: Metrics.controlLarge
                        implicitWidth: implicitHeight
                        actionFeedback: true
                        pending: !!root.updates && root.updates.checking
                        error: !pending && !!root.updatesState?.error
                        feedbackDescription: pending ? root.text("Checking…") : error ? root.text("Could not check for updates. This list may be out of date.") : ""
                        iconSource: Qt.resolvedUrl("../../assets/icons/material/activity/sync-symbolic.svg")
                        text: root.text("Check again")
                        onClicked: root.updates.check()
                    }
                }
            }
        }
    }
}
