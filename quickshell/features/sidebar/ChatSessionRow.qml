pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/activity-feed.mjs' as Feed

Column {
    id: root
    required property var feed
    required property var group
    readonly property bool opened: feed.disclosed(group.key, false)
    readonly property bool reviewing: !!feed.review && feed.review.sessionId === group.sessionId
    readonly property bool waiting: feed.pendingSession === group.sessionId
    readonly property string notice: feed.noticeSession === group.sessionId ? feed.sessionNotice : ''
    readonly property var entries: reviewing ? (feed.review.entries || []) : (group.members || []).map(m => m.entry)
    readonly property var facts: entries.reduce((all, entry) => all.concat(Feed.changeFacts(entry, feed.t)
        .map(f => Object.assign({}, f, { undone: !!entry.undone }))), [])
    readonly property bool reverted: facts.length > 0 && facts.every(f => f.undone)
    readonly property string countText: feed.plural(facts.length, '{count} change', '{count} changes')
    readonly property bool narrow: width < 282
    // A reviewer can inspect every exact recorded value before confirming. Compact table
    // cells elide at rest; the review expands values without discarding/disguising JSON keys.
    ChatGroupRow {
        width: parent.width; objectName: 'chat-session-' + root.group.sessionId
        title: root.feed.t(root.group.title)
        subtitle: root.reverted ? root.feed.t('Undone') : root.countText
        stamp: root.feed.ago(root.group.at)
        glyph: root.feed.icon('tools/tune'); expanded: root.opened
        hint: root.feed.t(expanded ? 'Collapse changes' : 'Expand changes')
        onClicked: {
            if (root.opened && root.reviewing) root.feed.dismissReview();
            root.feed.disclose(root.group.key, false);
        }
    }
    Loader {
        width: parent.width; active: root.opened
        visible: active
        height: active && item ? item.implicitHeight : 0
        sourceComponent: Column {
            width: parent.width
            readonly property int inset: 44
            readonly property real labelWidth: Math.max(50, Math.round((width - inset - 12) * 0.39))
            readonly property real valueWidth: Math.max(34, Math.floor((width - inset - labelWidth - 14) / 2))
            id: table
            Item {
                width: table.width; height: root.narrow || root.reviewing ? 0 : 19
                visible: height > 0
                ColumnHeading { x: table.inset + table.labelWidth; text: root.feed.t('Before') }
                ColumnHeading { x: table.inset + table.labelWidth + table.valueWidth; text: root.feed.t('After') }
            }
            Repeater {
                model: root.facts
                delegate: Item {
                    id: fact; required property var modelData; required property int index
                    width: table.width
                    height: root.reviewing ? reviewText.implicitHeight + 9 : root.narrow ? 46 : 31
                    ChatConnector { x: 12; height: parent.height; last: fact.index === root.facts.length - 1; joinY: root.reviewing || root.narrow ? 15 : height / 2 }
                    RowText { visible: !root.reviewing; x: table.inset; y: 1; width: root.narrow ? parent.width-x-8 : table.labelWidth-6; height: root.narrow ? 21 : parent.height-2; text: fact.modelData.label; color: fact.modelData.undone ? Theme.tokens.textMuted : Theme.tokens.text }
                    RowText { visible: !root.reviewing; x: root.narrow ? table.inset : table.inset + table.labelWidth; y: root.narrow ? 21 : 0; width: root.narrow ? (parent.width-table.inset)/2-5 : table.valueWidth-4; height: root.narrow ? 20 : parent.height; text: fact.modelData.before; color: Theme.tokens.textMuted; font.strikeout: root.narrow && !fact.modelData.undone }
                    RowText { visible: !root.reviewing; x: root.narrow ? table.inset+(parent.width-table.inset)/2 : table.inset+table.labelWidth+table.valueWidth; y: root.narrow ? 21 : 0; width: Math.max(0,parent.width-x-4); height: root.narrow ? 20 : parent.height; text: fact.modelData.undone ? root.feed.t('Undone') : fact.modelData.after }
                    Column {
                        id: reviewText; x: table.inset; y: 4; width: Math.max(1,parent.width-x-8); visible: root.reviewing
                        PentadText { width: parent.width; text: fact.modelData.label + '  (' + fact.modelData.path + ')'; role:'caption'; font.weight: Font.DemiBold; wrapMode: Text.WrapAnywhere }
                        PentadText { width: parent.width; role:'caption'; color:Theme.tokens.textMuted; wrapMode: Text.WrapAnywhere; text: root.feed.t('Recorded value: {value}', {value:fact.modelData.rawAfter}) }
                        PentadText { width: parent.width; role:'caption'; wrapMode: Text.WrapAnywhere; text: root.feed.t('Restore to: {value}', {value:fact.modelData.rawBefore}) }
                    }
                    Accessible.role: Accessible.StaticText
                    Accessible.name: [fact.modelData.label,root.feed.t('Before'),fact.modelData.before,root.feed.t('After'),fact.modelData.after].join(', ')
                }
            }
            Column {
                x: table.inset; width: Math.max(0, table.width-x-8); spacing: Metrics.space1
                PentadText {
                    visible: !!text; width: parent.width
                    text: root.notice || (root.waiting ? root.feed.t('Restoring…') : root.reviewing ? root.feed.t('Restore these values, newest change first?') : '')
                    role: 'caption'; color: Theme.tokens.textMuted; wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }
                Flow {
                    width: parent.width; spacing: Metrics.space1
                    SessionButton {
                        objectName: 'chat-session-preview'
                        visible: !root.reviewing && !root.waiting && !root.reverted && !!root.feed.journal && root.feed.journal.active !== false
                        requestedEnabled: !root.feed.journal?.undoPending && !root.feed.pendingSession
                        variant:'quiet'; controlHeight:Metrics.controlSmall
                        leadingIcon: root.feed.icon('screenshot/undo')
                        text: root.feed.t('Undo session')
                        onClicked: root.feed.reviewSession(root.group)
                    }
                    SessionButton {
                        objectName: 'chat-session-confirm'; visible: root.reviewing && !root.waiting
                        requestedEnabled: visible && !!root.feed.review?.ok && !root.feed.journal?.undoPending
                        controlHeight: Metrics.controlSmall; variant:'primary'; text: root.feed.t('Restore')
                        onClicked: root.feed.restoreSession(root.group)
                    }
                    SessionButton {
                        objectName: 'chat-session-cancel'; visible: root.reviewing && !root.waiting
                        controlHeight: Metrics.controlSmall; variant:'quiet'; text: root.feed.t('Cancel')
                        onClicked: root.feed.dismissReview()
                    }
                }
            }
        }
    }
    component SessionButton: PentadButton {
        Keys.onReturnPressed: e => { if (!e.isAutoRepeat && enabled) clicked(); }
        Keys.onEnterPressed: e => { if (!e.isAutoRepeat && enabled) clicked(); }
    }
    component RowText: PentadText { role:'caption'; verticalAlignment:Text.AlignVCenter; wrapMode:Text.NoWrap; elide:Text.ElideRight }
    component ColumnHeading: RowText { height:19; font.pixelSize: Metrics.textCaption - 1; font.weight:Font.Medium; color:Theme.tokens.textMuted }
}
