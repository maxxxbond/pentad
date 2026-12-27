pragma ComponentBehavior: Bound
import QtQuick
import qs.components
import qs.theme
import '../../logic/image-geometry.mjs' as Geo

Column {
    id: root
    required property bool cropping
    required property var files
    required property var fileTools
    required property var options
    required property var translate
    signal edited(var patch)
    spacing: Metrics.space2
    readonly property string uri: files.length === 1 ? files[0].uri : ''
    readonly property string identity: (cropping ? 'crop|' : 'resize|') + uri
    property string frameRequest: ''
    property string requestedIdentity: ''
    property var frame: null
    property string failure: ''
    property bool complete: false
    property bool linked: false
    property string ratioName: 'free'
    property string ratioW: '3'
    property string ratioH: '2'
    readonly property real ratio: ratioName === 'free' ? 0 : ratioName === 'custom'
        ? Geo.pixels(ratioW) && Geo.pixels(ratioH) ? Number(ratioW) / Number(ratioH) : 0
        : Number(ratioName.split(':')[0]) / Number(ratioName.split(':')[1])
    readonly property int iw: frame ? frame.width : 0
    readonly property int ih: frame ? frame.height : 0
    readonly property bool validFrame: !!frame && requestedIdentity === identity
    readonly property var box: validFrame && options.sourceStamp === frame.sourceStamp && Number(options.cropWidth) > 0
        ? ({x:Number(options.x), y:Number(options.y), w:Number(options.cropWidth), h:Number(options.cropHeight)}) : null
    readonly property bool readyToCrop: validFrame && !!box && canvas.ready === Image.Ready
        && (ratioName !== 'custom' || ratio > 0) && cropW.acceptableInput && cropH.acceptableInput
    readonly property string mode: options.mode || 'side'
    readonly property bool narrow: width < 310
    readonly property var ratioOptions: ['free','1:1','4:3','16:9','9:16','custom'].map(s => ({value:s,
        label:s === 'free' ? root.tr('Free') : s === 'custom' ? root.tr('Other') : s,
        description:s === 'custom' ? root.tr('Custom ratio') : ''}))
    readonly property var output: Geo.outputSize(cropping ? 'image.crop' : 'image.resize', options, iw, ih)
    function tr(s, args) { return translate(s, args); }
    function loadFrame() {
        const old = frameRequest;
        frameRequest = ''; requestedIdentity = ''; frame = null; failure = ''; linked = false; ratioName = 'free';
        if (old) fileTools.cancel(old);
        if (!uri) return;
        requestedIdentity = identity;
        frameRequest = fileTools.run('image.frame', [uri], {preview:cropping}, undefined, 90000);
    }
    function setRect(r) { if (frame) edited(Geo.optionsForRect(r, frame.sourceStamp)); }
    function reframe() { if (iw && ih && (ratioName !== 'custom' || ratio > 0)) setRect(Geo.centered(iw, ih, ratio)); }
    function setDimension(axis, value) {
        const patch = {}; patch[axis] = value;
        if (linked && validFrame && Geo.pixels(value)) {
            const peer = axis === 'width' ? 'height' : 'width';
            patch[peer] = String(Math.max(1, Math.round(Number(value) * (axis === 'width' ? ih/iw : iw/ih))));
        }
        edited(patch);
    }
    function chooseMode(value) {
        const patch = {mode:value};
        if (value !== 'side' && (!Geo.pixels(options.width) || !Geo.pixels(options.height))) {
            const side = Geo.pixels(options.size) ? Number(options.size) : 1280;
            patch.width = String(value === 'fit' && iw && ih ? Math.max(1, Math.round(side * iw / Math.max(iw, ih))) : side);
            patch.height = String(value === 'fit' && iw && ih ? Math.max(1, Math.round(side * ih / Math.max(iw, ih))) : side);
        }
        edited(patch);
    }
    onIdentityChanged: if (complete) loadFrame()
    Component.onCompleted: { complete = true; loadFrame(); }
    Component.onDestruction: if (frameRequest && fileTools) fileTools.cancel(frameRequest)
    Connections {
        target: root.fileTools
        function onJobFinished(id, value) {
            if (id !== root.frameRequest || root.requestedIdentity !== root.identity) return;
            root.frameRequest = '';
            if (!value.ok || !value.width || !value.height || !value.sourceStamp || (root.cropping && !value.preview)) {
                root.failure = value.reason || 'Preview unavailable'; return;
            }
            root.frame = value;
            if (root.cropping) root.setRect(Geo.centered(root.iw, root.ih, 0, .8));
        }
    }

    component Label: PentadText {
        role: 'caption'; color: Theme.tokens.textMuted
        font.features: ({ tnum: 1 }); wrapMode: Text.Wrap
    }
    component NumberField: PentadTextField {
        id: numeric
        property int ceiling: Geo.MAX_EDGE
        property int floorValue: 1
        height: Metrics.controlLarge
        inputMethodHints: Qt.ImhDigitsOnly
        validator: IntValidator { bottom: numeric.floorValue; top: numeric.ceiling; locale: 'C' }
        selectByMouse: true
        font.features: ({ tnum: 1 })
    }
    component Segments: PentadSegmented {
        width: root.width; fill: Theme.tokens.surfaceRaised
        segmentMinimumWidth: 32
    }
    Segments {
        visible: !root.cropping
        objectName: 'image-resize-mode'
        accessibleName: root.tr('Resize mode')
        value: root.mode
        options: [{value:'side',label:root.narrow ? root.tr('Edge') : root.tr('Longest side'),description:root.tr('Longest side')},
            {value:'fit',label:root.narrow ? root.tr('Fit') : root.tr('Fit inside'),description:root.tr('Fit inside')},
            {value:'fill',label:root.narrow ? root.tr('Fill') : root.tr('Fill & crop'),description:root.tr('Fill & crop')}]
        onActivated: value => root.chooseMode(value)
    }
    Row {
        visible: !root.cropping && root.mode === 'side'
        width: root.width; spacing: Metrics.space2
        NumberField {
            objectName: 'image-longest-side'
            width: parent.width - unit.implicitWidth - parent.spacing
            accessibleName: root.tr('Longest side in pixels')
            placeholderText: root.options.size === '50%' ? root.tr('Half size') : root.tr('Custom size')
            text: root.options.size === '50%' ? '' : String(root.options.size ?? '')
            error: !acceptableInput && root.options.size !== '50%' && !activeFocus
            onTextEdited: root.edited({size:text})
        }
        Label { id: unit; anchors.verticalCenter: parent.verticalCenter; text: 'px' }
    }
    PentadComboBox {
        visible: root.narrow && !root.cropping && root.mode === 'side'
        width: root.width; implicitHeight: Metrics.controlMedium
        objectName: 'image-resize-presets-narrow'; Accessible.name: root.tr('Size presets')
        textRole: 'label'; model: Geo.presets.map(s => ({value:s,label:s === '50%' ? root.tr('Half') : s}))
        currentIndex: Geo.presets.indexOf(String(root.options.size))
        displayText: currentIndex < 0 ? root.tr('Size presets') : model[currentIndex].label
        onActivated: index => { if (index >= 0) root.edited({size:Geo.presets[index]}); }
    }
    Segments {
        visible: !root.narrow && !root.cropping && root.mode === 'side'
        objectName: 'image-resize-presets'
        accessibleName: root.tr('Size presets')
        options: Geo.presets.map(s => ({value:s, label:s === '50%' ? root.tr('Half') : s}))
        value: String(root.options.size ?? '')
        onActivated: value => root.edited({size:value})
    }
    Row {
        visible: !root.cropping && root.mode !== 'side'
        width: root.width; spacing: Metrics.space2
        NumberField {
            objectName: 'image-resize-width'
            width: (parent.width - lock.width - 3 * parent.spacing - times.implicitWidth) / 2
            accessibleName: root.tr('Width in pixels'); placeholderText: root.tr('Width')
            text: String(root.options.width ?? ''); error: !acceptableInput && !activeFocus
            onTextEdited: root.setDimension('width', text)
        }
        Label { id: times; anchors.verticalCenter: parent.verticalCenter; text: '×' }
        NumberField {
            objectName: 'image-resize-height'
            width: (parent.width - lock.width - 3 * parent.spacing - times.implicitWidth) / 2
            accessibleName: root.tr('Height in pixels'); placeholderText: root.tr('Height')
            text: String(root.options.height ?? ''); error: !acceptableInput && !activeFocus
            onTextEdited: root.setDimension('height', text)
        }
        PentadButton {
            id: lock; objectName: 'image-resize-link'
            width: Metrics.controlLarge; controlHeight: Metrics.controlLarge
            accessibleName: root.tr('Link dimensions to source proportions')
            variant: root.linked ? 'primary' : 'secondary'
            iconSource: Qt.resolvedUrl('../../assets/icons/material/tools/' + (root.linked ? 'lock' : 'lock-open') + '-symbolic.svg')
            requestedEnabled: root.validFrame
            onClicked: {
                root.linked = !root.linked;
                if (root.linked) root.setDimension('width', root.options.width || String(root.iw));
            }
        }
    }
    Label {
        width: root.width; visible: !root.cropping && root.mode !== 'side'
        text: root.mode === 'fill' ? root.tr('Center crop to fill. Never enlarged.') : root.tr('Keep the whole image. Never enlarged.')
    }
    Label { visible: !root.cropping && root.files.length > 1; width: root.width; text: root.tr('Crop one image at a time; resize applies to all.') }
    ImageCropCanvas {
        id: canvas; objectName: 'image-crop-canvas'
        visible: root.cropping && root.validFrame
        width: root.width; height: implicitHeight
        sourceW: root.iw; sourceH: root.ih; preview: root.frame && root.frame.preview || ''
        box: root.box; ratio: root.ratio; translate: root.translate
        onFramed: rectangle => root.setRect(rectangle)
    }
    Row {
        visible: root.cropping && (root.failure || (root.frame && canvas.ready === Image.Error) || root.frameRequest)
        width: root.width; spacing: Metrics.space2
        Label {
            width: parent.width - (retry.visible ? retry.width + parent.spacing : 0); anchors.verticalCenter: parent.verticalCenter
            text: root.frameRequest ? root.tr('Loading preview…') : root.tr(root.failure || 'Preview unavailable')
        }
        PentadButton {
            id: retry; visible: !root.frameRequest; text: root.tr('Retry'); variant: 'quiet'
            onClicked: root.loadFrame()
        }
    }
    PentadComboBox {
        visible: root.narrow && root.cropping && root.validFrame
        width: root.width; implicitHeight: Metrics.controlMedium
        objectName: 'image-crop-ratios-narrow'; Accessible.name: root.tr('Aspect ratio')
        textRole: 'label'; model: root.ratioOptions
        currentIndex: root.ratioOptions.findIndex(item => item.value === root.ratioName)
        onActivated: index => { if (index >= 0) { root.ratioName = root.ratioOptions[index].value; root.reframe(); } }
    }
    Segments {
        visible: !root.narrow && root.cropping && root.validFrame
        objectName: 'image-crop-ratios'; accessibleName: root.tr('Aspect ratio')
        options: root.ratioOptions
        value: root.ratioName
        onActivated: function(value) { root.ratioName = value; root.reframe(); }
    }
    Row {
        visible: root.cropping && root.validFrame && root.ratioName === 'custom'
        width: root.width; spacing: Metrics.space2
        NumberField {
            objectName: 'image-ratio-width'; width: (parent.width - sep.implicitWidth - 2*parent.spacing)/2
            accessibleName: root.tr('Ratio width'); placeholderText: root.tr('Ratio width'); text: root.ratioW
            onTextEdited: { root.ratioW = text; root.reframe(); }
        }
        Label { id: sep; anchors.verticalCenter: parent.verticalCenter; text: ':' }
        NumberField {
            objectName: 'image-ratio-height'; width: (parent.width - sep.implicitWidth - 2*parent.spacing)/2
            accessibleName: root.tr('Ratio height'); placeholderText: root.tr('Ratio height'); text: root.ratioH
            onTextEdited: { root.ratioH = text; root.reframe(); }
        }
    }
    Row {
        visible: root.cropping && root.validFrame
        width: root.width; spacing: Metrics.space2
        NumberField {
            id: cropW; objectName: 'image-crop-width'; ceiling: Math.max(1,root.iw)
            width: (parent.width - reset.width - multiply.implicitWidth - 3*parent.spacing)/2
            accessibleName: root.tr('Crop width in pixels'); text: root.box ? String(root.box.w) : ''
            onEditingFinished: if (acceptableInput && root.box) root.setRect(Geo.dimensions(root.box, 'w', Number(text), root.iw, root.ih, root.ratio))
        }
        Label { id: multiply; anchors.verticalCenter: parent.verticalCenter; text: '×' }
        NumberField {
            id: cropH; objectName: 'image-crop-height'; ceiling: Math.max(1,root.ih)
            width: (parent.width - reset.width - multiply.implicitWidth - 3*parent.spacing)/2
            accessibleName: root.tr('Crop height in pixels'); text: root.box ? String(root.box.h) : ''
            onEditingFinished: if (acceptableInput && root.box) root.setRect(Geo.dimensions(root.box, 'h', Number(text), root.iw, root.ih, root.ratio))
        }
        PentadButton {
            id: reset; objectName: 'image-crop-reset'; text: root.tr('Reset'); variant: 'quiet'
            onClicked: { root.ratioName = 'free'; root.reframe(); }
        }
    }
    Row {
        visible: root.cropping && root.validFrame
        width: root.width; spacing: Metrics.space2
        Label { id: cap; anchors.verticalCenter: parent.verticalCenter; text: root.tr('Output edge'); }
        NumberField {
            objectName: 'image-crop-output-edge'
            width: Math.max(0, parent.width - cap.implicitWidth - parent.spacing)
            accessibleName: root.tr('Output longest side in pixels (optional)')
            placeholderText: root.tr('Original crop size'); text: String(root.options.outputSize ?? '')
            onTextEdited: root.edited({outputSize:text})
        }
    }
    Label {
        visible: root.validFrame && !!root.output; width: root.width
        text: root.output ? root.tr('{iw} × {ih} → {w} × {h} px', {iw:root.iw,ih:root.ih,w:root.output[0],h:root.output[1]}) : ''
        color: Theme.tokens.text
    }
}
