pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import qs.components
import qs.theme
import '../../logic/assistant-conversation.mjs' as Talk
import '../../logic/assistant-threads.mjs' as Threads
import '../../logic/chat-timeline.mjs' as Timeline

Column {
    id: root
    required property var feed
    required property var group
    readonly property var thread: group.thread || ({})
    readonly property var pending: (group.filteredActions ? group.matchedPending : thread.pending) || null
    readonly property bool asks: !!pending
    readonly property bool working: group.filteredActions ? !!group.workingMatch : thread.status === 'working'
    readonly property var actions: (group.filteredActions ? group.matchedActions || [] : thread.journalActions || (thread.journalAction ? [thread.journalAction] : []))
        .filter(a => a && (!root.pending || a.cardId !== root.pending.cardId))
    readonly property var branches: group.branches || []
    readonly property bool hasDetails: asks || working || actions.length > 0 || branches.length > 0
    readonly property bool initial: asks || working || group.revealMatch === true || group.key === feed.defaultOpenThread
    readonly property bool opened: hasDetails && feed.disclosed(group.key,initial)
    readonly property var visibleActions: (showAllActions || group.filteredActions) ? actions : actions.slice(0,4)
    property bool showAllActions: false
    readonly property color ink: asks ? Theme.tokens.warning : working ? Theme.tokens.accent : Theme.tokens.textMuted
    readonly property string subtitle: {
        if (asks) return feed.t('Needs you');
        if (working) return feed.t('Working…');
        const counts = [];
        if (actions.length) counts.push(feed.plural(actions.length, '{count} action', '{count} actions'));
        if (branches.length) counts.push(feed.plural(branches.length, '{count} branch', '{count} branches'));
        return counts.join(', ') || thread.summary || feed.t('Chat');
    }
    function availability(item) {
        return item && (item.state === 'applied' || item.kind === 'held') && feed.journal && feed.journal.active !== false
            ? Threads.journalUndoAvailability(thread.id,item.cardId,item.entries,feed.documents) : 'unavailable';
    }
    objectName: 'activity-thread-' + (thread.id || '')
    ChatGroupRow {
        id: header; objectName: 'activity-open-thread'
        width: parent.width; title: root.thread.title || root.feed.t('Chat'); subtitle: root.subtitle
        stamp: root.feed.ago(root.thread.at); glyph: root.feed.icon('tools/chat-bubble'); ink: root.ink
        expandable: root.hasDetails; expanded: root.opened
        trailingControl: root.opened ? openTranscript : null
        hint: root.feed.t(root.hasDetails ? root.opened ? 'Collapse conversation' : 'Expand conversation' : 'Open chat')
        onClicked: root.hasDetails ? root.feed.disclose(root.group.key,root.initial) : root.feed.openThread(root.thread.id)
        Keys.onRightPressed: e => { if (!e.isAutoRepeat) root.feed.openThread(root.thread.id); }
    }
    Component {
        id: openTranscript
        PentadButton {
            id: transcriptButton
            objectName:'chat-transcript-' + (root.thread.id || '')
            width: Metrics.controlSmall; controlHeight:Metrics.controlSmall; variant:'quiet'
            focusPolicy: Qt.StrongFocus
            iconSource: root.feed.icon('stash/open-in-new')
            iconSize: Metrics.panelIcon; accessibleName:root.feed.t('Open chat')
            PentadToolTip {
                text: transcriptButton.accessibleName
                visible: transcriptButton.hovered || transcriptButton.visualFocus
            }
            onClicked:root.feed.openThread(root.thread.id)
            Keys.onReturnPressed: e => { if (!e.isAutoRepeat) clicked(); }
            Keys.onEnterPressed: e => { if (!e.isAutoRepeat) clicked(); }
        }
    }
    Loader {
        width: parent.width; active: root.opened
        visible: active
        height: active && item ? item.implicitHeight : 0
        sourceComponent: Column {
            width: parent.width
            Item {
                visible: root.asks
                width: parent.width; height: visible ? waitCard.height : 0
                ChatConnector { x: 12; height: parent.height; joinY:25; last: !root.visibleActions.length && !root.branches.length }
                ActionCard {
                    id: waitCard; x:40; width: Math.max(1,parent.width-x)
                    readonly property bool held: root.pending?.kind === 'held'
                    flat:true; symbol: held ? 'activity/timer':'shield'; ink:Theme.tokens.warning; wellFill: Qt.alpha(Theme.tokens.warning,0.12)
                    title: !root.pending ? '' : held ? root.feed.t(root.pending.label) : root.pending.title
                    detail: !root.pending ? '' : held ? Talk.shown(root.pending.before, root.feed.t) + ' → ' + Talk.shown(root.pending.after, root.feed.t)
                        + ' · ' + root.feed.t('back in {seconds} s',{seconds:root.feed.secondsLeft(root.pending.until)}) : root.pending.detail
                    PentadButton {
                        objectName: 'activity-thread-decline'
                        visible: !waitCard.held || root.availability(root.pending) === 'ready'
                        requestedEnabled: visible && !!root.pending && (!waitCard.held || !root.feed.journal?.undoPending)
                        variant:'quiet'; controlHeight:Metrics.controlSmall
                        text:root.feed.t(waitCard.held ? 'Undo' : 'Not now')
                        onClicked: if (root.pending) { if (waitCard.held) root.feed.assistant.undoCard(root.thread.id,root.pending.cardId); else root.feed.assistant.decline(root.thread.id,root.pending.cardId); }
                    }
                    PentadButton {
                        objectName:'activity-thread-confirm'; controlHeight:Metrics.controlSmall; variant:'primary'
                        text: waitCard.held ? root.feed.t('Keep') : Talk.confirmVerb(root.pending?.action,root.feed.t)
                        onClicked: if (root.pending) { if (waitCard.held) root.feed.assistant.keepCard(root.thread.id,root.pending.cardId); else root.feed.assistant.confirm(root.thread.id,root.pending.cardId,root.feed.outputId); }
                    }
                }
            }
            Repeater {
                model:root.visibleActions
                delegate: Item {
                    id: action; required property var modelData; required property int index
                    objectName:'activity-thread-action'
                    readonly property string cardId: modelData.cardId || ''
                    readonly property string avail: root.availability(modelData)
                    readonly property string label: Timeline.actionLabel(modelData,root.feed.t)
                    readonly property string fact: Timeline.actionDetail(modelData,root.feed.t)
                    readonly property string note: modelData.note || (avail === 'conflict' ? root.feed.t('Changed again since, so it was left as it is.') : '')
                    width:parent.width; height: Math.max(32,words.implicitHeight+Metrics.space2)
                    ChatConnector { x:12; height:parent.height; joinY:16; last:action.index===root.visibleActions.length-1 && !root.branches.length }
                    PentadIcon {
                        x:43; y:8; pixelSize:Metrics.panelIcon
                        source:root.feed.icon(action.modelData.state==='applied' ? 'controls/check' : action.modelData.state==='failed' ? 'activity/error' : 'tools/tune')
                        color:action.modelData.state==='applied' ? Theme.tokens.accent : action.modelData.state==='failed' ? Theme.tokens.error : Theme.tokens.textMuted
                    }
                    Column {
                        id:words; x:66; width:Math.max(1,undo.visible ? undo.x-x-4 : action.width-x-8); anchors.verticalCenter:parent.verticalCenter
                        Row {
                            spacing:Metrics.space1; width:parent.width
                            PentadText { width: Math.max(1,parent.width-factWords.width-parent.spacing); text: action.label; role:'caption'; wrapMode:Text.NoWrap; elide:Text.ElideRight }
                            PentadText { id:factWords; width: Math.min(implicitWidth,parent.width*0.46); text: action.fact; role:'caption'; color:Theme.tokens.textMuted; wrapMode:Text.NoWrap; elide:Text.ElideRight }
                        }
                        PentadText { width:parent.width; visible:!!text; text:action.note; role:'caption'; color:Theme.tokens.textMuted; wrapMode:Text.WrapAtWordBoundaryOrAnywhere }
                    }
                    Accessible.role:Accessible.Grouping; Accessible.name:[label,fact,note].filter(Boolean).join(', ')
                    PentadButton {
                        id:undo; objectName:'activity-thread-undo'; visible:action.avail==='ready'; requestedEnabled:visible && !root.feed.journal?.undoPending
                        width:Metrics.controlSmall; controlHeight:Metrics.controlSmall; variant:'quiet'; iconSource:root.feed.icon('screenshot/undo'); iconSize:Metrics.panelIcon
                        anchors { right:parent.right; rightMargin:Metrics.space1; verticalCenter:parent.verticalCenter }
                        accessibleName:root.feed.t('Undo {label}',{label:action.label})
                        onClicked: if(root.availability(action.modelData)==='ready') root.feed.assistant.undoCard(root.thread.id,action.modelData.cardId)
                        PentadToolTip { text:undo.accessibleName; visible:undo.hovered || undo.visualFocus }
                    }
                }
            }
            Repeater {
                model: root.branches
                delegate: Item {
                    id:branch; required property var modelData; required property int index
                    readonly property var guides: modelData.guides || []
                    readonly property int indent: Math.min(3, guides.length) * Metrics.space3
                    readonly property string matchCaption: (modelData.matchingLabels || []).join(' · ')
                    width:parent.width; height: branch.matchCaption ? Metrics.controlLarge + Metrics.space2 : Metrics.controlMedium
                    Repeater {
                        model: branch.guides.slice(0,3)
                        delegate: Rectangle {
                            required property int index; required property bool modelData
                            x: 21 + index * Metrics.space3; width: 1; height: branch.height; visible: modelData
                            color: Theme.tokens.layerHandle
                        }
                    }
                    ChatConnector { x:12+branch.indent; height:parent.height; last:branch.modelData.last !== false }
                    AbstractButton {
                        id: branchButton; objectName:'chat-branch-' + branch.modelData.thread.id
                        x:40+branch.indent; width:parent.width-x; height:parent.height; padding:0; hoverEnabled:true; focusPolicy:Qt.StrongFocus
                        Accessible.name:root.feed.t('Open branch: {title}',{title: branch.modelData.thread.title || root.feed.t('Chat')})
                        Accessible.description: [root.feed.t('Branch of {title}', {title: branch.modelData.parentTitle || root.thread.title}),branch.matchCaption].filter(Boolean).join(' · ')
                        PentadButtonCursor {}
                        background:Rectangle { radius:Metrics.radiusSmall; color:branchButton.hovered || branchButton.visualFocus ? Theme.tokens.layerHover:'transparent' }
                        contentItem:Item {
                            PentadIcon { x:3; anchors.verticalCenter:parent.verticalCenter; pixelSize:Metrics.panelIcon; source:Qt.resolvedUrl('../../assets/icons/pentad/chat-branch-symbolic.svg'); color:Theme.tokens.textMuted }
                            Column {
                                x:26; width:Math.max(0,parent.width-x-4); anchors.verticalCenter:parent.verticalCenter
                                PentadText { width:parent.width; role:'caption'; text:branch.modelData.thread.title || root.feed.t('Chat'); wrapMode:Text.NoWrap; elide:Text.ElideRight }
                                PentadText { width:parent.width; visible:!!text; role:'caption'; color:Theme.tokens.textMuted; text:branch.matchCaption; wrapMode:Text.NoWrap; elide:Text.ElideRight }
                            }
                        }
                        onClicked:root.feed.openThread(branch.modelData.thread.id)
                        Keys.onEnterPressed:e=>{if(!e.isAutoRepeat)clicked();}
                        Keys.onReturnPressed:e=>{if(!e.isAutoRepeat)clicked();}
                    }
                }
            }
            Flow {
                x:40; width:Math.max(1,parent.width-x-4); spacing:Metrics.space1
                PentadButton {
                    visible:!root.group.filteredActions && root.actions.length>4
                    controlHeight:Metrics.controlSmall; variant:'quiet'; text:root.feed.t(root.showAllActions ? 'Show fewer actions' : 'Show all actions')
                    onClicked:root.showAllActions=!root.showAllActions
                }
                PentadButton {
                    objectName:'chat-stop-response'; visible: root.working && !!root.feed.assistant?.busy?.[root.thread.id]
                    controlHeight:Metrics.controlSmall; variant:'quiet'; text:root.feed.t('Stop'); onClicked:root.feed.assistant.cancel(root.thread.id)
                }
            }
        }
    }
}
