pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import '../../logic/meetings.mjs' as Meetings

// The menu behind the bar's meeting chip and the island's meeting: the event's time, Join when it has a
// meeting link, Open calendar and Hide (logic/meetings.mjs). Built when it opens.
Item {
    id: root

    property var services: null
    property Item anchorItem: null
    readonly property bool opened: menu.opened
    property var entries: []
    signal calendarRequested()

    readonly property string iconRoot: Qt.resolvedUrl('../../assets/icons/material/')
    readonly property var icons: ({ join: 'videocam', calendar: 'tools/schedule', hide: 'close' })

    function tr(source, args) {
        return root.services && typeof root.services.text === 'function' ? root.services.text(source, args) : source;
    }

    // The bar clock's own choice (layout.clockFormat), so the menu reads like the clock beside it.
    function hour12() {
        const config = root.services ? root.services.config : null;
        const layout = config && config.documents ? config.documents.layout : null;
        return !!layout && layout.clockFormat === '12h';
    }

    function run(action, meeting) {
        const calendars = root.services ? root.services.calendars : null;
        if (!action || !meeting) return;
        // The link was checked to be https on a known meeting host (meetings.mjs).
        if (action.kind === 'join' && meeting.link) Quickshell.execDetached(['xdg-open', meeting.link.url]);
        else if (action.kind === 'calendar') root.calendarRequested();
        else if (action.kind === 'dismiss' && calendars) calendars.dismissMeeting(meeting.key);
    }

    function rows(list, meeting) {
        return list.map(function(item) {
            return {
                text: item.translate === false ? item.text : root.tr(item.text, item.args),
                iconSource: item.icon && root.icons[item.icon] ? root.iconRoot + root.icons[item.icon] + '-symbolic.svg' : '',
                isSection: item.isSection === true,
                enabled: item.enabled !== false,
                triggered: function() { root.run(item.action, meeting); }
            };
        });
    }

    function open(viaKeyboard) {
        if (menu.opened) { menu.close('meeting-menu-toggle'); return; }
        const meeting = root.services && root.services.calendars ? root.services.calendars.meeting : null;
        if (!meeting) return;
        root.entries = root.rows(Meetings.meetingMenu(meeting, root.hour12()), meeting);
        if (root.entries.length) menu.open(viaKeyboard === true);
    }

    function close() { menu.close('meeting-menu-close'); }

    TrayContextMenu {
        id: menu
        objectName: 'meeting-menu'
        anchorItem: root.anchorItem
        manager: root.services ? root.services.popups || null : null
        services: root.services
        entriesOverride: root.entries
    }
}
