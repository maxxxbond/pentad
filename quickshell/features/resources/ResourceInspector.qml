pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQml.Models
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import "../../logic/resource-inspector-visuals.mjs" as Visual

Item {
    id: root
    objectName: "resource-inspector"
    required property var services
    property string resource: "cpu"
    property var history: []
    property var gpuDevices: []
    property var gpuReport: null
    property bool paused: false
    // The transport must explicitly establish freshness. Retained history alone
    // is never a reason to indicate that the sampler is live.
    property string streamState: "inactive"
    property string problem: ""
    property bool mapMode: false
    property real selectedTime: -1
    property string selectedGroupId: ""
    property string selectedProcessId: ""
    property var paletteSlots: []
    readonly property var colorIds: graph.series.filter(id => id !== Visual.otherId && id !== Visual.unattributedId)
        .concat(groupRows.map(group => group.id).filter(id => id !== Visual.idleId && id !== Visual.unattributedId
            && !graph.series.includes(id)))
    onColorIdsChanged: paletteSlots = Visual.colorSlots(colorIds, paletteSlots)
    signal routeRequested(string resource)
    signal togglePauseRequested()
    signal closeRequested()
    readonly property var newest: Visual.latest(history)
    readonly property var sample: Visual.sampleAt(history, selectedTime)
    readonly property var cpu: Visual.readyCpu(sample)
    readonly property var groupRows: Visual.blocks(cpu).filter(row => row.id !== Visual.idleId || mapMode)
    readonly property string activeGroupId: selectedGroupId || (groupRows.length ? groupRows[0].id : "")
    readonly property var activeGroup: groupRows.find(row => row.id === activeGroupId) || null
    readonly property var selectedProcesses: activeGroup && activeGroup.processes ? activeGroup.processes : []
    readonly property var activeProcess: selectedProcesses.find(row => row.id === selectedProcessId) || null
    readonly property var graph: Visual.trace(history)
    readonly property var latestRam: newest && newest.ram && newest.ram.status === "ready" ? newest.ram : null
    readonly property var latestNetwork: newest && newest.network && newest.network.status === "ready" ? newest.network : null
    readonly property var selectedGPU: {
        const card = resource.startsWith("gpu:") ? resource.slice(4) : "";
        return gpuDevices.find(device => device.id === card) || null;
    }
    readonly property var gpuRows: gpuReport && selectedGPU && gpuReport.deviceId === selectedGPU.id
        && gpuReport.status === "ready" ? gpuReport.rows || [] : []
    readonly property var ramRows: latestRam ? latestRam.processes || [] : []
    readonly property bool gpuRoute: resource.startsWith("gpu")
    readonly property var activeReport: gpuRoute
        ? (selectedGPU && gpuReport && selectedGPU.id === gpuReport.deviceId ? gpuReport : null)
        : resource === "cpu" ? sample : newest
    readonly property string reportStatus: !activeReport ? ""
        : gpuRoute ? activeReport.status : activeReport[resource]?.status || ""
    readonly property bool live: !paused && streamState === "sampling" && reportStatus === "ready"
        && (resource !== "cpu" || selectedTime < 0)
    readonly property string readingState: paused ? "paused"
        : streamState === "failed" ? (activeReport ? "stale" : "unavailable")
        : streamState === "waiting" ? "waiting"
        : streamState !== "sampling" ? "unavailable"
        : reportStatus === "ready" ? (live ? "live" : "historical")
        : reportStatus === "unavailable" ? "unavailable" : "waiting"
    readonly property string readingTime: activeReport ? Qt.formatDateTime(new Date(activeReport.time), "yyyy-MM-dd hh:mm:ss") : ""
    function stateLabel() {
        switch (readingState) {
        case "paused": return tr("Paused");
        case "stale": return tr("Stale");
        case "waiting": return tr("Waiting");
        case "historical": return tr("Historical sample");
        case "live": return tr("Live");
        default: return tr("Unavailable");
        }
    }
    function sampleLabel() {
        if (!readingTime) return "";
        return reportStatus === "ready"
            ? tr(gpuRoute ? "Client sample at {time}" : "Sample at {time}", {time:readingTime})
            : tr("Report at {time}", {time:readingTime});
    }
    ListModel { id: groupListModel }
    ListModel { id: processListModel }
    ListModel { id: ramListModel }
    ListModel { id: gpuListModel }
    function syncIds(model, rows) {
        if (!model) return;
        const ids = rows.map(row => String(row.id));
        // Reorder only delegates whose rank changed. Retain the identity of focused
        // controls as the sample data changes, instead of destroying each row on every tick.
        for (let i=model.count-1; i>=0; i--)
            if (!ids.includes(model.get(i).itemId)) model.remove(i)
        for (let i=0; i<ids.length; i++) {
            if (i < model.count && model.get(i).itemId === ids[i]) continue;
            let position = i;
            while (position < model.count && model.get(position).itemId !== ids[i]) position++;
            if (position === model.count) model.insert(i, {itemId:ids[i]});
            else model.move(position,i,1);
        }
    }
    function findRow(rows, id) {
        return rows.find(row=>String(row.id)===id) || {id:id,name:"",pid:0,holders:[],busy:[],residentBytes:null};
    }
    onGroupRowsChanged: syncIds(groupListModel, groupRows)
    onSelectedProcessesChanged: syncIds(processListModel, selectedProcesses)
    onRamRowsChanged: syncIds(ramListModel, ramRows)
    onGpuRowsChanged: syncIds(gpuListModel, gpuRows)
    Component.onCompleted: {
        syncIds(groupListModel, groupRows);
        syncIds(processListModel, selectedProcesses);
        syncIds(ramListModel, ramRows);
        syncIds(gpuListModel, gpuRows);
    }
    readonly property bool wide: width >= 660
    readonly property var tabs: [{id:"cpu",name:"CPU"},{id:"ram",name:"RAM"}]
        .concat(gpuDevices.length ? gpuDevices.map(device => ({
            id:"gpu:" + device.id, name: "GPU " + device.id.replace(/^card/, "")
        })) : [{id:"gpu",name:"GPU"}])
        .concat(resource.startsWith("gpu:") && !selectedGPU ? [{id:resource,name:resource.slice(4)}] : [])
        .concat([{id:"network", name:tr("Network")}])

    function tr(source, args) {
        return typeof services.text === "function" ? services.text(source, args) : source;
    }
    function labelOf(row) {
        if (!row) return tr("Select a process group");
        if (row.id === Visual.idleId) return tr("Idle");
        if (row.id === Visual.unattributedId) return tr("Unattributed");
        if (row.id === Visual.otherId) return tr("Other processes");
        return row.name;
    }
    function fillFor(id) {
        const accent = Theme.config.appearance === "light" ? Theme.tokens.accent : Qt.lighter(Theme.tokens.accent, 1.25);
        return Visual.groupColor(id, String(accent), Theme.tokens.surfaceOverlay, paletteSlots);
    }
    function chooseGroup(id) {
        selectedGroupId = id;
        selectedProcessId = "";
    }
    function chooseSampleAt(time) {
        const chosen = Visual.nearestSample(history, time);
        if (chosen) {
            selectedTime = chosen.time;
            selectedProcessId = "";
        }
    }
    function resumeLatest() { selectedTime = -1; selectedProcessId = ""; }
    function stepTime(direction) {
        const ready = history.filter(Visual.readyCpu);
        let index = ready.findIndex(item => sample && item.time === sample.time);
        if (index < 0) index = ready.length - 1;
        const next = index + direction;
        if (next >= ready.length) resumeLatest();
        else if (next >= 0) chooseSampleAt(ready[next].time);
    }
    onResourceChanged: { resumeLatest(); selectedGroupId = ""; }
    onMapModeChanged: if (!mapMode && selectedGroupId === Visual.idleId) selectedGroupId = ""
    onHistoryChanged: if (selectedTime >= 0 && !history.some(item => item.time === selectedTime)) resumeLatest()
    Keys.onEscapePressed: closeRequested()

    FontLoader { id: mono; source: Qt.resolvedUrl("../../assets/fonts/GeistMono-Variable.ttf") }
    component Caption: PentadText {
        color: Theme.tokens.textMuted
        role: "caption"
    }
    component NumberText: PentadText {
        font.family: mono.name || Theme.monospaceFamily
        font.features: ({ tnum: 1 })
    }
    component Divider: Rectangle {
        Layout.fillWidth: true
        height: 1
        color: Theme.tokens.layerWell
    }
    component Choice: PentadButton {
        id: choice
        // Don't move the viewport on mouse clicks, but ensure keyboard traversal can
        // always reveal a long list's off-screen control.
        onVisualFocusChanged: if (visualFocus) Qt.callLater(function() {
            if (!choice.visualFocus || !choice.visible) return;
            let ancestor = choice.parent;
            const flick = scroll.contentItem;
            if (!flick || !flick.contentItem) return;
            while (ancestor && ancestor !== flick.contentItem) ancestor = ancestor.parent;
            if (!ancestor) return;
            const y = choice.mapToItem(flick.contentItem, 0, 0).y;
            if (y < flick.contentY) flick.contentY = y;
            else if (y + choice.height > flick.contentY + flick.height)
                flick.contentY = Math.max(0,y + choice.height - flick.height);
        })
        property bool selected: false
        variant: "quiet"
        Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) clicked(); event.accepted = true; }
        Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) clicked(); event.accepted = true; }
        ink: selected ? Theme.tokens.text : Theme.tokens.textMuted
        background: Rectangle {
            radius: Metrics.radiusSmall
            color: choice.selected ? Theme.tokens.surfaceOverlay
                : choice.hovered ? Theme.tokens.layerHover : "transparent"
            border.width: choice.visualFocus ? Metrics.focusRing : 0
            border.color: Theme.tokens.accent
        }
    }
    component GroupRow: Choice {
        id: groupButton
        required property var row
        controlHeight: Metrics.controlSmall
        selected: root.activeGroupId === row.id
        accessibleName: root.labelOf(row) + ", " + Visual.pct(row.cpu)
        objectName: "resource-legend-" + row.id
        onClicked: root.chooseGroup(row.id)
        contentItem: RowLayout {
            spacing: Metrics.space2
            Rectangle {
                width: Metrics.space2; height: width; radius: Metrics.radiusTag
                color: !root.mapMode && !root.graph.series.includes(groupButton.row.id)
                    ? root.fillFor(Visual.otherId) : root.fillFor(groupButton.row.id)
            }
            PentadText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.labelOf(groupButton.row); wrapMode: Text.NoWrap; elide: Text.ElideRight
            }
            NumberText { text: Visual.pct(groupButton.row.cpu); role: "caption" }
        }
    }
    component ProcessRow: Choice {
        id: processButton
        required property var row
        property bool memoryMode: false
        property bool landscape: false
        property bool selectedRow: root.selectedProcessId === row.id
        selected: selectedRow
        accessibleName: row.name + ", PID " + row.pid + ", "
            + (memoryMode ? Visual.bytes(row.rssBytes) : Visual.pct(row.cpu))
        controlHeight: Metrics.controlLarge
        objectName: "resource-process-" + row.id
        onClicked: root.selectedProcessId = row.id
        contentItem: RowLayout {
            spacing: Metrics.space2
            ColumnLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                spacing: Metrics.space1
                PentadText {
                    Layout.fillWidth: true
                    text: processButton.row.name
                    wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
                Caption {
                    Layout.fillWidth: true
                    visible: !processButton.landscape
                    text: "PID " + processButton.row.pid
                        + (processButton.memoryMode && processButton.row.groupName ? " · " + processButton.row.groupName : "")
                    wrapMode: Text.NoWrap; elide: Text.ElideRight
                }
            }
            Caption {
                visible: processButton.landscape
                Layout.preferredWidth: Math.max(100, processButton.width*0.34)
                text: "PID " + processButton.row.pid
                wrapMode: Text.NoWrap; elide: Text.ElideRight
            }
            NumberText {
                role: "section"
                text: processButton.memoryMode ? Visual.bytes(processButton.row.rssBytes) : Visual.pct(processButton.row.cpu)
            }
        }
    }
    component SelectedGroupDetails: ColumnLayout {
        id: groupDetails
        property bool landscape: false
        spacing: Metrics.space3
        GridLayout {
            Layout.fillWidth: true
            columns: groupDetails.landscape && root.wide ? 2 : 1
            columnSpacing: Metrics.space5
            rowSpacing: Metrics.space3
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: groupDetails.landscape && root.wide ? 182 : -1
                Layout.maximumWidth: groupDetails.landscape && root.wide ? 182 : 16777215
                Layout.alignment: Qt.AlignTop
                RowLayout {
                    Layout.fillWidth: true
                    Rectangle {
                        visible: root.activeGroup !== null
                        width: Metrics.space2; height: width; radius: Metrics.radiusTag
                        color: root.fillFor(root.activeGroupId)
                    }
                    PentadText {
                        Layout.fillWidth: true; role: "title"
                        text: root.labelOf(root.activeGroup); elide: Text.ElideRight; wrapMode: Text.NoWrap
                        font.weight: Font.Medium
                    }
                }
                Caption {
                    Layout.fillWidth: true
                    text: root.activeGroup && root.activeGroup.count !== undefined
                        ? root.tr("{count} processes", {count:root.activeGroup.count})
                        : root.activeGroupId === Visual.idleId ? root.tr("Idle, including I/O wait")
                        : root.activeGroupId === Visual.unattributedId
                            ? root.tr("System, exited or unobserved processes") : ""
                }
                NumberText {
                    visible: !!root.activeGroup && !groupDetails.landscape
                    role: "title"; text: Visual.pct(root.activeGroup ? root.activeGroup.cpu : null)
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0
                Layout.preferredWidth: groupDetails.landscape && root.wide ? 480 : -1
                Layout.alignment: Qt.AlignTop
                spacing: Metrics.space1
                Repeater {
                    model: processListModel
                    delegate: ProcessRow {
                        required property string itemId
                        Layout.fillWidth: true
                        row: root.findRow(root.selectedProcesses,itemId)
                        landscape: groupDetails.landscape && root.wide
                    }
                }
                Caption {
                    Layout.fillWidth: true
                    visible: !!root.activeGroup && root.activeGroup.count > root.selectedProcesses.length
                    text: root.tr("Showing {count} highest CPU processes", {count:root.selectedProcesses.length})
                }
                Caption {
                    Layout.fillWidth: true
                    visible: !root.selectedProcesses.length && root.activeGroupId !== Visual.idleId
                        && root.activeGroupId !== Visual.unattributedId
                    text: root.tr("No process details in this sample")
                }
                Caption {
                    Layout.fillWidth: true
                    visible: root.activeProcess !== null
                    text: root.activeProcess ? root.tr("Resident memory: {size}", {size:Visual.bytes(root.activeProcess.rssBytes)}) : ""
                }
            }
        }
    }
    component TraceChart: ColumnLayout {
        id: trace
        spacing: Metrics.space2
        RowLayout {
            Layout.fillWidth: true
            PentadText { Layout.fillWidth: true; role: "section"; text: root.tr("CPU by process group") }
            Caption { text: root.tr("Last 60 s") }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Metrics.space2
            Item {
                Layout.fillHeight: true; Layout.preferredWidth: 32
                Caption { text: "100%"; y: 0 }
                Caption { text: "50%"; y: parent.height / 2 - height / 2 }
                Caption { text: "0"; y: parent.height - height }
            }
            Canvas {
                id: chart
                objectName: "resource-trace"
                Layout.fillWidth: true
                Layout.preferredHeight: 184
                Layout.minimumWidth: 0
                property var chartData: root.graph
                property var point: root.sample && root.cpu ? root.sample.time : null
                property color ruleColor: Theme.tokens.surfaceOverlay
                property color selectionInk: Theme.tokens.text
                property color accent: Theme.tokens.accent
                property var chartPalette: root.paletteSlots
                onChartPaletteChanged: requestPaint()
                onChartDataChanged: requestPaint()
                onPointChanged: requestPaint()
                onRuleColorChanged: requestPaint()
                onSelectionInkChanged: requestPaint()
                onAccentChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                activeFocusOnTab: true
                Accessible.role: Accessible.Slider
                Accessible.name: root.tr("CPU history. Left and right select a sample")
                Keys.onLeftPressed: root.stepTime(-1)
                Keys.onRightPressed: root.stepTime(1)
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Home) {
                        const first = root.history.find(Visual.readyCpu);
                        if (first) root.chooseSampleAt(first.time);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_End) {
                        root.resumeLatest();
                        event.accepted = true;
                    }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: function(eventPoint) {
                        root.chooseSampleAt(chart.chartData.start + eventPoint.position.x / chart.width * Visual.historyMs);
                        chart.forceActiveFocus(Qt.MouseFocusReason);
                    }
                }
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0,0,width,height);
                    ctx.strokeStyle = ruleColor;
                    ctx.lineWidth = 1;
                    for (let mark=0; mark<=4; mark++) {
                        const y = Math.min(height - 0.5, (height / 4) * mark + 0.5);
                        ctx.beginPath(); ctx.moveTo(0,y); ctx.lineTo(width,y); ctx.stroke();
                    }
                    const xAt = time => (time-chartData.start)/Visual.historyMs*width;
                    const yAt = value => height * (1-Math.max(0,Math.min(100,value))/100);
                    for (const segment of chartData.segments) {
                        const base = segment.map(() => 0);
                        for (let band=0; band<chartData.series.length; band++) {
                            const top = base.map((value,i) => value + segment[i].values[band]);
                            ctx.fillStyle = root.fillFor(chartData.series[band]);
                            if (segment.length === 1) {
                                const x = Math.min(width-1, xAt(segment[0].time));
                                ctx.fillRect(x,yAt(top[0]),2,yAt(base[0])-yAt(top[0]));
                            } else {
                                ctx.beginPath();
                                ctx.moveTo(xAt(segment[0].time),yAt(top[0]));
                                for (let i=1;i<segment.length;i++) ctx.lineTo(xAt(segment[i].time),yAt(top[i]));
                                for (let i=segment.length-1;i>=0;i--) ctx.lineTo(xAt(segment[i].time),yAt(base[i]));
                                ctx.closePath(); ctx.fill();
                            }
                            for (let i=0;i<base.length;i++) base[i]=top[i];
                        }
                    }
                    if (point !== null && root.cpu) {
                        const x = Math.max(1, Math.min(width-2, xAt(point)));
                        ctx.strokeStyle = selectionInk;
                        for (let y=0;y<height;y+=6) {
                            ctx.beginPath(); ctx.moveTo(x,y); ctx.lineTo(x,Math.min(height,y+2)); ctx.stroke();
                        }
                        ctx.fillStyle=selectionInk;
                        ctx.beginPath(); ctx.arc(x, Math.max(4,Math.min(height-4,yAt(root.cpu.used))),4,0,Math.PI*2); ctx.fill();
                    }
                }
                Rectangle {
                    anchors.fill: parent; visible: chart.activeFocus
                    color: "transparent"; border.width: Metrics.focusRing; border.color: Theme.tokens.accent
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Caption { Layout.fillWidth: true; text: "−60 s" }
            Caption { text: "−30 s" }
            Caption {
                objectName: "resource-trace-end"
                Layout.fillWidth: true; horizontalAlignment: Text.AlignRight
                text: !root.paused && root.streamState === "sampling" && Visual.readyCpu(root.newest)
                    ? root.tr("Now") : (root.newest ? Qt.formatDateTime(new Date(root.newest.time), "hh:mm:ss") : "—")
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Caption {
                Layout.fillWidth: true
                text: root.selectedTime >= 0 && root.sample ? Qt.formatDateTime(new Date(root.sample.time),"hh:mm:ss")
                    : root.tr("Latest sample")
            }
            Choice {
                objectName: "resource-return-live"
                visible: root.selectedTime >= 0
                text: root.tr("Latest")
                onClicked: root.resumeLatest()
            }
        }
    }

    Rectangle { anchors.fill: parent; color: Theme.tokens.surface }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Metrics.space5
        spacing: Metrics.space3
        Item {
            Layout.fillWidth: true
            implicitHeight: Math.max(topActions.height, tabList.y + tabList.implicitHeight)
            RowLayout {
                id: titleGroup
                anchors.left: parent.left
                anchors.top: parent.top
                height: topActions.implicitHeight
                width: implicitWidth
                spacing: Metrics.space2
                PentadLogo {
                    colourful: true
                    pixelSize: Metrics.textDisplay
                    surface: Theme.tokens.surface
                }
                PentadText { role: "section"; text: root.tr("Resources"); font.weight: Font.Medium }
            }
            Flow {
                id: tabList
                x: root.wide ? titleGroup.width + Metrics.space3 : 0
                y: root.wide ? 0 : topActions.height + Metrics.space2
                width: Math.max(0, root.wide ? topActions.x - x - Metrics.space3 : parent.width)
                spacing: Metrics.space1
                Repeater {
                    model: root.tabs
                    delegate: Choice {
                        id: resourceTab
                        required property var modelData
                        objectName: "resource-tab-" + modelData.id
                        text: modelData.name
                        selected: root.resource === modelData.id
                        accessibleName: modelData.name
                        controlHeight: Metrics.controlMedium
                        onClicked: root.routeRequested(modelData.id)
                        background: Item {
                            Rectangle {
                                anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                height: 2; width: Math.min(parent.width, resourceTab.contentItem.implicitWidth)
                                color: Theme.tokens.accent; visible: resourceTab.selected
                            }
                            Rectangle {
                                anchors.fill: parent; radius: Metrics.radiusSmall
                                color: resourceTab.hovered ? Theme.tokens.layerHover : "transparent"
                                border.width: resourceTab.visualFocus ? Metrics.focusRing : 0
                                border.color: Theme.tokens.accent
                            }
                        }
                    }
                }
            }
            RowLayout {
                id: topActions
                anchors.top: parent.top
                anchors.right: parent.right
                width: implicitWidth
                height: implicitHeight
                spacing: Metrics.space1
                Rectangle {
                    width: Metrics.radiusTag; height: width; radius: width/2
                    color: root.live ? Theme.tokens.accent : root.readingState === "stale"
                        ? Theme.tokens.error : Theme.tokens.textMuted
                }
                Caption {
                    objectName: "resource-sampling-state"
                    text: root.stateLabel()
                    color: root.readingState === "stale" ? Theme.tokens.error : Theme.tokens.textMuted
                }
                PentadButton {
                    objectName: "resource-toggle-pause"
                    variant: "quiet"
                    iconSource: root.paused ? Qt.resolvedUrl("../../assets/icons/material/media/play-arrow-symbolic.svg")
                        : Qt.resolvedUrl("../../assets/icons/material/media/pause-symbolic.svg")
                    accessibleName: root.paused ? root.tr("Resume sampling") : root.tr("Pause sampling")
                    onClicked: root.togglePauseRequested()
                    Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) clicked(); event.accepted = true; }
                    Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) clicked(); event.accepted = true; }
                }
                PentadButton {
                    objectName: "resource-close"; variant: "quiet"
                    iconSource: Qt.resolvedUrl("../../assets/icons/material/close-symbolic.svg")
                    accessibleName: root.tr("Close")
                    onClicked: root.closeRequested()
                    Keys.onReturnPressed: function(event) { if (!event.isAutoRepeat) clicked(); event.accepted = true; }
                    Keys.onEnterPressed: function(event) { if (!event.isAutoRepeat) clicked(); event.accepted = true; }
                }
            }
        }
        Divider {}
        Caption {
            objectName: "resource-sample-time"
            Layout.fillWidth: true
            visible: root.readingTime.length > 0
            text: root.sampleLabel()
        }
        PentadScrollView {
            id: scroll
            Layout.fillWidth: true; Layout.fillHeight: true
            contentWidth: availableWidth
            ColumnLayout {
                width: scroll.availableWidth
                spacing: Metrics.space4
                Caption {
                    Layout.fillWidth: true
                    visible: root.problem.length > 0
                    text: root.problem; color: Theme.tokens.error
                }
                ColumnLayout {
                    visible: root.resource === "cpu"
                    Layout.fillWidth: true
                    spacing: Metrics.space4
                    RowLayout {
                        Layout.fillWidth: true
                        PentadText {
                            Layout.fillWidth: true
                            role: root.mapMode ? "display" : "section"
                            text: root.mapMode ? root.tr("CPU allocation") : root.tr("CPU history")
                        }
                        Choice {
                            objectName: "resource-toggle-mode"
                            text: root.mapMode ? root.tr("Trace") : root.tr("Capacity map")
                            onClicked: root.mapMode = !root.mapMode
                        }
                    }
                    Caption {
                        Layout.fillWidth: true
                        visible: !root.cpu
                        text: root.newest && root.newest.cpu.status === "unavailable"
                            ? root.tr("CPU measurement unavailable") : root.tr("Waiting for two CPU samples")
                    }
                    GridLayout {
                        visible: !root.mapMode && !!root.cpu
                        Layout.fillWidth: true; columns: root.wide ? 2 : 1
                        columnSpacing: Metrics.space5; rowSpacing: Metrics.space3
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: root.wide ? 170 : -1
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignTop
                            spacing: Metrics.space1
                            Caption { text: root.tr("Total CPU") }
                            PentadText {
                                objectName: "resource-cpu-total"
                                text: root.cpu ? Visual.pct(root.cpu.used) : "—"
                                font.pixelSize: Metrics.textHero
                                color: Theme.tokens.text
                                font.features: ({ tnum:1 })
                            }
                            Repeater {
                                model: groupListModel
                                delegate: GroupRow {
                                    required property string itemId
                                    Layout.fillWidth: true
                                    row: root.findRow(root.groupRows,itemId)
                                }
                            }
                        }
                        TraceChart {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            Layout.preferredWidth: 480; Layout.alignment: Qt.AlignTop
                        }
                    }
                    Divider { visible: !root.mapMode && !!root.cpu }
                    SelectedGroupDetails {
                        visible: !root.mapMode && !!root.cpu
                        Layout.fillWidth: true
                        landscape: true
                    }
                    GridLayout {
                        visible: root.mapMode && !!root.cpu
                        Layout.fillWidth: true
                        columns: root.wide ? 2 : 1
                        columnSpacing: Metrics.space5; rowSpacing: Metrics.space4
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            Layout.preferredWidth: 480
                            Caption {
                                objectName: "resource-map-sample"
                                text: root.live ? root.tr("Current sample")
                                    : root.sample ? Qt.formatDateTime(new Date(root.sample.time),"hh:mm:ss") : "—"
                            }
                            Item {
                                id: map
                                objectName: "resource-capacity-map"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredHeight: 268
                                readonly property var rectangles: root.mapMode
                                    ? Visual.capacityLayout(Visual.blocks(root.cpu),width,height) : []
                                Repeater {
                                    model: map.rectangles
                                    delegate: Choice {
                                        id: block
                                        required property var modelData
                                        objectName: "resource-map-" + modelData.id
                                        x: modelData.x; y: modelData.y
                                        width: modelData.w; height: modelData.h
                                        padding: Metrics.space2
                                        clip: true
                                        // Every area is represented exactly; the duplicate list below is
                                        // deliberately the focus target for blocks too small to click.
                                        focusPolicy: Qt.NoFocus
                                        accessibleName: root.labelOf(modelData) + " " + Visual.pct(modelData.cpu)
                                        selected: root.activeGroupId === modelData.id
                                        onClicked: root.chooseGroup(modelData.id)
                                        background: Rectangle {
                                            anchors.fill: parent
                                            anchors.margins: Metrics.space1 / 4
                                            radius: Metrics.radiusMicro
                                            color: root.fillFor(block.modelData.id)
                                            Canvas {
                                                visible: block.modelData.id === Visual.idleId
                                                anchors.fill: parent
                                                anchors.margins: Metrics.space1
                                                property color stroke: Theme.tokens.layerHandle
                                                onStrokeChanged: requestPaint()
                                                onVisibleChanged: requestPaint()
                                                onWidthChanged: requestPaint()
                                                onHeightChanged: requestPaint()
                                                onPaint: {
                                                    const ctx=getContext("2d"); ctx.clearRect(0,0,width,height);
                                                    ctx.strokeStyle=stroke;
                                                    for(let x=-height;x<width;x+=8) {
                                                        ctx.beginPath(); ctx.moveTo(x,height); ctx.lineTo(x+height,0); ctx.stroke();
                                                    }
                                                }
                                            }
                                            Rectangle {
                                                anchors.fill: parent; radius: parent.radius
                                                color: block.hovered ? Theme.tokens.layerHover : "transparent"
                                            }
                                        }
                                        contentItem: Item {
                                            readonly property color ink: block.modelData.id === Visual.idleId ? Theme.tokens.text
                                                : Theme.inkOn(root.fillFor(block.modelData.id))
                                            PentadText {
                                                width: parent.width; text: root.labelOf(block.modelData)
                                                visible: parent.width >= 42 && parent.height >= 24
                                                color: parent.ink; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                                role: parent.width > 145 && parent.height > 100 ? "title" : "caption"
                                                font.weight: block.selected ? Font.DemiBold : Font.Normal
                                            }
                                            PentadIcon {
                                                anchors.top: parent.top; anchors.right: parent.right
                                                visible: block.selected && parent.width > 130 && parent.height > 30
                                                source: Qt.resolvedUrl("../../assets/icons/material/controls/check-symbolic.svg")
                                                color: parent.ink
                                            }
                                            NumberText {
                                                width: parent.width; anchors.bottom: parent.bottom
                                                visible: parent.width >= 60 && parent.height >= 52
                                                text: Visual.pct(block.modelData.cpu)
                                                color: parent.ink; elide: Text.ElideRight
                                                font.pixelSize: parent.width >= 160 && parent.height >= 116 ? Metrics.textDisplay : Metrics.textBody
                                            }
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Rectangle { width: Metrics.space2; height: width; color: Theme.tokens.accent }
                                Caption { text: root.tr("In use") + " " + Visual.pct(root.cpu && root.cpu.used) }
                                Rectangle { width: Metrics.space2; height: width; color: Theme.tokens.surfaceOverlay }
                                Caption { text: root.tr("Idle") + " " + Visual.pct(root.cpu && root.cpu.idle) }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 192
                            Layout.alignment: Qt.AlignTop
                            Caption { text: root.tr("Selected group") }
                            SelectedGroupDetails { Layout.fillWidth: true }
                        }
                    }
                    Flow {
                        visible: root.mapMode && !!root.cpu
                        Layout.fillWidth: true
                        spacing: Metrics.space1
                        Repeater {
                            model: groupListModel
                            delegate: GroupRow {
                                required property string itemId
                                width: Math.min(196, Math.max(128, parent.width / (root.wide ? 4 : 2) - Metrics.space1))
                                row: root.findRow(root.groupRows,itemId)
                            }
                        }
                    }
                    Caption {
                        Layout.fillWidth: true
                        text: root.tr("CPU share · system capacity = 100% across all logical CPUs")
                    }
                    Caption {
                        Layout.fillWidth: true
                        visible: !root.mapMode && !!root.cpu
                        text: root.tr("Smaller groups share a band in the trace; unattributed work is separate. Gaps are unsampled.")
                    }
                }

                ColumnLayout {
                    visible: root.resource === "ram"
                    Layout.fillWidth: true
                    spacing: Metrics.space3
                    PentadText { role:"display"; text:root.tr("Memory") }
                    Caption {
                        Layout.fillWidth: true
                        text: root.latestRam ? root.tr("System usage (total minus available)") : root.tr("Memory measurement unavailable")
                    }
                    NumberText {
                        font.pixelSize: Metrics.textHero
                        text: root.latestRam ? Visual.bytes(root.latestRam.totalBytes-root.latestRam.availableBytes) : "—"
                    }
                    Rectangle {
                        Layout.fillWidth: true; height: Metrics.space2; radius: Metrics.radiusPill
                        color: Theme.tokens.surfaceOverlay
                        Rectangle {
                            height: parent.height; radius: parent.radius; color: Theme.tokens.accent
                            width: root.latestRam && root.latestRam.totalBytes > 0 ? parent.width
                                * Math.max(0,Math.min(1,1-root.latestRam.availableBytes/root.latestRam.totalBytes)) : 0
                        }
                    }
                    Caption {
                        text: root.latestRam ? root.tr("{available} available / {total}", {
                            available:Visual.bytes(root.latestRam.availableBytes), total:Visual.bytes(root.latestRam.totalBytes)}) : ""
                    }
                    Divider {}
                    PentadText { role:"section"; text:root.tr("Resident memory by process") }
                    Caption {
                        Layout.fillWidth: true
                        text: root.tr("RSS includes shared pages. Process values cannot be added to get total memory.")
                    }
                    Repeater {
                        model: ramListModel
                        delegate: ProcessRow {
                            required property string itemId
                            Layout.fillWidth: true
                            row: root.findRow(root.ramRows,itemId); memoryMode:true
                        }
                    }
                    Caption {
                        Layout.fillWidth: true
                        visible: !!root.latestRam && !!root.latestRam.truncated
                        text: root.tr("Showing the largest visible processes")
                    }
                }

                ColumnLayout {
                    visible: root.resource.startsWith("gpu")
                    Layout.fillWidth: true
                    spacing: Metrics.space3
                    PentadText { role:"display"; text: root.selectedGPU ? "GPU " + root.selectedGPU.id.replace(/^card/,"") : root.resource.startsWith("gpu:") ? root.resource.slice(4) : "GPU" }
                    Caption { text:root.selectedGPU ? root.selectedGPU.id : root.tr("Device unavailable") }
                    Caption {
                        Layout.fillWidth: true
                        visible: !!root.selectedGPU
                        text: root.paused ? root.tr("Device totals frozen at pause")
                            : root.tr("Device totals from independent bar telemetry")
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !!root.selectedGPU
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 240
                            Caption { text:root.tr("Device load") }
                            PentadText {
                                font.pixelSize: Metrics.textHero
                                text:root.selectedGPU && Number.isFinite(root.selectedGPU.load) ? Visual.pct(root.selectedGPU.load*100) : "—"
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 240
                            Caption { text:"VRAM" }
                            NumberText { role:"title"; text:root.selectedGPU && root.selectedGPU.memory ? Visual.bytes(root.selectedGPU.memory.used) : "—" }
                            Caption { text:root.selectedGPU && root.selectedGPU.memory ? root.tr("of {total}",{total:Visual.bytes(root.selectedGPU.memory.total)}) : "" }
                        }
                    }
                    Divider {}
                    PentadText { role:"section"; text:root.tr("Observed DRM clients") }
                    Caption {
                        Layout.fillWidth: true
                        text:root.tr("Engine time in ms/s is not device-wide utilization. Resident VRAM may be shared; client values are not additive.")
                    }
                    Caption {
                        Layout.fillWidth: true
                        visible: !root.gpuReport || !root.selectedGPU || root.gpuReport.deviceId !== root.selectedGPU.id || root.gpuReport.status !== "ready"
                        text: root.gpuReport && root.selectedGPU && root.gpuReport.deviceId === root.selectedGPU.id && root.gpuReport.status === "warming"
                            ? root.tr("Waiting for GPU samples") : root.tr("Per-client usage unavailable for this device")
                    }
                    Caption {
                        Layout.fillWidth: true
                        visible: !!root.gpuReport && !!root.selectedGPU && root.gpuReport.deviceId === root.selectedGPU.id
                            && root.gpuReport.status === "ready" && root.gpuReport.partial === true
                        text:root.tr("Partial visibility; other clients may be hidden.")
                    }
                    Caption {
                        Layout.fillWidth: true
                        visible: !!root.gpuReport && root.gpuReport.status === "ready" && !root.gpuRows.length && !!root.selectedGPU
                            && root.gpuReport.deviceId === root.selectedGPU.id
                        text:root.tr("No visible GPU clients in this sample")
                    }
                    Repeater {
                        model: gpuListModel
                        delegate: ColumnLayout {
                            id: client
                            required property string itemId
                            readonly property var modelData: root.findRow(root.gpuRows,itemId)
                            Layout.fillWidth: true
                            spacing: Metrics.space2
                            Choice {
                                objectName: "resource-gpu-client-" + client.modelData.id
                                Layout.fillWidth: true
                                selected: root.selectedProcessId === client.modelData.id
                                accessibleName: client.modelData.shared ? root.tr("Shared DRM client") : client.modelData.name
                                onClicked: root.selectedProcessId = selected ? "" : client.modelData.id
                                controlHeight:Metrics.controlLarge
                                contentItem: RowLayout {
                                    PentadText {
                                        Layout.fillWidth:true; Layout.minimumWidth:0
                                        wrapMode:Text.NoWrap; elide:Text.ElideRight
                                        text: client.modelData.shared ? root.tr("Shared DRM client") : client.modelData.name
                                    }
                                    NumberText { text: Visual.bytes(client.modelData.residentBytes) }
                                }
                            }
                            Caption {
                                Layout.fillWidth: true
                                text:(client.modelData.busy || []).map(engine =>
                                    engine.engine + ": " + engine.msPerSecond.toFixed(1) + " ms/s").join("  ·  ")
                            }
                            Repeater {
                                model: root.selectedProcessId === client.modelData.id ? client.modelData.holders || [] : []
                                delegate: Caption {
                                    required property var modelData
                                    Layout.fillWidth:true
                                    text:modelData.name + " · PID " + modelData.pid
                                }
                            }
                            Divider {}
                        }
                    }
                }

                ColumnLayout {
                    visible: root.resource === "network"
                    Layout.fillWidth: true
                    spacing: Metrics.space3
                    PentadText { role:"display"; text:root.tr("Network") }
                    Caption { Layout.fillWidth:true; text:root.tr("Measured receive and transmit rates by interface. No per-process attribution.") }
                    Caption {
                        Layout.fillWidth:true; visible:!root.latestNetwork
                        text: root.newest && root.newest.network.status === "unavailable"
                            ? root.tr("Network measurements unavailable") : root.tr("Waiting for network samples")
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Metrics.space3
                        LayoutMirroring.enabled:false
                        LayoutMirroring.childrenInherit:true
                        RowLayout {
                            Layout.fillWidth:true
                            readonly property real rateWidth: Math.max(88,width * 0.25)
                            Caption { Layout.fillWidth:true; text:root.tr("Interface") }
                            Caption { Layout.preferredWidth:parent.rateWidth; text:root.tr("Receive") }
                            Caption { Layout.preferredWidth:parent.rateWidth; text:root.tr("Transmit") }
                        }
                        Repeater {
                            model: root.latestNetwork ? root.latestNetwork.interfaces : []
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth:true
                                readonly property real rateWidth: Math.max(88,width * 0.25)
                                PentadText {
                                    Layout.fillWidth:true; Layout.minimumWidth:0
                                    text:modelData.name; wrapMode:Text.NoWrap; elide:Text.ElideRight
                                }
                                NumberText { Layout.preferredWidth:parent.rateWidth; text:Visual.bytes(modelData.rxBytesPerSecond,true) }
                                NumberText { Layout.preferredWidth:parent.rateWidth; text:Visual.bytes(modelData.txBytesPerSecond,true) }
                            }
                        }
                    }
                }
            }
        }
    }
}
