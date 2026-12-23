pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/wallpaper.mjs" as Rules

// The wallpaper folder as a grid of thumbnails. A click applies the image to the chosen
// target (every screen or one); the applied image sits inset on a tonal frame with a check.
// Thumbnails decode at card size in the background (JPEG decodes scaled, so 6K photos stay cheap).
FocusScope {
    id: root
    property var images: []
    // Frames of the videos among `images` (services.wallpaper.stills), shown in their place.
    property var stills: ({})
    property string current: ""
    property var screens: []
    property string target: ""
    property string folderLabel: ""
    property string allScreensLabel: "All screens"
    property string screenLabel: "Screen"
    property string unavailableScreenLabel: "Screen unavailable"
    property string randomLabel: "Random"
    property string chooseLabel: "Choose file…"
    property string emptyTitle: "No images in this folder"
    signal chosen(string path)
    signal randomRequested()
    signal fileRequested()
    signal targetSelected(string output)
    // The image the pointer rests on ("" when it leaves), for a preview elsewhere on the page.
    signal pointed(string path)

    // An applied image from outside the folder still shows, first.
    readonly property var entries: root.current && (images || []).indexOf(root.current) < 0
        ? [root.current].concat(images || []) : (images || [])
    readonly property int count: entries.length
    readonly property real gap: Metrics.space2
    readonly property int columns: Math.max(1, Math.floor((width + gap) / (152 + gap)))
    readonly property real cardWidth: Math.max(1, Math.floor((width - gap * (columns - 1)) / columns))
    readonly property real cardHeight: Math.round(cardWidth * 10 / 16)
    readonly property int tabIndex: Math.max(0, entries.indexOf(current))
    readonly property alias repeater: cards
    readonly property var targetMenu: Rules.galleryTargets(screens, target, allScreensLabel, unavailableScreenLabel)
    readonly property bool showTarget: screens.length > 1 || target !== ""
    readonly property bool canApply: enabled && targetMenu.available
    implicitWidth: 480
    implicitHeight: toolbar.height + Metrics.space3 + (count > 0 ? grid.height : empty.height)

    function fileUrl(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/"); }
    function focusCard(index) {
        const card = cards.itemAt(Math.max(0, Math.min(count - 1, index)));
        if (card) card.forceActiveFocus(Qt.TabFocusReason);
    }
    function chooseTarget(output) {
        if (output !== "" && !screens.some(screen => screen.value === output)) return;
        if (target !== output) targetSelected(output);
    }
    function applyCard(path) {
        if (canApply) chosen(path);
    }

    // Outside a card the toolbar keeps the two lines of the settings grid: the screen picker starts
    // on the leading line and the actions end on the trailing one, at the height of a row's control.
    Item {
        id: toolbar
        x: Metrics.settingsRowInset
        width: Math.max(0, parent.width - 2 * Metrics.settingsRowInset)
        // Measure the expanded actions without depending on the compact icon, so the
        // breakpoint cannot oscillate as the icon gives room back to the picker.
        readonly property real fullRandomWidth: Math.max(Metrics.controlSmall,
            Math.ceil(randomMeasure.advanceWidth) + 2 * Metrics.space2)
        readonly property real fullActionsWidth: fullRandomWidth + actions.spacing + choose.implicitWidth
        readonly property real compactActionsWidth: Metrics.controlSmall + actions.spacing + choose.implicitWidth
        readonly property bool segmented: root.showTarget && root.targetMenu.available
            && width >= targets.implicitWidth + Metrics.space3 + fullActionsWidth
        readonly property bool compact: root.showTarget ? !segmented : fullActionsWidth > width
        readonly property bool stacked: root.showTarget && compact
            && width < compactActionsWidth + Metrics.space3 + 3 * Metrics.controlMedium
        height: Metrics.controlSmall + (stacked ? Metrics.space2 + Metrics.controlSmall : 0)
        TextMetrics {
            id: randomMeasure
            text: root.randomLabel
            font.family: Theme.tokens.fontFamily
            font.pixelSize: Metrics.textBody
        }
        PentadSegmented {
            id: targets
            visible: toolbar.segmented
            anchors.left: parent.left
            implicitHeight: Metrics.controlSmall
            segmentMinimumWidth: Metrics.space6 * 2
            width: implicitWidth
            options: root.targetMenu.options
            value: root.target
            accessibleName: root.screenLabel
            enabled: root.enabled
            onActivated: function(value) { root.chooseTarget(String(value)); }
        }
        PentadComboBox {
            id: outputPicker
            objectName: "wallpaper-target-dropdown"
            visible: root.showTarget && toolbar.compact
            enabled: root.enabled
            height: Metrics.controlSmall
            width: toolbar.stacked ? toolbar.width : Math.max(0, toolbar.width - actions.width - Metrics.space3)
            model: root.targetMenu.options
            textRole: "label"
            valueRole: "value"
            currentIndex: root.targetMenu.options.findIndex(item => item.value === root.target)
            accessibleName: root.screenLabel
            onActivated: function(index) {
                const choice = root.targetMenu.options[index];
                if (choice) root.chooseTarget(choice.value);
                currentIndex = Qt.binding(() => root.targetMenu.options.findIndex(item => item.value === root.target));
            }
            onVisibleChanged: if (!visible && popup?.visible) popup.close()
        }
        Row {
            id: actions
            anchors.right: parent.right
            y: toolbar.stacked ? Metrics.controlSmall + Metrics.space2 : 0
            spacing: Metrics.space2
            PentadButton {
                id: random
                objectName: "wallpaperRandom"
                variant: "quiet"
                width: toolbar.compact ? Metrics.controlSmall : toolbar.fullRandomWidth
                controlHeight: Metrics.controlSmall
                text: toolbar.compact ? "" : root.randomLabel
                iconSource: toolbar.compact ? Qt.resolvedUrl("../../assets/icons/pentad/shuffle-symbolic.svg") : ""
                accessibleName: root.randomLabel
                requestedEnabled: root.canApply && (root.images || []).length > 1
                onClicked: root.randomRequested()
                // This stable input region never reads the button's measured width or the
                // popup's size. Moving the hint cannot run the toolbar measurement again.
                Item {
                    id: randomHintAnchor
                    anchors.fill: parent
                    readonly property bool wantsHint: toolbar.compact && (randomHover.hovered || random.visualFocus)
                    // A warm hint can open immediately and move pointer ownership. Let the
                    // hover binding finish before a popup change can feed back into it.
                    function updateHint() { randomHint.shown = wantsHint; }
                    onWantsHintChanged: Qt.callLater(updateHint)
                    HoverHandler { id: randomHover; enabled: toolbar.compact }
                    PentadHint {
                        id: randomHint
                        objectName: "wallpaper-random-hint"
                        text: random.accessibleName
                    }
                }
            }
            PentadButton {
                id: choose
                objectName: "wallpaperChoose"
                variant: "primary"
                controlHeight: Metrics.controlSmall
                width: Math.min(implicitWidth, Math.max(0, toolbar.width - random.width - actions.spacing))
                text: root.chooseLabel
                accessibleName: root.chooseLabel
                requestedEnabled: root.canApply
                onClicked: root.fileRequested()
            }
        }
    }

    Grid {
        id: grid
        y: toolbar.height + Metrics.space3
        width: parent.width
        visible: root.count > 0
        columns: root.columns
        spacing: root.gap
        Accessible.role: Accessible.List
        Repeater {
            id: cards
            model: root.entries
            delegate: Control {
                id: card
                required property int index
                required property string modelData
                readonly property bool selected: modelData === root.current
                readonly property string name: Rules.displayName(modelData)
                objectName: "wallpaperCard_" + index
                width: root.cardWidth
                height: root.cardHeight
                activeFocusOnTab: index === root.tabIndex || activeFocus
                Accessible.role: Accessible.RadioButton
                Accessible.name: name
                Accessible.checkable: true
                Accessible.checked: selected
                Accessible.onPressAction: root.applyCard(modelData)
                Keys.onPressed: function(event) {
                    const step = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1
                        : event.key === Qt.Key_Up ? -root.columns : event.key === Qt.Key_Down ? root.columns : 0;
                    if (step !== 0) { root.focusCard(index + step); event.accepted = true; return; }
                    if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.applyCard(modelData);
                        event.accepted = true;
                    }
                }

                // The applied image sits inset on a tonal frame; the others fill the card.
                ContinuousSurface {
                    anchors.fill: parent
                    extent: Metrics.radiusCard
                    fill: card.selected ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                    edge: card.visualFocus ? Theme.tokens.accent : "transparent"
                    edgeWidth: Metrics.focusRing
                    clipContent: false
                }
                ContinuousSurface {
                    id: frame
                    property real inset: card.selected ? 4 : 0
                    x: inset
                    y: inset
                    width: card.width - 2 * inset
                    height: card.height - 2 * inset
                    extent: Metrics.radiusCard - inset
                    fill: Theme.tokens.surfaceRaised
                    Behavior on inset { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short; easing.type: Motion.easeStandard } }
                    Image {
                        id: thumb
                        objectName: "wallpaperThumb"
                        anchors.fill: parent
                        readonly property string still: Rules.isVideoPath(card.modelData) ? (root.stills[card.modelData] || "") : card.modelData
                        source: still ? root.fileUrl(still) : ""
                        sourceSize: Qt.size(320, 200)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        scale: cardHover.hovered && !card.selected ? 1.04 : 1
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on scale { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.medium; easing.type: Motion.easeStandard } }
                        Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                    }
                    PentadIcon {
                        anchors.centerIn: parent
                        visible: thumb.status === Image.Error || thumb.still === ""
                        source: Qt.resolvedUrl(Rules.isVideoPath(card.modelData) ? "../../assets/icons/tabler/video-symbolic.svg"
                            : "../../assets/icons/tabler/photo-symbolic.svg")
                        pixelSize: Metrics.statusIcon
                        color: Theme.tokens.textMuted
                        Accessible.ignored: true
                    }
                    // The name appears on hover only, over a scrim that keeps it readable on any image.
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Metrics.space6
                        opacity: cardHover.hovered || card.visualFocus ? 1 : 0
                        gradient: Gradient {
                            GradientStop { position: 0; color: "transparent" }
                            GradientStop { position: 1; color: Theme.tokens.scrim }
                        }
                        Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
                        PentadText {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: Metrics.space2
                            text: card.name
                            textFormat: Text.PlainText
                            role: "caption"
                            solid: true
                            color: Theme.tokens.onGlass
                            elide: Text.ElideMiddle
                            wrapMode: Text.NoWrap
                        }
                    }
                }
                // A live wallpaper (a video or a GIF) carries a play mark, since its still looks like any picture.
                Rectangle {
                    objectName: "wallpaperLiveMark"
                    visible: Rules.isLivePath(card.modelData)
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: checkMark.anchors.margins
                    width: checkMark.width
                    height: checkMark.height
                    radius: width / 2
                    color: Theme.tokens.surface
                    PentadIcon {
                        anchors.centerIn: parent
                        source: Qt.resolvedUrl("../../assets/icons/material/media/play-arrow-symbolic.svg")
                        pixelSize: Metrics.panelIcon
                        color: Theme.tokens.textMuted
                        Accessible.ignored: true
                    }
                }
                Rectangle {
                    id: checkMark
                    objectName: "wallpaperCheck"
                    visible: card.selected
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 10
                    width: 22
                    height: 22
                    radius: width / 2
                    color: Theme.tokens.surface
                    PentadIcon {
                        anchors.centerIn: parent
                        source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                        pixelSize: 16
                        color: Theme.tokens.accent
                        Accessible.ignored: true
                    }
                }
                HoverHandler {
                    id: cardHover
                    enabled: root.enabled
                    cursorShape: root.canApply ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onHoveredChanged: root.pointed(hovered ? card.modelData : "")
                }
                TapHandler {
                    enabled: root.enabled
                    onTapped: { card.forceActiveFocus(); root.applyCard(card.modelData); }
                }
            }
        }
    }

    // Empty folder: say which folder, offer the file chooser.
    Rectangle {
        id: empty
        objectName: "wallpaperEmpty"
        y: toolbar.height + Metrics.space3
        visible: root.count === 0
        width: parent.width
        height: 136
        radius: Metrics.radiusCard
        color: Theme.tokens.layerWash
        Column {
            anchors.centerIn: parent
            width: parent.width - 32
            spacing: Metrics.space1
            PentadIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                source: Qt.resolvedUrl("../../assets/icons/tabler/photo-symbolic.svg")
                pixelSize: Metrics.menuIcon
                color: Theme.tokens.textMuted
                Accessible.ignored: true
            }
            Item { width: 1; height: 4 }
            PentadText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.emptyTitle
                textFormat: Text.PlainText
                font.weight: Font.Medium
                solid: true
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }
            PentadText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.folderLabel
                textFormat: Text.PlainText
                role: "caption"
                color: Theme.tokens.textMuted
                solid: true
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
            }
        }
    }
}
