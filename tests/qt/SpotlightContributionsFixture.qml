pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import qs.shell as Shell
import qs.services as Services

Rectangle {
    id: screen
    width: 720; height: 360
    focus: true
    Keys.onPressed: event => {
        if ([Qt.Key_Return, Qt.Key_Enter].includes(event.key)) {
            if (!fixtureController.enterKey(event.modifiers, event.isAutoRepeat)) fixtureHost.normalLaunches++;
        } else if (event.key === Qt.Key_Tab && fixtureHost.page === 'results') { fixtureHost.actionIndex = 0; fixtureHost.page = 'actions'; }
        else if (event.key === Qt.Key_Down && fixtureHost.page === 'actions') fixtureHost.actionIndex = Math.min(fixtureHost.actionIndex + 1, fixtureHost.actions.length - 1);
        else if (event.key === Qt.Key_Escape) fixtureHost.page = 'results';
        else return;
        event.accepted = true;
    }
    color: Theme.tokens.surface
    property alias safe: fixtureServices.safeMode
    property alias preview: fixtureServices.preview
    property alias granted: registry.granted
    property alias revision: registry.revision
    property alias selected: fixtureHost.selectedIndex
    property alias fileMode: fixtureHost.fileMode
    property alias attempts: registry.calls
    property alias profiles: fixtureHost.profileCalls
    property alias details: registry.lastContext
    property alias launches: fixtureHost.normalLaunches
    property alias menuOpen: menu.visible
    property alias status: fixtureHost.status
    property alias error: fixtureHost.error
    function finish(owner, id, ok) { registry.actionFinished(owner,id,ok,'private worker text'); }
    function chooseSelected() { return fixtureController.choose(fixtureController.rowsFor(fixtureHost.selectedResult)[0]); }
    QtObject {
        id: registry
        property int revision: 1
        property bool granted: false
        // The real extension registry publishes a new policy revision when grants change.
        // A test double that changes only a private bool leaves the merged display cache stale.
        onGrantedChanged: ++revision
        property int calls: 0
        property string lastContext: ''
        signal actionFinished(string ownerId, string actionId, bool ok, string reason)
        function actionsFor(surface, kind) {
            if (!granted || surface !== 'spotlight.result') return [];
            const a = {ownerId:'example.inspector',actionId:'describe',title:'Inspect selection',ownerName:'App Inspector',
                icon:'code',fields:[kind === 'app' ? 'desktopId' : 'path'],revision:String(revision % 10).repeat(64)};
            const b = {ownerId:'example.notebook',actionId:'note',title:'Add a note',ownerName:'Notebook',icon:'edit',
                fields:[],revision:'d'.repeat(64)};
            return [b,a];
        }
        function invokeAction(ownerId, actionId, context, rev) {
            if (!granted || !actionsFor('spotlight.result',context.kind).some(a => a.ownerId === ownerId && a.actionId === actionId && a.revision === rev)) return false;
            lastContext = JSON.stringify(context);
            calls++;
            return true;
        }
    }
    QtObject {
        id: fixtureServices
        property bool safeMode: false
        property bool preview: false
        readonly property var plugins: ({extensions: registry})
        function text(s,args) { return s.replace('{extension}', args?.extension || ''); }
    }
    QtObject {
        id: fixtureHost
        property bool visible: true
        property bool pending: false
        property bool choosingWindowsFor: false
        property bool fileMode: false
        property bool launchProfilesEnabled: true
        property int actionIndex: 0
        readonly property var actions: fixtureController.rowsFor(selectedResult)
        function chooseMenuAction(row) { return fixtureController.choose(row); }
        property int profileCalls: 0
        property int normalLaunches: 0
        readonly property var launchLinks: ({routes:{revision: 'r1'}})
        property string page: 'results'
        property string status: ''
        property string error: ''
        property int selectedIndex: 0
        readonly property var results: fileMode ? [
            {id:'file-/demo/drawing.svg',category:'file',title:'drawing.svg', preview:{type:'file',kind:'image',path:'/demo/drawing.svg'},
             actions:[{id:'open-file',data:{path:'/demo/drawing.svg'}}]}]
            : ['org.example.Notes.desktop','org.example.Maps.desktop'].map((id,i)=>({
                id:'app-'+id,category:'app',title:i?'Maps':'Notes', actions:[{id:'launch-app', data:{desktopId:id}}],
                subtitle:'must not leave the shell'}))
        readonly property var selectedResult: results[selectedIndex] || null
        readonly property var session: ({token:()=>({session:1,revision:1}), current:()=>true})
        function showLaunchProfiles() { profileCalls++; page='launch-profiles'; return true; }
    }
    Services.SpotlightContributions { id: fixtureController; host: fixtureHost; services: fixtureServices }
    PentadText { x: 16; y: 12; text: 'Spotlight'; role: 'section'; color: Theme.tokens.text }
    Rectangle {
        id: resultRow
        x: 12; y: 48; width: parent.width - 24; height: 44
        radius: Metrics.radiusRow; color: Theme.tokens.layerSelected
        TapHandler { onTapped: fixtureHost.normalLaunches++ }
        PentadText { x: 12; anchors.verticalCenter: parent.verticalCenter; text: fixtureHost.results[0].title; color: Theme.tokens.text }
        Shell.SpotlightContributionStrip {
            id: strip
            anchors.right: more.left; anchors.rightMargin: Metrics.space1; anchors.verticalCenter: parent.verticalCenter
            controller: fixtureController; result: fixtureHost.results[0]; resultIndex: 0
            revealed: true; capacity: resultRow.width >= 396 ? 2 : 1
        }
        ToolButton {
            id: more
            objectName: 'more'; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: '⋯'; onClicked: { fixtureHost.selectedIndex = 0; fixtureHost.page = 'actions'; }
        }
    }
    Shell.SpotlightActionList {
        id: menu
        visible: fixtureHost.page === 'actions'
        x: Math.max(12, screen.width - 300); y: 102; width: Math.min(screen.width - 24, 288); height: 172
        model: visible ? fixtureController.rowsFor(fixtureHost.selectedResult) : []
        currentIndex: fixtureHost.actionIndex; keyLabel: s=>s; services: fixtureServices
        capture: row=>fixtureController.arm(row,fixtureHost.selectedIndex,false)
        onChosen: receipt=>fixtureController.invoke(receipt)
    }
    function resetPage() { fixtureHost.page='results'; }
}
