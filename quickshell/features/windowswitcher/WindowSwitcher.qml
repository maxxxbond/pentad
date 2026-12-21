pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.theme
import qs.components
import "../overview" as Overview
import "../../logic/windowswitcher.mjs" as Logic
import "../../logic/game-identification.mjs" as Games

// Alt+Tab. The newest windows stand alone in the top row, each in its own proportions; every other
// window is folded into one stack per app in the row below, so a dozen browser windows take one
// place. ↓ opens the selected stack in place, ↑ folds it. Only the selected window spells out its
// title, on one line under the rows.
Item {
    id: root
    required property var services
    required property var navigation
    readonly property var session: navigation?.session || null
    readonly property var candidates: session?.candidates || []
    readonly property string selectedId: String(navigation?.selectedWindow?.instanceId || session?.selectedInstanceId || '')
    readonly property var selectedClient: candidates.find(c => c.instanceId === selectedId) || null
    readonly property var selectedStack: Logic.switcherStackOf(session, selectedId)
    readonly property bool applicationMode: navigation?.mode === 'application'
    readonly property bool multipleOutputs: (navigation?.snapshot?.desktop?.outputs || []).length > 1
    readonly property bool canCapture: services?.compositor?.capabilities?.windowCapture !== false
        && !(services?.preview || services?.safeMode)
    // The screen this switcher is drawn on; the pictures scale with it.
    property real screenHeight: 1080
    // Concentric corners: picture, card (picture + padding), panel (card + panel inset).
    readonly property int padding: Metrics.space2
    readonly property int cardRadius: Metrics.radiusTag + padding
    readonly property int inset: Metrics.space2
    readonly property int groupInset: Metrics.space1
    // A folded stack shows two sheets of its other windows above its front picture.
    readonly property int sheetStep: Metrics.space1
    readonly property int labelHeight: Metrics.panelIcon + padding
    readonly property int headerHeight: applicationMode ? Metrics.controlSmall + Metrics.space2 : 0
    readonly property int footerHeight: Metrics.space5
    readonly property int stackLift: 2 * sheetStep
    readonly property int chromeHeight: 2 * inset + headerHeight + 2 * padding + labelHeight + Metrics.space2 + footerHeight
    readonly property var layout: Logic.switcherLayout(session, { screenHeight: screenHeight,
        availableWidth: width - 2 * inset - 2 * Metrics.space2, chrome: chromeHeight + 48 + stackRowHeightGuess,
        gap: Metrics.space1, padding: padding, inset: groupInset })
    // Session refreshes and keyboard steps allocate new layout arrays. Preserve each window's
    // Card (and its frozen screencopy) while its title, selection or position changes.
    KeyedRows { id: recentRows; keyField: 'instanceId'; items: root.layout.recent.items }
    KeyedRows { id: stackRows; keyField: 'instanceId'; items: root.layout.stacks.items }
    readonly property var emptySlot: ({ x: 0, width: 0, inner: 0, previewWidth: 1, previewHeight: 1 })
    // The stack row takes about half the recent row; the recent row leaves room for it.
    readonly property int stackRowHeightGuess: Math.round(Math.min(380, screenHeight * 0.26) * 0.55) + stackLift + 2 * padding + labelHeight
    readonly property int recentCardHeight: layout.recent.height + 2 * padding + labelHeight
    readonly property bool hasStacks: layout.stacks.items.length > 0
    readonly property int stackCardHeight: hasStacks ? layout.stacks.height + stackLift + 2 * padding + labelHeight : 0
    readonly property int stackRowHeight: hasStacks ? stackCardHeight + 2 * groupInset : 0
    readonly property int dividerHeight: hasStacks ? 2 * Metrics.space2 + 1 : 0
    readonly property int contentWidth: Math.max(layout.recent.contentWidth, layout.stacks.contentWidth, 240)
    implicitWidth: 608
    implicitHeight: 2 * inset + headerHeight + recentCardHeight + dividerHeight + stackRowHeight + Metrics.space2 + footerHeight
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
    function activate(client) {
        navigation.selectWindow(refFor(client));
        if (typeof navigation.activateSelected === 'function') navigation.activateSelected();
        else navigation.commit();
    }
    // A click on a folded stack opens it, so the window can be picked; a click on a window opens it.
    function press(client, count) {
        if (count > 1) {
            navigation.selectWindow(refFor(client));
            navigation.openSwitcherStack();
        } else activate(client);
    }
    function keepVisible(flick, slot) {
        if (!slot) return;
        if (slot.x < flick.contentX) flick.contentX = slot.x;
        else if (slot.x + slot.width > flick.contentX + flick.width) flick.contentX = slot.x + slot.width - flick.width;
    }
    function ensureSelectedVisible() {
        const recentIndex = layout.recentClients.findIndex(c => c.instanceId === selectedId);
        if (recentIndex >= 0) keepVisible(recentFlick, layout.recent.items[recentIndex]);
        const stackItem = layout.stacks.items.find(item => item.client.instanceId === selectedId);
        if (stackItem) keepVisible(stackFlick, stackItem);
    }
    onSelectedIdChanged: Qt.callLater(ensureSelectedVisible)
    onLayoutChanged: Qt.callLater(ensureSelectedVisible)

    // One window: its picture over a line naming its app (or, inside one app, its title). A stack
    // carries the count of its windows; while it is selected and folded a chevron says ↓ opens it.
    component Card: ContinuousSurface {
        id: card
        required property var slot
        readonly property var client: slot.client || null
        required property int pictureHeight
        property int count: 1
        property bool titled: false
        property int lift: 0
        readonly property bool selected: client?.instanceId === root.selectedId
        readonly property var app: root.appFor(client)
        readonly property bool game: root.isGame(client)
        readonly property bool folded: count > 1
        width: slot.width
        height: pictureHeight + lift + 2 * root.padding + root.labelHeight
        extent: root.cardRadius
        fill: selected ? Theme.tokens.surfaceOverlay : hover.hovered ? Theme.tokens.surfaceRaised : 'transparent'
        Accessible.name: folded ? root.tr('{app}, {count} windows', { app: app.name, count: count })
            : String(client?.title || app.name || '')
        Accessible.role: Accessible.Button
        HoverHandler { id: hover }
        // The other windows of a stack, as two sheets standing behind its front picture.
        Repeater {
            model: card.folded ? [2, 1] : []
            delegate: Rectangle {
                required property int modelData
                x: root.padding + (card.slot.inner - card.slot.previewWidth) / 2 + modelData * Metrics.space2
                y: root.padding + (2 - modelData) * root.sheetStep
                width: Math.max(1, card.slot.previewWidth - 2 * modelData * Metrics.space2)
                height: root.sheetStep + Metrics.radiusTag
                radius: Metrics.radiusTag
                color: Theme.tokens.text
                opacity: modelData === 1 ? 0.24 : 0.12
            }
        }
        Overview.WindowPreview {
            id: preview
            x: root.padding + (card.slot.inner - width) / 2
            y: root.padding + card.lift + (card.pictureHeight - height) / 2
            width: card.slot.previewWidth; height: card.slot.previewHeight
            client: card.client
            showFallbackTitle: false
            showIconWithContent: false
            captureEnabled: !!card.client && root.navigation.revealed && root.canCapture && card.visible
            source: captureEnabled && root.services?.hyprland
                ? root.services.hyprland.captureSourceFor(root.refFor(card.client)) : null
        }
        // A game says so on its picture, the same mark the overview uses.
        ContinuousSurface {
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
            x: root.padding
            y: 2 * root.padding + card.lift + card.pictureHeight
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
                    - (countChip.visible ? countChip.width + parent.spacing : 0)
                    - (chevron.visible ? chevron.width + parent.spacing : 0)
                text: card.titled ? String(card.client?.title || card.app.name) : card.app.name
                textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                color: card.selected ? Theme.tokens.text : Theme.tokens.textMuted
                font.weight: card.selected ? Font.Medium : Font.Normal
            }
            ContinuousSurface {
                id: countChip
                visible: card.folded
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(height, countText.implicitWidth + 2 * Metrics.space2); height: Metrics.panelIcon + Metrics.space1
                capsule: true
                fill: card.selected ? Theme.tokens.layerHandle : Theme.tokens.layerTrack
                PentadText {
                    id: countText
                    anchors.centerIn: parent
                    role: 'caption'; font.weight: Font.Medium
                    font.features: ({ "tnum": 1 })
                    text: String(card.count)
                    color: card.selected ? Theme.tokens.text : Theme.tokens.textMuted
                }
            }
            PentadChevron {
                id: chevron
                visible: card.folded && card.selected
                anchors.verticalCenter: parent.verticalCenter
                direction: 'down'
                color: Theme.tokens.text
            }
        }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.press(card.client, card.count) }
    }

    ContinuousSurface {
        id: panel
        objectName: 'window-switcher-panel'
        width: Math.min(root.width, root.contentWidth + 2 * root.inset + 2 * Metrics.space2)
        height: root.implicitHeight
        anchors.centerIn: parent
        extent: root.cardRadius + root.inset
        fill: Theme.tokens.surface
        MouseArea { anchors.fill: parent; onClicked: {} }
        Item {
            anchors.fill: parent; anchors.margins: root.inset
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
                id: recentFlick
                objectName: 'window-switcher-recent'
                y: root.headerHeight
                width: parent.width; height: root.recentCardHeight
                contentWidth: Math.max(width, root.layout.recent.contentWidth)
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Repeater {
                    model: recentRows.model
                    delegate: Card {
                        required property string key
                        required property int index
                        objectName: 'window-switcher-card-' + index
                        slot: recentRows.item(key) || root.emptySlot
                        pictureHeight: root.layout.recent.height
                        // Inside one app the name repeats, so each picture carries its title.
                        titled: root.applicationMode
                        x: slot.x + Math.max(0, (recentFlick.width - root.layout.recent.contentWidth) / 2)
                    }
                }
            }
            PentadSeparator {
                visible: root.hasStacks
                y: recentFlick.y + recentFlick.height + Metrics.space2 - topPadding
                width: parent.width
            }
            Flickable {
                id: stackFlick
                objectName: 'window-switcher-stacks'
                visible: root.hasStacks
                y: recentFlick.y + recentFlick.height + root.dividerHeight
                width: parent.width; height: root.stackRowHeight
                contentWidth: Math.max(width, root.layout.stacks.contentWidth)
                contentHeight: height
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                readonly property real lead: Math.max(0, (width - root.layout.stacks.contentWidth) / 2)
                // An open stack: its windows side by side on one raised field.
                Repeater {
                    model: root.layout.stacks.groups.length
                    delegate: ContinuousSurface {
                        required property int index
                        readonly property var group: root.layout.stacks.groups[index] || root.emptySlot
                        objectName: 'window-switcher-open-stack'
                        x: stackFlick.lead + group.x
                        y: root.stackLift - root.groupInset
                        width: group.width
                        height: root.stackCardHeight - root.stackLift + 2 * root.groupInset
                        extent: root.cardRadius + root.groupInset
                        fill: Theme.tokens.surfaceRaised
                    }
                }
                Repeater {
                    model: stackRows.model
                    delegate: Card {
                        required property string key
                        required property int index
                        objectName: 'window-switcher-stack-' + index
                        slot: stackRows.item(key) || root.emptySlot
                        count: slot.count || 1
                        pictureHeight: root.layout.stacks.height
                        // Folded stacks lift their picture under the sheets; open ones line up with them.
                        lift: slot.open ? 0 : root.stackLift
                        y: slot.open ? root.stackLift : 0
                        titled: !!slot.open
                        x: stackFlick.lead + slot.x
                    }
                }
            }
            // Only the selected window spells out its title; where it lives follows, muted, then
            // the one key that does something new here.
            Row {
                id: footer
                objectName: 'window-switcher-title'
                readonly property string place: !root.selectedClient ? ''
                    : (root.isGame(root.selectedClient) ? root.tr('Play')
                        : root.tr('Workspace ') + String(root.selectedClient.workspaceId || ''))
                        + (root.multipleOutputs && root.selectedClient.monitorId ? ' · ' + root.selectedClient.monitorId : '')
                readonly property string key: !root.selectedStack || root.selectedStack.windows.length < 2 ? ''
                    : root.selectedStack.app === root.session?.openApp ? '↑' : '↓'
                y: root.headerHeight + root.recentCardHeight + root.dividerHeight + root.stackRowHeight + Metrics.space2
                height: root.footerHeight
                spacing: Metrics.space2
                anchors.horizontalCenter: parent.horizontalCenter
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, panel.width - 4 * Metrics.space2 - placeText.implicitWidth
                        - (keyHint.visible ? keyHint.width + footer.spacing : 0) - footer.spacing)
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
                Row {
                    id: keyHint
                    objectName: 'window-switcher-stack-key'
                    visible: footer.key !== ''
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: Metrics.space2
                    spacing: Metrics.space2
                    PentadKeycap {
                        id: keycap
                        text: footer.key
                        base: Theme.tokens.surface
                        width: size; height: size
                    }
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: footer.key === '↑' ? root.tr('Fold') : root.tr('Show all')
                        color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap
                    }
                }
            }
        }
    }
}
