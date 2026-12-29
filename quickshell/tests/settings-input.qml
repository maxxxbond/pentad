import QtQuick
import Quickshell
import qs.theme
import qs.features.settings

// Settings → Input → keyboard layouts and typing, as the Input page and the welcome tour's keyboard
// step show them. Layouts are chips: the picked one shows its variants as chips and, among several,
// its "Make default" and "Remove" buttons; "Add a layout" opens a search with chips; the switch key
// is a row of chips. Key repeat and Num Lock live on their own Typing card, where both sliders end
// on the trailing line and their tracks line up.
ShellRoot {
    id: root
    property var checks: []
    readonly property string capture: Quickshell.env("PENTAD_ARTIFACT_PATH")

    function check(name, passed, detail) {
        checks.push({ name: name, passed: passed === true, detail: detail || "" });
    }
    function find(item, name) {
        if (!item) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const found = find(child, name);
            if (found) return found;
        }
        return null;
    }
    function right(item, within) {
        return Math.round(item.mapToItem(within, item.width, 0).x);
    }
    function left(item, within) {
        return Math.round(item.mapToItem(within, 0, 0).x);
    }
    function shown(item) {
        if (!item) return false;
        for (let node = item; node; node = node.parent)
            if (!node.visible || node.opacity <= 0) return false;
        return true;
    }

    QtObject {
        id: input
        property var values: ({ kb_layout: "us", kb_variant: "", kb_options: "", repeat_delay: 600, repeat_rate: 25,
            numlock_by_default: false })
        readonly property var devices: ({ touchpad: false })
        function value(key) { return values[key]; }
        function set(changes) { values = Object.assign({}, values, changes); }
        function overridden(key) { return false; }
        function reset(keys) {}
        function refresh() {}
    }
    readonly property var services: ({
        inputSettings: input,
        safeMode: false,
        desktop: { keyboardLayoutNames: {
            "us": "English (US)", "us(intl)": "English (US, intl., with dead keys)", "us(dvorak)": "English (Dvorak)",
            "ua": "Ukrainian", "ua(winkeys)": "Ukrainian (Windows)", "de": "German"
        } },
        text: function(source, args) { return source; }
    })

    FloatingWindow {
        id: win
        implicitWidth: 560
        implicitHeight: 720
        visible: true
        color: Theme.tokens.surface
        Item {
            id: content
            anchors.fill: parent
            Rectangle { anchors.fill: parent; color: Theme.tokens.surface }
            Column {
                x: 24
                y: 24
                width: 512
                spacing: Metrics.space6
                SettingsInputPanel {
                    id: panel
                    width: parent.width
                    services: root.services
                    panel: "input-keyboard"
                }
                SettingsInputPanel {
                    id: typing
                    width: parent.width
                    services: root.services
                    panel: "input-typing"
                }
            }
        }
    }

    Timer {
        interval: 600
        running: true
        onTriggered: root.measure()
    }
    function measure() {
        const us = find(panel, "settings-input-layout-us");
        const add = find(panel, "settings-input-add-layout");
        check("layout-is-a-checked-chip", shown(us) && us.checked === true, us ? "checked " + us.checked : "layout chip missing");
        check("add-layout-is-a-button", shown(add), "add button missing");
        const variants = find(panel, "settings-input-variants");
        check("variants-are-one-list-with-standard-picked", shown(variants) && variants.currentIndex === 0
            && variants.model.some(item => item.value === "dvorak"));
        check("single-layout-has-no-remove", !shown(find(panel, "settings-input-remove")));
        check("single-layout-has-no-switch", !shown(find(panel, "settings-input-switch")));
        check("keyboard-card-has-no-repeat-sliders", !find(panel, "settings-input-slider-repeat_delay"));

        const trailing = typing.width - Metrics.settingsRowInset;
        const tracks = [];
        for (const key of ["repeat_delay", "repeat_rate"]) {
            const editor = find(typing, "settings-input-slider-" + key);
            if (editor) tracks.push(left(editor.slider, typing));
        }
        check("typing-card-tracks-line-up", tracks.length === 2 && tracks[0] === tracks[1], "tracks start at " + tracks.join(", "));
        const number = find(typing, "sliderNumber");
        check("typing-slider-ends-on-trailing-line", !!number && right(number, typing) === trailing,
            number ? "number ends at " + right(number, typing) + ", trailing line " + trailing : "slider missing");
        check("typing-card-has-num-lock", shown(find(typing, "settings-input-numlock_by_default")));

        add.clicked();
        Qt.callLater(searchLayouts);
    }
    function searchLayouts() {
        const search = find(panel, "settings-input-layout-search");
        check("add-opens-the-search", shown(search));
        if (search) search.text = "ukr";
        Qt.callLater(pickLayout);
    }
    function pickLayout() {
        const match = find(panel, "settings-input-add-ua");
        const other = find(panel, "settings-input-add-de");
        check("search-shows-matching-chips", shown(match) && !shown(other));
        if (match) match.toggled();
        later.start();
    }
    Timer {
        id: later
        interval: 300
        onTriggered: root.measureTwo()
    }
    function measureTwo() {
        check("picked-layout-is-added", input.values.kb_layout === "us,ua", "kb_layout " + input.values.kb_layout);
        check("search-closes-after-adding", !shown(find(panel, "settings-input-layout-search")));
        const ua = find(panel, "settings-input-layout-ua");
        check("added-layout-is-picked", shown(ua) && ua.checked === true);
        check("picked-layout-offers-make-default-and-remove", shown(find(panel, "settings-input-up")) && shown(find(panel, "settings-input-remove")));
        const picker = find(panel, "settings-input-variants");
        check("picked-layout-shows-its-variants", shown(picker) && picker.model.some(item => item.value === "winkeys")
            && !picker.model.some(item => item.value === "dvorak"));
        const caps = find(panel, "settings-input-switch-grp:caps_toggle");
        check("switch-is-a-row-of-chips", shown(caps) && shown(find(panel, "settings-input-switch-bar")));
        if (caps) caps.toggled();
        if (picker) picker.activated(picker.model.findIndex(item => item.value === "winkeys"));
        Qt.callLater(measureThree);
    }
    function measureThree() {
        check("switch-chip-sets-the-option", input.values.kb_options === "grp:caps_toggle", "kb_options " + input.values.kb_options);
        check("variant-list-sets-the-variant", input.values.kb_variant === ",winkeys", "kb_variant " + input.values.kb_variant);
        const up = find(panel, "settings-input-up");
        if (up) up.clicked();
        Qt.callLater(measureFour);
    }
    function measureFour() {
        check("make-default-moves-the-layout-first", input.values.kb_layout === "ua,us", "kb_layout " + input.values.kb_layout);
        check("default-layout-has-no-make-default", !shown(find(panel, "settings-input-up")));
        Qt.callLater(save);
    }
    function save() {
        console.log("PENTAD_TEST " + JSON.stringify({
            status: checks.length > 0 && checks.every(c => c.passed) ? "pass" : "fail",
            checks: checks
        }));
        if (!capture) {
            Qt.quit();
            return;
        }
        content.grabToImage(result => {
            result.saveToFile(capture);
            Qt.quit();
        });
    }
}
