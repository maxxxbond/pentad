import QtQuick
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools

// A readout tool: the JSON on top, then what it is, the same data formatted and minified, all at
// once, each row with its own copy button. Checked as it is typed, so there is no primary.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property string result: ''
    property var readout: null
    property string message: ''
    property bool canAppendInput: true
    readonly property var resultItem: ({ kind: 'json', mimeType: 'application/json', value: root.result, compatibleTypes: ['application/json','text/plain'] })
    readonly property var resultTargets: root.services.toolWorkspace.resultTargets([root.resultItem], root.services.plugins.catalog, root.context.outputId, 'pentad.json')
    readonly property var rows: !readout ? [] : [
        { id: 'check', label: t('Check'), value: t(readout.summary) },
        { id: 'formatted', label: t('Formatted'), value: readout.formatted, maxHeight: 9 * Metrics.textBody * 1.4 },
        { id: 'minified', label: t('Minified'), value: readout.minified, maxHeight: 3 * Metrics.textBody * 1.4 }
    ]
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function t(source) { return root.services && typeof root.services.text === 'function' ? root.services.text(source) : source; }
    function acceptInput(items, choice) {
        const merged = Tools.mergeTextInput(source.text, items, choice, 262144);
        if (!merged.ok) {
            if (merged.reason === 'too-large') root.message = root.services.text('Combined input is limited to 256 KiB.');
            return false;
        }
        root.message = '';
        if (source.text === merged.value) root.format();
        else source.text = merged.value;
        return true;
    }
    function format() {
        if (!source.text.trim()) { root.readout = null; root.result = ''; root.message = ''; return; }
        if (Tools.utf8Length(source.text) > 262144) { root.readout = null; root.result = ''; root.message = t('Input is limited to 256 KiB.'); return; }
        const r = Tools.jsonReadout(source.text);
        root.readout = r.ok ? r.value : null;
        root.result = r.ok ? r.value.formatted : '';
        root.message = r.ok ? '' : r.reason;
    }
    Component.onCompleted: format()
    Column {
        id: content
        width: root.width; spacing: Metrics.space3
        PentadTextArea {
            id: source; objectName: 'json-tool-source'; width: parent.width
            placeholderText: root.t('Paste or drop JSON'); text: root.services.toolWorkspace.draftFor('pentad.json')
            error: !!root.message
            onTextChanged: { root.services.toolWorkspace.setDraft('pentad.json', text); root.format(); }
        }
        PentadReadoutGroup {
            objectName: 'json-tool-readout'
            visible: root.rows.length > 0
            width: parent.width
            rows: root.rows
            rowObjectPrefix: 'json-tool-row'
        }
        PentadText { visible: !!root.message; text: root.message; role: 'caption'; color: Theme.tokens.error; wrapMode: Text.Wrap; width: parent.width }
        PentadActionBar {
            width: parent.width
            actions: [{ id: 'handoff', symbol: 'tools/input', name: root.t('Use in another tool'), enabled: !!root.result && root.resultTargets.length > 0 }]
            onActivated: function(id) { if (id === 'handoff') root.services.toolWorkspace.offerResult([root.resultItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, 'pentad.json'); }
        }
    }
}
