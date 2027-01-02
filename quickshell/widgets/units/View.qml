import QtQuick
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools

// A readout tool: one amount on top and that amount in every other unit of its kind below, all
// at once, each row with its own copy button. A unit typed after the number ("42 km") picks the
// kind and the unit by itself; otherwise the segments under the readout choose them.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property string message: ''
    property var rows: []
    property string categoryId: 'length'
    property string fromId: 'km'
    // What the readout is converting from now: a unit typed in the field wins over the segments.
    property string shownCategory: categoryId
    property string shownFrom: fromId
    readonly property var category: Tools.unitCategory(shownCategory)
    readonly property var resultItem: ({ kind: 'text', mimeType: 'text/plain', value: root.rows.map(row => row.value).join('\n'), compatibleTypes: ['text/plain'] })
    readonly property var resultTargets: root.services.toolWorkspace.resultTargets([root.resultItem], root.services.plugins.catalog, root.context.outputId, 'pentad.units')
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function t(source) { return root.services && typeof root.services.text === 'function' ? root.services.text(source) : source; }
    function acceptInput(items, choice) {
        if ((choice !== 'replace' && !(choice === '' && !amount.text)) || !Array.isArray(items) || items.length !== 1 || typeof items[0].value !== 'string') return false;
        if (Tools.utf8Length(items[0].value) > 4096) { message = t('Input is limited to 4 KiB.'); return false; }
        amount.text = items[0].value;
        return true;
    }
    // Converted as it is typed or a segment changes; there is no run button.
    function convert() {
        const text = amount.text.trim();
        if (!text) { rows = []; message = ''; shownCategory = categoryId; shownFrom = fromId; return; }
        if (Tools.utf8Length(text) > 4096) { rows = []; message = t('Input is limited to 4 KiB.'); return; }
        const r = Tools.convertAll(text, fromId, categoryId);
        if (r.ok) { shownCategory = r.category; shownFrom = r.from; }
        rows = r.ok ? r.value.map(row => Object.assign({}, row, { label: t(row.label) })) : [];
        message = r.ok ? '' : t(r.reason);
    }
    // Picking a segment while a unit is typed drops the typed unit, so the segment is obeyed.
    function dropTypedUnit() {
        const parsed = Tools.parseAmount(amount.text);
        if (parsed.ok && parsed.unit) amount.text = String(parsed.number);
    }
    function pickCategory(id) {
        dropTypedUnit();
        categoryId = id;
        fromId = Tools.unitCategory(id).units[0].id;
        convert();
    }
    function pickFrom(id) {
        dropTypedUnit();
        categoryId = shownCategory;
        fromId = id;
        convert();
    }
    Column {
        id: content
        width: root.width
        spacing: Metrics.space3
        PentadTextField {
            id: amount; objectName: 'units-tool-source'; width: parent.width
            placeholderText: root.t('Amount, like 42 or 42 km')
            error: !!root.message
            text: root.services.toolWorkspace.draftFor('pentad.units')
            onTextChanged: { root.services.toolWorkspace.setDraft('pentad.units', text); root.convert(); }
            Component.onCompleted: root.convert()
        }
        PentadReadoutGroup {
            objectName: 'units-tool-readout'
            visible: root.rows.length > 0
            width: parent.width
            rows: root.rows
            rowObjectPrefix: 'units-tool-row'
        }
        PentadText { visible: !!root.message; text: root.message; role: 'caption'; color: Theme.tokens.error; wrapMode: Text.Wrap; width: parent.width }
        Column {
            width: parent.width
            spacing: Metrics.space1
            PentadText { text: root.t('Kind'); role: 'caption'; color: Theme.tokens.textMuted }
            PentadSegmented {
                objectName: 'units-tool-category'
                width: parent.width
                accessibleName: root.t('Kind')
                options: Tools.unitCategories.map(item => ({ value: item.id, label: root.t(item.label), description: root.t(item.name || item.label) }))
                value: root.shownCategory
                onActivated: function(value) { root.pickCategory(value); }
            }
        }
        Column {
            width: parent.width
            spacing: Metrics.space1
            PentadText { text: root.t('From'); role: 'caption'; color: Theme.tokens.textMuted }
            PentadSegmented {
                objectName: 'units-tool-from'
                width: parent.width
                accessibleName: root.t('From')
                options: root.category.units.map(item => ({ value: item.id, label: item.symbol }))
                value: root.shownFrom
                onActivated: function(value) { root.pickFrom(value); }
            }
        }
        PentadActionBar {
            width: parent.width
            actions: [{ id: 'handoff', symbol: 'tools/input', name: root.t('Use in another tool'), enabled: root.rows.length > 0 && root.resultTargets.length > 0 }]
            onActivated: function(id) { if (id === 'handoff') root.services.toolWorkspace.offerResult([root.resultItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, 'pentad.units'); }
        }
    }
}
