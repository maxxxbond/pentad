pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import qs.components
import qs.theme
import '../../logic/tool-catalog.mjs' as Tools
import '../../logic/file-tools.mjs' as Files
import '../../logic/jobs.mjs' as Jobs
import '../../logic/result-text.mjs' as ResultText
import '../../logic/i18n.mjs' as I18n

// Shared body of the sidebar file tools: files in, one action with options, results beside the originals.
Item {
    id: root
    required property string instanceId
    required property var context
    required property var settings
    required property var services
    required property string toolId
    required property var accepts
    property var controller: null
    property bool canAppendInput: !(running && (services.toolWorkspace.pendingInput?.qrExportRevision !== undefined
        || services.toolWorkspace.pendingInput?.resultRevision !== undefined))
    property var files: []
    property string actionId: ''
    property var options: ({})
    // Options that wait to be asked for (an archive password) and have been: see Files.shownOptions.
    property var askedOptions: []
    // The option field to focus next, set when a run asks for it.
    property string focusOption: ''
    property string jobId: ''
    property var result: null
    property string message: ''
    property var languageCodes: []
    property string readRequestId: ''
    property string languageJob: ''
    // With the jobs service the run is a job of its own (services/Jobs.qml): it goes on in the
    // Activity feed while this view takes the next files. Without it the view owns the request.
    readonly property var jobs: services.jobs || null
    readonly property var job: jobs && jobId ? jobs.jobs.find(item => item.id === jobId) || null : null
    readonly property bool running: jobs ? Jobs.isActive(job) : !!jobId
    // What the running job is doing, in the Activity feed's words: Waiting, Working…, Working… 42%.
    readonly property string status: {
        if (!running) return '';
        if (!job) return root.tr('Working…');
        const view = Jobs.jobPresentation(job, jobs.jobs, Date.now(), root.tr, root.plural, jobs.progress ? jobs.progress[jobId] : undefined);
        return view.detail && job.state === 'running' ? view.state + ' ' + view.detail : view.state;
    }
    readonly property var actions: Files.availableActions(toolId, files)
    readonly property var action: Files.findAction(toolId, actionId)
    readonly property bool geometryAction: actionId === 'image.resize' || actionId === 'image.crop'
    readonly property var check: {
        const base = Files.validate(action, files, options);
        return base.ok && actionId === 'image.crop' && (!editor.item || !editor.item.readyToCrop)
            ? {ok:false, reason:'Choose a crop area'} : base;
    }
    readonly property var outputs: result && result.outputs ? result.outputs : []
    readonly property var handoffItems: Files.outputItems(result)
    readonly property var handoffTargets: services.toolWorkspace.resultTargets(handoffItems, services.plugins.catalog, context.outputId, toolId)
    readonly property bool completeTextResult: ResultText.completeResultText(result)
    readonly property string displayedTextResult: completeTextResult ? result.text : ResultText.unicodePreview(result?.text, ResultText.TOOL_TEXT_LIMIT)
    readonly property var textItem: ({ kind: 'text', mimeType: 'text/plain', value: completeTextResult ? result.text : '', compatibleTypes: ['text/plain'] })
    readonly property var textTargets: services.toolWorkspace.resultTargets([textItem], services.plugins.catalog, context.outputId, toolId)
    implicitWidth: 330
    implicitHeight: content.implicitHeight

    function tr(source, args) {
        return typeof root.services.text === 'function' ? root.services.text(source, args) : I18n.english.text(source, args);
    }
    function plural(count, one, other, args) {
        return typeof root.services.plural === 'function' ? root.services.plural(count, one, other, args)
            : I18n.english.plural(count, one, other, args);
    }
    function acceptInput(items, choice) {
        // Explicit result offers do not replace an active job's draft until
        // the user chooses Replace. The old job stays in Activity.
        if ((services.toolWorkspace.pendingInput?.qrExportRevision !== undefined
                || services.toolWorkspace.pendingInput?.resultRevision !== undefined) && running && choice !== 'replace') return false;
        if (running && !jobs) { message = 'Wait for the current job or cancel it.'; return false; }
        // Ordinary drops while a job runs start over. A Spotlight setup is
        // different: preserve the visible draft until explicit Replace/Append,
        // even while its original job continues in Activity.
        const offered = services.toolWorkspace.preset;
        const confirmation = offered?.confirmReplace && offered.toolId === toolId;
        if (confirmation && running && !choice) return false;
        const fresh = running;
        const merged = Files.mergeFiles(fresh && !confirmation ? [] : files, items, accepts,
            fresh && !confirmation ? '' : choice || '');
        if (!merged.ok) {
            if (merged.reason !== 'choose-replace-or-append') message = merged.reason;
            return false;
        }
        // An explicitly chosen Spotlight preset may no longer fit after Append.
        // Leave the draft and preset untouched rather than switching to a different action.
        if (offered?.confirmReplace && offered.toolId === toolId
                && !Files.availableActions(toolId, merged.files).some(action => action.id === offered.actionId)) {
            message = tr('This action is unavailable right now.');
            return false;
        }
        if (fresh) jobId = '';
        setFiles(merged.files);
        // A drop on a quick-action tile arrives with the action (and options) already chosen.
        const preset = services.toolWorkspace.takePreset ? services.toolWorkspace.takePreset(toolId) : null;
        if (preset) {
            if (actions.some(item => item.id === preset.actionId)) selectAction(preset.actionId);
            // The one-step longest-side action must not inherit a prior custom two-dimensional box.
            if (preset.actionId === 'image.resize' && preset.options?.size !== undefined && !preset.options?.mode) setOption('mode', 'side');
            for (const key of Object.keys(preset.options || {})) setOption(key, preset.options[key]);
            // Dropped on a one-step target whose action needs nothing more: it starts at once.
            if (preset.run) Qt.callLater(function() { if (root.check.ok && !root.running) root.start('drop'); });
            else Qt.callLater(function() { if (runButton.enabled) runButton.forceActiveFocus(Qt.OtherFocusReason); });
        }
        return true;
    }
    function setFiles(next) {
        files = next;
        result = null;
        message = '';
        selectAction(Files.pickAction(toolId, files, actionId));
    }
    function removeFile(uri) { setFiles(files.filter(item => item.uri !== uri)); }
    function selectAction(id) {
        if (id === actionId) { save(); return; }
        actionId = id;
        // The choices this action ran with last time come back (Jobs.rememberedOptions).
        const defaults = Object.assign(Files.defaultOptions(action), jobs ? Jobs.rememberedOptions(jobs.jobs, action) : {});
        const kept = {};
        // Options shared by several actions (format, quality) carry over; passwords never do.
        for (const key of Object.keys(defaults)) kept[key] = Object.prototype.hasOwnProperty.call(options, key) && !/password/.test(key) ? options[key] : defaults[key];
        askedOptions = [];
        options = kept;
        result = null;
        save();
    }
    function setOption(id, value) { setOptions({[id]:value}); }
    function setOptions(patch) {
        options = Object.assign({}, options, patch);
        save();
    }
    function choicesFor(option) {
        return option.source === 'ocr-languages' ? Files.languageChoices(languageCodes) : option.choices;
    }
    function start(source) {
        if (!check.ok) { message = check.reason; return; }
        if (running) return;
        const request = Files.requestFor(action, files, options);
        message = '';
        result = null;
        jobId = jobs ? jobs.start({ toolId: toolId, actionId: request.operation, label: action.label, options: request.options,
                inputs: files, timeoutMs: request.timeoutMs, source: source || 'panel' })
            : services.fileTools.run(request.operation, request.inputs, request.options, undefined, request.timeoutMs);
        save();
    }
    function cancel() {
        if (!jobId) return;
        if (jobs) jobs.cancel(jobId);
        else services.fileTools.cancel(jobId);
    }
    // The desktop chooser hides the drawer and delivers through the sidebar; Qt's dialog is the fallback.
    function localizedFilters(filters) { return filters.map(filter => root.tr(filter)); }
    function chooseFiles() {
        if (services.filePicker && context && context.outputId) {
            services.filePicker.pick({ title: root.tr('Choose files'), multiple: true, filters: localizedFilters(Files.dialogFilters[toolId] || []),
                targetId: toolId, choice: files.length ? 'append' : '', outputId: context.outputId });
        } else picker.open();
    }
    readonly property bool picking: !!services.filePicker && services.filePicker.busy
    function finishJob(value) {
        jobId = '';
        if (!value.ok && !value.cancelled && value.reason === 'The image changed; reopen the preview' && actionId === 'image.crop' && editor.item) editor.item.loadFrame();
        if (value.ok) { result = value; message = ''; }
        else { result = null; message = value.cancelled ? value.reason : value.reason || 'The action failed.'; }
        // A helper that needs a password says so: show the field and put the cursor in it.
        const asked = value.ok || value.cancelled ? '' : Files.requestedOption(action, value.reason);
        if (asked) {
            if (askedOptions.indexOf(asked) < 0) askedOptions = askedOptions.concat([asked]);
            focusOption = '';
            focusOption = asked;
        }
        save();
    }
    function save() {
        const stored = {};
        for (const option of (action && action.options) || []) if (option.type !== 'password') stored[option.id] = options[option.id];
        services.toolWorkspace.setDraft(toolId, { files: files, actionId: actionId, options: stored, jobId: jobId, result: result, message: message });
    }
    // Another surface asked for one of this tool's actions (Settings' "Marks on vertical videos").
    function takeRequestedAction() {
        const requested = services.toolWorkspace && services.toolWorkspace.takeRequestedAction ? services.toolWorkspace.takeRequestedAction(toolId, context?.outputId || '',
            {actionId:root.actionId, files:root.files, result:root.result, jobId:root.jobId}) : '';
        if (requested && actions.some(item => item.id === requested)) selectAction(requested);
    }
    Connections {
        target: root.services.toolWorkspace || null
        ignoreUnknownSignals: true
        function onRequestedActionChanged() { root.takeRequestedAction(); }
    }
    function restore() {
        const draft = services.toolWorkspace.draftFor(toolId);
        if (draft && typeof draft === 'object') {
            files = draft.files || [];
            actionId = draft.actionId || '';
            options = Object.assign(Files.defaultOptions(Files.findAction(toolId, actionId)), draft.options || {});
            result = draft.result || null;
            message = draft.message || '';
            const known = jobs && draft.jobId ? jobs.find(draft.jobId) : null;
            const finished = jobs ? (known && !Jobs.isActive(known) && !draft.result && !draft.message ? Jobs.jobResult(known) : null)
                : draft.jobId ? services.fileTools.finished[draft.jobId] : null;
            if (finished) { jobId = draft.jobId; finishJob(finished); }
            else if (jobs ? Jobs.isActive(known) : draft.jobId && services.fileTools.requests[draft.jobId]) jobId = draft.jobId;
        }
        if (!actionId) selectAction(Files.pickAction(toolId, files, ''));
        takeRequestedAction();
        if (Files.actionsFor(toolId).some(item => (item.options || []).some(option => option.source === 'ocr-languages')))
            languageJob = services.fileTools.run('ocr.languages', [], {}, undefined, 15000);
    }
    Component.onCompleted: restore()

    Connections {
        target: root.services.fileTools
        function onJobFinished(requestId, value) {
            if (requestId === root.languageJob) {
                root.languageJob = '';
                root.languageCodes = value.ok ? value.languages || [] : [];
                if (root.languageCodes.length && root.options.language !== undefined && root.languageCodes.indexOf(root.options.language) < 0)
                    root.setOption('language', root.languageCodes[0]);
            } else if (!root.jobs && requestId === root.jobId) root.finishJob(value);
        }
    }
    Connections {
        target: root.jobs
        function onJobFinished(jobId, value) { if (jobId === root.jobId) root.finishJob(value); }
    }
    Connections {
        target: root.services.fileInput || null
        function onCommandFinished(requestId, value) {
            if (requestId !== root.readRequestId) return;
            root.readRequestId = '';
            if (!value.ok) { root.message = value.reason || 'Could not read the selected files.'; return; }
            root.acceptInput(value.items, root.files.length ? 'append' : '');
        }
    }
    FileDialog {
        id: picker
        title: root.tr('Choose files')
        fileMode: FileDialog.OpenFiles
        nameFilters: root.localizedFilters(Files.dialogFilters[root.toolId] || ['All files (*)'])
        onAccepted: {
            const uris = Array.from(selectedFiles).map(value => String(value)).filter(uri => uri.startsWith('file://'));
            if (uris.length && root.services.fileInput) root.readRequestId = root.services.fileInput.readUris(uris, 262144);
        }
    }

    component Caption: PentadText { role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.NoWrap; elide: Text.ElideRight }
    component IconButton: PentadButton {
        property string symbol: ''
        controlHeight: Metrics.controlSmall
        width: Metrics.controlSmall
        iconSource: Qt.resolvedUrl('../../assets/icons/material/' + symbol + '-symbolic.svg')
        iconSize: Metrics.panelIcon
    }
    component FileRow: Item {
        id: fileRow
        required property var entry
        property bool draggable: false
        default property alias trailingItems: trailing.data
        width: parent ? parent.width : 0
        height: 40
        FileThumb {
            id: thumb
            x: 4; width: 32; height: 32
            anchors.verticalCenter: parent.verticalCenter
            services: root.services
            uri: fileRow.entry.uri
            mimeType: fileRow.entry.mimeType || ''
            kind: fileRow.entry.kind || 'file'
            iconSize: Metrics.panelIcon
        }
        FileDragSource {
            enabled: fileRow.draggable
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: size.left }
            services: root.services
            uris: [fileRow.entry.uri]
            onActivated: Qt.openUrlExternally(fileRow.entry.uri)
        }
        PentadText {
            anchors { left: thumb.right; leftMargin: Metrics.space3; right: size.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
            text: fileRow.entry.name; wrapMode: Text.NoWrap; elide: Text.ElideMiddle
            color: Theme.tokens.textStrong
        }
        Caption {
            id: size
            anchors { right: trailing.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
            text: fileRow.entry.kind === 'folder' ? root.tr('Folder · {size}', { size: Files.formatBytes(fileRow.entry.sizeBytes) }) : Files.formatBytes(fileRow.entry.sizeBytes)
            font.features: ({ tnum: 1 })
        }
        Row {
            id: trailing
            anchors { right: parent.right; rightMargin: Metrics.space1; verticalCenter: parent.verticalCenter }
            spacing: Metrics.space1
        }
    }

    Column {
        id: content
        width: root.width
        spacing: Metrics.space3

        // Files
        Item {
            objectName: root.toolId + '-empty'
            visible: !root.files.length
            width: parent.width; height: 72
            ContinuousSurface { anchors.fill: parent; fill: Theme.tokens.surfaceRaised; extent: Metrics.radiusMedium }
            PentadIcon {
                x: 16; anchors.verticalCenter: parent.verticalCenter
                source: Qt.resolvedUrl('../../assets/icons/material/tools/input-symbolic.svg')
                pixelSize: Metrics.statusIcon; color: Theme.tokens.textMuted
            }
            PentadText {
                anchors { left: parent.left; leftMargin: 48; right: choose.left; rightMargin: Metrics.space2; verticalCenter: parent.verticalCenter }
                text: root.tr('Drop files here'); color: Theme.tokens.textStrong; wrapMode: Text.NoWrap; elide: Text.ElideRight
            }
            PentadButton {
                id: choose
                objectName: root.toolId + '-choose'
                anchors { right: parent.right; rightMargin: Metrics.space4; verticalCenter: parent.verticalCenter }
                text: root.tr('Choose'); pending: !!root.readRequestId || root.picking
                onClicked: root.chooseFiles()
            }
        }
        Column {
            visible: root.files.length > 0
            width: parent.width
            spacing: 0
            Repeater {
                model: root.files.slice(0, 6)
                delegate: FileRow {
                    id: inputRow
                    required property var modelData
                    entry: modelData
                    IconButton {
                        symbol: 'media/close'
                        accessibleName: root.tr('Remove {name}', { name: inputRow.entry.name })
                        requestedEnabled: !root.running
                        background: ContinuousSurface { fill: parent.hovered || parent.visualFocus ? Theme.tokens.surfaceOverlay : 'transparent'; extent: height / 2 }
                        onClicked: root.removeFile(inputRow.entry.uri)
                    }
                }
            }
            Item {
                width: parent.width; height: Metrics.controlMedium
                Caption {
                    anchors { left: parent.left; leftMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                    text: (root.files.length > 6 ? '+' + (root.files.length - 6) + ' more · ' : '')
                        + root.files.length + (root.files.length === 1 ? ' file · ' : ' files · ')
                        + Files.formatBytes(root.files.reduce((sum, item) => sum + Math.max(0, item.sizeBytes), 0))
                    font.features: ({ tnum: 1 })
                }
                Row {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    spacing: Metrics.space1
                    PentadButton { text: root.tr('Add'); variant: 'quiet'; leadingIcon: Qt.resolvedUrl('../../assets/icons/material/media/add-symbolic.svg'); controlHeight: Metrics.controlSmall; requestedEnabled: !root.running; pending: !!root.readRequestId || root.picking; onClicked: root.chooseFiles() }
                    PentadButton { objectName: root.toolId + '-clear'; text: root.tr('Clear'); variant: 'quiet'; controlHeight: Metrics.controlSmall; requestedEnabled: !root.running; onClicked: root.setFiles([]) }
                }
            }
        }

        // Action: the file on a stage that already shows the outcome, the actions on a dial
        // under it. Each choice of the action is then one segmented control, so the panel holds
        // a single accent action instead of a cloud of equal chips.
        ActionStage {
            objectName: root.toolId + '-actions'
            visible: root.files.length > 0 || root.actions.length > 1
            width: parent.width
            services: root.services
            files: root.files
            actions: root.actions
            actionId: root.actionId
            options: root.options
            interactive: !root.running
            staged: root.outputs.length === 0 && !root.geometryAction
            onPicked: function(id) { root.selectAction(id); }
        }
        Repeater {
            // Not bound to the values: a field typed into must not be rebuilt under the cursor.
            model: Files.shownOptions(root.action, root.askedOptions)
            delegate: Column {
                id: optionBlock
                required property var modelData
                visible: Files.optionShown(modelData, root.options)
                width: content.width
                spacing: Metrics.space1
                Caption { text: root.tr(optionBlock.modelData.label) }
                PentadSegmented {
                    readonly property var choices: optionBlock.modelData.type === 'choice' ? root.choicesFor(optionBlock.modelData) : []
                    visible: choices.length > 0 && choices.length <= 6
                    objectName: root.toolId + '-option-' + optionBlock.modelData.id
                    width: parent.width
                    segmentMinimumWidth: 40
                    fill: Theme.tokens.surfaceRaised
                    enabled: !root.running
                    accessibleName: root.tr(optionBlock.modelData.label)
                    options: choices.map(item => ({ value: item.id, label: root.tr(item.text) }))
                    value: root.options[optionBlock.modelData.id]
                    onActivated: function(value) { root.setOption(optionBlock.modelData.id, value); }
                }
                PentadComboBox {
                    readonly property var choices: optionBlock.modelData.type === 'choice' ? root.choicesFor(optionBlock.modelData) : []
                    visible: choices.length > 6
                    width: parent.width
                    implicitHeight: Metrics.controlMedium
                    fill: Theme.tokens.surfaceRaised
                    enabled: !root.running
                    textRole: 'text'
                    model: choices.map(item => ({ id: item.id, text: root.tr(item.text) }))
                    currentIndex: Math.max(0, choices.findIndex(item => item.id === root.options[optionBlock.modelData.id]))
                    onActivated: function(index) { if (choices[index]) root.setOption(optionBlock.modelData.id, choices[index].id); }
                }
                Caption {
                    visible: optionBlock.modelData.source === 'ocr-languages' && !root.languageCodes.length && !root.languageJob
                    text: root.tr('No OCR languages are installed')
                    color: Theme.tokens.error
                }
                PentadTextField {
                    id: optionField
                    visible: optionBlock.modelData.type !== 'choice'
                    objectName: root.toolId + '-option-' + optionBlock.modelData.id
                    width: parent.width
                    placeholderText: optionBlock.modelData.placeholder ? root.tr(optionBlock.modelData.placeholder) : ''
                    echoMode: optionBlock.modelData.type === 'password' ? TextInput.Password : TextInput.Normal
                    enabled: !root.running
                    text: root.options[optionBlock.modelData.id] || ''
                    onTextEdited: root.setOption(optionBlock.modelData.id, text)
                    Keys.onReturnPressed: root.start()
                    Keys.onEnterPressed: root.start()
                    Component.onCompleted: if (root.focusOption === optionBlock.modelData.id) Qt.callLater(forceActiveFocus)
                    Connections {
                        target: root
                        function onFocusOptionChanged() { if (root.focusOption === optionBlock.modelData.id) optionField.forceActiveFocus(); }
                    }
                }
            }
        }

        Loader {
            id: editor
            width: content.width
            visible: active
            active: root.geometryAction && root.files.length > 0
            sourceComponent: ImageGeometryEditor {
                cropping: root.actionId === 'image.crop'
                files: root.files; fileTools: root.services.fileTools; options: root.options; translate: root.tr
                enabled: !root.running
                onEdited: patch => root.setOptions(patch)
            }
        }

        // Where the marks of a vertical video go (the game hub's clips use the same places).
        VideoMarksEditor {
            objectName: root.toolId + '-marks'
            visible: root.actionId === 'media.vertical' && root.options.marks !== 'off' && !!root.services.videoMarks
            width: content.width
            services: root.services
            fit: root.options.fit || 'crop'
            file: root.files.length ? root.files[0] : null
            title: root.options.title || ''
            interactive: !root.running
        }

        // Run
        Row {
            spacing: Metrics.space2
            PentadButton {
                id: runButton
                objectName: root.toolId + '-run'
                text: root.running ? root.tr('Cancel') : Files.runLabel(root.action, root.files.length, root.tr)
                requestedEnabled: root.running || root.check.ok
                // The one primary of the panel while there is something to start. Once a result
                // is shown its Open takes that place, and Cancel backs out quietly.
                variant: root.running ? 'quiet' : root.outputs.length > 0 ? 'secondary' : 'primary'
                width: root.running ? implicitWidth : content.width
                leadingIcon: root.running ? Qt.resolvedUrl('../../assets/icons/material/media/close-symbolic.svg') : ''
                onClicked: root.running ? root.cancel() : root.start()
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
            }
            PentadLoadingIndicator {
                anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 24
                running: root.running
                visible: running
                Accessible.name: root.tr('Working')
            }
            Caption {
                objectName: root.toolId + '-status'
                anchors.verticalCenter: parent.verticalCenter
                visible: root.running
                text: root.status
                color: Theme.tokens.text
            }
        }

        // Result: the output is the card (ResultCard), and several outputs are listed under it.
        ResultCard {
            id: resultCard
            objectName: root.toolId + '-result'
            width: parent.width
            services: root.services
            result: root.result
            handoffTargets: root.handoffTargets
            onUseElsewhere: root.services.toolWorkspace.offerResult(root.handoffItems, root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, root.toolId)
            onDismissed: { root.result = null; root.save(); }
        }
        Caption {
            objectName: root.toolId + '-summary'
            visible: root.outputs.length > 0 && !!(root.result && root.result.summary)
            width: parent.width
            text: root.result && root.result.summary || ''
            wrapMode: Text.NoWrap; elide: Text.ElideRight
            font.features: ({ tnum: 1 })
        }
        Column {
            objectName: root.toolId + '-outputs'
            visible: root.outputs.length > 1
            width: parent.width
            spacing: 0
            Repeater {
                model: root.outputs.length > 1 ? root.outputs.slice(0, 8) : []
                delegate: FileRow {
                    id: outputRow
                    required property var modelData
                    entry: modelData
                    draggable: true
                    IconButton {
                        symbol: 'tools/folder-open'; accessibleName: root.tr('Show in folder')
                        onClicked: Qt.openUrlExternally(Files.parentUri(outputRow.entry.uri))
                    }
                }
            }
        }
        // A job that made no file but has something to say (a summary): Done and that line.
        Item {
            objectName: root.toolId + '-done'
            visible: root.outputs.length === 0 && !!(root.result && root.result.summary && !root.result.text)
            width: parent.width
            implicitHeight: Metrics.controlLarge
            ContinuousSurface { anchors.fill: parent; fill: Theme.tokens.surfaceRaised; extent: Metrics.radiusCard }
            Row {
                anchors { left: parent.left; leftMargin: Metrics.space3; right: parent.right; rightMargin: Metrics.space3; verticalCenter: parent.verticalCenter }
                spacing: Metrics.space2
                Rectangle {
                    width: Metrics.exposedIcon; height: width; radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.tokens.success
                    PentadIcon { anchors.centerIn: parent; source: Qt.resolvedUrl('../../assets/icons/material/controls/check-symbolic.svg'); pixelSize: Metrics.panelIcon; color: Theme.tokens.surface }
                }
                PentadText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, parent.width - x)
                    text: root.result && root.result.summary || ''
                    wrapMode: Text.NoWrap; elide: Text.ElideRight
                    font.features: ({ tnum: 1 })
                }
            }
        }
        Column {
            visible: !!(root.result && root.result.text)
            width: parent.width
            spacing: Metrics.space2
            PentadText {
                objectName: root.toolId + '-text-summary'
                visible: !!(root.result && root.result.summary)
                width: parent.width
                text: root.result && root.result.summary || ''
                role: 'caption'
                color: root.result && root.result.match === false ? Theme.tokens.error : root.result && root.result.match ? Theme.tokens.accent : Theme.tokens.textMuted
                wrapMode: Text.Wrap
            }
            PentadScrollView {
                width: parent.width
                height: Math.min(200, Math.max(72, resultText.implicitHeight))
                contentWidth: availableWidth
                TextArea {
                    id: resultText
                    objectName: root.toolId + '-text'
                    readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap
                    text: root.displayedTextResult
                    color: Theme.tokens.text
                    font.family: Theme.tokens.fontFamily; font.pixelSize: Metrics.textBody
                    background: Rectangle { color: Theme.tokens.surfaceRaised; radius: Metrics.radiusSmall }
                }
            }
            PentadText {
                visible: !root.completeTextResult
                width: parent.width
                text: root.tr('Only a text preview is available.')
                role: 'caption'
                color: Theme.tokens.textMuted
                wrapMode: Text.Wrap
            }
            Row {
                spacing: Metrics.space2
                PentadButton { text: root.tr(root.completeTextResult ? 'Copy' : 'Copy preview'); onClicked: { resultText.selectAll(); resultText.copy(); resultText.deselect(); } }
                PentadButton {
                    text: root.tr('Use in another tool')
                    visible: root.textTargets.length > 0
                    onClicked: root.services.toolWorkspace.offerResult([root.textItem], root.services.plugins.catalog, root.services.plugins.revision, root.context.outputId, root.toolId)
                }
            }
        }
        PentadText {
            objectName: root.toolId + '-message'
            visible: !!root.message
            width: parent.width
            text: root.message ? root.tr(root.message) : ''
            role: 'caption'
            color: root.message === 'Canceled' ? Theme.tokens.textMuted : Theme.tokens.error
            wrapMode: Text.Wrap
        }
    }
}
