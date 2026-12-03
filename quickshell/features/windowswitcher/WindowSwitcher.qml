pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.theme
import qs.components
import "../overview" as Overview
import "../../logic/windowswitcher.mjs" as Logic
import "../../logic/game-identification.mjs" as Games

// Alt+Tab. A row of window pictures in their own proportions, most recent first; the app is named
// under each picture and only the selected window spells out its title, on one line below the row.
Item {
    id: root
    required property var services
    required property var navigation
    readonly property var session: navigation?.session || null
    readonly property var candidates: session?.candidates || []
    readonly property int selectedIndex: candidates.findIndex(c => c.instanceId === navigation?.selectedWindow?.instanceId
        || c.instanceId === session?.selectedInstanceId)
    readonly property var selectedClient: selectedIndex >= 0 ? candidates[selectedIndex] : null
    readonly property bool applicationMode: navigation?.mode === 'application'
    readonly property bool multipleOutputs: (navigation?.snapshot?.desktop?.outputs || []).length > 1
    // The screen this switcher is drawn on; the pictures scale with it.
    property real screenHeight: 1080
    readonly property int headerHeight: applicationMode ? Metrics.controlSmall + Metrics.space2 : 0
    readonly property int footerHeight: Metrics.space5
    readonly property int chromeHeight: 2 * Metrics.space2 + headerHeight + 3 * Metrics.space2 + Metrics.panelIcon
        + Metrics.space2 + footerHeight
    readonly property var strip: Logic.fitSwitcherStrip(candidates, { screenHeight: screenHeight,
        availableWidth: width - 4 * Metrics.space2, chrome: chromeHeight + 48,
        gap: Metrics.space2, padding: Metrics.space2 })
    readonly property int cardHeight: strip.height + 3 * strip.padding + Metrics.panelIcon
    implicitWidth: 608
    implicitHeight: 2 * Metrics.space2 + headerHeight + cardHeight + Metrics.space2 + footerHeight
    width: parent ? parent.width : implicitWidth
    height: parent ? parent.height : implicitHeight
    Accessible.name: applicationMode ? tr('App windows') : tr('Windows')

    function tr(source, args) { return services && typeof services.text === 'function' ? services.text(source, args) : source; }
    function plural(count, one, other) {
        return services && typeof services.plural === 'function' ? services.plural(count, one, other)
            : (count === 1 ? one : other).replace('{count}', count);
    }
    function refFor(client) { return { address: client.address, instanceId: client.instanceId }; }
    // The app as its launcher names it, with the icon the launcher shows.
    function appFor(client) {
        const key = String(client?.appId || client?.appClass || '');
        const entry = key ? DesktopEntries.heuristicLookup(key) : null;
        const icon = [entry?.icon, client?.appId, client?.appClass].find(name => name && Quickshell.hasThemeIcon(String(name)));
        // A game without a launcher entry has only a class like steam_app_1234; its title is its name.
        return { name: String(entry?.name || (isGame(client) && client?.title) || key), icon: icon ? Quickshell.iconPath(String(icon), true) : '' };
    }
    function isGame(client) {
        return Games.isRecognizedGameClass(client?.appClass) || Games.isRecognizedGameClass(client?.appId);
    }
    function cardInViewport(index) {
        const item = strip.items[index];
        return !!item && item.x + item.width > flick.contentX && item.x < flick.contentX + flick.width;
    }
    function ensureSelectedVisible() {
        const item = strip.items[selectedIndex];
        if (!item) return;
        if (item.x < flick.contentX) flick.contentX = item.x;
        else if (item.x + item.width > flick.contentX + flick.width) flick.contentX = item.x + item.width - flick.width;
    }
    function activate(client) {
        navigation.selectWindow(refFor(client));
        if (typeof navigation.activateSelected === 'function') navigation.activateSelected();
        else navigation.commit();
    }
    onSelectedIndexChanged: Qt.callLater(ensureSelectedVisible)
    onCandidatesChanged: Qt.callLater(ensureSelectedVisible)
    onWidthChanged: Qt.callLater(ensureSelectedVisible)

    ContinuousSurface {
        id: panel
        objectName: 'window-switcher-panel'
        width: Math.min(root.width, Math.max(root.strip.contentWidth, 240) + 2 * Metrics.space2)
        height: root.implicitHeight
        anchors.centerIn: parent
        extent: Metrics.radiusLarge
        fill: Theme.tokens.surface
        MouseArea { anchors.fill: parent; onClicked: {} }
        Item {
            anchors.fill: parent; anchors.margins: Metrics.space2
            // Alt+` stays inside one app, so the app is named once, above its windows.
            Row {
                id: heading
                objectName: 'window-switcher-app'
                visible: root.applicationMode
                readonly property var app: root.appFor(root.candidates[0])
                x: Metrics.space2
                width: parent.width - 2 * x; height: Metrics.controlSmall
                spacing: Metrics.space2
                PentadIcon {
                    id: headingIcon
                    visible: heading.app.icon !== ''
                    anchors.verticalCenter: parent.verticalCenter
                    pixelSize: Metrics.panelIcon
                    source: heading.app.icon
                    symbolic: false
                }
                PentadText {
                    id: headingName
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - windowCount.implicitWidth - 2 * parent.spacing
                        - (headingIcon.visible ? headingIcon.width : 0))
                    role: 'section'; font.weight: Font.Medium
                    text: heading.app.name || String(root.session?.anchorApp || root.tr('App'))
                    textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
                PentadText {
                    id: windowCount
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.plural(root.candidates.length, '{count} window', '{count} windows')
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                }
            }
            Flickable {
                id: flick
                y: root.headerHeight
                width: parent.width; height: root.cardHeight
                contentWidth: Math.max(width, root.strip.contentWidth)
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Repeater {
                    model: root.candidates
                    delegate: ContinuousSurface {
                        id: card
                        objectName: 'window-switcher-card-' + index
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === root.selectedIndex
                        readonly property var slot: root.strip.items[index] || ({ x: 0, width: 0, inner: 0, previewWidth: 1, previewHeight: 1 })
                        readonly property var app: root.appFor(modelData)
                        readonly property bool game: root.isGame(modelData)
                        x: slot.x + Math.max(0, (flick.width - root.strip.contentWidth) / 2)
                        width: slot.width; height: root.cardHeight
                        extent: Metrics.radiusTag + root.strip.padding
                        fill: selected ? Theme.tokens.surfaceOverlay
                            : hover.hovered ? Theme.tokens.surfaceRaised : Theme.tokens.surface
                        Accessible.name: String(modelData.title || app.name || '')
                        Accessible.role: Accessible.Button
                        HoverHandler { id: hover }
                        Overview.WindowPreview {
                            id: preview
                            x: root.strip.padding + (card.slot.inner - width) / 2
                            y: root.strip.padding + (root.strip.height - height) / 2
                            width: card.slot.previewWidth; height: card.slot.previewHeight
                            client: card.modelData
                            showFallbackTitle: false
                            showIconWithContent: false
                            captureEnabled: root.navigation.revealed && root.cardInViewport(card.index)
                                && !(root.services?.preview || root.services?.safeMode)
                            source: captureEnabled && root.services?.hyprland
                                ? root.services.hyprland.captureSourceFor(root.refFor(card.modelData)) : null
                        }
                        // A game says so on its picture, the same mark the overview uses.
                        ContinuousSurface {
                            objectName: 'window-switcher-game-' + card.index
                            visible: card.game
                            x: preview.x + Metrics.space1; y: preview.y + Metrics.space1
                            width: Metrics.space5; height: Metrics.space5
                            capsule: true
                            fill: Theme.tokens.glass
                            PentadIcon {
                                anchors.centerIn: parent
                                pixelSize: Metrics.panelIcon
                                source: Qt.resolvedUrl('../../assets/icons/spotlight/game.svg')
                                color: Theme.tokens.onGlass
                            }
                        }
                        Row {
                            x: root.strip.padding
                            y: 2 * root.strip.padding + root.strip.height
                            width: card.slot.inner; height: Metrics.panelIcon
                            spacing: Metrics.space2
                            PentadIcon {
                                id: appIcon
                                visible: !root.applicationMode && card.app.icon !== ''
                                pixelSize: Metrics.panelIcon
                                source: card.app.icon
                                symbolic: false
                            }
                            PentadText {
                                solid: true; role: 'caption'
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - (appIcon.visible ? appIcon.width + parent.spacing : 0)
                                // Inside one app the name repeats, so each picture carries its title.
                                text: root.applicationMode ? String(card.modelData.title || card.app.name) : card.app.name
                                textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                color: card.selected ? Theme.tokens.text : Theme.tokens.textMuted
                                font.weight: card.selected ? Font.Medium : Font.Normal
                            }
                        }
                        MouseArea { anchors.fill: parent; onClicked: root.activate(card.modelData) }
                    }
                }
            }
            // Only the selected window spells out its title; where it lives follows, muted.
            Row {
                id: footer
                objectName: 'window-switcher-title'
                readonly property string place: !root.selectedClient ? ''
                    : (root.isGame(root.selectedClient) ? root.tr('Play')
                        : root.tr('Workspace ') + String(root.selectedClient.workspaceId || ''))
                        + (root.multipleOutputs && root.selectedClient.monitorId ? ' · ' + root.selectedClient.monitorId : '')
                y: flick.y + flick.height + Metrics.space2
                height: root.footerHeight
                spacing: Metrics.space2
                anchors.horizontalCenter: parent.horizontalCenter
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, panel.width - 4 * Metrics.space2 - placeText.implicitWidth - footer.spacing)
                    text: String(root.selectedClient?.title || root.selectedClient?.appClass || '')
                    textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                    font.weight: Font.Medium
                }
                PentadText {
                    id: placeText
                    anchors.verticalCenter: parent.verticalCenter
                    text: footer.place
                    color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap
                }
            }
        }
    }
}
