import QtQuick
import Quickshell
import "../../logic/workspaces.mjs" as Workspaces
import "../../logic/shape-morph.mjs" as MorphLogic
import qs.theme
import qs.components

Item {
    id: root
    required property var services
    required property string outputId
    // On a side bar the strip opens downwards and its slots stand under each other.
    property bool vertical: false
    property bool held: false
    property bool presentationSuppressed: false
    property bool barRegionHovered: false
    property string focusedWorkspaceId: ""
    property int hoveredIndex: -1
    property int lastHoveredIndex: 0
    onHoveredIndexChanged: if (hoveredIndex >= 0) lastHoveredIndex = hoveredIndex
    signal switchRequested(string workspaceId)

    readonly property var hyprland: services.hyprland
    readonly property var state: hyprland ? hyprland.state : ({ kind: 'unavailable' })
    readonly property var value: state.kind === 'ready' ? state.value
        : ({ workspaces: [], outputs: [], focusedOutputId: '', activeTitle: '', activeClass: '' })
    readonly property var choices: Workspaces.workspaceChoicesForOutput(value, outputId,
        services.config ? services.config.documents.layout.workspaceCount : undefined)
    readonly property var workspaceApps: Workspaces.representativeWorkspaceApps(value, outputId)
    readonly property var active: choices.find(function(item) { return item.active; }) || null
    readonly property int activeIndex: active ? choices.indexOf(active) : -1
    // An empty workspace is the Pentad desktop: its slot shows the colour mark where an app icon would be.
    readonly property bool activeEmpty: !!active && !active.occupied
    readonly property bool expanded: !presentationSuppressed && (held || barRegionHovered || hover.hovered || capsule.activeFocus || focusedWorkspaceId !== "")
    readonly property color fg: Theme.tokens.textStrong
    readonly property int slotSize: 32
    // The row's gap and the stride the markers move by are one number: when they differed, the active
    // circle drifted left of its digit by the difference once per slot (8 px off by the fifth).
    readonly property int slotGap: Metrics.space1
    readonly property int slotStride: slotSize + slotGap
    readonly property int circleInset: 2
    readonly property int circleSize: slotSize - circleInset * 2
    property real heldProgress: held ? 1 : 0
    Behavior on heldProgress { PentadEffectsAnimation {} }
    readonly property int restingWidth: 36
    // The bar caps the expanded strip (its height on a side bar) at the room it has; past that the strip scrolls.
    property real maximumWidth: 300
    readonly property real contentWidth: expanded
        ? Math.max(restingWidth, Math.min(300, maximumWidth, choices.length * slotStride - slotGap + 4)) : restingWidth

    width: vertical ? restingWidth : widthEase.value
    height: vertical ? widthEase.value : 40
    implicitWidth: width
    implicitHeight: height
    PentadEasedValue { id: widthEase; to: root.contentWidth }

    function occupancyDescription(occupied) {
        const description = occupied ? "Contains windows" : "Empty workspace";
        return typeof services.text === "function" ? services.text(description) : description;
    }
    function activate(id) {
        if (!hyprland || !id) return;
        if (root.active && String(root.active.id) === String(id)) return;
        switchRequested(String(id));
        hyprland.focusWorkspace(String(id));
    }
    function appIconSources(workspaceId) {
        var app = workspaceApps.find(function(item) { return item.workspaceId === String(workspaceId); });
        if (!app) return [];
        // The model's list is a QML sequence, not a JS Array, and the matcher rejects anything but an Array.
        var entries = Array.from(DesktopEntries.applications.values);
        var candidates = Workspaces.matchWorkspaceDesktopEntries(app, entries);
        var entry = candidates.length ? candidates[0] : null;
        var sources = [];
        for (var c = 0; c < candidates.length; c++) {
            var icon = String(candidates[c].icon || "");
            var iconSource = "";
            if (icon.indexOf("file://") === 0) iconSource = icon;
            else if (icon.indexOf("/") === 0) iconSource = "file://" + icon;
            else if (icon) iconSource = Quickshell.iconPath(icon, true);
            if (iconSource && sources.indexOf(iconSource) < 0) sources.push(iconSource);
        }
        var command = entry ? String(entry.execString || (entry.command || []).join(" ")) : "";
        var steamId = /(?:steam_app_|rungameid\/)(\d+)/i.exec(app.appId + " " + app.appClass + " " + command);
        if (steamId) {
            var home = Quickshell.env("HOME");
            var dataHome = Quickshell.env("XDG_DATA_HOME") || (home ? home + "/.local/share" : "");
            var roots = [];
            if (dataHome) roots.push(dataHome + "/Steam/appcache/librarycache");
            if (home) roots.push(home + "/.steam/steam/appcache/librarycache");
            for (var i = 0; i < roots.length; i++)
                sources.push("file://" + roots[i] + "/" + steamId[1] + "/logo.png");
        }
        var classIcon = String(app.appClass || "").trim().toLocaleLowerCase()
            .replace(/_/g, "-").replace(/[^a-z0-9.-]/g, "");
        if (classIcon && Quickshell.hasThemeIcon(classIcon)) sources.push(Quickshell.iconPath(classIcon, true));
        // An unchecked iconPath of a missing icon loads Qt's placeholder; without a generic icon the number shows.
        const generic = ["application-x-executable", "preferences-system-windows-symbolic"];
        for (let g = 0; g < generic.length; g++) {
            if (Quickshell.hasThemeIcon(generic[g])) {
                sources.push(Quickshell.iconPath(generic[g], true));
                break;
            }
        }
        return sources;
    }
    function revealActiveWorkspace() {
        if (root.vertical) {
            const room = Math.max(0, strip.contentHeight - strip.height);
            const top = Math.max(0, root.activeIndex) * root.slotStride;
            const shown = !root.expanded || !root.active ? strip.contentY
                : top < strip.contentY ? top : Math.max(strip.contentY, top + root.slotSize - strip.height);
            strip.contentY = Math.max(0, Math.min(room, shown));
            return;
        }
        var maxScroll = Math.max(0, strip.contentWidth - strip.width);
        strip.contentX = Math.max(0, Math.min(maxScroll, strip.contentX));
        if (!root.expanded) return;
        if (!root.active) return;
        var left = root.choices.indexOf(root.active) * root.slotStride;
        if (left < strip.contentX) strip.contentX = left;
        else if (left + root.slotSize > strip.contentX + strip.width)
            strip.contentX = Math.min(maxScroll, left + root.slotSize - strip.width);
    }
    function focusSlot(slot) {
        var choice = Workspaces.workspaceChoiceAtSlot(value, outputId, slot);
        var output = value.outputs.find(function(item) {
            return item.id === String(outputId) || item.name === String(outputId);
        });
        if (choice && output && choice.monitor === output.name) activate(choice.id);
    }
    function switchBy(step) {
        if (!choices.length) return;
        var index = choices.findIndex(function(item) { return item.active; });
        if (index < 0) index = 0;
        var next = Math.max(0, Math.min(choices.length - 1, index + step));
        activate(choices[next].id);
    }
    onActiveChanged: Qt.callLater(root.revealActiveWorkspace)
    onExpandedChanged: if (expanded) Qt.callLater(root.revealActiveWorkspace)
    onChoicesChanged: if (focusedWorkspaceId && !choices.some(function(item) { return String(item.id) === focusedWorkspaceId; })) focusedWorkspaceId = ""

    readonly property alias attachmentPlate: capsule
    Rectangle {
        id: capsule
        objectName: "workspace-capsule"
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root.vertical ? parent.height : 36
        radius: Metrics.radiusPill
        // Under a transparent bar this capsule is the left end's plate, so it takes the plates' colour
        // (BarFace): a raised well there stood out lighter than every other capsule on the wallpaper.
        color: activeFocus ? Theme.tokens.surfaceOverlay
            : root.services.config && root.services.config.documents.layout.barTransparent === true
            ? Theme.tokens.surface : Theme.tokens.surfaceRaised
        border.width: 0
        clip: true

        Flickable {
            id: strip
            objectName: "workspace-strip"
            anchors.fill: parent
            anchors.margins: 2
            opacity: root.expanded ? 1 : 0
            visible: opacity > 0
            enabled: root.expanded
            onWidthChanged: root.revealActiveWorkspace()
            onHeightChanged: if (root.vertical) root.revealActiveWorkspace()
            onContentWidthChanged: Qt.callLater(root.revealActiveWorkspace)
            Behavior on opacity { PentadEffectsAnimation {} }
            clip: true
            contentWidth: root.vertical ? width : workspaceRow.width
            contentHeight: root.vertical ? workspaceRow.height : height
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: root.vertical ? Flickable.VerticalFlick : Flickable.HorizontalFlick
            Grid {
                id: workspaceRow
                z: 1
                height: root.vertical ? implicitHeight : strip.height
                rows: root.vertical ? -1 : 1
                columns: root.vertical ? 1 : -1
                spacing: root.slotGap
                Repeater {
                    model: root.choices
                    delegate: Item {
                        id: slot
                        required property var modelData
                        required property int index
                        width: root.slotSize
                        height: root.slotSize
                        readonly property bool keyboardFocused: root.focusedWorkspaceId === String(modelData.id)
                        readonly property bool showsLogo: !!modelData.active && !modelData.occupied && !workspaceIcon.visible
                        // A Play space carries the game glyph where a number would be (logic/workspaces.mjs).
                        readonly property bool play: !!modelData.play
                        readonly property bool hasPicture: workspaceIcon.visible || showsLogo
                        // An occupied slot without artwork is still an app workspace, not a vacant dot.
                        readonly property bool genericApps: !play && !!modelData.occupied && !hasPicture
                        readonly property bool keyedFace: hasPicture || genericApps
                        Rectangle {
                            objectName: "workspace-slot-background-" + modelData.id
                            anchors.fill: parent
                            anchors.margins: root.circleInset
                            radius: Metrics.radiusPill
                            border.width: 0
                            color: workspaceMouse.activeFocus || slot.keyboardFocused
                                ? modelData.active ? Theme.tokens.layerSelected : Theme.tokens.surfaceOverlay
                                : 'transparent'
                            Behavior on color {
                                enabled: !slot.keyboardFocused && !Theme.tokens.reducedMotion
                                PentadColorAnimation {}
                            }
                        }
                        Image {
                            id: workspaceIcon
                            objectName: "expanded-workspace-icon"
                            property var iconSources: root.appIconSources(modelData.id)
                            property int iconIndex: 0
                            source: iconSources.length ? iconSources[Math.min(iconIndex, iconSources.length - 1)] : ""
                            width: 22
                            height: width
                            anchors.centerIn: parent
                            // While Super is held the number takes the slot: the icon gives way completely
                            // instead of sitting behind the digit, so a slot never shows two things at once.
                            opacity: 1 - root.heldProgress
                            scale: (workspaceMouse.containsMouse ? 1.08 : 1) * (1 - 0.2 * root.heldProgress)
                            Behavior on scale { PentadSpatialAnimation { speed: "fast" } }
                            visible: String(source) !== "" && status !== Image.Error
                            fillMode: Image.PreserveAspectFit
                            sourceSize: Qt.size(width * 2, height * 2)
                            smooth: true
                            mipmap: true
                            onIconSourcesChanged: iconIndex = 0
                            onStatusChanged: if (status === Image.Error && iconIndex + 1 < iconSources.length) iconIndex++
                        }
                        PentadLogo {
                            objectName: String(modelData.id) === "1"
                                ? "expanded-workspace-logo" : "expanded-workspace-logo-" + modelData.id
                            colourful: true
                            pixelSize: Metrics.statusIcon
                            anchors.centerIn: parent
                            visible: slot.showsLogo
                            opacity: 1 - root.heldProgress
                            scale: (workspaceMouse.containsMouse ? 1.08 : 1) * (1 - 0.2 * root.heldProgress)
                            Behavior on scale { PentadSpatialAnimation { speed: "fast" } }
                        }
                        Text {
                            textFormat: Text.PlainText
                            objectName: String(modelData.id) === "1"
                                ? "expanded-workspace-fallback" : "expanded-workspace-fallback-" + modelData.id
                            anchors.centerIn: parent
                            visible: !slot.play
                            // A number never spills past its slot: a long one shrinks to fit instead.
                            width: root.slotSize - 4
                            horizontalAlignment: Text.AlignHCenter
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 10
                            text: slot.keyedFace || root.held ? Workspaces.workspaceNumberLabel(modelData) : '•'
                            opacity: slot.keyedFace ? root.heldProgress : 1
                            scale: slot.keyedFace ? 0.8 + 0.2 * root.heldProgress : 1
                            color: slot.keyboardFocused || workspaceMouse.activeFocus || root.held
                                ? Theme.tokens.text : Theme.tokens.textMuted
                            font.family: Qt.fontFamilies().indexOf('Google Sans Flex') >= 0 ? 'Google Sans Flex' : Theme.tokens.fontFamily
                            font.pixelSize: slot.keyedFace || root.held ? 17 : 14
                            font.weight: slot.keyboardFocused || workspaceMouse.activeFocus || root.held ? 700 : Font.Normal
                            renderType: Text.NativeRendering
                            Behavior on color {
                                enabled: !slot.keyboardFocused && !Theme.tokens.reducedMotion
                                PentadColorAnimation {}
                            }
                        }
                        PentadIcon {
                            objectName: (slot.play ? "expanded-workspace-play-" : "workspace-apps-mark-") + slot.modelData.id
                            visible: slot.play || slot.genericApps
                            anchors.centerIn: parent
                            source: Qt.resolvedUrl(slot.play ? "../../assets/icons/spotlight/game.svg"
                                : "../../assets/icons/material/window/grid-view-symbolic.svg")
                            pixelSize: slot.play ? Metrics.statusIcon : Metrics.panelIcon
                            color: slot.keyboardFocused || workspaceMouse.activeFocus || root.held
                                ? Theme.tokens.text : Theme.tokens.textMuted
                            opacity: slot.genericApps ? workspaceIcon.opacity : slot.hasPicture ? root.heldProgress : 1
                            scale: slot.hasPicture ? 0.8 + 0.2 * root.heldProgress : 1
                        }
                        MouseArea {
                            id: workspaceMouse
                            objectName: "workspace-focus-target-" + slot.modelData.id
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            activeFocusOnTab: true
                            onContainsMouseChanged: {
                                if (containsMouse) root.hoveredIndex = index;
                                else if (root.hoveredIndex === index) root.hoveredIndex = -1;
                            }
                            onActiveFocusChanged: {
                                if (activeFocus) root.focusedWorkspaceId = String(modelData.id);
                                else if (root.focusedWorkspaceId === String(modelData.id)) root.focusedWorkspaceId = '';
                            }
                            onClicked: root.activate(modelData.id)
                        }
                        Accessible.name: Workspaces.workspaceDescription(modelData)
                        Accessible.description: root.occupancyDescription(slot.modelData.occupied)
                        Accessible.role: Accessible.Button
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.activate(modelData.id);
                                event.accepted = true;
                            }
                        }
                    }
                }
            }
            Rectangle {
                id: hoverIndicator
                objectName: "hover-workspace-indicator"
                x: root.vertical ? root.circleInset : hoverX.value
                y: root.vertical ? hoverX.value : root.circleInset
                PentadEasedValue {
                    id: hoverX
                    speed: "fast"
                    animated: hoverIndicator.seen && !Theme.tokens.reducedMotion
                    to: root.lastHoveredIndex * root.slotStride + root.circleInset
                }
                width: root.circleSize
                height: root.circleSize
                radius: Metrics.radiusPill
                color: Theme.tokens.surfaceOverlay
                opacity: root.hoveredIndex >= 0 && root.hoveredIndex !== root.activeIndex ? 1 : 0
                z: 0
                property bool seen: false
                Behavior on opacity { PentadEffectsAnimation { speed: "fast" } }
                onOpacityChanged: seen = opacity > 0
            }
            Rectangle {
                id: workspaceIndicator
                objectName: "active-workspace-indicator"
                // The circle flows to the next workspace instead of sliding there: the edge in front
                // runs ahead on a quick spring and the edge behind lets go late, so on the way it is a
                // capsule reaching across, and it thins a little while it is stretched.
                readonly property real restX: Math.max(0, root.activeIndex) * root.slotStride + root.circleInset
                readonly property real stretch: Math.max(0, MorphLogic.flowStretch(leftEdge.value, rightEdge.value, root.circleSize))
                readonly property real along: Math.max(root.circleSize / 2, rightEdge.value - leftEdge.value)
                readonly property real across: root.circleSize * (1 - 0.14 * Math.min(1, stretch))
                readonly property real inset: root.circleInset + (root.circleSize - across) / 2
                x: root.vertical ? inset : leftEdge.value
                y: root.vertical ? leftEdge.value : inset
                width: root.vertical ? across : along
                height: root.vertical ? along : across
                radius: Metrics.radiusPill
                color: Theme.tokens.textFaint
                border.width: 0
                visible: root.activeIndex >= 0
                z: 0
                property bool motionReady: false
                function follow(edge, preset) {
                    edge.stiffness = preset[0];
                    edge.damping = preset[1];
                }
                function flow() {
                    const forward = restX >= leftEdge.target;
                    follow(leftEdge, forward ? MorphLogic.morphSprings.trail : MorphLogic.morphSprings.lead);
                    follow(rightEdge, forward ? MorphLogic.morphSprings.lead : MorphLogic.morphSprings.trail);
                    leftEdge.target = restX;
                    rightEdge.target = restX + root.circleSize;
                    // A hidden strip does not animate: the marker is simply there when it shows again.
                    if (!motionReady || !strip.visible) {
                        leftEdge.snap();
                        rightEdge.snap();
                    }
                }
                onRestXChanged: flow()
                Component.onCompleted: {
                    flow();
                    motionReady = true;
                }
                PentadSpring {
                    id: leftEdge
                }
                PentadSpring {
                    id: rightEdge
                }
                PentadFrameClock {
                    running: strip.visible && !(leftEdge.settled && rightEdge.settled)
                    onTriggered: {
                        leftEdge.advance(frameTime);
                        rightEdge.advance(frameTime);
                    }
                }
            }
            WheelHandler {
                target: strip
                onWheel: function(event) {
                    var delta = event.angleDelta.y < 0 ? root.slotStride * 2 : -root.slotStride * 2;
                    if (root.vertical) strip.contentY = Math.max(0, Math.min(strip.contentHeight - strip.height, strip.contentY + delta));
                    else strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX + delta));
                    event.accepted = true;
                }
            }
        }
        Column {
            objectName: "collapsed-face"
            anchors.centerIn: parent
            spacing: 0
            opacity: root.expanded ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation {} }
            Item {
                width: 30
                height: 24
                Text {
                    textFormat: Text.PlainText
                    objectName: "collapsed-workspace-fallback"
                    anchors.centerIn: parent
                    text: '•'
                    color: Theme.tokens.textMuted
                    font.family: Theme.tokens.fontFamily
                    font.pixelSize: 11
                    visible: !collapsedAppIcon.visible && !collapsedLogo.visible && !collapsedPlay.visible
                }
                PentadIcon {
                    id: collapsedPlay
                    objectName: "collapsed-workspace-play"
                    anchors.centerIn: parent
                    source: Qt.resolvedUrl('../../assets/icons/spotlight/game.svg')
                    pixelSize: Metrics.statusIcon
                    color: Theme.tokens.textMuted
                    visible: !!root.active && !!root.active.play && !collapsedAppIcon.visible
                }
                PentadLogo {
                    id: collapsedLogo
                    objectName: "collapsed-workspace-logo"
                    colourful: true
                    surface: capsule.color
                    pixelSize: Metrics.statusIcon
                    anchors.centerIn: parent
                    visible: root.activeEmpty && !collapsedAppIcon.visible
                }
                Image {
                    id: collapsedAppIcon
                    objectName: "collapsed-workspace-icon"
                    property var iconSources: root.active ? root.appIconSources(root.active.id) : []
                    property int iconIndex: 0
                    anchors.centerIn: parent
                    width: 26
                    height: 26
                    source: iconSources.length ? iconSources[Math.min(iconIndex, iconSources.length - 1)] : ""
                    visible: String(source) !== "" && status !== Image.Error
                    fillMode: Image.PreserveAspectFit
                    sourceSize: Qt.size(width * 2, height * 2)
                    smooth: true
                    mipmap: true
                    onIconSourcesChanged: iconIndex = 0
                    onStatusChanged: if (status === Image.Error && iconIndex + 1 < iconSources.length) iconIndex++
                }
            }
        }
        MouseArea {
            id: capsuleMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            enabled: !root.expanded
            onClicked: if (root.active) root.activate(root.active.id)
            onWheel: function(event) {
                if (!root.choices.length) return;
                var index = root.choices.findIndex(function(item) { return item.active; });
                var step = event.angleDelta.y < 0 ? 1 : -1;
                var next = Math.max(0, Math.min(root.choices.length - 1, index + step));
                root.activate(root.choices[next].id);
                event.accepted = true;
            }
        }
        activeFocusOnTab: true
        Keys.onPressed: function(event) {
            if (root.held && event.key >= Qt.Key_1 && event.key <= Qt.Key_5) {
                root.focusSlot(event.key - Qt.Key_0);
                event.accepted = true;
            } else if (event.key === (root.vertical ? Qt.Key_Up : Qt.Key_Left)) {
                root.switchBy(-1);
                event.accepted = true;
            } else if (event.key === (root.vertical ? Qt.Key_Down : Qt.Key_Right)) {
                root.switchBy(1);
                event.accepted = true;
            }
        }
        Accessible.name: root.active ? Workspaces.workspaceLabel(root.active) : typeof root.services.text === 'function' ? root.services.text('Workspace switcher') : 'Workspace switcher'
        Accessible.role: Accessible.Grouping
    }
    HoverHandler { id: hover; parent: capsule }
}
