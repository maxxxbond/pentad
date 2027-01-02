import QtQuick
import qs.components
import '../logic/drag-drop.mjs' as DropLogic

Item {
    id: root
    required property var services
    required property var surfaceHost
    property var leftHost: surfaceHost
    required property string outputId
    // On a side bar the left group is the top of the column: the zone runs down instead of across.
    property bool vertical: false
    property real sidebarWidth: 0
    // The left group's content anchors the refusal tooltip.
    property real leftContentStart: 0
    property real leftContentEnd: sidebarWidth
    property string destination: ''
    property string openedSurface: ''
    // The drawer is built on first use. While it is still being built, this copy of the offer
    // (the drag event itself does not outlive its handler) lets it enter drag mode once it exists.
    property var pendingSidebarOffer: null
    // A drop that reached the bar before the drawer existed: it is handed over once the drawer is built.
    property var pendingSidebarDrop: null
    // The bar face, which owns the bar's shared tooltip; the refusal hint shows through it.
    property Item barFace: null
    // Only the left group takes a drag: things live on the left (docs/development/center-panel.md).
    // The island and the right side are crossed on the way and answer nothing.
    readonly property int leftDwell: 150
    // The drag is over the bar but over nothing that takes it: the island, the right side, or a zone that
    // cannot use this content. It then counts as outside, so a drag-opened panel closes after the grace.
    property bool offZone: false
    // The tools cannot use what rests over the left zone. After the dwell the zone says so (`refused`)
    // instead of staying silent; a drag that only passes by shows nothing.
    property bool refusing: false
    property bool refused: false
    readonly property bool writable: !services.preview && !services.safeMode
    readonly property bool inside: (target.containsDrag && !offZone) || surfaceHost.dragHovered || surfaceHost.pointerHovered || !!surfaceHost.dragOutActive
        || leftHost.dragHovered || leftHost.pointerHovered || !!leftHost.dragOutActive
    readonly property bool ownsSurface: openedSurface !== '' && services.popups.isOpen(openedSurface, outputId)
    onInsideChanged: {
        if (inside) leaveGrace.stop();
        else if (ownsSurface) leaveGrace.restart();
    }
    // Opens the left drawer, whose tools take the drop.
    function reveal() {
        if (!destination || !writable) return;
        const name = 'left';
        if (ownsSurface && openedSurface !== name) services.popups.closeSurface(openedSurface, outputId);
        if (!services.popups.isOpen(name, outputId)) {
            services.popups.open(name, outputId);
            openedSurface = name;
        }
    }
    function sideAt(x) { return x < sidebarWidth ? 'left' : ''; }
    function stopRefusing() {
        refuseDwell.stop();
        refusing = false;
        refused = false;
    }
    // A bare bar drop uses the same content path as a drawer drop, and must retire its hover plan.
    function deliverSidebarDrop(sidebar, drop) {
        sidebar.handleDrop(drop, '');
        if (typeof sidebar.clearDrag === 'function') sidebar.clearDrag();
    }
    function receive(drop) {
        dwell.stop();
        root.stopRefusing();
        root.offZone = false;
        root.pendingSidebarOffer = null;
        if (!writable || destination !== 'left') { drop.accepted = false; destination = ''; return; }
        root.reveal();
        if (root.leftHost.leftContent) root.deliverSidebarDrop(root.leftHost.leftContent, drop);
        else {
            // Opening builds the drawer at once; one that is still missing gets a copy of the drop
            // (the event does not outlive this handler) as soon as it exists.
            root.pendingSidebarDrop = root.offerSnapshot(drop);
            drop.accept(Qt.CopyAction);
        }
        // A drop is a decision to use the drawer, and a refused one leaves its reason there to
        // read: from here on the drawer closes like one opened by hand.
        root.destination = '';
        if (root.openedSurface === 'left') root.openedSurface = '';
    }
    function offerSnapshot(drag) {
        const offer = DropLogic.readOffer(drag);
        return { formats: offer.ok ? [offer.mime] : [], accepted: false,
            getDataAsString: function(mime) { return offer.ok && mime === offer.mime ? offer.value : ''; },
            accept: function() { this.accepted = true; } };
    }
    Timer {
        id: dwell
        objectName: 'bar-drag-dwell'
        interval: root.leftDwell
        onTriggered: if (root.destination) root.reveal()
    }
    Timer { id: refuseDwell; interval: root.leftDwell; onTriggered: if (root.refusing) root.refused = true }
    // Moves the hover onto or off the left group. The left drawer enters drag mode at once (still
    // hidden, or as soon as it is built) so it shows quick actions the moment the dwell reveals it.
    // A refused enter ends the tracking of that drag, so the entering event is always accepted and
    // only later moves are refused: a drag that starts over the island or the right side, or over
    // content the tools cannot use, still reaches the left group.
    function enter(drag, entering) {
        const mime = DropLogic.offerMime(drag.formats);
        const side = root.sideAt(root.vertical ? drag.y : drag.x);
        const sidebar = root.leftHost.leftContent;
        const taken = root.writable && side === 'left' && !!mime;
        if (!taken) {
            drag.accepted = !!entering && root.writable;
            root.offZone = true;
            if (root.writable && side === 'left') {
                if (!root.refusing) {
                    root.refusing = true;
                    refuseDwell.restart();
                }
            } else root.stopRefusing();
            if (!root.destination) return;
            dwell.stop();
            if (root.destination === 'left' && sidebar && typeof sidebar.leaveDrag === 'function') sidebar.leaveDrag();
            root.destination = '';
            root.pendingSidebarOffer = null;
            // The same grace as leaving the bar: a pointer that strays here and comes back keeps the panel.
            if (root.ownsSurface) leaveGrace.restart();
            return;
        }
        root.offZone = false;
        root.stopRefusing();
        leaveGrace.stop();
        drag.accepted = true;
        drag.accept(Qt.CopyAction);
        if (root.destination === side) return;
        root.pendingSidebarOffer = null;
        root.leftHost.prepareSide('left');
        // prepareSide may build synchronously. Read the actual content after preparation.
        const preparedSidebar = root.leftHost.leftContent;
        if (preparedSidebar && typeof preparedSidebar.enterDrag === 'function') preparedSidebar.enterDrag(drag);
        else if (!preparedSidebar) root.pendingSidebarOffer = root.offerSnapshot(drag);
        root.destination = side;
        dwell.restart();
    }
    function leave() {
        dwell.stop();
        root.stopRefusing();
        root.offZone = false;
        const sidebar = root.leftHost.leftContent;
        if (root.destination === 'left' && sidebar && typeof sidebar.leaveDrag === 'function') sidebar.leaveDrag();
        root.destination = '';
        root.pendingSidebarOffer = null;
        if (root.ownsSurface) leaveGrace.restart();
    }
    Timer {
        id: leaveGrace
        interval: 220
        onTriggered: {
            if (!root.inside && root.ownsSurface) root.services.popups.closeSurface(root.openedSurface, root.outputId);
            root.openedSurface = '';
        }
    }
    Connections {
        target: root.services.popups
        function onChanged() { if (!root.ownsSurface) root.openedSurface = ''; }
    }
    Connections {
        target: root.leftHost
        ignoreUnknownSignals: true
        function onLeftContentChanged() {
            const sidebar = root.leftHost.leftContent;
            const offer = root.pendingSidebarOffer;
            if (!sidebar) return;
            root.pendingSidebarOffer = null;
            if (offer && root.destination === 'left' && typeof sidebar.enterDrag === 'function') sidebar.enterDrag(offer);
            const drop = root.pendingSidebarDrop;
            root.pendingSidebarDrop = null;
            if (drop && root.writable && typeof sidebar.handleDrop === 'function') root.deliverSidebarDrop(sidebar, drop);
        }
        // A plain pointer in the drawer (hover is silent during a drag) means it is in use: it then
        // closes like one opened by hand, not when the pointer leaves it.
        function onPointerHoveredChanged() {
            if (root.leftHost.pointerHovered && root.openedSurface === 'left') root.openedSurface = '';
        }
    }
    // So does a drop released inside the drawer, taken or refused.
    Connections {
        target: root.leftHost.leftContent || null
        ignoreUnknownSignals: true
        function onDropHandled() { if (root.openedSurface === 'left') root.openedSurface = ''; }
    }
    // Supported drags open the actual drawer; the bar itself never draws a drag highlight.
    Item {
        parent: root.barFace || root
        readonly property real pad: 8
        readonly property real anchorStart: Math.max(2, root.leftContentStart - pad)
        readonly property real anchorLength: Math.max(0, Math.min((root.vertical ? root.height : root.width) - 2, root.leftContentEnd + pad) - anchorStart)
        x: root.vertical ? 0 : anchorStart
        y: root.vertical ? anchorStart : 0
        width: root.vertical ? root.width : anchorLength
        height: root.vertical ? anchorLength : root.height
        PentadToolTip {
            objectName: 'bar-drag-refusal'
            visible: root.refused
            delay: 0
            text: root.services.text('Tools take files, links and text')
        }
    }
    DropArea {
        id: target
        objectName: 'bar-drag-ingress'
        anchors.fill: parent
        onEntered: drag => root.enter(drag, true)
        onPositionChanged: drag => root.enter(drag)
        onExited: root.leave()
        onDropped: drop => root.receive(drop)
    }
}
