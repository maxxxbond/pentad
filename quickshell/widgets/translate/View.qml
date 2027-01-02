pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import "../../logic/tool-catalog.mjs" as Tools

// Sends text for translation only when Translate is pressed, through the text.translate
// capability: the registry's translate model when one is bound, else translate-shell.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    property var controller: null
    property bool canAppendInput: true
    property string result: ''
    // What the shown result was made from and into, so the stage stays true while the field is edited.
    property string translatedFrom: ''
    property string resultTarget: ''
    property string pendingFrom: ''
    property string pendingTarget: ''
    property string message: ''
    property bool messageMuted: false
    property string jobId: ''
    // true while jobId belongs to services.fileTools (no capability service to ask).
    property bool viaFileTools: false
    // Translates into the interface language; English when the interface is in English.
    property string target: root.services && root.services.i18n && root.languages.some(function (language) {
        return language.id === root.services.i18n.language;
    }) ? root.services.i18n.language : 'en'
    readonly property var capabilities: services && services.capabilities ? services.capabilities : null
    readonly property var languages: [
        {
            id: 'en',
            label: 'English'
        },
        {
            id: 'de',
            label: 'German'
        },
        {
            id: 'es',
            label: 'Spanish'
        },
        {
            id: 'fr',
            label: 'French'
        },
        {
            id: 'pl',
            label: 'Polish'
        },
        {
            id: 'uk',
            label: 'Ukrainian'
        }
    ]
    readonly property var resultItem: ({
            kind: 'text',
            mimeType: 'text/plain',
            value: root.result,
            compatibleTypes: ['text/plain']
        })
    readonly property var resultTargets: root.services.toolWorkspace.resultTargets([root.resultItem], root.services.plugins.catalog, root.context.outputId, 'pentad.translate')
    implicitWidth: 330
    implicitHeight: content.implicitHeight
    function acceptInput(items, choice) {
        const merged = Tools.mergeTextInput(source.text, items, choice, 65536, '\n');
        if (!merged.ok) {
            if (merged.reason === 'too-large') {
                root.messageMuted = false;
                root.message = root.services.text('Text is limited to 64 KiB.');
            }
            return false;
        }
        source.text = merged.value;
        root.message = '';
        return true;
    }
    function languageLabel(id) {
        const language = languages.find(item => item.id === id);
        return language ? services.text(language.label) : '';
    }
    function showMessage(text, muted) {
        message = text;
        messageMuted = muted === true;
    }
    function failureText(value) {
        const reason = value && value.reason ? value.reason : 'io';
        const detail = value && typeof value.message === 'string' ? value.message : '';
        if (reason === 'safe-mode')
            return services.text('Translation is off in safe mode: it sends the text over the network.');
        if (reason === 'denied')
            return services.text('Remote translation is turned off (local models only).');
        if (reason === 'timeout')
            return services.text('The translation did not finish in time.');
        if (reason === 'busy')
            return services.text('The translation service is busy. Try again shortly.');
        if (reason === 'unavailable' || reason === 'service-missing' || reason === 'service-stopped')
            return services.text('Translation unavailable') + (detail ? ': ' + detail : '.');
        return detail || services.text('Could not translate the text.');
    }
    // translate-shell through the file tool, when the capability route is translate-shell and the
    // worker that would run it is down. A bound translate model is never replaced by a network service.
    function fileToolFallback() {
        if (!services.fileTools || services.safeMode)
            return false;
        if (!capabilities)
            return true;
        const availability = capabilities.available('text.translate');
        return !availability.available && (availability.reason === 'unavailable' || availability.reason === 'service-missing') && !!availability.disclosure && availability.disclosure.provider === 'translate-shell';
    }
    function translate() {
        if (!source.text.trim()) {
            showMessage(services.text('Enter text first.'), false);
            return;
        }
        if (Tools.utf8Length(source.text) > 65536) {
            showMessage(services.text('Text is limited to 64 KiB.'), false);
            return;
        }
        message = '';
        result = '';
        pendingFrom = source.text;
        pendingTarget = target;
        if (fileToolFallback()) {
            viaFileTools = true;
            jobId = services.fileTools.run('text.translate', [], {
                target: target
            }, source.text, 60000);
            return;
        }
        if (!capabilities) {
            showMessage(failureText({
                reason: services.safeMode ? 'safe-mode' : 'service-missing'
            }), false);
            return;
        }
        viaFileTools = false;
        jobId = capabilities.call('text.translate', {
            text: source.text,
            target: target
        }, {
            instanceId: instanceId
        });
    }
    function cancel() {
        if (viaFileTools)
            services.fileTools.cancel(jobId);
        else if (capabilities)
            capabilities.cancel(jobId);
    }
    function finish(value) {
        jobId = '';
        if (value && value.ok) {
            const text = viaFileTools ? value.text : value.value && value.value.text;
            result = typeof text === 'string' ? text : '';
            translatedFrom = pendingFrom;
            resultTarget = pendingTarget;
        } else if (value && value.reason === 'cancelled')
            showMessage(services.text('Canceled'), true);
        else
            showMessage(viaFileTools ? value && value.reason || services.text('Could not translate the text.') : failureText(value), false);
    }
    Connections {
        target: root.capabilities
        ignoreUnknownSignals: true
        function onCommandFinished(requestId, value) {
            if (requestId === root.jobId && !root.viaFileTools)
                root.finish(value);
        }
    }
    Connections {
        target: root.services.fileTools || null
        ignoreUnknownSignals: true
        function onJobFinished(requestId, value) {
            if (requestId === root.jobId && root.viaFileTools)
                root.finish(value);
        }
    }
    TextEdit {
        id: clipboard
        visible: false
        readOnly: true
    }
    Column {
        id: content
        width: root.width
        spacing: Metrics.space3
        PentadTextArea {
            id: source
            objectName: 'translate-tool-source'
            width: parent.width
            placeholderText: root.services.text('Text to translate')
            Component.onCompleted: text = root.services.toolWorkspace.draftFor('pentad.translate')
            onTextChanged: root.services.toolWorkspace.setDraft('pentad.translate', text)
        }
        // The stage: the translation itself, under the line it came from.
        PentadTextStage {
            id: stage
            objectName: 'translate-tool-stage'
            width: parent.width
            sourceText: root.translatedFrom
            resultText: root.result
            hint: root.jobId ? root.services.text('Translating…') : root.services.text('The translation appears here.')
            after: root.result ? root.languageLabel(root.resultTarget) : ''
        }
        Column {
            width: parent.width
            spacing: Metrics.space1
            PentadText {
                text: root.services.text('To', {
                    context: 'target language'
                })
                role: 'caption'
                color: Theme.tokens.textMuted
            }
            PentadComboBox {
                id: targetBox
                objectName: 'translate-tool-target'
                width: parent.width
                accessibleName: root.services.text('Translate to')
                model: root.languages.map(language => ({
                            value: language.id,
                            label: root.services.text(language.label)
                        }))
                textRole: 'label'
                valueRole: 'value'
                currentIndex: Math.max(0, root.languages.findIndex(language => language.id === root.target))
                onActivated: function (index) {
                    root.target = root.languages[index].id;
                    targetBox.currentIndex = Qt.binding(() => Math.max(0, root.languages.findIndex(language => language.id === root.target)));
                }
            }
        }
        PentadText {
            objectName: 'translate-tool-message'
            visible: !!root.message
            width: parent.width
            text: root.message
            role: 'caption'
            color: root.messageMuted ? Theme.tokens.textMuted : Theme.tokens.error
            wrapMode: Text.Wrap
        }
        PentadActionBar {
            objectName: 'translate-tool-actions'
            width: parent.width
            primaryText: root.jobId ? root.services.text('Cancel') : root.services.text('Translate', {
                context: 'button'
            })
            actions: [
                {
                    id: 'copy',
                    symbol: 'screenshot/content-copy',
                    name: root.services.text('Copy'),
                    enabled: !!root.result
                },
                {
                    id: 'handoff',
                    symbol: 'tools/input',
                    name: root.services.text('Use in another tool'),
                    enabled: !!root.result && root.resultTargets.length > 0
                }
            ]
            onPrimaryClicked: root.jobId ? root.cancel() : root.translate()
            onActivated: function (id) {
                if (id === 'copy') {
                    clipboard.text = root.result;
                    clipboard.selectAll();
                    clipboard.copy();
                    clipboard.deselect();
                } else if (id === 'handoff')
                    root.services.toolWorkspace.offerResult([root.resultItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, 'pentad.translate');
            }
        }
    }
}
