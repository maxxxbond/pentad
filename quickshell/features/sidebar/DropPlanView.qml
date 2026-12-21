pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import '../../logic/drop-plan.mjs' as Plan
import '../../logic/tool-catalog.mjs' as Tools

// The catalog while something is dragged over the drawer. On top, the held item; under the
// pointer it turns into what a release would produce. Then up to four one-step targets, the
// tools that take the input (the rest fold away instead of greying out) and the Stash, which
// always keeps it. Targets never move under the pointer: only the header changes.
Item {
    id: root
    required property var sidebar
    property bool active: false
    readonly property var items: sidebar.dragHover.items || []
    readonly property var plan: sidebar.dropPlan
    readonly property var preview: Plan.dropPreview(items, sidebar.dragTarget, sidebar.toolNames)
    readonly property var held: Plan.heldSummary(items)
    readonly property var first: items.length ? items[0] : null
    // Catalog order, so a tool keeps its place from one drag to the next.
    readonly property var rows: Tools.catalogRows(sidebar.toolEntries, { sectioned: true })
    readonly property int takenCount: plan.tools.length
    visible: opacity > 0
    opacity: active ? 1 : 0
    Behavior on opacity { PentadEffectsAnimation {} }

    // Scroll bands overlap real rows. Resolve the visible row at the release coordinates,
    // including after scrolling under a stationary pointer; a gap is genuinely untargeted.
    function edgeRow(edge, x, y) {
        const p = bodyColumn.mapFromItem(edge, x, y);
        const block = bodyColumn.childAt(p.x, p.y);
        const q = bestGrid.mapFromItem(edge, x, y);
        const row = (block === bestGrid ? bestGrid.childAt(q.x, q.y) : block) as PlanRow;
        return row && row.takes ? row : null;
    }
    component PlanRow: Item {
        required property var aim
        property bool takes: true
    }
    function label(value) { return value ? root.sidebar.tr(value.source, value.args) : ''; }
    function same(a, b) { return !!a && !!b && root.sidebar.aimKey(a) === root.sidebar.aimKey(b); }

    // Rises into place as the plan appears, one block after another.
    component Arrival: Translate {
        id: arrival
        property int order: 0
        y: root.active ? 0 : 14
        Behavior on y {
            SequentialAnimation {
                PauseAnimation { duration: root.active && !Theme.tokens.reducedMotion ? arrival.order * 40 : 0 }
                PentadSpatialAnimation {}
            }
        }
    }
    // One drop target: hovering announces it, so the header previews it and the held card leans in.
    component Target: DropArea {
        id: target
        required property var aim
        property var tile: null
        readonly property bool hot: root.same(root.sidebar.dragTarget, aim)
        onEntered: function(drag) {
            const info = root.sidebar.enterDrag(drag, target);
            // A one-step target is listed only for input it takes.
            const takes = aim.kind === 'stash' ? root.sidebar.stashWritable
                : aim.kind === 'tool' ? root.sidebar.toolAccepts(aim.toolId, info) : !!info.mime;
            root.sidebar.offer(drag, takes);
            if (takes) root.sidebar.aimAt(aim, target);
        }
        onPositionChanged: function(drag) { root.sidebar.trackDrag(drag, target); }
        onExited: { root.sidebar.aimAway(aim); root.sidebar.leaveDrag(); }
        onDropped: function(drop) {
            if (aim.kind === 'stash') root.sidebar.dropOnStash(drop, target);
            else root.sidebar.dropOnTile(drop, aim.kind === 'tool' ? { toolId: aim.toolId } : target.tile, target);
        }
    }

    // The held item, and in its place the result of a release on the target under it.
    ContinuousSurface {
        id: header
        objectName: 'sidebar-drop-header'
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 104
        extent: Metrics.radiusCard
        fill: root.preview ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
        Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
        transform: Arrival { order: 0 }
        Item {
            id: what
            anchors { fill: parent; margins: Metrics.space4 }
            opacity: root.preview ? 0 : 1
            Behavior on opacity { PentadEffectsAnimation { speed: 'fast' } }
            transform: Translate { y: root.preview ? -10 : 0; Behavior on y { PentadSpatialAnimation { speed: 'fast' } } }
            FileThumb {
                id: thumb
                anchors.verticalCenter: parent.verticalCenter
                width: 48; height: 48
                services: root.sidebar.services
                uri: root.first && root.first.uri ? root.first.uri : ''
                mimeType: root.first ? root.first.mimeType || '' : ''
                kind: root.first ? root.first.kind : 'file'
                radius: Metrics.radiusMedium
            }
            Column {
                anchors { left: thumb.right; leftMargin: Metrics.space3; right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Metrics.space2
                PentadText {
                    objectName: 'sidebar-drop-title'
                    width: parent.width
                    text: root.label(root.held.title)
                    role: 'section'; font.weight: Font.Medium; solid: true
                    wrapMode: Text.NoWrap; elide: Text.ElideMiddle
                }
                PentadText {
                    objectName: 'sidebar-drop-detail'
                    readonly property bool refused: !root.plan.unknown && !root.plan.tools.length && !root.sidebar.stashWritable
                    width: parent.width
                    text: refused ? root.sidebar.tr('No tool accepts this') : root.label(root.held.detail)
                    role: 'caption'; solid: true
                    color: refused ? Theme.tokens.error : Theme.tokens.textMuted
                    wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
            }
        }
        Item {
            id: result
            objectName: 'sidebar-drop-preview'
            anchors { fill: parent; margins: Metrics.space4 }
            opacity: root.preview ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { PentadEffectsAnimation { speed: 'fast' } }
            transform: Translate { y: root.preview ? 0 : 10; Behavior on y { PentadSpatialAnimation { speed: 'fast' } } }
            // Kept while it fades, so the text does not vanish before the surface does.
            property var shown: null
            Connections {
                target: root
                function onPreviewChanged() { if (root.preview) result.shown = root.preview; }
            }
            Column {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Metrics.space3
                Item {
                    width: parent.width
                    height: fromColumn.implicitHeight
                    Column {
                        id: fromColumn
                        width: (parent.width - 32) / 2
                        spacing: Metrics.space2
                        PentadText {
                            width: parent.width
                            text: result.shown ? root.label(result.shown.from.title) : ''
                            role: 'section'; font.weight: Font.Medium; solid: true; wrapMode: Text.NoWrap; elide: Text.ElideMiddle
                        }
                        PentadText {
                            width: parent.width
                            text: result.shown ? root.label(result.shown.from.detail) : ''
                            role: 'caption'; solid: true; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                    }
                    PentadIcon {
                        id: arrow
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 0
                        source: Qt.resolvedUrl('../../assets/icons/material/media/arrow-forward-symbolic.svg')
                        pixelSize: Metrics.statusIcon
                        color: Theme.tokens.accent
                        Accessible.ignored: true
                        // A small nudge towards the result while it is shown.
                        SequentialAnimation on anchors.horizontalCenterOffset {
                            running: result.visible && !Theme.tokens.reducedMotion
                            loops: Animation.Infinite
                            NumberAnimation { from: 0; to: 3; duration: Motion.slowSpatial; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 3; to: 0; duration: Motion.slowSpatial; easing.type: Easing.InOutSine }
                        }
                    }
                    Column {
                        anchors.right: parent.right
                        width: (parent.width - 32) / 2
                        spacing: Metrics.space2
                        PentadText {
                            objectName: 'sidebar-drop-result'
                            width: parent.width
                            text: result.shown ? root.label(result.shown.to.title) : ''
                            role: 'section'; font.weight: Font.Medium; solid: true; color: Theme.tokens.accent
                            wrapMode: Text.NoWrap; elide: Text.ElideMiddle
                        }
                        PentadText {
                            width: parent.width
                            text: result.shown ? root.label(result.shown.to.detail) : ''
                            role: 'caption'; solid: true; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap; elide: Text.ElideRight
                        }
                    }
                }
                Item {
                    width: parent.width
                    height: noteText.implicitHeight
                    PentadText {
                        id: noteText
                        width: parent.width - releaseText.implicitWidth - Metrics.space3
                        text: result.shown ? root.label(result.shown.note) : ''
                        role: 'caption'; solid: true; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap; elide: Text.ElideRight
                    }
                    PentadText {
                        id: releaseText
                        objectName: 'sidebar-drop-release'
                        anchors.right: parent.right
                        text: result.shown ? root.label(result.shown.release) : ''
                        role: 'caption'; solid: true; font.weight: Font.Medium; wrapMode: Text.NoWrap
                    }
                }
            }
        }
    }

    // Everything between the header and the Stash scrolls; resting on its edges scrolls it too,
    // since the wheel is silent during a drag.
    Flickable {
        id: body
        anchors { left: parent.left; right: parent.right; top: header.bottom; topMargin: Metrics.space5; bottom: stash.top; bottomMargin: Metrics.space3 }
        contentWidth: width
        contentHeight: bodyColumn.implicitHeight
        clip: true
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: bodyColumn
            width: body.width
            spacing: 0
            PentadText {
                visible: root.plan.best.length > 0
                x: 2
                text: root.sidebar.tr('Best for this')
                role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                bottomPadding: Metrics.space2
                transform: Arrival { order: 1 }
            }
            Grid {
                id: bestGrid
                objectName: 'sidebar-drop-best'
                visible: root.plan.best.length > 0
                width: parent.width
                columns: 2; rowSpacing: Metrics.space2; columnSpacing: Metrics.space2
                transform: Arrival { order: 1 }
                Repeater {
                    model: root.plan.best
                    delegate: PlanRow {
                        id: best
                        required property var modelData
                        aim: ({ kind: 'action', tile: modelData })
                        readonly property bool hot: bestDrop.hot
                        readonly property bool dimmed: !!root.sidebar.dragTarget && root.sidebar.dragTarget.kind === 'action' && !hot
                        objectName: 'sidebar-best-' + modelData.toolId + (modelData.actionId ? '-' + modelData.actionId : '')
                        width: (bodyColumn.width - Metrics.space2) / 2
                        height: 96
                        z: hot ? 1 : 0
                        ContinuousSurface {
                            anchors.fill: parent
                            extent: Metrics.radiusCard
                            fill: best.hot ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
                            opacity: best.dimmed ? 0.6 : 1
                            scale: best.hot ? 1.02 : 1
                            Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                            Behavior on opacity { PentadEffectsAnimation {} }
                            Behavior on scale { PentadSpatialAnimation { speed: 'fast' } }
                            // The rim marks only the target under the held item; at rest the cards stay calm.
                            DropOutline {
                                anchors { fill: parent; margins: Metrics.space1 }
                                extent: Metrics.radiusCard - Metrics.space1
                                visible: best.hot
                                active: best.hot
                                strokeWidth: 1.5; dashLength: 6; gapLength: 5
                            }
                            Rectangle {
                                id: well
                                x: Metrics.space3; y: Metrics.space3
                                width: 36; height: 36
                                radius: Metrics.radiusPill
                                color: best.hot ? Theme.tokens.accent : Theme.tokens.layerWell
                                Behavior on color { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                                PentadIcon {
                                    anchors.centerIn: parent
                                    source: Qt.resolvedUrl('../../assets/icons/material/' + best.modelData.symbol + '-symbolic.svg')
                                    pixelSize: Metrics.statusIcon
                                    color: best.hot ? Theme.tokens.onAccent : Theme.tokens.textStrong
                                    Accessible.ignored: true
                                }
                            }
                            PentadText {
                                anchors { left: well.right; leftMargin: Metrics.space3; right: parent.right; rightMargin: Metrics.space3; verticalCenter: well.verticalCenter }
                                text: root.sidebar.tr(best.modelData.label)
                                font.weight: Font.Medium; solid: true
                                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                                lineHeightMode: Text.FixedHeight; lineHeight: Metrics.textBody
                            }
                            Row {
                                x: Metrics.space3
                                anchors { bottom: parent.bottom; bottomMargin: Metrics.space3 }
                                width: parent.width - 2 * Metrics.space3
                                spacing: Metrics.space1
                                PentadIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: Qt.resolvedUrl('../../assets/icons/material/media/arrow-forward-symbolic.svg')
                                    pixelSize: Metrics.panelIcon - 2
                                    color: Theme.tokens.textMuted
                                    Accessible.ignored: true
                                }
                                PentadText {
                                    objectName: 'sidebar-best-hint'
                                    width: parent.width - Metrics.panelIcon - Metrics.space1
                                    text: root.label(best.modelData.hint)
                                    role: 'caption'; solid: true; color: Theme.tokens.textMuted
                                    wrapMode: Text.NoWrap; elide: Text.ElideMiddle
                                }
                            }
                        }
                        Target {
                            id: bestDrop
                            anchors.fill: parent
                            aim: best.aim
                            tile: best.modelData
                        }
                        Accessible.role: Accessible.StaticText
                        Accessible.name: root.sidebar.tr(best.modelData.label)
                    }
                }
            }
            Item {
                width: parent.width
                height: 40
                transform: Arrival { order: 2 }
                PentadText {
                    x: 2; anchors { bottom: parent.bottom; bottomMargin: Metrics.space2 }
                    text: root.sidebar.tr('Open in a tool')
                    role: 'caption'; font.weight: Font.Medium; color: Theme.tokens.textMuted
                }
                PentadText {
                    anchors { right: parent.right; rightMargin: 2; bottom: parent.bottom; bottomMargin: Metrics.space2 }
                    visible: !root.plan.unknown
                    text: root.sidebar.tr('{count} of {total}', { count: root.takenCount, total: root.rows.length })
                    role: 'caption'; color: Theme.tokens.textMuted; font.features: ({ tnum: 1 })
                }
            }
            Repeater {
                model: root.rows
                delegate: PlanRow {
                    id: toolRow
                    required property var modelData
                    readonly property string toolId: modelData.manifest.id
                    takes: root.plan.tools.indexOf(toolId) >= 0
                    aim: ({ kind: 'tool', toolId: toolRow.toolId })
                    objectName: 'sidebar-plan-tool-' + toolId
                    width: bodyColumn.width
                    // Tools that cannot take the input fold away; they are not greyed out.
                    height: takes ? 48 : 0
                    opacity: takes ? 1 : 0
                    visible: height > 0.5
                    clip: true
                    Behavior on height { enabled: root.active; PentadSpatialAnimation {} }
                    Behavior on opacity { PentadEffectsAnimation {} }
                    transform: Arrival { order: 2 }
                    ContinuousSurface {
                        anchors.fill: parent
                        extent: Metrics.radiusMedium
                        fill: toolDrop.hot ? Theme.tokens.surfaceOverlay : 'transparent'
                        Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
                    }
                    DropOutline {
                        anchors { fill: parent; margins: Metrics.space1 }
                        extent: Metrics.radiusMedium - Metrics.space1
                        visible: toolDrop.hot
                        active: true
                        strokeWidth: 1.5; dashLength: 6; gapLength: 5
                    }
                    PentadIcon {
                        id: toolIcon
                        x: 14; anchors.verticalCenter: parent.verticalCenter
                        source: Qt.resolvedUrl('../../assets/icons/material/' + root.sidebar.toolSymbol(toolRow.toolId) + '-symbolic.svg')
                        pixelSize: Metrics.statusIcon
                        color: toolDrop.hot ? Theme.tokens.accent : Theme.tokens.textMuted
                        Accessible.ignored: true
                    }
                    PentadText {
                        anchors { left: toolIcon.right; leftMargin: Metrics.space3; right: purpose.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                        text: root.sidebar.tr(toolRow.modelData.manifest.name)
                        font.weight: Font.Medium; color: Theme.tokens.textStrong
                        wrapMode: Text.NoWrap; elide: Text.ElideRight
                    }
                    PentadText {
                        id: purpose
                        anchors { right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, parent.width * 0.42)
                        text: root.sidebar.tr(root.sidebar.toolPurpose(toolRow.modelData.manifest))
                        role: 'caption'; color: Theme.tokens.textMuted
                        wrapMode: Text.NoWrap; elide: Text.ElideRight
                    }
                    Target {
                        id: toolDrop
                        anchors.fill: parent
                        enabled: toolRow.takes
                        aim: toolRow.aim
                    }
                }
            }
            Item {
                objectName: 'sidebar-plan-hidden'
                visible: root.plan.hidden > 0
                width: parent.width
                height: 40
                transform: Arrival { order: 3 }
                PentadIcon {
                    id: hiddenIcon
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    source: Qt.resolvedUrl('../../assets/icons/material/visibility-off-symbolic.svg')
                    pixelSize: Metrics.panelIcon
                    color: Theme.tokens.textMuted
                    Accessible.ignored: true
                }
                PentadText {
                    anchors { left: hiddenIcon.right; leftMargin: Metrics.space3; right: parent.right; verticalCenter: parent.verticalCenter }
                    text: root.sidebar.services && typeof root.sidebar.services.plural === 'function'
                        ? root.sidebar.services.plural(root.plan.hidden, '{count} tool is hidden: it cannot take this.', '{count} tools are hidden: they cannot take this.')
                        : root.plan.hidden + ' tools are hidden: they cannot take this.'
                    role: 'caption'; color: Theme.tokens.textMuted
                    wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
            }
        }
    }


    Repeater {
        model: [-1, 1]
        delegate: DropArea {
            id: edge
            required property int modelData
            readonly property real last: Math.max(0, body.contentHeight - body.height)
            anchors { left: body.left; right: body.right }
            y: modelData < 0 ? body.y : body.y + body.height - height
            height: 24
            enabled: root.active && (modelData < 0 ? body.contentY > 0 : body.contentY < last)
            function previewRow() {
                if (!edge.containsDrag) return;
                const row = root.edgeRow(edge, edge.drag.x, edge.drag.y);
                if (row) root.sidebar.aimAt(row.aim, row);
                else root.sidebar.aimAway(root.sidebar.dragTarget);
            }
            onEntered: function(drag) {
                root.sidebar.offer(drag, root.sidebar.generalAccepts(root.sidebar.enterDrag(drag, edge)));
                if (drag.accepted) edge.previewRow();
            }
            onPositionChanged: function(drag) { root.sidebar.trackDrag(drag, edge); edge.previewRow(); }
            onExited: root.sidebar.leaveDrag()
            onDropped: function(drop) {
                const row = root.edgeRow(edge, drop.x, drop.y);
                root.sidebar.dropOnTile(drop, row ? row.aim.tile || { toolId: row.aim.toolId } : null, edge);
            }
            Timer {
                interval: 16
                repeat: true
                running: edge.containsDrag
                onTriggered: {
                    body.contentY = Math.max(0, Math.min(edge.last, body.contentY + edge.modelData * 6));
                    edge.previewRow();
                }
            }
        }
    }

    // The Stash keeps anything, so a drag always has somewhere to go. With the Stash card above the
    // plan, that card is the target and this row is not needed.
    Item {
        id: stash
        objectName: 'sidebar-drop-stash'
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: root.sidebar.stashWritable && !root.sidebar.stashCardShown ? 56 : 0
        visible: height > 0
        transform: Arrival { order: 4 }
        ContinuousSurface {
            anchors.fill: parent
            extent: Metrics.radiusCard
            fill: stashDrop.hot ? Theme.tokens.surfaceOverlay : Theme.tokens.surfaceRaised
            Behavior on fill { enabled: !Theme.tokens.reducedMotion; ColorAnimation { duration: Motion.short } }
            DropOutline {
                anchors { fill: parent; margins: Metrics.space1 }
                extent: Metrics.radiusCard - Metrics.space1
                visible: stashDrop.hot
                active: stashDrop.hot
                strokeWidth: 1.5; dashLength: 6; gapLength: 5
            }
        }
        PentadIcon {
            id: stashIcon
            x: Metrics.space4; anchors.verticalCenter: parent.verticalCenter
            source: Qt.resolvedUrl('../../assets/icons/material/tools/folder-open-symbolic.svg')
            pixelSize: Metrics.statusIcon
            color: stashDrop.hot ? Theme.tokens.accent : Theme.tokens.textMuted
            Accessible.ignored: true
        }
        PentadText {
            anchors { left: stashIcon.right; leftMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
            text: root.sidebar.tr('Keep in Stash')
            font.weight: Font.Medium; color: Theme.tokens.textStrong
        }
        PentadText {
            anchors { right: parent.right; rightMargin: Metrics.space4; verticalCenter: parent.verticalCenter }
            text: root.sidebar.tr('For later')
            role: 'caption'; color: Theme.tokens.textMuted
        }
        Target {
            id: stashDrop
            anchors.fill: parent
            aim: ({ kind: 'stash' })
        }
    }
}
