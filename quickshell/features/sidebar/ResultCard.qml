pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/file-tools.mjs' as Files
import '../../logic/quick-look.mjs' as Preview

// A finished file job, with the result as the card: the first output fills it like a photo, Done
// and how much smaller sit on top, the name, size and next steps on a dark fade at the bottom.
// The whole card drags the outputs out. Several outputs stand as a stack behind the first one;
// an output without a preview shows its kind on the well instead.
Control {
    id: root
    required property var services
    required property var result
    // Tools that take the outputs, for "Use in another tool"; empty hides the button.
    property var handoffTargets: []
    signal useElsewhere()
    signal dismissed()

    readonly property var outputs: result && result.outputs ? result.outputs : []
    readonly property var first: outputs.length ? outputs[0] : null
    readonly property var facts: Files.resultFacts(result)
    readonly property var info: first && services && services.toolPreviews ? services.toolPreviews.metadata[first.uri] || ({}) : ({})
    readonly property string previewSource: !first ? ''
        : info.thumbnail || (/^image\/(?:png|jpeg|webp|gif|bmp)$/.test(first.mimeType || '') ? first.uri : '')
    readonly property bool pictured: preview.status === Image.Ready
    readonly property int stackDepth: Math.min(2, Math.max(0, outputs.length - 1))
    readonly property real stackStep: 6
    readonly property color glass: Qt.alpha(Theme.tokens.surface, 0.66)

    visible: outputs.length > 0
    implicitWidth: 330
    implicitHeight: visible ? Math.round(width * 0.62) + stackDepth * stackStep : 0
    focusPolicy: Preview.previewUri(root.first) ? Qt.TabFocus : Qt.NoFocus
    Keys.onPressed: event => {
        if (!root.activeFocus || event.modifiers !== Qt.NoModifier || !Preview.previewUri(root.first)) return;
        if (event.key === Qt.Key_Space) {
            if (!event.isAutoRepeat) quickLook.showFile(':0', root);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat) Qt.openUrlExternally(root.first.uri);
        } else return;
        event.accepted = true;
    }
    Accessible.role: Accessible.Grouping
    Accessible.name: [t('Done'), title.text, detail.text].join(', ')

    function t(source, args) {
        if (services && typeof services.text === 'function') return services.text(source, args);
        return String(source).replace(/\{(\w+)\}/g, (match, key) => args && args[key] !== undefined ? String(args[key]) : match);
    }
    function icon(symbol) { return Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg'); }
    function request() { if (first && services && services.toolPreviews) services.toolPreviews.want([first.uri], true); }
    // The card arrives with a short rise from slightly smaller, so a finished job is noticed.
    function arrive() { if (visible && !Theme.tokens.reducedMotion) arrival.restart(); }
    onFirstChanged: { request(); arrive(); }
    Component.onCompleted: { request(); arrive(); }
    ParallelAnimation {
        id: arrival
        NumberAnimation { target: card; property: 'scale'; from: 0.94; to: 1; duration: Motion.longDuration; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
        NumberAnimation { target: card; property: 'opacity'; from: 0; to: 1; duration: Motion.short }
    }

    QuickLookPopup {
        id: quickLook
        parent: root
        owner: root
        services: root.services
        files: root.visible ? Preview.previewFiles(root.outputs) : []
    }

    // The stack: plain sheets behind the card, each a step narrower and lower.
    Repeater {
        model: root.stackDepth
        delegate: ContinuousSurface {
            required property int index
            readonly property int depth: root.stackDepth - index
            x: depth * 10
            y: depth * root.stackStep
            width: root.width - 2 * x
            height: card.height
            extent: Metrics.radiusCard
            fill: Theme.tokens.surfaceRaised
            opacity: 1 - 0.25 * depth
        }
    }

    ContinuousSurface {
        id: card
        width: root.width
        height: root.height - root.stackDepth * root.stackStep
        extent: Metrics.radiusCard
        fill: Theme.tokens.layerWell
        edge: root.visualFocus ? Theme.tokens.accent : 'transparent'
        edgeWidth: Metrics.focusRing
        transformOrigin: Item.Bottom

        Image {
            id: preview
            anchors.fill: parent
            source: root.previewSource
            sourceSize: Qt.size(720, 450)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            opacity: root.pictured ? 1 : 0
            Behavior on opacity { enabled: !Theme.tokens.reducedMotion; NumberAnimation { duration: Motion.short } }
        }
        PentadIcon {
            visible: !root.pictured
            anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: -24 }
            source: root.icon(root.first ? Files.symbolForMime(root.first.mimeType || '', root.first.kind || 'file') : 'tools/input')
            pixelSize: Metrics.menuIcon
            color: Theme.tokens.textMuted
        }
        // The fade the text stands on: readable over any picture.
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: Math.min(parent.height, footer.height + 48)
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(Theme.tokens.surface, 0) }
                GradientStop { position: 0.45; color: Qt.alpha(Theme.tokens.surface, 0.72) }
                GradientStop { position: 1; color: Qt.alpha(Theme.tokens.surface, 0.94) }
            }
        }
        // The whole card drags the outputs out and opens the first on a click.
        FileDragSource {
            anchors.fill: parent
            services: root.services
            uris: root.outputs.map(item => item.uri)
            onActivated: Qt.openUrlExternally(root.first.uri)
        }

        Row {
            objectName: 'result-badges'
            // Inset as wide as the card corner, so the capsules keep their own round (concentric rule 3).
            x: Metrics.space4; y: Metrics.space4
            spacing: Metrics.space2
            Rectangle {
                width: doneRow.implicitWidth + 2 * Metrics.space3 - 2
                height: Metrics.controlSmall
                radius: height / 2
                color: root.glass
                Row {
                    id: doneRow
                    anchors { left: parent.left; leftMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                    spacing: Metrics.space1
                    Rectangle {
                        width: Metrics.exposedIcon; height: width; radius: height / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.tokens.success
                        PentadIcon { anchors.centerIn: parent; source: root.icon('controls/check'); pixelSize: Metrics.panelIcon; color: Theme.tokens.surface }
                    }
                    PentadText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.t('Done')
                        role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textStrong
                    }
                }
            }
            Rectangle {
                objectName: 'result-saved'
                visible: root.facts.saved > 0
                width: savedText.implicitWidth + 2 * Metrics.space3
                height: Metrics.controlSmall
                radius: height / 2
                color: Theme.tokens.accent
                PentadText {
                    id: savedText
                    anchors.centerIn: parent
                    text: '−' + root.facts.saved + '%'
                    role: 'caption'; font.weight: Font.DemiBold; color: Theme.tokens.onAccent
                    font.features: ({ tnum: 1 })
                }
            }
        }
        PentadButton {
            objectName: 'result-dismiss'
            anchors { right: parent.right; rightMargin: Metrics.space4; top: parent.top; topMargin: Metrics.space4 }
            controlHeight: Metrics.controlSmall
            width: Metrics.controlSmall
            restFill: root.glass
            iconSource: root.icon('close')
            iconSize: Metrics.panelIcon
            accessibleName: root.t('Dismiss')
            onClicked: root.dismissed()
        }

        Column {
            id: footer
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Metrics.space3 }
            spacing: Metrics.space1 / 2
            PentadText {
                id: title
                width: parent.width
                text: root.outputs.length > 1 ? root.t('{count} files', { count: root.outputs.length }) : root.first ? root.first.name : ''
                wrapMode: Text.NoWrap; maximumLineCount: 1; elide: Text.ElideMiddle
                font.weight: Font.Medium; color: Theme.tokens.textStrong
            }
            PentadText {
                id: detail
                width: parent.width
                text: root.facts.before && root.facts.inputBytes !== root.facts.outputBytes
                    ? root.t('{size} · was {before}', { size: root.facts.size, before: root.facts.before }) : root.facts.size
                role: 'caption'; color: Theme.tokens.text; opacity: 0.8
                wrapMode: Text.NoWrap; maximumLineCount: 1; elide: Text.ElideRight
                font.features: ({ tnum: 1 })
            }
            Item { width: 1; height: Metrics.space2 }
            Row {
                spacing: Metrics.space2
                PentadButton {
                    objectName: 'result-open'
                    text: root.t('Open')
                    controlHeight: Metrics.controlSmall
                    variant: 'primary'
                    onClicked: Qt.openUrlExternally(root.first.uri)
                }
                PentadButton {
                    controlHeight: Metrics.controlSmall
                    width: Metrics.controlSmall
                    restFill: root.glass
                    iconSource: root.icon('tools/folder-open')
                    iconSize: Metrics.panelIcon
                    accessibleName: root.t('Show in folder')
                    onClicked: Qt.openUrlExternally(Files.parentUri(root.first.uri))
                    PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
                }
                KeepInStashButton {
                    visible: !!root.services.shelf
                    services: root.services
                    uris: root.outputs.map(item => item.uri)
                    restFill: root.glass
                }
                PentadButton {
                    visible: root.handoffTargets.length > 0
                    controlHeight: Metrics.controlSmall
                    width: Metrics.controlSmall
                    restFill: root.glass
                    iconSource: root.icon('tools/input')
                    iconSize: Metrics.panelIcon
                    accessibleName: root.t('Use in another tool')
                    onClicked: root.useElsewhere()
                    PentadToolTip { visible: parent.hovered; text: parent.accessibleName }
                }
            }
        }
    }
}
