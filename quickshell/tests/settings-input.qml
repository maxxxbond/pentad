import QtQuick
import Quickshell
import qs.theme
import qs.features.settings

// Settings → Input → keyboard, as the welcome tour's keyboard step shows it: with one layout the
// variant field, the "Add a layout" field and the sliders all end on the row's trailing line and
// share one field width; with two layouts the variant fields and the buttons line up in columns
// (on a narrow card those rows drop below their labels, so they line up on the leading line).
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
    function right(item) {
        return Math.round(item.mapToItem(panel, item.width, 0).x);
    }
    function left(item) {
        return Math.round(item.mapToItem(panel, 0, 0).x);
    }
    function shown(item) {
        return !!item && item.visible && item.opacity > 0;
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
        implicitHeight: 420
        visible: true
        color: Theme.tokens.surface
        Item {
            id: content
            anchors.fill: parent
            Rectangle { anchors.fill: parent; color: Theme.tokens.surface }
            SettingsInputPanel {
                id: panel
                x: 24
                y: 24
                width: 512
                services: root.services
                panel: "input-keyboard"
            }
        }
    }

    Timer {
        interval: 600
        running: true
        onTriggered: root.measure()
    }
    function measure() {
        const trailing = panel.width - Metrics.settingsRowInset;
        const variant = find(panel, "settings-input-variant-us");
        const add = find(panel, "settings-input-add-layout");
        const number = find(panel, "sliderNumber");
        const makeDefault = find(panel, "settings-input-up-us");
        check("single-layout-variant-ends-on-trailing-line", !!variant && right(variant) === trailing,
            variant ? "variant ends at " + right(variant) + ", trailing line " + trailing : "variant field missing");
        check("add-layout-ends-on-trailing-line", !!add && right(add) === trailing, add ? "add ends at " + right(add) : "add field missing");
        check("add-layout-is-one-field-wide", !!add && Math.round(add.width) === Metrics.settingsFieldWidth,
            add ? "add is " + add.width + " wide" : "add field missing");
        check("slider-ends-on-trailing-line", !!number && right(number) === trailing, number ? "number ends at " + right(number) : "slider missing");
        check("single-layout-hides-make-default", !makeDefault || !makeDefault.visible, "make default still takes room");
        const tracks = [];
        for (const key of ["repeat_delay", "repeat_rate"]) {
            const editor = find(panel, "settings-input-slider-" + key);
            if (editor) tracks.push(left(editor.slider));
        }
        check("slider-tracks-line-up", tracks.length === 2 && tracks[0] === tracks[1], "tracks start at " + tracks.join(", "));

        input.set({ kb_layout: "us,ua", kb_variant: "," });
        later.start();
    }
    Timer {
        id: later
        interval: 300
        onTriggered: root.measureTwo()
    }
    function measureTwo() {
        const trailing = panel.width - Metrics.settingsRowInset;
        const usVariant = find(panel, "settings-input-variant-us");
        const uaVariant = find(panel, "settings-input-variant-ua");
        const usRemove = find(panel, "settings-input-remove-us");
        const uaRemove = find(panel, "settings-input-remove-ua");
        const uaUp = find(panel, "settings-input-up-ua");
        const switcher = find(panel, "settings-input-switch");
        check("two-layouts-variant-fields-line-up", !!usVariant && !!uaVariant && left(usVariant) === left(uaVariant));
        check("two-layouts-remove-buttons-line-up", !!usRemove && !!uaRemove && right(usRemove) === right(uaRemove),
            usRemove && uaRemove ? "remove ends at " + right(usRemove) + ", " + right(uaRemove) : "remove missing");
        check("second-layout-offers-make-default", shown(uaUp));
        check("switch-field-is-one-field-wide", !!switcher && Math.round(switcher.width) === Metrics.settingsFieldWidth && right(switcher) === trailing,
            switcher ? "switch is " + switcher.width + " wide, ends at " + right(switcher) : "switch field missing");
        input.set({ kb_layout: "us", kb_variant: "" });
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
