import QtQuick
import qs.theme
import qs.components
import qs.features.sidebar

Rectangle {
    id: root
    width: 390; height: 690
    color: Theme.tokens.surface
    property alias tool: converter
    function add(uri, name, size) {
        converter.acceptInput([{kind:'file', uri:uri, name:name, mimeType:'image/png',sizeBytes:size,compatibleTypes:['image/png']}], 'replace');
    }
    function presetSize(uri,size) {
        api.toolWorkspace.next = {actionId:'image.resize',options:{size:'1920'},run:false};
        root.add(uri,'Courtyard.png',size);
    }
    function select(id) { converter.selectAction(id); }
    function optionsJSON() { return JSON.stringify(converter.options); }
    function resultJSON() { return JSON.stringify(converter.result || {}); }
    function maxY() { return converter.y + converter.implicitHeight; }
    QtObject {
        id: api
        function text(source,args) { return String(source).replace(/\{(\w+)\}/g,(all,k)=>args && args[k] !== undefined ? String(args[k]) : all); }
        property QtObject toolWorkspace: QtObject {
            property var next: null
            function takePreset(id) { const result = next; next = null; return result; }
            function draftFor(id) { return null; }
            function setDraft(id, data) {}
        }
        property QtObject plugins: QtObject { property var catalog: [] }
        property QtObject fileTools: QtObject {
            property int serial: 0
            property var cancelled: ({})
            signal jobFinished(string request, var result)
            function cancel(id) { cancelled[id] = true; }
            function run(op, inputs, options, text, timeout) {
                const id = 'test-' + (++serial);
                Qt.callLater(function() {
                    if (cancelled[id]) { jobFinished(id,{ok:false,cancelled:true}); return; }
                    const result = backend.execute(JSON.stringify({operation:op,inputs:inputs,options:options}));
                    jobFinished(id,JSON.parse(result));
                });
                return id;
            }
        }
    }
    Component.onCompleted: Theme.resolve({appearance:'dark',accent:'#8ba46d',fontFamily:'Geist',reducedMotion:true})
    PentadText { x: 16; y: 16; text: 'Image converter'; role: 'title'; color: Theme.tokens.textStrong }
    FileToolView {
        id: converter
        x: 16; y: 54; width: root.width - 32
        instanceId: 'image-fixture'; context: ({}); settings: ({}); services: api
        toolId: 'pentad.images'; accepts: ['image/*']
    }
}
