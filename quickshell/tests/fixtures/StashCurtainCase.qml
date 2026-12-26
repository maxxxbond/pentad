import QtQuick
import qs.services
import qs.features.sidebar
import "../../logic/i18n.mjs" as I18n

// The actual left sidebar with a conversation and shelf; no helpers, network, OS clipboard,
// native file dialogs or external apps. Both drafts and all list items stay in this fixture.
SidebarView {
    id: sidebar
    outputId: "test-left"
    services: QtObject {
        id: svc
        property bool safeMode: false
        property bool preview: false
        readonly property var i18n: I18n.english
        function text(s, args) { return I18n.english.text(s, args); }
        function plural(n, one, many, args) { return I18n.english.plural(n, one, many, args); }
        readonly property ToolWorkspace toolWorkspace: ToolWorkspace {}
        readonly property StashController stash: StashController { config: svc.config }
        readonly property QtObject config: QtObject {
            property bool preview: false
            property var documents: ({ layout: { widgets: [] }, interface: { stashWindow: 'overlay' } })
        }
        readonly property QtObject plugins: QtObject {
            property int revision: 0
            property var catalog: []
            property var controllers: ({})
            function entryFor(id, slot) { return null; }
        }
        readonly property QtObject filePicker: QtObject {
            property bool busy: false
            property var request: null
            function pick(options) { request = options; options.done({ ok: false }); return true; }
        }
        readonly property QtObject shelf: QtObject {
            property bool ready: true
            property bool writable: true
            property var entries: [{ id: 'one', kind: 'text', text: 'Example note', label: 'Example note', addedAt: '' }]
            property var files: ({ metadata: {} })
            property var downloads: ({})
            signal commandFinished(string requestId, var result)
        }
        readonly property QtObject jobs: QtObject {
            property var jobs: []
            function markSeen() {}
        }
        readonly property QtObject assistant: QtObject {
            property bool active: true
            property var threads: []
            property var conversations: ({ demo: { id: 'demo', title: 'Desk setup', items: Array.from({ length: 35 },
                (_, i) => ({ kind: i % 2 ? 'user' : 'assistant', id: 'msg-' + i, text: 'Message ' + i })) } })
            property var busy: ({})
            property var replyDrafts: ({})
            function modelReady() { return true; }
            function canForget() { return false; }
            function rememberReply(id, text, outside) {
                replyDrafts = Object.assign({}, replyDrafts, { [id]: { text, outside } });
            }
        }
    }

    function named(item, name) {
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const found = named(child, name);
            if (found) return found;
        }
        return null;
    }
    function get(name) { return named(sidebar, name); }
    function openConversation() { get('sidebar-catalog').openThread('demo'); }
    function threadBounds() {
        const feed = get('sidebar-catalog'), field = get('thread-reply'), messages = get('thread-messages');
        return [feed.y, feed.height, field.mapToItem(sidebar, 0, 0).y, messages.height, messages.contentY];
    }
}
