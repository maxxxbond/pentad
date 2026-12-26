pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.components
import qs.theme
import "../../logic/ratchet.mjs" as Dial
import "../../logic/spring.mjs" as Physics

// No clock or session lives here. Drag the button, not a slider background. The parent
// owns start/pause/stop, and only an explicit release or keyboard activation invokes it.
Item {
    id: dial
    required property bool running
    required property bool paused
    required property bool timer
    required property int usualSeconds
    required property real remainingSeconds
    required property real totalSeconds
    required property color accent
    required property string actionName
    required property string valueName
    property bool tapAnywhere: false
    property var sounds: null // optional host service; never exposed through the widget API
    signal toggleRequested()
    signal durationRequested(int minutes)
    signal teethCrossed(int count)
    objectName: "center-focus-band"
    implicitHeight: 44
    readonly property bool exposed: visible && !!Window.window && Window.window.visible
        && Window.window.visibility !== Window.Minimized
    readonly property bool interactive: enabled && exposed
    readonly property bool reduced: Theme.tokens.reducedMotion
    readonly property bool canClick: interactive && !reduced && !!sounds && sounds.ratchetEnabled === true
    readonly property real diameter: Math.max(0, Math.min(36, width, height))
    // Protect the stretched thumb inside this item even at the last tooth.
    readonly property real inset: Math.min(width / 2, diameter / 2 + Math.min(8, width / 24))
    readonly property real travel: Math.max(0, width - 2 * inset)
    readonly property int chosen: dragging ? tooth * Dial.PULL.step : keyMinutes
    readonly property real targetShare: running ? Dial.remainingShare(remainingSeconds, totalSeconds)
        : chosen > 0 ? chosen / Dial.PULL.max : 0
    readonly property real tensionTarget: dragging && tooth > 0 && !reduced ? direction * (0.77 + 0.23 * strain) : 0
    readonly property real center: inset + travel * Math.max(0, Math.min(1, position))
    readonly property bool moving: frames.running
    property bool held: false
    property bool grabbedKnob: false
    property bool dragging: false
    property bool displaced: false
    property real originX: 0
    property real originY: 0
    property real lastX: 0
    property int direction: 1
    property int tooth: 0
    property int keyMinutes: 0
    property real strain: 0
    property real position: 0
    property real speed: 0
    property real tension: 0
    property real strainSpeed: 0
    property int pendingClicks: 0
    readonly property real hitRadius: Math.max(diameter / 2, Math.min(22, width / 2))

    function land() { position = targetShare; speed = 0; tension = tensionTarget; strainSpeed = 0; }
    function clearClicks() { pendingClicks = 0; clickBeat.stop(); }
    function cancel() {
        held = false; grabbedKnob = false; dragging = false; displaced = false;
        tooth = 0; keyMinutes = 0; strain = 0; clearClicks();
    }
    function requestToothSound(count) {
        if (!canClick || !dragging || count < 1) return;
        // A fast coalesced pointer event may cross all 18 teeth at once. Count all crossings,
        // render at most one now and two within the gesture; never replay a burst on release.
        let left = count;
        if (!clickBeat.running) { sounds.playRatchet(); clickBeat.start(); --left; }
        pendingClicks = Math.min(Dial.MAX_PENDING_CLICKS, pendingClicks + left);
    }
    Timer {
        id: clickBeat
        interval: Dial.CLICK_SPACING_MS
        onTriggered: {
            if (!dial.canClick || !dial.dragging || !dial.pendingClicks) { dial.clearClicks(); return; }
            --dial.pendingClicks;
            dial.sounds.playRatchet();
            restart();
        }
    }
    function press(px, py) {
        if (!interactive || !Number.isFinite(px) || !Number.isFinite(py)) return false;
        const onKnob = Math.abs(px - center) <= hitRadius && Math.abs(py - height / 2) <= hitRadius;
        if (!onKnob && !tapAnywhere) return false;
        forceActiveFocus(Qt.MouseFocusReason);
        cancel();
        held = true; grabbedKnob = onKnob; originX = px; originY = py; lastX = px;
        return true;
    }
    function move(px, py) {
        if (!held || !interactive || !Number.isFinite(px) || !Number.isFinite(py)) return;
        const dx = px - originX;
        const dy = py - originY;
        // A compact dial may place the nominal first tooth inside the normal six-pixel
        // tap dead zone. Use the same adaptive boundary for recognition and quantization;
        // ordinary taps on the active button and vertical cancellation keep normal slack.
        const slack = grabbedKnob && !running ? Dial.dragSlack(travel) : Dial.PULL.slack;
        if (Math.abs(dx) > slack || Math.abs(dy) > Dial.PULL.slack) displaced = true;
        if (!grabbedKnob || running) return;
        if (!dragging && dx > slack && Math.abs(dx) > Math.abs(dy) && travel > Dial.PULL.slack) dragging = true;
        if (!dragging) return;
        direction = px === lastX ? direction : px > lastX ? 1 : -1;
        lastX = px;
        const next = Dial.toothFor(dx, travel);
        const crossings = Math.abs(next - tooth);
        tooth = next;
        strain = Math.min(1, Math.abs(dx / travel * Dial.TOOTH_COUNT - next) * 2);
        if (crossings) { teethCrossed(crossings); requestToothSound(crossings); }
    }
    function release(px, py) {
        if (!held || !interactive) { cancel(); return; }
        move(px, py);
        const insideY = py >= 0 && py <= height;
        const picked = dragging && insideY ? tooth * Dial.PULL.step : 0;
        const tap = !displaced && insideY && px >= 0 && px <= width;
        cancel(); // user action below may synchronously replace this mode, session, or item
        if (picked > 0 && !running) durationRequested(picked);
        else if (tap) toggleRequested();
    }
    function pick(direction) {
        if (!interactive || held || running) return;
        keyMinutes = Dial.keyboardMinutes(keyMinutes || usualSeconds / 60, direction);
    }
    function activate() {
        if (!interactive || held) return;
        const picked = keyMinutes;
        cancel();
        if (!running && picked) durationRequested(picked); else toggleRequested();
    }

    onInteractiveChanged: if (!interactive) { cancel(); land(); }
    Connections {
        target: dial.Window.window
        function onActiveChanged() { if (dial.Window.window && !dial.Window.window.active) dial.cancel(); }
    }
    onRunningChanged: { cancel(); if (!exposed || reduced) land(); }
    onPausedChanged: { cancel(); if (paused) land(); }
    onTimerChanged: { cancel(); land(); }
    onUsualSecondsChanged: if (!running) cancel()
    onWidthChanged: if (held) cancel()
    onActiveFocusChanged: if (!activeFocus) cancel()
    onCanClickChanged: if (!canClick) clearClicks()
    onReducedChanged: if (reduced) land()
    onTargetShareChanged: if (!exposed || reduced || paused) land()
    onTensionTargetChanged: if (!exposed || reduced) land()
    Component.onCompleted: land()

    // A single display-driven spring for the detent and a separate, signed spring for the
    // thumb's silhouette. No frame clock while hidden, reduced, stationary or paused.
    PentadFrameClock {
        id: frames
        running: dial.exposed && !dial.reduced
            && (Math.abs(dial.position - dial.targetShare) > 0.00002 || Math.abs(dial.speed) > 0.00025
                || Math.abs(dial.tension - dial.tensionTarget) > 0.001 || Math.abs(dial.strainSpeed) > 0.012)
        onTriggered: {
            const dt = Math.min(0.06, Math.max(0.001, frameTime));
            const gentle = dial.running && !dial.paused && Math.abs(dial.targetShare - dial.position) < 0.015;
            const p = Physics.stepSpringExact(dial.position, dial.speed, dial.targetShare, gentle ? 90 : 860, gentle ? 19 : 42, dt);
            const t = Physics.stepSpringExact(dial.tension, dial.strainSpeed, dial.tensionTarget, 700, 33, dt);
            const stopP = Math.abs(p.value - dial.targetShare) < 0.00002 && Math.abs(p.velocity) < 0.00025;
            const stopT = Math.abs(t.value - dial.tensionTarget) < 0.001 && Math.abs(t.velocity) < 0.012;
            dial.position = stopP ? dial.targetShare : p.value; dial.speed = stopP ? 0 : p.velocity;
            dial.tension = stopT ? dial.tensionTarget : t.value; dial.strainSpeed = stopT ? 0 : t.velocity;
        }
    }

    // Qt already skips invisible/disabled items. Changing this flag while focused emits a warning.
    activeFocusOnTab: true
    Accessible.role: running ? Accessible.Button : Accessible.Slider
    Accessible.name: actionName
    Accessible.description: valueName
    Accessible.focusable: true
    Accessible.onIncreaseAction: pick(1)
    Accessible.onDecreaseAction: pick(-1)
    Accessible.onPressAction: activate()
    Keys.onPressed: function(event) {
        if (!interactive) return;
        switch (event.key) {
        case Qt.Key_Left: case Qt.Key_Down: if (!running) pick(-1); else return; break;
        case Qt.Key_Right: case Qt.Key_Up: if (!running) pick(1); else return; break;
        case Qt.Key_Home: if (!running && !held) keyMinutes = Dial.PULL.min; else return; break;
        case Qt.Key_End: if (!running && !held) keyMinutes = Dial.PULL.max; else return; break;
        case Qt.Key_Escape:
            if (!held && !keyMinutes) return;
            cancel(); break;
        case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
            if (!event.isAutoRepeat) activate(); break;
        default: return;
        }
        event.accepted = true;
    }
    // Teeth are cut directly into the card. Only the longer fifteen-minute teeth survive
    // when the widget is narrow; the value and all eighteen input detents remain precise.
    Repeater {
        model: Dial.TOOTH_COUNT + 1
        delegate: Rectangle {
            required property int index
            readonly property bool major: index % 3 === 0
            readonly property real at: dial.inset + dial.travel * index / Dial.TOOTH_COUNT
            readonly property bool lit: index < dial.position * Dial.TOOTH_COUNT
            x: Math.round(at - width / 2)
            anchors.verticalCenter: parent.verticalCenter
            width: major ? 3.5 : 2.5
            height: major ? 21 : 12
            radius: width / 2
            color: Qt.alpha(dial.accent, lit ? 0.9 : 0.34)
            visible: dial.travel > 16 && (major || dial.travel / Dial.TOOTH_COUNT >= 7)
                && Math.abs(at - dial.center) > dial.diameter / 2 + 3 + 5 * Math.abs(dial.tension)
            Accessible.ignored: true
        }
    }
    Item {
        id: knob
        objectName: "center-focus-knob"
        width: dial.diameter; height: width
        x: dial.center - width / 2
        anchors.verticalCenter: parent.verticalCenter
        readonly property real r: width / 2
        readonly property real stretch: Math.min(1.05, Math.abs(dial.tension))
        readonly property real tail: r * (1 + 0.46 * stretch)
        readonly property real nose: r * (1 + 0.20 * stretch)
        readonly property real ry: r * (1 - 0.17 * stretch)
        readonly property color ink: Theme.inkOn(String(dial.accent))
        Shape {
            anchors.fill: parent
            transform: Scale { origin.x: knob.r; xScale: dial.tension < 0 ? -1 : 1 }
            ShapePath {
                strokeWidth: -1
                fillColor: dial.activeFocus && !dial.held ? Qt.tint(dial.accent, Qt.alpha(Theme.tokens.text, Metrics.stateSelected)) : dial.accent
                startX: knob.r - knob.tail; startY: knob.r
                PathCubic { x: knob.r; y: knob.r - knob.ry; control1X: knob.r - knob.tail; control1Y: knob.r - knob.ry * (0.552 - 0.40 * knob.stretch); control2X: knob.r - knob.tail * 0.552; control2Y: y }
                PathCubic { x: knob.r + knob.nose; y: knob.r; control1X: knob.r + knob.nose * 0.552; control1Y: knob.r - knob.ry; control2X: x; control2Y: knob.r - knob.ry * 0.552 }
                PathCubic { x: knob.r; y: knob.r + knob.ry; control1X: knob.r + knob.nose; control1Y: knob.r + knob.ry * 0.552; control2X: knob.r + knob.nose * 0.552; control2Y: y }
                PathCubic { x: knob.r - knob.tail; y: knob.r; control1X: knob.r - knob.tail * 0.552; control1Y: knob.r + knob.ry; control2X: x; control2Y: knob.r + knob.ry * (0.552 - 0.40 * knob.stretch) }
            }
        }
        // The small glyph rides the nose; it never stretches with the thumb.
        Item {
            width: 14; height: 14; anchors.centerIn: parent
            anchors.horizontalCenterOffset: Math.round((dial.tension || 0) * 1.8)
            Shape {
                anchors.fill: parent; visible: !dial.running || dial.paused
                ShapePath {
                    strokeWidth: -1; fillColor: knob.ink
                    startX: 3; startY: 1
                    PathQuad { x: 4.4; y: 1.2; controlX: 3.5; controlY: 0.7 }
                    PathLine { x: 12.2; y: 6.1 }
                    PathQuad { x: 12.2; y: 7.9; controlX: 13.6; controlY: 7 }
                    PathLine { x: 4.4; y: 12.8 }
                    PathQuad { x: 2.7; y: 11.9; controlX: 2.7; controlY: 13.8 }
                    PathLine { x: 2.7; y: 2.1 }
                    PathQuad { x: 3; y: 1; controlX: 2.7; controlY: 1.3 }
                }
            }
            Rectangle {
                visible: dial.running && !dial.timer
                width: 11; height: 11; radius: Metrics.space1 / 2; anchors.centerIn: parent; color: knob.ink
            }
            Row {
                visible: dial.running && dial.timer && !dial.paused
                spacing: Metrics.space1 * 0.75; anchors.centerIn: parent
                Repeater { model: 2; Rectangle { width: 3; height: 12; radius: width / 2; color: knob.ink } }
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        hoverEnabled: true
        cursorShape: dial.held && dial.dragging ? Qt.ClosedHandCursor
            : Math.abs(mouseX - dial.center) <= dial.hitRadius || dial.tapAnywhere ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: function(mouse) { mouse.accepted = dial.press(mouse.x, mouse.y); }
        onPositionChanged: function(mouse) { dial.move(mouse.x, mouse.y); }
        onReleased: function(mouse) { dial.release(mouse.x, mouse.y); }
        onCanceled: dial.cancel()
    }
}
