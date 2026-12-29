import QtQuick
import qs.theme
import qs.components
import qs.features.sidebar
import '../logic/i18n.mjs' as I18n
Rectangle {
 id: root
 property var scene
 property string title: ''
 readonly property alias tool: fileTool
 color: Theme.tokens.surface
 Component.onCompleted: Theme.config = ({appearance:'dark',accent:'#869677',fontFamily:'Geist',reducedMotion:true})
 QtObject {
  id: services
  function text(source,args) { return I18n.english.text(source,args) }
  function plural(count,one,other,args) { return I18n.english.plural(count,one,other,args) }
  property var plugins: ({catalog:[]})
  property var videoMarks: null
  property var toolPreviews: ({metadata: root.scene.previews, want: function(uris) {}})
  property QtObject toolWorkspace: QtObject {
   property int exports: 0
   function draftFor(id) { return root.scene.draft }
   function setDraft(id, data) { }
  }
  property QtObject fileTools: QtObject {
   signal jobFinished(string requestId,var value)
   property var finished: ({})
   property var requests: ({})
   property int counter: 0
   function run(operation, inputs, options, arg, timeout) {
     const id = 'fixture-'+(++counter);
     if (operation === 'ocr.languages') Qt.callLater(()=>jobFinished(id,{ok:true,languages:['eng']}));
     else if (operation === 'image.frame') Qt.callLater(()=>jobFinished(id,root.scene.frame));
     return id;
   }
   function cancel(id) {}
  }
 }
 Column {
  id: layout
  x: 20; y: 20
  width: parent.width - 40; spacing: 16
  PentadText { text: root.title; role: 'section'; color: Theme.tokens.textStrong }
  FileToolView {
   id: fileTool;objectName: "actual-file-tool"
   width: parent.width; height: implicitHeight
   services: services
   instanceId: 'fixture-actual-tool'; context: ({}); settings: ({})
   toolId: root.scene.toolId; accepts: root.scene.toolId === 'pentad.pdf' ? ['application/pdf'] : ['image/*']
  }
 }
}
