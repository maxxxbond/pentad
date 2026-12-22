pragma ComponentBehavior: Bound
import QtQuick
import qs.theme
import qs.features.calendar

Item {
    id: scene
    width: 1160
    height: 710
    property alias workspace: workspace
    property alias organizer: organizer
    readonly property var design: ({uid:"e1",localUid:"e1",title:"Design review",start:"2026-12-21T10:00:00Z",end:"2026-12-21T11:30:00Z",
        allDay:false,sourceId:"pentad-local",color:"#52718b",editable:true,repeat:"weekly",reminderMinutes:15,note:"Review the calendar handoff and agree on the next release."})
    readonly property var remote: ({uid:"r2",title:"Release window",start:"2026-12-23T12:30:00Z",end:"2026-12-23T14:30:00Z",allDay:false,sourceId:"release",color:"#4c8374",editable:false})
    readonly property var rows: [design,remote,
        {uid:"r3",title:"Icon study",start:"2026-12-22T09:00:00Z",end:"2026-12-22T10:30:00Z",allDay:false,sourceId:"release",color:"#4c8374",editable:false},
        {uid:"r4",title:"Winter break",start:"2026-12-24",end:"2026-12-27",allDay:true,sourceId:"holidays",color:"#a7784e",editable:false},
        {uid:"r5",title:"Pairing",start:"2026-12-21T11:00:00Z",end:"2026-12-21T12:00:00Z",allDay:false,sourceId:"release",color:"#4c8374",editable:false},
        {uid:"r6",title:"Project wrap-up",start:"2026-12-24T11:00:00Z",end:"2026-12-24T12:15:00Z",allDay:false,sourceId:"release",color:"#4c8374",editable:false}]
    QtObject {
        id: organizer
        property string selectedDayKey: "2026-12-21"
        property string monthKey: "2026-12"
        property bool calendarAppDayAgenda: false
        property string calendarAppDay: "2026-12-21"
        property var calendarAppEvent: scene.design
        property var events: scene.rows
        property var calendarSources: [{id:"release",label:"Team",color:"#4c8374"},{id:"holidays",label:"Holidays",color:"#a7784e"}]
        property var sourceErrors: []
        property int firstDayOfWeek: 1
        property var document: ({localEvents:[scene.design]})
        property bool localEventWritable: true
        property int serial: 0
        property string lastRemove: ""
        property var lastSave: null
        property int closeCount: 0
        signal calendarAppRouteRequested()
        signal commandFinished(string id, var result)
        function setSelectedDay(key) { selectedDayKey = key; monthKey = key.slice(0,7); }
        function setMonth(date) { monthKey = date.getFullYear() + "-" + String(1 + date.getMonth()).padStart(2, "0"); }
        function closeCalendarApp() { ++closeCount; }
        function saveLocalEvent(input) { lastSave = input; return "test-" + (++serial); }
        function removeLocalEvent(uid) { lastRemove = uid; return "test-" + (++serial); }
        function reply(ok) {
            const uid = lastRemove || (lastSave && lastSave.uid) || "added";
            if (ok && lastRemove) { document = {localEvents:document.localEvents.filter(e => e.uid !== uid)}; events = events.filter(e => e.localUid !== uid); }
            else if (ok && lastSave) {
                const record = Object.assign({}, lastSave, {uid:uid});
                document = {localEvents:document.localEvents.filter(e => e.uid !== uid).concat([record])};
                events = events.filter(e => e.localUid !== uid).concat([Object.assign({},record,{sourceId:"pentad-local",localUid:uid,editable:true})]);
            }
            commandFinished("test-" + serial,{ok:ok,uid:uid,reason:ok ? "" : "conflict"});
            if (ok) { lastSave = null; lastRemove = ""; }
        }
        function mutateOutside() {
            document = {localEvents:document.localEvents.map(e => Object.assign({},e,{title:"Changed elsewhere"}))};
        }
        function rerouteDay() { calendarAppDayAgenda = true; calendarAppEvent = null; calendarAppDay = "2026-12-23"; calendarAppRouteRequested(); }
        function rerouteRemote() { calendarAppDayAgenda = false; calendarAppDay = "2026-12-23"; calendarAppEvent = scene.remote; calendarAppRouteRequested(); }
    }
    QtObject {
        id: services
        property var organizer: scene.organizer
        property var clock: QtObject { property var locale: Qt.locale("en_GB"); property date date: new Date(2026, 11, 21, 12) }
        property var settings: QtObject { property string page: ""; function openPage(name){page = name;} }
        function text(label, params) {
            let result = label;
            for (const key of Object.keys(params || {})) result = result.split("{" + key + "}").join(String(params[key]));
            return result;
        }
    }
    Component.onCompleted: Theme.config = {appearance:"light",accent:"#506d89",palette:"wallpaper",fontFamily:"Geist",reducedMotion:true}
    CalendarWorkspace { id: workspace; anchors.fill: parent; services: services; focus: true }
}
