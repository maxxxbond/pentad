import QtQuick
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/text-tools.mjs' as TextTools

// A readout tool: the moment typed on top, every way of writing it below at once, each row with
// its own copy button. It converts as you type, so the action bar has no primary, only Now.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property var rows: []
    property string message: ''
    property bool canAppendInput: false
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function t(source) { return root.services && typeof root.services.text === 'function' ? root.services.text(source) : source; }
    function acceptInput(items, choice) {
        if (!Array.isArray(items) || items.some(item => typeof item.value !== 'string')) return false;
        if (source.text && !choice) return false;
        const next = items.map(item => item.value).join(' ').trim();
        if (Tools.utf8Length(next) > 4096) { message = t('Input is limited to 4 KiB.'); return false; }
        source.text = next;
        return true;
    }
    function convert() {
        const value = source.text.trim();
        if (!value) { rows = []; message = ''; return; }
        const r = TextTools.timestampReadout(value, Date.now());
        rows = r.ok ? r.value.map(row => Object.assign({}, row, { label: t(row.label), value: row.id === 'relative' ? t(row.value) : row.value })) : [];
        message = r.ok ? '' : t(r.reason);
    }
    function now() { source.text = String(Math.floor(Date.now() / 1000)); }
    Column {
        id: content
        width: root.width; spacing: Metrics.space3
        PentadTextField {
            id: source; objectName: 'timestamp-tool-source'; width: parent.width
            placeholderText: root.t('Unix time, ISO 8601 or RFC 2822')
            text: root.services.toolWorkspace.draftFor('pentad.timestamp')
            error: !!root.message
            onTextChanged: { root.services.toolWorkspace.setDraft('pentad.timestamp', text); root.convert(); }
            Component.onCompleted: root.convert()
        }
        PentadReadoutGroup {
            objectName: 'timestamp-tool-readout'
            visible: root.rows.length > 0
            width: parent.width
            rows: root.rows
            rowObjectPrefix: 'timestamp-tool-row'
        }
        PentadText { objectName: 'timestamp-tool-message'; visible: !!root.message; text: root.message; role: 'caption'; color: Theme.tokens.error; wrapMode: Text.Wrap; width: parent.width }
        PentadActionBar {
            width: parent.width
            actions: [{ id: 'now', symbol: 'tools/schedule', name: root.t('Now') }]
            onActivated: function(id) { if (id === 'now') root.now(); }
        }
    }
}
